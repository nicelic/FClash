#include <android/log.h>
#include <dlfcn.h>
#include <jni.h>
#include <pthread.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

#include <atomic>
#include <mutex>
#include <string>

#define LOG_TAG "ConcordJni"
#define LOGE(...) __android_log_print(ANDROID_LOG_ERROR, LOG_TAG, __VA_ARGS__)

struct ConcordPlatformHost {
    void* context;
    bool (*protect)(void* context, int32_t fd);
    int32_t (*resolve_uid)(void* context, int32_t protocol, const char* source, const char* target);
    size_t (*resolve_package)(void* context, int32_t uid, uint8_t* buffer, size_t capacity);
    void (*release)(void* context);
};

using ConcordThreadHook = void (*)(void* context);
using ConcordDeliver = bool (*)(void* context, const uint8_t* data, size_t len);
using ConcordRelease = void (*)(void* context);

using FnConcordStart = int32_t (*)(ConcordThreadHook, void*);
using FnConcordSetPlatformHost = int32_t (*)(const ConcordPlatformHost*);
using FnConcordAdoptFd = uint64_t (*)(int32_t);
using FnConcordOpenCallback = uint64_t (*)(ConcordDeliver, void*, ConcordRelease);
using FnConcordSend = int32_t (*)(uint64_t, const uint8_t*, size_t);
using FnConcordClose = void (*)(uint64_t);

