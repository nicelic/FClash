use crate::ffi_common::FfiSlice;
use crate::live::connections::{ConnectionStore, ConnectionsDelta, SortOrder};
use crate::live::log_parse::parse_log_payload;
use crate::stats::{endpoints, traffic};
use redb::Database;
use serde::Deserialize;
use std::ffi::c_void;
use std::path::Path;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Mutex, OnceLock};

pub type ClashInvokeFn = unsafe extern "C" fn(u64, *const u8, i32, u8, usize, i64);
pub type ClashSetEventFn = unsafe extern "C" fn(usize, i64);
pub type ClashFreeFn = unsafe extern "C" fn(*mut c_void);

#[derive(Clone, Copy)]
#[allow(dead_code)]
struct AndroidBindings {
    invoke: ClashInvokeFn,
    set_event: ClashSetEventFn,
    free: ClashFreeFn,
}

static ANDROID_BINDINGS: OnceLock<Mutex<Option<AndroidBindings>>> = OnceLock::new();
static CONN_STORE: OnceLock<Mutex<ConnectionStore>> = OnceLock::new();
static CONN_OBSERVER_ENABLED: AtomicBool = AtomicBool::new(false);
static STATS_DB: OnceLock<Mutex<Option<(String, Database)>>> = OnceLock::new();

fn android_bindings() -> &'static Mutex<Option<AndroidBindings>> {
    ANDROID_BINDINGS.get_or_init(|| Mutex::new(None))
}

fn conn_store() -> &'static Mutex<ConnectionStore> {
    CONN_STORE.get_or_init(|| Mutex::new(ConnectionStore::default()))
}

fn stats_db() -> &'static Mutex<Option<(String, Database)>> {
    STATS_DB.get_or_init(|| Mutex::new(None))
}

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

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct StatsDeltaPayload {
    now_millis: i64,
    #[serde(default)]
    windows_ci: bool,
    #[serde(default)]
    traffic: Vec<traffic::TrafficDelta>,
    #[serde(default)]
    endpoints: Vec<endpoints::EndpointDelta>,
}

fn ingest_stats_frame(frame: &[u8]) {
    if frame.len() <= 8 {
        return;
    }
    let Ok(payload) = serde_json::from_slice::<StatsDeltaPayload>(&frame[8..]) else {
        return;
    };
    let Ok(guard) = stats_db().lock() else {
        return;
    };
    let Some((_, db)) = guard.as_ref() else {
        return;
    };
    if !payload.traffic.is_empty() {
        let _ = traffic::ingest(db, &payload.traffic, payload.now_millis, payload.windows_ci);
    }
    if !payload.endpoints.is_empty() {
        let _ = endpoints::ingest(db, &payload.endpoints, payload.windows_ci);
    }
}

/// Called synchronously by Go's Android stats hook; borrows `ptr` only for this call.
#[no_mangle]
pub unsafe extern "C" fn flclash_core_on_stats_frame(ptr: *const u8, len: usize) {
    if ptr.is_null() || len < 8 {
        return;
    }
    let frame = std::slice::from_raw_parts(ptr, len);
    if frame[0] == 0xF1 && frame[1] == 1 && frame[2] == 6 {
        ingest_stats_frame(frame);
    }
}

/// Returns `true` when the frame was consumed internally and must not wake Dart.
pub fn observe_core_frame(frame: &[u8]) -> bool {
    if frame.len() < 8 || frame[0] != 0xF1 || frame[1] != 1 {
        return false;
    }
    if frame[2] == 6 {
        ingest_stats_frame(frame);
        return true;
    }
    if frame[2] == 4 && CONN_OBSERVER_ENABLED.load(Ordering::Acquire) {
        let now_us = now_micros();
        if let Ok(mut store) = conn_store().lock() {
            let _ = store.apply_binary_frame(frame, now_us);
        }
    }
    false
}

fn now_micros() -> i64 {
    std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map_or(0, |d| d.as_micros() as i64)
}

fn sort_from_code(code: u8) -> SortOrder {
    match code {
        1 => SortOrder::TimeAsc,
        2 => SortOrder::SpeedDesc,
        3 => SortOrder::SpeedAsc,
        4 => SortOrder::TrafficDesc,
        5 => SortOrder::TrafficAsc,
        _ => SortOrder::TimeDesc,
    }
}

