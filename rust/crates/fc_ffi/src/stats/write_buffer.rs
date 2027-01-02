use crate::stats::{endpoints, traffic};
use std::collections::HashMap;
use std::sync::Arc;
use std::time::{Duration, Instant};

pub const WRITE_BUFFER_MAX_BYTES: usize = 768 * 1024;
pub const WRITE_BUFFER_HIGH_WATERMARK_BYTES: usize = 576 * 1024;
pub const STATS_FLUSH_INTERVAL: Duration = Duration::from_secs(30);
const SHRINK_MIN_CAPACITY: usize = 256;

pub struct PendingStatsBatch {
    pub now_millis: i64,
    pub windows_ci: bool,
    pub traffic: Vec<traffic::TrafficDelta>,
    pub endpoints: Vec<endpoints::EndpointDelta>,
    pub rev_token: u64,
}

/// Coalesces traffic and endpoint deltas in bounded memory (<= 768 KB) and
/// commits them in a single redb transaction every 30s, at 75% high watermark,
/// on background/exit, or on reset to avoid continuous flash wear.
pub struct WriteBehindBuffer {
    traffic: HashMap<String, [u64; 4]>,
    endpoints: HashMap<(String, u8, String), (u64, i64)>,
    now_millis: i64,
    windows_ci: bool,
    approx_bytes: usize,
    dirty_seq: u64,
    last_flush: Instant,
    in_flight: Option<Arc<PendingStatsBatch>>,
}

impl Default for WriteBehindBuffer {
    fn default() -> Self {
        Self::new()
    }
}

impl WriteBehindBuffer {
    pub fn new() -> Self {
        Self {
            traffic: HashMap::new(),
            endpoints: HashMap::new(),
            now_millis: 0,
            windows_ci: false,
            approx_bytes: 0,
            dirty_seq: 0,
            last_flush: Instant::now(),
            in_flight: None,
        }
    }

    pub fn push(
        &mut self,
        now_millis: i64,
        windows_ci: bool,
        traffic_deltas: &[traffic::TrafficDelta],
        endpoint_deltas: &[endpoints::EndpointDelta],
    ) -> bool {
        let mut changed = false;
        if now_millis > self.now_millis {
            self.now_millis = now_millis;
        }
        self.windows_ci = windows_ci;

        for delta in traffic_deltas {
            if delta.direct_up == 0
                && delta.direct_down == 0
                && delta.proxy_up == 0
                && delta.proxy_down == 0
            {
                continue;
            }
            let key = endpoints::normalize_process_key(&delta.process_key, windows_ci);
            if key.is_empty() {
                continue;
            }
            let entry = if let Some(slot) = self.traffic.get_mut(key.as_str()) {
                slot
            } else {
                self.approx_bytes = self.approx_bytes.saturating_add(key.len() + 64);
                self.traffic.entry(key).or_insert([0; 4])
            };
            entry[0] = entry[0].saturating_add(delta.direct_up);
            entry[1] = entry[1].saturating_add(delta.direct_down);
            entry[2] = entry[2].saturating_add(delta.proxy_up);
            entry[3] = entry[3].saturating_add(delta.proxy_down);
            changed = true;
        }

        for delta in endpoint_deltas {
            if delta.kind != endpoints::KIND_IP && delta.kind != endpoints::KIND_DOMAIN {
                continue;
            }
            if delta.count_delta == 0 {
                continue;
            }
            let proc_key = endpoints::normalize_process_key(&delta.process_key, windows_ci);
            let value = delta.value.trim();
            if proc_key.is_empty() || value.is_empty() {
                continue;
            }
            let map_key = (proc_key, delta.kind, value.to_string());
            if let Some(slot) = self.endpoints.get_mut(&map_key) {
                slot.0 = slot.0.saturating_add(delta.count_delta);
                if delta.last_seen_millis > slot.1 {
                    slot.1 = delta.last_seen_millis;
                }
            } else {
                self.approx_bytes = self
                    .approx_bytes
                    .saturating_add(map_key.0.len() + map_key.2.len() + 64);
                self.endpoints
                    .insert(map_key, (delta.count_delta, delta.last_seen_millis));
            }
            changed = true;
        }

        if changed {
            self.dirty_seq = self.dirty_seq.wrapping_add(1).max(1);
        }
        self.approx_bytes >= WRITE_BUFFER_HIGH_WATERMARK_BYTES
    }

    pub fn is_empty(&self) -> bool {
        self.traffic.is_empty() && self.endpoints.is_empty()
    }

    pub fn approx_bytes(&self) -> usize {
        self.approx_bytes
    }

