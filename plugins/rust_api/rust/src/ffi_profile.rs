use crate::ffi_common::FfiSlice;
use crate::ffi_md5::md5_hex;
use crate::profile::{provider_count, yaml_writer};

#[no_mangle]
pub unsafe extern "C" fn flclash_profile_md5(ptr: *const u8, len: usize) -> FfiSlice {
    let bytes = if ptr.is_null() || len == 0 {
        &[][..]
    } else {
        std::slice::from_raw_parts(ptr, len)
    };
    FfiSlice::from_vec(md5_hex(bytes).into_bytes())
}

#[no_mangle]
pub unsafe extern "C" fn flclash_profile_count_provider_caches(
    ptr: *const u8,
    len: usize,
) -> FfiSlice {
    if ptr.is_null() || len == 0 {
        return FfiSlice::empty();
    }
    let Ok(req) = serde_json::from_slice::<provider_count::ProviderCacheCountRequest>(
        std::slice::from_raw_parts(ptr, len),
    ) else {
        return FfiSlice::empty();
    };
    let resp = provider_count::count_provider_caches(&req);
    serde_json::to_vec(&resp).map_or_else(|_| FfiSlice::empty(), FfiSlice::from_vec)
}

#[no_mangle]
pub unsafe extern "C" fn flclash_profile_write_yaml(ptr: *const u8, len: usize) -> FfiSlice {
    if ptr.is_null() || len == 0 {
        return FfiSlice::empty();
    }
    let Ok(val) = serde_json::from_slice::<serde_json::Value>(std::slice::from_raw_parts(ptr, len))
    else {
        return FfiSlice::empty();
    };
    FfiSlice::from_vec(yaml_writer::write_yaml(&val).into_bytes())
}

#[no_mangle]
pub unsafe extern "C" fn flclash_profile_sanitize_config(ptr: *const u8, len: usize) -> FfiSlice {
    if ptr.is_null() || len == 0 {
        return FfiSlice::empty();
    }
    let Ok(mut val) =
        serde_json::from_slice::<serde_json::Value>(std::slice::from_raw_parts(ptr, len))
    else {
        return FfiSlice::empty();
    };
    yaml_writer::sanitize_profile_config(&mut val);
    serde_json::to_vec(&val).map_or_else(|_| FfiSlice::empty(), FfiSlice::from_vec)
}
