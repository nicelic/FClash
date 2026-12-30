use redb::{Database, ReadableTable, ReadableTableMetadata, TableDefinition};
use serde::{Deserialize, Serialize};
use std::collections::HashMap;

const MAX_TRAFFIC_ENTRIES: usize = 65_535;
const MILLIS_PER_DAY: i64 = 86_400_000;

const TRAFFIC_SYS: TableDefinition<&str, &[u8]> = TableDefinition::new("tr_sys");
const TRAFFIC_TOTALS: TableDefinition<&str, &[u8]> = TableDefinition::new("tr_totals");

#[derive(Debug, Clone, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct TrafficDelta {
    pub process_key: String,
    #[serde(default)]
    pub direct_up: u64,
    #[serde(default)]
    pub direct_down: u64,
    #[serde(default)]
    pub proxy_up: u64,
    #[serde(default)]
    pub proxy_down: u64,
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct TrafficRow {
    pub process_key: String,
    pub direct_up: u64,
    pub direct_down: u64,
    pub proxy_up: u64,
    pub proxy_down: u64,
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct TrafficSnapshot {
    pub cycle_start_millis: i64,
    pub reset_days: i32,
    pub rows: Vec<TrafficRow>,
}

#[derive(Deserialize)]
struct LegacyTrafficDisk {
    #[serde(default)]
    s: i64,
    #[serde(default)]
    r: i32,
    #[serde(default)]
    d: HashMap<String, [u64; 4]>,
}

pub fn open_or_init(db: &Database) -> Result<(), String> {
    let txn = db.begin_write().map_err(|e| e.to_string())?;
    {
        let _ = txn.open_table(TRAFFIC_SYS).map_err(|e| e.to_string())?;
        let _ = txn.open_table(TRAFFIC_TOTALS).map_err(|e| e.to_string())?;
    }
    txn.commit().map_err(|e| e.to_string())
}

fn encode_counters(v: [u64; 4]) -> [u8; 32] {
    let mut out = [0u8; 32];
    for (i, num) in v.iter().enumerate() {
        out[i * 8..(i + 1) * 8].copy_from_slice(&num.to_le_bytes());
    }
    out
}

fn decode_counters(bytes: &[u8]) -> Option<[u64; 4]> {
    if bytes.len() < 32 {
        return None;
    }
    Some([
        u64::from_le_bytes(bytes[0..8].try_into().ok()?),
        u64::from_le_bytes(bytes[8..16].try_into().ok()?),
        u64::from_le_bytes(bytes[16..24].try_into().ok()?),
        u64::from_le_bytes(bytes[24..32].try_into().ok()?),
    ])
}

fn decode_i64(bytes: &[u8]) -> i64 {
    bytes.try_into().ok().map(i64::from_le_bytes).unwrap_or(0)
}

fn decode_i32(bytes: &[u8]) -> i32 {
    bytes.try_into().ok().map(i32::from_le_bytes).unwrap_or(0)
}

pub fn ingest(
    db: &Database,
    deltas: &[TrafficDelta],
    now_millis: i64,
    windows_case_insensitive: bool,
) -> Result<usize, String> {
    if deltas.is_empty() {
        return Ok(0);
    }
    let txn = db.begin_write().map_err(|e| e.to_string())?;
    let mut applied = 0usize;
    {
        let mut sys = txn.open_table(TRAFFIC_SYS).map_err(|e| e.to_string())?;
        let mut totals = txn.open_table(TRAFFIC_TOTALS).map_err(|e| e.to_string())?;
        let cycle_start = sys
            .get("cycle_start")
            .ok()
            .flatten()
            .map_or(0, |g| decode_i64(g.value()));
        let reset_days = sys
            .get("reset_days")
            .ok()
            .flatten()
            .map_or(0, |g| decode_i32(g.value()));
        if reset_days > 0
            && cycle_start > 0
            && now_millis.saturating_sub(cycle_start) >= i64::from(reset_days) * MILLIS_PER_DAY
        {
            let keys: Vec<String> = totals
                .iter()
                .map_err(|e| e.to_string())?
                .filter_map(|r| r.ok().map(|(k, _)| k.value().to_string()))
                .collect();
            for key in keys {
                let _ = totals.remove(key.as_str());
            }
            sys.insert("cycle_start", now_millis.to_le_bytes().as_slice())
                .map_err(|e| e.to_string())?;
        } else if cycle_start == 0 {
            sys.insert("cycle_start", now_millis.to_le_bytes().as_slice())
                .map_err(|e| e.to_string())?;
        }

        for delta in deltas {
            let trimmed = delta.process_key.trim();
            if trimmed.is_empty() {
                continue;
            }
            let key = if windows_case_insensitive {
                trimmed.to_lowercase()
            } else {
                trimmed.to_string()
            };
            let current = totals
                .get(key.as_str())
                .map_err(|e| e.to_string())?
                .and_then(|g| decode_counters(g.value()));
            if current.is_none()
                && totals.len().map_err(|e| e.to_string())? as usize >= MAX_TRAFFIC_ENTRIES
            {
                continue;
            }
            let mut vals = current.unwrap_or([0; 4]);
            vals[0] = vals[0].saturating_add(delta.direct_up);
            vals[1] = vals[1].saturating_add(delta.direct_down);
            vals[2] = vals[2].saturating_add(delta.proxy_up);
            vals[3] = vals[3].saturating_add(delta.proxy_down);
            let encoded = encode_counters(vals);
            totals
                .insert(key.as_str(), encoded.as_slice())
                .map_err(|e| e.to_string())?;
            applied += 1;
        }
    }
    txn.commit().map_err(|e| e.to_string())?;
    Ok(applied)
}

pub fn query(db: &Database) -> Result<TrafficSnapshot, String> {
    let txn = db.begin_read().map_err(|e| e.to_string())?;
    let sys = txn.open_table(TRAFFIC_SYS).map_err(|e| e.to_string())?;
    let totals = txn.open_table(TRAFFIC_TOTALS).map_err(|e| e.to_string())?;
    let cycle_start_millis = sys
        .get("cycle_start")
        .ok()
        .flatten()
        .map_or(0, |g| decode_i64(g.value()));
    let reset_days = sys
        .get("reset_days")
        .ok()
        .flatten()
        .map_or(0, |g| decode_i32(g.value()));
    let mut rows = Vec::new();
    for item in totals.iter().map_err(|e| e.to_string())? {
        let (k, v) = item.map_err(|e| e.to_string())?;
        if let Some(vals) = decode_counters(v.value()) {
            rows.push(TrafficRow {
                process_key: k.value().to_string(),
                direct_up: vals[0],
                direct_down: vals[1],
                proxy_up: vals[2],
                proxy_down: vals[3],
            });
        }
    }
    rows.sort_by(|a, b| {
        let total_a = a
            .direct_up
            .saturating_add(a.direct_down)
            .saturating_add(a.proxy_up)
            .saturating_add(a.proxy_down);
        let total_b = b
            .direct_up
            .saturating_add(b.direct_down)
            .saturating_add(b.proxy_up)
            .saturating_add(b.proxy_down);
        total_b
            .cmp(&total_a)
            .then_with(|| a.process_key.cmp(&b.process_key))
    });
    Ok(TrafficSnapshot {
        cycle_start_millis,
        reset_days,
        rows,
    })
}

pub fn reset(db: &Database, now_millis: i64) -> Result<(), String> {
    let txn = db.begin_write().map_err(|e| e.to_string())?;
    {
        let mut sys = txn.open_table(TRAFFIC_SYS).map_err(|e| e.to_string())?;
        sys.insert("cycle_start", now_millis.to_le_bytes().as_slice())
            .map_err(|e| e.to_string())?;
        drop(sys);
        let _ = txn.delete_table(TRAFFIC_TOTALS);
        let _ = txn.open_table(TRAFFIC_TOTALS).map_err(|e| e.to_string())?;
    }
    txn.commit().map_err(|e| e.to_string())
}

pub fn import_legacy_json(db: &Database, raw_json: &[u8]) -> Result<usize, String> {
    let legacy: LegacyTrafficDisk = serde_json::from_slice(raw_json).map_err(|e| e.to_string())?;
    let txn = db.begin_write().map_err(|e| e.to_string())?;
    let mut count = 0usize;
    {
        let mut sys = txn.open_table(TRAFFIC_SYS).map_err(|e| e.to_string())?;
        let mut totals = txn.open_table(TRAFFIC_TOTALS).map_err(|e| e.to_string())?;
        sys.insert("cycle_start", legacy.s.to_le_bytes().as_slice())
            .map_err(|e| e.to_string())?;
        sys.insert("reset_days", legacy.r.to_le_bytes().as_slice())
            .map_err(|e| e.to_string())?;
        for (key, vals) in legacy.d.into_iter().take(MAX_TRAFFIC_ENTRIES) {
            let encoded = encode_counters(vals);
            totals
                .insert(key.as_str(), encoded.as_slice())
                .map_err(|e| e.to_string())?;
            count += 1;
        }
    }
    txn.commit().map_err(|e| e.to_string())?;
    Ok(count)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::stats::endpoints::open_db_file;

    #[test]
    fn imports_aggregates_and_resets_traffic() {
        let dir = std::env::temp_dir().join(format!("flclash_tr_test_{}", std::process::id()));
        let path = dir.join("traffic.redb");
        let _ = std::fs::remove_dir_all(&dir);
        let db = open_db_file(&path).unwrap();
        open_or_init(&db).unwrap();

        let imported = import_legacy_json(
            &db,
            br#"{"v":1,"s":1000,"r":30,"d":{"curl":[10,20,30,40]}}"#,
        )
        .unwrap();
        assert_eq!(imported, 1);
        ingest(
            &db,
            &[TrafficDelta {
                process_key: "curl".into(),
                direct_up: 5,
                direct_down: 0,
                proxy_up: 0,
                proxy_down: 15,
            }],
            2000,
            false,
        )
        .unwrap();
        let snap = query(&db).unwrap();
        assert_eq!(snap.reset_days, 30);
        assert_eq!(snap.rows[0].direct_up, 15);
        assert_eq!(snap.rows[0].proxy_down, 55);

        reset(&db, 5000).unwrap();
        let cleared = query(&db).unwrap();
        assert!(cleared.rows.is_empty());
        assert_eq!(cleared.cycle_start_millis, 5000);

        drop(db);
        let _ = std::fs::remove_dir_all(&dir);
    }
}
