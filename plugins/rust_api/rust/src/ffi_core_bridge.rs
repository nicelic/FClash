use crate::ffi_common::FfiSlice;
use crate::live::connections::{ConnectionStore, ConnectionsDelta, SortOrder};
use crate::live::log_parse::parse_log_payload;
use crate::stats::{endpoints, traffic};
use redb::Database;
use serde::Deserialize;
use std::path::Path;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Mutex, OnceLock};

pub type ClashInvokeFn = unsafe extern "C" fn(u64, *const u8, i32, u8, usize, i64);
pub type ClashSetEventFn = unsafe extern "C" fn(usize, i64);
pub type ClashFreeFn = unsafe extern "C" fn(*mut std::ffi::c_void);

#[derive(Clone, Copy)]
struct AndroidBindings {
    invoke: ClashInvokeFn,
    set_event: ClashSetEventFn,
    free: ClashFreeFn,
}

static ANDROID_BINDINGS: OnceLock<Mutex<Option<AndroidBindings>>> = OnceLock::new();
static CONN_STORE: OnceLock<Mutex<ConnectionStore>> = OnceLock::new();
static CONN_OBSERVER_ENABLED: AtomicBool = AtomicBool::new(false);
static STATS_DB: OnceLock<Mutex<Option<Database>>> = OnceLock::new();

fn android_bindings() -> &'static Mutex<Option<AndroidBindings>> {
    ANDROID_BINDINGS.get_or_init(|| Mutex::new(None))
}

fn conn_store() -> &'static Mutex<ConnectionStore> {
    CONN_STORE.get_or_init(|| Mutex::new(ConnectionStore::default()))
}

fn stats_db() -> &'static Mutex<Option<Database>> {
    STATS_DB.get_or_init(|| Mutex::new(None))
}

/// Registers libclash.so function pointers at runtime so Rust and Go communicate
/// in-process without linking the two shared libraries together.
#[no_mangle]
pub extern "C" fn flclash_core_bind_android(
    invoke: ClashInvokeFn,
    set_event: ClashSetEventFn,
    free: ClashFreeFn,
) {
    if let Ok(mut guard) = android_bindings().lock() {
        *guard = Some(AndroidBindings {
            invoke,
            set_event,
            free,
        });
    }
}

#[no_mangle]
pub extern "C" fn flclash_core_unbind_android() {
    if let Ok(mut guard) = android_bindings().lock() {
        *guard = None;
    }
    clear_live_connections();
}

#[no_mangle]
pub extern "C" fn flclash_core_android_is_bound() -> i32 {
    android_bindings()
        .lock()
        .map_or(0, |guard| i32::from(guard.is_some()))
}

#[no_mangle]
pub extern "C" fn flclash_live_conn_set_observer(enabled: i32) {
    let on = enabled != 0;
    let prev = CONN_OBSERVER_ENABLED.swap(on, Ordering::AcqRel);
    if prev && !on {
        clear_live_connections();
    }
}

pub fn clear_live_connections() {
    if let Some(store_mutex) = CONN_STORE.get() {
        if let Ok(mut store) = store_mutex.lock() {
            store.clear();
        }
    }
}

/// Feeds a framed Go Core payload directly into Rust's live state store only
/// while an active consumer has opted in.
pub fn observe_core_frame(frame: &[u8]) {
    if !CONN_OBSERVER_ENABLED.load(Ordering::Acquire) {
        return;
    }
    if frame.len() >= 8 && frame[0] == 0xF1 && frame[1] == 1 && frame[2] == 4 {
        let now_us = now_micros();
        if let Ok(mut store) = conn_store().lock() {
            let _ = store.apply_binary_frame(frame, now_us);
        }
    }
}

fn now_micros() -> i64 {
    std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map_or(0, |d| d.as_micros() as i64)
}

#[no_mangle]
pub unsafe extern "C" fn flclash_live_parse_log(ptr: *const u8, len: usize) -> FfiSlice {
    if ptr.is_null() || len == 0 {
        return FfiSlice::empty();
    }
    let Ok(payload) = std::str::from_utf8(std::slice::from_raw_parts(ptr, len)) else {
        return FfiSlice::empty();
    };
    match serde_json::to_vec(&parse_log_payload(payload)) {
        Ok(encoded) => FfiSlice::from_vec(encoded),
        Err(_) => FfiSlice::empty(),
    }
}

