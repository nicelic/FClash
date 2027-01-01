use crate::ffi_common::FfiSlice;
use fc_db::write_center::{
    rename_retrying, try_run_write_in, unique_sibling_temp_path, WriteDomain,
};
use fc_types::BackendError;
use flate2::read::{GzDecoder, ZlibDecoder};
use std::fs::{self, File};
use std::io::{self, Read, Write};
use std::path::Path;
use zip::write::SimpleFileOptions;
use zip::{CompressionMethod, ZipWriter};

const MAX_DECOMPRESS_BYTES: u64 = 64 * 1024 * 1024;

pub fn decompress_unlabeled(bytes: &[u8], max_bytes: u64) -> Option<Vec<u8>> {
    if bytes.len() >= 2 && bytes[0] == 0x1f && bytes[1] == 0x8b {
        return decode_limited(GzDecoder::new(bytes), max_bytes);
    }
    if bytes.len() >= 2
        && bytes[0] == 0x78
        && (((u16::from(bytes[0]) << 8) | u16::from(bytes[1])) % 31 == 0)
    {
        return decode_limited(ZlibDecoder::new(bytes), max_bytes);
    }
    None
}

pub fn decode_gzip_if_needed(bytes: &[u8], max_bytes: u64) -> Option<Vec<u8>> {
    if bytes.len() > 2 && bytes[0] == 0x1f && bytes[1] == 0x8b {
        decode_limited(GzDecoder::new(bytes), max_bytes)
    } else {
        None
    }
}

fn decode_limited<R: Read>(decoder: R, max_bytes: u64) -> Option<Vec<u8>> {
    let mut out = Vec::new();
    let mut limited = decoder.take(max_bytes.saturating_add(1));
    limited.read_to_end(&mut out).ok()?;
    if out.len() as u64 > max_bytes {
        return None;
    }
    Some(out)
}

#[derive(serde::Deserialize)]
struct BackupWriteEntry {
    source_path: String,
    archive_name: String,
}

#[derive(serde::Deserialize)]
struct BackupWriteRequest {
    archive_path: String,
    config_entry_name: String,
    config_json: String,
    entries: Vec<BackupWriteEntry>,
}

pub fn write_backup_zip(
    archive_path: &Path,
    config_entry_name: &str,
    config_json: &str,
    entries: &[(String, String)],
) -> io::Result<()> {
    try_run_write_in(WriteDomain::Backup, || {
        if let Some(parent) = archive_path.parent() {
            if !parent.as_os_str().is_empty() {
                fs::create_dir_all(parent)
                    .map_err(|err| BackendError::new("backup_io_error", err.to_string()))?;
            }
        }
        let temp_path = unique_sibling_temp_path(archive_path, "zip.tmp");
        let res = (|| -> io::Result<()> {
            let file = File::create(&temp_path)?;
            let mut writer = ZipWriter::new(file);
            let options =
                SimpleFileOptions::default().compression_method(CompressionMethod::Deflated);

            writer
                .start_file(config_entry_name, options)
                .map_err(io::Error::other)?;
            writer.write_all(config_json.as_bytes())?;

            for (source_path, archive_name) in entries {
                let source = Path::new(source_path);
                if !source.is_file() {
                    continue;
                }
                writer
                    .start_file(archive_name, options)
                    .map_err(io::Error::other)?;
                let mut src = File::open(source)?;
                io::copy(&mut src, &mut writer)?;
            }

            let finished = writer.finish().map_err(io::Error::other)?;
            finished.sync_all()?;
            drop(finished);
            rename_retrying(&temp_path, archive_path)
        })();
        if res.is_err() {
            let _ = fs::remove_file(&temp_path);
        }
        res.map_err(|err| BackendError::new("backup_io_error", err.to_string()))
    })
    .map_err(|err| io::Error::other(err.message))
}