namespace {

JavaVM* g_vm = nullptr;
jclass g_class = nullptr;
jmethodID g_on_protect = nullptr;
jmethodID g_on_resolve_uid = nullptr;
jmethodID g_on_resolve_package = nullptr;
jmethodID g_on_traffic_totals = nullptr;

pthread_key_t g_thread_key;
pthread_once_t g_thread_key_once = PTHREAD_ONCE_INIT;

std::mutex g_mu;
void* g_lib = nullptr;
FnConcordStart fn_start = nullptr;
FnConcordSetPlatformHost fn_set_host = nullptr;
FnConcordAdoptFd fn_adopt_fd = nullptr;
FnConcordOpenCallback fn_open_callback = nullptr;
FnConcordSend fn_send = nullptr;
FnConcordClose fn_close = nullptr;
std::atomic<uint64_t> g_internal_session{0};
std::atomic<uint64_t> g_traffic_sub{0};
std::atomic<uint64_t> g_next_rpc_id{1000};
std::atomic<bool> g_started{false};

void detach_current_thread(void* value) {
    if (value != nullptr && g_vm != nullptr) {
        g_vm->DetachCurrentThread();
    }
}

void init_thread_key() {
    pthread_key_create(&g_thread_key, detach_current_thread);
}

JNIEnv* ensure_jni_env() {
    if (g_vm == nullptr) {
        return nullptr;
    }
    JNIEnv* env = nullptr;
    if (g_vm->GetEnv(reinterpret_cast<void**>(&env), JNI_VERSION_1_6) == JNI_OK) {
        return env;
    }
    if (g_vm->AttachCurrentThread(&env, nullptr) != JNI_OK) {
        return nullptr;
    }
    pthread_once(&g_thread_key_once, init_thread_key);
    pthread_setspecific(g_thread_key, reinterpret_cast<void*>(1));
    return env;
}

void on_rust_thread_start(void*) {
    ensure_jni_env();
}

bool host_protect(void*, int32_t fd) {
    JNIEnv* env = ensure_jni_env();
    if (env == nullptr || g_class == nullptr || g_on_protect == nullptr) {
        return false;
    }
    jboolean ok = env->CallStaticBooleanMethod(g_class, g_on_protect, static_cast<jint>(fd));
    if (env->ExceptionCheck()) {
        env->ExceptionClear();
        return false;
    }
    return ok == JNI_TRUE;
}

int32_t host_resolve_uid(void*, int32_t protocol, const char* source, const char* target) {
    JNIEnv* env = ensure_jni_env();
    if (env == nullptr || g_class == nullptr || g_on_resolve_uid == nullptr) {
        return -1;
    }
    jstring jsrc = env->NewStringUTF(source != nullptr ? source : "");
    jstring jdst = env->NewStringUTF(target != nullptr ? target : "");
    if (jsrc == nullptr || jdst == nullptr) {
        if (jsrc != nullptr) env->DeleteLocalRef(jsrc);
        if (jdst != nullptr) env->DeleteLocalRef(jdst);
        if (env->ExceptionCheck()) env->ExceptionClear();
        return -1;
    }
    jint uid = env->CallStaticIntMethod(
        g_class, g_on_resolve_uid, static_cast<jint>(protocol), jsrc, jdst);
    env->DeleteLocalRef(jsrc);
    env->DeleteLocalRef(jdst);
    if (env->ExceptionCheck()) {
        env->ExceptionClear();
        return -1;
    }
    return static_cast<int32_t>(uid);
}

size_t host_resolve_package(void*, int32_t uid, uint8_t* buffer, size_t capacity) {
    JNIEnv* env = ensure_jni_env();
    if (env == nullptr || g_class == nullptr || g_on_resolve_package == nullptr) {
        return 0;
    }
    jobject raw = env->CallStaticObjectMethod(g_class, g_on_resolve_package, static_cast<jint>(uid));
    if (env->ExceptionCheck()) {
        env->ExceptionClear();
        if (raw != nullptr) {
            env->DeleteLocalRef(raw);
        }
        return 0;
    }
    if (raw == nullptr) {
        return 0;
    }
    jstring jpkg = static_cast<jstring>(raw);
    const char* utf = env->GetStringUTFChars(jpkg, nullptr);
    size_t len = utf != nullptr ? strlen(utf) : 0;
    if (len > 0 && buffer != nullptr && len <= capacity) {
        memcpy(buffer, utf, len);
    }
    if (utf != nullptr) {
        env->ReleaseStringUTFChars(jpkg, utf);
    }
    env->DeleteLocalRef(jpkg);
    return len;
}

bool extract_int64_field(const std::string& json, const char* key, int64_t* out) {
    std::string needle = std::string("\"") + key + "\":";
    size_t pos = json.find(needle);
    if (pos == std::string::npos) {
        return false;
    }
    pos += needle.size();
    while (pos < json.size() && (json[pos] == ' ' || json[pos] == '\t')) {
        pos++;
    }
    char* end = nullptr;
    long long parsed = strtoll(json.c_str() + pos, &end, 10);
    if (end == json.c_str() + pos) {
        return false;
    }
    *out = static_cast<int64_t>(parsed);
    return true;
}

bool on_internal_message(void*, const uint8_t* data, size_t len) {
    if (data == nullptr || len == 0) {
        return true;
    }
    std::string msg(reinterpret_cast<const char*>(data), len);
    int64_t msg_id = 0;
    if (msg.find("\"method\":\"") == std::string::npos &&
        extract_int64_field(msg, "id", &msg_id) && msg_id == 100) {
        int64_t sub = 0;
        if (extract_int64_field(msg, "sub", &sub) && sub > 0) {
            g_traffic_sub.store(static_cast<uint64_t>(sub));
        }
        return true;
    }
    if (msg.find("\"totalUp\"") != std::string::npos) {
        int64_t total_up = 0;
        int64_t total_down = 0;
        if (extract_int64_field(msg, "totalUp", &total_up) &&
            extract_int64_field(msg, "totalDown", &total_down)) {
            JNIEnv* env = ensure_jni_env();
            if (env != nullptr && g_class != nullptr && g_on_traffic_totals != nullptr) {
                env->CallStaticVoidMethod(
                    g_class, g_on_traffic_totals,
                    static_cast<jlong>(total_up),
                    static_cast<jlong>(total_down));
                if (env->ExceptionCheck()) {
                    env->ExceptionClear();
                }
            }
        }
    }
    uint64_t sub = g_traffic_sub.load();
    if (sub > 0 && fn_send != nullptr &&
        msg.find("\"method\":\"") != std::string::npos &&
        msg.find("\"sub\":") != std::string::npos) {
        uint64_t session = g_internal_session.load();
        if (session > 0) {
            std::string credit =
                "{\"jsonrpc\":\"2.0\",\"method\":\"$/credit\",\"params\":{\"sub\":" +
                std::to_string(sub) + ",\"n\":1}}";
            fn_send(
                session,
                reinterpret_cast<const uint8_t*>(credit.data()),
                credit.size());
        }
    }
    return true;
}

bool load_symbols_locked() {
    if (g_lib != nullptr) {
        return true;
    }
    g_lib = dlopen("libconcord.so", RTLD_NOW | RTLD_GLOBAL);
    if (g_lib == nullptr) {
        LOGE("dlopen libconcord.so failed: %s", dlerror());
        return false;
    }
    fn_start = reinterpret_cast<FnConcordStart>(dlsym(g_lib, "concord_start"));
    fn_set_host =
        reinterpret_cast<FnConcordSetPlatformHost>(dlsym(g_lib, "concord_set_platform_host"));
    fn_adopt_fd = reinterpret_cast<FnConcordAdoptFd>(dlsym(g_lib, "concord_adopt_fd"));
    fn_open_callback =
        reinterpret_cast<FnConcordOpenCallback>(dlsym(g_lib, "concord_open_callback"));
    fn_send = reinterpret_cast<FnConcordSend>(dlsym(g_lib, "concord_send"));
    fn_close = reinterpret_cast<FnConcordClose>(dlsym(g_lib, "concord_close"));
    if (fn_start == nullptr || fn_set_host == nullptr || fn_adopt_fd == nullptr ||
        fn_open_callback == nullptr || fn_send == nullptr || fn_close == nullptr) {
        LOGE("missing required symbol in libconcord.so");
        return false;
    }
    return true;
}

void open_internal_session_locked() {
    if (g_internal_session.load() != 0 || fn_open_callback == nullptr || fn_send == nullptr) {
        return;
    }
    uint64_t session = fn_open_callback(on_internal_message, nullptr, nullptr);
    if (session == 0) {
        return;
    }
    g_internal_session.store(session);
    const char* hello =
        "{\"jsonrpc\":\"2.0\",\"id\":99,\"method\":\"core.hello\",\"params\":{\"protocol\":{\"min\":1,\"max\":1},\"client\":{\"name\":\"flclash-android-service\",\"version\":\"1\"}}}";
    fn_send(session, reinterpret_cast<const uint8_t*>(hello), strlen(hello));
    const char* watch =
        "{\"jsonrpc\":\"2.0\",\"id\":100,\"method\":\"traffic.watch\",\"params\":{\"intervalMs\":1000,\"credit\":4}}";
    fn_send(session, reinterpret_cast<const uint8_t*>(watch), strlen(watch));
}

}  // namespace

