use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use std::collections::{BTreeMap, HashMap, HashSet};
use std::net::IpAddr;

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
pub struct ConcordTrafficDelta {
    pub process_key: String,
    pub direct_up: u64,
    pub direct_down: u64,
    pub proxy_up: u64,
    pub proxy_down: u64,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ConcordEndpointDelta {
    pub process_key: String,
    pub kind: u8,
    pub value: String,
    pub count_delta: u64,
    pub last_seen_millis: i64,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ConcordStatsDelta {
    pub now_millis: i64,
    pub windows_ci: bool,
    pub traffic: Vec<ConcordTrafficDelta>,
    pub endpoints: Vec<ConcordEndpointDelta>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ConcordConnectionRecord {
    pub id: String,
    pub upload: i64,
    pub download: i64,
    #[serde(default)]
    pub failure: Option<Value>,
    pub raw: Value,
}

impl ConcordConnectionRecord {
    fn snapshot_raw(&self) -> Value {
        let mut out = self.raw.clone();
        if let Some(obj) = out.as_object_mut() {
            obj.insert("upload".to_string(), json!(self.upload));
            obj.insert("download".to_string(), json!(self.download));
        }
        out
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ConcordStreamSnapshot {
    pub connection_count: usize,
    pub current_traffic: TrafficSample,
    pub total_traffic: TrafficSample,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ConcordBatchResult {
    pub epoch: u64,
    pub newly_opened: Vec<Value>,
    pub total_connections: usize,
    pub current_traffic: TrafficSample,
    pub total_traffic: TrafficSample,
    #[serde(skip_serializing)]
    pub stats_delta: Option<ConcordStatsDelta>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ConcordDeltaSnapshot {
    pub epoch: u64,
    pub full: bool,
    pub total: usize,
    pub elapsed_us: i64,
    pub added: Vec<Value>,
    pub updated: Vec<ConnectionCounters>,
    pub closed: Vec<String>,
}

enum TrafficKind {
    Ignore,
    Direct,
    Proxy,
}

fn value_to_i64(value: Option<&Value>, fallback: i64) -> i64 {
    value
        .and_then(|v| v.as_i64().or_else(|| v.as_f64().map(|n| n as i64)))
        .unwrap_or(fallback)
}

fn value_to_str(value: Option<&Value>) -> String {
    match value {
        Some(Value::String(s)) => s.clone(),
        Some(Value::Number(n)) => n.to_string(),
        Some(Value::Bool(b)) => b.to_string(),
        _ => String::new(),
    }
}

fn parse_ip_literal(raw: &str) -> Option<String> {
    let mut trimmed = raw.trim();
    if trimmed.is_empty() {
        return None;
    }
    if trimmed.starts_with('[') && trimmed.ends_with(']') && trimmed.len() >= 2 {
        trimmed = &trimmed[1..trimmed.len() - 1];
    }
    let addr: IpAddr = trimmed.parse().ok()?;
    match addr {
        IpAddr::V4(v4) if v4.is_unspecified() => None,
        IpAddr::V6(v6) if v6.is_unspecified() => None,
        IpAddr::V6(v6) => {
            if let Some(v4) = v6.to_ipv4_mapped() {
                Some(v4.to_string())
            } else {
                Some(v6.to_string())
            }
        }
        IpAddr::V4(v4) => Some(v4.to_string()),
    }
}

fn process_key_for(raw: &Value, windows_ci: bool, is_android: bool) -> String {
    let Some(obj) = raw.as_object() else {
        return String::new();
    };
    let process = value_to_str(obj.get("process")).trim().to_string();
    let process_path = value_to_str(obj.get("processPath")).trim().to_string();
    let chosen = if is_android {
        if !process.is_empty() {
            process
        } else {
            process_path
        }
    } else if !process_path.is_empty() {
        process_path
    } else {
        process
    };
    if !chosen.is_empty() {
        return if windows_ci {
            chosen.to_lowercase()
        } else {
            chosen
        };
    }
    let uid = value_to_i64(obj.get("uid"), 0);
    if uid != 0 {
        return format!("uid:{uid}");
    }
    String::new()
}

fn classify_traffic(raw: &Value) -> TrafficKind {
    let Some(chains) = raw.get("chains").and_then(Value::as_array) else {
        return TrafficKind::Ignore;
    };
    let Some(first) = chains.first() else {
        return TrafficKind::Ignore;
    };
    let exit = value_to_str(Some(first)).to_ascii_uppercase();
    if exit == "DIRECT" {
        TrafficKind::Direct
    } else if exit == "REJECT" || exit == "REJECT-DROP" {
        TrafficKind::Ignore
    } else {
        TrafficKind::Proxy
    }
}

fn record_traffic_delta(
    pending: &mut BTreeMap<String, [u64; 4]>,
    raw: &Value,
    delta_up: i64,
    delta_down: i64,
    windows_ci: bool,
    is_android: bool,
) {
    if delta_up <= 0 && delta_down <= 0 {
        return;
    }
    let kind = classify_traffic(raw);
    if matches!(kind, TrafficKind::Ignore) {
        return;
    }
    let key = process_key_for(raw, windows_ci, is_android);
    if key.is_empty() {
        return;
    }
    let bucket = pending.entry(key).or_insert([0; 4]);
    match kind {
        TrafficKind::Direct => {
            if delta_up > 0 {
                bucket[0] = bucket[0].saturating_add(delta_up as u64);
            }
            if delta_down > 0 {
                bucket[1] = bucket[1].saturating_add(delta_down as u64);
            }
        }
        TrafficKind::Proxy => {
            if delta_up > 0 {
                bucket[2] = bucket[2].saturating_add(delta_up as u64);
            }
            if delta_down > 0 {
                bucket[3] = bucket[3].saturating_add(delta_down as u64);
            }
        }
        TrafficKind::Ignore => {}
    }
}

fn record_endpoint(
    pending: &mut Vec<ConcordEndpointDelta>,
    raw: &Value,
    now_millis: i64,
    windows_ci: bool,
    is_android: bool,
) {
    let Some(obj) = raw.as_object() else {
        return;
    };
    let key = process_key_for(raw, windows_ci, is_android);
    if key.is_empty() {
        return;
    }
    let mut ip = parse_ip_literal(&value_to_str(obj.get("destinationIp")))
        .or_else(|| parse_ip_literal(&value_to_str(obj.get("remoteDestination"))));
    let raw_host = value_to_str(obj.get("host"));
    let sniff_host = value_to_str(obj.get("sniffHost"));
    let host = if raw_host.trim().is_empty() {
        sniff_host.trim()
    } else {
        raw_host.trim()
    };
    let mut domain: Option<String> = None;
    if !host.is_empty() {
        if let Some(host_ip) = parse_ip_literal(host) {
            ip.get_or_insert(host_ip);
        } else {
            let trimmed = host.strip_suffix('.').unwrap_or(host).to_lowercase();
            if !trimmed.is_empty() {
                domain = Some(trimmed);
            }
        }
    }
    if let Some(ip_val) = ip {
        pending.push(ConcordEndpointDelta {
            process_key: key.clone(),
            kind: 1,
            value: ip_val,
            count_delta: 1,
            last_seen_millis: now_millis,
        });
    }
    if let Some(domain_val) = domain {
        pending.push(ConcordEndpointDelta {
            process_key: key,
            kind: 2,
            value: domain_val,
            count_delta: 1,
            last_seen_millis: now_millis,
        });
    }
}

pub struct ConcordStreamEngine {
    connections: HashMap<String, ConcordConnectionRecord>,
    pending_added_ids: HashSet<String>,
    pending_updates: HashMap<String, ConnectionCounters>,
    pending_closed_ids: HashSet<String>,
    epoch: u64,
    delta_session_active: bool,
    last_delta_us: i64,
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
            last_delta_us: 0,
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

    pub fn snapshot(&self) -> ConcordStreamSnapshot {
        ConcordStreamSnapshot {
            connection_count: self.connections.len(),
            current_traffic: self.current_traffic,
            total_traffic: self.total_traffic,
        }
    }

    pub fn connections(&self) -> Vec<Value> {
        self.connections
            .values()
            .map(ConcordConnectionRecord::snapshot_raw)
            .collect()
    }

    pub fn reset_all(&mut self) {
        self.connections.clear();
        self.pending_added_ids.clear();
        self.pending_updates.clear();
        self.pending_closed_ids.clear();
        self.shrink_if_sparse();
        self.delta_session_active = false;
        self.current_traffic = TrafficSample::default();
        self.total_traffic = TrafficSample::default();
        self.epoch = self.epoch.saturating_add(1);
    }

    fn shrink_if_sparse(&mut self) {
        if self.connections.capacity() > 256
            && self.connections.len() * 4 <= self.connections.capacity()
        {
            self.connections.shrink_to_fit();
        }
        if self.pending_added_ids.capacity() > 256
            && self.pending_added_ids.len() * 4 <= self.pending_added_ids.capacity()
        {
            self.pending_added_ids.shrink_to_fit();
        }
        if self.pending_updates.capacity() > 256
            && self.pending_updates.len() * 4 <= self.pending_updates.capacity()
        {
            self.pending_updates.shrink_to_fit();
        }
        if self.pending_closed_ids.capacity() > 256
            && self.pending_closed_ids.len() * 4 <= self.pending_closed_ids.capacity()
        {
            self.pending_closed_ids.shrink_to_fit();
        }
    }

    pub fn reset_traffic(&mut self) {
        self.current_traffic = TrafficSample::default();
        self.total_traffic = TrafficSample::default();
    }

    pub fn apply_traffic_batch(&mut self, items: &[Value]) {
        let Some(last) = items.last().and_then(Value::as_object) else {
            return;
        };
        self.current_traffic = TrafficSample {
            up: value_to_i64(last.get("up"), 0),
            down: value_to_i64(last.get("down"), 0),
        };
        self.total_traffic = TrafficSample {
            up: value_to_i64(last.get("totalUp"), 0),
            down: value_to_i64(last.get("totalDown"), 0),
        };
    }

    pub fn apply_connection_batch(
        &mut self,
        items: &[Value],
        resync: bool,
        now_millis: i64,
        windows_ci: bool,
        is_android: bool,
    ) -> ConcordBatchResult {
        let mut newly_opened = Vec::new();
        let mut pending_traffic: BTreeMap<String, [u64; 4]> = BTreeMap::new();
        let mut pending_endpoints: Vec<ConcordEndpointDelta> = Vec::new();

        // Preserve byte totals across resync to avoid double-counting stats.redb.
        let prev_totals: Option<HashMap<String, (i64, i64)>> = if resync {
            Some(
                self.connections
                    .iter()
                    .map(|(id, rec)| (id.clone(), (rec.upload, rec.download)))
                    .collect(),
            )
        } else {
            None
        };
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
            if let Some(opened) = map.get("opened").and_then(Value::as_array) {
                for raw_item in opened {
                    let Some(obj) = raw_item.as_object() else {
                        continue;
                    };
                    let id = value_to_str(obj.get("id"));
                    if id.is_empty() {
                        continue;
                    }
                    let upload = value_to_i64(obj.get("upload"), 0);
                    let download = value_to_i64(obj.get("download"), 0);
                    let failure = obj.get("failure").filter(|v| !v.is_null()).cloned();
                    let prev_entry = self.connections.get(&id).map(|e| (e.upload, e.download));
                    let prior_total = prev_totals.as_ref().and_then(|m| m.get(&id).copied());
                    let had_prev = prev_entry.is_some();
                    let known_before = had_prev || prior_total.is_some();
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
                        newly_opened.push(raw_item.clone());
                    }
                    if self.delta_session_active && !had_prev {
                        self.pending_added_ids.insert(id.clone());
                        self.pending_closed_ids.remove(&id);
                    }
                    if !known_before && failure.is_none() {
                        record_endpoint(
                            &mut pending_endpoints,
                            raw_item,
                            now_millis,
                            windows_ci,
                            is_android,
                        );
                    }
                    if upload > 0 || download > 0 {
                        let (prev_up, prev_down) = prev_entry.or(prior_total).unwrap_or((0, 0));
                        record_traffic_delta(
                            &mut pending_traffic,
                            raw_item,
                            upload.saturating_sub(prev_up),
                            download.saturating_sub(prev_down),
                            windows_ci,
                            is_android,
                        );
                    }
                }
            }
            if let Some(counters) = map.get("counters").and_then(Value::as_array) {
                for raw_counter in counters {
                    let Some(obj) = raw_counter.as_object() else {
                        continue;
                    };
                    let id = value_to_str(obj.get("id"));
                    let Some(entry) = self.connections.get_mut(&id) else {
                        continue;
                    };
                    let next_up = value_to_i64(obj.get("upload"), entry.upload);
                    let next_down = value_to_i64(obj.get("download"), entry.download);
                    let delta_up = next_up.saturating_sub(entry.upload);
                    let delta_down = next_down.saturating_sub(entry.download);
                    if next_up != entry.upload || next_down != entry.download {
                        entry.upload = next_up;
                        entry.download = next_down;
                        if self.delta_session_active {
                            self.pending_updates.insert(
                                id.clone(),
                                ConnectionCounters {
                                    id,
                                    upload: next_up,
                                    download: next_down,
                                },
                            );
                        }
                        record_traffic_delta(
                            &mut pending_traffic,
                            &entry.raw,
                            delta_up,
                            delta_down,
                            windows_ci,
                            is_android,
                        );
                    }
                }
            }
            if let Some(closed) = map.get("closed").and_then(Value::as_array) {
                for raw_id in closed {
                    let id = value_to_str(Some(raw_id));
                    if id.is_empty() {
                        continue;
                    }
                    self.connections.remove(&id);
                    let was_pending_add = self.pending_added_ids.remove(&id);
                    self.pending_updates.remove(&id);
                    if self.delta_session_active && !was_pending_add {
                        self.pending_closed_ids.insert(id);
                    }
                }
            }
        }

        let stats_delta = if pending_traffic.is_empty() && pending_endpoints.is_empty() {
            None
        } else {
            let traffic = pending_traffic
                .into_iter()
                .map(|(process_key, vals)| ConcordTrafficDelta {
                    process_key,
                    direct_up: vals[0],
                    direct_down: vals[1],
                    proxy_up: vals[2],
                    proxy_down: vals[3],
                })
                .collect();
            Some(ConcordStatsDelta {
                now_millis,
                windows_ci,
                traffic,
                endpoints: pending_endpoints,
            })
        };

        self.shrink_if_sparse();
        ConcordBatchResult {
            epoch: self.epoch,
            newly_opened,
            total_connections: self.connections.len(),
            current_traffic: self.current_traffic,
            total_traffic: self.total_traffic,
            stats_delta,
        }
    }

    pub fn build_delta(
        &mut self,
        request_epoch: u64,
        full: bool,
        release: bool,
        now_us: i64,
    ) -> ConcordDeltaSnapshot {
        let elapsed_us = if self.last_delta_us > 0 && now_us > self.last_delta_us {
            now_us - self.last_delta_us
        } else {
            0
        };
        self.last_delta_us = now_us;

        if release {
            self.delta_session_active = false;
            self.pending_added_ids.clear();
            self.pending_updates.clear();
            self.pending_closed_ids.clear();
            return ConcordDeltaSnapshot {
                epoch: self.epoch,
                full: false,
                total: self.connections.len(),
                elapsed_us,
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
            let added = self
                .connections
                .values()
                .map(ConcordConnectionRecord::snapshot_raw)
                .collect();
            return ConcordDeltaSnapshot {
                epoch: self.epoch,
                full: true,
                total: self.connections.len(),
                elapsed_us,
                added,
                updated: Vec::new(),
                closed: Vec::new(),
            };
        }

        let added: Vec<Value> = self
            .pending_added_ids
            .drain()
            .filter_map(|id| {
                self.connections
                    .get(&id)
                    .map(ConcordConnectionRecord::snapshot_raw)
            })
            .collect();
        let updated: Vec<ConnectionCounters> =
            self.pending_updates.drain().map(|(_, v)| v).collect();
        let closed: Vec<String> = self.pending_closed_ids.drain().collect();
        ConcordDeltaSnapshot {
            epoch: self.epoch,
            full: false,
            total: self.connections.len(),
            elapsed_us,
            added,
            updated,
            closed,
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn tracks_numeric_ids_resync_totals_and_stats_deltas() {
        let mut engine = ConcordStreamEngine::new();
        let first = engine.build_delta(0, true, false, 1000);
        assert!(first.full);
        assert_eq!(first.epoch, 1);

        let batch = vec![json!({
            "opened": [{
                "id": 1,
                "upload": 10,
                "download": 20,
                "destinationIp": "::ffff:1.1.1.1",
                "host": "Example.COM.",
                "process": "curl",
                "chains": ["DIRECT"]
            }],
            "counters": [{"id": 1, "upload": 30, "download": 40}],
        })];
        let res = engine.apply_connection_batch(&batch, false, 5000, false, true);
        assert_eq!(res.newly_opened.len(), 1);
        assert_eq!(res.total_connections, 1);
        let stats = res.stats_delta.unwrap();
        assert_eq!(stats.traffic.len(), 1);
        assert_eq!(stats.traffic[0].direct_up, 30);
        assert_eq!(stats.traffic[0].direct_down, 40);
        assert_eq!(stats.endpoints.len(), 2);
        assert_eq!(stats.endpoints[0].value, "1.1.1.1");
        assert_eq!(stats.endpoints[1].value, "example.com");

        let delta = engine.build_delta(1, false, false, 2500);
        assert!(!delta.full);
        assert_eq!(delta.elapsed_us, 1500);
        assert_eq!(delta.added.len(), 1);
        assert_eq!(delta.added[0]["upload"], 30);
        assert_eq!(delta.updated.len(), 1);

        let resync_batch = vec![json!({
            "opened": [{
                "id": 1,
                "upload": 50,
                "download": 60,
                "process": "curl",
                "chains": ["DIRECT"]
            }]
        })];
        let resync = engine.apply_connection_batch(&resync_batch, true, 6000, false, true);
        assert_eq!(resync.epoch, 2);
        assert_eq!(resync.newly_opened.len(), 0);
        let rstats = resync.stats_delta.unwrap();
        assert_eq!(rstats.traffic[0].direct_up, 20);
        assert_eq!(rstats.traffic[0].direct_down, 20);
        assert!(rstats.endpoints.is_empty());

        let closed =
            engine.apply_connection_batch(&[json!({ "closed": [1] })], false, 7000, false, true);
        assert_eq!(closed.total_connections, 0);
    }

    #[test]
    fn falls_back_to_sniff_host_when_host_is_empty() {
        let mut engine = ConcordStreamEngine::new();
        let batch = vec![json!({
            "opened": [{
                "id": "s1",
                "host": "",
                "sniffHost": "Sniffed.Example.",
                "process": "curl",
                "chains": ["PROXY"]
            }]
        })];
        let res = engine.apply_connection_batch(&batch, false, 1000, false, true);
        let stats = res.stats_delta.unwrap();
        assert_eq!(stats.endpoints.len(), 1);
        assert_eq!(stats.endpoints[0].kind, 2);
        assert_eq!(stats.endpoints[0].value, "sniffed.example");
    }
}
