// Stub for ABIs where llama.cpp is not built; reports no support instead of failing to link.
#include "phr_llm.h"

#include <cstdio>
#include <cstring>

namespace {
void set_err(char *err, size_t err_len, const char *msg) {
    if (err && err_len > 0) std::snprintf(err, err_len, "%s", msg);
}
}  // namespace

extern "C" {

int vl_is_supported(void) { return 0; }

vl_model *vl_load(const char *, int32_t, int32_t, char *err, size_t err_len) {
    set_err(err, err_len, "unsupported ABI");
    return nullptr;
}

char *vl_generate(vl_model *, const char *, const char *, const char *, int32_t, float, vl_stats *,
                  char *err, size_t err_len) {
    set_err(err, err_len, "unsupported ABI");
    return nullptr;
}

size_t vl_backend_info(const vl_model *, char *buf, size_t buf_len) {
    if (!buf || buf_len == 0) return 0;
    const int n = std::snprintf(buf, buf_len, "unsupported");
    if (n <= 0) return 0;
    return static_cast<size_t>(n) >= buf_len ? buf_len - 1 : static_cast<size_t>(n);
}

void vl_cancel(vl_model *) {}

void vl_reset_cancel(vl_model *) {}

void vl_free_string(char *) {}

void vl_unload(vl_model *) {}

}
