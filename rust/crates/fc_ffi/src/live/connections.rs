use serde::{Deserialize, Serialize};
use std::cmp::Ordering;
use std::collections::{HashMap, HashSet};

const MIN_SAMPLE_GAP_US: i64 = 500_000;
const BIN_FRAME_MAGIC: u8 = 0xF1;
const BIN_FRAME_VERSION: u8 = 1;
const BIN_KIND_CONN_DELTA: u8 = 4;
const BIN_FLAG_DELTA_FULL: u8 = 1;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Default, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum SortOrder {
    #[default]
    TimeDesc,
    TimeAsc,
    SpeedDesc,
    SpeedAsc,
    TrafficDesc,
    TrafficAsc,
}

#[derive(Debug, Clone, Default, PartialEq, Deserialize, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct TrackerMetadata {
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub network: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub host: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub sniff_host: Option<String>,
    #[serde(
        default,
        rename = "destinationIP",
        skip_serializing_if = "Option::is_none"
    )]
    pub destination_ip: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub destination_port: Option<String>,
    #[serde(default, rename = "sourceIP", skip_serializing_if = "Option::is_none")]
    pub source_ip: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub source_port: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub process: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub process_path: Option<String>,
    #[serde(flatten, default, skip_serializing_if = "HashMap::is_empty")]
    pub other: HashMap<String, serde_json::Value>,
}

#[derive(Debug, Clone, Deserialize, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct TrackerItem {
    pub id: String,
    #[serde(default)]
    pub upload: i64,
    #[serde(default)]
    pub download: i64,
    #[serde(default)]
    pub upload_speed: i64,
    #[serde(default)]
    pub download_speed: i64,
    #[serde(default)]
    pub start: String,
    #[serde(default)]
    pub start_us: Option<i64>,
    #[serde(default)]
    pub chains: Vec<String>,
    #[serde(default)]
    pub rule: String,
    #[serde(default)]
    pub rule_payload: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub metadata: Option<TrackerMetadata>,
    #[serde(flatten, default, skip_serializing_if = "HashMap::is_empty")]
    pub extra: HashMap<String, serde_json::Value>,
}

#[derive(Debug, Clone, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct CounterDelta {
    pub id: String,
    pub upload: i64,
    pub download: i64,
}

#[derive(Debug, Clone, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ConnectionsDelta {
    #[serde(default)]
    pub epoch: u64,
    #[serde(default)]
    pub full: bool,
    #[serde(default)]
    pub elapsed_us: i64,
    #[serde(default)]
    pub added: Vec<TrackerItem>,
    #[serde(default)]
    pub updates: Vec<CounterDelta>,
    #[serde(default)]
    pub closed: Vec<String>,
}

#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct QueryResult {
    pub total: usize,
    pub changed: bool,
    pub items: Vec<TrackerItem>,
}

struct TrackedEntry {
    item: TrackerItem,
    upload: i64,
    download: i64,
    at_us: i64,
    upload_speed: i64,
    download_speed: i64,
    stamp: u64,
}

#[derive(Default)]
pub struct ConnectionStore {
    entries: HashMap<String, TrackedEntry>,
    active_speed_ids: HashSet<String>,
    last_epoch: u64,
    last_delta_at_us: Option<i64>,
    stamp: u64,
    version: u64,
    sorted_cache: Option<(SortOrder, u64, Vec<String>)>,
}

impl ConnectionStore {
    pub fn is_empty(&self) -> bool {
        self.entries.is_empty()
    }

    pub fn clear(&mut self) {
        self.entries.clear();
        self.active_speed_ids.clear();
        self.shrink_if_sparse();
        self.last_epoch = 0;
        self.last_delta_at_us = None;
        self.sorted_cache = None;
        self.version = self.version.wrapping_add(1);
    }

    fn shrink_if_sparse(&mut self) {
        if self.entries.capacity() > 256 && self.entries.len() * 4 <= self.entries.capacity() {
            self.entries.shrink_to_fit();
        }
        if self.active_speed_ids.capacity() > 256
            && self.active_speed_ids.len() * 4 <= self.active_speed_ids.capacity()
        {
            self.active_speed_ids.shrink_to_fit();
        }
    }

