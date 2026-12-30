#if defined(__ANDROID__)

#include <jni.h>
#include <pthread.h>
#include <string.h>

#include "jni_bridge.h"
#include "_cgo_export.h"

static JavaVM* g_vm = NULL;
static jclass g_core_class = NULL;
static jmethodID g_m_on_protect = NULL;
static jmethodID g_m_on_resolve_uid_raw = NULL;
static jmethodID g_m_on_resolve_package = NULL;
static jmethodID g_m_on_quick_setup_result = NULL;
static jmethodID g_m_on_invoke_result = NULL;
static jmethodID g_m_on_event = NULL;
static pthread_key_t g_env_key;
static int g_env_key_ready = 0;

static void detach_current_thread(void* value) {
    (void)value;
    if (g_vm != NULL) {
        (*g_vm)->DetachCurrentThread(g_vm);
    }
}

static JNIEnv* acquire_env(void) {
    if (g_vm == NULL || g_core_class == NULL) {
        return NULL;
    }
    JNIEnv* env = NULL;
    jint rc = (*g_vm)->GetEnv(g_vm, (void**)&env, JNI_VERSION_1_6);
    if (rc == JNI_OK) {
        return env;
    }
    if (rc == JNI_EDETACHED) {
        if ((*g_vm)->AttachCurrentThread(g_vm, &env, NULL) != JNI_OK) {
            return NULL;
        }
        if (g_env_key_ready) {
            pthread_setspecific(g_env_key, (void*)1);
        }
        return env;
    }
    return NULL;
}

static void clear_pending_exception(JNIEnv* env) {
    if ((*env)->ExceptionCheck(env)) {
        (*env)->ExceptionClear(env);
    }
}

void clash_call_reply(uintptr_t cb, int64_t ctx, uint64_t req_id, uint8_t* data, int32_t len) {
    if (cb == 0) {
        if (data != NULL) {
            free(data);
        }
        return;
    }
    ((clash_reply_cb_t)cb)(ctx, req_id, data, len);
}

void clash_call_event(uintptr_t cb, int64_t ctx, uint8_t* data, int32_t len) {
    if (cb == 0) {
        if (data != NULL) {
            free(data);
        }
        return;
    }
    ((clash_event_cb_t)cb)(ctx, data, len);
}

void clash_call_stats(uintptr_t cb, const uint8_t* data, size_t len) {
    if (cb == 0 || data == NULL || len == 0) {
        return;
    }
    ((clash_stats_cb_t)cb)(data, len);
}

int32_t clash_jni_protect(int32_t fd) {
    JNIEnv* env = acquire_env();
    if (env == NULL || g_m_on_protect == NULL) {
        return 0;
    }
    jboolean ok = (*env)->CallStaticBooleanMethod(env, g_core_class, g_m_on_protect, (jint)fd);
    if ((*env)->ExceptionCheck(env)) {
        (*env)->ExceptionClear(env);
        return 0;
    }
    return ok ? 1 : 0;
}

int32_t clash_jni_resolve_uid_raw(
    int32_t proto,
    int64_t src_hi,
    int64_t src_lo,
    int32_t src_len,
    int32_t src_port,
    int64_t dst_hi,
    int64_t dst_lo,
    int32_t dst_len,
    int32_t dst_port
) {
    JNIEnv* env = acquire_env();
    if (env == NULL || g_m_on_resolve_uid_raw == NULL) {
        return -1;
    }
    jint uid = (*env)->CallStaticIntMethod(
        env,
        g_core_class,
        g_m_on_resolve_uid_raw,
        (jint)proto,
        (jlong)src_hi,
        (jlong)src_lo,
        (jint)src_len,
        (jint)src_port,
        (jlong)dst_hi,
        (jlong)dst_lo,
        (jint)dst_len,
        (jint)dst_port
    );
    if ((*env)->ExceptionCheck(env)) {
        (*env)->ExceptionClear(env);
        return -1;
    }
    return (int32_t)uid;
}

int32_t clash_jni_resolve_package(int32_t uid, char* out_buf, int32_t out_cap) {
    if (out_buf == NULL || out_cap <= 1) {
        return 0;
    }
    out_buf[0] = '\0';
    JNIEnv* env = acquire_env();
    if (env == NULL || g_m_on_resolve_package == NULL) {
        return 0;
    }
    jstring jpkg = (jstring)(*env)->CallStaticObjectMethod(
        env,
        g_core_class,
        g_m_on_resolve_package,
        (jint)uid
    );
    if ((*env)->ExceptionCheck(env)) {
        (*env)->ExceptionClear(env);
        return 0;
    }
    if (jpkg == NULL) {
        return 0;
    }
    jsize utf_len = (*env)->GetStringUTFLength(env, jpkg);
    const char* chars = (*env)->GetStringUTFChars(env, jpkg, NULL);
    int32_t written = 0;
    if (chars != NULL) {
        int32_t copy_len = utf_len < (out_cap - 1) ? utf_len : (out_cap - 1);
        if (copy_len > 0) {
            memcpy(out_buf, chars, (size_t)copy_len);
        }
        out_buf[copy_len] = '\0';
        written = copy_len;
        (*env)->ReleaseStringUTFChars(env, jpkg, chars);
    }
    (*env)->DeleteLocalRef(env, jpkg);
    return written;
}

