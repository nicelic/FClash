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
#include <vector>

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
std::string g_last_error;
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
std::atomic<uint64_t> g_traffic_req_id{0};
std::atomic<uint64_t> g_engine_state_req_id{0};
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

// ART CheckJNI aborts NewStringUTF on 4-byte UTF-8 or malformed sequences.
jstring new_java_string_utf8(JNIEnv* env, const std::string& utf8) {
    std::vector<jchar> utf16;
    utf16.reserve(utf8.size());
    size_t i = 0;
    const size_t n = utf8.size();
    while (i < n) {
        const uint8_t b0 = static_cast<uint8_t>(utf8[i]);
        if (b0 < 0x80) {
            utf16.push_back(static_cast<jchar>(b0));
            i += 1;
        } else if (b0 >= 0xC2 && b0 <= 0xDF && i + 1 < n) {
            const uint8_t b1 = static_cast<uint8_t>(utf8[i + 1]);
            if ((b1 & 0xC0) == 0x80) {
                const uint32_t cp = ((b0 & 0x1FU) << 6) | (b1 & 0x3FU);
                utf16.push_back(static_cast<jchar>(cp));
                i += 2;
            } else {
                utf16.push_back(0xFFFD);
                i += 1;
            }
        } else if (b0 >= 0xE0 && b0 <= 0xEF && i + 2 < n) {
            const uint8_t b1 = static_cast<uint8_t>(utf8[i + 1]);
            const uint8_t b2 = static_cast<uint8_t>(utf8[i + 2]);
            if ((b1 & 0xC0) == 0x80 && (b2 & 0xC0) == 0x80) {
                const uint32_t cp =
                    ((b0 & 0x0FU) << 12) | ((b1 & 0x3FU) << 6) | (b2 & 0x3FU);
                if (cp >= 0x800 && !(cp >= 0xD800 && cp <= 0xDFFF)) {
                    utf16.push_back(static_cast<jchar>(cp));
                    i += 3;
                } else {
                    utf16.push_back(0xFFFD);
                    i += 1;
                }
            } else {
                utf16.push_back(0xFFFD);
                i += 1;
            }
        } else if (b0 >= 0xF0 && b0 <= 0xF4 && i + 3 < n) {
            const uint8_t b1 = static_cast<uint8_t>(utf8[i + 1]);
            const uint8_t b2 = static_cast<uint8_t>(utf8[i + 2]);
            const uint8_t b3 = static_cast<uint8_t>(utf8[i + 3]);
            if ((b1 & 0xC0) == 0x80 && (b2 & 0xC0) == 0x80 && (b3 & 0xC0) == 0x80) {
                uint32_t cp = ((b0 & 0x07U) << 18) | ((b1 & 0x3FU) << 12) |
                              ((b2 & 0x3FU) << 6) | (b3 & 0x3FU);
                if (cp >= 0x10000 && cp <= 0x10FFFF) {
                    cp -= 0x10000;
                    utf16.push_back(static_cast<jchar>(0xD800U + (cp >> 10)));
                    utf16.push_back(static_cast<jchar>(0xDC00U + (cp & 0x3FFU)));
                    i += 4;
                } else {
                    utf16.push_back(0xFFFD);
                    i += 1;
                }
            } else {
                utf16.push_back(0xFFFD);
                i += 1;
            }
        } else {
            utf16.push_back(0xFFFD);
            i += 1;
        }
    }
    static const jchar kEmpty = 0;
    return env->NewString(
        utf16.empty() ? &kEmpty : utf16.data(), static_cast<jsize>(utf16.size()));
}