    pub fn next_flush_delay(&self, now: Instant) -> Option<Duration> {
        if self.is_empty() {
            return None;
        }
        if self.approx_bytes >= WRITE_BUFFER_HIGH_WATERMARK_BYTES {
            return Some(Duration::ZERO);
        }
        let elapsed = now.saturating_duration_since(self.last_flush);
        Some(STATS_FLUSH_INTERVAL.saturating_sub(elapsed))
    }

    pub fn take_batch(&mut self, now: Instant) -> Option<Arc<PendingStatsBatch>> {
        self.last_flush = now;
        if self.is_empty() {
            return None;
        }
        let traffic: Vec<traffic::TrafficDelta> = self
            .traffic
            .drain()
            .map(|(process_key, vals)| traffic::TrafficDelta {
                process_key,
                direct_up: vals[0],
                direct_down: vals[1],
                proxy_up: vals[2],
                proxy_down: vals[3],
            })
            .collect();
        let endpoints: Vec<endpoints::EndpointDelta> = self
            .endpoints
            .drain()
            .map(
                |((process_key, kind, value), (count_delta, last_seen_millis))| {
                    endpoints::EndpointDelta {
                        process_key,
                        kind,
                        value,
                        count_delta,
                        last_seen_millis,
                    }
                },
            )
            .collect();
        if self.traffic.capacity() > SHRINK_MIN_CAPACITY {
            self.traffic.shrink_to_fit();
        }
        if self.endpoints.capacity() > SHRINK_MIN_CAPACITY {
            self.endpoints.shrink_to_fit();
        }
        self.approx_bytes = 0;
        let batch = Arc::new(PendingStatsBatch {
            now_millis: self.now_millis,
            windows_ci: self.windows_ci,
            traffic,
            endpoints,
            rev_token: self.dirty_seq,
        });
        self.in_flight = Some(Arc::clone(&batch));
        Some(batch)
    }

    pub fn finish_in_flight(&mut self) {
        self.in_flight = None;
    }

    pub fn restore_in_flight(&mut self) {
        let Some(batch) = self.in_flight.take() else {
            return;
        };
        let _ = self.push(
            batch.now_millis,
            batch.windows_ci,
            &batch.traffic,
            &batch.endpoints,
        );
    }

    pub fn discard_endpoints_matching(
        &mut self,
        key: &str,
        match_type: &str,
        is_windows: bool,
        all: bool,
    ) {
        let reset_all = all || key.trim().is_empty();
        if reset_all {
            if !self.endpoints.is_empty() {
                self.endpoints.clear();
                self.recompute_approx_bytes();
                self.dirty_seq = self.dirty_seq.wrapping_add(1).max(1);
            }
            if self.endpoints.capacity() > SHRINK_MIN_CAPACITY {
                self.endpoints.shrink_to_fit();
            }
            return;
        }
        let target = endpoints::normalize_target_key_pub(key, match_type, is_windows);
        if target.is_empty() {
            return;
        }
        let before = self.endpoints.len();
        self.endpoints.retain(|(proc_key, _, _), _| {
            !endpoints::matches_process_key_pub(proc_key, &target, match_type, is_windows)
        });
        if self.endpoints.len() != before {
            self.recompute_approx_bytes();
            self.dirty_seq = self.dirty_seq.wrapping_add(1).max(1);
        }
    }

    pub fn discard_traffic_all(&mut self) {
        if !self.traffic.is_empty() {
            self.traffic.clear();
            self.recompute_approx_bytes();
            self.dirty_seq = self.dirty_seq.wrapping_add(1).max(1);
        }
        if self.traffic.capacity() > SHRINK_MIN_CAPACITY {
            self.traffic.shrink_to_fit();
        }
    }

    pub fn collect_traffic_overlay(&self) -> (u64, HashMap<String, [u64; 4]>) {
        if self.traffic.is_empty() && self.in_flight.is_none() {
            return (0, HashMap::new());
        }
        let mut out: HashMap<String, [u64; 4]> = HashMap::new();
        let mut rev = 0u64;
        if let Some(batch) = self.in_flight.as_ref() {
            rev = rev.wrapping_add(batch.rev_token);
            for d in &batch.traffic {
                let slot = out.entry(d.process_key.clone()).or_insert([0; 4]);
                slot[0] = slot[0].saturating_add(d.direct_up);
                slot[1] = slot[1].saturating_add(d.direct_down);
                slot[2] = slot[2].saturating_add(d.proxy_up);
                slot[3] = slot[3].saturating_add(d.proxy_down);
            }
        }
        if !self.traffic.is_empty() {
            rev = rev.wrapping_add(self.dirty_seq);
            for (k, v) in &self.traffic {
                let slot = out.entry(k.clone()).or_insert([0; 4]);
                slot[0] = slot[0].saturating_add(v[0]);
                slot[1] = slot[1].saturating_add(v[1]);
                slot[2] = slot[2].saturating_add(v[2]);
                slot[3] = slot[3].saturating_add(v[3]);
            }
        }
        (rev, out)
    }