    pub fn apply_delta(&mut self, delta: ConnectionsDelta, now_us: i64, rebaseline: bool) -> bool {
        if delta.full
            || (delta.epoch != 0 && self.last_epoch != 0 && delta.epoch != self.last_epoch)
        {
            if delta.epoch != 0 {
                self.last_epoch = delta.epoch;
            }
            return self.apply_full(delta.added, now_us, rebaseline);
        }
        if delta.epoch != 0 {
            self.last_epoch = delta.epoch;
        }
        let sample_at_us = match (delta.elapsed_us > 0, self.last_delta_at_us) {
            (true, Some(prev)) => prev.saturating_add(delta.elapsed_us),
            _ => now_us,
        };
        self.last_delta_at_us = Some(sample_at_us);
        let mut changed = false;
        let mut touched: HashSet<String> = HashSet::new();
        let track_touched = !self.active_speed_ids.is_empty() && !delta.updates.is_empty();

        for id in delta.closed {
            if self.entries.remove(&id).is_some() {
                self.active_speed_ids.remove(&id);
                changed = true;
            }
        }
        for mut item in delta.added {
            item.upload_speed = 0;
            item.download_speed = 0;
            let id = item.id.clone();
            let upload = item.upload;
            let download = item.download;
            self.active_speed_ids.remove(&id);
            self.entries.insert(
                id,
                TrackedEntry {
                    item,
                    upload,
                    download,
                    at_us: sample_at_us,
                    upload_speed: 0,
                    download_speed: 0,
                    stamp: self.stamp,
                },
            );
            changed = true;
        }
        for upd in delta.updates {
            let Some(entry) = self.entries.get_mut(&upd.id) else {
                continue;
            };
            if track_touched {
                touched.insert(upd.id.clone());
            }
            let (up_spd, dn_spd, at_us) = compute_speed(
                entry.upload,
                entry.download,
                entry.upload_speed,
                entry.download_speed,
                entry.at_us,
                upd.upload,
                upd.download,
                sample_at_us,
            );
            let item_changed = entry.upload != upd.upload
                || entry.download != upd.download
                || entry.upload_speed != up_spd
                || entry.download_speed != dn_spd;
            entry.upload = upd.upload;
            entry.download = upd.download;
            entry.at_us = at_us;
            entry.upload_speed = up_spd;
            entry.download_speed = dn_spd;
            entry.item.upload = upd.upload;
            entry.item.download = upd.download;
            entry.item.upload_speed = up_spd;
            entry.item.download_speed = dn_spd;
            sync_active(&mut self.active_speed_ids, &upd.id, up_spd, dn_spd);
            if item_changed {
                changed = true;
            }
        }
        if !self.active_speed_ids.is_empty() {
            let mut idle = Vec::new();
            for id in &self.active_speed_ids {
                if track_touched && touched.contains(id) {
                    continue;
                }
                let Some(entry) = self.entries.get_mut(id) else {
                    idle.push(id.clone());
                    continue;
                };
                if sample_at_us.saturating_sub(entry.at_us) < MIN_SAMPLE_GAP_US {
                    continue;
                }
                entry.upload_speed = 0;
                entry.download_speed = 0;
                entry.at_us = sample_at_us;
                entry.item.upload_speed = 0;
                entry.item.download_speed = 0;
                idle.push(id.clone());
                changed = true;
            }
            for id in idle {
                self.active_speed_ids.remove(&id);
            }
        }
        if changed {
            self.shrink_if_sparse();
            self.sorted_cache = None;
            self.version = self.version.wrapping_add(1);
        }
        changed
    }

    pub fn apply_binary_frame(&mut self, frame: &[u8], now_us: i64) -> Option<bool> {
        self.apply_binary_frame_with_rebaseline(frame, now_us, false)
    }

