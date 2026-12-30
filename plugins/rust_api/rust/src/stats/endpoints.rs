use redb::{Database, ReadableTable, ReadableTableMetadata, TableDefinition};
use serde::{Deserialize, Serialize};
use std::collections::HashMap;
use std::path::Path;

const MAX_PER_BUCKET: u32 = 65_535;
const MAX_PROCESSES: usize = 65_535;
const MAX_QUERY_LEN: usize = 256;
const MAX_PAGE_CHARS: usize = 200;
const MATCH_PROCESS_NAME: &str = "processName";
const SCHEMA_VERSION: u32 = 2;

pub const KIND_IP: u8 = 1;
pub const KIND_DOMAIN: u8 = 2;

const SYS: TableDefinition<&str, &[u8]> = TableDefinition::new("ep_sys");
const PROC_BY_KEY: TableDefinition<&str, u64> = TableDefinition::new("ep_proc_by_key");
const PROC_META: TableDefinition<u64, &[u8]> = TableDefinition::new("ep_proc_meta");
const ENTRIES: TableDefinition<&[u8], &[u8]> = TableDefinition::new("ep_entries");
const IDX_COUNT: TableDefinition<&[u8], ()> = TableDefinition::new("ep_idx_count");
const IDX_RECENT: TableDefinition<&[u8], ()> = TableDefinition::new("ep_idx_recent");

#[derive(Debug, Clone, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct EndpointDelta {
    pub process_key: String,
    pub kind: u8,
    pub value: String,
    #[serde(default = "default_one")]
    pub count_delta: u64,
    pub last_seen_millis: i64,
}

fn default_one() -> u64 {
    1
}

#[derive(Debug, Clone, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct EndpointLayoutMetrics {
    #[serde(default = "default_max_chars")]
    pub max_chars_per_line: usize,
    #[serde(default = "default_line_height")]
    pub first_line_height: f64,
    #[serde(default)]
    pub line_advance: f64,
    #[serde(default)]
    pub bubble_vertical_chrome: f64,
    #[serde(default)]
    pub item_gap: f64,
    #[serde(default)]
    pub body_height: f64,
}

fn default_max_chars() -> usize {
    24
}

fn default_line_height() -> f64 {
    16.0
}

impl Default for EndpointLayoutMetrics {
    fn default() -> Self {
        Self {
            max_chars_per_line: 24,
            first_line_height: 16.0,
            line_advance: 16.0,
            bubble_vertical_chrome: 0.0,
            item_gap: 0.0,
            body_height: 200.0,
        }
    }
}

#[derive(Debug, Clone, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct EndpointSnapshotReq {
    pub key: String,
    #[serde(default)]
    pub match_type: String,
    #[serde(default)]
    pub is_windows: bool,
    #[serde(default)]
    pub query: String,
    #[serde(default)]
    pub sort: String,
    #[serde(default = "default_page")]
    pub page: usize,
    #[serde(default)]
    pub since_rev: u64,
    #[serde(default)]
    pub layout: EndpointLayoutMetrics,
}

