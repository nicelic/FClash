use crate::ffi_common::FfiSlice;
use crate::live::connections::{ConnectionStore, ConnectionsDelta, SortOrder};
use crate::live::log_parse::parse_log_payload;
use crate::panic_guard::{guard_i32, guard_i64, guard_ptr, guard_slice, guard_unit};
use crate::stats::{endpoints, traffic, write_buffer::WriteBehindBuffer};
use fc_core::concord_stream::ConcordStatsDelta;
use fc_db::write_center::{run_write_in, WriteDomain};
use redb::Database;
use serde::Deserialize;
use std::ffi::c_void;
use std::path::Path;
use std::sync::mpsc::{self, RecvTimeoutError, SyncSender};
use std::sync::{Arc, Mutex, OnceLock, RwLock};
use std::thread;
use std::time::Instant;

const STATS_QUEUE_CAPACITY: usize = 1024;

struct StatsHandle {
    path: String,
    db: Arc<Database>,
    buffer: Arc<Mutex<WriteBehindBuffer>>,
    lifecycle: RwLock<bool>,
}

enum StatsCmd {
    Open {
        path: String,
        reply: SyncSender<i32>,
    },
    Close {
        reply: SyncSender<()>,
    },
    Flush {
        reply: SyncSender<()>,
    },
    Ingest(StatsDeltaPayload),
    EndpointsReset {
        req: EndpointResetReq,
        reply: SyncSender<i64>,
    },
    TrafficSetConfig {
        reset_days: i32,
        now_millis: i64,
        reply: SyncSender<Vec<u8>>,
    },
    TrafficReset {
        now_millis: i64,
        reply: SyncSender<Vec<u8>>,
    },
}

static STATS_DB: OnceLock<Mutex<Option<Arc<StatsHandle>>>> = OnceLock::new();
static STATS_WORKER: OnceLock<Option<SyncSender<StatsCmd>>> = OnceLock::new();

fn stats_db() -> &'static Mutex<Option<Arc<StatsHandle>>> {
    STATS_DB.get_or_init(|| Mutex::new(None))
}

fn stats_handle_clone() -> Option<Arc<StatsHandle>> {
    stats_db()
        .lock()
        .ok()
        .and_then(|guard| guard.as_ref().map(Arc::clone))
}

fn close_handle(handle: Arc<StatsHandle>) {
    if let Ok(mut closed) = handle.lifecycle.write() {
        *closed = true;
    }
    drop(handle);
}

fn with_active_stats_runtime<T, F>(f: F) -> Option<T>
where
    F: FnOnce(&StatsHandle) -> Option<T>,
{
    let handle = stats_handle_clone()?;
    let closed = handle.lifecycle.read().ok()?;
    if *closed {
        return None;
    }
    f(&handle)
}

fn with_active_stats_handle<T, F>(f: F) -> Option<T>
where
    F: FnOnce(&Database) -> Option<T>,
{
    with_active_stats_runtime(|handle| f(&handle.db))
}

fn flush_active_handle() {
    run_write_in(WriteDomain::Stats, || {
        let _ = with_active_stats_runtime(|handle| {
            let batch = handle.buffer.lock().ok()?.take_batch(Instant::now())?;
            let committed = handle.db.begin_write().map_err(|e| e.to_string()).and_then(
                |txn| {
                    if !batch.traffic.is_empty() {
                        let _ = traffic::ingest_in_txn(
                            &txn,
                            &batch.traffic,
                            batch.now_millis,
                            batch.windows_ci,
                        )?;
                    }
                    if !batch.endpoints.is_empty() {
                        let _ = endpoints::ingest_in_txn(
                            &txn,
                            &batch.endpoints,
                            batch.windows_ci,
                        )?;
                    }
                    txn.commit().map_err(|e| e.to_string())
                },
            );
            if let Ok(mut buf) = handle.buffer.lock() {
                if committed.is_ok() {
                    buf.finish_in_flight();
                } else {
                    buf.restore_in_flight();
                }
            }
            Some(())
        });
    });
}

