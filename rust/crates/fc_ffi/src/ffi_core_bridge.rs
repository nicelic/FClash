use crate::ffi_common::FfiSlice;
use crate::live::connections::{ConnectionStore, ConnectionsDelta, SortOrder};
use crate::live::log_parse::parse_log_payload;
use crate::panic_guard::{guard_i32, guard_i64, guard_ptr, guard_slice, guard_unit};
use crate::stats::{endpoints, traffic};
use fc_db::write_center::run_write;
use redb::Database;
use serde::Deserialize;
use std::ffi::c_void;
use std::path::Path;
use std::sync::{Arc, Mutex, OnceLock};

static STATS_DB: OnceLock<Mutex<Option<(String, Arc<Database>)>>> = OnceLock::new();

fn stats_db() -> &'static Mutex<Option<(String, Arc<Database>)>> {
    STATS_DB.get_or_init(|| Mutex::new(None))
}

fn stats_db_clone() -> Option<Arc<Database>> {
    stats_db()
        .lock()
        .ok()
        .and_then(|guard| guard.as_ref().map(|(_, db)| Arc::clone(db)))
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

pub fn ingest_stats_payload_json(bytes: &[u8]) {
    let Ok(payload) = serde_json::from_slice::<StatsDeltaPayload>(bytes) else {
        return;
    };
    if payload.traffic.is_empty() && payload.endpoints.is_empty() {
        return;
    }
    run_write(|| {
        let Some(db) = stats_db_clone() else {
            return;
        };
        if !payload.traffic.is_empty() {
            let _ = traffic::ingest(
                &db,
                &payload.traffic,
                payload.now_millis,
                payload.windows_ci,
            );
        }
        if !payload.endpoints.is_empty() {
            let _ = endpoints::ingest(&db, &payload.endpoints, payload.windows_ci);
        }
    });
}

fn ingest_stats_frame(frame: &[u8]) {
    if frame.len() <= 8 {
        return;
    }
    ingest_stats_payload_json(&frame[8..]);
}

/// Called synchronously by Go's Android stats hook; borrows `ptr` only for this call.
#[no_mangle]
pub unsafe extern "C" fn flclash_core_on_stats_frame(ptr: *const u8, len: usize) {
    guard_unit(|| {
        if ptr.is_null() || len < 8 {
            return;
        }
        let frame = std::slice::from_raw_parts(ptr, len);
        if frame[0] == 0xF1 && frame[1] == 1 && frame[2] == 6 {
            ingest_stats_frame(frame);
        }
    });
}

/// Returns `true` when the frame was consumed internally and must not wake Dart.
pub fn observe_core_frame(frame: &[u8]) -> bool {
    if frame.len() >= 8 && frame[0] == 0xF1 && frame[1] == 1 && frame[2] == 6 {
        ingest_stats_frame(frame);
        return true;
    }
    false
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
    guard_ptr(|| Box::into_raw(Box::new(ConnectionStore::default())).cast::<c_void>())
}

#[no_mangle]
pub unsafe extern "C" fn flclash_live_conn_free(ptr: *mut c_void) {
    guard_unit(|| {
        if !ptr.is_null() {
            drop(Box::from_raw(ptr.cast::<ConnectionStore>()));
        }
    });
}

#[no_mangle]
pub unsafe extern "C" fn flclash_live_conn_apply_delta_handle(
    handle: *mut c_void,
    ptr: *const u8,
    len: usize,
    now_us: i64,
    rebaseline: i32,
) -> i32 {
    guard_i32(0, || {
        if handle.is_null() || ptr.is_null() || len == 0 {
            return 0;
        }
        let store = &mut *handle.cast::<ConnectionStore>();
        let bytes = std::slice::from_raw_parts(ptr, len);
        if bytes.len() >= 8 && bytes[0] == 0xF1 && bytes[1] == 1 && (bytes[2] == 4 || bytes[2] == 7)
        {
            return i32::from(store.apply_binary_frame(bytes, now_us).unwrap_or(false));
        }
        let Ok(delta) = serde_json::from_slice::<ConnectionsDelta>(bytes) else {
            return 0;
        };
        i32::from(store.apply_delta(delta, now_us, rebaseline != 0))
    })
}

#[no_mangle]
pub unsafe extern "C" fn flclash_live_conn_rank_counters_bin_handle(
    handle: *mut c_void,
    sort_code: u8,
) -> FfiSlice {
    guard_slice(|| {
        if handle.is_null() {
            return FfiSlice::empty();
        }
        let store = &mut *handle.cast::<ConnectionStore>();
        FfiSlice::from_vec(store.query_ranked_counters_bin(sort_from_code(sort_code)))
    })
}

#[no_mangle]
pub unsafe extern "C" fn flclash_live_conn_clear_handle(handle: *mut c_void) {
    guard_unit(|| {
        if !handle.is_null() {
            (*handle.cast::<ConnectionStore>()).clear();
        }
    });
}

#[no_mangle]
pub unsafe extern "C" fn flclash_live_conn_is_empty_handle(handle: *mut c_void) -> i32 {
    guard_i32(1, || {
        if handle.is_null() {
            return 1;
        }
        i32::from((*handle.cast::<ConnectionStore>()).is_empty())
    })
}

#[no_mangle]
pub unsafe extern "C" fn flclash_live_parse_log(ptr: *const u8, len: usize) -> FfiSlice {
    guard_slice(|| {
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
    })
}

#[no_mangle]
pub unsafe extern "C" fn flclash_stats_open(path_ptr: *const u8, path_len: usize) -> i32 {
    guard_i32(-2, || {
        if path_ptr.is_null() || path_len == 0 {
            return -1;
        }
        let Ok(path_str) = std::str::from_utf8(std::slice::from_raw_parts(path_ptr, path_len))
        else {
            return -1;
        };
        run_write(|| {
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
            *guard = Some((path_str.to_string(), Arc::new(db)));
            0
        })
    })
}

#[no_mangle]
pub extern "C" fn flclash_stats_close() {
    guard_unit(|| {
        run_write(|| {
            if let Ok(mut guard) = stats_db().lock() {
                *guard = None;
            }
        });
    });
}

#[no_mangle]
pub unsafe extern "C" fn flclash_stats_endpoints_query(ptr: *const u8, len: usize) -> FfiSlice {
    guard_slice(|| {
        if ptr.is_null() || len == 0 {
            return FfiSlice::empty();
        }
        let Ok(req) = serde_json::from_slice::<endpoints::EndpointSnapshotReq>(
            std::slice::from_raw_parts(ptr, len),
        ) else {
            return FfiSlice::empty();
        };
        let Some(db) = stats_db_clone() else {
            return serde_json::to_vec(&endpoints::empty_snapshot())
                .map_or_else(|_| FfiSlice::empty(), FfiSlice::from_vec);
        };
        let Ok(snap) = endpoints::query_snapshot(&db, &req) else {
            return FfiSlice::empty();
        };
        serde_json::to_vec(&snap).map_or_else(|_| FfiSlice::empty(), FfiSlice::from_vec)
    })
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
    guard_i64(-1, || {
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
        run_write(|| {
            let Some(db) = stats_db_clone() else {
                return -1;
            };
            endpoints::reset(&db, &req.key, &req.match_type, req.is_windows, req.all)
                .map_or(-1, |epoch| epoch as i64)
        })
    })
}

#[no_mangle]
pub extern "C" fn flclash_stats_traffic_query(since_rev: u64) -> FfiSlice {
    guard_slice(|| {
        let Some(db) = stats_db_clone() else {
            return serde_json::to_vec(&traffic::empty_snapshot())
                .map_or_else(|_| FfiSlice::empty(), FfiSlice::from_vec);
        };
        traffic::query_since(&db, since_rev)
            .ok()
            .and_then(|snap| serde_json::to_vec(&snap).ok())
            .map_or_else(FfiSlice::empty, FfiSlice::from_vec)
    })
}

#[no_mangle]
pub extern "C" fn flclash_stats_traffic_set_config(reset_days: i32, now_millis: i64) -> FfiSlice {
    guard_slice(|| {
        run_write(|| {
            let Some(db) = stats_db_clone() else {
                return FfiSlice::empty();
            };
            traffic::set_reset_days(&db, reset_days, now_millis)
                .ok()
                .and_then(|snap| serde_json::to_vec(&snap).ok())
                .map_or_else(FfiSlice::empty, FfiSlice::from_vec)
        })
    })
}

#[no_mangle]
pub extern "C" fn flclash_stats_traffic_reset(now_millis: i64) -> FfiSlice {
    guard_slice(|| {
        run_write(|| {
            let Some(db) = stats_db_clone() else {
                return FfiSlice::empty();
            };
            traffic::reset(&db, now_millis)
                .ok()
                .and_then(|snap| serde_json::to_vec(&snap).ok())
                .map_or_else(FfiSlice::empty, FfiSlice::from_vec)
        })
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn consumes_stats_delta_frame_internally() {
        let mut frame = vec![0xF1, 1, 6, 0, 0, 0, 0, 0];
        frame.extend_from_slice(br#"{"nowMillis":1000,"traffic":[],"endpoints":[]}"#);
        assert!(observe_core_frame(&frame));
        let non_stats = vec![0xF1, 1, 4, 0, 0, 0, 0, 0];
        assert!(!observe_core_frame(&non_stats));
    }

    #[test]
    fn conn_handle_tracks_lifecycle_and_sorting() {
        let handle = flclash_live_conn_new();
        assert!(!handle.is_null());
        unsafe {
            assert_eq!(flclash_live_conn_is_empty_handle(handle), 1);
            let payload = concat!(
                r#"{"epoch":1,"full":true,"added":["#,
                r#"{"id":"a","upload":1,"download":5,"startUs":10},"#,
                r#"{"id":"b","upload":2,"download":1,"startUs":20}]}"#,
            )
            .as_bytes();
            let applied = flclash_live_conn_apply_delta_handle(
                handle,
                payload.as_ptr(),
                payload.len(),
                1000,
                0,
            );
            assert_eq!(applied, 1);
            assert_eq!(flclash_live_conn_is_empty_handle(handle), 0);
            let slice = flclash_live_conn_rank_counters_bin_handle(handle, 0);
            let bytes = std::slice::from_raw_parts(slice.ptr, slice.len);
            assert_eq!(bytes[0], 1);
            let count = u32::from_le_bytes([bytes[1], bytes[2], bytes[3], bytes[4]]);
            assert_eq!(count, 2);
            let id_len = u32::from_le_bytes([bytes[5], bytes[6], bytes[7], bytes[8]]) as usize;
            assert_eq!(&bytes[9..9 + id_len], b"b");
            crate::ffi_common::flclash_buf_free(slice.ptr, slice.len, slice.cap);
            flclash_live_conn_clear_handle(handle);
            assert_eq!(flclash_live_conn_is_empty_handle(handle), 1);
            flclash_live_conn_free(handle);
        }
    }
}
