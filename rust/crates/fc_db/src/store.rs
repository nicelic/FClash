use crate::schema::{apply_schema, SCHEMA_VERSION};
use fc_types::BackendError;
use rusqlite::{params, Connection, OptionalExtension};
use serde::{Deserialize, Serialize};
use std::collections::BTreeMap;
use std::path::Path;
use std::sync::{Condvar, Mutex};

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct AutoUpdateRecord {
    pub entry_key: String,
    pub last_checked_at_sec: i64,
    pub next_retry_at_sec: i64,
    pub fail_count: i64,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct IconCacheRecord {
    pub url: String,
    pub last_accessed: i64,
}

#[derive(Default)]
struct DbQueue {
    next_ticket: u64,
    serving: u64,
}

struct TurnGuard<'a>(&'a AppDatabase);

impl Drop for TurnGuard<'_> {
    fn drop(&mut self) {
        if let Ok(mut queue) = self.0.queue.lock() {
            queue.serving = queue.serving.wrapping_add(1);
            self.0.cv.notify_all();
        }
    }
}

pub struct AppDatabase {
    conn: Mutex<Connection>,
    queue: Mutex<DbQueue>,
    cv: Condvar,
}

impl AppDatabase {
    fn from_conn(conn: Connection) -> Self {
        Self {
            conn: Mutex::new(conn),
            queue: Mutex::new(DbQueue::default()),
            cv: Condvar::new(),
        }
    }

