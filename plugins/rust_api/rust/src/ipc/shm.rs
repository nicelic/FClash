use super::{Event, EventSink};
use std::collections::hash_map::RandomState;
use std::fs::{self, OpenOptions};
use std::hash::{BuildHasher, Hasher};
use std::io;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicU32, AtomicU64, AtomicUsize, Ordering};

pub const SHM_DEFAULT_CAPACITY: usize = 2 * 1024 * 1024;
const SHM_MAGIC: u32 = 0x4643_5348;
const SHM_VERSION: u32 = 1;
const SHM_HEADER_SIZE: usize = 256;
const SHM_FLAGS_OFFSET: usize = 12;
const SHM_WRITE_POS_OFFSET: usize = 64;
const SHM_READ_POS_OFFSET: usize = 128;
const SHM_WAITING_OFFSET: usize = 192;
const SHM_FLAG_CLOSED: u32 = 1;
const SHM_WRAP_MARKER: u32 = u32::MAX;
pub(super) const BIN_FRAME_MAGIC: u8 = 0xF1;
pub(super) const BIN_FRAME_VERSION: u8 = 1;
pub(super) const BIN_KIND_CONTROL: u8 = 5;

struct Mapping {
    ptr: *mut u8,
    total_len: usize,
    #[cfg(windows)]
    handle: *mut std::ffi::c_void,
}

unsafe impl Send for Mapping {}

pub struct ShmConsumer {
    mapping: Mapping,
    capacity: usize,
    mask: usize,
    path: PathBuf,
    path_utf8: String,
    corrupted: bool,
}

impl ShmConsumer {
    pub fn create(capacity: usize) -> io::Result<Self> {
        if capacity < 64 * 1024 || !capacity.is_power_of_two() {
            return Err(io::Error::new(
                io::ErrorKind::InvalidInput,
                "invalid shm capacity",
            ));
        }
        let total_len = SHM_HEADER_SIZE + capacity;
        let path = unique_shm_path()?;
        let path_utf8 = path
            .to_str()
            .ok_or_else(|| io::Error::new(io::ErrorKind::InvalidInput, "non-utf8 shm path"))?
            .to_owned();
        let file = create_shm_file(&path, total_len)?;
        let mapping = match map_file(&file, total_len) {
            Ok(mapping) => mapping,
            Err(error) => {
                drop(file);
                let _ = fs::remove_file(&path);
                return Err(error);
            }
        };
        drop(file);
        unsafe {
            let header = std::slice::from_raw_parts_mut(mapping.ptr, SHM_HEADER_SIZE);
            header.fill(0);
            header[0..4].copy_from_slice(&SHM_MAGIC.to_le_bytes());
            header[4..8].copy_from_slice(&SHM_VERSION.to_le_bytes());
            header[8..12].copy_from_slice(&(capacity as u32).to_le_bytes());
            // Start armed so the first record rings a doorbell even before receive drains.
            header[SHM_WAITING_OFFSET..SHM_WAITING_OFFSET + 4].copy_from_slice(&1u32.to_le_bytes());
        }
        Ok(Self {
            mapping,
            capacity,
            mask: capacity - 1,
            path,
            path_utf8,
            corrupted: false,
        })
    }

    pub fn path_bytes(&self) -> &[u8] {
        self.path_utf8.as_bytes()
    }

