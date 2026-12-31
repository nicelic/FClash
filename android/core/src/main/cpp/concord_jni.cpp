#include <android/log.h>
#include <dlfcn.h>
#include <jni.h>
#include <pthread.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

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
jmethodID g_on_tun_fault = nullptr;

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
std::atomic<uint64_t> g_engine_state_sub{0};
std::atomic<uint64_t> g_last_tun_start_id{0};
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

void notify_tun_fault(const std::string& message) {
    JNIEnv* env = ensure_jni_env();
    if (env == nullptr || g_class == nullptr || g_on_tun_fault == nullptr) {
        return;
    }
    jstring jmsg = env->NewStringUTF(message.c_str());
    if (jmsg == nullptr) {
        if (env->ExceptionCheck()) env->ExceptionClear();
        return;
    }
    env->CallStaticVoidMethod(g_class, g_on_tun_fault, jmsg);
    env->DeleteLocalRef(jmsg);
    if (env->ExceptionCheck()) {
        env->ExceptionClear();
    }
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

bool extract_int64_at(const std::string& json, size_t pos, int64_t* out) {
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

bool extract_int64_field(const std::string& json, const char* key, int64_t* out) {
    std::string needle = std::string("\"") + key + "\":";
    size_t pos = json.find(needle);
    if (pos == std::string::npos) {
        return false;
    }
    return extract_int64_at(json, pos + needle.size(), out);
}

bool extract_last_int64_field(const std::string& json, const char* key, int64_t* out) {
    std::string needle = std::string("\"") + key + "\":";
    size_t pos = json.rfind(needle);
    if (pos == std::string::npos) {
        return false;
    }
    return extract_int64_at(json, pos + needle.size(), out);
}

void send_credit(uint64_t sub) {
    uint64_t session = g_internal_session.load();
    if (session == 0 || fn_send == nullptr || sub == 0) {
        return;
    }
    std::string credit =
        "{\"jsonrpc\":\"2.0\",\"method\":\"$/credit\",\"params\":{\"sub\":" +
        std::to_string(sub) + ",\"n\":1}}";
    fn_send(
        session,
        reinterpret_cast<const uint8_t*>(credit.data()),
        credit.size());
}

void emit_traffic_totals(const std::string& msg) {
    if (msg.find("\"totalUp\"") == std::string::npos) {
        return;
    }
    int64_t total_up = 0;
    int64_t total_down = 0;
    if (!extract_last_int64_field(msg, "totalUp", &total_up) ||
        !extract_last_int64_field(msg, "totalDown", &total_down)) {
        return;
    }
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

size_t find_json_delim_end(
    const std::string& json, size_t start_pos, size_t limit, char open_ch, char close_ch) {
    bool in_string = false;
    bool escaped = false;
    int depth = 0;
    for (size_t i = start_pos; i < limit; ++i) {
        char ch = json[i];
        if (in_string) {
            if (escaped) {
                escaped = false;
            } else if (ch == '\\') {
                escaped = true;
            } else if (ch == '"') {
                in_string = false;
            }
        } else if (ch == '"') {
            in_string = true;
        } else if (ch == open_ch) {
            depth++;
        } else if (ch == close_ch) {
            if (depth == 0) {
                return i;
            }
            depth--;
        }
    }
    return limit;
}

std::string extract_message_from(const std::string& json, size_t start_pos, size_t end_pos) {
    const std::string needle = "\"message\":\"";
    size_t pos = json.find(needle, start_pos);
    if (pos == std::string::npos || pos >= end_pos) {
        return "";
    }
    pos += needle.size();
    std::string out;
    bool escaped = false;
    for (size_t i = pos; i < end_pos; ++i) {
        char ch = json[i];
        if (escaped) {
            out.push_back(ch);
            escaped = false;
        } else if (ch == '\\') {
            escaped = true;
        } else if (ch == '"') {
            break;
        } else {
            out.push_back(ch);
        }
    }
    return out;
}

bool on_internal_message(void*, const uint8_t* data, size_t len) {
    if (data == nullptr || len == 0) {
        return true;
    }
    std::string msg(reinterpret_cast<const char*>(data), len);
    static constexpr char kEventPrefix[] =
        "{\"jsonrpc\":\"2.0\",\"method\":\"$/event\",\"params\":";
    const bool is_event =
        msg.compare(0, sizeof(kEventPrefix) - 1, kEventPrefix) == 0;
    if (!is_event) {
        static constexpr char kIdPrefix[] = "{\"jsonrpc\":\"2.0\",\"id\":";
        int64_t msg_id = 0;
        if (msg.compare(0, sizeof(kIdPrefix) - 1, kIdPrefix) == 0 &&
            extract_int64_at(msg, sizeof(kIdPrefix) - 1, &msg_id)) {
            const bool has_error = msg.find(",\"error\":") != std::string::npos;
            if (msg_id == 100) {
                if (!has_error) {
                    int64_t sub = 0;
                    if (extract_int64_field(msg, "sub", &sub) && sub > 0) {
                        g_traffic_sub.store(static_cast<uint64_t>(sub));
                    }
                    emit_traffic_totals(msg);
                }
                return true;
            }
            if (msg_id == 101) {
                if (!has_error) {
                    int64_t sub = 0;
                    if (extract_int64_field(msg, "sub", &sub) && sub > 0) {
                        g_engine_state_sub.store(static_cast<uint64_t>(sub));
                    }
                }
                return true;
            }
            uint64_t tun_start_id = g_last_tun_start_id.load();
            if (tun_start_id > 0 && msg_id == static_cast<int64_t>(tun_start_id) &&
                g_last_tun_start_id.compare_exchange_strong(tun_start_id, 0)) {
                if (has_error) {
                    std::string detail = extract_message_from(msg, 0, msg.size());
                    notify_tun_fault(detail.empty() ? "tun.start failed" : detail);
                }
                return true;
            }
        }
        return true;
    }

    int64_t ev_sub_raw = 0;
    if (!extract_int64_field(msg, "sub", &ev_sub_raw) || ev_sub_raw <= 0) {
        return true;
    }
    const uint64_t ev_sub = static_cast<uint64_t>(ev_sub_raw);
    if (ev_sub == g_traffic_sub.load()) {
        emit_traffic_totals(msg);
        send_credit(ev_sub);
    } else if (ev_sub == g_engine_state_sub.load()) {
        size_t faults_pos = msg.find("\"faults\":[");
        if (faults_pos != std::string::npos) {
            size_t array_start = faults_pos + sizeof("\"faults\":[") - 1;
            size_t faults_end = find_json_delim_end(msg, array_start, msg.size(), '[', ']');
            size_t tun_fault_pos = msg.find("\"service\":\"tun\"", array_start);
            if (tun_fault_pos != std::string::npos && tun_fault_pos < faults_end) {
                size_t obj_end = find_json_delim_end(msg, tun_fault_pos, faults_end, '{', '}');
                std::string detail = extract_message_from(msg, tun_fault_pos, obj_end);
                notify_tun_fault(detail.empty() ? "TUN fault" : detail);
            }
        }
        send_credit(ev_sub);
    }
    return true;
}

bool load_symbols_locked() {
    if (g_lib != nullptr) {
        return true;
    }
    void* lib = dlopen("libconcord.so", RTLD_NOW | RTLD_GLOBAL);
    if (lib == nullptr) {
        LOGE("dlopen libconcord.so failed: %s", dlerror());
        return false;
    }
    auto s_start = reinterpret_cast<FnConcordStart>(dlsym(lib, "concord_start"));
    auto s_set_host =
        reinterpret_cast<FnConcordSetPlatformHost>(dlsym(lib, "concord_set_platform_host"));
    auto s_adopt_fd = reinterpret_cast<FnConcordAdoptFd>(dlsym(lib, "concord_adopt_fd"));
    auto s_open_callback =
        reinterpret_cast<FnConcordOpenCallback>(dlsym(lib, "concord_open_callback"));
    auto s_send = reinterpret_cast<FnConcordSend>(dlsym(lib, "concord_send"));
    auto s_close = reinterpret_cast<FnConcordClose>(dlsym(lib, "concord_close"));
    if (s_start == nullptr || s_set_host == nullptr || s_adopt_fd == nullptr ||
        s_open_callback == nullptr || s_send == nullptr || s_close == nullptr) {
        LOGE("missing required symbol in libconcord.so");
        dlclose(lib);
        return false;
    }
    g_lib = lib;
    fn_start = s_start;
    fn_set_host = s_set_host;
    fn_adopt_fd = s_adopt_fd;
    fn_open_callback = s_open_callback;
    fn_send = s_send;
    fn_close = s_close;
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
    const char* state_watch =
        "{\"jsonrpc\":\"2.0\",\"id\":101,\"method\":\"engine.state\",\"params\":{\"credit\":4}}";
    fn_send(session, reinterpret_cast<const uint8_t*>(state_watch), strlen(state_watch));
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
    g_on_tun_fault = env->GetStaticMethodID(g_class, "onTunFault", "(Ljava/lang/String;)V");
    if (g_on_protect == nullptr || g_on_resolve_uid == nullptr ||
        g_on_resolve_package == nullptr || g_on_traffic_totals == nullptr ||
        g_on_tun_fault == nullptr) {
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
        if (fd >= 0) {
            close(static_cast<int>(fd));
        }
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
    if (method_utf == nullptr || method_utf[0] == '\0') {
        if (method_utf != nullptr) {
            env->ReleaseStringUTFChars(method, method_utf);
        }
        return JNI_FALSE;
    }
    const char* params_utf =
        params_json != nullptr ? env->GetStringUTFChars(params_json, nullptr) : "{}";
    if (params_utf == nullptr) {
        env->ReleaseStringUTFChars(method, method_utf);
        return JNI_FALSE;
    }
    uint64_t req_id = g_next_rpc_id.fetch_add(1);
    if (strcmp(method_utf, "tun.start") == 0) {
        g_last_tun_start_id.store(req_id);
    } else if (strcmp(method_utf, "tun.stop") == 0) {
        g_last_tun_start_id.store(0);
    }
    std::string payload = std::string("{\"jsonrpc\":\"2.0\",\"id\":") +
        std::to_string(req_id) + ",\"method\":\"" + method_utf +
        "\",\"params\":" + params_utf + "}";
    env->ReleaseStringUTFChars(method, method_utf);
    if (params_json != nullptr) {
        env->ReleaseStringUTFChars(params_json, params_utf);
    }
    int32_t rc = fn_send(
        session,
        reinterpret_cast<const uint8_t*>(payload.data()),
        payload.size());
    if (rc == 0) {
        uint64_t expected = req_id;
        g_last_tun_start_id.compare_exchange_strong(expected, 0);
    }
    return rc != 0 ? JNI_TRUE : JNI_FALSE;
}

}  // extern "C"
