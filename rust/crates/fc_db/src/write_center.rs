use fc_types::BackendError;
use std::cell::Cell;
use std::ffi::OsString;
use std::fs::{self, File};
use std::io::{self, Write};
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::{Condvar, Mutex, OnceLock};
use std::thread;
use std::time::{Duration, SystemTime, UNIX_EPOCH};

const REPLACE_ATTEMPTS: usize = 10;
const REPLACE_RETRY_DELAY: Duration = Duration::from_millis(50);

static TEMP_SEQ: AtomicU64 = AtomicU64::new(1);

thread_local! {
    static WRITE_CENTER_DEPTH: Cell<usize> = const { Cell::new(0) };
}

#[derive(Default)]
struct QueueState {
    next_ticket: u64,
    serving: u64,
}

struct WriteCenter {
    queue: Mutex<QueueState>,
    cv: Condvar,
}

struct TurnGuard<'a>(&'a WriteCenter);

impl Drop for TurnGuard<'_> {
    fn drop(&mut self) {
        WRITE_CENTER_DEPTH.with(|depth| {
            depth.set(depth.get().saturating_sub(1));
        });
        let mut queue = match self.0.queue.lock() {
            Ok(guard) => guard,
            Err(poisoned) => poisoned.into_inner(),
        };
        queue.serving = queue.serving.wrapping_add(1);
        self.0.cv.notify_all();
    }
}

fn global_write_center() -> &'static WriteCenter {
    static CENTER: OnceLock<WriteCenter> = OnceLock::new();
    CENTER.get_or_init(|| WriteCenter {
        queue: Mutex::new(QueueState::default()),
        cv: Condvar::new(),
    })
}

struct DepthGuard;

impl Drop for DepthGuard {
    fn drop(&mut self) {
        WRITE_CENTER_DEPTH.with(|depth| {
            depth.set(depth.get().saturating_sub(1));
        });
    }
}

/// Runs a disk mutation inside the process-wide strict FIFO write queue.
/// Re-entrant on the same thread so composite writes (such as backup creation
/// calling `VACUUM INTO` and zip streaming) stay atomic without deadlocking.
/// Pure reads must bypass this queue so they execute concurrently.
pub fn run_write<T, F>(f: F) -> T
where
    F: FnOnce() -> T,
{
    let nested = WRITE_CENTER_DEPTH.with(|depth| {
        let current = depth.get();
        if current > 0 {
            depth.set(current + 1);
            true
        } else {
            false
        }
    });
    if nested {
        let _guard = DepthGuard;
        return f();
    }

    let center = global_write_center();
    let mut queue = match center.queue.lock() {
        Ok(guard) => guard,
        Err(poisoned) => poisoned.into_inner(),
    };
    let ticket = queue.next_ticket;
    queue.next_ticket = queue.next_ticket.wrapping_add(1);
    while queue.serving != ticket {
        queue = match center.cv.wait(queue) {
            Ok(guard) => guard,
            Err(poisoned) => poisoned.into_inner(),
        };
    }
    drop(queue);
    WRITE_CENTER_DEPTH.with(|depth| depth.set(1));
    let _guard = TurnGuard(center);
    f()
}

pub fn try_run_write<T, F>(f: F) -> Result<T, BackendError>
where
    F: FnOnce() -> Result<T, BackendError>,
{
    run_write(f)
}

/// Waits until every write queued before this call has finished.
pub fn flush() {
    run_write(|| {});
}

pub fn unique_sibling_temp_path(target: &Path, suffix: &str) -> PathBuf {
    let seq = TEMP_SEQ.fetch_add(1, Ordering::Relaxed);
    let mut name: OsString = target
        .file_name()
        .map(std::ffi::OsStr::to_os_string)
        .unwrap_or_default();
    name.push(format!(".{}.{}.{}", std::process::id(), seq, suffix));
    match target.parent() {
        Some(parent) if !parent.as_os_str().is_empty() => parent.join(name),
        _ => PathBuf::from(name),
    }
}

pub fn unique_temp_dir(label: &str) -> PathBuf {
    let seq = TEMP_SEQ.fetch_add(1, Ordering::Relaxed);
    let nanos = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_nanos())
        .unwrap_or(0);
    std::env::temp_dir().join(format!(
        "flclash_{label}_{}_{nanos}_{seq}",
        std::process::id()
    ))
}

fn should_retry_rename(err: &io::Error) -> bool {
    if cfg!(windows) {
        matches!(err.raw_os_error(), Some(5 | 32 | 33))
            || err.kind() == io::ErrorKind::PermissionDenied
    } else {
        err.kind() == io::ErrorKind::PermissionDenied
    }
}

pub fn rename_retrying(from: &Path, to: &Path) -> io::Result<()> {
    for attempt in 1..=REPLACE_ATTEMPTS {
        match fs::rename(from, to) {
            Ok(()) => return Ok(()),
            Err(err) if attempt < REPLACE_ATTEMPTS && should_retry_rename(&err) => {
                thread::sleep(REPLACE_RETRY_DELAY);
            }
            Err(err) => return Err(err),
        }
    }
    fs::rename(from, to)
}

fn io_err(path: &Path, err: io::Error) -> BackendError {
    BackendError::new("fs_io_error", format!("{}: {err}", path.display()))
}

fn ensure_parent_dir(path: &Path) -> Result<(), BackendError> {
    if let Some(parent) = path.parent() {
        if !parent.as_os_str().is_empty() {
            fs::create_dir_all(parent).map_err(|err| io_err(parent, err))?;
        }
    }
    Ok(())
}

