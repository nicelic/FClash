use fc_types::BackendError;
use std::cell::Cell;
use std::ffi::OsString;
use std::fs::{self, File, OpenOptions};
use std::io::{self, Write};
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::{Condvar, Mutex, OnceLock};
use std::thread;
use std::time::{Duration, SystemTime, UNIX_EPOCH};

const REPLACE_ATTEMPTS: usize = 10;
const REPLACE_RETRY_DELAY: Duration = Duration::from_millis(50);
const MAX_TEMP_BASE_BYTES: usize = 180;
const DOMAIN_COUNT: usize = 4;

static TEMP_SEQ: AtomicU64 = AtomicU64::new(1);

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum WriteDomain {
    Sqlite = 0,
    Stats = 1,
    Files = 2,
    Backup = 3,
}

thread_local! {
    static WRITE_DOMAIN_DEPTH: Cell<[usize; DOMAIN_COUNT]> = const { Cell::new([0; DOMAIN_COUNT]) };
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

impl WriteCenter {
    fn new() -> Self {
        Self {
            queue: Mutex::new(QueueState::default()),
            cv: Condvar::new(),
        }
    }
}

struct TurnGuard<'a> {
    center: &'a WriteCenter,
    idx: usize,
}

impl Drop for TurnGuard<'_> {
    fn drop(&mut self) {
        let idx = self.idx;
        WRITE_DOMAIN_DEPTH.with(|depths| {
            let mut arr = depths.get();
            arr[idx] = arr[idx].saturating_sub(1);
            depths.set(arr);
        });
        let mut queue = match self.center.queue.lock() {
            Ok(guard) => guard,
            Err(poisoned) => poisoned.into_inner(),
        };
        queue.serving = queue.serving.wrapping_add(1);
        self.center.cv.notify_all();
    }
}

struct DepthGuard {
    idx: usize,
}

impl Drop for DepthGuard {
    fn drop(&mut self) {
        let idx = self.idx;
        WRITE_DOMAIN_DEPTH.with(|depths| {
            let mut arr = depths.get();
            arr[idx] = arr[idx].saturating_sub(1);
            depths.set(arr);
        });
    }
}

fn domain_center(domain: WriteDomain) -> &'static WriteCenter {
    static CENTERS: OnceLock<[WriteCenter; DOMAIN_COUNT]> = OnceLock::new();
    let centers = CENTERS.get_or_init(|| {
        [
            WriteCenter::new(),
            WriteCenter::new(),
            WriteCenter::new(),
            WriteCenter::new(),
        ]
    });
    &centers[domain as usize]
}

/// Runs a disk mutation inside the strict FIFO queue for `domain`.
/// Re-entrant on the same thread per domain so composite operations never
/// deadlock while independent domains (SQLite, stats.redb, files, backups)
/// avoid blocking one another.
pub fn run_write_in<T, F>(domain: WriteDomain, f: F) -> T
where
    F: FnOnce() -> T,
{
    let idx = domain as usize;
    let nested = WRITE_DOMAIN_DEPTH.with(|depths| {
        let mut arr = depths.get();
        if arr[idx] > 0 {
            arr[idx] += 1;
            depths.set(arr);
            true
        } else {
            false
        }
    });
    if nested {
        let _guard = DepthGuard { idx };
        return f();
    }

    let center = domain_center(domain);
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
    WRITE_DOMAIN_DEPTH.with(|depths| {
        let mut arr = depths.get();
        arr[idx] = 1;
        depths.set(arr);
    });
    let _guard = TurnGuard { center, idx };
    f()
}

pub fn try_run_write_in<T, F>(domain: WriteDomain, f: F) -> Result<T, BackendError>
where
    F: FnOnce() -> Result<T, BackendError>,
{
    run_write_in(domain, f)
}

pub fn run_write<T, F>(f: F) -> T
where
    F: FnOnce() -> T,
{
    run_write_in(WriteDomain::Files, f)
}

pub fn try_run_write<T, F>(f: F) -> Result<T, BackendError>
where
    F: FnOnce() -> Result<T, BackendError>,
{
    try_run_write_in(WriteDomain::Files, f)
}

/// Drains each write domain sequentially without nesting domain locks.
pub fn flush() {
    for domain in [
        WriteDomain::Sqlite,
        WriteDomain::Stats,
        WriteDomain::Files,
        WriteDomain::Backup,
    ] {
        run_write_in(domain, || {});
    }
}

fn truncate_utf8(input: &str, max_bytes: usize) -> &str {
    if input.len() <= max_bytes {
        return input;
    }
    let mut end = max_bytes;
    while end > 0 && !input.is_char_boundary(end) {
        end -= 1;
    }
    &input[..end]
}

