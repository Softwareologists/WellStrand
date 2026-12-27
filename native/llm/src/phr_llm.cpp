// C API over llama.cpp for on-device extraction. Never logs prompt or output text.
#include "phr_llm.h"

#include <algorithm>
#include <array>
#include <atomic>
#include <cctype>
#include <chrono>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <fstream>
#include <mutex>
#include <string>
#include <thread>
#include <vector>

#include "llama.h"
#include "ggml-backend.h"
#if defined(GGML_BACKEND_DL) || defined(__ANDROID__)
#include <dlfcn.h>
#endif
#ifdef __ANDROID__
#include <android/log.h>
#define VK_NO_PROTOTYPES
#include <vulkan/vulkan.h>
#endif
#include "json-schema-to-grammar.h"
#include <nlohmann/json.hpp>

struct vl_model {
    llama_model *model = nullptr;
    llama_context *ctx = nullptr;
    int32_t n_ctx = 0;
    int32_t n_threads = 1;
    std::string model_path;
    std::string backend_info;
    bool using_accel = false;
    bool accel_fallback_done = false;
    std::vector<llama_token> cached_tokens;
    std::string cached_schema;
    std::string cached_grammar;
    std::vector<std::string> control_needles;
    std::atomic<bool> cancel{false};
};

namespace {

constexpr uint64_t kMinAccelHeadroomBytes = 256ULL * 1024 * 1024;
constexpr uint64_t kMinRepackHeadroomBytes = 768ULL * 1024 * 1024;
constexpr size_t kGreedyTopK = 32;

struct accel_candidate {
    ggml_backend_dev_t dev = nullptr;
    int priority = 99;
    std::string label;
};

void set_err(char *err, size_t err_len, const std::string &msg) {
    if (err && err_len > 0) std::snprintf(err, err_len, "%s", msg.c_str());
}

void log_info(const std::string &msg) {
#ifdef __ANDROID__
    __android_log_print(ANDROID_LOG_INFO, "PhrLlm", "%s", msg.c_str());
#else
    std::fprintf(stderr, "PhrLlm: %s\n", msg.c_str());
#endif
}

void log_warn(const std::string &msg) {
#ifdef __ANDROID__
    __android_log_print(ANDROID_LOG_WARN, "PhrLlm", "%s", msg.c_str());
#else
    std::fprintf(stderr, "PhrLlm WARN: %s\n", msg.c_str());
#endif
}

void quiet_log(ggml_log_level level, const char *text, void *) {
    if (level >= GGML_LOG_LEVEL_WARN && level != GGML_LOG_LEVEL_CONT) std::fputs(text, stderr);
}

std::string to_lower_ascii(const char *s) {
    std::string out;
    if (!s) return out;
    for (const unsigned char *p = reinterpret_cast<const unsigned char *>(s); *p; ++p) {
        out.push_back(static_cast<char>(std::tolower(*p)));
    }
    return out;
}

bool contains_ci(const std::string &lower_haystack, const char *lower_needle) {
    return lower_haystack.find(lower_needle) != std::string::npos;
}

bool is_software_device(const char *name, const char *desc) {
    const std::string n = to_lower_ascii(name);
    const std::string d = to_lower_ascii(desc);
    for (const char *bad : {"swiftshader", "llvmpipe", "lavapipe", "software"}) {
        if (contains_ci(n, bad) || contains_ci(d, bad)) return true;
    }
    return false;
}

bool allow_software_vk() {
    const char *v = std::getenv("PHR_LLM_ALLOW_SOFTWARE_VK");
    return v && std::strcmp(v, "1") == 0;
}

int accelerator_priority(ggml_backend_dev_t dev) {
    ggml_backend_reg_t reg = ggml_backend_dev_backend_reg(dev);
    const std::string reg_name = to_lower_ascii(reg ? ggml_backend_reg_name(reg) : nullptr);
    const char *dev_name = ggml_backend_dev_name(dev);
    const char *dev_desc = ggml_backend_dev_description(dev);
    const enum ggml_backend_dev_type type = ggml_backend_dev_type(dev);

    if (contains_ci(reg_name, "hexagon") || contains_ci(reg_name, "htp")) return 1;
    if (reg_name == "metal") return 2;
    if (reg_name == "opencl") return 3;
    if (reg_name == "vulkan" &&
        (allow_software_vk() ||
         ((type == GGML_BACKEND_DEVICE_TYPE_GPU || type == GGML_BACKEND_DEVICE_TYPE_IGPU) &&
          !is_software_device(dev_name, dev_desc)))) {
        return 4;
    }
    return 99;
}

std::string g_cpu_variant = "default";
std::vector<accel_candidate> g_accel_devices;
std::string g_backend_error;

#ifdef GGML_BACKEND_DL
/* CPU variant libraries, weakest to strongest only by name; ggml_backend_score picks the best one this CPU runs. */
const char *const kCpuVariants[] = {
#if defined(__aarch64__)
    "android_armv8.0_1", "android_armv8.2_1", "android_armv8.2_2", "android_armv8.6_1",
    "android_armv9.0_1", "android_armv9.2_1", "android_armv9.2_2",
#elif defined(__x86_64__)
    "x64", "sse42", "sandybridge", "ivybridge", "piledriver", "haswell", "skylakex", "cannonlake",
    "cascadelake", "icelake", "cooperlake", "zen4", "alderlake", "sapphirerapids",
#endif
};

/*
 * Loads the best CPU variant by bare library name. AGP keeps native libraries uncompressed inside the APK, so
 * nativeLibraryDir can be empty and a directory scan finds nothing; dlopen by name resolves through the app's
 * linker namespace, which includes the APK. Returns the variant name, or an empty string when none can run.
 */
std::string load_best_cpu_variant(std::string &last_error) {
    int best_score = 0;
    std::string best;
    for (const char *variant : kCpuVariants) {
        const std::string lib = std::string("libggml-cpu-") + variant + ".so";
        void *handle = dlopen(lib.c_str(), RTLD_NOW | RTLD_LOCAL);
        if (!handle) {
            const char *reason = dlerror();
            if (reason) last_error = reason;
            continue;
        }
        auto score_fn = reinterpret_cast<int (*)()>(dlsym(handle, "ggml_backend_score"));
        const int score = score_fn ? score_fn() : 0;
        dlclose(handle);
        if (score > best_score) {
            best_score = score;
            best = variant;
        }
    }
    if (best.empty()) return best;
    if (!ggml_backend_load((std::string("libggml-cpu-") + best + ".so").c_str())) return std::string();
    return best;
}

void try_load_optional_backend(const char *lib_name) {
    if (ggml_backend_load(lib_name)) {
        log_info(std::string("loaded optional backend=") + lib_name);
    }
}
#endif

#ifdef __ANDROID__
// Android's Vulkan loader can report 1.2+ even when the physical GPU is 1.1; ggml-vulkan checks only
// the instance version and calls core 1.2 entry points that are NULL on 1.1 drivers.
bool has_compatible_vulkan_device() {
    constexpr uint32_t kMinVulkanApiVersion = VK_MAKE_VERSION(1, 2, 0);
    using PfnEnumerateInstanceVersion = VkResult(VKAPI_PTR *)(uint32_t *);

    void *vk_lib = dlopen("libvulkan.so", RTLD_NOW | RTLD_LOCAL);
    if (!vk_lib) {
        log_info("skipping Vulkan backend: libvulkan.so unavailable");
        return false;
    }

    auto get_instance_proc =
        reinterpret_cast<PFN_vkGetInstanceProcAddr>(dlsym(vk_lib, "vkGetInstanceProcAddr"));
    if (!get_instance_proc) {
        log_info("skipping Vulkan backend: vkGetInstanceProcAddr unavailable");
        dlclose(vk_lib);
        return false;
    }

    auto enumerate_instance_version = reinterpret_cast<PfnEnumerateInstanceVersion>(
        get_instance_proc(nullptr, "vkEnumerateInstanceVersion"));
    uint32_t instance_version = 0;
    if (!enumerate_instance_version || enumerate_instance_version(&instance_version) != VK_SUCCESS ||
        instance_version < kMinVulkanApiVersion) {
        log_info("skipping Vulkan backend: instance apiVersion below 1.2");
        dlclose(vk_lib);
        return false;
    }

    auto create_instance =
        reinterpret_cast<PFN_vkCreateInstance>(get_instance_proc(nullptr, "vkCreateInstance"));
    if (!create_instance) {
        log_info("skipping Vulkan backend: vkCreateInstance unavailable");
        dlclose(vk_lib);
        return false;
    }

    VkApplicationInfo app_info{};
    app_info.sType = VK_STRUCTURE_TYPE_APPLICATION_INFO;
    app_info.pApplicationName = "phr_llm_probe";
    app_info.applicationVersion = 1;
    app_info.apiVersion = kMinVulkanApiVersion;

    VkInstanceCreateInfo create_info{};
    create_info.sType = VK_STRUCTURE_TYPE_INSTANCE_CREATE_INFO;
    create_info.pApplicationInfo = &app_info;

    VkInstance instance = VK_NULL_HANDLE;
    if (create_instance(&create_info, nullptr, &instance) != VK_SUCCESS || instance == VK_NULL_HANDLE) {
        log_info("skipping Vulkan backend: failed to create probe VkInstance");
        dlclose(vk_lib);
        return false;
    }

    auto destroy_instance =
        reinterpret_cast<PFN_vkDestroyInstance>(get_instance_proc(instance, "vkDestroyInstance"));
    auto enumerate_devices = reinterpret_cast<PFN_vkEnumeratePhysicalDevices>(
        get_instance_proc(instance, "vkEnumeratePhysicalDevices"));
    auto get_device_props = reinterpret_cast<PFN_vkGetPhysicalDeviceProperties>(
        get_instance_proc(instance, "vkGetPhysicalDeviceProperties"));

    bool found_eligible = false;
    if (enumerate_devices && get_device_props) {
        uint32_t count = 0;
        if (enumerate_devices(instance, &count, nullptr) == VK_SUCCESS && count > 0) {
            std::vector<VkPhysicalDevice> devices(count);
            if (enumerate_devices(instance, &count, devices.data()) == VK_SUCCESS) {
                devices.resize(count);
                for (VkPhysicalDevice dev : devices) {
                    VkPhysicalDeviceProperties props{};
                    get_device_props(dev, &props);
                    const bool is_hw_gpu = (props.deviceType == VK_PHYSICAL_DEVICE_TYPE_INTEGRATED_GPU ||
                                            props.deviceType == VK_PHYSICAL_DEVICE_TYPE_DISCRETE_GPU) &&
                                           !is_software_device(props.deviceName, "");
                    const bool eligible =
                        (is_hw_gpu || allow_software_vk()) && props.apiVersion >= kMinVulkanApiVersion;
                    log_info("vulkan probe device=" + std::string(props.deviceName) +
                             " apiVersion=" + std::to_string(VK_VERSION_MAJOR(props.apiVersion)) + "." +
                             std::to_string(VK_VERSION_MINOR(props.apiVersion)) + "." +
                             std::to_string(VK_VERSION_PATCH(props.apiVersion)) +
                             " eligible=" + (eligible ? "1" : "0"));
                    if (eligible) found_eligible = true;
                }
            }
        }
    }

    if (found_eligible && !get_instance_proc(instance, "vkGetBufferDeviceAddress")) {
        log_info("skipping Vulkan backend: vkGetBufferDeviceAddress unavailable");
        found_eligible = false;
    }

    if (destroy_instance) destroy_instance(instance, nullptr);
    dlclose(vk_lib);
    if (!found_eligible) {
        log_info("skipping Vulkan backend: no eligible Vulkan 1.2+ GPU found");
    }
    return found_eligible;
}
#endif

void init_backend_once() {
    static std::once_flag once;
    std::call_once(once, [] {
        llama_log_set(quiet_log, nullptr);
#ifdef __ANDROID__
        const bool vulkan_ok = has_compatible_vulkan_device();
#else
        const bool vulkan_ok = true;
#endif
#ifdef GGML_BACKEND_DL
        std::string last_error;
        const std::string variant = load_best_cpu_variant(last_error);
        if (variant.empty()) {
            g_backend_error = "no CPU backend library could be loaded";
            if (!last_error.empty()) g_backend_error += ": " + last_error;
            return;
        }
        g_cpu_variant = variant;
        log_info("cpu backend variant=" + variant);
        try_load_optional_backend("libggml-hexagon.so");
        try_load_optional_backend("libggml-opencl.so");
        if (vulkan_ok) {
            try_load_optional_backend("libggml-vulkan.so");
        }
#endif
        llama_backend_init();

        const size_t n_dev = ggml_backend_dev_count();
        for (size_t i = 0; i < n_dev; ++i) {
            ggml_backend_dev_t dev = ggml_backend_dev_get(i);
            if (!dev) continue;
            const int prio = accelerator_priority(dev);
            if (prio >= 99) continue;
            ggml_backend_reg_t reg = ggml_backend_dev_backend_reg(dev);
            const char *reg_name = reg ? ggml_backend_reg_name(reg) : "Accel";
            if (!vulkan_ok && to_lower_ascii(reg_name) == "vulkan") continue;
            const char *dev_desc = ggml_backend_dev_description(dev);
            std::string label = reg_name ? reg_name : "Accel";
            if (dev_desc && *dev_desc) {
                label += " (";
                label += dev_desc;
                label += ")";
            }
            label += " + cpu:" + g_cpu_variant;
            g_accel_devices.push_back({dev, prio, label});
        }
        std::stable_sort(g_accel_devices.begin(), g_accel_devices.end(),
                         [](const accel_candidate &a, const accel_candidate &b) {
                             return a.priority < b.priority;
                         });
        if (g_accel_devices.empty()) {
            log_info("no GPU/NPU accelerator devices detected; using CPU (" + g_cpu_variant + ")");
        } else {
            for (const auto &cand : g_accel_devices) {
                log_info("accel candidate prio=" + std::to_string(cand.priority) + " " + cand.label);
            }
        }
    });
}

struct perf_core_info {
    int32_t threads = 4;
    bool heterogeneous = false;
};

perf_core_info detect_perf_cores() {
    perf_core_info info;
#if defined(__linux__) || defined(__ANDROID__)
    std::vector<int64_t> freqs;
    for (int cpu = 0; cpu < 64; ++cpu) {
        const std::string path = "/sys/devices/system/cpu/cpu" + std::to_string(cpu) +
                                 "/cpufreq/cpuinfo_max_freq";
        std::ifstream f(path);
        if (!f.is_open()) continue;
        int64_t freq = 0;
        if (f >> freq && freq > 0) freqs.push_back(freq);
    }
    if (!freqs.empty()) {
        const auto [min_it, max_it] = std::minmax_element(freqs.begin(), freqs.end());
        if (*max_it > *min_it) {
            int32_t perf = 0;
            for (int64_t freq : freqs) {
                if (freq > *min_it) ++perf;
            }
            info.heterogeneous = true;
            info.threads = std::clamp<int32_t>(perf, 2, 6);
            return info;
        }
    }
#endif
    const unsigned hw = std::thread::hardware_concurrency();
    info.threads = std::clamp<int32_t>(static_cast<int32_t>(hw > 0 ? hw : 4), 1, 4);
    return info;
}

int32_t resolve_threads(int32_t requested) {
    const perf_core_info perf = detect_perf_cores();
    if (requested <= 0) return perf.threads;
#ifdef __ANDROID__
    if (perf.heterogeneous) return std::min(requested, perf.threads);
#endif
    return requested;
}

uint64_t file_size_bytes(const char *path) {
    std::ifstream in(path, std::ios::binary | std::ios::ate);
    if (!in.is_open()) return 0;
    const std::streampos end = in.tellg();
    return end > 0 ? static_cast<uint64_t>(end) : 0;
}

#ifdef __ANDROID__
uint64_t available_ram_bytes() {
    std::ifstream in("/proc/meminfo");
    if (!in.is_open()) return 0;
    std::string key;
    uint64_t value_kb = 0;
    std::string unit;
    while (in >> key >> value_kb >> unit) {
        if (key == "MemAvailable:") return value_kb * 1024ULL;
    }
    return 0;
}
#endif

std::vector<std::string> build_control_needles(const llama_vocab *vocab) {
    static const char *const kKnown[] = {"<|im_start|>", "<|im_end|>", "<start_of_turn>", "<end_of_turn>",
                                         "<|endoftext|>"};
    std::vector<std::string> needles(std::begin(kKnown), std::end(kKnown));
    const int32_t n_vocab = llama_vocab_n_tokens(vocab);
    for (llama_token tok = 0; tok < n_vocab; ++tok) {
        if (!llama_vocab_is_control(vocab, tok)) continue;
        const char *text = llama_vocab_get_text(vocab, tok);
        if (text && *text) needles.emplace_back(text);
    }
    return needles;
}

void erase_all(std::string &text, const std::string &needle) {
    if (needle.empty()) return;
    for (size_t pos = text.find(needle); pos != std::string::npos; pos = text.find(needle)) {
        text.erase(pos, needle.size());
    }
}

/* The prompt is tokenized with special tokens parsed, so report text must not carry their spellings. */
std::string strip_special_tokens(const std::string &input, const std::vector<std::string> &needles) {
    std::string out = input;
    size_t before;
    do {
        before = out.size();
        for (const auto &needle : needles) erase_all(out, needle);
    } while (out.size() != before);
    return out;
}

/* Uses the model's own template; ChatML when it has none or llama.cpp cannot apply it. */
std::string build_prompt(const llama_model *model, const std::vector<std::string> &needles,
                         const char *system_prompt, const char *user_prompt) {
    const std::string system_clean = system_prompt ? strip_special_tokens(system_prompt, needles) : std::string();
    const std::string user_clean = strip_special_tokens(user_prompt, needles);
    std::vector<llama_chat_message> msgs;
    if (!system_clean.empty()) msgs.push_back({"system", system_clean.c_str()});
    msgs.push_back({"user", user_clean.c_str()});

    const char *tmpl = llama_model_chat_template(model, nullptr);
    if (tmpl) {
        size_t chars = 0;
        for (const auto &m : msgs) chars += std::strlen(m.content);
        std::vector<char> buf(chars * 2 + 1024);
        int32_t n = llama_chat_apply_template(tmpl, msgs.data(), msgs.size(), true, buf.data(), buf.size());
        if (n > static_cast<int32_t>(buf.size())) {
            buf.resize(n);
            n = llama_chat_apply_template(tmpl, msgs.data(), msgs.size(), true, buf.data(), buf.size());
        }
        if (n > 0) return std::string(buf.data(), n);
    }

    std::string out;
    for (const auto &m : msgs) out += std::string("<|im_start|>") + m.role + "\n" + m.content + "<|im_end|>\n";
    out += "<|im_start|>assistant\n";
    return out;
}

bool load_model_and_ctx(const char *path, int32_t n_ctx, int32_t n_threads, ggml_backend_dev_t accel_dev,
                        llama_model *&out_model, llama_context *&out_ctx, char *err, size_t err_len) {
    out_model = nullptr;
    out_ctx = nullptr;

    llama_model_params mp = llama_model_default_params();
    ggml_backend_dev_t devs[2] = {accel_dev, nullptr};
    if (accel_dev) {
        mp.n_gpu_layers = -1;
        mp.split_mode = LLAMA_SPLIT_MODE_NONE;
        mp.devices = devs;
    } else {
        mp.n_gpu_layers = 0;
        mp.devices = nullptr;
#ifdef __ANDROID__
        // Weight repacking copies mmap'd weights into anonymous heap, which causes zRAM thrashing
        // and lmkd kills when free RAM cannot hold the full model plus runtime headroom.
        const uint64_t model_bytes = file_size_bytes(path);
        const uint64_t avail_bytes = available_ram_bytes();
        mp.use_extra_bufts =
            avail_bytes > 0 && model_bytes > 0 && avail_bytes >= model_bytes + kMinRepackHeadroomBytes;
        log_info("cpu weight repack=" + std::string(mp.use_extra_bufts ? "1" : "0") +
                 " availMb=" + std::to_string(avail_bytes / (1024ULL * 1024ULL)) +
                 " modelMb=" + std::to_string(model_bytes / (1024ULL * 1024ULL)));
#endif
    }
    llama_model *model = llama_model_load_from_file(path, mp);
    if (!model) {
        set_err(err, err_len, "failed to load model file");
        return false;
    }

    llama_context_params cp = llama_context_default_params();
    cp.n_ctx = static_cast<uint32_t>(n_ctx);
    cp.n_batch = std::min<uint32_t>(cp.n_ctx, 512);
    cp.n_ubatch = cp.n_batch;
    cp.flash_attn_type = LLAMA_FLASH_ATTN_TYPE_AUTO;
    cp.type_k = GGML_TYPE_Q8_0;
    cp.type_v = GGML_TYPE_Q8_0;
    cp.n_threads = n_threads > 0 ? n_threads : 1;
    cp.n_threads_batch = cp.n_threads;
    llama_context *ctx = llama_init_from_model(model, cp);
    if (!ctx) {
        log_warn("Q8_0 KV cache init failed; retrying with F16");
        cp.type_k = GGML_TYPE_F16;
        cp.type_v = GGML_TYPE_F16;
        ctx = llama_init_from_model(model, cp);
    }
    if (!ctx) {
        llama_model_free(model);
        set_err(err, err_len, "failed to create context");
        return false;
    }

    out_model = model;
    out_ctx = ctx;
    return true;
}

// Removes multi-line whitespace from generated JSON grammar so decoding skips indentation tokens.
void compact_json_grammar(std::string &grammar) {
    static const std::string kPrefix = "space ::= ";
    size_t pos = grammar.rfind(kPrefix, 0) == 0 ? 0 : grammar.find("\n" + kPrefix);
    if (pos == std::string::npos) return;
    if (grammar[pos] == '\n') ++pos;
    const size_t line_end = grammar.find('\n', pos);
    const size_t replace_len = (line_end == std::string::npos ? grammar.size() : line_end) - pos;
    grammar.replace(pos, replace_len, "space ::= \"\"");
}

bool has_repetition_loop(const std::string &output) {
    constexpr size_t kMinPeriod = 24;
    constexpr size_t kMaxPeriod = 256;
    constexpr size_t kRepeats = 4;
    if (output.size() < kMinPeriod * kRepeats) return false;
    const size_t max_period = std::min(kMaxPeriod, output.size() / kRepeats);
    for (size_t len = kMinPeriod; len <= max_period; ++len) {
        const char *tail = output.data() + output.size() - len;
        bool matched = true;
        for (size_t r = 1; r < kRepeats; ++r) {
            if (std::memcmp(tail, tail - r * len, len) != 0) {
                matched = false;
                break;
            }
        }
        if (matched) return true;
    }
    return false;
}

/*
 * For greedy grammar-constrained decoding: checks argmax in zero-copy register scan, then top-32 logits,
 * and falls back to full-vocabulary grammar masking only if every top-32 candidate is rejected.
 */
bool sample_token_greedy_grammar(llama_sampler *grammar, llama_context *ctx,
                                 std::vector<llama_token_data> &candidates, llama_token &tok) {
    const llama_vocab *vocab = llama_model_get_vocab(llama_get_model(ctx));
    const int32_t n_vocab = llama_vocab_n_tokens(vocab);
    const float *logits = llama_get_logits_ith(ctx, -1);
    if (!logits || n_vocab <= 0) return false;

    llama_token best_id = 0;
    float best_logit = logits[0];
    for (int32_t id = 1; id < n_vocab; ++id) {
        if (logits[id] > best_logit) {
            best_logit = logits[id];
            best_id = id;
        }
    }

    llama_token_data single = {best_id, best_logit, 0.0f};
    llama_token_data_array single_array = {&single, 1, -1, false};
    llama_sampler_apply(grammar, &single_array);
    if (single.logit != -INFINITY) {
        tok = best_id;
        llama_sampler_accept(grammar, tok);
        return true;
    }

    const size_t k = std::min<size_t>(kGreedyTopK, static_cast<size_t>(n_vocab));
    std::array<llama_token_data, kGreedyTopK> top{};
    size_t min_idx = 0;
    for (size_t i = 0; i < k; ++i) {
        top[i] = {static_cast<llama_token>(i), logits[i], 0.0f};
        if (top[i].logit < top[min_idx].logit) min_idx = i;
    }
    for (int32_t id = static_cast<int32_t>(k); id < n_vocab; ++id) {
        if (logits[id] > top[min_idx].logit) {
            top[min_idx] = {id, logits[id], 0.0f};
            min_idx = 0;
            for (size_t i = 1; i < k; ++i) {
                if (top[i].logit < top[min_idx].logit) min_idx = i;
            }
        }
    }
    std::sort(top.begin(), top.begin() + static_cast<std::ptrdiff_t>(k),
              [](const llama_token_data &a, const llama_token_data &b) {
                  return a.logit > b.logit;
              });

    llama_token_data_array top_array = {top.data(), k, -1, false};
    llama_sampler_apply(grammar, &top_array);
    llama_token chosen = -1;
    float chosen_logit = -INFINITY;
    for (size_t i = 0; i < k; ++i) {
        if (top[i].logit > chosen_logit) {
            chosen_logit = top[i].logit;
            chosen = top[i].id;
        }
    }
    if (chosen >= 0 && chosen_logit != -INFINITY) {
        tok = chosen;
        llama_sampler_accept(grammar, tok);
        return true;
    }

    candidates.resize(n_vocab);
    for (llama_token id = 0; id < n_vocab; ++id) candidates[id] = {id, logits[id], 0.0f};
    llama_token_data_array cur = {candidates.data(), candidates.size(), -1, false};
    llama_sampler_apply(grammar, &cur);
    chosen = -1;
    chosen_logit = -INFINITY;
    for (size_t i = 0; i < cur.size; ++i) {
        if (cur.data[i].logit > chosen_logit) {
            chosen_logit = cur.data[i].logit;
            chosen = cur.data[i].id;
        }
    }
    if (chosen < 0 || chosen_logit == -INFINITY) return false;
    tok = chosen;
    llama_sampler_accept(grammar, tok);
    return true;
}

bool sample_token(llama_sampler *chain, llama_sampler *grammar, bool greedy, llama_context *ctx,
                  std::vector<llama_token_data> &candidates, llama_token &tok) {
    if (!grammar) {
        tok = llama_sampler_sample(chain, ctx, -1);
        return true;
    }
    if (greedy) return sample_token_greedy_grammar(grammar, ctx, candidates, tok);

    const llama_vocab *vocab = llama_model_get_vocab(llama_get_model(ctx));
    const int32_t n_vocab = llama_vocab_n_tokens(vocab);
    const float *logits = llama_get_logits_ith(ctx, -1);
    if (!logits) return false;
    candidates.resize(n_vocab);
    auto fill = [&] {
        for (llama_token id = 0; id < n_vocab; ++id) candidates[id] = {id, logits[id], 0.0f};
    };

    fill();
    llama_token_data_array cur = {candidates.data(), candidates.size(), -1, false};
    llama_sampler_apply(chain, &cur);
    if (cur.selected < 0) return false;
    tok = cur.data[cur.selected].id;

    llama_token_data single = {tok, 1.0f, 0.0f};
    llama_token_data_array single_array = {&single, 1, -1, false};
    llama_sampler_apply(grammar, &single_array);
    if (single_array.data[0].logit == -INFINITY) {
        fill();
        cur = {candidates.data(), candidates.size(), -1, false};
        llama_sampler_apply(grammar, &cur);
        llama_sampler_apply(chain, &cur);
        if (cur.selected < 0) return false;
        tok = cur.data[cur.selected].id;
    }
    llama_sampler_accept(grammar, tok);
    llama_sampler_accept(chain, tok);
    return true;
}

void attach_abort_callback(vl_model *handle) {
    llama_set_abort_callback(
        handle->ctx, [](void *flag) { return static_cast<std::atomic<bool> *>(flag)->load(); },
        &handle->cancel);
}

bool reload_on_cpu(vl_model *m, char *err, size_t err_len) {
    if (m->ctx) {
        llama_free(m->ctx);
        m->ctx = nullptr;
    }
    if (m->model) {
        llama_model_free(m->model);
        m->model = nullptr;
    }
    m->using_accel = false;
    m->accel_fallback_done = true;
    m->cached_tokens.clear();
    m->backend_info = "unloaded";

    llama_model *cpu_model = nullptr;
    llama_context *cpu_ctx = nullptr;
    if (!load_model_and_ctx(m->model_path.c_str(), m->n_ctx, m->n_threads, nullptr, cpu_model, cpu_ctx, err,
                            err_len)) {
        return false;
    }
    m->model = cpu_model;
    m->ctx = cpu_ctx;
    m->control_needles = build_control_needles(llama_model_get_vocab(m->model));
    m->backend_info = "CPU (" + g_cpu_variant + ")";
    attach_abort_callback(m);
    log_info("fell back to " + m->backend_info);
    return true;
}

}  // namespace