fn run_stats_worker(rx: mpsc::Receiver<StatsCmd>) {
    loop {
        let next_delay = stats_handle_clone()
            .and_then(|h| {
                h.buffer
                    .lock()
                    .ok()
                    .and_then(|b| b.next_flush_delay(Instant::now()))
            });
        let cmd = match next_delay {
            Some(delay) => match rx.recv_timeout(delay) {
                Ok(cmd) => cmd,
                Err(RecvTimeoutError::Timeout) => {
                    flush_active_handle();
                    continue;
                }
                Err(RecvTimeoutError::Disconnected) => break,
            },
            None => match rx.recv() {
                Ok(cmd) => cmd,
                Err(_) => break,
            },
        };
        match cmd {
            StatsCmd::Open { path, reply } => {
                flush_active_handle();
                endpoints::release_active_session();
                let code = run_write_in(WriteDomain::Stats, || {
                    let prev = {
                        let Ok(mut guard) = stats_db().lock() else {
                            return -2;
                        };
                        if let Some(current) = guard.as_ref() {
                            if current.path == path {
                                return 0;
                            }
                        }
                        guard.take()
                    };
                    if let Some(old) = prev {
                        close_handle(old);
                    }
                    let db = match endpoints::open_db_file(Path::new(&path)) {
                        Ok(db) => db,
                        Err(_) => return -2,
                    };
                    if traffic::open_or_init(&db).is_err() {
                        return -2;
                    }
                    let handle = Arc::new(StatsHandle {
                        path,
                        db: Arc::new(db),
                        buffer: Arc::new(Mutex::new(WriteBehindBuffer::new())),
                        lifecycle: RwLock::new(false),
                    });
                    if let Ok(mut guard) = stats_db().lock() {
                        *guard = Some(handle);
                        0
                    } else {
                        -2
                    }
                });
                let _ = reply.send(code);
            }
            StatsCmd::Close { reply } => {
                flush_active_handle();
                endpoints::release_active_session();
                run_write_in(WriteDomain::Stats, || {
                    let prev = stats_db().lock().ok().and_then(|mut guard| guard.take());
                    if let Some(old) = prev {
                        close_handle(old);
                    }
                });
                let _ = reply.send(());
            }
            StatsCmd::Flush { reply } => {
                flush_active_handle();
                let _ = reply.send(());
            }
            StatsCmd::Ingest(payload) => {
                let needs_flush = with_active_stats_runtime(|handle| {
                    handle.buffer.lock().ok().map(|mut buf| {
                        buf.push(
                            payload.now_millis,
                            payload.windows_ci,
                            &payload.traffic,
                            &payload.endpoints,
                        )
                    })
                })
                .unwrap_or(false);
                if needs_flush {
                    flush_active_handle();
                }
            }
            StatsCmd::EndpointsReset { req, reply } => {
                let epoch = run_write_in(WriteDomain::Stats, || {
                    with_active_stats_runtime(|handle| {
                        if let Ok(mut buf) = handle.buffer.lock() {
                            buf.discard_endpoints_matching(
                                &req.key,
                                &req.match_type,
                                req.is_windows,
                                req.all,
                            );
                        }
                        endpoints::reset(
                            &handle.db,
                            &req.key,
                            &req.match_type,
                            req.is_windows,
                            req.all,
                        )
                        .ok()
                        .map(|v| v as i64)
                    })
                    .unwrap_or(-1)
                });
                let _ = reply.send(epoch);
            }
            StatsCmd::TrafficSetConfig {
                reset_days,
                now_millis,
                reply,
            } => {
                flush_active_handle();
                let bytes = run_write_in(WriteDomain::Stats, || {
                    with_active_stats_handle(|db| {
                        traffic::set_reset_days(db, reset_days, now_millis)
                            .ok()
                            .and_then(|snap| serde_json::to_vec(&snap).ok())
                    })
                    .unwrap_or_default()
                });
                let _ = reply.send(bytes);
            }
            StatsCmd::TrafficReset { now_millis, reply } => {
                let bytes = run_write_in(WriteDomain::Stats, || {
                    with_active_stats_runtime(|handle| {
                        if let Ok(mut buf) = handle.buffer.lock() {
                            buf.discard_traffic_all();
                        }
                        traffic::reset(&handle.db, now_millis)
                            .ok()
                            .and_then(|snap| serde_json::to_vec(&snap).ok())
                    })
                    .unwrap_or_default()
                });
                let _ = reply.send(bytes);
            }
        }
    }
    flush_active_handle();
}

