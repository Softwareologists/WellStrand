#ifndef PHR_LLM_H
#define PHR_LLM_H

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct vl_model vl_model;
typedef struct { int32_t prompt_tokens; int32_t output_tokens; int64_t duration_ms; int32_t cached_prompt_tokens; } vl_stats;

int vl_is_supported(void);
vl_model *vl_load(const char *path, int32_t n_ctx, int32_t n_threads, char *err, size_t err_len);
/* Returns a malloc'd UTF-8 string, or NULL with err filled. json_schema may be NULL for plain text. */
char *vl_generate(vl_model *model, const char *system_prompt, const char *user_prompt,
                  const char *json_schema, int32_t max_tokens, float temperature,
                  vl_stats *stats, char *err, size_t err_len);
/* Writes a short human-readable description of the active backend into buf; returns bytes written. */
size_t vl_backend_info(const vl_model *model, char *buf, size_t buf_len);
/*
 * Safe from any thread. Makes the running vl_generate on this model return NULL with err "cancelled", and keeps
 * doing so for every later vl_generate until vl_reset_cancel. vl_generate never clears the flag itself, so a cancel
 * that lands before a generation starts is not lost; the caller resets it before it checks for a pending cancel.
 */
void vl_cancel(vl_model *model);
void vl_reset_cancel(vl_model *model);
void vl_free_string(char *s);
void vl_unload(vl_model *model);

#ifdef __cplusplus
}
#endif

#endif