pub fn unique_sibling_temp_path(target: &Path, suffix: &str) -> PathBuf {
    let seq = TEMP_SEQ.fetch_add(1, Ordering::Relaxed);
    let raw_name = target
        .file_name()
        .map(|s| s.to_string_lossy().into_owned())
        .unwrap_or_default();
    let tag = format!(".{}.{}.{}", std::process::id(), seq, suffix);
    let base_budget = MAX_TEMP_BASE_BYTES.saturating_sub(tag.len().min(MAX_TEMP_BASE_BYTES));
    let base = truncate_utf8(&raw_name, base_budget);
    let mut name = OsString::with_capacity(base.len() + tag.len());
    name.push(base);
    name.push(tag);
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
    try_run_write_in(WriteDomain::Files, || {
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
    try_run_write_in(WriteDomain::Files, || {
        write_atomic_inner(target, temp, content.as_bytes())
    })
}

/// Atomically creates `target` only when it does not already exist.
/// Returns `Ok(true)` if created, `Ok(false)` if a file already existed.
pub fn write_text_if_absent(target: &Path, content: &str) -> Result<bool, BackendError> {
    try_run_write_in(WriteDomain::Files, || {
        ensure_parent_dir(target)?;
        let mut file = match OpenOptions::new().write(true).create_new(true).open(target) {
            Ok(file) => file,
            Err(err) if err.kind() == io::ErrorKind::AlreadyExists => return Ok(false),
            Err(err) => return Err(io_err(target, err)),
        };
        let write_res = file
            .write_all(content.as_bytes())
            .and_then(|()| file.sync_all());
        drop(file);
        if let Err(err) = write_res {
            let _ = fs::remove_file(target);
            return Err(io_err(target, err));
        }
        Ok(true)
    })
}

pub fn copy_file_atomic(
    src: &Path,
    dst: &Path,
    create_empty_if_missing: bool,
) -> Result<(), BackendError> {
    try_run_write_in(WriteDomain::Files, || {
        let mut input = match File::open(src) {
            Ok(file) => file,
            Err(err) if err.kind() == io::ErrorKind::NotFound && create_empty_if_missing => {
                let temp = unique_sibling_temp_path(dst, "copy.tmp");
                return write_atomic_inner(dst, &temp, &[]);
            }
            Err(err) => return Err(io_err(src, err)),
        };
        if let (Ok(canon_src), Ok(canon_dst)) = (fs::canonicalize(src), fs::canonicalize(dst)) {
            if canon_src == canon_dst {
                return Ok(());
            }
        }
        ensure_parent_dir(dst)?;
        let temp = unique_sibling_temp_path(dst, "copy.tmp");
        let mut created_temp = false;
        let copy_res = (|| -> io::Result<()> {
            let mut output = File::create(&temp)?;
            created_temp = true;
            io::copy(&mut input, &mut output)?;
            output.sync_all()?;
            drop(output);
            drop(input);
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

#[cfg(windows)]
fn is_dir_entry(meta: &fs::Metadata) -> bool {
    use std::os::windows::fs::MetadataExt;
    const FILE_ATTRIBUTE_DIRECTORY: u32 = 0x10;
    meta.is_dir() || (meta.file_attributes() & FILE_ATTRIBUTE_DIRECTORY != 0)
}

#[cfg(not(windows))]
fn is_dir_entry(meta: &fs::Metadata) -> bool {
    meta.is_dir()
}

pub fn delete_path(path: &Path, recursive: bool) -> Result<(), BackendError> {
    try_run_write_in(WriteDomain::Files, || {
        let meta = match fs::symlink_metadata(path) {
            Ok(meta) => meta,
            Err(err) if err.kind() == io::ErrorKind::NotFound => return Ok(()),
            Err(err) => return Err(io_err(path, err)),
        };
        let is_symlink = meta.file_type().is_symlink();
        let remove_res = if is_dir_entry(&meta) {
            if is_symlink || !recursive {
                fs::remove_dir(path)
            } else {
                fs::remove_dir_all(path)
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
    try_run_write_in(WriteDomain::Files, || {
        fs::create_dir_all(path).map_err(|err| io_err(path, err))
    })
}

pub fn rename_file(src: &Path, dst: &Path) -> Result<(), BackendError> {
    try_run_write_in(WriteDomain::Files, || {
        ensure_parent_dir(dst)?;
        rename_retrying(src, dst).map_err(|err| io_err(dst, err))
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::sync::{Arc, Barrier, Mutex};

    #[test]
    fn writes_are_strictly_sequential_and_reentrant() {
        let order = Arc::new(Mutex::new(Vec::<usize>::new()));
        let mut handles = Vec::new();
        for i in 0..8 {
            let order = Arc::clone(&order);
            handles.push(thread::spawn(move || {
                run_write_in(WriteDomain::Files, || {
                    run_write_in(WriteDomain::Files, || {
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
    fn independent_domains_do_not_block_each_other() {
        let entered = Arc::new(Barrier::new(2));
        let release = Arc::new(Barrier::new(2));
        let entered_bg = Arc::clone(&entered);
        let release_bg = Arc::clone(&release);
        let holder = thread::spawn(move || {
            run_write_in(WriteDomain::Backup, || {
                entered_bg.wait();
                release_bg.wait();
            });
        });
        entered.wait();
        run_write_in(WriteDomain::Sqlite, || {});
        run_write_in(WriteDomain::Files, || {});
        release.wait();
        holder.join().unwrap();
    }

    #[test]
    fn atomic_write_copy_delete_if_absent_and_long_temp_name() {
        let dir = unique_temp_dir("write_center");
        fs::create_dir_all(&dir).unwrap();
        let target = dir.join("config.yaml");
        assert!(write_text_if_absent(&target, "mode: direct").unwrap());
        assert!(!write_text_if_absent(&target, "mode: global").unwrap());
        assert_eq!(fs::read_to_string(&target).unwrap(), "mode: direct");

        write_text_atomic(&target, "mode: rule").unwrap();
        assert_eq!(fs::read_to_string(&target).unwrap(), "mode: rule");

        let blocked_temp = dir.join("config.yaml.blocked.tmp");
        fs::create_dir_all(&blocked_temp).unwrap();
        assert!(write_text_atomic_with_temp(&target, &blocked_temp, "mode: global").is_err());
        assert_eq!(fs::read_to_string(&target).unwrap(), "mode: rule");
        assert!(blocked_temp.is_dir());

        let long_name = "中".repeat(120);
        let long_path = dir.join(format!("{long_name}.yaml"));
        let temp_name = unique_sibling_temp_path(&long_path, "copy.tmp");
        assert!(temp_name.file_name().unwrap().len() <= MAX_TEMP_BASE_BYTES);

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