    pub fn apply_binary_frame_with_rebaseline(
        &mut self,
        frame: &[u8],
        now_us: i64,
        rebaseline: bool,
    ) -> Option<bool> {
        let delta = match frame.get(2).copied() {
            Some(7) => decode_binary_counter_delta(frame)?,
            Some(8) => decode_binary_tracker_delta(frame)?,
            _ => decode_binary_conn_delta(frame)?,
        };
        Some(self.apply_delta(delta, now_us, rebaseline))
    }

    fn apply_full(&mut self, items: Vec<TrackerItem>, now_us: i64, rebaseline: bool) -> bool {
        self.stamp = self.stamp.wrapping_add(1);
        let stamp = self.stamp;
        self.last_delta_at_us = Some(now_us);
        let mut changed = false;

        for mut item in items {
            let id = item.id.clone();
            if let Some(prev) = self.entries.get_mut(&id) {
                prev.stamp = stamp;
                let (up_spd, dn_spd, at_us) = if rebaseline {
                    (prev.upload_speed, prev.download_speed, now_us)
                } else {
                    compute_speed(
                        prev.upload,
                        prev.download,
                        prev.upload_speed,
                        prev.download_speed,
                        prev.at_us,
                        item.upload,
                        item.download,
                        now_us,
                    )
                };
                let same = prev.upload == item.upload
                    && prev.download == item.download
                    && prev.upload_speed == up_spd
                    && prev.download_speed == dn_spd
                    && prev.item.start == item.start
                    && prev.item.start_us == item.start_us
                    && prev.item.rule == item.rule
                    && prev.item.rule_payload == item.rule_payload
                    && prev.item.chains == item.chains
                    && prev.item.metadata == item.metadata;
                prev.upload = item.upload;
                prev.download = item.download;
                prev.at_us = at_us;
                prev.upload_speed = up_spd;
                prev.download_speed = dn_spd;
                sync_active(&mut self.active_speed_ids, &id, up_spd, dn_spd);
                if !same {
                    item.upload_speed = up_spd;
                    item.download_speed = dn_spd;
                    prev.item = item;
                    changed = true;
                }
            } else {
                item.upload_speed = 0;
                item.download_speed = 0;
                let upload = item.upload;
                let download = item.download;
                self.active_speed_ids.remove(&id);
                self.entries.insert(
                    id,
                    TrackedEntry {
                        item,
                        upload,
                        download,
                        at_us: now_us,
                        upload_speed: 0,
                        download_speed: 0,
                        stamp,
                    },
                );
                changed = true;
            }
        }
        let before = self.entries.len();
        self.entries.retain(|id, entry| {
            let keep = entry.stamp == stamp;
            if !keep {
                self.active_speed_ids.remove(id);
            }
            keep
        });
        if self.entries.len() != before {
            changed = true;
        }
        if changed {
            self.sorted_cache = None;
            self.version = self.version.wrapping_add(1);
        }
        changed
    }

    /// Encodes `[u8 changed, u32 le count, (u32 le id_len, id_utf8, i64 le u, d, us, ds)*]`.
    pub fn query_ranked_counters_bin(&mut self, sort: SortOrder) -> Vec<u8> {
        let changed = self.ensure_sorted(sort);
        let Some((_, _, ordered)) = &self.sorted_cache else {
            return Vec::new();
        };
        let mut out = Vec::with_capacity(5 + ordered.len() * 64);
        out.push(u8::from(changed));
        let count_pos = out.len();
        out.extend_from_slice(&0u32.to_le_bytes());
        let mut written = 0u32;
        for id in ordered {
            let Some(e) = self.entries.get(id) else {
                continue;
            };
            let id_bytes = e.item.id.as_bytes();
            let Ok(id_len) = u32::try_from(id_bytes.len()) else {
                continue;
            };
            out.extend_from_slice(&id_len.to_le_bytes());
            out.extend_from_slice(id_bytes);
            out.extend_from_slice(&e.upload.to_le_bytes());
            out.extend_from_slice(&e.download.to_le_bytes());
            out.extend_from_slice(&e.upload_speed.to_le_bytes());
            out.extend_from_slice(&e.download_speed.to_le_bytes());
            written = written.saturating_add(1);
        }
        out[count_pos..count_pos + 4].copy_from_slice(&written.to_le_bytes());
        out
    }

