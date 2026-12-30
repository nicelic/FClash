#ifndef FLCLASH_JNI_BRIDGE_H
#define FLCLASH_JNI_BRIDGE_H

#include <stdint.h>
#include <stdlib.h>

typedef void (*clash_reply_cb_t)(int64_t ctx, uint64_t req_id, uint8_t* data, int32_t len);
typedef void (*clash_event_cb_t)(int64_t ctx, uint8_t* data, int32_t len);
typedef void (*clash_stats_cb_t)(const uint8_t* data, size_t len);

void clash_call_reply(uintptr_t cb, int64_t ctx, uint64_t req_id, uint8_t* data, int32_t len);
void clash_call_event(uintptr_t cb, int64_t ctx, uint8_t* data, int32_t len);
void clash_call_stats(uintptr_t cb, const uint8_t* data, size_t len);

int32_t clash_jni_protect(int32_t fd);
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
);
int32_t clash_jni_resolve_package(int32_t uid, char* out_buf, int32_t out_cap);
void clash_jni_on_quick_setup_result(int64_t req_id, const uint8_t* data, int32_t len);
void clash_jni_on_invoke_result(int64_t req_id, const uint8_t* data, int32_t len);
void clash_jni_on_event(const uint8_t* data, int32_t len);

#endif
