use fc_core::concord_stream::ConcordStreamEngine;
use fc_core::helper_protocol::{
    build_start_payload, build_stop_payload, is_pre_spawn_helper_error, is_valid_hex_128,
    validate_start_response, validate_stop_response,
};
use fc_core::launch_policy::{
    extract_os_error_from_message, is_policy_blocked_launch, resolve_launch_os_error,
};
use fc_core::lifecycle_machine::{LifecycleArbitrator, LifecycleTarget};
use fc_types::helper_rpc::CoreKernel;
use flutter_rust_bridge::frb;
use std::sync::Mutex;

#[derive(Clone, Debug)]
pub struct ConcordStreamView {
    pub connection_count: i64,
    pub current_up: i64,
    pub current_down: i64,
    pub total_up: i64,
    pub total_down: i64,
}

#[frb(sync)]
pub fn is_policy_blocked_launch_sync(
    helper_code: Option<String>,
    message: String,
    details_os_error: Option<i32>,
    process_exit_code: Option<i32>,
) -> bool {
    is_policy_blocked_launch(
        helper_code.as_deref(),
        &message,
        details_os_error,
        process_exit_code,
    )
}

#[frb(sync)]
pub fn resolve_launch_os_error_sync(
    helper_code: Option<String>,
    message: String,
    details_os_error: Option<i32>,
    process_exit_code: Option<i32>,
) -> Option<i32> {
    resolve_launch_os_error(
        helper_code.as_deref(),
        &message,
        details_os_error,
        process_exit_code,
    )
}

#[frb(sync)]
pub fn extract_os_error_from_message_sync(message: String) -> Option<i32> {
    extract_os_error_from_message(&message)
}

#[frb(sync)]
pub fn read_core_manifest_json_sync(path: String) -> Result<String, String> {
    let data = fc_core::core_manifest::read_core_manifest(std::path::Path::new(&path));
    serde_json::to_string(&data).map_err(|e| e.to_string())
}

#[frb(sync)]
pub fn is_valid_hex_128_sync(value: String) -> bool {
    is_valid_hex_128(&value)
}

#[frb(sync)]
pub fn is_pre_spawn_helper_error_sync(code: String) -> bool {
    is_pre_spawn_helper_error(&code)
}

#[frb(sync)]
pub fn build_helper_start_payload_json_sync(
    address: String,
    session_id: String,
    kernel: String,
    token: Option<String>,
) -> Result<String, String> {
    let parsed_kernel = if kernel == "concord" {
        CoreKernel::Concord
    } else {
        CoreKernel::Mihomo
    };
    let payload = build_start_payload(&address, &session_id, parsed_kernel, token.as_deref())
        .map_err(|e| e.to_string())?;
    serde_json::to_string(&payload).map_err(|e| e.to_string())
}

#[frb(sync)]
pub fn build_helper_stop_payload_json_sync(session_id: String) -> Result<String, String> {
    let payload = build_stop_payload(&session_id).map_err(|e| e.to_string())?;
    serde_json::to_string(&payload).map_err(|e| e.to_string())
}

#[frb(sync)]
pub fn validate_helper_start_response_json_sync(
    expected_session_id: String,
    body_json: String,
) -> Result<String, String> {
    let parsed =
        validate_start_response(&expected_session_id, &body_json).map_err(|e| e.to_string())?;
    serde_json::to_string(&parsed).map_err(|e| e.to_string())
}

#[frb(sync)]
pub fn validate_helper_stop_response_json_sync(
    expected_session_id: String,
    body_json: String,
) -> Result<String, String> {
    let parsed =
        validate_stop_response(&expected_session_id, &body_json).map_err(|e| e.to_string())?;
    serde_json::to_string(&parsed).map_err(|e| e.to_string())
}

#[frb(opaque)]
pub struct LifecycleArbitratorBridge {
    inner: Mutex<LifecycleArbitrator>,
}

impl LifecycleArbitratorBridge {
    #[frb(sync)]
    pub fn create() -> Self {
        Self {
            inner: Mutex::new(LifecycleArbitrator::new()),
        }
    }

    #[frb(sync)]
    pub fn snapshot_json(&self) -> Result<String, String> {
        let guard = self.inner.lock().map_err(|_| "lock poisoned".to_string())?;
        serde_json::to_string(&guard.snapshot()).map_err(|e| e.to_string())
    }

