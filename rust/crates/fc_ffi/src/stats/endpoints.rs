use redb::{Database, ReadableTable, ReadableTableMetadata, TableDefinition};
use serde::{Deserialize, Serialize};
use std::cmp::Ordering;
use std::collections::{BinaryHeap, HashMap, HashSet};
use std::ops::Bound;
use std::path::Path;
use std::sync::{Mutex, OnceLock};

// Per-process 65,535 IP and 65,535 domain caps are fixed product limits; keep
// RAM bounded via write-behind batching and single-page B-tree seeks instead of
// lowering the caps. See .agents/stats-memory-budget.md.
const MAX_PER_BUCKET: u32 = 65_535;
const MAX_PROCESSES: usize = 65_535;
const STATS_REDB_CACHE_BYTES: usize = 512 * 1024;
const MAX_SESSION_BYTES: usize = 512 * 1024;
const CHECKPOINT_STRIDE: usize = 4;
const MAX_QUERY_LEN: usize = 256;
const MAX_PAGE_CHARS: usize = 200;
const MATCH_PROCESS_NAME: &str = "processName";
const SCHEMA_VERSION: u32 = 3;

pub const KIND_IP: u8 = 1;
pub const KIND_DOMAIN: u8 = 2;

const SYS: TableDefinition<&str, &[u8]> = TableDefinition::new("ep_sys");
const PROC_BY_KEY: TableDefinition<&str, u64> = TableDefinition::new("ep_proc_by_key");
const PROC_META: TableDefinition<u64, &[u8]> = TableDefinition::new("ep_proc_meta");
const PROC_IDS_BY_BASENAME: TableDefinition<&[u8], ()> = TableDefinition::new("ep_proc_by_base");
const ENTRIES: TableDefinition<&[u8], &[u8]> = TableDefinition::new("ep_entries");
const OLD_IDX_COUNT: TableDefinition<&[u8], ()> = TableDefinition::new("ep_idx_count");
const OLD_IDX_RECENT: TableDefinition<&[u8], ()> = TableDefinition::new("ep_idx_recent");
// Index values inline the companion metric so paging never points back into ENTRIES.
const IDX_COUNT: TableDefinition<&[u8], i64> = TableDefinition::new("ep_idx_count_v3");
const IDX_RECENT: TableDefinition<&[u8], u64> = TableDefinition::new("ep_idx_recent_v3");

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

#[derive(Clone, Copy, PartialEq, Eq)]
struct LayoutKey {
    max_chars: usize,
    first_line_t: i64,
    line_advance_t: i64,
    chrome_t: i64,
    gap_t: i64,
    body_half: i64,
}