    pub fn drain(&mut self, emit: &EventSink) -> bool {
        if self.corrupted {
            return true;
        }
        let publish_threshold = (self.capacity / 8) as u64;
        loop {
            unsafe {
                self.waiting().store(0, Ordering::Release);
            }
            let mut rp = unsafe { self.read_pos().load(Ordering::Relaxed) };
            let mut published_rp = rp;
            let mut wp = unsafe { self.write_pos().load(Ordering::Acquire) };
            loop {
                if rp == wp {
                    wp = unsafe { self.write_pos().load(Ordering::Acquire) };
                    if rp == wp {
                        break;
                    }
                }
                if wp < rp || wp - rp > self.capacity as u64 {
                    self.mark_closed();
                    self.corrupted = true;
                    return true;
                }
                let offset = (rp as usize) & self.mask;
                if offset + 4 > self.capacity {
                    self.mark_closed();
                    self.corrupted = true;
                    return true;
                }
                let len_bytes = unsafe {
                    std::slice::from_raw_parts(self.mapping.ptr.add(SHM_HEADER_SIZE + offset), 4)
                };
                let len =
                    u32::from_le_bytes([len_bytes[0], len_bytes[1], len_bytes[2], len_bytes[3]]);
                if len == SHM_WRAP_MARKER {
                    rp += (self.capacity - offset) as u64;
                    if rp - published_rp >= publish_threshold {
                        unsafe {
                            self.read_pos().store(rp, Ordering::Release);
                        }
                        published_rp = rp;
                    }
                    continue;
                }
                let len_usize = len as usize;
                let rec_size = match 4usize.checked_add(len_usize).and_then(|v| v.checked_add(7)) {
                    Some(v) => v & !7,
                    None => {
                        self.mark_closed();
                        self.corrupted = true;
                        return true;
                    }
                };
                if offset + rec_size > self.capacity || rp + rec_size as u64 > wp {
                    self.mark_closed();
                    self.corrupted = true;
                    return true;
                }
                let raw_slice = unsafe {
                    std::slice::from_raw_parts(
                        self.mapping.ptr.add(SHM_HEADER_SIZE + offset + 4),
                        len_usize,
                    )
                };
                let payload = if is_control_frame(raw_slice)
                    || crate::ffi_core_bridge::observe_core_frame(raw_slice)
                {
                    None
                } else {
                    Some(raw_slice.to_vec())
                };
                rp += rec_size as u64;
                if rp - published_rp >= publish_threshold {
                    unsafe {
                        self.read_pos().store(rp, Ordering::Release);
                    }
                    published_rp = rp;
                }
                if let Some(payload) = payload {
                    if !emit(Event::Message(payload)) {
                        if rp != published_rp {
                            unsafe {
                                self.read_pos().store(rp, Ordering::Release);
                            }
                        }
                        return false;
                    }
                }
            }
            if rp != published_rp {
                unsafe {
                    self.read_pos().store(rp, Ordering::Release);
                }
            }
            unsafe {
                self.waiting().store(1, Ordering::SeqCst);
                let wp = self.write_pos().load(Ordering::SeqCst);
                if wp == rp {
                    return true;
                }
            }
        }
    }

    fn mark_closed(&self) {
        unsafe {
            self.flags().store(SHM_FLAG_CLOSED, Ordering::Release);
        }
    }

    unsafe fn flags(&self) -> &AtomicU32 {
        AtomicU32::from_ptr(self.mapping.ptr.add(SHM_FLAGS_OFFSET) as *mut u32)
    }

    unsafe fn write_pos(&self) -> &AtomicU64 {
        AtomicU64::from_ptr(self.mapping.ptr.add(SHM_WRITE_POS_OFFSET) as *mut u64)
    }

    unsafe fn read_pos(&self) -> &AtomicU64 {
        AtomicU64::from_ptr(self.mapping.ptr.add(SHM_READ_POS_OFFSET) as *mut u64)
    }

    unsafe fn waiting(&self) -> &AtomicU32 {
        AtomicU32::from_ptr(self.mapping.ptr.add(SHM_WAITING_OFFSET) as *mut u32)
    }
}

impl Drop for ShmConsumer {
    fn drop(&mut self) {
        self.mark_closed();
        unmap_file(&mut self.mapping);
        let _ = fs::remove_file(&self.path);
    }
}

pub(super) fn is_control_frame(payload: &[u8]) -> bool {
    payload.len() >= 8
        && payload[0] == BIN_FRAME_MAGIC
        && payload[1] == BIN_FRAME_VERSION
        && payload[2] == BIN_KIND_CONTROL
}

#[cfg(target_os = "linux")]
fn shm_base_dir() -> io::Result<PathBuf> {
    use std::os::unix::fs::{DirBuilderExt, MetadataExt};
    let uid = unsafe { libc::geteuid() };
    let mut candidates = Vec::with_capacity(3);
    if let Some(runtime_dir) = std::env::var_os("XDG_RUNTIME_DIR") {
        if !runtime_dir.is_empty() {
            candidates.push(PathBuf::from(runtime_dir).join("flclash-shm"));
        }
    }
    candidates.push(PathBuf::from(format!("/dev/shm/flclash-shm-{uid}")));
    candidates.push(std::env::temp_dir().join(format!("flclash-shm-{uid}")));
    for dir in candidates {
        let mut builder = fs::DirBuilder::new();
        builder.mode(0o700).recursive(false);
        let _ = builder.create(&dir);
        if let Ok(meta) = fs::symlink_metadata(&dir) {
            if meta.is_dir() && meta.uid() == uid && (meta.mode() & 0o077) == 0 {
                return Ok(dir);
            }
        }
    }
    if uid == 0 {
        return Ok(std::env::temp_dir());
    }
    Err(io::Error::new(
        io::ErrorKind::PermissionDenied,
        "no private shm directory available",
    ))
}

#[cfg(not(target_os = "linux"))]
fn shm_base_dir() -> io::Result<PathBuf> {
    Ok(std::env::temp_dir())
}

fn unique_shm_path() -> io::Result<PathBuf> {
    static NEXT: AtomicUsize = AtomicUsize::new(0);
    let hi = RandomState::new().build_hasher().finish();
    let lo = RandomState::new().build_hasher().finish();
    let seq = NEXT.fetch_add(1, Ordering::Relaxed);
    let name = format!(
        "flclash-shm-{}-{seq}-{hi:016x}{lo:016x}.ring",
        std::process::id()
    );
    Ok(shm_base_dir()?.join(name))
}