    fn ensure_sorted(&mut self, sort: SortOrder) -> bool {
        let needs_rebuild = match &self.sorted_cache {
            Some((cached_sort, cached_ver, _)) => {
                *cached_sort != sort || *cached_ver != self.version
            }
            None => true,
        };
        if needs_rebuild {
            let mut ids: Vec<String> = self.entries.keys().cloned().collect();
            ids.sort_by(|a, b| compare_entries(&self.entries[a].item, &self.entries[b].item, sort));
            self.sorted_cache = Some((sort, self.version, ids));
        }
        needs_rebuild
    }

    pub fn query(
        &mut self,
        sort: SortOrder,
        query: &str,
        offset: usize,
        limit: usize,
    ) -> QueryResult {
        let needs_rebuild = self.ensure_sorted(sort);
        let ordered = &self.sorted_cache.as_ref().unwrap().2;
        let filter = query.trim().to_ascii_lowercase();
        let filtered: Vec<&TrackerItem> = ordered
            .iter()
            .filter_map(|id| self.entries.get(id).map(|e| &e.item))
            .filter(|item| filter.is_empty() || matches_query(item, &filter))
            .collect();
        let total = filtered.len();
        let slice = if offset >= total {
            Vec::new()
        } else {
            let end = offset.saturating_add(limit).min(total);
            filtered[offset..end].iter().map(|i| (*i).clone()).collect()
        };
        QueryResult {
            total,
            changed: needs_rebuild,
            items: slice,
        }
    }
}

fn matches_query(item: &TrackerItem, lower_query: &str) -> bool {
    if item.rule.to_ascii_lowercase().contains(lower_query)
        || item.rule_payload.to_ascii_lowercase().contains(lower_query)
        || item
            .chains
            .iter()
            .any(|c| c.to_ascii_lowercase().contains(lower_query))
    {
        return true;
    }
    if let Some(meta) = &item.metadata {
        for val in [
            meta.host.as_deref(),
            meta.sniff_host.as_deref(),
            meta.destination_ip.as_deref(),
            meta.process.as_deref(),
            meta.process_path.as_deref(),
            meta.source_ip.as_deref(),
        ]
        .into_iter()
        .flatten()
        {
            if val.to_ascii_lowercase().contains(lower_query) {
                return true;
            }
        }
    }
    false
}

fn compute_speed(
    prev_up: i64,
    prev_dn: i64,
    prev_up_spd: i64,
    prev_dn_spd: i64,
    prev_at_us: i64,
    up: i64,
    dn: i64,
    now_us: i64,
) -> (i64, i64, i64) {
    let elapsed = now_us.saturating_sub(prev_at_us);
    if elapsed < MIN_SAMPLE_GAP_US {
        return (prev_up_spd, prev_dn_spd, prev_at_us);
    }
    let seconds = elapsed as f64 / 1_000_000.0;
    let up_spd = ((up - prev_up).max(0) as f64 / seconds).round() as i64;
    let dn_spd = ((dn - prev_dn).max(0) as f64 / seconds).round() as i64;
    (up_spd, dn_spd, now_us)
}

fn sync_active(active: &mut HashSet<String>, id: &str, up_spd: i64, dn_spd: i64) {
    if up_spd > 0 || dn_spd > 0 {
        active.insert(id.to_string());
    } else {
        active.remove(id);
    }
}

fn compare_start(a: &TrackerItem, b: &TrackerItem) -> Ordering {
    match (a.start_us, b.start_us) {
        (Some(x), Some(y)) => x.cmp(&y),
        _ => a.start.cmp(&b.start),
    }
}