impl LayoutKey {
    fn from_layout(layout: &EndpointLayoutMetrics) -> Self {
        Self {
            max_chars: layout.max_chars_per_line,
            first_line_t: (layout.first_line_height * 10.0).round() as i64,
            line_advance_t: (layout.line_advance * 10.0).round() as i64,
            chrome_t: (layout.bubble_vertical_chrome * 10.0).round() as i64,
            gap_t: (layout.item_gap * 10.0).round() as i64,
            body_half: (layout.body_height * 2.0).round() as i64,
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

#[derive(Clone)]
struct PageCheckpoint {
    page: usize,
    metric: u64,
    value: String,
}

struct BucketIndexState {
    total: usize,
    total_pages: usize,
    checkpoints: Vec<PageCheckpoint>,
}

/// Single-slot query context for the one app currently open in the UI.
/// Opening app B drops app A's checkpoints immediately so memory stays O(1).
struct ActiveAppSession {
    target_key: String,
    match_type: String,
    is_windows: bool,
    rev: u64,
    sort: String,
    lower_query: String,
    layout_key: LayoutKey,
    ip: BucketIndexState,
    domain: BucketIndexState,
}

static ACTIVE_SESSION: OnceLock<Mutex<Option<ActiveAppSession>>> = OnceLock::new();

fn active_session() -> &'static Mutex<Option<ActiveAppSession>> {
    ACTIVE_SESSION.get_or_init(|| Mutex::new(None))
}

pub fn release_active_session() {
    if let Ok(mut guard) = active_session().lock() {
        *guard = None;
    }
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

pub fn normalize_target_key_pub(key: &str, match_type: &str, is_windows: bool) -> String {
    normalize_target_key(key, match_type, is_windows)
}

pub fn matches_process_key_pub(
    candidate: &str,
    target: &str,
    match_type: &str,
    is_windows: bool,
) -> bool {
    matches_process_key(candidate, target, match_type, is_windows)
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

fn basename_index_prefix(raw_key: &str) -> Vec<u8> {
    let lower = endpoint_basename(raw_key).to_lowercase();
    let mut out = Vec::with_capacity(lower.len() + 1);
    for b in lower.bytes() {
        if b != 0 {
            out.push(b);
        }
    }
    out.push(0);
    out
}

fn basename_index_key(raw_key: &str, proc_id: u64) -> Vec<u8> {
    let mut out = basename_index_prefix(raw_key);
    out.extend_from_slice(&proc_id.to_be_bytes());
    out
}

fn basename_index_bounds(target_basename: &str) -> (Vec<u8>, Vec<u8>) {
    let start = basename_index_prefix(target_basename);
    let mut end = start.clone();
    if let Some(last) = end.last_mut() {
        *last = 1;
    }
    (start, end)
}

fn decode_basename_proc_id(key: &[u8]) -> Option<u64> {
    if key.len() < 9 {
        return None;
    }
    let start = key.len() - 8;
    Some(u64::from_be_bytes(key[start..].try_into().ok()?))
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

fn compute_matched_meta_rev(epoch: u64, procs: &[ProcMeta], overlay_rev: u64) -> u64 {
    let mut hash = 14_695_981_039_346_656_037u64;
    fnv1a_u64(&mut hash, &epoch.to_le_bytes());
    fnv1a_u64(&mut hash, &overlay_rev.to_le_bytes());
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

fn compare_records(a: &EndpointRec, b: &EndpointRec, sort: &str) -> Ordering {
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

fn compare_index_order(a: &EndpointRec, b: &EndpointRec, sort: &str) -> Ordering {
    match sort {
        "countAsc" => a.count.cmp(&b.count).then_with(|| a.value.cmp(&b.value)),
        "recentDesc" => {
            (b.last_seen.max(0) as u64)
                .cmp(&(a.last_seen.max(0) as u64))
                .then_with(|| b.value.cmp(&a.value))
        }
        "recentAsc" => {
            (a.last_seen.max(0) as u64)
                .cmp(&(b.last_seen.max(0) as u64))
                .then_with(|| a.value.cmp(&b.value))
        }
        "nameAsc" => a.value.cmp(&b.value),
        "nameDesc" => b.value.cmp(&a.value),
        _ => b.count.cmp(&a.count).then_with(|| b.value.cmp(&a.value)),
    }
}

fn metric_for_sort(rec: &EndpointRec, sort: &str) -> u64 {
    match sort {
        "countAsc" | "countDesc" => rec.count,
        "recentAsc" | "recentDesc" => rec.last_seen.max(0) as u64,
        _ => 0,
    }
}

struct StreamPageAcc {
    layout: EndpointLayoutMetrics,
    target_page: usize,
    cur_page: usize,
    used: f64,
    total: usize,
    cur_items: Vec<EndpointRec>,
    target_items: Vec<EndpointRec>,
    record_checkpoints: bool,
    checkpoints: Vec<PageCheckpoint>,
    checkpoint_bytes: usize,
    checkpoint_budget: usize,
    sort: String,
    stop_after_target: bool,
}

impl StreamPageAcc {
    fn new(
        layout: EndpointLayoutMetrics,
        target_page: usize,
        start_page: usize,
        record_checkpoints: bool,
        checkpoint_budget: usize,
        sort: &str,
        stop_after_target: bool,
    ) -> Self {
        Self {
            layout,
            target_page: target_page.max(1),
            cur_page: start_page.max(1),
            used: 0.0,
            total: 0,
            cur_items: Vec::new(),
            target_items: Vec::new(),
            record_checkpoints,
            checkpoints: Vec::new(),
            checkpoint_bytes: 0,
            checkpoint_budget,
            sort: sort.to_string(),
            stop_after_target,
        }
    }

    fn maybe_record_checkpoint(&mut self, rec: &EndpointRec) {
        if !self.record_checkpoints {
            return;
        }
        if self.cur_page != 1 && (self.cur_page - 1) % CHECKPOINT_STRIDE != 0 {
            return;
        }
        let est = 32 + rec.value.len();
        if self.checkpoint_bytes.saturating_add(est) > self.checkpoint_budget {
            return;
        }
        self.checkpoint_bytes += est;
        self.checkpoints.push(PageCheckpoint {
            page: self.cur_page,
            metric: metric_for_sort(rec, &self.sort),
            value: rec.value.clone(),
        });
    }

    fn push(&mut self, rec: EndpointRec) -> bool {
        let lines = count_endpoint_lines(&rec.value, rec.count, self.layout.max_chars_per_line);
        let h = self.layout.bubble_vertical_chrome
            + self.layout.first_line_height
            + (lines.saturating_sub(1) as f64) * self.layout.line_advance;
        let exceeds = self.used + self.layout.item_gap + h > self.layout.body_height;
        if !self.cur_items.is_empty() && exceeds {
            if self.cur_page == self.target_page {
                self.target_items = std::mem::take(&mut self.cur_items);
                if self.stop_after_target {
                    return false;
                }
            } else {
                self.cur_items.clear();
            }
            self.cur_page += 1;
            self.used = h;
            self.maybe_record_checkpoint(&rec);
        } else {
            if self.cur_items.is_empty() {
                self.maybe_record_checkpoint(&rec);
            } else {
                self.used += self.layout.item_gap;
            }
            self.used += h;
        }
        if self.cur_page == self.target_page || !self.stop_after_target {
            self.cur_items.push(rec);
        }
        self.total += 1;
        true
    }

    fn finish(self) -> (Vec<EndpointRec>, usize, usize, Vec<PageCheckpoint>) {
        if self.stop_after_target {
            let items = if !self.target_items.is_empty() {
                self.target_items
            } else if self.cur_page == self.target_page {
                self.cur_items
            } else {
                Vec::new()
            };
            return (items, self.cur_page, self.total, self.checkpoints);
        }
        if self.total == 0 {
            return (Vec::new(), 0, 0, self.checkpoints);
        }
        let page_count = self.cur_page;
        let items = if self.target_page >= page_count {
            self.cur_items
        } else {
            self.target_items
        };
        (items, page_count, self.total, self.checkpoints)
    }
}

pub fn open_or_init(db: &Database) -> Result<(), String> {
    let txn = db.begin_write().map_err(|e| e.to_string())?;
    {
        let mut sys = txn.open_table(SYS).map_err(|e| e.to_string())?;
        let version = sys
            .get("version")
            .map_err(|e| e.to_string())?
            .and_then(|g| g.value().try_into().ok().map(u32::from_le_bytes));
        let needs_migrate = match version {
            None => {
                sys.insert("version", SCHEMA_VERSION.to_le_bytes().as_slice())
                    .map_err(|e| e.to_string())?;
                sys.insert("epoch", 1u64.to_le_bytes().as_slice())
                    .map_err(|e| e.to_string())?;
                sys.insert("next_proc_id", 1u64.to_le_bytes().as_slice())
                    .map_err(|e| e.to_string())?;
                false
            }
            Some(v) => v < SCHEMA_VERSION,
        };
        if needs_migrate {
            sys.insert("version", SCHEMA_VERSION.to_le_bytes().as_slice())
                .map_err(|e| e.to_string())?;
        }
        drop(sys);

        let _ = txn.open_table(PROC_BY_KEY).map_err(|e| e.to_string())?;
        let proc_meta = txn.open_table(PROC_META).map_err(|e| e.to_string())?;
        let mut proc_by_base = txn
            .open_table(PROC_IDS_BY_BASENAME)
            .map_err(|e| e.to_string())?;
        let entries = txn.open_table(ENTRIES).map_err(|e| e.to_string())?;
        if needs_migrate {
            let _ = txn.delete_table(OLD_IDX_COUNT);
            let _ = txn.delete_table(OLD_IDX_RECENT);
            let _ = txn.delete_table(IDX_COUNT);
            let _ = txn.delete_table(IDX_RECENT);
            let mut idx_count = txn.open_table(IDX_COUNT).map_err(|e| e.to_string())?;
            let mut idx_recent = txn.open_table(IDX_RECENT).map_err(|e| e.to_string())?;
            for item in proc_meta.iter().map_err(|e| e.to_string())? {
                let (k, v) = item.map_err(|e| e.to_string())?;
                if let Some(meta) = ProcMeta::decode(k.value(), v.value()) {
                    let bkey = basename_index_key(&meta.key, meta.id);
                    proc_by_base
                        .insert(bkey.as_slice(), ())
                        .map_err(|e| e.to_string())?;
                }
            }
            for item in entries.iter().map_err(|e| e.to_string())? {
                let (k, v) = item.map_err(|e| e.to_string())?;
                let raw = k.value();
                if raw.len() <= 9 {
                    continue;
                }
                let Ok(proc_id_bytes) = raw[0..8].try_into() else {
                    continue;
                };
                let proc_id = u64::from_be_bytes(proc_id_bytes);
                let kind = raw[8];
                let Ok(val) = std::str::from_utf8(&raw[9..]) else {
                    continue;
                };
                if let Some((count, last_seen)) = decode_entry_val(v.value()) {
                    let c_key = metric_index_key(proc_id, kind, count, val);
                    let r_key = metric_index_key(proc_id, kind, last_seen.max(0) as u64, val);
                    idx_count
                        .insert(c_key.as_slice(), last_seen)
                        .map_err(|e| e.to_string())?;
                    idx_recent
                        .insert(r_key.as_slice(), count)
                        .map_err(|e| e.to_string())?;
                }
            }
        } else {
            let _ = txn.open_table(IDX_COUNT).map_err(|e| e.to_string())?;
            let _ = txn.open_table(IDX_RECENT).map_err(|e| e.to_string())?;
        }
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

pub fn ingest_in_txn(
    txn: &redb::WriteTransaction,
    deltas: &[EndpointDelta],
    windows_case_insensitive: bool,
) -> Result<usize, String> {
    if deltas.is_empty() {
        return Ok(0);
    }
    let mut by_proc: HashMap<String, HashMap<(u8, String), (u64, i64)>> = HashMap::new();
    for delta in deltas {
        if delta.kind != KIND_IP && delta.kind != KIND_DOMAIN {
            continue;
        }
        let proc_key = normalize_process_key(&delta.process_key, windows_case_insensitive);
        let value = delta.value.trim().to_string();
        if proc_key.is_empty() || value.is_empty() || delta.count_delta == 0 {
            continue;
        }
        let entry = by_proc
            .entry(proc_key)
            .or_default()
            .entry((delta.kind, value))
            .or_insert((0, 0));
        entry.0 = entry.0.saturating_add(delta.count_delta);
        if delta.last_seen_millis > entry.1 {
            entry.1 = delta.last_seen_millis;
        }
    }
    if by_proc.is_empty() {
        return Ok(0);
    }

    let mut applied = 0usize;
    let mut sys = txn.open_table(SYS).map_err(|e| e.to_string())?;
    let mut proc_by_key = txn.open_table(PROC_BY_KEY).map_err(|e| e.to_string())?;
    let mut proc_meta = txn.open_table(PROC_META).map_err(|e| e.to_string())?;
    let mut proc_by_base = txn
        .open_table(PROC_IDS_BY_BASENAME)
        .map_err(|e| e.to_string())?;
    let mut entries = txn.open_table(ENTRIES).map_err(|e| e.to_string())?;
    let mut idx_count = txn.open_table(IDX_COUNT).map_err(|e| e.to_string())?;
    let mut idx_recent = txn.open_table(IDX_RECENT).map_err(|e| e.to_string())?;

    let mut next_proc_id = sys
        .get("next_proc_id")
        .map_err(|e| e.to_string())?
        .and_then(|g| g.value().try_into().ok().map(u64::from_le_bytes))
        .unwrap_or(1);
    let mut proc_count = proc_by_key.len().map_err(|e| e.to_string())? as usize;

    for (proc_key, ep_map) in by_proc {
        let existing_id = proc_by_key
            .get(proc_key.as_str())
            .map_err(|e| e.to_string())?
            .map(|g| g.value());
        let proc_id = if let Some(id) = existing_id {
            id
        } else {
            if proc_count >= MAX_PROCESSES {
                continue;
            }
            let id = next_proc_id;
            next_proc_id = next_proc_id.saturating_add(1);
            proc_count += 1;
            proc_by_key
                .insert(proc_key.as_str(), id)
                .map_err(|e| e.to_string())?;
            let bkey = basename_index_key(&proc_key, id);
            proc_by_base
                .insert(bkey.as_slice(), ())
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
        let mut meta_dirty = false;

        for ((kind, value), (count_delta, last_seen)) in ep_map {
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
                let (count_slot, limit_flag) = if kind == KIND_IP {
                    (&mut meta.ip_count, &mut meta.ip_limit)
                } else {
                    (&mut meta.domain_count, &mut meta.domain_limit)
                };
                if *count_slot >= MAX_PER_BUCKET {
                    // Once the limit flag is persisted, drop overflow silently without bumping rev.
                    if !*limit_flag {
                        *limit_flag = true;
                        meta_dirty = true;
                    }
                    continue;
                }
                *count_slot += 1;
                (count_delta, last_seen)
            };

            let encoded = encode_entry_val(new_count, new_seen);
            entries
                .insert(ekey.as_slice(), encoded.as_slice())
                .map_err(|e| e.to_string())?;
            let new_c_idx = metric_index_key(proc_id, kind, new_count, &value);
            let new_r_idx = metric_index_key(proc_id, kind, new_seen.max(0) as u64, &value);
            idx_count
                .insert(new_c_idx.as_slice(), new_seen)
                .map_err(|e| e.to_string())?;
            idx_recent
                .insert(new_r_idx.as_slice(), new_count)
                .map_err(|e| e.to_string())?;
            meta_dirty = true;
            applied += 1;
        }

        if meta_dirty {
            meta.rev = meta.rev.saturating_add(1);
            proc_meta
                .insert(proc_id, meta.encode().as_slice())
                .map_err(|e| e.to_string())?;
        }
    }
    sys.insert("next_proc_id", next_proc_id.to_le_bytes().as_slice())
        .map_err(|e| e.to_string())?;
    Ok(applied)
}

pub fn ingest(
    db: &Database,
    deltas: &[EndpointDelta],
    windows_case_insensitive: bool,
) -> Result<usize, String> {
    if deltas.is_empty() {
        return Ok(0);
    }
    let txn = db.begin_write().map_err(|e| e.to_string())?;
    let applied = ingest_in_txn(&txn, deltas, windows_case_insensitive)?;
    txn.commit().map_err(|e| e.to_string())?;
    Ok(applied)
}

fn find_matching_procs(
    txn: &redb::ReadTransaction,
    target_key: &str,
    match_type: &str,
    is_windows: bool,
) -> Result<Vec<ProcMeta>, String> {
    let proc_meta = txn.open_table(PROC_META).map_err(|e| e.to_string())?;
    let mut matched = Vec::new();
    if match_type == MATCH_PROCESS_NAME {
        let proc_by_base = txn
            .open_table(PROC_IDS_BY_BASENAME)
            .map_err(|e| e.to_string())?;
        let (start, end) = basename_index_bounds(target_key);
        let iter = proc_by_base
            .range(start.as_slice()..end.as_slice())
            .map_err(|e| e.to_string())?;
        for item in iter {
            let (k, _) = item.map_err(|e| e.to_string())?;
            let Some(proc_id) = decode_basename_proc_id(k.value()) else {
                continue;
            };
            if let Some(meta) = proc_meta
                .get(proc_id)
                .map_err(|e| e.to_string())?
                .and_then(|g| ProcMeta::decode(proc_id, g.value()))
            {
                if matches_process_key(&meta.key, target_key, match_type, is_windows) {
                    matched.push(meta);
                }
            }
        }
    } else {
        let proc_by_key = txn.open_table(PROC_BY_KEY).map_err(|e| e.to_string())?;
        if let Some(proc_id) = proc_by_key
            .get(target_key)
            .map_err(|e| e.to_string())?
            .map(|g| g.value())
        {
            if let Some(meta) = proc_meta
                .get(proc_id)
                .map_err(|e| e.to_string())?
                .and_then(|g| ProcMeta::decode(proc_id, g.value()))
            {
                matched.push(meta);
            }
        }
    }
    matched.sort_by(|a, b| a.key.cmp(&b.key));
    Ok(matched)
}

fn matches_filter(val: &str, lower_filter: &str, filter_ascii: bool) -> bool {
    if lower_filter.is_empty() {
        return true;
    }
    if filter_ascii && val.is_ascii() {
        val.to_ascii_lowercase().contains(lower_filter)
    } else {
        val.to_lowercase().contains(lower_filter)
    }
}

fn best_checkpoint(state: &BucketIndexState, requested_page: usize) -> Option<&PageCheckpoint> {
    let idx = state
        .checkpoints
        .partition_point(|cp| cp.page <= requested_page);
    if idx == 0 {
        None
    } else {
        Some(&state.checkpoints[idx - 1])
    }
}

fn build_overlay_records_for_single_proc(
    txn: &redb::ReadTransaction,
    proc_meta: &ProcMeta,
    kind: u8,
    sort: &str,
    lower_filter: &str,
    overlay: &HashMap<(u8, String), (u64, i64)>,
) -> Result<(Vec<EndpointRec>, HashSet<String>, bool), String> {
    let entries = txn.open_table(ENTRIES).map_err(|e| e.to_string())?;
    let mut overlay_recs = Vec::new();
    let mut overlay_values = HashSet::new();
    let filter_ascii = lower_filter.is_ascii();
    let mut bucket_count = if kind == KIND_IP {
        proc_meta.ip_count
    } else {
        proc_meta.domain_count
    };
    let mut hit_limit = if kind == KIND_IP {
        proc_meta.ip_limit
    } else {
        proc_meta.domain_limit
    };

    for ((k, value), (delta_count, delta_seen)) in overlay {
        if *k != kind || *delta_count == 0 {
            continue;
        }
        let ekey = entry_key(proc_meta.id, kind, value);
        let old = entries
            .get(ekey.as_slice())
            .map_err(|e| e.to_string())?
            .and_then(|g| decode_entry_val(g.value()));
        let (count, last_seen) = if let Some((old_count, old_seen)) = old {
            overlay_values.insert(value.clone());
            (
                old_count.saturating_add(*delta_count),
                old_seen.max(*delta_seen),
            )
        } else {
            if bucket_count >= MAX_PER_BUCKET {
                hit_limit = true;
                continue;
            }
            bucket_count += 1;
            (*delta_count, *delta_seen)
        };
        if matches_filter(value, lower_filter, filter_ascii) {
            overlay_recs.push(EndpointRec {
                value: value.clone(),
                count,
                last_seen,
            });
        }
    }
    overlay_recs.sort_by(|a, b| compare_index_order(a, b, sort));
    Ok((overlay_recs, overlay_values, hit_limit))
}

fn stream_single_proc_kind(
    txn: &redb::ReadTransaction,
    proc_meta: &ProcMeta,
    kind: u8,
    sort: &str,
    lower_filter: &str,
    layout: &EndpointLayoutMetrics,
    requested_page: usize,
    overlay: &HashMap<(u8, String), (u64, i64)>,
    cached: Option<&BucketIndexState>,
) -> Result<(Vec<EndpointRec>, BucketIndexState, bool), String> {
    let proc_id = proc_meta.id;
    let (bucket_start, bucket_end) = bucket_bounds(proc_id, kind);
    let filter_ascii = lower_filter.is_ascii();
    let has_overlay = overlay.keys().any(|(k, _)| *k == kind);
    let use_cached = cached.is_some() && lower_filter.is_empty() && !has_overlay;

    let (start_page, start_anchor, stop_after_target) = if let Some(state) = cached.filter(|_| use_cached) {
        if let Some(cp) = best_checkpoint(state, requested_page) {
            (cp.page, Some(cp.clone()), true)
        } else {
            (1, None, true)
        }
    } else {
        (1, None, false)
    };

    let (overlay_recs, overlay_values, overlay_limit) = if has_overlay {
        build_overlay_records_for_single_proc(txn, proc_meta, kind, sort, lower_filter, overlay)?
    } else {
        (
            Vec::new(),
            HashSet::new(),
            if kind == KIND_IP {
                proc_meta.ip_limit
            } else {
                proc_meta.domain_limit
            },
        )
    };
    let mut overlay_idx = 0usize;

    let mut acc = StreamPageAcc::new(
        layout.clone(),
        requested_page,
        start_page,
        !use_cached && lower_filter.is_empty() && !has_overlay,
        MAX_SESSION_BYTES / 2,
        sort,
        stop_after_target,
    );

    let mut push_with_merge = |acc: &mut StreamPageAcc, rec: EndpointRec| -> bool {
        while overlay_idx < overlay_recs.len()
            && compare_index_order(&overlay_recs[overlay_idx], &rec, sort) != Ordering::Greater
        {
            let ov = overlay_recs[overlay_idx].clone();
            overlay_idx += 1;
            if !acc.push(ov) {
                return false;
            }
        }
        acc.push(rec)
    };

    let mut hit_stop = false;
    match sort {
        "countAsc" | "countDesc" => {
            let desc = sort == "countDesc";
            let table = txn.open_table(IDX_COUNT).map_err(|e| e.to_string())?;
            let range_end_key = start_anchor
                .as_ref()
                .map(|cp| metric_index_key(proc_id, kind, cp.metric, &cp.value));
            let iter = if desc {
                if let Some(anchor_key) = range_end_key.as_ref() {
                    table
                        .range((
                            Bound::Included(bucket_start.as_slice()),
                            Bound::Included(anchor_key.as_slice()),
                        ))
                        .map_err(|e| e.to_string())?
                } else {
                    table
                        .range(bucket_start.as_slice()..bucket_end.as_slice())
                        .map_err(|e| e.to_string())?
                }
            } else if let Some(anchor_key) = range_end_key.as_ref() {
                table
                    .range((
                        Bound::Included(anchor_key.as_slice()),
                        Bound::Excluded(bucket_end.as_slice()),
                    ))
                    .map_err(|e| e.to_string())?
            } else {
                table
                    .range(bucket_start.as_slice()..bucket_end.as_slice())
                    .map_err(|e| e.to_string())?
            };
            let ordered: Box<dyn Iterator<Item = _>> = if desc {
                Box::new(iter.rev())
            } else {
                Box::new(iter)
            };
            for item in ordered {
                let (k, v) = item.map_err(|e| e.to_string())?;
                let bytes = k.value();
                if bytes.len() <= 17 {
                    continue;
                }
                let Ok(val) = std::str::from_utf8(&bytes[17..]) else {
                    continue;
                };
                if has_overlay && overlay_values.contains(val) {
                    continue;
                }
                if !matches_filter(val, lower_filter, filter_ascii) {
                    continue;
                }
                let Ok(metric_bytes) = bytes[9..17].try_into() else {
                    continue;
                };
                let rec = EndpointRec {
                    value: val.to_string(),
                    count: u64::from_be_bytes(metric_bytes),
                    last_seen: v.value(),
                };
                if !push_with_merge(&mut acc, rec) {
                    hit_stop = true;
                    break;
                }
            }
        }
        "recentAsc" | "recentDesc" => {
            let desc = sort == "recentDesc";
            let table = txn.open_table(IDX_RECENT).map_err(|e| e.to_string())?;
            let range_end_key = start_anchor
                .as_ref()
                .map(|cp| metric_index_key(proc_id, kind, cp.metric, &cp.value));
            let iter = if desc {
                if let Some(anchor_key) = range_end_key.as_ref() {
                    table
                        .range((
                            Bound::Included(bucket_start.as_slice()),
                            Bound::Included(anchor_key.as_slice()),
                        ))
                        .map_err(|e| e.to_string())?
                } else {
                    table
                        .range(bucket_start.as_slice()..bucket_end.as_slice())
                        .map_err(|e| e.to_string())?
                }
            } else if let Some(anchor_key) = range_end_key.as_ref() {
                table
                    .range((
                        Bound::Included(anchor_key.as_slice()),
                        Bound::Excluded(bucket_end.as_slice()),
                    ))
                    .map_err(|e| e.to_string())?
            } else {
                table
                    .range(bucket_start.as_slice()..bucket_end.as_slice())
                    .map_err(|e| e.to_string())?
            };
            let ordered: Box<dyn Iterator<Item = _>> = if desc {
                Box::new(iter.rev())
            } else {
                Box::new(iter)
            };
            for item in ordered {
                let (k, v) = item.map_err(|e| e.to_string())?;
                let bytes = k.value();
                if bytes.len() <= 17 {
                    continue;
                }
                let Ok(val) = std::str::from_utf8(&bytes[17..]) else {
                    continue;
                };
                if has_overlay && overlay_values.contains(val) {
                    continue;
                }
                if !matches_filter(val, lower_filter, filter_ascii) {
                    continue;
                }
                let Ok(metric_bytes) = bytes[9..17].try_into() else {
                    continue;
                };
                let rec = EndpointRec {
                    value: val.to_string(),
                    count: v.value(),
                    last_seen: u64::from_be_bytes(metric_bytes) as i64,
                };
                if !push_with_merge(&mut acc, rec) {
                    hit_stop = true;
                    break;
                }
            }
        }
        _ => {
            let desc = sort == "nameDesc";
            let entries = txn.open_table(ENTRIES).map_err(|e| e.to_string())?;
            let range_end_key = start_anchor
                .as_ref()
                .map(|cp| entry_key(proc_id, kind, &cp.value));
            let iter = if desc {
                if let Some(anchor_key) = range_end_key.as_ref() {
                    entries
                        .range((
                            Bound::Included(bucket_start.as_slice()),
                            Bound::Included(anchor_key.as_slice()),
                        ))
                        .map_err(|e| e.to_string())?
                } else {
                    entries
                        .range(bucket_start.as_slice()..bucket_end.as_slice())
                        .map_err(|e| e.to_string())?
                }
            } else if let Some(anchor_key) = range_end_key.as_ref() {
                entries
                    .range((
                        Bound::Included(anchor_key.as_slice()),
                        Bound::Excluded(bucket_end.as_slice()),
                    ))
                    .map_err(|e| e.to_string())?
            } else {
                entries
                    .range(bucket_start.as_slice()..bucket_end.as_slice())
                    .map_err(|e| e.to_string())?
            };
            let ordered: Box<dyn Iterator<Item = _>> = if desc {
                Box::new(iter.rev())
            } else {
                Box::new(iter)
            };
            for item in ordered {
                let (k, v) = item.map_err(|e| e.to_string())?;
                let raw = k.value();
                if raw.len() <= 9 {
                    continue;
                }
                let Ok(val) = std::str::from_utf8(&raw[9..]) else {
                    continue;
                };
                if has_overlay && overlay_values.contains(val) {
                    continue;
                }
                if !matches_filter(val, lower_filter, filter_ascii) {
                    continue;
                }
                if let Some((count, last_seen)) = decode_entry_val(v.value()) {
                    let rec = EndpointRec {
                        value: val.to_string(),
                        count,
                        last_seen,
                    };
                    if !push_with_merge(&mut acc, rec) {
                        hit_stop = true;
                        break;
                    }
                }
            }
        }
    }

    while !hit_stop && overlay_idx < overlay_recs.len() {
        let ov = overlay_recs[overlay_idx].clone();
        overlay_idx += 1;
        if !acc.push(ov) {
            break;
        }
    }

    let (items, computed_pages, computed_total, checkpoints) = acc.finish();
    let next_state = if let Some(prev) = cached.filter(|_| use_cached) {
        BucketIndexState {
            total: prev.total,
            total_pages: prev.total_pages,
            checkpoints: prev.checkpoints.clone(),
        }
    } else {
        BucketIndexState {
            total: computed_total,
            total_pages: computed_pages,
            checkpoints,
        }
    };
    Ok((items, next_state, overlay_limit))
}

struct MergeItem {
    value: String,
    count: u64,
    last_seen: i64,
    proc_idx: usize,
    desc: bool,
}

impl PartialEq for MergeItem {
    fn eq(&self, other: &Self) -> bool {
        self.value == other.value
    }
}

impl Eq for MergeItem {}

impl PartialOrd for MergeItem {
    fn partial_cmp(&self, other: &Self) -> Option<Ordering> {
        Some(self.cmp(other))
    }
}

impl Ord for MergeItem {
    fn cmp(&self, other: &Self) -> Ordering {
        if self.desc {
            self.value.cmp(&other.value)
        } else {
            other.value.cmp(&self.value)
        }
    }
}

fn next_merge_item<'a>(
    iter: &mut dyn Iterator<
        Item = Result<(redb::AccessGuard<'a, &'static [u8]>, redb::AccessGuard<'a, &'static [u8]>), redb::StorageError>,
    >,
    proc_idx: usize,
    desc: bool,
    lower_filter: &str,
    filter_ascii: bool,
) -> Result<Option<MergeItem>, String> {
    for item in iter {
        let (k, v) = item.map_err(|e| e.to_string())?;
        let raw = k.value();
        if raw.len() <= 9 {
            continue;
        }
        let Ok(val) = std::str::from_utf8(&raw[9..]) else {
            continue;
        };
        if !matches_filter(val, lower_filter, filter_ascii) {
            continue;
        }
        if let Some((count, last_seen)) = decode_entry_val(v.value()) {
            return Ok(Some(MergeItem {
                value: val.to_string(),
                count,
                last_seen,
                proc_idx,
                desc,
            }));
        }
    }
    Ok(None)
}

fn stream_multi_proc_by_name(
    txn: &redb::ReadTransaction,
    procs: &[ProcMeta],
    kind: u8,
    desc: bool,
    lower_filter: &str,
    layout: &EndpointLayoutMetrics,
    requested_page: usize,
) -> Result<(Vec<EndpointRec>, usize, usize), String> {
    let entries = txn.open_table(ENTRIES).map_err(|e| e.to_string())?;
    let filter_ascii = lower_filter.is_ascii();
    let mut iters: Vec<Box<dyn Iterator<Item = Result<_, _>>>> = Vec::with_capacity(procs.len());
    for p in procs {
        let (start, end) = bucket_bounds(p.id, kind);
        let range = entries
            .range(start.as_slice()..end.as_slice())
            .map_err(|e| e.to_string())?;
        if desc {
            iters.push(Box::new(range.rev()));
        } else {
            iters.push(Box::new(range));
        }
    }

    let mut heap = BinaryHeap::with_capacity(iters.len());
    for (idx, iter) in iters.iter_mut().enumerate() {
        if let Some(head) = next_merge_item(iter.as_mut(), idx, desc, lower_filter, filter_ascii)? {
            heap.push(head);
        }
    }
    let mut acc = StreamPageAcc::new(
        layout.clone(),
        requested_page,
        1,
        false,
        0,
        if desc { "nameDesc" } else { "nameAsc" },
        false,
    );
    while let Some(first) = heap.pop() {
        let mut count = first.count;
        let mut last_seen = first.last_seen;
        let value = first.value;
        if let Some(next_item) = next_merge_item(
            iters[first.proc_idx].as_mut(),
            first.proc_idx,
            desc,
            lower_filter,
            filter_ascii,
        )? {
            heap.push(next_item);
        }
        while let Some(peek) = heap.peek() {
            if peek.value != value {
                break;
            }
            let dup = heap.pop().expect("peeked item exists");
            count = count.saturating_add(dup.count);
            last_seen = last_seen.max(dup.last_seen);
            if let Some(next_item) = next_merge_item(
                iters[dup.proc_idx].as_mut(),
                dup.proc_idx,
                desc,
                lower_filter,
                filter_ascii,
            )? {
                heap.push(next_item);
            }
        }
        acc.push(EndpointRec {
            value,
            count,
            last_seen,
        });
    }
    let (items, pages, total, _) = acc.finish();
    Ok((items, pages, total))
}

fn collect_multi_proc_records(
    txn: &redb::ReadTransaction,
    procs: &[ProcMeta],
    kind: u8,
    sort: &str,
    lower_filter: &str,
    overlay: &HashMap<(u8, String), (u64, i64)>,
) -> Result<Vec<EndpointRec>, String> {
    let entries = txn.open_table(ENTRIES).map_err(|e| e.to_string())?;
    let filter_ascii = lower_filter.is_ascii();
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
            let Ok(val) = std::str::from_utf8(&raw[9..]) else {
                continue;
            };
            if !matches_filter(val, lower_filter, filter_ascii) {
                continue;
            }
            if let Some((count, last_seen)) = decode_entry_val(v.value()) {
                let slot = merged.entry(val.to_string()).or_insert((0, 0));
                slot.0 = slot.0.saturating_add(count);
                slot.1 = slot.1.max(last_seen);
            }
        }
    }
    for ((k, value), (delta_count, delta_seen)) in overlay {
        if *k != kind || *delta_count == 0 {
            continue;
        }
        if !matches_filter(value, lower_filter, filter_ascii) {
            continue;
        }
        let slot = merged.entry(value.clone()).or_insert((0, 0));
        slot.0 = slot.0.saturating_add(*delta_count);
        slot.1 = slot.1.max(*delta_seen);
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
    let empty = HashMap::new();
    query_snapshot_with_overlay(db, req, 0, &empty)
}

pub fn query_snapshot_with_overlay(
    db: &Database,
    req: &EndpointSnapshotReq,
    overlay_rev: u64,
    overlay: &HashMap<(u8, String), (u64, i64)>,
) -> Result<ProcessEndpointsSnapshot, String> {
    let target_key = normalize_target_key(&req.key, &req.match_type, req.is_windows);
    if target_key.is_empty() {
        release_active_session();
        return Ok(empty_snapshot());
    }
    let lower_owned = req.query.trim().to_lowercase();
    let lower_query = truncate_utf8(&lower_owned, MAX_QUERY_LEN);
    let sort = normalize_sort(&req.sort);
    let layout = clamp_layout(req.layout.clone());
    let layout_key = LayoutKey::from_layout(&layout);
    let requested_page = req.page.max(1);

    let txn = db.begin_read().map_err(|e| e.to_string())?;
    let sys = txn.open_table(SYS).map_err(|e| e.to_string())?;
    let epoch = sys
        .get("epoch")
        .map_err(|e| e.to_string())?
        .and_then(|g| g.value().try_into().ok().map(u64::from_le_bytes))
        .unwrap_or(1);
    let matched = find_matching_procs(&txn, &target_key, &req.match_type, req.is_windows)?;
    let rev = compute_matched_meta_rev(epoch, &matched, overlay_rev);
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
    let has_overlay_data = !overlay.is_empty();
    let has_any_data = has_overlay_data
        || matched
            .iter()
            .any(|p| p.ip_count > 0 || p.domain_count > 0);
    if matched.is_empty() && !has_overlay_data {
        release_active_session();
        return Ok(ProcessEndpointsSnapshot {
            rev,
            ..empty_snapshot()
        });
    }

    let (mut ip_page, ip_pages, ip_total, ip_limit_reached, mut dom_page, dom_pages, dom_total, domain_limit_reached) =
        if matched.len() == 1 && !has_overlay_data {
            let cached_pair = {
                let mut guard = active_session().lock().ok();
                guard
                    .as_mut()
                    .and_then(|opt| opt.take())
                    .filter(|s| {
                        s.target_key == target_key
                            && s.match_type == req.match_type
                            && s.is_windows == req.is_windows
                            && s.rev == rev
                            && s.sort == sort
                            && s.lower_query == lower_query
                            && s.layout_key == layout_key
                    })
            };
            let (ip_items, ip_state, ip_lim) = stream_single_proc_kind(
                &txn,
                &matched[0],
                KIND_IP,
                sort,
                lower_query,
                &layout,
                requested_page,
                overlay,
                cached_pair.as_ref().map(|s| &s.ip),
            )?;
            let (dom_items, dom_state, dom_lim) = stream_single_proc_kind(
                &txn,
                &matched[0],
                KIND_DOMAIN,
                sort,
                lower_query,
                &layout,
                requested_page,
                overlay,
                cached_pair.as_ref().map(|s| &s.domain),
            )?;
            let ip_pages = ip_state.total_pages;
            let ip_total = ip_state.total;
            let dom_pages = dom_state.total_pages;
            let dom_total = dom_state.total;
            if lower_query.is_empty() {
                if let Ok(mut guard) = active_session().lock() {
                    *guard = Some(ActiveAppSession {
                        target_key: target_key.clone(),
                        match_type: req.match_type.clone(),
                        is_windows: req.is_windows,
                        rev,
                        sort: sort.to_string(),
                        lower_query: String::new(),
                        layout_key,
                        ip: ip_state,
                        domain: dom_state,
                    });
                }
            } else {
                release_active_session();
            }
            (
                ip_items, ip_pages, ip_total, ip_lim, dom_items, dom_pages, dom_total, dom_lim,
            )
        } else if matched.len() == 1 {
            release_active_session();
            let (ip_items, ip_state, ip_lim) = stream_single_proc_kind(
                &txn,
                &matched[0],
                KIND_IP,
                sort,
                lower_query,
                &layout,
                requested_page,
                overlay,
                None,
            )?;
            let (dom_items, dom_state, dom_lim) = stream_single_proc_kind(
                &txn,
                &matched[0],
                KIND_DOMAIN,
                sort,
                lower_query,
                &layout,
                requested_page,
                overlay,
                None,
            )?;
            (
                ip_items,
                ip_state.total_pages,
                ip_state.total,
                ip_lim,
                dom_items,
                dom_state.total_pages,
                dom_state.total,
                dom_lim,
            )
        } else if !has_overlay_data && (sort == "nameAsc" || sort == "nameDesc") {
            release_active_session();
            let desc = sort == "nameDesc";
            let (ip_items, ip_pages, ip_total) = stream_multi_proc_by_name(
                &txn,
                &matched,
                KIND_IP,
                desc,
                lower_query,
                &layout,
                requested_page,
            )?;
            let (dom_items, dom_pages, dom_total) = stream_multi_proc_by_name(
                &txn,
                &matched,
                KIND_DOMAIN,
                desc,
                lower_query,
                &layout,
                requested_page,
            )?;
            let ip_lim = matched.iter().any(|p| p.ip_limit);
            let dom_lim = matched.iter().any(|p| p.domain_limit);
            (
                ip_items, ip_pages, ip_total, ip_lim, dom_items, dom_pages, dom_total, dom_lim,
            )
        } else {
            release_active_session();
            let ip_all =
                collect_multi_proc_records(&txn, &matched, KIND_IP, sort, lower_query, overlay)?;
            let dom_all = collect_multi_proc_records(
                &txn,
                &matched,
                KIND_DOMAIN,
                sort,
                lower_query,
                overlay,
            )?;
            let mut ip_acc =
                StreamPageAcc::new(layout.clone(), requested_page, 1, false, 0, sort, false);
            for rec in ip_all {
                ip_acc.push(rec);
            }
            let (ip_items, ip_pages, ip_total, _) = ip_acc.finish();
            let mut dom_acc =
                StreamPageAcc::new(layout.clone(), requested_page, 1, false, 0, sort, false);
            for rec in dom_all {
                dom_acc.push(rec);
            }
            let (dom_items, dom_pages, dom_total, _) = dom_acc.finish();
            let ip_lim = matched.iter().any(|p| p.ip_limit);
            let dom_lim = matched.iter().any(|p| p.domain_limit);
            (
                ip_items, ip_pages, ip_total, ip_lim, dom_items, dom_pages, dom_total, dom_lim,
            )
        };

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
    release_active_session();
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
            let _ = txn.delete_table(PROC_IDS_BY_BASENAME);
            let _ = txn.delete_table(ENTRIES);
            let _ = txn.delete_table(IDX_COUNT);
            let _ = txn.delete_table(IDX_RECENT);
            let _ = txn.open_table(PROC_BY_KEY).map_err(|e| e.to_string())?;
            let _ = txn.open_table(PROC_META).map_err(|e| e.to_string())?;
            let _ = txn
                .open_table(PROC_IDS_BY_BASENAME)
                .map_err(|e| e.to_string())?;
            let _ = txn.open_table(ENTRIES).map_err(|e| e.to_string())?;
            let _ = txn.open_table(IDX_COUNT).map_err(|e| e.to_string())?;
            let _ = txn.open_table(IDX_RECENT).map_err(|e| e.to_string())?;
        } else {
            drop(sys);
            let mut proc_by_key = txn.open_table(PROC_BY_KEY).map_err(|e| e.to_string())?;
            let mut proc_meta = txn.open_table(PROC_META).map_err(|e| e.to_string())?;
            let mut proc_by_base = txn
                .open_table(PROC_IDS_BY_BASENAME)
                .map_err(|e| e.to_string())?;
            let mut entries = txn.open_table(ENTRIES).map_err(|e| e.to_string())?;
            let mut idx_count = txn.open_table(IDX_COUNT).map_err(|e| e.to_string())?;
            let mut idx_recent = txn.open_table(IDX_RECENT).map_err(|e| e.to_string())?;
            let doomed: Vec<(u64, String)> = if match_type == MATCH_PROCESS_NAME {
                let (start, end) = basename_index_bounds(&target_key);
                proc_by_base
                    .range(start.as_slice()..end.as_slice())
                    .map_err(|e| e.to_string())?
                    .filter_map(|r| {
                        let (k, _) = r.ok()?;
                        let proc_id = decode_basename_proc_id(k.value())?;
                        let meta = proc_meta
                            .get(proc_id)
                            .ok()
                            .flatten()
                            .and_then(|g| ProcMeta::decode(proc_id, g.value()))?;
                        matches_process_key(&meta.key, &target_key, match_type, is_windows)
                            .then_some((meta.id, meta.key))
                    })
                    .collect()
            } else {
                proc_by_key
                    .get(target_key.as_str())
                    .map_err(|e| e.to_string())?
                    .and_then(|g| {
                        let proc_id = g.value();
                        let meta = proc_meta
                            .get(proc_id)
                            .ok()
                            .flatten()
                            .and_then(|m| ProcMeta::decode(proc_id, m.value()))?;
                        Some(vec![(meta.id, meta.key)])
                    })
                    .unwrap_or_default()
            };
            for (proc_id, proc_key) in doomed {
                let _ = proc_by_key.remove(proc_key.as_str());
                let _ = proc_meta.remove(proc_id);
                let bkey = basename_index_key(&proc_key, proc_id);
                let _ = proc_by_base.remove(bkey.as_slice());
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
    let db = Database::builder()
        .set_cache_size(STATS_REDB_CACHE_BYTES)
        .create(path)
        .map_err(|e| e.to_string())?;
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
    fn merges_windows_process_name_case_insensitively() {
        let dir = fc_db::write_center::unique_temp_dir("ep_merge_test");
        let path = dir.join("stats.redb");
        let _ = std::fs::remove_dir_all(&dir);
        let db = open_db_file(&path).unwrap();
        let applied = ingest(
            &db,
            &[
                EndpointDelta {
                    process_key: r"C:\A\Chrome.exe".into(),
                    kind: KIND_DOMAIN,
                    value: "example.com".into(),
                    count_delta: 2,
                    last_seen_millis: 100,
                },
                EndpointDelta {
                    process_key: r"D:\Other\chrome.exe".into(),
                    kind: KIND_DOMAIN,
                    value: "example.com".into(),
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
        let dir = fc_db::write_center::unique_temp_dir("ep_pg_test");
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

    #[test]
    fn overlay_merges_and_single_slot_evicts_previous_app() {
        let dir = fc_db::write_center::unique_temp_dir("ep_overlay_test");
        let path = dir.join("stats.redb");
        let _ = std::fs::remove_dir_all(&dir);
        let db = open_db_file(&path).unwrap();
        ingest(
            &db,
            &[
                EndpointDelta {
                    process_key: "app_a".into(),
                    kind: KIND_DOMAIN,
                    value: "a.example".into(),
                    count_delta: 2,
                    last_seen_millis: 10,
                },
                EndpointDelta {
                    process_key: "app_b".into(),
                    kind: KIND_DOMAIN,
                    value: "b.example".into(),
                    count_delta: 1,
                    last_seen_millis: 20,
                },
            ],
            false,
        )
        .unwrap();
        let base_req = EndpointSnapshotReq {
            key: "app_a".into(),
            match_type: String::new(),
            is_windows: false,
            query: String::new(),
            sort: "countDesc".into(),
            page: 1,
            since_rev: 0,
            layout: EndpointLayoutMetrics::default(),
        };
        let _ = query_snapshot(&db, &base_req).unwrap();
        assert_eq!(
            active_session().lock().unwrap().as_ref().unwrap().target_key,
            "app_a"
        );
        let mut overlay = HashMap::new();
        overlay.insert((KIND_DOMAIN, "a.example".into()), (5, 50));
        overlay.insert((KIND_DOMAIN, "c.example".into()), (9, 60));
        let merged = query_snapshot_with_overlay(&db, &base_req, 7, &overlay).unwrap();
        assert_eq!(merged.domain_total, 2);
        assert_eq!(merged.domains[0].value, "c.example");
        assert_eq!(merged.domains[0].count, 9);
        assert_eq!(merged.domains[1].value, "a.example");
        assert_eq!(merged.domains[1].count, 7);

        let b_req = EndpointSnapshotReq {
            key: "app_b".into(),
            ..base_req
        };
        let _ = query_snapshot(&db, &b_req).unwrap();
        assert_eq!(
            active_session().lock().unwrap().as_ref().unwrap().target_key,
            "app_b"
        );
        release_active_session();
        assert!(active_session().lock().unwrap().is_none());
        drop(db);
        let _ = std::fs::remove_dir_all(&dir);
    }
}