#[no_mangle]
pub unsafe extern "C" fn flclash_live_conn_apply_delta(
    ptr: *const u8,
    len: usize,
    now_us: i64,
    rebaseline: i32,
) -> i32 {
    if ptr.is_null() || len == 0 {
        return 0;
    }
    let bytes = std::slice::from_raw_parts(ptr, len);
    let Ok(mut store) = conn_store().lock() else {
        return 0;
    };
    if bytes.len() >= 8 && bytes[0] == 0xF1 && bytes[1] == 1 && bytes[2] == 4 {
        return i32::from(store.apply_binary_frame(bytes, now_us).unwrap_or(false));
    }
    let Ok(delta) = serde_json::from_slice::<ConnectionsDelta>(bytes) else {
        return 0;
    };
    i32::from(store.apply_delta(delta, now_us, rebaseline != 0))
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct ConnQueryReq {
    #[serde(default)]
    sort: SortOrder,
    #[serde(default)]
    query: String,
    #[serde(default)]
    offset: usize,
    #[serde(default = "default_limit")]
    limit: usize,
}

fn default_limit() -> usize {
    100
}

#[no_mangle]
pub unsafe extern "C" fn flclash_live_conn_query(ptr: *const u8, len: usize) -> FfiSlice {
    if ptr.is_null() || len == 0 {
        return FfiSlice::empty();
    }
    let Ok(req) = serde_json::from_slice::<ConnQueryReq>(std::slice::from_raw_parts(ptr, len))
    else {
        return FfiSlice::empty();
    };
    let Ok(mut store) = conn_store().lock() else {
        return FfiSlice::empty();
    };
    match serde_json::to_vec(&store.query(req.sort, &req.query, req.offset, req.limit)) {
        Ok(encoded) => FfiSlice::from_vec(encoded),
        Err(_) => FfiSlice::empty(),
    }
}

#[no_mangle]
pub extern "C" fn flclash_live_conn_clear() {
    if let Ok(mut store) = conn_store().lock() {
        store.clear();
    }
}

#[no_mangle]
pub unsafe extern "C" fn flclash_stats_open(path_ptr: *const u8, path_len: usize) -> i32 {
    if path_ptr.is_null() || path_len == 0 {
        return -1;
    }
    let Ok(path_str) = std::str::from_utf8(std::slice::from_raw_parts(path_ptr, path_len)) else {
        return -1;
    };
    let db = match endpoints::open_db_file(Path::new(path_str)) {
        Ok(db) => db,
        Err(_) => return -2,
    };
    if traffic::open_or_init(&db).is_err() {
        return -2;
    }
    if let Ok(mut guard) = stats_db().lock() {
        *guard = Some(db);
        0
    } else {
        -2
    }
}

#[no_mangle]
pub extern "C" fn flclash_stats_close() {
    if let Ok(mut guard) = stats_db().lock() {
        *guard = None;
    }
}

#[no_mangle]
pub unsafe extern "C" fn flclash_stats_endpoints_ingest(
    ptr: *const u8,
    len: usize,
    windows_ci: i32,
) -> i32 {
    if ptr.is_null() || len == 0 {
        return 0;
    }
    let Ok(deltas) = serde_json::from_slice::<Vec<endpoints::EndpointDelta>>(
        std::slice::from_raw_parts(ptr, len),
    ) else {
        return -1;
    };
    let Ok(guard) = stats_db().lock() else {
        return -2;
    };
    let Some(db) = guard.as_ref() else {
        return -2;
    };
    endpoints::ingest(db, &deltas, windows_ci != 0).map_or(-2, |n| n as i32)
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct EndpointQueryReq {
    process_key: String,
    kind: u8,
    #[serde(default)]
    sort: String,
    #[serde(default)]
    filter: String,
    #[serde(default)]
    offset: usize,
    #[serde(default = "default_limit")]
    limit: usize,
    #[serde(default)]
    windows_case_insensitive: bool,
}

#[no_mangle]
pub unsafe extern "C" fn flclash_stats_endpoints_query(ptr: *const u8, len: usize) -> FfiSlice {
    if ptr.is_null() || len == 0 {
        return FfiSlice::empty();
    }
    let Ok(req) = serde_json::from_slice::<EndpointQueryReq>(std::slice::from_raw_parts(ptr, len))
    else {
        return FfiSlice::empty();
    };
    let Ok(guard) = stats_db().lock() else {
        return FfiSlice::empty();
    };
    let Some(db) = guard.as_ref() else {
        return FfiSlice::empty();
    };
    let Ok(page) = endpoints::query(
        db,
        &req.process_key,
        req.kind,
        &req.sort,
        &req.filter,
        req.offset,
        req.limit,
        req.windows_case_insensitive,
    ) else {
        return FfiSlice::empty();
    };
    serde_json::to_vec(&page).map_or_else(|_| FfiSlice::empty(), FfiSlice::from_vec)
}

#[no_mangle]
pub extern "C" fn flclash_stats_endpoints_reset() -> i64 {
    let Ok(guard) = stats_db().lock() else {
        return -1;
    };
    let Some(db) = guard.as_ref() else {
        return -1;
    };
    endpoints::reset_all(db).map_or(-1, |epoch| epoch as i64)
}

#[no_mangle]
pub unsafe extern "C" fn flclash_stats_traffic_ingest(
    ptr: *const u8,
    len: usize,
    now_millis: i64,
    windows_ci: i32,
) -> i32 {
    if ptr.is_null() || len == 0 {
        return 0;
    }
    let Ok(deltas) =
        serde_json::from_slice::<Vec<traffic::TrafficDelta>>(std::slice::from_raw_parts(ptr, len))
    else {
        return -1;
    };
    let Ok(guard) = stats_db().lock() else {
        return -2;
    };
    let Some(db) = guard.as_ref() else {
        return -2;
    };
    traffic::ingest(db, &deltas, now_millis, windows_ci != 0).map_or(-2, |n| n as i32)
}

#[no_mangle]
pub extern "C" fn flclash_stats_traffic_query() -> FfiSlice {
    let Ok(guard) = stats_db().lock() else {
        return FfiSlice::empty();
    };
    let Some(db) = guard.as_ref() else {
        return FfiSlice::empty();
    };
    traffic::query(db)
        .ok()
        .and_then(|snap| serde_json::to_vec(&snap).ok())
        .map_or_else(FfiSlice::empty, FfiSlice::from_vec)
}

#[no_mangle]
pub extern "C" fn flclash_stats_traffic_reset(now_millis: i64) -> i32 {
    let Ok(guard) = stats_db().lock() else {
        return -1;
    };
    let Some(db) = guard.as_ref() else {
        return -1;
    };
    if traffic::reset(db, now_millis).is_ok() {
        0
    } else {
        -1
    }
}

#[no_mangle]
pub unsafe extern "C" fn flclash_stats_traffic_import_json(ptr: *const u8, len: usize) -> i32 {
    if ptr.is_null() || len == 0 {
        return -1;
    }
    let Ok(guard) = stats_db().lock() else {
        return -2;
    };
    let Some(db) = guard.as_ref() else {
        return -2;
    };
    traffic::import_legacy_json(db, std::slice::from_raw_parts(ptr, len)).map_or(-2, |n| n as i32)
}

#[no_mangle]
pub extern "C" fn flclash_stats_android_release_cb(ptr: *mut std::ffi::c_void) {
    if ptr.is_null() {
        return;
    }
    if let Ok(guard) = android_bindings().lock() {
        if let Some(bindings) = guard.as_ref() {
            unsafe { (bindings.free)(ptr) };
        }
    }
}

#[allow(dead_code)]
pub fn invoke_android_raw(
    req_id: u64,
    bytes: &[u8],
    binary_mode: bool,
    cb: usize,
    ctx: i64,
) -> bool {
    let bindings = android_bindings().lock().ok().and_then(|g| *g);
    let Some(bindings) = bindings else {
        return false;
    };
    unsafe {
        (bindings.invoke)(
            req_id,
            bytes.as_ptr(),
            bytes.len() as i32,
            u8::from(binary_mode),
            cb,
            ctx,
        );
    }
    true
}

#[allow(dead_code)]
pub fn set_android_event_listener(cb: usize, ctx: i64) -> bool {
    let bindings = android_bindings().lock().ok().and_then(|g| *g);
    let Some(bindings) = bindings else {
        return false;
    };
    unsafe {
        (bindings.set_event)(cb, ctx);
    }
    true
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn observer_flag_gates_connection_store_updates() {
        flclash_live_conn_set_observer(0);
        let mut frame = Vec::new();
        frame.extend_from_slice(&[0xF1, 1, 4, 0, 1, 0, 0, 0]);
        frame.extend_from_slice(&1u64.to_le_bytes());
        frame.push(1);
        frame.extend_from_slice(&1u32.to_le_bytes());
        frame.extend_from_slice(&0u64.to_le_bytes());
        let added = br#"[{"id":"c1","upload":10,"download":20,"start":"2026-01-01T00:00:00Z"}]"#;
        frame.extend_from_slice(&(added.len() as u32).to_le_bytes());
        frame.extend_from_slice(added);
        frame.extend_from_slice(&0u32.to_le_bytes());
        frame.extend_from_slice(&0u32.to_le_bytes());

        observe_core_frame(&frame);
        let res_off = conn_store()
            .lock()
            .unwrap()
            .query(SortOrder::TimeDesc, "", 0, 10);
        assert_eq!(res_off.total, 0);

        flclash_live_conn_set_observer(1);
        observe_core_frame(&frame);
        let res_on = conn_store()
            .lock()
            .unwrap()
            .query(SortOrder::TimeDesc, "", 0, 10);
        assert_eq!(res_on.total, 1);

        flclash_live_conn_set_observer(0);
        let res_cleared = conn_store()
            .lock()
            .unwrap()
            .query(SortOrder::TimeDesc, "", 0, 10);
        assert_eq!(res_cleared.total, 0);
    }
}