fn write_atomic_inner(target: &Path, temp: &Path, bytes: &[u8]) -> Result<(), BackendError> {
    ensure_parent_dir(temp)?;
    ensure_parent_dir(target)?;
    let mut created_temp = false;
    let write_res = (|| -> io::Result<()> {
        let mut file = File::create(temp)?;
        created_temp = true;
        file.write_all(bytes)?;
        file.sync_all()?;
        drop(file);
        rename_retrying(temp, target)
    })();
    if let Err(err) = write_res {
        if created_temp {
            let _ = fs::remove_file(temp);
        }
        return Err(io_err(target, err));
    }
    Ok(())
}

pub fn write_bytes_atomic(target: &Path, bytes: &[u8]) -> Result<(), BackendError> {
    try_run_write(|| {
        let temp = unique_sibling_temp_path(target, "tmp");
        write_atomic_inner(target, &temp, bytes)
    })
}

pub fn write_text_atomic(target: &Path, content: &str) -> Result<(), BackendError> {
    write_bytes_atomic(target, content.as_bytes())
}

pub fn write_text_atomic_with_temp(
    target: &Path,
    temp: &Path,
    content: &str,
) -> Result<(), BackendError> {
    try_run_write(|| write_atomic_inner(target, temp, content.as_bytes()))
}

pub fn copy_file_atomic(
    src: &Path,
    dst: &Path,
    create_empty_if_missing: bool,
) -> Result<(), BackendError> {
    try_run_write(|| {
        if !src.exists() {
            if create_empty_if_missing {
                let temp = unique_sibling_temp_path(dst, "copy.tmp");
                return write_atomic_inner(dst, &temp, &[]);
            }
            return Err(io_err(
                src,
                io::Error::new(io::ErrorKind::NotFound, "source file not found"),
            ));
        }
        if let (Ok(canon_src), Ok(canon_dst)) = (fs::canonicalize(src), fs::canonicalize(dst)) {
            if canon_src == canon_dst {
                return Ok(());
            }
        }
        ensure_parent_dir(dst)?;
        let temp = unique_sibling_temp_path(dst, "copy.tmp");
        let mut created_temp = false;
        let copy_res = (|| -> io::Result<()> {
            let mut input = File::open(src)?;
            let mut output = File::create(&temp)?;
            created_temp = true;
            io::copy(&mut input, &mut output)?;
            output.sync_all()?;
            drop(output);
            rename_retrying(&temp, dst)
        })();
        if let Err(err) = copy_res {
            if created_temp {
                let _ = fs::remove_file(&temp);
            }
            return Err(io_err(dst, err));
        }
        Ok(())
    })
}

pub fn delete_path(path: &Path, recursive: bool) -> Result<(), BackendError> {
    try_run_write(|| {
        let meta = match fs::symlink_metadata(path) {
            Ok(meta) => meta,
            Err(err) if err.kind() == io::ErrorKind::NotFound => return Ok(()),
            Err(err) => return Err(io_err(path, err)),
        };
        let remove_res = if meta.is_dir() {
            if recursive {
                fs::remove_dir_all(path)
            } else {
                fs::remove_dir(path)
            }
        } else {
            fs::remove_file(path)
        };
        match remove_res {
            Ok(()) => Ok(()),
            Err(err) if err.kind() == io::ErrorKind::NotFound => Ok(()),
            Err(err) => Err(io_err(path, err)),
        }
    })
}

pub fn ensure_dir(path: &Path) -> Result<(), BackendError> {
    if path.as_os_str().is_empty() {
        return Ok(());
    }
    try_run_write(|| fs::create_dir_all(path).map_err(|err| io_err(path, err)))
}

pub fn rename_file(src: &Path, dst: &Path) -> Result<(), BackendError> {
    try_run_write(|| {
        ensure_parent_dir(dst)?;
        rename_retrying(src, dst).map_err(|err| io_err(dst, err))
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::sync::{Arc, Mutex};

    #[test]
    fn writes_are_strictly_sequential_and_reentrant() {
        let order = Arc::new(Mutex::new(Vec::<usize>::new()));
        let mut handles = Vec::new();
        for i in 0..8 {
            let order = Arc::clone(&order);
            handles.push(thread::spawn(move || {
                run_write(|| {
                    run_write(|| {
                        order.lock().unwrap().push(i);
                    });
                });
            }));
        }
        for handle in handles {
            handle.join().unwrap();
        }
        let recorded = order.lock().unwrap();
        assert_eq!(recorded.len(), 8);
    }

    #[test]
    fn atomic_write_copy_delete_and_failure_preserve_existing_file() {
        let dir = unique_temp_dir("write_center");
        fs::create_dir_all(&dir).unwrap();
        let target = dir.join("config.yaml");
        write_text_atomic(&target, "mode: rule").unwrap();
        assert_eq!(fs::read_to_string(&target).unwrap(), "mode: rule");

        let blocked_temp = dir.join("config.yaml.blocked.tmp");
        fs::create_dir_all(&blocked_temp).unwrap();
        assert!(write_text_atomic_with_temp(&target, &blocked_temp, "mode: global").is_err());
        assert_eq!(fs::read_to_string(&target).unwrap(), "mode: rule");
        assert!(blocked_temp.is_dir());

        let copy = dir.join("sub").join("config.yaml");
        copy_file_atomic(&target, &copy, false).unwrap();
        assert_eq!(fs::read_to_string(&copy).unwrap(), "mode: rule");
        copy_file_atomic(&copy, &copy, false).unwrap();
        assert_eq!(fs::read_to_string(&copy).unwrap(), "mode: rule");

        delete_path(&dir.join("missing"), true).unwrap();
        delete_path(&dir, true).unwrap();
        assert!(!dir.exists());
    }
}