extern "C" {

JNIEXPORT jint JNICALL JNI_OnLoad(JavaVM* vm, void*) {
    g_vm = vm;
    JNIEnv* env = nullptr;
    if (vm->GetEnv(reinterpret_cast<void**>(&env), JNI_VERSION_1_6) != JNI_OK) {
        return JNI_ERR;
    }
    jclass local = env->FindClass("com/follow/clash/core/ConcordCore");
    if (local == nullptr) {
        return JNI_ERR;
    }
    g_class = static_cast<jclass>(env->NewGlobalRef(local));
    env->DeleteLocalRef(local);
    g_on_protect = env->GetStaticMethodID(g_class, "onProtect", "(I)Z");
    g_on_resolve_uid = env->GetStaticMethodID(
        g_class, "onResolveUid", "(ILjava/lang/String;Ljava/lang/String;)I");
    g_on_resolve_package =
        env->GetStaticMethodID(g_class, "onResolvePackage", "(I)Ljava/lang/String;");
    g_on_traffic_totals = env->GetStaticMethodID(g_class, "onTrafficTotals", "(JJ)V");
    if (g_on_protect == nullptr || g_on_resolve_uid == nullptr ||
        g_on_resolve_package == nullptr || g_on_traffic_totals == nullptr) {
        return JNI_ERR;
    }
    return JNI_VERSION_1_6;
}

JNIEXPORT jboolean JNICALL
Java_com_follow_clash_core_ConcordCore_nativeStart(JNIEnv*, jclass) {
    std::lock_guard<std::mutex> lock(g_mu);
    if (g_started.load()) {
        return JNI_TRUE;
    }
    if (!load_symbols_locked()) {
        return JNI_FALSE;
    }
    if (fn_start(on_rust_thread_start, nullptr) != 0) {
        LOGE("concord_start failed");
        return JNI_FALSE;
    }
    g_started.store(true);
    open_internal_session_locked();
    return JNI_TRUE;
}

JNIEXPORT jboolean JNICALL
Java_com_follow_clash_core_ConcordCore_nativeSetPlatformHost(JNIEnv*, jclass, jboolean enabled) {
    std::lock_guard<std::mutex> lock(g_mu);
    if (!g_started.load() || fn_set_host == nullptr) {
        return JNI_FALSE;
    }
    if (enabled == JNI_TRUE) {
        ConcordPlatformHost host{
            nullptr,
            host_protect,
            host_resolve_uid,
            host_resolve_package,
            nullptr,
        };
        return fn_set_host(&host) == 0 ? JNI_TRUE : JNI_FALSE;
    }
    return fn_set_host(nullptr) == 0 ? JNI_TRUE : JNI_FALSE;
}

JNIEXPORT jlong JNICALL
Java_com_follow_clash_core_ConcordCore_nativeAdoptFd(JNIEnv*, jclass, jint fd) {
    std::lock_guard<std::mutex> lock(g_mu);
    if (!g_started.load() || fn_adopt_fd == nullptr) {
        return 0;
    }
    return static_cast<jlong>(fn_adopt_fd(static_cast<int32_t>(fd)));
}

JNIEXPORT jboolean JNICALL
Java_com_follow_clash_core_ConcordCore_nativeSendInternalRpc(
    JNIEnv* env, jclass, jstring method, jstring params_json) {
    uint64_t session = g_internal_session.load();
    if (!g_started.load() || session == 0 || fn_send == nullptr || method == nullptr) {
        return JNI_FALSE;
    }
    const char* method_utf = env->GetStringUTFChars(method, nullptr);
    const char* params_utf =
        params_json != nullptr ? env->GetStringUTFChars(params_json, nullptr) : "{}";
    uint64_t req_id = g_next_rpc_id.fetch_add(1);
    std::string payload = std::string("{\"jsonrpc\":\"2.0\",\"id\":") +
        std::to_string(req_id) + ",\"method\":\"" + (method_utf != nullptr ? method_utf : "") +
        "\",\"params\":" + (params_utf != nullptr ? params_utf : "{}") + "}";
    if (method_utf != nullptr) {
        env->ReleaseStringUTFChars(method, method_utf);
    }
    if (params_json != nullptr && params_utf != nullptr) {
        env->ReleaseStringUTFChars(params_json, params_utf);
    }
    int32_t rc = fn_send(
        session,
        reinterpret_cast<const uint8_t*>(payload.data()),
        payload.size());
    return rc != 0 ? JNI_TRUE : JNI_FALSE;
}

}  // extern "C"
