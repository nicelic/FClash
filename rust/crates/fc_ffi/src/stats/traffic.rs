use redb::{Database, ReadableTable, ReadableTableMetadata, TableDefinition};
use serde::{Deserialize, Serialize};
use std::collections::HashMap;

const MAX_TRAFFIC_ENTRIES: usize = 65_535;
const MAX_RESET_DAYS: i32 = 3_650;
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
pub struct TrafficItem {
    pub key: String,
    pub direct_up: u64,
    pub direct_down: u64,
    pub proxy_up: u64,
    pub proxy_down: u64,
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct TrafficSnapshot {
    pub rev: u64,
    #[serde(skip_serializing_if = "std::ops::Not::not")]
    pub unchanged: bool,
    pub reset_days: i32,
    pub cycle_start_millis: i64,
    #[serde(skip_serializing_if = "Vec::is_empty")]
    pub items: Vec<TrafficItem>,
}

pub fn empty_snapshot() -> TrafficSnapshot {
    TrafficSnapshot {
        rev: 0,
        unchanged: false,
        reset_days: 0,
        cycle_start_millis: 0,
        items: Vec::new(),
    }
}

pub fn open_or_init(db: &Database) -> Result<(), String> {
    let txn = db.begin_write().map_err(|e| e.to_string())?;
    {
        let mut sys = txn.open_table(TRAFFIC_SYS).map_err(|e| e.to_string())?;
        if sys.get("rev").map_err(|e| e.to_string())?.is_none() {
            sys.insert("rev", 1u64.to_le_bytes().as_slice())
                .map_err(|e| e.to_string())?;
        }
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

fn decode_u64(bytes: &[u8], default: u64) -> u64 {
    bytes
        .try_into()
        .ok()
        .map(u64::from_le_bytes)
        .unwrap_or(default)
}

fn decode_i64(bytes: &[u8]) -> i64 {
    bytes.try_into().ok().map(i64::from_le_bytes).unwrap_or(0)
}

fn decode_i32(bytes: &[u8]) -> i32 {
    bytes.try_into().ok().map(i32::from_le_bytes).unwrap_or(0)
}

fn clear_totals_table(totals: &mut redb::Table<&str, &[u8]>) -> Result<(), String> {
    let keys: Vec<String> = totals
        .iter()
        .map_err(|e| e.to_string())?
        .filter_map(|r| r.ok().map(|(k, _)| k.value().to_string()))
        .collect();
    for key in keys {
        let _ = totals.remove(key.as_str());
    }
    Ok(())
}

fn maybe_roll_cycle(
    sys: &mut redb::Table<&str, &[u8]>,
    totals: &mut redb::Table<&str, &[u8]>,
    reset_days: i32,
    cycle_start: i64,
    now_millis: i64,
) -> Result<bool, String> {
    if reset_days > 0
        && cycle_start > 0
        && now_millis.saturating_sub(cycle_start) >= i64::from(reset_days) * MILLIS_PER_DAY
    {
        clear_totals_table(totals)?;
        sys.insert("cycle_start", now_millis.to_le_bytes().as_slice())
            .map_err(|e| e.to_string())?;
        return Ok(true);
    }
    if cycle_start == 0 {
        sys.insert("cycle_start", now_millis.to_le_bytes().as_slice())
            .map_err(|e| e.to_string())?;
        return Ok(true);
    }
    Ok(false)
}

fn bump_rev(sys: &mut redb::Table<&str, &[u8]>) -> Result<u64, String> {
    let cur = sys
        .get("rev")
        .ok()
        .flatten()
        .map_or(1, |g| decode_u64(g.value(), 1));
    let next = cur.saturating_add(1).max(1);
    sys.insert("rev", next.to_le_bytes().as_slice())
        .map_err(|e| e.to_string())?;
    Ok(next)
}

pub fn ingest_in_txn(
    txn: &redb::WriteTransaction,
    deltas: &[TrafficDelta],
    now_millis: i64,
    windows_case_insensitive: bool,
) -> Result<usize, String> {
    if deltas.is_empty() {
        return Ok(0);
    }
    let mut applied = 0usize;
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
    let mut changed = maybe_roll_cycle(&mut sys, &mut totals, reset_days, cycle_start, now_millis)?;
    let mut total_count = totals.len().map_err(|e| e.to_string())? as usize;
    if changed && reset_days > 0 && cycle_start > 0 {
        total_count = 0;
    }

    for delta in deltas {
        if delta.direct_up == 0
            && delta.direct_down == 0
            && delta.proxy_up == 0
            && delta.proxy_down == 0
        {
            continue;
        }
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
        if current.is_none() && total_count >= MAX_TRAFFIC_ENTRIES {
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
        if current.is_none() {
            total_count += 1;
        }
        applied += 1;
        changed = true;
    }
    if changed {
        let _ = bump_rev(&mut sys)?;
    }
    Ok(applied)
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
    let applied = ingest_in_txn(&txn, deltas, now_millis, windows_case_insensitive)?;
    txn.commit().map_err(|e| e.to_string())?;
    Ok(applied)
}

pub fn query_since(db: &Database, since_rev: u64) -> Result<TrafficSnapshot, String> {
    let empty = HashMap::new();
    query_since_with_overlay(db, since_rev, 0, &empty)
}

pub fn query_since_with_overlay(
    db: &Database,
    since_rev: u64,
    overlay_rev: u64,
    overlay: &HashMap<String, [u64; 4]>,
) -> Result<TrafficSnapshot, String> {
    let txn = db.begin_read().map_err(|e| e.to_string())?;
    let sys = txn.open_table(TRAFFIC_SYS).map_err(|e| e.to_string())?;
    let db_rev = sys
        .get("rev")
        .ok()
        .flatten()
        .map_or(1, |g| decode_u64(g.value(), 1));
    let rev = if overlay.is_empty() {
        db_rev
    } else {
        let mut h = 14_695_981_039_346_656_037u64;
        for b in db_rev
            .to_le_bytes()
            .into_iter()
            .chain(overlay_rev.to_le_bytes())
        {
            h ^= u64::from(b);
            h = h.wrapping_mul(1_099_511_628_211);
        }
        h.max(1)
    };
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
    if since_rev != 0 && since_rev == rev {
        return Ok(TrafficSnapshot {
            rev,
            unchanged: true,
            reset_days,
            cycle_start_millis,
            items: Vec::new(),
        });
    }
    let totals = txn.open_table(TRAFFIC_TOTALS).map_err(|e| e.to_string())?;
    let mut items = Vec::new();
    let mut seen = if overlay.is_empty() {
        None
    } else {
        Some(std::collections::HashSet::with_capacity(overlay.len()))
    };
    for item in totals.iter().map_err(|e| e.to_string())? {
        let (k, v) = item.map_err(|e| e.to_string())?;
        let key_str = k.value();
        if let Some(mut vals) = decode_counters(v.value()) {
            if let Some(extra) = overlay.get(key_str) {
                vals[0] = vals[0].saturating_add(extra[0]);
                vals[1] = vals[1].saturating_add(extra[1]);
                vals[2] = vals[2].saturating_add(extra[2]);
                vals[3] = vals[3].saturating_add(extra[3]);
                if let Some(set) = seen.as_mut() {
                    set.insert(key_str.to_string());
                }
            }
            items.push(TrafficItem {
                key: key_str.to_string(),
                direct_up: vals[0],
                direct_down: vals[1],
                proxy_up: vals[2],
                proxy_down: vals[3],
            });
        }
    }
    if let Some(set) = seen {
        for (key, vals) in overlay {
            if !set.contains(key) && items.len() < MAX_TRAFFIC_ENTRIES {
                items.push(TrafficItem {
                    key: key.clone(),
                    direct_up: vals[0],
                    direct_down: vals[1],
                    proxy_up: vals[2],
                    proxy_down: vals[3],
                });
            }
        }
    }
    items.sort_by(|a, b| {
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
        total_b.cmp(&total_a).then_with(|| a.key.cmp(&b.key))
    });
    Ok(TrafficSnapshot {
        rev,
        unchanged: false,
        reset_days,
        cycle_start_millis,
        items,
    })
}

pub fn set_reset_days(
    db: &Database,
    reset_days: i32,
    now_millis: i64,
) -> Result<TrafficSnapshot, String> {
    let clamped = reset_days.clamp(0, MAX_RESET_DAYS);
    let txn = db.begin_write().map_err(|e| e.to_string())?;
    {
        let mut sys = txn.open_table(TRAFFIC_SYS).map_err(|e| e.to_string())?;
        let mut totals = txn.open_table(TRAFFIC_TOTALS).map_err(|e| e.to_string())?;
        sys.insert("reset_days", clamped.to_le_bytes().as_slice())
            .map_err(|e| e.to_string())?;
        let cycle_start = sys
            .get("cycle_start")
            .ok()
            .flatten()
            .map_or(0, |g| decode_i64(g.value()));
        let _ = maybe_roll_cycle(&mut sys, &mut totals, clamped, cycle_start, now_millis)?;
        let _ = bump_rev(&mut sys)?;
    }
    txn.commit().map_err(|e| e.to_string())?;
    query_since(db, 0)
}

pub fn reset(db: &Database, now_millis: i64) -> Result<TrafficSnapshot, String> {
    let txn = db.begin_write().map_err(|e| e.to_string())?;
    {
        let mut sys = txn.open_table(TRAFFIC_SYS).map_err(|e| e.to_string())?;
        sys.insert("cycle_start", now_millis.to_le_bytes().as_slice())
            .map_err(|e| e.to_string())?;
        let _ = bump_rev(&mut sys)?;
        drop(sys);
        let _ = txn.delete_table(TRAFFIC_TOTALS);
        let _ = txn.open_table(TRAFFIC_TOTALS).map_err(|e| e.to_string())?;
    }
    txn.commit().map_err(|e| e.to_string())?;
    query_since(db, 0)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::stats::endpoints::open_db_file;

    #[test]
    fn aggregates_configures_since_rev_and_resets_traffic() {
        let dir = fc_db::write_center::unique_temp_dir("tr_test");
        let path = dir.join("traffic.redb");
        let _ = std::fs::remove_dir_all(&dir);
        let db = open_db_file(&path).unwrap();
        open_or_init(&db).unwrap();

        let snap0 = query_since(&db, 0).unwrap();
        assert_eq!(snap0.rev, 1);
        assert!(query_since(&db, snap0.rev).unwrap().unchanged);

        ingest(
            &db,
            &[TrafficDelta {
                process_key: "curl".into(),
                direct_up: 15,
                direct_down: 20,
                proxy_up: 30,
                proxy_down: 55,
            }],
            2000,
            false,
        )
        .unwrap();
        let snap = query_since(&db, 0).unwrap();
        assert!(snap.rev > snap0.rev);
        assert_eq!(snap.items[0].direct_up, 15);
        assert_eq!(snap.items[0].proxy_down, 55);

        let configured = set_reset_days(&db, 30, 3000).unwrap();
        assert_eq!(configured.reset_days, 30);
        assert_eq!(configured.items.len(), 1);

        let expired = set_reset_days(&db, 1, 2000 + MILLIS_PER_DAY + 1).unwrap();
        assert!(expired.items.is_empty());

        let cleared = reset(&db, 5000).unwrap();
        assert!(cleared.items.is_empty());
        assert_eq!(cleared.cycle_start_millis, 5000);

        drop(db);
        let _ = std::fs::remove_dir_all(&dir);
    }
}