    pub fn collect_endpoints_overlay_for(
        &self,
        target_key: &str,
        match_type: &str,
        is_windows: bool,
    ) -> (u64, HashMap<(u8, String), (u64, i64)>) {
        if self.endpoints.is_empty() && self.in_flight.is_none() {
            return (0, HashMap::new());
        }
        let mut out: HashMap<(u8, String), (u64, i64)> = HashMap::new();
        if let Some(batch) = self.in_flight.as_ref() {
            for d in &batch.endpoints {
                if endpoints::matches_process_key_pub(
                    &d.process_key,
                    target_key,
                    match_type,
                    is_windows,
                ) {
                    let slot = out.entry((d.kind, d.value.clone())).or_insert((0, 0));
                    slot.0 = slot.0.saturating_add(d.count_delta);
                    slot.1 = slot.1.max(d.last_seen_millis);
                }
            }
        }
        for ((proc_key, kind, value), (count_delta, last_seen)) in &self.endpoints {
            if endpoints::matches_process_key_pub(proc_key, target_key, match_type, is_windows) {
                let slot = out.entry((*kind, value.clone())).or_insert((0, 0));
                slot.0 = slot.0.saturating_add(*count_delta);
                slot.1 = slot.1.max(*last_seen);
            }
        }
        if out.is_empty() {
            return (0, out);
        }
        let mut hash = 14_695_981_039_346_656_037u64;
        for ((kind, value), (count_delta, last_seen)) in &out {
            let mut item_hash = 14_695_981_039_346_656_037u64;
            fnv_bytes(&mut item_hash, &[*kind]);
            fnv_bytes(&mut item_hash, value.as_bytes());
            fnv_bytes(&mut item_hash, &count_delta.to_le_bytes());
            fnv_bytes(&mut item_hash, &last_seen.to_le_bytes());
            hash = hash.wrapping_add(item_hash);
        }
        (hash.max(1), out)
    }

    fn recompute_approx_bytes(&mut self) {
        let tr: usize = self.traffic.keys().map(|k| k.len() + 64).sum();
        let ep: usize = self
            .endpoints
            .keys()
            .map(|(p, _, v)| p.len() + v.len() + 64)
            .sum();
        self.approx_bytes = tr.saturating_add(ep);
    }
}

fn fnv_bytes(hash: &mut u64, bytes: &[u8]) {
    for &b in bytes {
        *hash ^= u64::from(b);
        *hash = hash.wrapping_mul(1_099_511_628_211);
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn coalesces_deltas_overlays_reads_and_respects_watermark() {
        let mut buf = WriteBehindBuffer::new();
        let ep = vec![
            endpoints::EndpointDelta {
                process_key: "Chrome.exe".into(),
                kind: endpoints::KIND_DOMAIN,
                value: "example.com".into(),
                count_delta: 2,
                last_seen_millis: 100,
            },
            endpoints::EndpointDelta {
                process_key: "chrome.exe".into(),
                kind: endpoints::KIND_DOMAIN,
                value: "example.com".into(),
                count_delta: 3,
                last_seen_millis: 200,
            },
        ];
        assert!(!buf.push(200, true, &[], &ep));
        let (rev_a, overlay_a) = buf.collect_endpoints_overlay_for("chrome.exe", "", true);
        assert_ne!(rev_a, 0);
        assert_eq!(
            overlay_a.get(&(endpoints::KIND_DOMAIN, "example.com".into())),
            Some(&(5, 200))
        );
        let (rev_b, overlay_b) = buf.collect_endpoints_overlay_for("other.exe", "", true);
        assert_eq!(rev_b, 0);
        assert!(overlay_b.is_empty());

        let batch = buf.take_batch(Instant::now()).unwrap();
        assert_eq!(batch.endpoints.len(), 1);
        assert_eq!(batch.endpoints[0].count_delta, 5);
        // Overlay remains visible while in_flight commit runs.
        let (_, overlay_in_flight) = buf.collect_endpoints_overlay_for("chrome.exe", "", true);
        assert_eq!(
            overlay_in_flight.get(&(endpoints::KIND_DOMAIN, "example.com".into())),
            Some(&(5, 200))
        );
        buf.finish_in_flight();
        let (_, overlay_after) = buf.collect_endpoints_overlay_for("chrome.exe", "", true);
        assert!(overlay_after.is_empty());
    }
}
