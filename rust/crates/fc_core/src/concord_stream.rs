use serde::{Deserialize, Serialize};
use std::collections::{HashMap, HashSet};

#[derive(Debug, Clone, Copy, PartialEq, Eq, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct TrafficSample {
    pub up: i64,
    pub down: i64,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ConnectionCounters {
    pub id: String,
    pub upload: i64,
    pub download: i64,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ConcordConnectionRecord {
    pub id: String,
    pub upload: i64,
    pub download: i64,
    #[serde(default)]
    pub failure: Option<serde_json::Value>,
    pub raw: serde_json::Value,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ConcordBatchResult {
    pub epoch: u64,
    pub newly_opened_ids: Vec<String>,
    pub total_connections: usize,
    pub current_traffic: TrafficSample,
    pub total_traffic: TrafficSample,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ConcordDeltaSnapshot {
    pub epoch: u64,
    pub full: bool,
    pub total: usize,
    pub added: Vec<serde_json::Value>,
    pub updated: Vec<ConnectionCounters>,
    pub closed: Vec<String>,
}

pub struct ConcordStreamEngine {
    connections: HashMap<String, ConcordConnectionRecord>,
    pending_added_ids: HashSet<String>,
    pending_updates: HashMap<String, ConnectionCounters>,
    pending_closed_ids: HashSet<String>,
    epoch: u64,
    delta_session_active: bool,
    current_traffic: TrafficSample,
    total_traffic: TrafficSample,
}

impl Default for ConcordStreamEngine {
    fn default() -> Self {
        Self::new()
    }
}

impl ConcordStreamEngine {
    pub fn new() -> Self {
        Self {
            connections: HashMap::new(),
            pending_added_ids: HashSet::new(),
            pending_updates: HashMap::new(),
            pending_closed_ids: HashSet::new(),
            epoch: 1,
            delta_session_active: false,
            current_traffic: TrafficSample::default(),
            total_traffic: TrafficSample::default(),
        }
    }

    pub fn epoch(&self) -> u64 {
        self.epoch
    }

    pub fn connection_count(&self) -> usize {
        self.connections.len()
    }

    pub fn reset_all(&mut self) {
        self.connections.clear();
        self.pending_added_ids.clear();
        self.pending_updates.clear();
        self.pending_closed_ids.clear();
        self.delta_session_active = false;
        self.current_traffic = TrafficSample::default();
        self.total_traffic = TrafficSample::default();
        self.epoch = self.epoch.saturating_add(1);
    }

    pub fn reset_traffic(&mut self) {
        self.current_traffic = TrafficSample::default();
        self.total_traffic = TrafficSample::default();
    }

    pub fn apply_traffic_batch(&mut self, items: &[serde_json::Value]) {
        let Some(last) = items.last().and_then(|v| v.as_object()) else {
            return;
        };
        let get_i64 = |key: &str| -> i64 {
            last.get(key)
                .and_then(|v| v.as_i64().or_else(|| v.as_f64().map(|n| n as i64)))
                .unwrap_or(0)
        };
        self.current_traffic = TrafficSample {
            up: get_i64("up"),
            down: get_i64("down"),
        };
        self.total_traffic = TrafficSample {
            up: get_i64("totalUp"),
            down: get_i64("totalDown"),
        };
    }

    pub fn apply_connection_batch(
        &mut self,
        items: &[serde_json::Value],
        resync: bool,
    ) -> ConcordBatchResult {
        let mut newly_opened_ids = Vec::new();
        let prev_totals: Option<HashMap<String, (i64, i64)>> = resync.then(|| {
            self.connections
                .iter()
                .map(|(k, v)| (k.clone(), (v.upload, v.download)))
                .collect()
        });
        if resync {
            self.connections.clear();
            self.pending_added_ids.clear();
            self.pending_updates.clear();
            self.pending_closed_ids.clear();
            self.epoch = self.epoch.saturating_add(1);
        }

        for batch in items {
            let Some(map) = batch.as_object() else {
                continue;
            };
            if let Some(opened) = map.get("opened").and_then(|v| v.as_array()) {
                for raw_item in opened {
                    let Some(obj) = raw_item.as_object() else {
                        continue;
                    };
                    let id = obj
                        .get("id")
                        .and_then(|v| v.as_str())
                        .unwrap_or("")
                        .to_string();
                    if id.is_empty() {
                        continue;
                    }
                    let upload = obj
                        .get("upload")
                        .and_then(|v| v.as_i64().or_else(|| v.as_f64().map(|n| n as i64)))
                        .unwrap_or(0);
                    let download = obj
                        .get("download")
                        .and_then(|v| v.as_i64().or_else(|| v.as_f64().map(|n| n as i64)))
                        .unwrap_or(0);
                    let failure = obj.get("failure").cloned();
                    let had_prev = self.connections.contains_key(&id);
                    let _ = prev_totals.as_ref().and_then(|m| m.get(&id));
                    self.connections.insert(
                        id.clone(),
                        ConcordConnectionRecord {
                            id: id.clone(),
                            upload,
                            download,
                            failure: failure.clone(),
                            raw: raw_item.clone(),
                        },
                    );
                    if !resync && !had_prev && failure.is_none() {
                        newly_opened_ids.push(id.clone());
                    }
                    if self.delta_session_active && !had_prev {
                        self.pending_added_ids.insert(id.clone());
                        self.pending_closed_ids.remove(&id);
                    }
                }
            }
            if let Some(counters) = map.get("counters").and_then(|v| v.as_array()) {
                for raw_counter in counters {
                    let Some(obj) = raw_counter.as_object() else {
                        continue;
                    };
                    let Some(id) = obj.get("id").and_then(|v| v.as_str()) else {
                        continue;
                    };
                    let Some(entry) = self.connections.get_mut(id) else {
                        continue;
                    };
                    let next_up = obj
                        .get("upload")
                        .and_then(|v| v.as_i64().or_else(|| v.as_f64().map(|n| n as i64)))
                        .unwrap_or(entry.upload);
                    let next_down = obj
                        .get("download")
                        .and_then(|v| v.as_i64().or_else(|| v.as_f64().map(|n| n as i64)))
                        .unwrap_or(entry.download);
                    if next_up != entry.upload || next_down != entry.download {
                        entry.upload = next_up;
                        entry.download = next_down;
                        if self.delta_session_active {
                            self.pending_updates.insert(
                                id.to_string(),
                                ConnectionCounters {
                                    id: id.to_string(),
                                    upload: next_up,
                                    download: next_down,
                                },
                            );
                        }
                    }
                }
            }
            if let Some(closed) = map.get("closed").and_then(|v| v.as_array()) {
                for raw_id in closed {
                    let Some(id) = raw_id.as_str() else {
                        continue;
                    };
                    if id.is_empty() {
                        continue;
                    }
                    self.connections.remove(id);
                    let was_pending_add = self.pending_added_ids.remove(id);
                    self.pending_updates.remove(id);
                    if self.delta_session_active && !was_pending_add {
                        self.pending_closed_ids.insert(id.to_string());
                    }
                }
            }
        }

        ConcordBatchResult {
            epoch: self.epoch,
            newly_opened_ids,
            total_connections: self.connections.len(),
            current_traffic: self.current_traffic,
            total_traffic: self.total_traffic,
        }
    }

    pub fn build_delta(
        &mut self,
        request_epoch: u64,
        full: bool,
        release: bool,
    ) -> ConcordDeltaSnapshot {
        if release {
            self.delta_session_active = false;
            self.pending_added_ids.clear();
            self.pending_updates.clear();
            self.pending_closed_ids.clear();
            return ConcordDeltaSnapshot {
                epoch: self.epoch,
                full: false,
                total: self.connections.len(),
                added: Vec::new(),
                updated: Vec::new(),
                closed: Vec::new(),
            };
        }

        self.delta_session_active = true;
        if full || request_epoch != self.epoch {
            self.pending_added_ids.clear();
            self.pending_updates.clear();
            self.pending_closed_ids.clear();
            let added = self.connections.values().map(|r| r.raw.clone()).collect();
            return ConcordDeltaSnapshot {
                epoch: self.epoch,
                full: true,
                total: self.connections.len(),
                added,
                updated: Vec::new(),
                closed: Vec::new(),
            };
        }

        let added: Vec<serde_json::Value> = self
            .pending_added_ids
            .drain()
            .filter_map(|id| self.connections.get(&id).map(|r| r.raw.clone()))
            .collect();
        let updated: Vec<ConnectionCounters> =
            self.pending_updates.drain().map(|(_, v)| v).collect();
        let closed: Vec<String> = self.pending_closed_ids.drain().collect();
        ConcordDeltaSnapshot {
            epoch: self.epoch,
            full: false,
            total: self.connections.len(),
            added,
            updated,
            closed,
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    #[test]
    fn tracks_opened_counters_closed_and_resync_epoch() {
        let mut engine = ConcordStreamEngine::new();
        let first = engine.build_delta(0, true, false);
        assert!(first.full);
        assert_eq!(first.epoch, 1);

        let batch = vec![json!({
            "opened": [{"id": "c1", "upload": 10, "download": 20}],
            "counters": [{"id": "c1", "upload": 30, "download": 40}],
        })];
        let res = engine.apply_connection_batch(&batch, false);
        assert_eq!(res.newly_opened_ids, vec!["c1".to_string()]);
        assert_eq!(res.total_connections, 1);

        let delta = engine.build_delta(1, false, false);
        assert!(!delta.full);
        assert_eq!(delta.added.len(), 1);
        assert_eq!(delta.updated.len(), 1);
        assert_eq!(delta.updated[0].upload, 30);

        let resync = engine.apply_connection_batch(&[], true);
        assert_eq!(resync.epoch, 2);
        assert_eq!(resync.total_connections, 0);
    }
}
