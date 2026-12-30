use redb::{Database, ReadableTable, ReadableTableMetadata, TableDefinition};
use serde::{Deserialize, Serialize};
use std::collections::HashMap;
use std::path::Path;

const MAX_PER_BUCKET: u32 = 65_535;
const MAX_PROCESSES: usize = 65_535;
const SCHEMA_VERSION: u32 = 1;

pub const KIND_IP: u8 = 1;
pub const KIND_DOMAIN: u8 = 2;

const SYS: TableDefinition<&str, &[u8]> = TableDefinition::new("ep_sys");
const PROC_BY_KEY: TableDefinition<&str, u64> = TableDefinition::new("ep_proc_by_key");
const PROC_META: TableDefinition<u64, &[u8]> = TableDefinition::new("ep_proc_meta");
const ENTRIES: TableDefinition<&[u8], &[u8]> = TableDefinition::new("ep_entries");
// Bidirectional B-tree tables cover asc/desc without duplicating reverse buckets.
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

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct EndpointRecord {
    pub value: String,
    pub count: u64,
    pub last_seen_millis: i64,
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct EndpointPage {
    pub epoch: u64,
    pub total: usize,
    pub limit_reached: bool,
    pub items: Vec<EndpointRecord>,
}

#[derive(Clone)]
struct ProcMeta {
    ip_count: u32,
    domain_count: u32,
    ip_limit: bool,
    domain_limit: bool,
    key: String,
}

impl ProcMeta {
    fn encode(&self) -> Vec<u8> {
        let mut out = Vec::with_capacity(10 + self.key.len());
        out.extend_from_slice(&self.ip_count.to_le_bytes());
        out.extend_from_slice(&self.domain_count.to_le_bytes());
        out.push(u8::from(self.ip_limit) | (u8::from(self.domain_limit) << 1));
        out.extend_from_slice(self.key.as_bytes());
        out
    }

    fn decode(bytes: &[u8]) -> Option<Self> {
        if bytes.len() < 9 {
            return None;
        }
        let ip_count = u32::from_le_bytes([bytes[0], bytes[1], bytes[2], bytes[3]]);
        let domain_count = u32::from_le_bytes([bytes[4], bytes[5], bytes[6], bytes[7]]);
        let flags = bytes[8];
        let key = std::str::from_utf8(&bytes[9..]).ok()?.to_string();
        Some(Self {
            ip_count,
            domain_count,
            ip_limit: flags & 1 != 0,
            domain_limit: flags & 2 != 0,
            key,
        })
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

pub fn open_or_init(db: &Database) -> Result<(), String> {
    let txn = db.begin_write().map_err(|e| e.to_string())?;
    {
        let mut sys = txn.open_table(SYS).map_err(|e| e.to_string())?;
        let ver_bytes = SCHEMA_VERSION.to_le_bytes();
        if sys.get("version").map_err(|e| e.to_string())?.is_none() {
            sys.insert("version", ver_bytes.as_slice())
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
                    ip_count: 0,
                    domain_count: 0,
                    ip_limit: false,
                    domain_limit: false,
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
                .and_then(|g| ProcMeta::decode(g.value()))
                .unwrap_or(ProcMeta {
                    ip_count: 0,
                    domain_count: 0,
                    ip_limit: false,
                    domain_limit: false,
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
                idx_count
                    .remove(old_c_idx.as_slice())
                    .map_err(|e| e.to_string())?;
                idx_recent
                    .remove(old_r_idx.as_slice())
                    .map_err(|e| e.to_string())?;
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
                    proc_meta
                        .insert(proc_id, meta.encode().as_slice())
                        .map_err(|e| e.to_string())?;
                    continue;
                }
                *count_slot += 1;
                proc_meta
                    .insert(proc_id, meta.encode().as_slice())
                    .map_err(|e| e.to_string())?;
                (count_delta, last_seen)
            };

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

pub fn query(
    db: &Database,
    process_key: &str,
    kind: u8,
    sort: &str,
    filter: &str,
    offset: usize,
    limit: usize,
    windows_case_insensitive: bool,
) -> Result<EndpointPage, String> {
    let txn = db.begin_read().map_err(|e| e.to_string())?;
    let sys = txn.open_table(SYS).map_err(|e| e.to_string())?;
    let epoch = sys
        .get("epoch")
        .map_err(|e| e.to_string())?
        .and_then(|g| g.value().try_into().ok().map(u64::from_le_bytes))
        .unwrap_or(1);
    let proc_by_key = txn.open_table(PROC_BY_KEY).map_err(|e| e.to_string())?;
    let norm_key = normalize_process_key(process_key, windows_case_insensitive);
    let Some(proc_id) = proc_by_key
        .get(norm_key.as_str())
        .map_err(|e| e.to_string())?
        .map(|g| g.value())
    else {
        return Ok(EndpointPage {
            epoch,
            total: 0,
            limit_reached: false,
            items: Vec::new(),
        });
    };
    let proc_meta = txn.open_table(PROC_META).map_err(|e| e.to_string())?;
    let limit_reached = proc_meta
        .get(proc_id)
        .map_err(|e| e.to_string())?
        .and_then(|g| ProcMeta::decode(g.value()))
        .is_some_and(|m| {
            if kind == KIND_IP {
                m.ip_limit
            } else {
                m.domain_limit
            }
        });
    let entries = txn.open_table(ENTRIES).map_err(|e| e.to_string())?;
    let (start, end) = bucket_bounds(proc_id, kind);
    let trimmed_filter = filter.trim();
    let filter_ascii = trimmed_filter.is_ascii();
    let lower_filter = if filter_ascii {
        trimmed_filter.to_ascii_lowercase()
    } else {
        trimmed_filter.to_lowercase()
    };
    let matches_filter = |val: &str| -> bool {
        if lower_filter.is_empty() {
            return true;
        }
        if filter_ascii && val.is_ascii() {
            val.to_ascii_lowercase().contains(&lower_filter)
        } else {
            val.to_lowercase().contains(&lower_filter)
        }
    };
    let total: usize;
    let mut items = Vec::new();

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
            let mut matched_count = 0usize;
            let end_idx = offset.saturating_add(limit);
            let mut page_vals = Vec::with_capacity(limit.min(256));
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
                if matched_count >= offset && matched_count < end_idx {
                    page_vals.push(val.to_string());
                }
                matched_count += 1;
            }
            total = matched_count;
            for val in page_vals {
                let ekey = entry_key(proc_id, kind, &val);
                if let Some((count, last_seen)) = entries
                    .get(ekey.as_slice())
                    .map_err(|e| e.to_string())?
                    .and_then(|g| decode_entry_val(g.value()))
                {
                    items.push(EndpointRecord {
                        value: val,
                        count,
                        last_seen_millis: last_seen,
                    });
                }
            }
        }
        "nameDesc" => {
            let iter = entries
                .range(start.as_slice()..end.as_slice())
                .map_err(|e| e.to_string())?;
            let mut matched_count = 0usize;
            let end_idx = offset.saturating_add(limit);
            for item in iter.rev() {
                let (k, v) = item.map_err(|e| e.to_string())?;
                let raw_key = k.value();
                if raw_key.len() <= 9 {
                    continue;
                }
                let val = std::str::from_utf8(&raw_key[9..]).unwrap_or("");
                if !matches_filter(val) {
                    continue;
                }
                if matched_count >= offset && matched_count < end_idx {
                    if let Some((count, last_seen)) = decode_entry_val(v.value()) {
                        items.push(EndpointRecord {
                            value: val.to_string(),
                            count,
                            last_seen_millis: last_seen,
                        });
                    }
                }
                matched_count += 1;
            }
            total = matched_count;
        }
        _ => {
            let iter = entries
                .range(start.as_slice()..end.as_slice())
                .map_err(|e| e.to_string())?;
            let mut matched_count = 0usize;
            let end_idx = offset.saturating_add(limit);
            for item in iter {
                let (k, v) = item.map_err(|e| e.to_string())?;
                let raw_key = k.value();
                if raw_key.len() <= 9 {
                    continue;
                }
                let val = std::str::from_utf8(&raw_key[9..]).unwrap_or("");
                if !matches_filter(val) {
                    continue;
                }
                if matched_count >= offset && matched_count < end_idx {
                    if let Some((count, last_seen)) = decode_entry_val(v.value()) {
                        items.push(EndpointRecord {
                            value: val.to_string(),
                            count,
                            last_seen_millis: last_seen,
                        });
                    }
                }
                matched_count += 1;
            }
            total = matched_count;
        }
    }

    Ok(EndpointPage {
        epoch,
        total,
        limit_reached,
        items,
    })
}

pub fn reset_all(db: &Database) -> Result<u64, String> {
    let txn = db.begin_write().map_err(|e| e.to_string())?;
    let next_epoch;
    {
        let mut sys = txn.open_table(SYS).map_err(|e| e.to_string())?;
        let epoch = sys
            .get("epoch")
            .map_err(|e| e.to_string())?
            .and_then(|g| g.value().try_into().ok().map(u64::from_le_bytes))
            .unwrap_or(1);
        next_epoch = epoch.saturating_add(1);
        sys.insert("epoch", next_epoch.to_le_bytes().as_slice())
            .map_err(|e| e.to_string())?;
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

    #[test]
    fn ingests_sorts_bidirectionally_filters_and_resets() {
        let dir = std::env::temp_dir().join(format!("flclash_ep_test_{}", std::process::id()));
        let path = dir.join("stats.redb");
        let _ = std::fs::remove_dir_all(&dir);
        let db = open_db_file(&path).unwrap();

        let applied = ingest(
            &db,
            &[
                EndpointDelta {
                    process_key: "Chrome.exe".into(),
                    kind: KIND_DOMAIN,
                    value: "a.example".into(),
                    count_delta: 2,
                    last_seen_millis: 100,
                },
                EndpointDelta {
                    process_key: "chrome.exe".into(),
                    kind: KIND_DOMAIN,
                    value: "b.example".into(),
                    count_delta: 5,
                    last_seen_millis: 200,
                },
                EndpointDelta {
                    process_key: "chrome.exe".into(),
                    kind: KIND_DOMAIN,
                    value: "a.example".into(),
                    count_delta: 1,
                    last_seen_millis: 300,
                },
            ],
            true,
        )
        .unwrap();
        assert_eq!(applied, 2);

        let desc = query(&db, "CHROME.EXE", KIND_DOMAIN, "countDesc", "", 0, 10, true).unwrap();
        assert_eq!(desc.total, 2);
        assert_eq!(desc.items[0].value, "b.example");
        assert_eq!(desc.items[0].count, 5);
        assert_eq!(desc.items[1].value, "a.example");
        assert_eq!(desc.items[1].count, 3);

        let recent = query(
            &db,
            "chrome.exe",
            KIND_DOMAIN,
            "recentDesc",
            "",
            0,
            10,
            true,
        )
        .unwrap();
        assert_eq!(recent.items[0].value, "a.example");

        let paged = query(&db, "chrome.exe", KIND_DOMAIN, "countDesc", "", 1, 1, true).unwrap();
        assert_eq!(paged.total, 2);
        assert_eq!(paged.items.len(), 1);
        assert_eq!(paged.items[0].value, "a.example");

        let filtered = query(&db, "chrome.exe", KIND_DOMAIN, "nameAsc", "b.", 0, 10, true).unwrap();
        assert_eq!(filtered.total, 1);

        let epoch = reset_all(&db).unwrap();
        assert_eq!(epoch, 2);
        let after = query(&db, "chrome.exe", KIND_DOMAIN, "countDesc", "", 0, 10, true).unwrap();
        assert_eq!(after.total, 0);

        drop(db);
        let _ = std::fs::remove_dir_all(&dir);
    }
}