    #[frb(sync)]
    pub fn submit_json(&self, target: String) -> Result<String, String> {
        let parsed = match target.as_str() {
            "running" => LifecycleTarget::Running,
            "restarted" => LifecycleTarget::Restarted,
            "stopped" => LifecycleTarget::Stopped,
            "closed" => LifecycleTarget::Closed,
            _ => return Err(format!("invalid lifecycle target: {target}")),
        };
        let mut guard = self.inner.lock().map_err(|_| "lock poisoned".to_string())?;
        serde_json::to_string(&guard.submit(parsed)).map_err(|e| e.to_string())
    }

    #[frb(sync)]
    pub fn complete(&self, revision: u64, succeeded: bool) -> Result<String, String> {
        let mut guard = self.inner.lock().map_err(|_| "lock poisoned".to_string())?;
        let disposition = guard.complete(revision, succeeded);
        serde_json::to_string(&disposition).map_err(|e| e.to_string())
    }
}

#[frb(opaque)]
pub struct ConcordStreamBridge {
    inner: Mutex<ConcordStreamEngine>,
}

impl ConcordStreamBridge {
    #[frb(sync)]
    pub fn create() -> Self {
        Self {
            inner: Mutex::new(ConcordStreamEngine::new()),
        }
    }

    #[frb(sync)]
    pub fn reset_all(&self) -> Result<(), String> {
        let mut guard = self.inner.lock().map_err(|_| "lock poisoned".to_string())?;
        guard.reset_all();
        Ok(())
    }

    #[frb(sync)]
    pub fn reset_traffic(&self) -> Result<(), String> {
        let mut guard = self.inner.lock().map_err(|_| "lock poisoned".to_string())?;
        guard.reset_traffic();
        Ok(())
    }

    #[frb(sync)]
    pub fn apply_traffic_batch_json(&self, items_json: String) -> Result<(), String> {
        let items: Vec<serde_json::Value> =
            serde_json::from_str(&items_json).map_err(|e| e.to_string())?;
        let mut guard = self.inner.lock().map_err(|_| "lock poisoned".to_string())?;
        guard.apply_traffic_batch(&items);
        Ok(())
    }

    #[frb(sync)]
    pub fn snapshot_sync(&self) -> Result<ConcordStreamView, String> {
        let guard = self.inner.lock().map_err(|_| "lock poisoned".to_string())?;
        let snap = guard.snapshot();
        Ok(ConcordStreamView {
            connection_count: snap.connection_count as i64,
            current_up: snap.current_traffic.up,
            current_down: snap.current_traffic.down,
            total_up: snap.total_traffic.up,
            total_down: snap.total_traffic.down,
        })
    }

    #[frb(sync)]
    pub fn connections_json(&self) -> Result<String, String> {
        let guard = self.inner.lock().map_err(|_| "lock poisoned".to_string())?;
        serde_json::to_string(&guard.connections()).map_err(|e| e.to_string())
    }

    #[frb(sync)]
    pub fn apply_connection_batch_json(
        &self,
        items_json: String,
        resync: bool,
        now_millis: i64,
        windows_ci: bool,
        is_android: bool,
    ) -> Result<String, String> {
        let items: Vec<serde_json::Value> =
            serde_json::from_str(&items_json).map_err(|e| e.to_string())?;
        let res = {
            let mut guard = self.inner.lock().map_err(|_| "lock poisoned".to_string())?;
            guard.apply_connection_batch(&items, resync, now_millis, windows_ci, is_android)
        };
        if let Some(stats) = &res.stats_delta {
            crate::ffi_core_bridge::ingest_stats_delta(stats);
        }
        serde_json::to_string(&res).map_err(|e| e.to_string())
    }

    #[frb(sync)]
    pub fn build_delta_json(
        &self,
        request_epoch: u64,
        full: bool,
        release: bool,
        now_us: i64,
    ) -> Result<String, String> {
        let mut guard = self.inner.lock().map_err(|_| "lock poisoned".to_string())?;
        let delta = guard.build_delta(request_epoch, full, release, now_us);
        serde_json::to_string(&delta).map_err(|e| e.to_string())
    }
}
