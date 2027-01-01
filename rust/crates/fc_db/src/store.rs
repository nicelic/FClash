use crate::schema::{apply_schema, SCHEMA_VERSION};
use crate::write_center::{
    rename_retrying, try_run_write_in, unique_sibling_temp_path, WriteDomain,
};
use fc_types::BackendError;
use rusqlite::{params, Connection, OpenFlags, OptionalExtension};
use serde::{Deserialize, Serialize};
use std::collections::BTreeMap;
use std::path::{Path, PathBuf};
use std::sync::{Mutex, RwLock};

const MAX_READER_POOL_SIZE: usize = 8;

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

pub struct AppDatabase {
    path: Option<PathBuf>,
    lifecycle: RwLock<bool>,
    writer: Mutex<Option<Connection>>,
    readers: Mutex<Vec<Connection>>,
}

fn open_reader(path: &Path) -> Result<Connection, BackendError> {
    let flags = OpenFlags::SQLITE_OPEN_READ_WRITE | OpenFlags::SQLITE_OPEN_NO_MUTEX;
    let conn = Connection::open_with_flags(path, flags)
        .map_err(|err| BackendError::new("db_open_error", err.to_string()))?;
    conn.execute_batch(
        "PRAGMA query_only = ON;\n\
         PRAGMA busy_timeout = 5000;",
    )
    .map_err(|err| BackendError::new("db_pragma_error", err.to_string()))?;
    Ok(conn)
}

impl AppDatabase {
    fn from_conn(conn: Connection, path: Option<PathBuf>) -> Self {
        Self {
            path,
            lifecycle: RwLock::new(false),
            writer: Mutex::new(Some(conn)),
            readers: Mutex::new(Vec::new()),
        }
    }

    pub fn open(path: &Path) -> Result<Self, BackendError> {
        try_run_write_in(WriteDomain::Sqlite, || {
            if let Some(parent) = path.parent() {
                if !parent.as_os_str().is_empty() {
                    std::fs::create_dir_all(parent)
                        .map_err(|err| BackendError::new("db_io_error", err.to_string()))?;
                }
            }
            let conn = Connection::open(path)
                .map_err(|err| BackendError::new("db_open_error", err.to_string()))?;
            apply_schema(&conn)?;
            Ok(Self::from_conn(conn, Some(path.to_path_buf())))
        })
    }

    pub fn open_in_memory() -> Result<Self, BackendError> {
        let conn = Connection::open_in_memory()
            .map_err(|err| BackendError::new("db_open_error", err.to_string()))?;
        apply_schema(&conn)?;
        Ok(Self::from_conn(conn, None))
    }

    /// Drains queued writes through the WriteCenter, then drops writer and
    /// pooled reader handles so Windows can delete the database file immediately.
    pub fn close(&self) -> Result<(), BackendError> {
        try_run_write_in(WriteDomain::Sqlite, || {
            let mut closed = self
                .lifecycle
                .write()
                .map_err(|_| BackendError::internal("database lifecycle poisoned"))?;
            *closed = true;
            if let Ok(mut writer) = self.writer.lock() {
                writer.take();
            }
            if let Ok(mut readers) = self.readers.lock() {
                readers.clear();
            }
            Ok(())
        })
    }

    pub fn schema_version(&self) -> i32 {
        SCHEMA_VERSION
    }

    pub fn with_read_conn<T, F>(&self, f: F) -> Result<T, BackendError>
    where
        F: FnOnce(&Connection) -> Result<T, rusqlite::Error>,
    {
        let closed = self
            .lifecycle
            .read()
            .map_err(|_| BackendError::internal("database lifecycle poisoned"))?;
        if *closed {
            return Err(BackendError::new("db_closed", "Database is closed"));
        }
        let Some(path) = self.path.as_deref() else {
            // Unnamed in-memory databases cannot be shared across connections.
            let guard = self
                .writer
                .lock()
                .map_err(|_| BackendError::internal("database mutex poisoned"))?;
            let conn = guard
                .as_ref()
                .ok_or_else(|| BackendError::new("db_closed", "Database is closed"))?;
            return f(conn).map_err(|err| BackendError::new("db_query_error", err.to_string()));
        };
        let pooled = {
            let mut pool = self
                .readers
                .lock()
                .map_err(|_| BackendError::internal("database reader pool poisoned"))?;
            pool.pop()
        };
        let conn = match pooled {
            Some(c) => c,
            None => open_reader(path)?,
        };
        let result = f(&conn).map_err(|err| BackendError::new("db_query_error", err.to_string()));
        if let Ok(mut pool) = self.readers.lock() {
            if pool.len() < MAX_READER_POOL_SIZE {
                pool.push(conn);
            }
        }
        result
    }