fn stats_worker_ensure() -> Option<&'static SyncSender<StatsCmd>> {
    STATS_WORKER
        .get_or_init(|| {
            let (tx, rx) = mpsc::sync_channel(STATS_QUEUE_CAPACITY);
            thread::Builder::new()
                .name("fc-stats-writer".to_string())
                .spawn(move || run_stats_worker(rx))
                .ok()
                .map(|_| tx)
        })
        .as_ref()
}

fn stats_worker_existing() -> Option<&'static SyncSender<StatsCmd>> {
    STATS_WORKER.get().and_then(Option::as_ref)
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

fn enqueue_stats_payload(payload: StatsDeltaPayload) {
    if payload.traffic.is_empty() && payload.endpoints.is_empty() {
        return;
    }
    if let Some(tx) = stats_worker_existing() {
        let _ = tx.try_send(StatsCmd::Ingest(payload));
    }
}

pub fn ingest_stats_delta(delta: &ConcordStatsDelta) {
    if delta.traffic.is_empty() && delta.endpoints.is_empty() {
        return;
    }
    let payload = StatsDeltaPayload {
        now_millis: delta.now_millis,
        windows_ci: delta.windows_ci,
        traffic: delta
            .traffic
            .iter()
            .map(|t| traffic::TrafficDelta {
                process_key: t.process_key.clone(),
                direct_up: t.direct_up,
                direct_down: t.direct_down,
                proxy_up: t.proxy_up,
                proxy_down: t.proxy_down,
            })
            .collect(),
        endpoints: delta
            .endpoints
            .iter()
            .map(|e| endpoints::EndpointDelta {
                process_key: e.process_key.clone(),
                kind: e.kind,
                value: e.value.clone(),
                count_delta: e.count_delta,
                last_seen_millis: e.last_seen_millis,
            })
            .collect(),
    };
    enqueue_stats_payload(payload);
}

pub fn ingest_stats_payload_json(bytes: &[u8]) {
    let Ok(payload) = serde_json::from_slice::<StatsDeltaPayload>(bytes) else {
        return;
    };
    enqueue_stats_payload(payload);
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
        if bytes.len() >= 8
            && bytes[0] == 0xF1
            && bytes[1] == 1
            && (bytes[2] == 4 || bytes[2] == 7 || bytes[2] == 8)
        {
            return i32::from(
                store
                    .apply_binary_frame_with_rebaseline(bytes, now_us, rebaseline != 0)
                    .unwrap_or(false),
            );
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
        let Some(tx) = stats_worker_ensure() else {
            return -2;
        };
        let (reply_tx, reply_rx) = mpsc::sync_channel(1);
        if tx
            .send(StatsCmd::Open {
                path: path_str.to_string(),
                reply: reply_tx,
            })
            .is_err()
        {
            return -2;
        }
        reply_rx.recv().unwrap_or(-2)
    })
}

#[no_mangle]
pub extern "C" fn flclash_stats_close() {
    guard_unit(|| {
        let Some(tx) = stats_worker_existing() else {
            return;
        };
        let (reply_tx, reply_rx) = mpsc::sync_channel(1);
        if tx.send(StatsCmd::Close { reply: reply_tx }).is_ok() {
            let _ = reply_rx.recv();
        }
    });
}

#[no_mangle]
pub extern "C" fn flclash_stats_flush() {
    guard_unit(|| {
        let Some(tx) = stats_worker_existing() else {
            return;
        };
        let (reply_tx, reply_rx) = mpsc::sync_channel(1);
        if tx.send(StatsCmd::Flush { reply: reply_tx }).is_ok() {
            let _ = reply_rx.recv();
        }
    });
}

#[no_mangle]
pub extern "C" fn flclash_stats_endpoints_release_session() {
    guard_unit(endpoints::release_active_session);
}

