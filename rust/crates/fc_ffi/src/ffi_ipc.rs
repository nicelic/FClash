use crate::ffi_common::{flclash_buf_alloc, flclash_buf_free, leak_bytes, FfiAlloc};
use crate::ipc::{Event, Server};
use crate::panic_guard::{guard_i32, guard_ptr, guard_unit, guard_val};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::Arc;

pub type FfiIpcCallback =
    extern "C" fn(ctx: i64, kind: u32, pid: u32, ptr: *mut u8, len: usize, cap: usize);

pub struct FfiIpcServer {
    server: Server,
    alive: Arc<AtomicBool>,
    cb: FfiIpcCallback,
    ctx: i64,
}

#[no_mangle]
pub unsafe extern "C" fn flclash_ipc_bind(
    addr_ptr: *const u8,
    addr_len: usize,
    cb: Option<FfiIpcCallback>,
    ctx: i64,
) -> *mut FfiIpcServer {
    guard_ptr(|| {
        let Some(cb) = cb else {
            return std::ptr::null_mut();
        };
        if addr_ptr.is_null() || addr_len == 0 {
            return std::ptr::null_mut();
        }
        let addr_bytes = std::slice::from_raw_parts(addr_ptr, addr_len);
        let Ok(address) = std::str::from_utf8(addr_bytes) else {
            return std::ptr::null_mut();
        };
        let Ok(server) = Server::bind(address.to_owned()) else {
            return std::ptr::null_mut();
        };
        let alive = Arc::new(AtomicBool::new(true));
        let event_alive = Arc::clone(&alive);
        server.events(Box::new(move |event| {
            guard_val(false, || {
                if !event_alive.load(Ordering::Acquire) {
                    return false;
                }
                let (kind, pid, bytes) = match event {
                    Event::Connected { pid } => (0, pid.unwrap_or(0), Vec::new()),
                    Event::Message(payload) => (1, 0, payload),
                    Event::Disconnected { error } => (2, 0, error.unwrap_or_default().into_bytes()),
                    Event::Failed(error) => (3, 0, error.into_bytes()),
                };
                let (ptr, len, cap) = leak_bytes(bytes);
                cb(ctx, kind, pid, ptr, len, cap);
                event_alive.load(Ordering::Acquire)
            })
        }));
        Box::into_raw(Box::new(FfiIpcServer {
            server,
            alive,
            cb,
            ctx,
        }))
    })
}

#[no_mangle]
pub unsafe extern "C" fn flclash_ipc_send(
    server: *mut FfiIpcServer,
    ptr: *const u8,
    len: usize,
) -> i32 {
    guard_i32(-1, || {
        if server.is_null() {
            return -1;
        }
        let payload = if len == 0 {
            &[]
        } else if ptr.is_null() {
            return -1;
        } else {
            std::slice::from_raw_parts(ptr, len)
        };
        let handle = &*server;
        match handle.server.send(payload) {
            Ok(()) => 0,
            Err(error) => match error.kind() {
                std::io::ErrorKind::NotConnected => 1,
                std::io::ErrorKind::WouldBlock => 2,
                _ => -1,
            },
        }
    })
}

#[no_mangle]
pub unsafe extern "C" fn flclash_ipc_close(server: *mut FfiIpcServer) {
    guard_unit(|| {
        if server.is_null() {
            return;
        }
        let handle = Box::from_raw(server);
        handle.alive.store(false, Ordering::Release);
        handle.server.close();
        (handle.cb)(handle.ctx, 4, 0, std::ptr::null_mut(), 0, 0);
    });
}

#[no_mangle]
pub extern "C" fn flclash_ipc_alloc(len: usize) -> *mut u8 {
    guard_ptr(|| {
        if len == 0 {
            return std::ptr::null_mut();
        }
        let mut buf = Vec::<u8>::with_capacity(len);
        let ptr = buf.as_mut_ptr();
        std::mem::forget(buf);
        ptr
    })
}

#[no_mangle]
pub extern "C" fn flclash_ipc_alloc_buf(len: usize) -> FfiAlloc {
    flclash_buf_alloc(len)
}

#[no_mangle]
pub unsafe extern "C" fn flclash_ipc_free_buf(ptr: *mut u8, len: usize, cap: usize) {
    flclash_buf_free(ptr, len, cap)
}