    pub fn with_conn<T, F>(&self, f: F) -> Result<T, BackendError>
    where
        F: FnOnce(&Connection) -> Result<T, rusqlite::Error>,
    {
        try_run_write_in(WriteDomain::Sqlite, || {
            let closed = self
                .lifecycle
                .read()
                .map_err(|_| BackendError::internal("database lifecycle poisoned"))?;
            if *closed {
                return Err(BackendError::new("db_closed", "Database is closed"));
            }
            let guard = self
                .writer
                .lock()
                .map_err(|_| BackendError::internal("database mutex poisoned"))?;
            let conn = guard
                .as_ref()
                .ok_or_else(|| BackendError::new("db_closed", "Database is closed"))?;
            f(conn).map_err(|err| BackendError::new("db_query_error", err.to_string()))
        })
    }

    pub fn with_conn_mut<T, F>(&self, f: F) -> Result<T, BackendError>
    where
        F: FnOnce(&mut Connection) -> Result<T, rusqlite::Error>,
    {
        try_run_write_in(WriteDomain::Sqlite, || {
            let closed = self
                .lifecycle
                .read()
                .map_err(|_| BackendError::internal("database lifecycle poisoned"))?;
            if *closed {
                return Err(BackendError::new("db_closed", "Database is closed"));
            }
            let mut guard = self
                .writer
                .lock()
                .map_err(|_| BackendError::internal("database mutex poisoned"))?;
            let conn = guard
                .as_mut()
                .ok_or_else(|| BackendError::new("db_closed", "Database is closed"))?;
            f(conn).map_err(|err| BackendError::new("db_query_error", err.to_string()))
        })
    }

    pub fn kv_get(&self, key: &str) -> Result<Option<String>, BackendError> {
        self.with_read_conn(|conn| {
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
        try_run_write_in(WriteDomain::Sqlite, || {
            if let Some(parent) = dest.parent() {
                if !parent.as_os_str().is_empty() {
                    std::fs::create_dir_all(parent)
                        .map_err(|err| BackendError::new("db_io_error", err.to_string()))?;
                }
            }
            let temp = unique_sibling_temp_path(dest, "vacuum.tmp");
            let temp_str = temp.to_str().ok_or_else(|| {
                BackendError::invalid_argument("backup snapshot path is not UTF-8")
            })?;
            let vacuum_res = self.with_conn(|conn| {
                conn.execute("VACUUM INTO ?1", params![temp_str])?;
                Ok(())
            });
            if let Err(err) = vacuum_res {
                let _ = std::fs::remove_file(&temp);
                return Err(err);
            }
            if let Ok(file) = std::fs::File::open(&temp) {
                let _ = file.sync_all();
            }
            if let Err(err) = rename_retrying(&temp, dest) {
                let _ = std::fs::remove_file(&temp);
                return Err(BackendError::new("db_io_error", err.to_string()));
            }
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
        self.with_read_conn(|conn| {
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
        self.with_read_conn(|conn| {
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
        self.with_read_conn(|conn| {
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

    #[test]
    fn allows_concurrent_wal_reads_with_serialized_writes_and_close() {
        let dir = crate::write_center::unique_temp_dir("db_rw_split");
        let path = dir.join("database.sqlite");
        let db = std::sync::Arc::new(AppDatabase::open(&path).unwrap());
        db.kv_set("seed", r#""ok""#, 1).unwrap();

        let mut handles = Vec::new();
        for i in 0..4 {
            let db = std::sync::Arc::clone(&db);
            handles.push(std::thread::spawn(move || {
                for j in 0..10 {
                    let key = format!("w_{i}_{j}");
                    db.kv_set(&key, &j.to_string(), j).unwrap();
                    assert_eq!(db.kv_get(&key).unwrap().as_deref(), Some(&*j.to_string()));
                }
            }));
        }
        for _ in 0..4 {
            let db = std::sync::Arc::clone(&db);
            handles.push(std::thread::spawn(move || {
                for _ in 0..20 {
                    assert_eq!(db.kv_get("seed").unwrap().as_deref(), Some(r#""ok""#));
                }
            }));
        }
        for handle in handles {
            handle.join().unwrap();
        }
        assert_eq!(db.kv_get_all().unwrap().len(), 41);
        db.close().unwrap();
        assert!(db.kv_get("seed").is_err());
        crate::write_center::delete_path(&dir, true).unwrap();
    }
}