void clash_jni_on_quick_setup_result(int64_t req_id, const uint8_t* data, int32_t len) {
    JNIEnv* env = acquire_env();
    if (env == NULL || g_m_on_quick_setup_result == NULL) {
        return;
    }
    jbyteArray jbytes = NULL;
    if (len > 0 && data != NULL) {
        jbytes = (*env)->NewByteArray(env, (jsize)len);
        if (jbytes != NULL) {
            (*env)->SetByteArrayRegion(env, jbytes, 0, (jsize)len, (const jbyte*)data);
        } else {
            clear_pending_exception(env);
        }
    }
    (*env)->CallStaticVoidMethod(
        env,
        g_core_class,
        g_m_on_quick_setup_result,
        (jlong)req_id,
        jbytes
    );
    clear_pending_exception(env);
    if (jbytes != NULL) {
        (*env)->DeleteLocalRef(env, jbytes);
    }
}

void clash_jni_on_invoke_result(int64_t req_id, const uint8_t* data, int32_t len) {
    JNIEnv* env = acquire_env();
    if (env == NULL || g_m_on_invoke_result == NULL) {
        return;
    }
    jbyteArray jbytes = NULL;
    if (len > 0 && data != NULL) {
        jbytes = (*env)->NewByteArray(env, (jsize)len);
        if (jbytes != NULL) {
            (*env)->SetByteArrayRegion(env, jbytes, 0, (jsize)len, (const jbyte*)data);
        } else {
            clear_pending_exception(env);
        }
    }
    (*env)->CallStaticVoidMethod(
        env,
        g_core_class,
        g_m_on_invoke_result,
        (jlong)req_id,
        jbytes
    );
    clear_pending_exception(env);
    if (jbytes != NULL) {
        (*env)->DeleteLocalRef(env, jbytes);
    }
}

void clash_jni_on_event(const uint8_t* data, int32_t len) {
    JNIEnv* env = acquire_env();
    if (env == NULL || g_m_on_event == NULL) {
        return;
    }
    jbyteArray jbytes = NULL;
    if (len > 0 && data != NULL) {
        jbytes = (*env)->NewByteArray(env, (jsize)len);
        if (jbytes == NULL) {
            clear_pending_exception(env);
            return;
        }
        (*env)->SetByteArrayRegion(env, jbytes, 0, (jsize)len, (const jbyte*)data);
    }
    (*env)->CallStaticVoidMethod(
        env,
        g_core_class,
        g_m_on_event,
        jbytes
    );
    clear_pending_exception(env);
    if (jbytes != NULL) {
        (*env)->DeleteLocalRef(env, jbytes);
    }
}

static jboolean JNICALL native_start_tun(
    JNIEnv* env,
    jclass clazz,
    jint fd,
    jstring jstack,
    jstring jaddress,
    jstring jdns,
    jstring joptions
) {
    (void)clazz;
    const char* stack = jstack != NULL ? (*env)->GetStringUTFChars(env, jstack, NULL) : "";
    const char* address = jaddress != NULL ? (*env)->GetStringUTFChars(env, jaddress, NULL) : "";
    const char* dns = jdns != NULL ? (*env)->GetStringUTFChars(env, jdns, NULL) : "";
    const char* options = joptions != NULL ? (*env)->GetStringUTFChars(env, joptions, NULL) : "";

    int32_t ok = goStartTun(
        (int32_t)fd,
        stack != NULL ? (char*)stack : "",
        address != NULL ? (char*)address : "",
        dns != NULL ? (char*)dns : "",
        options != NULL ? (char*)options : ""
    );

    if (jstack != NULL && stack != NULL) {
        (*env)->ReleaseStringUTFChars(env, jstack, stack);
    }
    if (jaddress != NULL && address != NULL) {
        (*env)->ReleaseStringUTFChars(env, jaddress, address);
    }
    if (jdns != NULL && dns != NULL) {
        (*env)->ReleaseStringUTFChars(env, jdns, dns);
    }
    if (joptions != NULL && options != NULL) {
        (*env)->ReleaseStringUTFChars(env, joptions, options);
    }
    return ok ? JNI_TRUE : JNI_FALSE;
}