fn compare_entries(a: &TrackerItem, b: &TrackerItem, sort: SortOrder) -> Ordering {
    let speed_a = a.upload_speed.saturating_add(a.download_speed);
    let speed_b = b.upload_speed.saturating_add(b.download_speed);
    let traf_a = a.upload.saturating_add(a.download);
    let traf_b = b.upload.saturating_add(b.download);
    let primary = match sort {
        SortOrder::TimeDesc => compare_start(b, a),
        SortOrder::TimeAsc => compare_start(a, b),
        SortOrder::SpeedDesc => speed_b.cmp(&speed_a),
        SortOrder::SpeedAsc => speed_a.cmp(&speed_b),
        SortOrder::TrafficDesc => traf_b.cmp(&traf_a),
        SortOrder::TrafficAsc => traf_a.cmp(&traf_b),
    };
    primary
        .then_with(|| traf_b.cmp(&traf_a))
        .then_with(|| compare_start(b, a))
        .then_with(|| a.id.cmp(&b.id))
}

pub fn decode_binary_conn_delta(frame: &[u8]) -> Option<ConnectionsDelta> {
    if frame.len() < 8 + 8 + 1 + 4 + 8 + 4
        || frame[0] != BIN_FRAME_MAGIC
        || frame[1] != BIN_FRAME_VERSION
        || frame[2] != BIN_KIND_CONN_DELTA
    {
        return None;
    }
    let mut pos = 8usize;
    let epoch = read_u64(frame, &mut pos)?;
    let full = (read_u8(frame, &mut pos)? & BIN_FLAG_DELTA_FULL) != 0;
    let _total = read_u32(frame, &mut pos)?;
    let elapsed_us = read_u64(frame, &mut pos)? as i64;
    let added_len = read_u32(frame, &mut pos)? as usize;
    if pos.checked_add(added_len)? > frame.len() {
        return None;
    }
    let added = if added_len > 0 {
        serde_json::from_slice::<Vec<TrackerItem>>(&frame[pos..pos + added_len]).ok()?
    } else {
        Vec::new()
    };
    pos += added_len;
    let updates_count = read_u32(frame, &mut pos)? as usize;
    let mut updates = Vec::with_capacity(updates_count.min(4096));
    for _ in 0..updates_count {
        let id_len = read_u16(frame, &mut pos)? as usize;
        if pos.checked_add(id_len + 16)? > frame.len() {
            return None;
        }
        let id = std::str::from_utf8(&frame[pos..pos + id_len])
            .ok()?
            .to_string();
        pos += id_len;
        let upload = read_u64(frame, &mut pos)? as i64;
        let download = read_u64(frame, &mut pos)? as i64;
        updates.push(CounterDelta {
            id,
            upload,
            download,
        });
    }
    let closed_count = read_u32(frame, &mut pos)? as usize;
    let mut closed = Vec::with_capacity(closed_count.min(4096));
    for _ in 0..closed_count {
        let id_len = read_u16(frame, &mut pos)? as usize;
        if pos.checked_add(id_len)? > frame.len() {
            return None;
        }
        let id = std::str::from_utf8(&frame[pos..pos + id_len])
            .ok()?
            .to_string();
        pos += id_len;
        closed.push(id);
    }
    Some(ConnectionsDelta {
        epoch,
        full,
        elapsed_us,
        added,
        updates,
        closed,
    })
}

/// Decodes `[0xF1, 1, 7, 0..0, u64 le epoch, u64 le elapsed_us, u32 le updates, (u32 le id_len, id, i64 le u, d)*, u32 le closed, (u32 le id_len, id)*]`.
pub fn decode_binary_counter_delta(frame: &[u8]) -> Option<ConnectionsDelta> {
    if frame.len() < 8 + 8 + 8 + 4
        || frame[0] != BIN_FRAME_MAGIC
        || frame[1] != BIN_FRAME_VERSION
        || frame[2] != 7
    {
        return None;
    }
    let mut pos = 8usize;
    let epoch = read_u64(frame, &mut pos)?;
    let elapsed_us = read_u64(frame, &mut pos)? as i64;
    let updates_count = read_u32(frame, &mut pos)? as usize;
    let mut updates = Vec::with_capacity(updates_count.min(4096));
    for _ in 0..updates_count {
        let id_len = read_u32(frame, &mut pos)? as usize;
        if pos.checked_add(id_len)?.checked_add(16)? > frame.len() {
            return None;
        }
        let id = std::str::from_utf8(&frame[pos..pos + id_len])
            .ok()?
            .to_string();
        pos += id_len;
        let upload = read_u64(frame, &mut pos)? as i64;
        let download = read_u64(frame, &mut pos)? as i64;
        updates.push(CounterDelta {
            id,
            upload,
            download,
        });
    }
    let closed_count = read_u32(frame, &mut pos)? as usize;
    let mut closed = Vec::with_capacity(closed_count.min(4096));
    for _ in 0..closed_count {
        let id_len = read_u32(frame, &mut pos)? as usize;
        if pos.checked_add(id_len)? > frame.len() {
            return None;
        }
        let id = std::str::from_utf8(&frame[pos..pos + id_len])
            .ok()?
            .to_string();
        pos += id_len;
        closed.push(id);
    }
    Some(ConnectionsDelta {
        epoch,
        full: false,
        elapsed_us,
        added: Vec::new(),
        updates,
        closed,
    })
}

