use crate::dao::DatabaseSnapshot;
use crate::schema::{read_sqlite_user_version, SCHEMA_VERSION};
use crate::store::AppDatabase;
use crate::write_center::{
    rename_retrying, try_run_write_in, unique_sibling_temp_path, WriteDomain,
};
use fc_types::BackendError;
use serde::{Deserialize, Serialize};
use std::fs::{self, File};
use std::io::{self, Read, Write};
use std::path::{Component, Path, PathBuf};
use zip::write::SimpleFileOptions;
use zip::{CompressionMethod, ZipArchive, ZipWriter};

const MAX_BACKUP_TOTAL_BYTES: u64 = 512 * 1024 * 1024;
const MAX_BACKUP_ENTRIES: usize = 16_384;
const CONFIG_JSON_NAME: &str = "config.json";
const BACKUP_DATABASE_NAME: &str = "database.sqlite";

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct BackupArchiveEntry {
    pub source_path: String,
    pub archive_name: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct BackupRestorePayload {
    pub config: serde_json::Value,
    pub snapshot: Option<DatabaseSnapshot>,
}

struct RemoveOnDrop(PathBuf);

impl Drop for RemoveOnDrop {
    fn drop(&mut self) {
        let _ = fs::remove_file(&self.0);
    }
}

pub fn write_backup_zip(
    db: &AppDatabase,
    archive_path: &Path,
    config_json: &str,
    home_dir: &Path,
    entries: &[String],
) -> Result<(), BackendError> {
    let snapshot_path = unique_sibling_temp_path(archive_path, "sqlite.tmp");
    let _snapshot_cleanup = RemoveOnDrop(snapshot_path.clone());
    // Snapshot under WriteDomain::Sqlite first, then release it before zipping.
    db.vacuum_into(&snapshot_path)?;

    try_run_write_in(WriteDomain::Backup, || {
        if let Some(parent) = archive_path.parent() {
            if !parent.as_os_str().is_empty() {
                fs::create_dir_all(parent)
                    .map_err(|err| BackendError::new("backup_io_error", err.to_string()))?;
            }
        }
        let zip_tmp_path = unique_sibling_temp_path(archive_path, "zip.tmp");
        let write_res = write_zip_file(
            &zip_tmp_path,
            config_json,
            &snapshot_path,
            home_dir,
            entries,
        )
        .and_then(|()| rename_retrying(&zip_tmp_path, archive_path));
        if write_res.is_err() {
            let _ = fs::remove_file(&zip_tmp_path);
        }
        write_res.map_err(|err| BackendError::new("backup_io_error", err.to_string()))
    })
}

fn write_zip_file(
    archive_path: &Path,
    config_json: &str,
    snapshot_path: &Path,
    home_dir: &Path,
    entries: &[String],
) -> io::Result<()> {
    let file = File::create(archive_path)?;
    let mut writer = ZipWriter::new(file);
    let options = SimpleFileOptions::default().compression_method(CompressionMethod::Deflated);

    writer
        .start_file(CONFIG_JSON_NAME, options)
        .map_err(io::Error::other)?;
    writer.write_all(config_json.as_bytes())?;

    if snapshot_path.is_file() {
        writer
            .start_file(BACKUP_DATABASE_NAME, options)
            .map_err(io::Error::other)?;
        let mut src = File::open(snapshot_path)?;
        io::copy(&mut src, &mut writer)?;
    }

    for entry in entries {
        let Some(source) = resolve_entry_path(home_dir, entry) else {
            continue;
        };
        if !source.is_file() {
            continue;
        }
        writer
            .start_file(entry.replace('\\', "/"), options)
            .map_err(io::Error::other)?;
        let mut src = File::open(source)?;
        io::copy(&mut src, &mut writer)?;
    }

    let finished = writer.finish().map_err(io::Error::other)?;
    finished.sync_all()?;
    Ok(())
}

pub fn read_backup_zip(
    archive_path: &Path,
    staging_dir: &Path,
) -> Result<BackupRestorePayload, BackendError> {
    extract_backup_zip(archive_path, staging_dir)?;
    let config_path = staging_dir.join(CONFIG_JSON_NAME);
    if !config_path.is_file() {
        return Err(BackendError::new("backup_invalid", "missing config.json"));
    }
    let config_raw = fs::read_to_string(&config_path)
        .map_err(|_| BackendError::new("backup_invalid", "failed to read config.json"))?;
    let config: serde_json::Value = serde_json::from_str(&config_raw)
        .map_err(|_| BackendError::new("backup_invalid", "invalid config.json"))?;
    if !config.is_object() {
        return Err(BackendError::new(
            "backup_invalid",
            "config.json root must be an object",
        ));
    }
    let version = match config.get("version") {
        None => SCHEMA_VERSION as i64,
        Some(serde_json::Value::Number(n)) => n
            .as_i64()
            .ok_or_else(|| BackendError::new("backup_invalid", "invalid config version"))?,
        Some(_) => {
            return Err(BackendError::new(
                "backup_invalid",
                "invalid config version",
            ))
        }
    };
    if version < 0 {
        return Err(BackendError::new(
            "backup_invalid",
            "invalid config version",
        ));
    }
    if version > i64::from(SCHEMA_VERSION) {
        return Err(BackendError::new(
            "backup_newer_version",
            format!("backup version {version} exceeds supported {SCHEMA_VERSION}"),
        ));
    }

    let db_path = staging_dir.join(BACKUP_DATABASE_NAME);
    if !db_path.is_file() {
        return Ok(BackupRestorePayload {
            config,
            snapshot: None,
        });
    }

    let mut header = [0u8; 64];
    {
        let mut f = File::open(&db_path)
            .map_err(|_| BackendError::new("backup_invalid", "failed to open database.sqlite"))?;
        f.read_exact(&mut header)
            .map_err(|_| BackendError::new("backup_invalid", "truncated database.sqlite"))?;
    }
    if &header[..16] != b"SQLite format 3\0" {
        return Err(BackendError::new(
            "backup_invalid",
            "database.sqlite has invalid SQLite header",
        ));
    }
    let schema_ver = read_sqlite_user_version(&header)
        .ok_or_else(|| BackendError::new("backup_invalid", "invalid sqlite header"))?;
    if schema_ver < 0 {
        return Err(BackendError::new(
            "backup_invalid",
            "invalid sqlite schema version",
        ));
    }
    if schema_ver > SCHEMA_VERSION {
        return Err(BackendError::new(
            "backup_newer_version",
            format!("database schema {schema_ver} exceeds supported {SCHEMA_VERSION}"),
        ));
    }

    let _ = fs::remove_file(staging_dir.join(format!("{BACKUP_DATABASE_NAME}-wal")));
    let _ = fs::remove_file(staging_dir.join(format!("{BACKUP_DATABASE_NAME}-shm")));
    let temp_db = AppDatabase::open(&db_path)?;
    let snapshot_res = temp_db.export_snapshot();
    let _ = temp_db.close();
    let snapshot = snapshot_res?;
    Ok(BackupRestorePayload {
        config,
        snapshot: Some(snapshot),
    })
}

fn has_windows_drive_prefix(name: &str) -> bool {
    let bytes = name.as_bytes();
    bytes.len() >= 2 && bytes[0].is_ascii_alphabetic() && bytes[1] == b':'
}

fn resolve_entry_path(root: &Path, raw_name: &str) -> Option<PathBuf> {
    if raw_name.contains('\0') {
        return None;
    }
    let replaced = raw_name.replace('\\', "/");
    if replaced.is_empty() || replaced.starts_with('/') || has_windows_drive_prefix(&replaced) {
        return None;
    }
    let mut clean = PathBuf::new();
    for component in Path::new(&replaced).components() {
        match component {
            Component::Normal(part) => clean.push(part),
            Component::CurDir => {}
            Component::ParentDir => {
                if !clean.pop() {
                    return None;
                }
            }
            Component::RootDir | Component::Prefix(_) => return None,
        }
    }
    if clean.as_os_str().is_empty() {
        return None;
    }
    Some(root.join(clean))
}

fn extract_backup_zip(archive_path: &Path, staging_dir: &Path) -> Result<(), BackendError> {
    try_run_write_in(WriteDomain::Backup, || {
        let file = File::open(archive_path)
            .map_err(|_| BackendError::new("backup_invalid", "cannot open backup archive"))?;
        let mut archive = ZipArchive::new(file)
            .map_err(|_| BackendError::new("backup_invalid", "invalid zip archive"))?;
        if archive.len() > MAX_BACKUP_ENTRIES {
            return Err(BackendError::new(
                "backup_invalid",
                "too many entries in archive",
            ));
        }
        fs::create_dir_all(staging_dir)
            .map_err(|err| BackendError::new("backup_io_error", err.to_string()))?;

        let mut total_bytes = 0u64;
        let mut extracted_files: Vec<PathBuf> = Vec::new();
        let res = (|| -> Result<(), BackendError> {
            for i in 0..archive.len() {
                let mut entry = archive
                    .by_index(i)
                    .map_err(|_| BackendError::new("backup_invalid", "corrupt zip entry"))?;
                if !entry.is_file() {
                    continue;
                }
                let Some(dest) = resolve_entry_path(staging_dir, entry.name()) else {
                    return Err(BackendError::new("backup_invalid", "unsafe zip entry path"));
                };
                if let Some(parent) = dest.parent() {
                    fs::create_dir_all(parent)
                        .map_err(|err| BackendError::new("backup_io_error", err.to_string()))?;
                }
                let remaining = MAX_BACKUP_TOTAL_BYTES.saturating_sub(total_bytes);
                let mut limited = (&mut entry).take(remaining.saturating_add(1));
                let mut out = File::create(&dest)
                    .map_err(|err| BackendError::new("backup_io_error", err.to_string()))?;
                extracted_files.push(dest.clone());
                let copied = io::copy(&mut limited, &mut out)
                    .map_err(|err| BackendError::new("backup_io_error", err.to_string()))?;
                out.sync_all()
                    .map_err(|err| BackendError::new("backup_io_error", err.to_string()))?;
                drop(out);
                total_bytes = total_bytes.saturating_add(copied);
                if total_bytes > MAX_BACKUP_TOTAL_BYTES {
                    return Err(BackendError::new(
                        "backup_invalid",
                        "backup exceeds maximum extracted size",
                    ));
                }
            }
            Ok(())
        })();
        if res.is_err() {
            for path in extracted_files {
                let _ = fs::remove_file(path);
            }
        }
        res
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::dao::ProfileRow;

    fn unique_temp_dir(label: &str) -> PathBuf {
        let dir = crate::write_center::unique_temp_dir(&format!("backup_{label}"));
        fs::create_dir_all(&dir).unwrap();
        dir
    }

    #[test]
    fn backup_and_restore_roundtrips_database_and_files() {
        let dir = unique_temp_dir("roundtrip");
        let home = dir.join("home");
        fs::create_dir_all(home.join("profiles")).unwrap();
        fs::write(home.join("profiles/1.yaml"), "proxies: []\n").unwrap();

        let db = AppDatabase::open_in_memory().unwrap();
        db.upsert_profile(&ProfileRow {
            id: 1,
            kind: "url".to_string(),
            label: "Main".to_string(),
            current_group_name: None,
            url: "https://example.com".to_string(),
            age_secret_key: None,
            last_update_date: None,
            extend_type: "standard".to_string(),
            script_id: None,
            match_target: None,
            proxy_fallback_group: None,
            auto_update_duration_millis: 3_600_000,
            subscription_info: None,
            auto_update: true,
            selected_map: "{}".to_string(),
            unfold_set: "[]".to_string(),
            order: Some(0),
            overrides: None,
            proxy_chain_defaults: None,
            group_members: None,
        })
        .unwrap();
        db.kv_set("theme", r#""dark""#, 123).unwrap();

        let zip_path = dir.join("backup.zip");
        write_backup_zip(
            &db,
            &zip_path,
            r#"{"version":1}"#,
            &home,
            &["profiles/1.yaml".to_string()],
        )
        .unwrap();

        let staging = dir.join("staging");
        let payload = read_backup_zip(&zip_path, &staging).unwrap();
        assert_eq!(payload.config["version"], 1);
        let snap = payload.snapshot.unwrap();
        assert_eq!(snap.profiles.len(), 1);
        assert_eq!(
            snap.kv_settings.get("theme").map(String::as_str),
            Some(r#""dark""#)
        );
        assert_eq!(
            fs::read_to_string(staging.join("profiles/1.yaml")).unwrap(),
            "proxies: []\n"
        );

        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn rejects_newer_config_version() {
        let dir = unique_temp_dir("newer");
        let db = AppDatabase::open_in_memory().unwrap();
        let zip_path = dir.join("future.zip");
        write_backup_zip(&db, &zip_path, r#"{"version":99}"#, &dir, &[]).unwrap();
        let err = read_backup_zip(&zip_path, &dir.join("staging")).unwrap_err();
        assert_eq!(err.code, "backup_newer_version");
        let _ = fs::remove_dir_all(&dir);
    }
}