static void JNICALL native_stop_tun(JNIEnv* env, jclass clazz) {
    (void)env;
    (void)clazz;
    goStopTun();
}

static void JNICALL native_start_listener(JNIEnv* env, jclass clazz) {
    (void)env;
    (void)clazz;
    goStartListener();
}

static void JNICALL native_stop_listener(JNIEnv* env, jclass clazz) {
    (void)env;
    (void)clazz;
    goStopListener();
}

static void JNICALL native_set_event_listener(JNIEnv* env, jclass clazz) {
    (void)env;
    (void)clazz;
    goSetEventListener();
}

static void JNICALL native_clear_event_listener(JNIEnv* env, jclass clazz) {
    (void)env;
    (void)clazz;
    goClearEventListener();
}

static void JNICALL native_force_gc(JNIEnv* env, jclass clazz) {
    (void)env;
    (void)clazz;
    goForceGC();
}

static void JNICALL native_update_dns(JNIEnv* env, jclass clazz, jstring jvalue) {
    (void)clazz;
    const char* value = jvalue != NULL ? (*env)->GetStringUTFChars(env, jvalue, NULL) : "";
    goUpdateDns(value != NULL ? (char*)value : "");
    if (jvalue != NULL && value != NULL) {
        (*env)->ReleaseStringUTFChars(env, jvalue, value);
    }
}

static void JNICALL native_reset_network(JNIEnv* env, jclass clazz) {
    (void)env;
    (void)clazz;
    goResetNetwork();
}

static void JNICALL native_invalidate_package_cache(JNIEnv* env, jclass clazz) {
    (void)env;
    (void)clazz;
    goInvalidatePackageCache();
}

static void JNICALL native_set_memory_budget(JNIEnv* env, jclass clazz, jlong limit_bytes) {
    (void)env;
    (void)clazz;
    goSetMemoryBudget((int64_t)limit_bytes);
}

static jboolean JNICALL native_get_total_traffic(JNIEnv* env, jclass clazz, jlongArray out) {
    (void)clazz;
    if (out == NULL || (*env)->GetArrayLength(env, out) < 2) {
        return JNI_FALSE;
    }
    int64_t pair[2] = {0, 0};
    goGetTotalTrafficPair(&pair[0], &pair[1]);
    jlong jpair[2] = {(jlong)pair[0], (jlong)pair[1]};
    (*env)->SetLongArrayRegion(env, out, 0, 2, jpair);
    return JNI_TRUE;
}

static jboolean JNICALL native_get_traffic(JNIEnv* env, jclass clazz, jlongArray out) {
    (void)clazz;
    if (out == NULL || (*env)->GetArrayLength(env, out) < 2) {
        return JNI_FALSE;
    }
    int64_t pair[2] = {0, 0};
    goGetTrafficPair(&pair[0], &pair[1]);
    jlong jpair[2] = {(jlong)pair[0], (jlong)pair[1]};
    (*env)->SetLongArrayRegion(env, out, 0, 2, jpair);
    return JNI_TRUE;
}

static jstring JNICALL native_get_traffic_json(JNIEnv* env, jclass clazz) {
    (void)clazz;
    char* json = goGetTrafficJSON();
    if (json == NULL) {
        return (*env)->NewStringUTF(env, "");
    }
    jstring result = (*env)->NewStringUTF(env, json);
    free(json);
    return result;
}

static jstring JNICALL native_get_total_traffic_json(JNIEnv* env, jclass clazz) {
    (void)clazz;
    char* json = goGetTotalTrafficJSON();
    if (json == NULL) {
        return (*env)->NewStringUTF(env, "");
    }
    jstring result = (*env)->NewStringUTF(env, json);
    free(json);
    return result;
}

static void JNICALL native_quick_setup(
    JNIEnv* env,
    jclass clazz,
    jlong req_id,
    jstring jinit,
    jstring jsetup
) {
    (void)clazz;
    const char* init_str = jinit != NULL ? (*env)->GetStringUTFChars(env, jinit, NULL) : "";
    const char* setup_str = jsetup != NULL ? (*env)->GetStringUTFChars(env, jsetup, NULL) : "";
    goQuickSetup(
        (int64_t)req_id,
        init_str != NULL ? (char*)init_str : "",
        setup_str != NULL ? (char*)setup_str : ""
    );
    if (jinit != NULL && init_str != NULL) {
        (*env)->ReleaseStringUTFChars(env, jinit, init_str);
    }
    if (jsetup != NULL && setup_str != NULL) {
        (*env)->ReleaseStringUTFChars(env, jsetup, setup_str);
    }
}