/// Decodes `[0xF1, 1, 8, flags, 0..0, u64 le epoch, u64 le elapsed_us, u32 le added, (u32 le id_len, id, i64 le u, d, start_us)*, u32 le updates, (u32 le id_len, id, i64 le u, d)*, u32 le closed, (u32 le id_len, id)*]`.
pub fn decode_binary_tracker_delta(frame: &[u8]) -> Option<ConnectionsDelta> {
    if frame.len() < 8 + 8 + 8 + 4
        || frame[0] != BIN_FRAME_MAGIC
        || frame[1] != BIN_FRAME_VERSION
        || frame[2] != 8
    {
        return None;
    }
    let full = (frame[3] & BIN_FLAG_DELTA_FULL) != 0;
    let mut pos = 8usize;
    let epoch = read_u64(frame, &mut pos)?;
    let elapsed_us = read_u64(frame, &mut pos)? as i64;
    let added_count = read_u32(frame, &mut pos)? as usize;
    let mut added = Vec::with_capacity(added_count.min(4096));
    for _ in 0..added_count {
        let id_len = read_u32(frame, &mut pos)? as usize;
        if pos.checked_add(id_len)?.checked_add(24)? > frame.len() {
            return None;
        }
        let id = std::str::from_utf8(&frame[pos..pos + id_len])
            .ok()?
            .to_string();
        pos += id_len;
        let upload = read_u64(frame, &mut pos)? as i64;
        let download = read_u64(frame, &mut pos)? as i64;
        let start_us = read_u64(frame, &mut pos)? as i64;
        added.push(TrackerItem {
            id,
            upload,
            download,
            upload_speed: 0,
            download_speed: 0,
            start: String::new(),
            start_us: Some(start_us),
            chains: Vec::new(),
            rule: String::new(),
            rule_payload: String::new(),
            metadata: None,
            extra: HashMap::new(),
        });
    }
    let updates_count = read_u32(frame, &mut pos)? as usize;
    let mut updates = Vec::with_capacity(updates_count.min(4096));
    for _ in 0..updates_count {
        let id_len = read_u32(frame, &mut pos)? as usize;
        if pos.checked_add(id_len)?.checked_add(16)? > frame.len() {
            return None;
        }
        let id = std::str::from_utf8(&frame[pos..pos + id_len])
            .ok()?
            .to_string();
        pos += id_len;
        let upload = read_u64(frame, &mut pos)? as i64;
        let download = read_u64(frame, &mut pos)? as i64;
        updates.push(CounterDelta {
            id,
            upload,
            download,
        });
    }
    let closed_count = read_u32(frame, &mut pos)? as usize;
    let mut closed = Vec::with_capacity(closed_count.min(4096));
    for _ in 0..closed_count {
        let id_len = read_u32(frame, &mut pos)? as usize;
        if pos.checked_add(id_len)? > frame.len() {
            return None;
        }
        let id = std::str::from_utf8(&frame[pos..pos + id_len])
            .ok()?
            .to_string();
        pos += id_len;
        closed.push(id);
    }
    Some(ConnectionsDelta {
        epoch,
        full,
        elapsed_us,
        added,
        updates,
        closed,
    })
}

fn read_u8(buf: &[u8], pos: &mut usize) -> Option<u8> {
    let val = *buf.get(*pos)?;
    *pos += 1;
    Some(val)
}