    fn acquire_turn(&self) -> Result<TurnGuard<'_>, BackendError> {
        let mut queue = self
            .queue
            .lock()
            .map_err(|_| BackendError::internal("database queue poisoned"))?;
        let ticket = queue.next_ticket;
        queue.next_ticket = queue.next_ticket.wrapping_add(1);
        while queue.serving != ticket {
            queue = self
                .cv
                .wait(queue)
                .map_err(|_| BackendError::internal("database queue poisoned"))?;
        }
        Ok(TurnGuard(self))
    }

    pub fn open(path: &Path) -> Result<Self, BackendError> {
        if let Some(parent) = path.parent() {
            if !parent.as_os_str().is_empty() {
                std::fs::create_dir_all(parent)
                    .map_err(|err| BackendError::new("db_io_error", err.to_string()))?;
            }
        }
        let conn = Connection::open(path)
            .map_err(|err| BackendError::new("db_open_error", err.to_string()))?;
        apply_schema(&conn)?;
        Ok(Self::from_conn(conn))
    }

    pub fn open_in_memory() -> Result<Self, BackendError> {
        let conn = Connection::open_in_memory()
            .map_err(|err| BackendError::new("db_open_error", err.to_string()))?;
        apply_schema(&conn)?;
        Ok(Self::from_conn(conn))
    }

    pub fn schema_version(&self) -> i32 {
        SCHEMA_VERSION
    }

    pub fn with_conn<T, F>(&self, f: F) -> Result<T, BackendError>
    where
        F: FnOnce(&Connection) -> Result<T, rusqlite::Error>,
    {
        let _turn = self.acquire_turn()?;
        let guard = self
            .conn
            .lock()
            .map_err(|_| BackendError::internal("database mutex poisoned"))?;
        f(&guard).map_err(|err| BackendError::new("db_query_error", err.to_string()))
    }

    pub fn with_conn_mut<T, F>(&self, f: F) -> Result<T, BackendError>
    where
        F: FnOnce(&mut Connection) -> Result<T, rusqlite::Error>,
    {
        let _turn = self.acquire_turn()?;
        let mut guard = self
            .conn
            .lock()
            .map_err(|_| BackendError::internal("database mutex poisoned"))?;
        f(&mut guard).map_err(|err| BackendError::new("db_query_error", err.to_string()))
    }

    pub fn kv_get(&self, key: &str) -> Result<Option<String>, BackendError> {
        self.with_conn(|conn| {
            conn.query_row(
                "SELECT value_json FROM kv_settings WHERE key = ?1",
                params![key],
                |row| row.get(0),
            )
            .optional()
        })
    }

    pub fn kv_set(&self, key: &str, value_json: &str, now_ms: i64) -> Result<(), BackendError> {
        self.with_conn(|conn| {
            conn.execute(
                "INSERT INTO kv_settings (key, value_json, updated_at_ms)
                 VALUES (?1, ?2, ?3)
                 ON CONFLICT(key) DO UPDATE SET
                   value_json = excluded.value_json,
                   updated_at_ms = excluded.updated_at_ms",
                params![key, value_json, now_ms],
            )?;
            Ok(())
        })
    }

    pub fn kv_remove(&self, key: &str) -> Result<(), BackendError> {
        self.with_conn(|conn| {
            conn.execute("DELETE FROM kv_settings WHERE key = ?1", params![key])?;
            Ok(())
        })
    }

    pub fn kv_clear_prefix(&self, prefix: &str) -> Result<(), BackendError> {
        let pattern = format!("{prefix}%");
        self.with_conn(|conn| {
            conn.execute(
                "DELETE FROM kv_settings WHERE key LIKE ?1",
                params![pattern],
            )?;
            Ok(())
        })
    }

    pub fn vacuum_into(&self, dest: &Path) -> Result<(), BackendError> {
        if let Some(parent) = dest.parent() {
            if !parent.as_os_str().is_empty() {
                std::fs::create_dir_all(parent)
                    .map_err(|err| BackendError::new("db_io_error", err.to_string()))?;
            }
        }
        if dest.exists() {
            std::fs::remove_file(dest)
                .map_err(|err| BackendError::new("db_io_error", err.to_string()))?;
        }
        let dest_str = dest
            .to_str()
            .ok_or_else(|| BackendError::invalid_argument("backup snapshot path is not UTF-8"))?;
        self.with_conn(|conn| {
            conn.execute("VACUUM INTO ?1", params![dest_str])?;
            Ok(())
        })
    }

    pub fn clear_all_tables(&self) -> Result<(), BackendError> {
        self.with_conn_mut(|conn| {
            let tx = conn.transaction()?;
            for table in [
                "disabled_rules",
                "proxy_dialers",
                "proxy_chains",
                "protocol_param_overrides",
                "proxy_groups",
                "rules",
                "custom_proxies",
                "clash_providers",
                "icon_sets",
                "icon_records",
                "scripts",
                "profiles",
                "kv_settings",
                "auto_update_state",
                "seen_processes",
            ] {
                tx.execute(&format!("DELETE FROM {table}"), [])?;
            }
            tx.commit()?;
            Ok(())
        })
    }

    pub fn kv_get_all(&self) -> Result<BTreeMap<String, String>, BackendError> {
        self.with_conn(|conn| {
            let mut stmt =
                conn.prepare("SELECT key, value_json FROM kv_settings ORDER BY key ASC")?;
            let rows = stmt.query_map([], |row| {
                Ok((row.get::<_, String>(0)?, row.get::<_, String>(1)?))
            })?;
            let mut out = BTreeMap::new();
            for row in rows {
                let (k, v) = row?;
                out.insert(k, v);
            }
            Ok(out)
        })
    }

    pub fn auto_update_get(
        &self,
        entry_key: &str,
    ) -> Result<Option<AutoUpdateRecord>, BackendError> {
        self.with_conn(|conn| {
            conn.query_row(
                "SELECT entry_key, last_checked_at_sec, next_retry_at_sec, fail_count
                 FROM auto_update_state WHERE entry_key = ?1",
                params![entry_key],
                |row| {
                    Ok(AutoUpdateRecord {
                        entry_key: row.get(0)?,
                        last_checked_at_sec: row.get(1)?,
                        next_retry_at_sec: row.get(2)?,
                        fail_count: row.get(3)?,
                    })
                },
            )
            .optional()
        })
    }

    pub fn auto_update_put(&self, rec: &AutoUpdateRecord) -> Result<(), BackendError> {
        self.with_conn(|conn| {
            conn.execute(
                "INSERT INTO auto_update_state
                 (entry_key, last_checked_at_sec, next_retry_at_sec, fail_count)
                 VALUES (?1, ?2, ?3, ?4)
                 ON CONFLICT(entry_key) DO UPDATE SET
                   last_checked_at_sec = excluded.last_checked_at_sec,
                   next_retry_at_sec = excluded.next_retry_at_sec,
                   fail_count = excluded.fail_count",
                params![
                    rec.entry_key,
                    rec.last_checked_at_sec,
                    rec.next_retry_at_sec,
                    rec.fail_count
                ],
            )?;
            Ok(())
        })
    }

    pub fn auto_update_remove(&self, entry_key: &str) -> Result<(), BackendError> {
        self.with_conn(|conn| {
            conn.execute(
                "DELETE FROM auto_update_state WHERE entry_key = ?1",
                params![entry_key],
            )?;
            Ok(())
        })
    }

    pub fn icon_record_get(&self, url: &str, now_ms: i64) -> Result<Option<i64>, BackendError> {
        self.with_conn_mut(|conn| {
            let tx = conn.transaction()?;
            let found: Option<i64> = tx
                .query_row(
                    "SELECT last_accessed FROM icon_records WHERE url = ?1",
                    params![url],
                    |r| r.get(0),
                )
                .optional()?;
            if found.is_some() {
                tx.execute(
                    "UPDATE icon_records SET last_accessed = ?1 WHERE url = ?2",
                    params![now_ms, url],
                )?;
            }
            tx.commit()?;
            Ok(found.map(|_| now_ms))
        })
    }

    pub fn icon_record_delete(&self, url: &str) -> Result<(), BackendError> {
        self.with_conn(|conn| {
            conn.execute("DELETE FROM icon_records WHERE url = ?1", params![url])?;
            Ok(())
        })
    }

    pub fn icon_record_query(&self, query: &str) -> Result<Vec<IconCacheRecord>, BackendError> {
        let pattern = format!("%{query}%");
        self.with_conn(|conn| {
            let mut stmt = conn.prepare(
                "SELECT url, last_accessed FROM icon_records
                 WHERE url LIKE ?1 ORDER BY last_accessed DESC",
            )?;
            let rows = stmt
                .query_map(params![pattern], |r| {
                    Ok(IconCacheRecord {
                        url: r.get(0)?,
                        last_accessed: r.get(1)?,
                    })
                })?
                .collect();
            rows
        })
    }

    pub fn icon_record_put(
        &self,
        url: &str,
        now_ms: i64,
        max_capacity: i64,
    ) -> Result<(), BackendError> {
        self.with_conn(|conn| {
            conn.execute(
                "INSERT INTO icon_records (url, last_accessed) VALUES (?1, ?2)
                 ON CONFLICT(url) DO UPDATE SET last_accessed = excluded.last_accessed",
                params![url, now_ms],
            )?;
            let count: i64 =
                conn.query_row("SELECT COUNT(*) FROM icon_records", [], |r| r.get(0))?;
            if count > max_capacity {
                conn.execute(
                    "DELETE FROM icon_records WHERE url IN (
                       SELECT url FROM icon_records ORDER BY last_accessed ASC LIMIT ?1
                     )",
                    params![count - max_capacity],
                )?;
            }
            Ok(())
        })
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn initializes_fresh_v1_schema_and_kv_roundtrip() {
        let db = AppDatabase::open_in_memory().unwrap();
        assert_eq!(db.schema_version(), 1);
        assert_eq!(db.kv_get("theme").unwrap(), None);
        db.kv_set("theme", r#""dark""#, 1000).unwrap();
        assert_eq!(db.kv_get("theme").unwrap().as_deref(), Some(r#""dark""#));
        let all = db.kv_get_all().unwrap();
        assert_eq!(all.len(), 1);
        db.kv_remove("theme").unwrap();
        assert!(db.kv_get_all().unwrap().is_empty());

        let rec = AutoUpdateRecord {
            entry_key: "profile_1".to_string(),
            last_checked_at_sec: 100,
            next_retry_at_sec: 200,
            fail_count: 1,
        };
        db.auto_update_put(&rec).unwrap();
        assert_eq!(db.auto_update_get("profile_1").unwrap(), Some(rec));
        db.auto_update_remove("profile_1").unwrap();
        assert_eq!(db.auto_update_get("profile_1").unwrap(), None);
    }

    #[test]
    fn enforces_icon_record_lru_capacity() {
        let db = AppDatabase::open_in_memory().unwrap();
        db.icon_record_put("a", 1, 2).unwrap();
        db.icon_record_put("b", 2, 2).unwrap();
        db.icon_record_put("c", 3, 2).unwrap();
        let remaining: i64 = db
            .with_conn(|c| c.query_row("SELECT COUNT(*) FROM icon_records", [], |r| r.get(0)))
            .unwrap();
        assert_eq!(remaining, 2);
    }

    #[test]
    fn serializes_concurrent_access_in_fifo_order() {
        let db = std::sync::Arc::new(AppDatabase::open_in_memory().unwrap());
        let mut handles = Vec::new();
        for i in 0..8 {
            let db = std::sync::Arc::clone(&db);
            handles.push(std::thread::spawn(move || {
                db.kv_set(&format!("k{i}"), &i.to_string(), i).unwrap();
                db.kv_get(&format!("k{i}")).unwrap()
            }));
        }
        for (i, handle) in handles.into_iter().enumerate() {
            assert_eq!(handle.join().unwrap().as_deref(), Some(&*i.to_string()));
        }
        assert_eq!(db.kv_get_all().unwrap().len(), 8);
    }
}