static void JNICALL native_invoke_method_bytes(
    JNIEnv* env,
    jclass clazz,
    jlong req_id,
    jbyteArray jdata
) {
    (void)clazz;
    if (jdata == NULL) {
        goInvokeMethodBytes((int64_t)req_id, NULL, 0);
        return;
    }
    jsize len = (*env)->GetArrayLength(env, jdata);
    jbyte* bytes = len > 0 ? (*env)->GetByteArrayElements(env, jdata, NULL) : NULL;
    goInvokeMethodBytes((int64_t)req_id, (uint8_t*)bytes, (int32_t)len);
    if (bytes != NULL) {
        (*env)->ReleaseByteArrayElements(env, jdata, bytes, JNI_ABORT);
    }
}

static const JNINativeMethod kNativeMethods[] = {
    {"nativeStartTun", "(ILjava/lang/String;Ljava/lang/String;Ljava/lang/String;Ljava/lang/String;)Z", (void*)native_start_tun},
    {"nativeStopTun", "()V", (void*)native_stop_tun},
    {"nativeStartListener", "()V", (void*)native_start_listener},
    {"nativeStopListener", "()V", (void*)native_stop_listener},
    {"nativeSetEventListener", "()V", (void*)native_set_event_listener},
    {"nativeClearEventListener", "()V", (void*)native_clear_event_listener},
    {"nativeForceGC", "()V", (void*)native_force_gc},
    {"nativeUpdateDns", "(Ljava/lang/String;)V", (void*)native_update_dns},
    {"nativeResetNetwork", "()V", (void*)native_reset_network},
    {"nativeInvalidatePackageCache", "()V", (void*)native_invalidate_package_cache},
    {"nativeSetMemoryBudget", "(J)V", (void*)native_set_memory_budget},
    {"nativeGetTotalTraffic", "([J)Z", (void*)native_get_total_traffic},
    {"nativeGetTraffic", "([J)Z", (void*)native_get_traffic},
    {"nativeGetTrafficJson", "()Ljava/lang/String;", (void*)native_get_traffic_json},
    {"nativeGetTotalTrafficJson", "()Ljava/lang/String;", (void*)native_get_total_traffic_json},
    {"nativeQuickSetup", "(JLjava/lang/String;Ljava/lang/String;)V", (void*)native_quick_setup},
    {"nativeInvokeMethodBytes", "(J[B)V", (void*)native_invoke_method_bytes},
};

JNIEXPORT jint JNICALL JNI_OnLoad(JavaVM* vm, void* reserved) {
    (void)reserved;
    g_vm = vm;
    if (pthread_key_create(&g_env_key, detach_current_thread) == 0) {
        g_env_key_ready = 1;
    }
    JNIEnv* env = NULL;
    if ((*vm)->GetEnv(vm, (void**)&env, JNI_VERSION_1_6) != JNI_OK) {
        return JNI_ERR;
    }
    jclass local = (*env)->FindClass(env, "com/follow/clash/core/Core");
    if (local == NULL) {
        clear_pending_exception(env);
        return JNI_ERR;
    }
    g_core_class = (jclass)(*env)->NewGlobalRef(env, local);
    (*env)->DeleteLocalRef(env, local);
    if (g_core_class == NULL) {
        return JNI_ERR;
    }
    g_m_on_protect = (*env)->GetStaticMethodID(env, g_core_class, "onProtect", "(I)Z");
    g_m_on_resolve_uid_raw = (*env)->GetStaticMethodID(env, g_core_class, "onResolveUidRaw", "(IJJIIJJII)I");
    g_m_on_resolve_package = (*env)->GetStaticMethodID(env, g_core_class, "onResolvePackage", "(I)Ljava/lang/String;");
    g_m_on_quick_setup_result = (*env)->GetStaticMethodID(env, g_core_class, "onQuickSetupResult", "(J[B)V");
    g_m_on_invoke_result = (*env)->GetStaticMethodID(env, g_core_class, "onInvokeResult", "(J[B)V");
    g_m_on_event = (*env)->GetStaticMethodID(env, g_core_class, "onEvent", "([B)V");
    if (g_m_on_protect == NULL ||
        g_m_on_resolve_uid_raw == NULL ||
        g_m_on_resolve_package == NULL ||
        g_m_on_quick_setup_result == NULL ||
        g_m_on_invoke_result == NULL ||
        g_m_on_event == NULL) {
        clear_pending_exception(env);
        return JNI_ERR;
    }
    if ((*env)->RegisterNatives(
            env,
            g_core_class,
            kNativeMethods,
            (jint)(sizeof(kNativeMethods) / sizeof(kNativeMethods[0]))
        ) != JNI_OK) {
        clear_pending_exception(env);
        return JNI_ERR;
    }
    return JNI_VERSION_1_6;
}

#endif