/// Returns a slice containing decompressed bytes, or an empty slice when input
/// is not compressed or fails/exceeds the safety cap.
#[no_mangle]
pub unsafe extern "C" fn flclash_decompress_unlabeled(
    ptr: *const u8,
    len: usize,
    out_ok: *mut i32,
) -> FfiSlice {
    crate::panic_guard::guard_slice(|| {
        if !out_ok.is_null() {
            *out_ok = 0;
        }
        if ptr.is_null() || len == 0 {
            return FfiSlice::empty();
        }
        let bytes = std::slice::from_raw_parts(ptr, len);
        match decompress_unlabeled(bytes, MAX_DECOMPRESS_BYTES) {
            Some(out) => {
                if !out_ok.is_null() {
                    *out_ok = 1;
                }
                FfiSlice::from_vec(out)
            }
            None => FfiSlice::empty(),
        }
    })
}

/// Returns 0 on success, -1 on invalid request, -2 on I/O or zip error.
#[no_mangle]
pub unsafe extern "C" fn flclash_backup_write(ptr: *const u8, len: usize) -> i32 {
    crate::panic_guard::guard_i32(-2, || {
        if ptr.is_null() || len == 0 {
            return -1;
        }
        let Ok(req) =
            serde_json::from_slice::<BackupWriteRequest>(std::slice::from_raw_parts(ptr, len))
        else {
            return -1;
        };
        let entries: Vec<(String, String)> = req
            .entries
            .into_iter()
            .map(|item| (item.source_path, item.archive_name))
            .collect();
        match write_backup_zip(
            Path::new(&req.archive_path),
            &req.config_entry_name,
            &req.config_json,
            &entries,
        ) {
            Ok(()) => 0,
            Err(_) => -2,
        }
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use flate2::write::{GzEncoder, ZlibEncoder};
    use flate2::Compression;

    #[test]
    fn decompresses_gzip_and_zlib_and_rejects_plain() {
        let mut gz = GzEncoder::new(Vec::new(), Compression::fast());
        gz.write_all(b"hello-flclash").unwrap();
        let gz_bytes = gz.finish().unwrap();
        assert_eq!(
            decompress_unlabeled(&gz_bytes, 1024).unwrap(),
            b"hello-flclash"
        );

        let mut zl = ZlibEncoder::new(Vec::new(), Compression::fast());
        zl.write_all(b"zlib-payload").unwrap();
        let zl_bytes = zl.finish().unwrap();
        assert_eq!(
            decompress_unlabeled(&zl_bytes, 1024).unwrap(),
            b"zlib-payload"
        );

        assert!(decompress_unlabeled(b"plain text", 1024).is_none());
        assert!(decompress_unlabeled(&gz_bytes, 4).is_none());
    }

    #[test]
    fn decompress_reports_empty_valid_gzip_as_ok() {
        let mut gz = GzEncoder::new(Vec::new(), Compression::fast());
        gz.write_all(b"").unwrap();
        let gz_bytes = gz.finish().unwrap();
        let mut ok = 0i32;
        let out =
            unsafe { flclash_decompress_unlabeled(gz_bytes.as_ptr(), gz_bytes.len(), &mut ok) };
        assert_eq!(ok, 1);
        assert_eq!(out.len, 0);
        unsafe { crate::ffi_common::flclash_buf_free(out.ptr, out.len, out.cap) };

        let plain = b"plain";
        let out2 = unsafe { flclash_decompress_unlabeled(plain.as_ptr(), plain.len(), &mut ok) };
        assert_eq!(ok, 0);
        assert!(out2.ptr.is_null());
    }

    #[test]
    fn writes_backup_zip_readable_by_fc_db() {
        let dir = fc_db::write_center::unique_temp_dir("zip_test");
        let _ = fs::remove_dir_all(&dir);
        fs::create_dir_all(&dir).unwrap();
        let src_file = dir.join("1.yaml");
        fs::write(&src_file, "mixed-port: 7890\n").unwrap();
        let archive = dir.join("backup.zip");
        let stage = dir.join("stage");

        write_backup_zip(
            &archive,
            "config.json",
            r#"{"version":1}"#,
            &[(
                src_file.to_string_lossy().into_owned(),
                "profiles/1.yaml".into(),
            )],
        )
        .unwrap();
        let payload = fc_db::read_backup_zip(&archive, &stage).unwrap();
        assert_eq!(payload.config["version"], 1);
        assert_eq!(
            fs::read_to_string(stage.join("profiles/1.yaml")).unwrap(),
            "mixed-port: 7890\n"
        );
        let _ = fs::remove_dir_all(&dir);
    }
}