fn default_page() -> usize {
    1
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct ProcessEndpointItem {
    pub value: String,
    pub count: u64,
    pub last_seen_millis: i64,
    pub lines: Vec<String>,
    #[serde(skip_serializing_if = "std::ops::Not::not")]
    pub suffix_on_new_line: bool,
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct ProcessEndpointsSnapshot {
    pub rev: u64,
    #[serde(skip_serializing_if = "std::ops::Not::not")]
    pub unchanged: bool,
    pub page: usize,
    pub total_pages: usize,
    pub ip_total: usize,
    pub domain_total: usize,
    pub has_any_data: bool,
    #[serde(skip_serializing_if = "std::ops::Not::not")]
    pub ip_limit_reached: bool,
    #[serde(skip_serializing_if = "std::ops::Not::not")]
    pub domain_limit_reached: bool,
    #[serde(skip_serializing_if = "Vec::is_empty")]
    pub ips: Vec<ProcessEndpointItem>,
    #[serde(skip_serializing_if = "Vec::is_empty")]
    pub domains: Vec<ProcessEndpointItem>,
}

pub fn empty_snapshot() -> ProcessEndpointsSnapshot {
    ProcessEndpointsSnapshot {
        rev: 1,
        unchanged: false,
        page: 1,
        total_pages: 1,
        ip_total: 0,
        domain_total: 0,
        has_any_data: false,
        ip_limit_reached: false,
        domain_limit_reached: false,
        ips: Vec::new(),
        domains: Vec::new(),
    }
}

#[derive(Clone)]
struct ProcMeta {
    id: u64,
    ip_count: u32,
    domain_count: u32,
    ip_limit: bool,
    domain_limit: bool,
    rev: u64,
    key: String,
}

impl ProcMeta {
    fn encode(&self) -> Vec<u8> {
        let mut out = Vec::with_capacity(17 + self.key.len());
        out.extend_from_slice(&self.ip_count.to_le_bytes());
        out.extend_from_slice(&self.domain_count.to_le_bytes());
        out.push(u8::from(self.ip_limit) | (u8::from(self.domain_limit) << 1));
        out.extend_from_slice(&self.rev.to_le_bytes());
        out.extend_from_slice(self.key.as_bytes());
        out
    }

    fn decode(id: u64, bytes: &[u8]) -> Option<Self> {
        if bytes.len() < 17 {
            return None;
        }
        let ip_count = u32::from_le_bytes([bytes[0], bytes[1], bytes[2], bytes[3]]);
        let domain_count = u32::from_le_bytes([bytes[4], bytes[5], bytes[6], bytes[7]]);
        let flags = bytes[8];
        let rev = u64::from_le_bytes(bytes[9..17].try_into().ok()?);
        let key = std::str::from_utf8(&bytes[17..]).ok()?.to_string();
        Some(Self {
            id,
            ip_count,
            domain_count,
            ip_limit: flags & 1 != 0,
            domain_limit: flags & 2 != 0,
            rev,
            key,
        })
    }
}

#[derive(Clone)]
struct EndpointRec {
    value: String,
    count: u64,
    last_seen: i64,
}

pub fn normalize_process_key(raw: &str, windows_case_insensitive: bool) -> String {
    let trimmed = raw.trim();
    if windows_case_insensitive {
        trimmed.to_lowercase()
    } else {
        trimmed.to_string()
    }
}

fn endpoint_basename(path: &str) -> &str {
    let slash_pos = path.rfind(['/', '\\']);
    match slash_pos {
        Some(idx) if idx + 1 < path.len() => &path[idx + 1..],
        _ => path,
    }
}

fn normalize_target_key(key: &str, match_type: &str, is_windows: bool) -> String {
    let mut trimmed = key.trim();
    if trimmed.is_empty() {
        return String::new();
    }
    if match_type == MATCH_PROCESS_NAME {
        trimmed = endpoint_basename(trimmed);
    }
    if is_windows {
        trimmed.to_lowercase()
    } else {
        trimmed.to_string()
    }
}

fn matches_process_key(candidate: &str, target: &str, match_type: &str, is_windows: bool) -> bool {
    if candidate.is_empty() || target.is_empty() {
        return false;
    }
    let lhs = if match_type == MATCH_PROCESS_NAME {
        endpoint_basename(candidate)
    } else {
        candidate
    };
    if is_windows {
        lhs.to_lowercase() == target
    } else {
        lhs == target
    }
}

fn endpoint_rune_cells(ch: char) -> usize {
    let code = ch as u32;
    if (0x20..=0x7E).contains(&code) {
        1
    } else {
        2
    }
}

fn clamp_layout(mut layout: EndpointLayoutMetrics) -> EndpointLayoutMetrics {
    layout.max_chars_per_line = layout.max_chars_per_line.clamp(1, MAX_PAGE_CHARS);
    if layout.first_line_height <= 0.0 {
        layout.first_line_height = 16.0;
    }
    if layout.line_advance <= 0.0 {
        layout.line_advance = layout.first_line_height;
    }
    if layout.bubble_vertical_chrome < 0.0 {
        layout.bubble_vertical_chrome = 0.0;
    }
    if layout.item_gap < 0.0 {
        layout.item_gap = 0.0;
    }
    if layout.body_height <= 0.0 {
        layout.body_height = layout.first_line_height + layout.bubble_vertical_chrome;
    }
    layout
}

fn suffix_len(count: u64) -> usize {
    let mut n = count;
    let mut digits = 1usize;
    while n >= 10 {
        n /= 10;
        digits += 1;
    }
    1 + digits
}

fn count_endpoint_lines(value: &str, count: u64, max_chars: usize) -> usize {
    let limit = max_chars.max(1);
    let mut lines = 1usize;
    let mut cur = 0usize;
    let mut has_char = false;
    for ch in value.chars() {
        has_char = true;
        let w = endpoint_rune_cells(ch);
        if cur > 0 && cur + w > limit {
            lines += 1;
            cur = w;
        } else {
            cur += w;
        }
    }
    if !has_char {
        return 1;
    }
    if cur + suffix_len(count) > limit {
        lines += 1;
    }
    lines
}

fn layout_endpoint_lines(value: &str, count: u64, max_chars: usize) -> (Vec<String>, bool) {
    let limit = max_chars.max(1);
    let mut lines = Vec::new();
    let mut buf = String::new();
    let mut cur = 0usize;
    for ch in value.chars() {
        let w = endpoint_rune_cells(ch);
        if cur > 0 && cur + w > limit {
            lines.push(std::mem::take(&mut buf));
            cur = 0;
        }
        buf.push(ch);
        cur += w;
    }
    if !buf.is_empty() {
        lines.push(buf);
    }
    if lines.is_empty() {
        return (vec![String::new()], true);
    }
    (lines, cur + suffix_len(count) > limit)
}

fn fnv1a_u64(hash: &mut u64, bytes: &[u8]) {
    for &b in bytes {
        *hash ^= u64::from(b);
        *hash = hash.wrapping_mul(1_099_511_628_211);
    }
}

fn compute_matched_meta_rev(epoch: u64, procs: &[ProcMeta]) -> u64 {
    let mut hash = 14_695_981_039_346_656_037u64;
    fnv1a_u64(&mut hash, &epoch.to_le_bytes());
    for p in procs {
        fnv1a_u64(&mut hash, &p.id.to_le_bytes());
        fnv1a_u64(&mut hash, &p.rev.to_le_bytes());
        fnv1a_u64(&mut hash, &p.ip_count.to_le_bytes());
        fnv1a_u64(&mut hash, &p.domain_count.to_le_bytes());
        fnv1a_u64(
            &mut hash,
            &[u8::from(p.ip_limit) | (u8::from(p.domain_limit) << 1)],
        );
    }
    hash.max(1)
}

fn truncate_utf8(s: &str, max_bytes: usize) -> &str {
    if s.len() <= max_bytes {
        return s;
    }
    let mut cut = max_bytes;
    while cut > 0 && !s.is_char_boundary(cut) {
        cut -= 1;
    }
    &s[..cut]
}

fn normalize_sort(sort: &str) -> &str {
    match sort {
        "countAsc" | "recentDesc" | "recentAsc" | "nameAsc" | "nameDesc" => sort,
        _ => "countDesc",
    }
}

fn compare_records(a: &EndpointRec, b: &EndpointRec, sort: &str) -> std::cmp::Ordering {
    match sort {
        "countAsc" => a
            .count
            .cmp(&b.count)
            .then_with(|| b.last_seen.cmp(&a.last_seen))
            .then_with(|| a.value.cmp(&b.value)),
        "recentDesc" => b
            .last_seen
            .cmp(&a.last_seen)
            .then_with(|| b.count.cmp(&a.count))
            .then_with(|| a.value.cmp(&b.value)),
        "recentAsc" => a
            .last_seen
            .cmp(&b.last_seen)
            .then_with(|| b.count.cmp(&a.count))
            .then_with(|| a.value.cmp(&b.value)),
        "nameAsc" => a
            .value
            .cmp(&b.value)
            .then_with(|| b.count.cmp(&a.count))
            .then_with(|| b.last_seen.cmp(&a.last_seen)),
        "nameDesc" => b
            .value
            .cmp(&a.value)
            .then_with(|| b.count.cmp(&a.count))
            .then_with(|| b.last_seen.cmp(&a.last_seen)),
        _ => b
            .count
            .cmp(&a.count)
            .then_with(|| b.last_seen.cmp(&a.last_seen))
            .then_with(|| a.value.cmp(&b.value)),
    }
}

struct PageAccumulator {
    layout: EndpointLayoutMetrics,
    target_page: usize,
    cur_page: usize,
    used: f64,
    total: usize,
    cur_items: Vec<EndpointRec>,
    target_items: Vec<EndpointRec>,
}

impl PageAccumulator {
    fn new(layout: EndpointLayoutMetrics, target_page: usize) -> Self {
        Self {
            layout,
            target_page: target_page.max(1),
            cur_page: 1,
            used: 0.0,
            total: 0,
            cur_items: Vec::new(),
            target_items: Vec::new(),
        }
    }

    fn push(&mut self, rec: EndpointRec) {
        let lines = count_endpoint_lines(&rec.value, rec.count, self.layout.max_chars_per_line);
        let h = self.layout.bubble_vertical_chrome
            + self.layout.first_line_height
            + (lines.saturating_sub(1) as f64) * self.layout.line_advance;
        let exceeds = self.used + self.layout.item_gap + h > self.layout.body_height;
        if !self.cur_items.is_empty() && exceeds {
            if self.cur_page == self.target_page {
                self.target_items = self.cur_items.clone();
            }
            self.cur_items.clear();
            self.cur_page += 1;
            self.used = h;
        } else {
            if !self.cur_items.is_empty() {
                self.used += self.layout.item_gap;
            }
            self.used += h;
        }
        self.cur_items.push(rec);
        self.total += 1;
    }

    fn finish(self) -> (Vec<EndpointRec>, usize, usize) {
        if self.total == 0 {
            return (Vec::new(), 0, 0);
        }
        let page_count = self.cur_page;
        let items = if self.target_page >= page_count {
            self.cur_items
        } else {
            self.target_items
        };
        (items, page_count, self.total)
    }
}

pub fn open_or_init(db: &Database) -> Result<(), String> {
    let txn = db.begin_write().map_err(|e| e.to_string())?;
    {
        let mut sys = txn.open_table(SYS).map_err(|e| e.to_string())?;
        if sys.get("version").map_err(|e| e.to_string())?.is_none() {
            sys.insert("version", SCHEMA_VERSION.to_le_bytes().as_slice())
                .map_err(|e| e.to_string())?;
            sys.insert("epoch", 1u64.to_le_bytes().as_slice())
                .map_err(|e| e.to_string())?;
            sys.insert("next_proc_id", 1u64.to_le_bytes().as_slice())
                .map_err(|e| e.to_string())?;
        }
        let _ = txn.open_table(PROC_BY_KEY).map_err(|e| e.to_string())?;
        let _ = txn.open_table(PROC_META).map_err(|e| e.to_string())?;
        let _ = txn.open_table(ENTRIES).map_err(|e| e.to_string())?;
        let _ = txn.open_table(IDX_COUNT).map_err(|e| e.to_string())?;
        let _ = txn.open_table(IDX_RECENT).map_err(|e| e.to_string())?;
    }
    txn.commit().map_err(|e| e.to_string())
}

fn entry_key(proc_id: u64, kind: u8, value: &str) -> Vec<u8> {
    let mut k = Vec::with_capacity(9 + value.len());
    k.extend_from_slice(&proc_id.to_be_bytes());
    k.push(kind);
    k.extend_from_slice(value.as_bytes());
    k
}

fn metric_index_key(proc_id: u64, kind: u8, metric: u64, value: &str) -> Vec<u8> {
    let mut k = Vec::with_capacity(17 + value.len());
    k.extend_from_slice(&proc_id.to_be_bytes());
    k.push(kind);
    k.extend_from_slice(&metric.to_be_bytes());
    k.extend_from_slice(value.as_bytes());
    k
}

fn bucket_bounds(proc_id: u64, kind: u8) -> ([u8; 9], [u8; 9]) {
    let mut start = [0u8; 9];
    start[0..8].copy_from_slice(&proc_id.to_be_bytes());
    start[8] = kind;
    let mut end = start;
    end[8] = kind.saturating_add(1);
    (start, end)
}

fn decode_entry_val(bytes: &[u8]) -> Option<(u64, i64)> {
    if bytes.len() < 16 {
        return None;
    }
    let count = u64::from_le_bytes(bytes[0..8].try_into().ok()?);
    let last_seen = i64::from_le_bytes(bytes[8..16].try_into().ok()?);
    Some((count, last_seen))
}

fn encode_entry_val(count: u64, last_seen: i64) -> [u8; 16] {
    let mut out = [0u8; 16];
    out[0..8].copy_from_slice(&count.to_le_bytes());
    out[8..16].copy_from_slice(&last_seen.to_le_bytes());
    out
}

pub fn ingest(
    db: &Database,
    deltas: &[EndpointDelta],
    windows_case_insensitive: bool,
) -> Result<usize, String> {
    if deltas.is_empty() {
        return Ok(0);
    }
    let mut grouped: HashMap<(String, u8, String), (u64, i64)> = HashMap::new();
    for delta in deltas {
        if delta.kind != KIND_IP && delta.kind != KIND_DOMAIN {
            continue;
        }
        let proc_key = normalize_process_key(&delta.process_key, windows_case_insensitive);
        let value = delta.value.trim().to_string();
        if proc_key.is_empty() || value.is_empty() || delta.count_delta == 0 {
            continue;
        }
        let entry = grouped
            .entry((proc_key, delta.kind, value))
            .or_insert((0, 0));
        entry.0 = entry.0.saturating_add(delta.count_delta);
        if delta.last_seen_millis > entry.1 {
            entry.1 = delta.last_seen_millis;
        }
    }
    if grouped.is_empty() {
        return Ok(0);
    }

    let txn = db.begin_write().map_err(|e| e.to_string())?;
    let mut applied = 0usize;
    {
        let mut sys = txn.open_table(SYS).map_err(|e| e.to_string())?;
        let mut proc_by_key = txn.open_table(PROC_BY_KEY).map_err(|e| e.to_string())?;
        let mut proc_meta = txn.open_table(PROC_META).map_err(|e| e.to_string())?;
        let mut entries = txn.open_table(ENTRIES).map_err(|e| e.to_string())?;
        let mut idx_count = txn.open_table(IDX_COUNT).map_err(|e| e.to_string())?;
        let mut idx_recent = txn.open_table(IDX_RECENT).map_err(|e| e.to_string())?;

        let mut next_proc_id = sys
            .get("next_proc_id")
            .map_err(|e| e.to_string())?
            .and_then(|g| g.value().try_into().ok().map(u64::from_le_bytes))
            .unwrap_or(1);

        for ((proc_key, kind, value), (count_delta, last_seen)) in grouped {
            let existing_id = proc_by_key
                .get(proc_key.as_str())
                .map_err(|e| e.to_string())?
                .map(|g| g.value());
            let proc_id = if let Some(id) = existing_id {
                id
            } else {
                if proc_by_key.len().map_err(|e| e.to_string())? as usize >= MAX_PROCESSES {
                    continue;
                }
                let id = next_proc_id;
                next_proc_id = next_proc_id.saturating_add(1);
                proc_by_key
                    .insert(proc_key.as_str(), id)
                    .map_err(|e| e.to_string())?;
                let meta = ProcMeta {
                    id,
                    ip_count: 0,
                    domain_count: 0,
                    ip_limit: false,
                    domain_limit: false,
                    rev: 0,
                    key: proc_key.clone(),
                };
                proc_meta
                    .insert(id, meta.encode().as_slice())
                    .map_err(|e| e.to_string())?;
                id
            };

            let mut meta = proc_meta
                .get(proc_id)
                .map_err(|e| e.to_string())?
                .and_then(|g| ProcMeta::decode(proc_id, g.value()))
                .unwrap_or(ProcMeta {
                    id: proc_id,
                    ip_count: 0,
                    domain_count: 0,
                    ip_limit: false,
                    domain_limit: false,
                    rev: 0,
                    key: proc_key,
                });

            let ekey = entry_key(proc_id, kind, &value);
            let old = entries
                .get(ekey.as_slice())
                .map_err(|e| e.to_string())?
                .and_then(|g| decode_entry_val(g.value()));

            let (new_count, new_seen) = if let Some((old_count, old_seen)) = old {
                let old_c_idx = metric_index_key(proc_id, kind, old_count, &value);
                let old_r_idx = metric_index_key(proc_id, kind, old_seen.max(0) as u64, &value);
                let _ = idx_count.remove(old_c_idx.as_slice());
                let _ = idx_recent.remove(old_r_idx.as_slice());
                (
                    old_count.saturating_add(count_delta),
                    old_seen.max(last_seen),
                )
            } else {
                let count_slot = if kind == KIND_IP {
                    &mut meta.ip_count
                } else {
                    &mut meta.domain_count
                };
                if *count_slot >= MAX_PER_BUCKET {
                    if kind == KIND_IP {
                        meta.ip_limit = true;
                    } else {
                        meta.domain_limit = true;
                    }
                    meta.rev = meta.rev.saturating_add(1);
                    proc_meta
                        .insert(proc_id, meta.encode().as_slice())
                        .map_err(|e| e.to_string())?;
                    continue;
                }
                *count_slot += 1;
                (count_delta, last_seen)
            };

            meta.rev = meta.rev.saturating_add(1);
            proc_meta
                .insert(proc_id, meta.encode().as_slice())
                .map_err(|e| e.to_string())?;
            let encoded = encode_entry_val(new_count, new_seen);
            entries
                .insert(ekey.as_slice(), encoded.as_slice())
                .map_err(|e| e.to_string())?;
            let new_c_idx = metric_index_key(proc_id, kind, new_count, &value);
            let new_r_idx = metric_index_key(proc_id, kind, new_seen.max(0) as u64, &value);
            idx_count
                .insert(new_c_idx.as_slice(), ())
                .map_err(|e| e.to_string())?;
            idx_recent
                .insert(new_r_idx.as_slice(), ())
                .map_err(|e| e.to_string())?;
            applied += 1;
        }
        sys.insert("next_proc_id", next_proc_id.to_le_bytes().as_slice())
            .map_err(|e| e.to_string())?;
    }
    txn.commit().map_err(|e| e.to_string())?;
    Ok(applied)
}

fn collect_kind_records(
    txn: &redb::ReadTransaction,
    procs: &[ProcMeta],
    kind: u8,
    sort: &str,
    lower_filter: &str,
) -> Result<Vec<EndpointRec>, String> {
    let entries = txn.open_table(ENTRIES).map_err(|e| e.to_string())?;
    let filter_ascii = lower_filter.is_ascii();
    let matches_filter = |val: &str| -> bool {
        if lower_filter.is_empty() {
            return true;
        }
        if filter_ascii && val.is_ascii() {
            val.to_ascii_lowercase().contains(lower_filter)
        } else {
            val.to_lowercase().contains(lower_filter)
        }
    };

    if procs.len() == 1 {
        let proc_id = procs[0].id;
        let (start, end) = bucket_bounds(proc_id, kind);
        let mut out = Vec::new();
        match sort {
            "countAsc" | "countDesc" | "recentAsc" | "recentDesc" => {
                let is_count = sort.starts_with("count");
                let desc = sort.ends_with("Desc");
                let idx = txn
                    .open_table(if is_count { IDX_COUNT } else { IDX_RECENT })
                    .map_err(|e| e.to_string())?;
                let iter = idx
                    .range(start.as_slice()..end.as_slice())
                    .map_err(|e| e.to_string())?;
                let ordered: Box<dyn Iterator<Item = _>> = if desc {
                    Box::new(iter.rev())
                } else {
                    Box::new(iter)
                };
                for item in ordered {
                    let (k, _) = item.map_err(|e| e.to_string())?;
                    let bytes = k.value();
                    if bytes.len() <= 17 {
                        continue;
                    }
                    let val = std::str::from_utf8(&bytes[17..]).unwrap_or("");
                    if !matches_filter(val) {
                        continue;
                    }
                    let ekey = entry_key(proc_id, kind, val);
                    if let Some((count, last_seen)) = entries
                        .get(ekey.as_slice())
                        .map_err(|e| e.to_string())?
                        .and_then(|g| decode_entry_val(g.value()))
                    {
                        out.push(EndpointRec {
                            value: val.to_string(),
                            count,
                            last_seen,
                        });
                    }
                }
            }
            "nameDesc" => {
                let iter = entries
                    .range(start.as_slice()..end.as_slice())
                    .map_err(|e| e.to_string())?;
                for item in iter.rev() {
                    let (k, v) = item.map_err(|e| e.to_string())?;
                    let raw = k.value();
                    if raw.len() <= 9 {
                        continue;
                    }
                    let val = std::str::from_utf8(&raw[9..]).unwrap_or("");
                    if !matches_filter(val) {
                        continue;
                    }
                    if let Some((count, last_seen)) = decode_entry_val(v.value()) {
                        out.push(EndpointRec {
                            value: val.to_string(),
                            count,
                            last_seen,
                        });
                    }
                }
            }
            _ => {
                let iter = entries
                    .range(start.as_slice()..end.as_slice())
                    .map_err(|e| e.to_string())?;
                for item in iter {
                    let (k, v) = item.map_err(|e| e.to_string())?;
                    let raw = k.value();
                    if raw.len() <= 9 {
                        continue;
                    }
                    let val = std::str::from_utf8(&raw[9..]).unwrap_or("");
                    if !matches_filter(val) {
                        continue;
                    }
                    if let Some((count, last_seen)) = decode_entry_val(v.value()) {
                        out.push(EndpointRec {
                            value: val.to_string(),
                            count,
                            last_seen,
                        });
                    }
                }
            }
        }
        return Ok(out);
    }

    let mut merged: HashMap<String, (u64, i64)> = HashMap::new();
    for p in procs {
        let (start, end) = bucket_bounds(p.id, kind);
        let iter = entries
            .range(start.as_slice()..end.as_slice())
            .map_err(|e| e.to_string())?;
        for item in iter {
            let (k, v) = item.map_err(|e| e.to_string())?;
            let raw = k.value();
            if raw.len() <= 9 {
                continue;
            }
            let val = std::str::from_utf8(&raw[9..]).unwrap_or("");
            if !matches_filter(val) {
                continue;
            }
            if let Some((count, last_seen)) = decode_entry_val(v.value()) {
                let slot = merged.entry(val.to_string()).or_insert((0, 0));
                slot.0 = slot.0.saturating_add(count);
                slot.1 = slot.1.max(last_seen);
            }
        }
    }
    let mut out: Vec<EndpointRec> = merged
        .into_iter()
        .map(|(value, (count, last_seen))| EndpointRec {
            value,
            count,
            last_seen,
        })
        .collect();
    out.sort_by(|a, b| compare_records(a, b, sort));
    Ok(out)
}

fn paginate_kind(
    recs: Vec<EndpointRec>,
    layout: &EndpointLayoutMetrics,
    requested_page: usize,
) -> (Vec<EndpointRec>, usize, usize) {
    let mut acc = PageAccumulator::new(layout.clone(), requested_page);
    for rec in recs {
        acc.push(rec);
    }
    acc.finish()
}

fn materialize(recs: Vec<EndpointRec>, max_chars: usize) -> Vec<ProcessEndpointItem> {
    recs.into_iter()
        .map(|rec| {
            let (lines, suffix_on_new_line) =
                layout_endpoint_lines(&rec.value, rec.count, max_chars);
            ProcessEndpointItem {
                value: rec.value,
                count: rec.count,
                last_seen_millis: rec.last_seen,
                lines,
                suffix_on_new_line,
            }
        })
        .collect()
}

pub fn query_snapshot(
    db: &Database,
    req: &EndpointSnapshotReq,
) -> Result<ProcessEndpointsSnapshot, String> {
    let target_key = normalize_target_key(&req.key, &req.match_type, req.is_windows);
    if target_key.is_empty() {
        return Ok(empty_snapshot());
    }
    let lower_owned = req.query.trim().to_lowercase();
    let lower_query = truncate_utf8(&lower_owned, MAX_QUERY_LEN);
    let sort = normalize_sort(&req.sort);
    let layout = clamp_layout(req.layout.clone());
    let requested_page = req.page.max(1);

    let txn = db.begin_read().map_err(|e| e.to_string())?;
    let sys = txn.open_table(SYS).map_err(|e| e.to_string())?;
    let epoch = sys
        .get("epoch")
        .map_err(|e| e.to_string())?
        .and_then(|g| g.value().try_into().ok().map(u64::from_le_bytes))
        .unwrap_or(1);
    let proc_meta = txn.open_table(PROC_META).map_err(|e| e.to_string())?;
    let mut matched = Vec::new();
    for item in proc_meta.iter().map_err(|e| e.to_string())? {
        let (k, v) = item.map_err(|e| e.to_string())?;
        if let Some(meta) = ProcMeta::decode(k.value(), v.value()) {
            if matches_process_key(&meta.key, &target_key, &req.match_type, req.is_windows) {
                matched.push(meta);
            }
        }
    }
    matched.sort_by(|a, b| a.key.cmp(&b.key));
    let rev = compute_matched_meta_rev(epoch, &matched);
    if req.since_rev != 0 && req.since_rev == rev {
        return Ok(ProcessEndpointsSnapshot {
            rev,
            unchanged: true,
            page: 0,
            total_pages: 0,
            ip_total: 0,
            domain_total: 0,
            has_any_data: false,
            ip_limit_reached: false,
            domain_limit_reached: false,
            ips: Vec::new(),
            domains: Vec::new(),
        });
    }
    let ip_limit_reached = matched.iter().any(|p| p.ip_limit);
    let domain_limit_reached = matched.iter().any(|p| p.domain_limit);
    let has_any_data = matched.iter().any(|p| p.ip_count > 0 || p.domain_count > 0);
    if matched.is_empty() {
        return Ok(ProcessEndpointsSnapshot {
            rev,
            ..empty_snapshot()
        });
    }

    let ip_all = collect_kind_records(&txn, &matched, KIND_IP, sort, lower_query)?;
    let dom_all = collect_kind_records(&txn, &matched, KIND_DOMAIN, sort, lower_query)?;
    let (mut ip_page, ip_pages, ip_total) = paginate_kind(ip_all, &layout, requested_page);
    let (mut dom_page, dom_pages, dom_total) = paginate_kind(dom_all, &layout, requested_page);

    let total_pages = ip_pages.max(dom_pages).max(1);
    let page = requested_page.min(total_pages);
    if page > ip_pages {
        ip_page.clear();
    }
    if page > dom_pages {
        dom_page.clear();
    }
    Ok(ProcessEndpointsSnapshot {
        rev,
        unchanged: false,
        page,
        total_pages,
        ip_total,
        domain_total: dom_total,
        has_any_data,
        ip_limit_reached,
        domain_limit_reached,
        ips: materialize(ip_page, layout.max_chars_per_line),
        domains: materialize(dom_page, layout.max_chars_per_line),
    })
}

fn delete_proc_bucket<V: redb::Value + 'static>(
    table: &mut redb::Table<&[u8], V>,
    proc_id: u64,
    kind: u8,
) -> Result<(), String> {
    let (start, end) = bucket_bounds(proc_id, kind);
    let keys: Vec<Vec<u8>> = table
        .range(start.as_slice()..end.as_slice())
        .map_err(|e| e.to_string())?
        .filter_map(|r| r.ok().map(|(k, _)| k.value().to_vec()))
        .collect();
    for key in keys {
        let _ = table.remove(key.as_slice());
    }
    Ok(())
}

pub fn reset(
    db: &Database,
    key: &str,
    match_type: &str,
    is_windows: bool,
    all: bool,
) -> Result<u64, String> {
    let reset_all = all || key.trim().is_empty();
    let target_key = if reset_all {
        String::new()
    } else {
        normalize_target_key(key, match_type, is_windows)
    };
    let txn = db.begin_write().map_err(|e| e.to_string())?;
    let next_epoch;
    {
        let mut sys = txn.open_table(SYS).map_err(|e| e.to_string())?;
        let epoch = sys
            .get("epoch")
            .map_err(|e| e.to_string())?
            .and_then(|g| g.value().try_into().ok().map(u64::from_le_bytes))
            .unwrap_or(1);
        next_epoch = epoch.saturating_add(1).max(1);
        sys.insert("epoch", next_epoch.to_le_bytes().as_slice())
            .map_err(|e| e.to_string())?;
        if reset_all {
            sys.insert("next_proc_id", 1u64.to_le_bytes().as_slice())
                .map_err(|e| e.to_string())?;
            drop(sys);
            let _ = txn.delete_table(PROC_BY_KEY);
            let _ = txn.delete_table(PROC_META);
            let _ = txn.delete_table(ENTRIES);
            let _ = txn.delete_table(IDX_COUNT);
            let _ = txn.delete_table(IDX_RECENT);
            let _ = txn.open_table(PROC_BY_KEY).map_err(|e| e.to_string())?;
            let _ = txn.open_table(PROC_META).map_err(|e| e.to_string())?;
            let _ = txn.open_table(ENTRIES).map_err(|e| e.to_string())?;
            let _ = txn.open_table(IDX_COUNT).map_err(|e| e.to_string())?;
            let _ = txn.open_table(IDX_RECENT).map_err(|e| e.to_string())?;
        } else {
            drop(sys);
            let mut proc_by_key = txn.open_table(PROC_BY_KEY).map_err(|e| e.to_string())?;
            let mut proc_meta = txn.open_table(PROC_META).map_err(|e| e.to_string())?;
            let mut entries = txn.open_table(ENTRIES).map_err(|e| e.to_string())?;
            let mut idx_count = txn.open_table(IDX_COUNT).map_err(|e| e.to_string())?;
            let mut idx_recent = txn.open_table(IDX_RECENT).map_err(|e| e.to_string())?;
            let doomed: Vec<(u64, String)> = proc_meta
                .iter()
                .map_err(|e| e.to_string())?
                .filter_map(|r| {
                    let (k, v) = r.ok()?;
                    let meta = ProcMeta::decode(k.value(), v.value())?;
                    matches_process_key(&meta.key, &target_key, match_type, is_windows)
                        .then_some((meta.id, meta.key))
                })
                .collect();
            for (proc_id, proc_key) in doomed {
                let _ = proc_by_key.remove(proc_key.as_str());
                let _ = proc_meta.remove(proc_id);
                delete_proc_bucket(&mut entries, proc_id, KIND_IP)?;
                delete_proc_bucket(&mut entries, proc_id, KIND_DOMAIN)?;
                delete_proc_bucket(&mut idx_count, proc_id, KIND_IP)?;
                delete_proc_bucket(&mut idx_count, proc_id, KIND_DOMAIN)?;
                delete_proc_bucket(&mut idx_recent, proc_id, KIND_IP)?;
                delete_proc_bucket(&mut idx_recent, proc_id, KIND_DOMAIN)?;
            }
        }
    }
    txn.commit().map_err(|e| e.to_string())?;
    Ok(next_epoch)
}

pub fn open_db_file(path: &Path) -> Result<Database, String> {
    if let Some(parent) = path.parent() {
        std::fs::create_dir_all(parent).map_err(|e| e.to_string())?;
    }
    let db = Database::create(path).map_err(|e| e.to_string())?;
    open_or_init(&db)?;
    Ok(db)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn req(key: &str, match_type: &str, sort: &str) -> EndpointSnapshotReq {
        EndpointSnapshotReq {
            key: key.into(),
            match_type: match_type.into(),
            is_windows: true,
            query: String::new(),
            sort: sort.into(),
            page: 1,
            since_rev: 0,
            layout: EndpointLayoutMetrics::default(),
        }
    }

    #[test]
    fn merges_by_process_name_layouts_lines_and_resets_single_process() {
        let dir = std::env::temp_dir().join(format!("flclash_ep_test_{}", std::process::id()));
        let path = dir.join("stats.redb");
        let _ = std::fs::remove_dir_all(&dir);
        let db = open_db_file(&path).unwrap();

        let applied = ingest(
            &db,
            &[
                EndpointDelta {
                    process_key: r"C:\A\Chrome.exe".into(),
                    kind: KIND_DOMAIN,
                    value: "a.example".into(),
                    count_delta: 2,
                    last_seen_millis: 100,
                },
                EndpointDelta {
                    process_key: r"C:\B\chrome.exe".into(),
                    kind: KIND_DOMAIN,
                    value: "a.example".into(),
                    count_delta: 3,
                    last_seen_millis: 250,
                },
                EndpointDelta {
                    process_key: r"C:\B\curl.exe".into(),
                    kind: KIND_IP,
                    value: "1.1.1.1".into(),
                    count_delta: 1,
                    last_seen_millis: 300,
                },
            ],
            true,
        )
        .unwrap();
        assert_eq!(applied, 3);

        let merged =
            query_snapshot(&db, &req("chrome.exe", MATCH_PROCESS_NAME, "countDesc")).unwrap();
        assert_eq!(merged.domain_total, 1);
        assert_eq!(merged.domains[0].count, 5);
        assert_eq!(merged.domains[0].last_seen_millis, 250);
        assert!(!merged.domains[0].lines.is_empty());

        let unchanged = query_snapshot(
            &db,
            &EndpointSnapshotReq {
                since_rev: merged.rev,
                ..req("chrome.exe", MATCH_PROCESS_NAME, "countDesc")
            },
        )
        .unwrap();
        assert!(unchanged.unchanged);

        let _ = reset(&db, "chrome.exe", MATCH_PROCESS_NAME, true, false).unwrap();
        let after_chrome =
            query_snapshot(&db, &req("chrome.exe", MATCH_PROCESS_NAME, "countDesc")).unwrap();
        assert!(!after_chrome.has_any_data);
        let curl = query_snapshot(&db, &req(r"C:\B\curl.exe", "", "countDesc")).unwrap();
        assert_eq!(curl.ip_total, 1);

        let _ = reset(&db, "", "", false, true).unwrap();
        let after_all = query_snapshot(&db, &req(r"C:\B\curl.exe", "", "countDesc")).unwrap();
        assert_eq!(after_all.ip_total, 0);

        drop(db);
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn wraps_cjk_and_keeps_suffix_flag() {
        let (lines, fits) = layout_endpoint_lines("中文a", 99, 4);
        assert_eq!(lines, vec!["中文", "a"]);
        assert!(!fits);
        let (_, wrapped) = layout_endpoint_lines("中文a", 100, 4);
        assert!(wrapped);
    }

    #[test]
    fn clears_shorter_bucket_on_later_page() {
        let dir = std::env::temp_dir().join(format!("flclash_ep_pg_test_{}", std::process::id()));
        let path = dir.join("stats.redb");
        let _ = std::fs::remove_dir_all(&dir);
        let db = open_db_file(&path).unwrap();
        let deltas = vec![
            EndpointDelta {
                process_key: "app".into(),
                kind: KIND_IP,
                value: "1.1.1.1".into(),
                count_delta: 1,
                last_seen_millis: 1,
            },
            EndpointDelta {
                process_key: "app".into(),
                kind: KIND_DOMAIN,
                value: "a.example".into(),
                count_delta: 2,
                last_seen_millis: 2,
            },
            EndpointDelta {
                process_key: "app".into(),
                kind: KIND_DOMAIN,
                value: "b.example".into(),
                count_delta: 1,
                last_seen_millis: 3,
            },
        ];
        ingest(&db, &deltas, false).unwrap();
        let page2 = query_snapshot(
            &db,
            &EndpointSnapshotReq {
                key: "app".into(),
                match_type: String::new(),
                is_windows: false,
                query: String::new(),
                sort: "countDesc".into(),
                page: 2,
                since_rev: 0,
                layout: EndpointLayoutMetrics {
                    max_chars_per_line: 30,
                    first_line_height: 16.0,
                    line_advance: 16.0,
                    bubble_vertical_chrome: 0.0,
                    item_gap: 0.0,
                    body_height: 16.0,
                },
            },
        )
        .unwrap();
        assert_eq!(page2.page, 2);
        assert_eq!(page2.total_pages, 2);
        assert!(page2.ips.is_empty());
        assert_eq!(page2.domains.len(), 1);
        drop(db);
        let _ = std::fs::remove_dir_all(&dir);
    }
}
