use crate::ffi_md5::md5_hex;
use serde::{Deserialize, Serialize};
use std::collections::HashMap;
use std::fs::File;
use std::io::{BufRead, BufReader};
use std::path::{Path, PathBuf};

#[derive(Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ProviderCacheEntry {
    pub name: String,
    #[serde(default)]
    pub url: String,
    #[serde(default)]
    pub raw_path: Option<String>,
}

#[derive(Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ProviderCacheCountRequest {
    pub providers_dir_path: String,
    pub providers: Vec<ProviderCacheEntry>,
}

#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct ProviderCacheCountResponse {
    pub counts: HashMap<String, usize>,
    pub uncached_count: usize,
}

fn resolve_cache_file(dir: &Path, entry: &ProviderCacheEntry) -> Option<PathBuf> {
    let url = entry.url.trim();
    let key = if !url.is_empty() {
        format!("{}@{url}", entry.name)
    } else {
        format!("proxy-providers/{}", entry.name)
    };
    let primary = dir.join(md5_hex(key.as_bytes()));
    if primary.is_file() {
        return Some(primary);
    }
    if !url.is_empty() {
        let legacy = dir.join(md5_hex(url.as_bytes()));
        if legacy.is_file() {
            return Some(legacy);
        }
    }
    if let Some(raw) = entry.raw_path.as_deref() {
        let trimmed = raw.trim();
        let path = Path::new(trimmed);
        if !trimmed.is_empty() && path.is_absolute() && path.is_file() {
            return Some(path.to_path_buf());
        }
    }
    None
}

fn unquote_scalar(raw: &str) -> &str {
    let mut s = raw.trim();
    if let Some(pos) = s.find(" #") {
        s = s[..pos].trim_end();
    }
    if s.starts_with('#') {
        return "";
    }
    if s.len() >= 2
        && ((s.starts_with('\'') && s.ends_with('\'')) || (s.starts_with('"') && s.ends_with('"')))
    {
        &s[1..s.len() - 1]
    } else {
        s
    }
}

fn normalize_key(key: &str) -> String {
    unquote_scalar(key).trim().to_ascii_lowercase()
}

fn extract_flow_type(line: &str) -> Option<String> {
    let mut rest = line.trim();
    if rest.starts_with('-') {
        rest = rest[1..].trim_start();
    }
    if !rest.starts_with('{') {
        return None;
    }
    let body = rest.trim_start_matches('{').trim_end_matches('}');
    let mut in_single = false;
    let mut in_double = false;
    let mut start = 0usize;
    let bytes = body.as_bytes();
    for i in 0..=bytes.len() {
        let is_sep = i == bytes.len() || (bytes[i] == b',' && !in_single && !in_double);
        if i < bytes.len() {
            match bytes[i] {
                b'\'' if !in_double => in_single = !in_single,
                b'"' if !in_single => in_double = !in_double,
                b'\\' if in_double && i + 1 < bytes.len() => continue,
                _ => {}
            }
        }
        if is_sep {
            let part = body[start..i].trim();
            start = i + 1;
            if let Some((k, v)) = part.split_once(':') {
                if normalize_key(k) == "type" {
                    let val = unquote_scalar(v).trim().to_ascii_lowercase();
                    if !val.is_empty() {
                        return Some(val);
                    }
                }
            }
        }
    }
    None
}

pub fn scan_provider_yaml_types<R: BufRead>(reader: R, counts: &mut HashMap<String, usize>) {
    let mut in_proxies = false;
    let mut proxies_indent = 0usize;
    let mut item_indent: Option<usize> = None;

    for line_res in reader.lines() {
        let Ok(raw_line) = line_res else {
            break;
        };
        let line = raw_line.trim_end_matches('\r');
        let trimmed = line.trim_start_matches(' ');
        if trimmed.is_empty() || trimmed.starts_with('#') {
            continue;
        }
        let indent = line.len() - trimmed.len();
        if !in_proxies {
            if indent == 0 {
                if let Some((k, v)) = trimmed.split_once(':') {
                    if normalize_key(k) == "proxies" {
                        let rest = unquote_scalar(v);
                        if rest.is_empty() {
                            in_proxies = true;
                            proxies_indent = indent;
                            item_indent = None;
                        }
                    }
                }
            }
            continue;
        }
        if indent <= proxies_indent && !trimmed.starts_with('-') {
            break;
        }
        if trimmed.starts_with('-')
            && (trimmed.len() == 1
                || trimmed.as_bytes()[1] == b' '
                || trimmed.as_bytes()[1] == b'\t')
        {
            item_indent = Some(indent);
            if let Some(proto) = extract_flow_type(trimmed) {
                *counts.entry(proto).or_insert(0) += 1;
                continue;
            }
            let after_dash = trimmed[1..].trim_start();
            if let Some((k, v)) = after_dash.split_once(':') {
                if normalize_key(k) == "type" {
                    let val = unquote_scalar(v).trim().to_ascii_lowercase();
                    if !val.is_empty() {
                        *counts.entry(val).or_insert(0) += 1;
                    }
                }
            }
            continue;
        }
        if let Some(base_indent) = item_indent {
            if indent > base_indent {
                if let Some((k, v)) = trimmed.split_once(':') {
                    if normalize_key(k) == "type" {
                        let val = unquote_scalar(v).trim().to_ascii_lowercase();
                        if !val.is_empty() {
                            *counts.entry(val).or_insert(0) += 1;
                        }
                    }
                }
            }
        }
    }
}

pub fn count_provider_caches(req: &ProviderCacheCountRequest) -> ProviderCacheCountResponse {
    let dir = Path::new(&req.providers_dir_path);
    let mut counts = HashMap::new();
    let mut uncached_count = 0usize;
    for entry in &req.providers {
        let Some(file_path) = resolve_cache_file(dir, entry) else {
            uncached_count += 1;
            continue;
        };
        let Ok(file) = File::open(&file_path) else {
            uncached_count += 1;
            continue;
        };
        scan_provider_yaml_types(BufReader::new(file), &mut counts);
    }
    ProviderCacheCountResponse {
        counts,
        uncached_count,
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::io::Cursor;

    #[test]
    fn streams_block_and_flow_proxies_without_ast() {
        let yaml = "\
proxies:
  - name: hk1
    type: ss # shadowsocks
    server: 1.2.3.4
  - { name: \"us1\", type: \"vless\", port: 443 }
  - type: 'trojan'
    name: jp1
proxy-groups:
  - name: auto
    type: select
";
        let mut counts = HashMap::new();
        scan_provider_yaml_types(Cursor::new(yaml.as_bytes()), &mut counts);
        assert_eq!(counts.get("ss"), Some(&1));
        assert_eq!(counts.get("vless"), Some(&1));
        assert_eq!(counts.get("trojan"), Some(&1));
        assert_eq!(counts.get("select"), None);
    }
}