extern "C" {

int vl_is_supported(void) { return 1; }

size_t vl_backend_info(const vl_model *model, char *buf, size_t buf_len) {
    if (!buf || buf_len == 0) return 0;
    const char *text = (model && !model->backend_info.empty()) ? model->backend_info.c_str() : "unloaded";
    const int n = std::snprintf(buf, buf_len, "%s", text);
    if (n <= 0) return 0;
    return static_cast<size_t>(n) >= buf_len ? buf_len - 1 : static_cast<size_t>(n);
}

static vl_model *vl_load_impl(const char *path, int32_t n_ctx, int32_t n_threads, char *err, size_t err_len) {
    if (!path || n_ctx <= 0) {
        set_err(err, err_len, "invalid arguments");
        return nullptr;
    }
    init_backend_once();
    if (!g_backend_error.empty()) {
        set_err(err, err_len, g_backend_error);
        return nullptr;
    }

    const int32_t resolved_threads = resolve_threads(n_threads);
    const uint64_t model_bytes = file_size_bytes(path);

    llama_model *model = nullptr;
    llama_context *ctx = nullptr;
    bool using_accel = false;
    std::string backend_info;

    for (const auto &cand : g_accel_devices) {
        size_t free_mem = 0;
        size_t total_mem = 0;
        ggml_backend_dev_memory(cand.dev, &free_mem, &total_mem);
        if (total_mem > 0 && model_bytes > 0 && total_mem < model_bytes + kMinAccelHeadroomBytes) {
            log_warn("skipping accelerator " + cand.label + " due to insufficient memory");
            continue;
        }
        char accel_err[256] = {0};
        if (load_model_and_ctx(path, n_ctx, resolved_threads, cand.dev, model, ctx, accel_err, sizeof accel_err)) {
            using_accel = true;
            backend_info = cand.label;
            break;
        }
        log_warn("accelerator load failed for " + cand.label + ": " + accel_err);
    }

    if (!model || !ctx) {
        if (!load_model_and_ctx(path, n_ctx, resolved_threads, nullptr, model, ctx, err, err_len)) {
            return nullptr;
        }
        using_accel = false;
        backend_info = "CPU (" + g_cpu_variant + ")";
    }

    auto *handle = new (std::nothrow) vl_model();
    if (!handle) {
        llama_free(ctx);
        llama_model_free(model);
        set_err(err, err_len, "out of memory");
        return nullptr;
    }
    handle->model = model;
    handle->ctx = ctx;
    handle->n_ctx = n_ctx;
    handle->n_threads = resolved_threads;
    handle->model_path = path;
    handle->backend_info = backend_info;
    handle->using_accel = using_accel;
    handle->control_needles = build_control_needles(llama_model_get_vocab(model));
    attach_abort_callback(handle);
    log_info("loaded backend=" + handle->backend_info + " threads=" + std::to_string(resolved_threads));
    return handle;
}

static char *vl_generate_attempt(vl_model *m, const char *system_prompt, const char *user_prompt,
                                 const char *json_schema, int32_t max_tokens, float temperature,
                                 vl_stats *stats, bool &decode_error, char *err, size_t err_len) {
    decode_error = false;
    const auto started = std::chrono::steady_clock::now();
    if (stats) *stats = {0, 0, 0, 0};

    const llama_vocab *vocab = llama_model_get_vocab(m->model);
    const std::string prompt = build_prompt(m->model, m->control_needles, system_prompt, user_prompt);
    int32_t n_prompt = -llama_tokenize(vocab, prompt.c_str(), prompt.size(), nullptr, 0, true, true);
    if (n_prompt <= 0) {
        set_err(err, err_len, "tokenization failed");
        return nullptr;
    }
    std::vector<llama_token> tokens(n_prompt);
    if (llama_tokenize(vocab, prompt.c_str(), prompt.size(), tokens.data(), tokens.size(), true, true) < 0) {
        set_err(err, err_len, "tokenization failed");
        return nullptr;
    }
    constexpr int32_t kMinOutputTokens = 16;
    if (m->n_ctx - n_prompt < kMinOutputTokens) {
        set_err(err, err_len, "prompt exceeds context");
        return nullptr;
    }
    max_tokens = std::min(max_tokens, m->n_ctx - n_prompt);

    llama_sampler *grammar_sampler = nullptr;
    if (json_schema) {
        const std::string schema_str(json_schema);
        if (m->cached_schema != schema_str || m->cached_grammar.empty()) {
            std::string grammar;
            try {
                grammar = json_schema_to_grammar(nlohmann::ordered_json::parse(schema_str));
                compact_json_grammar(grammar);
            } catch (const std::exception &) {
                set_err(err, err_len, "invalid JSON schema");
                return nullptr;
            }
            m->cached_schema = schema_str;
            m->cached_grammar = std::move(grammar);
        }
        grammar_sampler = llama_sampler_init_grammar(vocab, m->cached_grammar.c_str(), "root");
        if (!grammar_sampler) {
            set_err(err, err_len, "grammar rejected");
            return nullptr;
        }
    }

    const bool greedy = temperature <= 0.0f;
    llama_sampler *chain = nullptr;
    if (!greedy || !grammar_sampler) {
        chain = llama_sampler_chain_init(llama_sampler_chain_default_params());
        if (greedy) {
            llama_sampler_chain_add(chain, llama_sampler_init_greedy());
        } else {
            llama_sampler_chain_add(chain, llama_sampler_init_temp(temperature));
            llama_sampler_chain_add(chain, llama_sampler_init_dist(LLAMA_DEFAULT_SEED));
        }
    }

    llama_memory_t mem = llama_get_memory(m->ctx);
    const int32_t max_common = std::min<int32_t>(static_cast<int32_t>(m->cached_tokens.size()), n_prompt - 1);
    int32_t common = 0;
    while (common < max_common && m->cached_tokens[common] == tokens[common]) ++common;
    if (common > 0) {
        const bool trimmed = llama_memory_seq_rm(mem, 0, common, -1);
        if (!trimmed || llama_memory_seq_pos_max(mem, 0) != common - 1) {
            llama_memory_clear(mem, true);
            m->cached_tokens.clear();
            common = 0;
        }
    } else {
        llama_memory_clear(mem, true);
    }

    std::string output;
    std::vector<llama_token_data> candidates;
    int32_t produced = 0;
    const int32_t n_batch = static_cast<int32_t>(llama_n_batch(m->ctx));
    bool ok = true;
    for (int32_t off = common; off < n_prompt && ok; off += n_batch) {
        const int32_t n = std::min(n_batch, n_prompt - off);
        if (llama_decode(m->ctx, llama_batch_get_one(tokens.data() + off, n)) != 0) {
            if (m->cancel.load()) {
                set_err(err, err_len, "cancelled");
            } else {
                set_err(err, err_len, "prompt decode failed");
                decode_error = true;
            }
            ok = false;
        }
    }

    while (ok && produced < max_tokens) {
        if (m->cancel.load()) {
            set_err(err, err_len, "cancelled");
            ok = false;
            break;
        }
        llama_token tok;
        if (!sample_token(chain, grammar_sampler, greedy, m->ctx, candidates, tok)) {
            set_err(err, err_len, "sampling failed");
            ok = false;
            break;
        }
        if (llama_vocab_is_eog(vocab, tok)) break;
        char piece[256];
        int32_t n = llama_token_to_piece(vocab, tok, piece, sizeof piece, 0, false);
        if (n < 0) {
            std::vector<char> large_piece(static_cast<size_t>(-n));
            n = llama_token_to_piece(vocab, tok, large_piece.data(),
                                     static_cast<int32_t>(large_piece.size()), 0, false);
            if (n < 0) {
                set_err(err, err_len, "detokenization failed");
                ok = false;
                break;
            }
            output.append(large_piece.data(), n);
        } else {
            output.append(piece, n);
        }
        ++produced;
        if (produced % 16 == 0 && has_repetition_loop(output)) {
            log_warn("aborting generation early due to repetition loop at token=" + std::to_string(produced));
            set_err(err, err_len, "repetition loop detected");
            ok = false;
            break;
        }
        if (produced >= max_tokens) break;
        if (llama_decode(m->ctx, llama_batch_get_one(&tok, 1)) != 0) {
            if (m->cancel.load()) {
                set_err(err, err_len, "cancelled");
            } else {
                set_err(err, err_len, "decode failed");
                decode_error = true;
            }
            ok = false;
        }
    }
    if (chain) llama_sampler_free(chain);
    if (grammar_sampler) llama_sampler_free(grammar_sampler);
    if (!ok) {
        llama_memory_clear(mem, true);
        m->cached_tokens.clear();
        return nullptr;
    }

    char *result = static_cast<char *>(std::malloc(output.size() + 1));
    if (!result) {
        set_err(err, err_len, "out of memory");
        llama_memory_clear(mem, true);
        m->cached_tokens.clear();
        return nullptr;
    }
    std::memcpy(result, output.c_str(), output.size() + 1);
    m->cached_tokens = std::move(tokens);
    if (stats) {
        stats->prompt_tokens = n_prompt;
        stats->output_tokens = produced;
        stats->cached_prompt_tokens = common;
        stats->duration_ms = std::chrono::duration_cast<std::chrono::milliseconds>(
                                 std::chrono::steady_clock::now() - started).count();
    }
    return result;
}

static char *vl_generate_impl(vl_model *m, const char *system_prompt, const char *user_prompt,
                              const char *json_schema, int32_t max_tokens, float temperature,
                              vl_stats *stats, char *err, size_t err_len) {
    if (!m || !m->model || !m->ctx || !user_prompt || max_tokens <= 0) {
        set_err(err, err_len, "invalid arguments");
        return nullptr;
    }
    bool decode_error = false;
    char *out = vl_generate_attempt(m, system_prompt, user_prompt, json_schema, max_tokens, temperature, stats,
                                    decode_error, err, err_len);
    if (!out && decode_error && m->using_accel && !m->accel_fallback_done && !m->cancel.load()) {
        log_warn("accelerator decode failed on " + m->backend_info + "; reloading on CPU");
        char reload_err[256] = {0};
        if (reload_on_cpu(m, reload_err, sizeof reload_err)) {
            out = vl_generate_attempt(m, system_prompt, user_prompt, json_schema, max_tokens, temperature, stats,
                                      decode_error, err, err_len);
        }
    }
    return out;
}

/* A C++ exception must not unwind into the JNI or Swift frame, which cannot catch it. */
vl_model *vl_load(const char *path, int32_t n_ctx, int32_t n_threads, char *err, size_t err_len) {
    try {
        return vl_load_impl(path, n_ctx, n_threads, err, err_len);
    } catch (...) {
        set_err(err, err_len, "internal error while loading the model");
        return nullptr;
    }
}

char *vl_generate(vl_model *m, const char *system_prompt, const char *user_prompt,
                  const char *json_schema, int32_t max_tokens, float temperature,
                  vl_stats *stats, char *err, size_t err_len) {
    try {
        return vl_generate_impl(m, system_prompt, user_prompt, json_schema, max_tokens, temperature, stats, err,
                                err_len);
    } catch (...) {
        set_err(err, err_len, "internal error while generating");
        return nullptr;
    }
}

void vl_cancel(vl_model *m) {
    if (m) m->cancel.store(true);
}

void vl_reset_cancel(vl_model *m) {
    if (m) m->cancel.store(false);
}

void vl_free_string(char *s) { std::free(s); }

void vl_unload(vl_model *m) {
    if (!m) return;
    if (m->ctx) llama_free(m->ctx);
    if (m->model) llama_model_free(m->model);
    delete m;
}

}
