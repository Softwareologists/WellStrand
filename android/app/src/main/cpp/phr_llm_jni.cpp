// JNI glue for LlmNative. Strings cross as UTF-8 byte arrays because JNI's modified UTF-8 mangles 4-byte characters.
#include <jni.h>

#include <cstdlib>
#include <cstring>

#include "phr_llm.h"

namespace {

constexpr size_t kErrLen = 256;

// Owns a NUL-terminated copy of a Java byte array. Avoids std::string so the 32-bit stub library links no libc++.
struct CString {
    char *data;
    bool alloc_failed;
    CString(JNIEnv *env, jbyteArray bytes) : data(nullptr), alloc_failed(false) {
        if (!bytes) return;
        const jsize n = env->GetArrayLength(bytes);
        if (env->ExceptionCheck()) {
            alloc_failed = true;
            return;
        }
        data = static_cast<char *>(std::calloc(static_cast<size_t>(n) + 1, 1));
        if (!data) {
            alloc_failed = true;
            return;
        }
        if (n > 0) {
            env->GetByteArrayRegion(bytes, 0, n, reinterpret_cast<jbyte *>(data));
            if (env->ExceptionCheck()) alloc_failed = true;
        }
    }
    ~CString() { std::free(data); }
    CString(const CString &) = delete;
    CString &operator=(const CString &) = delete;
    bool ok() const { return !alloc_failed; }
    const char *get() const { return data ? data : ""; }
};

void throw_illegal_state(JNIEnv *env, const char *message) {
    if (env->ExceptionCheck()) return;
    jclass cls = env->FindClass("java/lang/IllegalStateException");
    if (cls) env->ThrowNew(cls, message);
}

}  // namespace

extern "C" {

JNIEXPORT jboolean JNICALL
Java_tech_softwareologists_phr_LlmNative_isSupported(JNIEnv *, jclass) {
    return vl_is_supported() ? JNI_TRUE : JNI_FALSE;
}

JNIEXPORT jlong JNICALL
Java_tech_softwareologists_phr_LlmNative_load(JNIEnv *env, jclass, jbyteArray path, jint nCtx, jint threads) {
    const CString p(env, path);
    if (!p.ok()) {
        throw_illegal_state(env, "out of memory");
        return 0;
    }
    char err[kErrLen] = {0};
    vl_model *model = vl_load(p.get(), nCtx, threads, err, sizeof err);
    if (!model) {
        throw_illegal_state(env, err);
        return 0;
    }
    return reinterpret_cast<jlong>(model);
}

JNIEXPORT jbyteArray JNICALL
Java_tech_softwareologists_phr_LlmNative_generate(JNIEnv *env, jclass, jlong handle, jbyteArray system,
                                                       jbyteArray user, jbyteArray schema, jint maxTokens,
                                                       jfloat temperature, jlongArray stats) {
    const CString sys(env, system);
    const CString usr(env, user);
    const CString sch(env, schema);
    if (!sys.ok() || !usr.ok() || !sch.ok()) {
        throw_illegal_state(env, "out of memory");
        return nullptr;
    }
    char err[kErrLen] = {0};
    vl_stats s = {0, 0, 0, 0};
    char *out = vl_generate(reinterpret_cast<vl_model *>(handle), sys.get(), usr.get(),
                            schema ? sch.get() : nullptr, maxTokens, temperature, &s, err, sizeof err);
    if (!out) {
        throw_illegal_state(env, err);
        return nullptr;
    }
    const jsize n = static_cast<jsize>(std::strlen(out));
    jbyteArray result = env->NewByteArray(n);
    if (!result || env->ExceptionCheck()) {
        vl_free_string(out);
        return nullptr;
    }
    if (n > 0) {
        env->SetByteArrayRegion(result, 0, n, reinterpret_cast<const jbyte *>(out));
    }
    vl_free_string(out);
    if (env->ExceptionCheck()) return nullptr;
    if (stats) {
        const jsize stats_len = env->GetArrayLength(stats);
        if (stats_len >= 4) {
            const jlong values[4] = {s.prompt_tokens, s.output_tokens, s.duration_ms, s.cached_prompt_tokens};
            env->SetLongArrayRegion(stats, 0, 4, values);
        } else if (stats_len >= 3) {
            const jlong values[3] = {s.prompt_tokens, s.output_tokens, s.duration_ms};
            env->SetLongArrayRegion(stats, 0, 3, values);
        }
    }
    return result;
}

JNIEXPORT jstring JNICALL
Java_tech_softwareologists_phr_LlmNative_backendInfo(JNIEnv *env, jclass, jlong handle) {
    char buf[256] = {0};
    vl_backend_info(reinterpret_cast<const vl_model *>(handle), buf, sizeof buf);
    return env->NewStringUTF(buf);
}

JNIEXPORT void JNICALL
Java_tech_softwareologists_phr_LlmNative_cancel(JNIEnv *, jclass, jlong handle) {
    vl_cancel(reinterpret_cast<vl_model *>(handle));
}

JNIEXPORT void JNICALL
Java_tech_softwareologists_phr_LlmNative_resetCancel(JNIEnv *, jclass, jlong handle) {
    vl_reset_cancel(reinterpret_cast<vl_model *>(handle));
}

JNIEXPORT void JNICALL
Java_tech_softwareologists_phr_LlmNative_unload(JNIEnv *, jclass, jlong handle) {
    vl_unload(reinterpret_cast<vl_model *>(handle));
}

}
