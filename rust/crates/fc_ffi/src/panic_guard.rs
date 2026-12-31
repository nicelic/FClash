use crate::ffi_common::FfiSlice;
use std::panic::{catch_unwind, AssertUnwindSafe};

pub fn guard_unit<F: FnOnce()>(f: F) {
    let _ = catch_unwind(AssertUnwindSafe(f));
}

pub fn guard_i32<F: FnOnce() -> i32>(fallback: i32, f: F) -> i32 {
    catch_unwind(AssertUnwindSafe(f)).unwrap_or(fallback)
}

pub fn guard_i64<F: FnOnce() -> i64>(fallback: i64, f: F) -> i64 {
    catch_unwind(AssertUnwindSafe(f)).unwrap_or(fallback)
}

pub fn guard_ptr<T, F: FnOnce() -> *mut T>(f: F) -> *mut T {
    catch_unwind(AssertUnwindSafe(f)).unwrap_or(std::ptr::null_mut())
}

pub fn guard_slice<F: FnOnce() -> FfiSlice>(f: F) -> FfiSlice {
    catch_unwind(AssertUnwindSafe(f)).unwrap_or_else(|_| FfiSlice::empty())
}

pub fn guard_val<T, F: FnOnce() -> T>(fallback: T, f: F) -> T {
    catch_unwind(AssertUnwindSafe(f)).unwrap_or(fallback)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn catches_panic_and_returns_fallback() {
        assert_eq!(guard_i32(-99, || panic!("boom")), -99);
        assert_eq!(guard_i64(-1, || panic!("boom")), -1);
        assert!(guard_ptr::<u8, _>(|| panic!("boom")).is_null());
        let slice = guard_slice(|| panic!("boom"));
        assert!(slice.ptr.is_null());
        assert_eq!(slice.len, 0);
        assert_eq!(slice.cap, 0);
        guard_unit(|| panic!("boom"));
    }
}