#[no_mangle]
pub extern "C" fn flclash_live_conn_new() -> *mut c_void {
    Box::into_raw(Box::new(ConnectionStore::default())).cast::<c_void>()
}

#[no_mangle]
pub unsafe extern "C" fn flclash_live_conn_free(ptr: *mut c_void) {
    if !ptr.is_null() {
        drop(Box::from_raw(ptr.cast::<ConnectionStore>()));
    }
}

#[no_mangle]
pub unsafe extern "C" fn flclash_live_conn_apply_delta_handle(
    handle: *mut c_void,
    ptr: *const u8,
    len: usize,
    now_us: i64,
    rebaseline: i32,
) -> i32 {
    if handle.is_null() || ptr.is_null() || len == 0 {
        return 0;
    }
    let store = &mut *handle.cast::<ConnectionStore>();
    let bytes = std::slice::from_raw_parts(ptr, len);
    if bytes.len() >= 8 && bytes[0] == 0xF1 && bytes[1] == 1 && bytes[2] == 4 {
        return i32::from(store.apply_binary_frame(bytes, now_us).unwrap_or(false));
    }
    let Ok(delta) = serde_json::from_slice::<ConnectionsDelta>(bytes) else {
        return 0;
    };
    i32::from(store.apply_delta(delta, now_us, rebaseline != 0))
}

#[no_mangle]
pub unsafe extern "C" fn flclash_live_conn_rank_counters_handle(
    handle: *mut c_void,
    sort_code: u8,
) -> FfiSlice {
    if handle.is_null() {
        return FfiSlice::empty();
    }
    let store = &mut *handle.cast::<ConnectionStore>();
    serde_json::to_vec(&store.query_ranked_counters(sort_from_code(sort_code)))
        .map_or_else(|_| FfiSlice::empty(), FfiSlice::from_vec)
}

#[no_mangle]
pub unsafe extern "C" fn flclash_live_conn_clear_handle(handle: *mut c_void) {
    if !handle.is_null() {
        (*handle.cast::<ConnectionStore>()).clear();
    }
}

#[no_mangle]
pub unsafe extern "C" fn flclash_live_conn_is_empty_handle(handle: *mut c_void) -> i32 {
    if handle.is_null() {
        return 1;
    }
    i32::from((*handle.cast::<ConnectionStore>()).is_empty())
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
    let Ok(mut guard) = stats_db().lock() else {
        return -2;
    };
    if let Some((current, _)) = guard.as_ref() {
        if current == path_str {
            return 0;
        }
    }
    *guard = None;
    let db = match endpoints::open_db_file(Path::new(path_str)) {
        Ok(db) => db,
        Err(_) => return -2,
    };
    if traffic::open_or_init(&db).is_err() {
        return -2;
    }
    *guard = Some((path_str.to_string(), db));
    0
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
    let Some((_, db)) = guard.as_ref() else {
        return -2;
    };
    endpoints::ingest(db, &deltas, windows_ci != 0).map_or(-2, |n| n as i32)
}

