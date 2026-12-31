use crate::ffi_common::FfiSlice;
pub use fc_config::cidr::{is_valid_cidr, subtract_cidrs};

#[no_mangle]
pub unsafe extern "C" fn flclash_cidr_is_valid(ptr: *const u8, len: usize) -> i32 {
    crate::panic_guard::guard_i32(0, || {
        if ptr.is_null() || len == 0 {
            return 0;
        }
        let Ok(text) = std::str::from_utf8(std::slice::from_raw_parts(ptr, len)) else {
            return 0;
        };
        i32::from(is_valid_cidr(text))
    })
}

#[derive(serde::Deserialize)]
struct SubtractRequest {
    include: Vec<String>,
    exclude: Vec<String>,
    #[serde(default)]
    whole_when_empty: bool,
}

#[no_mangle]
pub unsafe extern "C" fn flclash_cidr_subtract(ptr: *const u8, len: usize) -> FfiSlice {
    crate::panic_guard::guard_slice(|| {
        if ptr.is_null() || len == 0 {
            return FfiSlice::empty();
        }
        let bytes = std::slice::from_raw_parts(ptr, len);
        let Ok(req) = serde_json::from_slice::<SubtractRequest>(bytes) else {
            return FfiSlice::empty();
        };
        let result = subtract_cidrs(&req.include, &req.exclude, req.whole_when_empty);
        match serde_json::to_vec(&result) {
            Ok(encoded) => FfiSlice::from_vec(encoded),
            Err(_) => FfiSlice::empty(),
        }
    })
}