#[cfg(unix)]
fn create_shm_file(path: &Path, total_len: usize) -> io::Result<std::fs::File> {
    use std::os::unix::fs::OpenOptionsExt;
    let file = OpenOptions::new()
        .read(true)
        .write(true)
        .create_new(true)
        .mode(0o600)
        .open(path)?;
    #[cfg(target_os = "linux")]
    {
        use std::os::unix::io::AsRawFd;
        let rc = unsafe { libc::posix_fallocate(file.as_raw_fd(), 0, total_len as libc::off_t) };
        if rc != 0 {
            if rc == libc::EOPNOTSUPP || rc == libc::EINVAL {
                file.set_len(total_len as u64)?;
            } else {
                return Err(io::Error::from_raw_os_error(rc));
            }
        }
    }
    #[cfg(not(target_os = "linux"))]
    file.set_len(total_len as u64)?;
    Ok(file)
}

#[cfg(windows)]
fn create_shm_file(path: &Path, total_len: usize) -> io::Result<std::fs::File> {
    let file = OpenOptions::new()
        .read(true)
        .write(true)
        .create_new(true)
        .open(path)?;
    file.set_len(total_len as u64)?;
    Ok(file)
}

#[cfg(unix)]
fn map_file(file: &std::fs::File, total_len: usize) -> io::Result<Mapping> {
    use std::os::unix::io::AsRawFd;
    let ptr = unsafe {
        libc::mmap(
            std::ptr::null_mut(),
            total_len,
            libc::PROT_READ | libc::PROT_WRITE,
            libc::MAP_SHARED,
            file.as_raw_fd(),
            0,
        )
    };
    if ptr == libc::MAP_FAILED {
        return Err(io::Error::last_os_error());
    }
    Ok(Mapping {
        ptr: ptr as *mut u8,
        total_len,
    })
}

#[cfg(unix)]
fn unmap_file(mapping: &mut Mapping) {
    if !mapping.ptr.is_null() {
        unsafe {
            libc::munmap(mapping.ptr as *mut libc::c_void, mapping.total_len);
        }
        mapping.ptr = std::ptr::null_mut();
    }
}

#[cfg(windows)]
#[link(name = "kernel32")]
extern "system" {
    fn CreateFileMappingW(
        h_file: *mut std::ffi::c_void,
        lp_file_mapping_attributes: *const std::ffi::c_void,
        fl_protect: u32,
        dw_maximum_size_high: u32,
        dw_maximum_size_low: u32,
        lp_name: *const u16,
    ) -> *mut std::ffi::c_void;
    fn MapViewOfFile(
        h_file_mapping_object: *mut std::ffi::c_void,
        dw_desired_access: u32,
        dw_file_offset_high: u32,
        dw_file_offset_low: u32,
        dw_number_of_bytes_to_map: usize,
    ) -> *mut std::ffi::c_void;
    fn UnmapViewOfFile(lp_base_address: *const std::ffi::c_void) -> i32;
    fn CloseHandle(h_object: *mut std::ffi::c_void) -> i32;
}

#[cfg(windows)]
fn map_file(file: &std::fs::File, total_len: usize) -> io::Result<Mapping> {
    use std::os::windows::io::AsRawHandle;
    const PAGE_READWRITE: u32 = 0x04;
    const FILE_MAP_READ: u32 = 0x0004;
    const FILE_MAP_WRITE: u32 = 0x0002;
    let handle = unsafe {
        CreateFileMappingW(
            file.as_raw_handle(),
            std::ptr::null(),
            PAGE_READWRITE,
            ((total_len as u64) >> 32) as u32,
            total_len as u32,
            std::ptr::null(),
        )
    };
    if handle.is_null() {
        return Err(io::Error::last_os_error());
    }
    let ptr = unsafe { MapViewOfFile(handle, FILE_MAP_READ | FILE_MAP_WRITE, 0, 0, total_len) };
    if ptr.is_null() {
        let error = io::Error::last_os_error();
        unsafe {
            CloseHandle(handle);
        }
        return Err(error);
    }
    Ok(Mapping {
        ptr: ptr as *mut u8,
        total_len,
        handle,
    })
}

#[cfg(windows)]
fn unmap_file(mapping: &mut Mapping) {
    if !mapping.ptr.is_null() {
        unsafe {
            UnmapViewOfFile(mapping.ptr as *const std::ffi::c_void);
        }
        mapping.ptr = std::ptr::null_mut();
    }
    if !mapping.handle.is_null() {
        unsafe {
            CloseHandle(mapping.handle);
        }
        mapping.handle = std::ptr::null_mut();
    }
}