fn read_u16(buf: &[u8], pos: &mut usize) -> Option<u16> {
    let slice = buf.get(*pos..*pos + 2)?;
    *pos += 2;
    Some(u16::from_le_bytes([slice[0], slice[1]]))
}

fn read_u32(buf: &[u8], pos: &mut usize) -> Option<u32> {
    let slice = buf.get(*pos..*pos + 4)?;
    *pos += 4;
    Some(u32::from_le_bytes([slice[0], slice[1], slice[2], slice[3]]))
}

fn read_u64(buf: &[u8], pos: &mut usize) -> Option<u64> {
    let slice = buf.get(*pos..*pos + 8)?;
    *pos += 8;
    Some(u64::from_le_bytes([
        slice[0], slice[1], slice[2], slice[3], slice[4], slice[5], slice[6], slice[7],
    ]))
}

#[cfg(test)]
mod tests {
    use super::*;

    fn make_item(id: &str, up: i64, down: i64, start: &str) -> TrackerItem {
        TrackerItem {
            id: id.to_string(),
            upload: up,
            download: down,
            upload_speed: 0,
            download_speed: 0,
            start: start.to_string(),
            start_us: None,
            chains: vec!["Proxy".to_string()],
            rule: "Match".to_string(),
            rule_payload: String::new(),
            metadata: Some(TrackerMetadata {
                host: Some("example.com".to_string()),
                ..Default::default()
            }),
            extra: HashMap::new(),
        }
    }

    #[test]
    fn computes_speeds_sorts_and_zeroes_idle_entries() {
        let mut store = ConnectionStore::default();
        store.apply_delta(
            ConnectionsDelta {
                epoch: 1,
                full: true,
                elapsed_us: 0,
                added: vec![make_item("a", 100, 200, "2026-01-01T00:00:01Z")],
                updates: vec![],
                closed: vec![],
            },
            1_000_000,
            false,
        );
        store.apply_delta(
            ConnectionsDelta {
                epoch: 1,
                full: false,
                elapsed_us: 1_000_000,
                added: vec![],
                updates: vec![CounterDelta {
                    id: "a".to_string(),
                    upload: 1100,
                    download: 2200,
                }],
                closed: vec![],
            },
            2_000_000,
            false,
        );
        let res = store.query(SortOrder::SpeedDesc, "", 0, 10);
        assert_eq!(res.items[0].upload_speed, 1000);
        assert_eq!(res.items[0].download_speed, 2000);

        store.apply_delta(
            ConnectionsDelta {
                epoch: 1,
                full: false,
                elapsed_us: 1_000_000,
                added: vec![],
                updates: vec![],
                closed: vec![],
            },
            3_000_000,
            false,
        );
        let idle = store.query(SortOrder::SpeedDesc, "", 0, 10);
        assert_eq!(idle.items[0].upload_speed, 0);
        assert_eq!(idle.items[0].download_speed, 0);
    }