#[no_mangle]
pub unsafe extern "C" fn flclash_stats_endpoints_query(ptr: *const u8, len: usize) -> FfiSlice {
    if ptr.is_null() || len == 0 {
        return FfiSlice::empty();
    }
    let Ok(req) = serde_json::from_slice::<endpoints::EndpointSnapshotReq>(
        std::slice::from_raw_parts(ptr, len),
    ) else {
        return FfiSlice::empty();
    };
    let Ok(guard) = stats_db().lock() else {
        return FfiSlice::empty();
    };
    let Some((_, db)) = guard.as_ref() else {
        return serde_json::to_vec(&endpoints::empty_snapshot())
            .map_or_else(|_| FfiSlice::empty(), FfiSlice::from_vec);
    };
    let Ok(snap) = endpoints::query_snapshot(db, &req) else {
        return FfiSlice::empty();
    };
    serde_json::to_vec(&snap).map_or_else(|_| FfiSlice::empty(), FfiSlice::from_vec)
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct EndpointResetReq {
    #[serde(default)]
    key: String,
    #[serde(default)]
    match_type: String,
    #[serde(default)]
    is_windows: bool,
    #[serde(default)]
    all: bool,
}

#[no_mangle]
pub unsafe extern "C" fn flclash_stats_endpoints_reset(ptr: *const u8, len: usize) -> i64 {
    let req = if ptr.is_null() || len == 0 {
        EndpointResetReq {
            key: String::new(),
            match_type: String::new(),
            is_windows: false,
            all: true,
        }
    } else {
        let Ok(parsed) =
            serde_json::from_slice::<EndpointResetReq>(std::slice::from_raw_parts(ptr, len))
        else {
            return -1;
        };
        parsed
    };
    let Ok(guard) = stats_db().lock() else {
        return -1;
    };
    let Some((_, db)) = guard.as_ref() else {
        return -1;
    };
    endpoints::reset(db, &req.key, &req.match_type, req.is_windows, req.all)
        .map_or(-1, |epoch| epoch as i64)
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
    let Some((_, db)) = guard.as_ref() else {
        return -2;
    };
    traffic::ingest(db, &deltas, now_millis, windows_ci != 0).map_or(-2, |n| n as i32)
}

#[no_mangle]
pub extern "C" fn flclash_stats_traffic_query(since_rev: u64) -> FfiSlice {
    let Ok(guard) = stats_db().lock() else {
        return FfiSlice::empty();
    };
    let Some((_, db)) = guard.as_ref() else {
        return serde_json::to_vec(&traffic::empty_snapshot())
            .map_or_else(|_| FfiSlice::empty(), FfiSlice::from_vec);
    };
    traffic::query_since(db, since_rev)
        .ok()
        .and_then(|snap| serde_json::to_vec(&snap).ok())
        .map_or_else(FfiSlice::empty, FfiSlice::from_vec)
}

#[no_mangle]
pub extern "C" fn flclash_stats_traffic_set_config(reset_days: i32, now_millis: i64) -> FfiSlice {
    let Ok(guard) = stats_db().lock() else {
        return FfiSlice::empty();
    };
    let Some((_, db)) = guard.as_ref() else {
        return FfiSlice::empty();
    };
    traffic::set_reset_days(db, reset_days, now_millis)
        .ok()
        .and_then(|snap| serde_json::to_vec(&snap).ok())
        .map_or_else(FfiSlice::empty, FfiSlice::from_vec)
}

#[no_mangle]
pub extern "C" fn flclash_stats_traffic_reset(now_millis: i64) -> FfiSlice {
    let Ok(guard) = stats_db().lock() else {
        return FfiSlice::empty();
    };
    let Some((_, db)) = guard.as_ref() else {
        return FfiSlice::empty();
    };
    traffic::reset(db, now_millis)
        .ok()
        .and_then(|snap| serde_json::to_vec(&snap).ok())
        .map_or_else(FfiSlice::empty, FfiSlice::from_vec)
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

        assert!(!observe_core_frame(&frame));
        let res_off = conn_store()
            .lock()
            .unwrap()
            .query(SortOrder::TimeDesc, "", 0, 10);
        assert_eq!(res_off.total, 0);

        flclash_live_conn_set_observer(1);
        assert!(!observe_core_frame(&frame));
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

    #[test]
    fn consumes_stats_delta_frame_internally() {
        let mut frame = vec![0xF1, 1, 6, 0, 0, 0, 0, 0];
        frame.extend_from_slice(br#"{"nowMillis":1000,"traffic":[],"endpoints":[]}"#);
        assert!(observe_core_frame(&frame));
    }

    #[test]
    fn conn_handle_tracks_lifecycle_and_sorting() {
        let handle = flclash_live_conn_new();
        assert!(!handle.is_null());
        unsafe {
            assert_eq!(flclash_live_conn_is_empty_handle(handle), 1);
            let payload = br#"{"epoch":1,"full":true,"added":[{"id":"a","upload":1,"download":5,"startUs":10},{"id":"b","upload":2,"download":1,"startUs":20}]}"#;
            assert_eq!(
                flclash_live_conn_apply_delta_handle(handle, payload.as_ptr(), payload.len(), 1000, 0),
                1
            );
            assert_eq!(flclash_live_conn_is_empty_handle(handle), 0);
            let slice = flclash_live_conn_rank_counters_handle(handle, 0);
            let bytes = std::slice::from_raw_parts(slice.ptr, slice.len);
            let json: serde_json::Value = serde_json::from_slice(bytes).unwrap();
            assert_eq!(json["items"][0]["id"], "b");
            crate::ffi_common::flclash_buf_free(slice.ptr, slice.len, slice.cap);
            flclash_live_conn_clear_handle(handle);
            assert_eq!(flclash_live_conn_is_empty_handle(handle), 1);
            flclash_live_conn_free(handle);
        }
    }
}
