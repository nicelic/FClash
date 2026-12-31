use crate::ffi_common::FfiSlice;
use crate::ffi_md5::md5_hex;
use crate::panic_guard::guard_slice;
use crate::profile::{provider_count, yaml_writer};

#[no_mangle]
pub unsafe extern "C" fn flclash_profile_md5(ptr: *const u8, len: usize) -> FfiSlice {
    guard_slice(|| {
        let bytes = if ptr.is_null() || len == 0 {
            &[][..]
        } else {
            std::slice::from_raw_parts(ptr, len)
        };
        FfiSlice::from_vec(md5_hex(bytes).into_bytes())
    })
}

#[no_mangle]
pub unsafe extern "C" fn flclash_profile_count_provider_caches(
    ptr: *const u8,
    len: usize,
) -> FfiSlice {
    guard_slice(|| {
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
    })
}

#[no_mangle]
pub unsafe extern "C" fn flclash_profile_write_yaml_ex(
    ptr: *const u8,
    len: usize,
    sanitize: i32,
) -> FfiSlice {
    guard_slice(|| {
        if ptr.is_null() || len == 0 {
            return FfiSlice::empty();
        }
        let Ok(mut val) =
            serde_json::from_slice::<serde_json::Value>(std::slice::from_raw_parts(ptr, len))
        else {
            return FfiSlice::empty();
        };
        if sanitize != 0 {
            yaml_writer::sanitize_profile_config(&mut val);
        }
        FfiSlice::from_vec(yaml_writer::write_yaml(&val).into_bytes())
    })
}

#[no_mangle]
pub unsafe extern "C" fn flclash_profile_write_yaml_with_md5(
    ptr: *const u8,
    len: usize,
    sanitize: i32,
) -> FfiSlice {
    guard_slice(|| {
        if ptr.is_null() || len == 0 {
            return FfiSlice::empty();
        }
        let Ok(mut val) =
            serde_json::from_slice::<serde_json::Value>(std::slice::from_raw_parts(ptr, len))
        else {
            return FfiSlice::empty();
        };
        if sanitize != 0 {
            yaml_writer::sanitize_profile_config(&mut val);
        }
        let yaml = yaml_writer::write_yaml(&val);
        let yaml_bytes = yaml.as_bytes();
        let hash = md5_hex(yaml_bytes);
        let mut out = Vec::with_capacity(hash.len() + yaml_bytes.len());
        out.extend_from_slice(hash.as_bytes());
        out.extend_from_slice(yaml_bytes);
        FfiSlice::from_vec(out)
    })
}

#[derive(serde::Deserialize)]
#[serde(rename_all = "camelCase")]
struct MergeGroupRequest {
    main_config: serde_json::Value,
    #[serde(default)]
    sub_configs: Vec<serde_json::Value>,
    #[serde(default)]
    sub_tags: Vec<String>,
}

#[no_mangle]
pub unsafe extern "C" fn flclash_profile_merge_group(ptr: *const u8, len: usize) -> FfiSlice {
    guard_slice(|| {
        if ptr.is_null() || len == 0 {
            return FfiSlice::empty();
        }
        let Ok(req) =
            serde_json::from_slice::<MergeGroupRequest>(std::slice::from_raw_parts(ptr, len))
        else {
            return FfiSlice::empty();
        };
        let merged = crate::profile::profile_group::merge_profile_group_configs(
            &req.main_config,
            &req.sub_configs,
            &req.sub_tags,
        );
        serde_json::to_vec(&merged).map_or_else(|_| FfiSlice::empty(), FfiSlice::from_vec)
    })
}

#[derive(serde::Deserialize)]
#[serde(rename_all = "camelCase")]
struct NodeServersRequest {
    config_content: String,
    #[serde(default)]
    provider_contents: Vec<String>,
    #[serde(default)]
    home_dir: String,
}

#[no_mangle]
pub unsafe extern "C" fn flclash_profile_extract_node_servers(
    ptr: *const u8,
    len: usize,
) -> FfiSlice {
    guard_slice(|| {
        if ptr.is_null() || len == 0 {
            return FfiSlice::empty();
        }
        let Ok(req) =
            serde_json::from_slice::<NodeServersRequest>(std::slice::from_raw_parts(ptr, len))
        else {
            return FfiSlice::empty();
        };
        let res = crate::profile::node_server::load_node_servers(
            &req.config_content,
            &req.provider_contents,
            &req.home_dir,
        );
        serde_json::to_vec(&res).map_or_else(|_| FfiSlice::empty(), FfiSlice::from_vec)
    })
}