    #[test]
    fn decodes_binary_counter_delta_and_encodes_ranked_bin() {
        let mut store = ConnectionStore::default();
        store.apply_delta(
            ConnectionsDelta {
                epoch: 7,
                full: true,
                elapsed_us: 0,
                added: vec![
                    make_item("a", 100, 200, "2026-01-01T00:00:01Z"),
                    make_item("b", 10, 20, "2026-01-01T00:00:02Z"),
                ],
                updates: vec![],
                closed: vec![],
            },
            1_000_000,
            false,
        );
        let mut frame = vec![BIN_FRAME_MAGIC, BIN_FRAME_VERSION, 7, 0, 0, 0, 0, 0];
        frame.extend_from_slice(&7u64.to_le_bytes());
        frame.extend_from_slice(&1_000_000i64.to_le_bytes());
        frame.extend_from_slice(&1u32.to_le_bytes());
        frame.extend_from_slice(&1u32.to_le_bytes());
        frame.extend_from_slice(b"a");
        frame.extend_from_slice(&1100i64.to_le_bytes());
        frame.extend_from_slice(&2200i64.to_le_bytes());
        frame.extend_from_slice(&1u32.to_le_bytes());
        frame.extend_from_slice(&1u32.to_le_bytes());
        frame.extend_from_slice(b"b");

        let decoded = decode_binary_counter_delta(&frame).unwrap();
        assert_eq!(decoded.epoch, 7);
        assert_eq!(decoded.updates.len(), 1);
        assert_eq!(decoded.closed, vec!["b".to_string()]);
        assert!(store.apply_binary_frame(&frame, 2_000_000).unwrap());

        let bin = store.query_ranked_counters_bin(SortOrder::SpeedDesc);
        assert_eq!(bin[0], 1);
        let count = u32::from_le_bytes([bin[1], bin[2], bin[3], bin[4]]);
        assert_eq!(count, 1);
        let id_len = u32::from_le_bytes([bin[5], bin[6], bin[7], bin[8]]) as usize;
        assert_eq!(&bin[9..9 + id_len], b"a");
        let num_off = 9 + id_len;
        let up = i64::from_le_bytes(bin[num_off..num_off + 8].try_into().unwrap());
        let dn = i64::from_le_bytes(bin[num_off + 8..num_off + 16].try_into().unwrap());
        let us = i64::from_le_bytes(bin[num_off + 16..num_off + 24].try_into().unwrap());
        let ds = i64::from_le_bytes(bin[num_off + 24..num_off + 32].try_into().unwrap());
        assert_eq!((up, dn, us, ds), (1100, 2200, 1000, 2000));
    }

    #[test]
    fn decodes_binary_tracker_delta_full_and_incremental() {
        let mut store = ConnectionStore::default();
        let mut full = vec![
            BIN_FRAME_MAGIC,
            BIN_FRAME_VERSION,
            8,
            BIN_FLAG_DELTA_FULL,
            0,
            0,
            0,
            0,
        ];
        full.extend_from_slice(&3u64.to_le_bytes());
        full.extend_from_slice(&0i64.to_le_bytes());
        full.extend_from_slice(&1u32.to_le_bytes());
        full.extend_from_slice(&1u32.to_le_bytes());
        full.extend_from_slice(b"a");
        full.extend_from_slice(&100i64.to_le_bytes());
        full.extend_from_slice(&200i64.to_le_bytes());
        full.extend_from_slice(&10i64.to_le_bytes());
        full.extend_from_slice(&0u32.to_le_bytes());
        full.extend_from_slice(&0u32.to_le_bytes());

        assert!(store
            .apply_binary_frame_with_rebaseline(&full, 1_000_000, false)
            .unwrap());

        let mut inc = vec![BIN_FRAME_MAGIC, BIN_FRAME_VERSION, 8, 0, 0, 0, 0, 0];
        inc.extend_from_slice(&3u64.to_le_bytes());
        inc.extend_from_slice(&1_000_000i64.to_le_bytes());
        inc.extend_from_slice(&1u32.to_le_bytes());
        inc.extend_from_slice(&1u32.to_le_bytes());
        inc.extend_from_slice(b"b");
        inc.extend_from_slice(&10i64.to_le_bytes());
        inc.extend_from_slice(&20i64.to_le_bytes());
        inc.extend_from_slice(&20i64.to_le_bytes());
        inc.extend_from_slice(&1u32.to_le_bytes());
        inc.extend_from_slice(&1u32.to_le_bytes());
        inc.extend_from_slice(b"a");
        inc.extend_from_slice(&1100i64.to_le_bytes());
        inc.extend_from_slice(&2200i64.to_le_bytes());
        inc.extend_from_slice(&0u32.to_le_bytes());

        assert!(store
            .apply_binary_frame_with_rebaseline(&inc, 2_000_000, false)
            .unwrap());
        let res = store.query(SortOrder::TimeDesc, "", 0, 10);
        assert_eq!(res.items.len(), 2);
        assert_eq!(res.items[0].id, "b");
        assert_eq!(res.items[1].id, "a");
        assert_eq!(res.items[1].upload_speed, 1000);
        assert_eq!(res.items[1].download_speed, 2000);
    }
}