void notify_tun_fault(const std::string& message) {
    JNIEnv* env = ensure_jni_env();
    if (env == nullptr || g_class == nullptr || g_on_tun_fault == nullptr) {
        return;
    }
    jstring jmsg = new_java_string_utf8(env, message);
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

size_t skip_ws(const std::string& json, size_t pos, size_t end) {
    while (pos < end) {
        char ch = json[pos];
        if (ch != ' ' && ch != '\t' && ch != '\r' && ch != '\n') {
            break;
        }
        pos++;
    }
    return pos;
}

void append_utf8(std::string& out, uint32_t cp) {
    if (cp < 0x80U) {
        out.push_back(static_cast<char>(cp));
    } else if (cp < 0x800U) {
        out.push_back(static_cast<char>(0xC0U | (cp >> 6)));
        out.push_back(static_cast<char>(0x80U | (cp & 0x3FU)));
    } else if (cp < 0x10000U) {
        out.push_back(static_cast<char>(0xE0U | (cp >> 12)));
        out.push_back(static_cast<char>(0x80U | ((cp >> 6) & 0x3FU)));
        out.push_back(static_cast<char>(0x80U | (cp & 0x3FU)));
    } else if (cp <= 0x10FFFFU) {
        out.push_back(static_cast<char>(0xF0U | (cp >> 18)));
        out.push_back(static_cast<char>(0x80U | ((cp >> 12) & 0x3FU)));
        out.push_back(static_cast<char>(0x80U | ((cp >> 6) & 0x3FU)));
        out.push_back(static_cast<char>(0x80U | (cp & 0x3FU)));
    }
}

bool parse_hex4(const std::string& json, size_t pos, size_t end, uint16_t* out) {
    if (pos + 4 > end) {
        return false;
    }
    uint16_t value = 0;
    for (size_t i = 0; i < 4; ++i) {
        char ch = json[pos + i];
        uint16_t digit = 0;
        if (ch >= '0' && ch <= '9') {
            digit = static_cast<uint16_t>(ch - '0');
        } else if (ch >= 'a' && ch <= 'f') {
            digit = static_cast<uint16_t>(ch - 'a' + 10);
        } else if (ch >= 'A' && ch <= 'F') {
            digit = static_cast<uint16_t>(ch - 'A' + 10);
        } else {
            return false;
        }
        value = static_cast<uint16_t>((value << 4) | digit);
    }
    *out = value;
    return true;
}

bool decode_json_string(
    const std::string& json, size_t pos, size_t end, std::string* out, size_t* next_pos) {
    if (pos >= end || json[pos] != '"') {
        return false;
    }
    pos++;
    if (out != nullptr) {
        out->clear();
    }
    while (pos < end) {
        char ch = json[pos++];
        if (ch == '"') {
            *next_pos = pos;
            return true;
        }
        if (ch == '\\') {
            if (pos >= end) {
                return false;
            }
            char esc = json[pos++];
            switch (esc) {
                case '"':
                case '\\':
                case '/':
                    if (out != nullptr) out->push_back(esc);
                    break;
                case 'b':
                    if (out != nullptr) out->push_back('\b');
                    break;
                case 'f':
                    if (out != nullptr) out->push_back('\f');
                    break;
                case 'n':
                    if (out != nullptr) out->push_back('\n');
                    break;
                case 'r':
                    if (out != nullptr) out->push_back('\r');
                    break;
                case 't':
                    if (out != nullptr) out->push_back('\t');
                    break;
                case 'u': {
                    uint16_t hi = 0;
                    if (!parse_hex4(json, pos, end, &hi)) {
                        return false;
                    }
                    pos += 4;
                    uint32_t cp = hi;
                    if (hi >= 0xD800U && hi <= 0xDBFFU) {
                        uint16_t lo = 0;
                        if (pos + 6 <= end && json[pos] == '\\' && json[pos + 1] == 'u' &&
                            parse_hex4(json, pos + 2, end, &lo) &&
                            lo >= 0xDC00U && lo <= 0xDFFFU) {
                            pos += 6;
                            cp = 0x10000U +
                                 ((static_cast<uint32_t>(hi - 0xD800U) << 10) |
                                  static_cast<uint32_t>(lo - 0xDC00U));
                        } else {
                            cp = 0xFFFDU;
                        }
                    } else if (hi >= 0xDC00U && hi <= 0xDFFFU) {
                        cp = 0xFFFDU;
                    }
                    if (out != nullptr) {
                        append_utf8(*out, cp);
                    }
                    break;
                }
                default:
                    return false;
            }
        } else if (out != nullptr) {
            out->push_back(ch);
        }
    }
    return false;
}

bool skip_json_value(const std::string& json, size_t pos, size_t end, size_t* next_pos) {
    pos = skip_ws(json, pos, end);
    if (pos >= end) {
        return false;
    }
    char ch = json[pos];
    if (ch == '"') {
        return decode_json_string(json, pos, end, nullptr, next_pos);
    }
    if (ch == '{' || ch == '[') {
        int depth = 1;
        pos++;
        while (pos < end && depth > 0) {
            char cur = json[pos];
            if (cur == '"') {
                if (!decode_json_string(json, pos, end, nullptr, &pos)) {
                    return false;
                }
            } else if (cur == '{' || cur == '[') {
                depth++;
                pos++;
            } else if (cur == '}' || cur == ']') {
                depth--;
                pos++;
            } else {
                pos++;
            }
        }
        if (depth != 0) {
            return false;
        }
        *next_pos = pos;
        return true;
    }
    size_t start = pos;
    while (pos < end) {
        char cur = json[pos];
        if (cur == ' ' || cur == '\t' || cur == '\r' || cur == '\n' ||
            cur == ',' || cur == '}' || cur == ']') {
            break;
        }
        pos++;
    }
    if (pos == start) {
        return false;
    }
    *next_pos = pos;
    return true;
}

bool find_object_member_value(
    const std::string& json,
    size_t obj_open,
    size_t end,
    const char* target_key,
    size_t* val_start) {
    size_t pos = skip_ws(json, obj_open, end);
    if (pos >= end || json[pos] != '{') {
        return false;
    }
    pos++;
    std::string key;
    while (pos < end) {
        pos = skip_ws(json, pos, end);
        if (pos >= end || json[pos] == '}') {
            return false;
        }
        if (!decode_json_string(json, pos, end, &key, &pos)) {
            return false;
        }
        pos = skip_ws(json, pos, end);
        if (pos >= end || json[pos] != ':') {
            return false;
        }
        pos = skip_ws(json, pos + 1, end);
        if (pos >= end) {
            return false;
        }
        if (key == target_key) {
            *val_start = pos;
            return true;
        }
        if (!skip_json_value(json, pos, end, &pos)) {
            return false;
        }
        pos = skip_ws(json, pos, end);
        if (pos >= end || json[pos] != ',') {
            return false;
        }
        pos++;
    }
    return false;
}

bool is_json_literal(const std::string& json, size_t pos, size_t end, const char* lit) {
    size_t n = strlen(lit);
    if (pos + n > end || json.compare(pos, n, lit) != 0) {
        return false;
    }
    if (pos + n == end) {
        return true;
    }
    char next = json[pos + n];
    return next == ' ' || next == '\t' || next == '\r' || next == '\n' ||
           next == ',' || next == '}' || next == ']';
}

std::string extract_error_message(const std::string& json, size_t err_val, size_t end) {
    size_t msg_val = 0;
    size_t next_pos = 0;
    std::string detail;
    if (err_val < end && json[err_val] == '{' &&
        find_object_member_value(json, err_val, end, "message", &msg_val) &&
        decode_json_string(json, msg_val, end, &detail, &next_pos)) {
        return detail;
    }
    return "";
}

void inspect_faults_array(const std::string& json, size_t arr_open, size_t end) {
    size_t pos = skip_ws(json, arr_open, end);
    if (pos >= end || json[pos] != '[') {
        return;
    }
    pos++;
    std::string service;
    std::string detail;
    while (pos < end) {
        pos = skip_ws(json, pos, end);
        if (pos >= end || json[pos] == ']') {
            return;
        }
        size_t item_end = pos;
        if (!skip_json_value(json, pos, end, &item_end)) {
            return;
        }
        if (json[pos] == '{') {
            size_t svc_val = 0;
            size_t tmp_end = 0;
            if (find_object_member_value(json, pos, item_end, "service", &svc_val) &&
                decode_json_string(json, svc_val, item_end, &service, &tmp_end) &&
                service == "tun") {
                size_t msg_val = 0;
                detail.clear();
                if (find_object_member_value(json, pos, item_end, "message", &msg_val)) {
                    decode_json_string(json, msg_val, item_end, &detail, &tmp_end);
                }
                notify_tun_fault(detail.empty() ? "TUN fault" : detail);
            }
        }
        pos = skip_ws(json, item_end, end);
        if (pos >= end || json[pos] != ',') {
            return;
        }
        pos++;
    }
}

void inspect_engine_state_faults(const std::string& json, size_t data_pos, size_t end) {
    size_t pos = skip_ws(json, data_pos, end);
    if (pos >= end || json[pos] != '[') {
        return;
    }
    pos++;
    while (pos < end) {
        pos = skip_ws(json, pos, end);
        if (pos >= end || json[pos] == ']') {
            return;
        }
        size_t item_end = pos;
        if (!skip_json_value(json, pos, end, &item_end)) {
            return;
        }
        if (json[pos] == '{') {
            size_t faults_val = 0;
            if (find_object_member_value(json, pos, item_end, "faults", &faults_val)) {
                inspect_faults_array(json, faults_val, item_end);
            }
        }
        pos = skip_ws(json, item_end, end);
        if (pos >= end || json[pos] != ',') {
            return;
        }
        pos++;
    }
}

void send_subscribe(
    uint64_t session,
    const char* method,
    const char* params_json,
    std::atomic<uint64_t>& req_id_slot) {
    if (session == 0 || fn_send == nullptr) {
        return;
    }
    const uint64_t req_id = g_next_rpc_id.fetch_add(1);
    req_id_slot.store(req_id);
    std::string payload = std::string("{\"jsonrpc\":\"2.0\",\"id\":") +
        std::to_string(req_id) + ",\"method\":\"" + method +
        "\",\"params\":" + params_json + "}";
    int32_t rc = fn_send(
        session,
        reinterpret_cast<const uint8_t*>(payload.data()),
        payload.size());
    if (rc == 0) {
        uint64_t expected = req_id;
        req_id_slot.compare_exchange_strong(expected, 0);
    }
}

void send_subscribe_traffic(uint64_t session) {
    send_subscribe(
        session,
        "traffic.watch",
        "{\"intervalMs\":1000,\"credit\":4}",
        g_traffic_req_id);
}

void send_subscribe_engine_state(uint64_t session) {
    send_subscribe(session, "engine.state", "{\"credit\":4}", g_engine_state_req_id);
}

bool on_internal_message(void*, const uint8_t* data, size_t len) {
    if (data == nullptr || len == 0) {
        return true;
    }
    std::string msg(reinterpret_cast<const char*>(data), len);
    const size_t end = msg.size();
    const size_t root = skip_ws(msg, 0, end);
    if (root >= end || msg[root] != '{') {
        return true;
    }
    size_t method_val = 0;
    size_t method_end = 0;
    std::string method;
    const bool is_event =
        find_object_member_value(msg, root, end, "method", &method_val) &&
        decode_json_string(msg, method_val, end, &method, &method_end) &&
        method == "$/event";
    if (!is_event) {
        size_t id_val = 0;
        int64_t msg_id = 0;
        if (!find_object_member_value(msg, root, end, "id", &id_val) ||
            !extract_int64_at(msg, id_val, &msg_id)) {
            return true;
        }
        size_t err_val = 0;
        const bool has_error =
            find_object_member_value(msg, root, end, "error", &err_val) &&
            !is_json_literal(msg, err_val, end, "null");
        uint64_t traffic_req = g_traffic_req_id.load();
        if (traffic_req > 0 && msg_id == static_cast<int64_t>(traffic_req) &&
            g_traffic_req_id.compare_exchange_strong(traffic_req, 0)) {
            size_t res_val = 0;
            if (!has_error &&
                find_object_member_value(msg, root, end, "result", &res_val) &&
                msg[res_val] == '{') {
                size_t sub_val = 0;
                int64_t sub = 0;
                if (find_object_member_value(msg, res_val, end, "sub", &sub_val) &&
                    extract_int64_at(msg, sub_val, &sub) && sub > 0) {
                    g_traffic_sub.store(static_cast<uint64_t>(sub));
                }
                emit_traffic_totals(msg);
            }
            return true;
        }
        uint64_t state_req = g_engine_state_req_id.load();
        if (state_req > 0 && msg_id == static_cast<int64_t>(state_req) &&
            g_engine_state_req_id.compare_exchange_strong(state_req, 0)) {
            size_t res_val = 0;
            if (!has_error &&
                find_object_member_value(msg, root, end, "result", &res_val) &&
                msg[res_val] == '{') {
                size_t sub_val = 0;
                int64_t sub = 0;
                if (find_object_member_value(msg, res_val, end, "sub", &sub_val) &&
                    extract_int64_at(msg, sub_val, &sub) && sub > 0) {
                    g_engine_state_sub.store(static_cast<uint64_t>(sub));
                }
            }
            return true;
        }
        uint64_t tun_start_id = g_last_tun_start_id.load();
        if (tun_start_id > 0 && msg_id == static_cast<int64_t>(tun_start_id) &&
            g_last_tun_start_id.compare_exchange_strong(tun_start_id, 0)) {
            if (has_error) {
                std::string detail = extract_error_message(msg, err_val, end);
                notify_tun_fault(detail.empty() ? "tun.start failed" : detail);
            }
            return true;
        }
        return true;
    }

    size_t params_val = 0;
    if (!find_object_member_value(msg, root, end, "params", &params_val) ||
        msg[params_val] != '{') {
        return true;
    }
    size_t sub_val = 0;
    int64_t ev_sub_raw = 0;
    if (!find_object_member_value(msg, params_val, end, "sub", &sub_val) ||
        !extract_int64_at(msg, sub_val, &ev_sub_raw) || ev_sub_raw <= 0) {
        return true;
    }
    size_t resync_val = 0;
    const bool is_resync =
        find_object_member_value(msg, params_val, end, "resync", &resync_val) &&
        is_json_literal(msg, resync_val, end, "true");
    const uint64_t ev_sub = static_cast<uint64_t>(ev_sub_raw);
    if (ev_sub == g_traffic_sub.load()) {
        if (is_resync) {
            uint64_t expected = ev_sub;
            if (g_traffic_sub.compare_exchange_strong(expected, 0)) {
                send_subscribe_traffic(g_internal_session.load());
            }
            return true;
        }
        emit_traffic_totals(msg);
        send_credit(ev_sub);
    } else if (ev_sub == g_engine_state_sub.load()) {
        if (is_resync) {
            uint64_t expected = ev_sub;
            if (g_engine_state_sub.compare_exchange_strong(expected, 0)) {
                send_subscribe_engine_state(g_internal_session.load());
            }
            return true;
        }
        size_t data_val = 0;
        if (find_object_member_value(msg, params_val, end, "data", &data_val)) {
            inspect_engine_state_faults(msg, data_val, end);
        }
        send_credit(ev_sub);
    }
    return true;
}

bool load_symbols_locked() {
    if (g_lib != nullptr) {
        return true;
    }
    void* lib = dlopen("libconcord.so", RTLD_NOW | RTLD_LOCAL);
    if (lib == nullptr) {
        const char* err = dlerror();
        g_last_error =
            std::string("dlopen libconcord.so failed: ") + (err != nullptr ? err : "unknown");
        LOGE("%s", g_last_error.c_str());
        return false;
    }
    std::string missing;
    auto load_sym = [lib, &missing](const char* name) -> void* {
        void* sym = dlsym(lib, name);
        if (sym == nullptr) {
            if (!missing.empty()) missing += ", ";
            missing += name;
        }
        return sym;
    };
    void* raw_start = load_sym("concord_start");
    void* raw_set_host = load_sym("concord_set_platform_host");
    void* raw_adopt_fd = load_sym("concord_adopt_fd");
    void* raw_open_callback = load_sym("concord_open_callback");
    void* raw_send = load_sym("concord_send");
    void* raw_close = load_sym("concord_close");
    if (!missing.empty()) {
        g_last_error = "missing required symbol(s) in libconcord.so: " + missing;
        LOGE("%s", g_last_error.c_str());
        dlclose(lib);
        return false;
    }
    g_lib = lib;
    fn_start = reinterpret_cast<FnConcordStart>(raw_start);
    fn_set_host = reinterpret_cast<FnConcordSetPlatformHost>(raw_set_host);
    fn_adopt_fd = reinterpret_cast<FnConcordAdoptFd>(raw_adopt_fd);
    fn_open_callback = reinterpret_cast<FnConcordOpenCallback>(raw_open_callback);
    fn_send = reinterpret_cast<FnConcordSend>(raw_send);
    fn_close = reinterpret_cast<FnConcordClose>(raw_close);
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
    send_subscribe_traffic(session);
    send_subscribe_engine_state(session);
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
        if (env->ExceptionCheck()) {
            env->ExceptionClear();
        }
        env->DeleteGlobalRef(g_class);
        g_class = nullptr;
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
    g_last_error.clear();
    if (!load_symbols_locked()) {
        return JNI_FALSE;
    }
    const int32_t rc = fn_start(on_rust_thread_start, nullptr);
    if (rc != 0) {
        g_last_error = "concord_start returned " + std::to_string(rc);
        LOGE("%s", g_last_error.c_str());
        return JNI_FALSE;
    }
    g_last_error.clear();
    g_started.store(true);
    open_internal_session_locked();
    return JNI_TRUE;
}

JNIEXPORT jstring JNICALL
Java_com_follow_clash_core_ConcordCore_nativeLastError(JNIEnv* env, jclass) {
    std::lock_guard<std::mutex> lock(g_mu);
    return new_java_string_utf8(env, g_last_error);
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
