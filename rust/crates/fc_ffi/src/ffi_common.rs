#[repr(C)]
pub struct FfiAlloc {
    pub ptr: *mut u8,
    pub cap: usize,
}

pub fn leak_bytes(mut bytes: Vec<u8>) -> (*mut u8, usize, usize) {
    if bytes.is_empty() {
        return (std::ptr::null_mut(), 0, 0);
    }
    let ptr = bytes.as_mut_ptr();
    let len = bytes.len();
    let cap = bytes.capacity();
    std::mem::forget(bytes);
    (ptr, len, cap)
}

#[repr(C)]
pub struct FfiSlice {
    pub ptr: *mut u8,
    pub len: usize,
    pub cap: usize,
}

impl FfiSlice {
    pub fn empty() -> Self {
        Self {
            ptr: std::ptr::null_mut(),
            len: 0,
            cap: 0,
        }
    }

    pub fn from_vec(bytes: Vec<u8>) -> Self {
        let (ptr, len, cap) = leak_bytes(bytes);
        Self { ptr, len, cap }
    }
}

#[no_mangle]
pub extern "C" fn flclash_buf_alloc(len: usize) -> FfiAlloc {
    crate::panic_guard::guard_val(
        FfiAlloc {
            ptr: std::ptr::null_mut(),
            cap: 0,
        },
        || {
            if len == 0 {
                return FfiAlloc {
                    ptr: std::ptr::null_mut(),
                    cap: 0,
                };
            }
            let mut buf = Vec::<u8>::with_capacity(len);
            let ptr = buf.as_mut_ptr();
            let cap = buf.capacity();
            std::mem::forget(buf);
            FfiAlloc { ptr, cap }
        },
    )
}

/// # Safety
/// `ptr` and `cap` must come from `flclash_buf_alloc` or a returned `FfiSlice`.
#[no_mangle]
pub unsafe extern "C" fn flclash_buf_free(ptr: *mut u8, len: usize, cap: usize) {
    crate::panic_guard::guard_unit(|| {
        if ptr.is_null() || cap == 0 {
            return;
        }
        drop(Vec::from_raw_parts(ptr, len, cap));
    });
}

#[no_mangle]
pub extern "C" fn flclash_i32_alloc() -> *mut i32 {
    crate::panic_guard::guard_ptr(|| Box::into_raw(Box::new(0i32)))
}

/// # Safety
/// `ptr` must come from `flclash_i32_alloc` and be freed at most once.
#[no_mangle]
pub unsafe extern "C" fn flclash_i32_free(ptr: *mut i32) {
    crate::panic_guard::guard_unit(|| {
        if ptr.is_null() {
            return;
        }
        drop(Box::from_raw(ptr));
    });
}