enum StatsReadResult {
    Closed,
    Ok(Vec<u8>),
    Error,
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
        let target_key =
            endpoints::normalize_target_key_pub(&req.key, &req.match_type, req.is_windows);
        let outcome = with_active_stats_runtime(|handle| {
            let (overlay_rev, overlay) = handle
                .buffer
                .lock()
                .ok()
                .map(|buf| {
                    buf.collect_endpoints_overlay_for(&target_key, &req.match_type, req.is_windows)
                })
                .unwrap_or_default();
            match endpoints::query_snapshot_with_overlay(&handle.db, &req, overlay_rev, &overlay) {
                Ok(snap) => Some(
                    serde_json::to_vec(&snap).map_or(StatsReadResult::Error, StatsReadResult::Ok),
                ),
                Err(_) => Some(StatsReadResult::Error),
            }
        })
        .unwrap_or(StatsReadResult::Closed);
        match outcome {
            StatsReadResult::Closed => serde_json::to_vec(&endpoints::empty_snapshot())
                .map_or_else(|_| FfiSlice::empty(), FfiSlice::from_vec),
            StatsReadResult::Ok(bytes) => FfiSlice::from_vec(bytes),
            StatsReadResult::Error => FfiSlice::empty(),
        }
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
        let Some(tx) = stats_worker_existing() else {
            return -1;
        };
        let (reply_tx, reply_rx) = mpsc::sync_channel(1);
        if tx
            .send(StatsCmd::EndpointsReset {
                req,
                reply: reply_tx,
            })
            .is_err()
        {
            return -1;
        }
        reply_rx.recv().unwrap_or(-1)
    })
}

#[no_mangle]
pub extern "C" fn flclash_stats_traffic_query(since_rev: u64) -> FfiSlice {
    guard_slice(|| {
        let outcome = with_active_stats_runtime(|handle| {
            let (overlay_rev, overlay) = handle
                .buffer
                .lock()
                .ok()
                .map(|buf| buf.collect_traffic_overlay())
                .unwrap_or_default();
            match traffic::query_since_with_overlay(&handle.db, since_rev, overlay_rev, &overlay) {
                Ok(snap) => Some(
                    serde_json::to_vec(&snap).map_or(StatsReadResult::Error, StatsReadResult::Ok),
                ),
                Err(_) => Some(StatsReadResult::Error),
            }
        })
        .unwrap_or(StatsReadResult::Closed);
        match outcome {
            StatsReadResult::Closed => serde_json::to_vec(&traffic::empty_snapshot())
                .map_or_else(|_| FfiSlice::empty(), FfiSlice::from_vec),
            StatsReadResult::Ok(bytes) => FfiSlice::from_vec(bytes),
            StatsReadResult::Error => FfiSlice::empty(),
        }
    })
}

#[no_mangle]
pub extern "C" fn flclash_stats_traffic_set_config(reset_days: i32, now_millis: i64) -> FfiSlice {
    guard_slice(|| {
        let Some(tx) = stats_worker_existing() else {
            return FfiSlice::empty();
        };
        let (reply_tx, reply_rx) = mpsc::sync_channel(1);
        if tx
            .send(StatsCmd::TrafficSetConfig {
                reset_days,
                now_millis,
                reply: reply_tx,
            })
            .is_err()
        {
            return FfiSlice::empty();
        }
        match reply_rx.recv() {
            Ok(bytes) if !bytes.is_empty() => FfiSlice::from_vec(bytes),
            _ => FfiSlice::empty(),
        }
    })
}

#[no_mangle]
pub extern "C" fn flclash_stats_traffic_reset(now_millis: i64) -> FfiSlice {
    guard_slice(|| {
        let Some(tx) = stats_worker_existing() else {
            return FfiSlice::empty();
        };
        let (reply_tx, reply_rx) = mpsc::sync_channel(1);
        if tx
            .send(StatsCmd::TrafficReset {
                now_millis,
                reply: reply_tx,
            })
            .is_err()
        {
            return FfiSlice::empty();
        }
        match reply_rx.recv() {
            Ok(bytes) if !bytes.is_empty() => FfiSlice::from_vec(bytes),
            _ => FfiSlice::empty(),
        }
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
