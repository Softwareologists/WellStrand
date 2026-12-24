// C API over llama.cpp for on-device extraction. Never logs prompt or output text.
#include "phr_llm.h"

#include <algorithm>
#include <atomic>
#include <chrono>
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <mutex>
#include <string>
#include <vector>

#include "llama.h"
#include "ggml-backend.h"
#ifdef GGML_BACKEND_DL
#include <dlfcn.h>
#endif
#ifdef __ANDROID__
#include <android/log.h>
#endif
#include "json-schema-to-grammar.h"
#include <nlohmann/json.hpp>

struct vl_model {
    llama_model *model = nullptr;
    llama_context *ctx = nullptr;
    int32_t n_ctx = 0;
    std::atomic<bool> cancel{false};
};

namespace {

void set_err(char *err, size_t err_len, const std::string &msg) {
    if (err && err_len > 0) std::snprintf(err, err_len, "%s", msg.c_str());
}

void quiet_log(ggml_log_level level, const char *text, void *) {
    if (level >= GGML_LOG_LEVEL_WARN && level != GGML_LOG_LEVEL_CONT) std::fputs(text, stderr);
}

#ifdef GGML_BACKEND_DL
void log_info(const std::string &msg) {
#ifdef __ANDROID__
    __android_log_print(ANDROID_LOG_INFO, "PhrLlm", "%s", msg.c_str());
#else
    std::fprintf(stderr, "PhrLlm: %s\n", msg.c_str());
#endif
}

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
#endif

std::string g_backend_error;

void init_backend_once() {
    static std::once_flag once;
    std::call_once(once, [] {
        llama_log_set(quiet_log, nullptr);
#ifdef GGML_BACKEND_DL
        std::string last_error;
        const std::string variant = load_best_cpu_variant(last_error);
        if (variant.empty()) {
            g_backend_error = "no CPU backend library could be loaded";
            if (!last_error.empty()) g_backend_error += ": " + last_error;
            return;
        }
        log_info("cpu backend variant=" + variant);
#endif
        llama_backend_init();
    });
}

void erase_all(std::string &text, const std::string &needle) {
    if (needle.empty()) return;
    for (size_t pos = text.find(needle); pos != std::string::npos; pos = text.find(needle)) {
        text.erase(pos, needle.size());
    }
}

/* The prompt is tokenized with special tokens parsed, so report text must not carry their spellings. */
std::string strip_special_tokens(const std::string &input, const llama_vocab *vocab) {
    static const char *const kKnown[] = {"<|im_start|>", "<|im_end|>", "<start_of_turn>", "<end_of_turn>",
                                         "<|endoftext|>"};
    std::vector<std::string> needles(std::begin(kKnown), std::end(kKnown));
    const int32_t n_vocab = llama_vocab_n_tokens(vocab);
    for (llama_token tok = 0; tok < n_vocab; ++tok) {
        if (!llama_vocab_is_control(vocab, tok)) continue;
        const char *text = llama_vocab_get_text(vocab, tok);
        if (text && *text) needles.emplace_back(text);
    }
    std::string out = input;
    size_t before;
    do {
        before = out.size();
        for (const auto &needle : needles) erase_all(out, needle);
    } while (out.size() != before);
    return out;
}

/* Uses the model's own template; ChatML when it has none or llama.cpp cannot apply it. */
std::string build_prompt(const llama_model *model, const char *system_prompt, const char *user_prompt) {
    const llama_vocab *vocab = llama_model_get_vocab(model);
    const std::string system_clean = system_prompt ? strip_special_tokens(system_prompt, vocab) : std::string();
    const std::string user_clean = strip_special_tokens(user_prompt, vocab);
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

/*
 * Samples from the chain first and checks only the chosen token against the grammar, as llama.cpp's
 * common_sampler_sample does. Only a rejected token costs a grammar pass over the full vocabulary.
 * The chain accepts the sampled token itself; the grammar sampler is accepted here. `candidates` is a
 * caller-owned buffer reused across tokens. Returns false when the logits or the selection are unusable.
 */
bool sample_token(llama_sampler *chain, llama_sampler *grammar, llama_context *ctx,
                  std::vector<llama_token_data> &candidates, llama_token &tok) {
    if (!grammar) {
        tok = llama_sampler_sample(chain, ctx, -1);
        return true;
    }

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

}  // namespace

extern "C" {

int vl_is_supported(void) { return 1; }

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

    llama_model_params mp = llama_model_default_params();
    mp.n_gpu_layers = 0;
    llama_model *model = llama_model_load_from_file(path, mp);
    if (!model) {
        set_err(err, err_len, "failed to load model file");
        return nullptr;
    }

    llama_context_params cp = llama_context_default_params();
    cp.n_ctx = static_cast<uint32_t>(n_ctx);
    cp.n_batch = std::min<uint32_t>(cp.n_ctx, 512);
    cp.n_threads = n_threads > 0 ? n_threads : 1;
    cp.n_threads_batch = cp.n_threads;
    llama_context *ctx = llama_init_from_model(model, cp);
    if (!ctx) {
        llama_model_free(model);
        set_err(err, err_len, "failed to create context");
        return nullptr;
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
    llama_set_abort_callback(
        ctx, [](void *flag) { return static_cast<std::atomic<bool> *>(flag)->load(); }, &handle->cancel);
    return handle;
}

static char *vl_generate_impl(vl_model *m, const char *system_prompt, const char *user_prompt,
                              const char *json_schema, int32_t max_tokens, float temperature,
                       vl_stats *stats, char *err, size_t err_len) {
    if (!m || !user_prompt || max_tokens <= 0) {
        set_err(err, err_len, "invalid arguments");
        return nullptr;
    }
    const auto started = std::chrono::steady_clock::now();
    if (stats) *stats = {0, 0, 0};

    const llama_vocab *vocab = llama_model_get_vocab(m->model);
    llama_memory_clear(llama_get_memory(m->ctx), true);

    const std::string prompt = build_prompt(m->model, system_prompt, user_prompt);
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

    llama_sampler *chain = llama_sampler_chain_init(llama_sampler_chain_default_params());
    llama_sampler *grammar_sampler = nullptr;
    if (json_schema) {
        std::string grammar;
        try {
            grammar = json_schema_to_grammar(nlohmann::ordered_json::parse(json_schema));
        } catch (const std::exception &) {
            llama_sampler_free(chain);
            set_err(err, err_len, "invalid JSON schema");
            return nullptr;
        }
        llama_sampler *g = llama_sampler_init_grammar(vocab, grammar.c_str(), "root");
        if (!g) {
            llama_sampler_free(chain);
            set_err(err, err_len, "grammar rejected");
            return nullptr;
        }
        grammar_sampler = g;
    }
    if (temperature <= 0.0f) {
        llama_sampler_chain_add(chain, llama_sampler_init_greedy());
    } else {
        llama_sampler_chain_add(chain, llama_sampler_init_temp(temperature));
        llama_sampler_chain_add(chain, llama_sampler_init_dist(LLAMA_DEFAULT_SEED));
    }

    std::string output;
    std::vector<llama_token_data> candidates;
    int32_t produced = 0;
    const int32_t n_batch = static_cast<int32_t>(llama_n_batch(m->ctx));
    bool ok = true;
    for (int32_t off = 0; off < n_prompt && ok; off += n_batch) {
        const int32_t n = std::min(n_batch, n_prompt - off);
        if (llama_decode(m->ctx, llama_batch_get_one(tokens.data() + off, n)) != 0) {
            set_err(err, err_len, m->cancel.load() ? "cancelled" : "prompt decode failed");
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
        if (!sample_token(chain, grammar_sampler, m->ctx, candidates, tok)) {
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
        if (produced >= max_tokens) break;
        if (llama_decode(m->ctx, llama_batch_get_one(&tok, 1)) != 0) {
            set_err(err, err_len, m->cancel.load() ? "cancelled" : "decode failed");
            ok = false;
        }
    }
    llama_sampler_free(chain);
    llama_sampler_free(grammar_sampler);
    if (!ok) return nullptr;

    char *result = static_cast<char *>(std::malloc(output.size() + 1));
    if (!result) {
        set_err(err, err_len, "out of memory");
        return nullptr;
    }
    std::memcpy(result, output.c_str(), output.size() + 1);
    if (stats) {
        stats->prompt_tokens = n_prompt;
        stats->output_tokens = produced;
        stats->duration_ms = std::chrono::duration_cast<std::chrono::milliseconds>(
                                 std::chrono::steady_clock::now() - started).count();
    }
    return result;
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
    llama_free(m->ctx);
    llama_model_free(m->model);
    delete m;
}

}
