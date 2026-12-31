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

fn find_closing_quote(bytes: &[u8], quote: u8) -> Option<usize> {
    let mut i = 1usize;
    while i < bytes.len() {
        if quote == b'"' && bytes[i] == b'\\' {
            i += if i + 1 < bytes.len() { 2 } else { 1 };
            continue;
        }
        if bytes[i] == quote {
            if quote == b'\'' && i + 1 < bytes.len() && bytes[i + 1] == b'\'' {
                i += 2;
                continue;
            }
            return Some(i);
        }
        i += 1;
    }
    None
}

fn unquote_scalar(raw: &str) -> &str {
    let mut s = raw.trim();
    if s.starts_with('#') {
        return "";
    }
    let bytes = s.as_bytes();
    let search_from = if bytes.first().is_some_and(|&b| b == b'\'' || b == b'"') {
        find_closing_quote(bytes, bytes[0]).map_or(0, |end| end + 1)
    } else {
        0
    };
    if let Some(rel) = s[search_from..].find(" #") {
        s = s[..search_from + rel].trim_end();
    }
    let bytes = s.as_bytes();
    if bytes.len() >= 2
        && (bytes[0] == b'\'' || bytes[0] == b'"')
        && find_closing_quote(bytes, bytes[0]) == Some(bytes.len() - 1)
    {
        &s[1..s.len() - 1]
    } else {
        s
    }
}

fn normalize_key(key: &str) -> String {
    unquote_scalar(key).trim().to_ascii_lowercase()
}

fn find_matching_flow_end(rest: &str) -> Option<usize> {
    let bytes = rest.as_bytes();
    let mut depth = 0usize;
    let mut in_single = false;
    let mut in_double = false;
    let mut i = 0usize;
    while i < bytes.len() {
        if in_double && bytes[i] == b'\\' {
            i += if i + 1 < bytes.len() { 2 } else { 1 };
            continue;
        }
        match bytes[i] {
            b'\'' if !in_double => in_single = !in_single,
            b'"' if !in_single => in_double = !in_double,
            b'{' if !in_single && !in_double => depth += 1,
            b'}' if !in_single && !in_double => {
                depth = depth.saturating_sub(1);
                if depth == 0 {
                    return Some(i);
                }
            }
            _ => {}
        }
        i += 1;
    }
    None
}

fn extract_flow_type(line: &str) -> Option<String> {
    let mut rest = line.trim();
    if rest.starts_with('-') {
        rest = rest[1..].trim_start();
    }
    if !rest.starts_with('{') {
        return None;
    }
    let end_brace = find_matching_flow_end(rest)?;
    let body = &rest[1..end_brace];
    let mut in_single = false;
    let mut in_double = false;
    let mut brace_depth = 0usize;
    let mut bracket_depth = 0usize;
    let mut start = 0usize;
    let bytes = body.as_bytes();
    let mut i = 0usize;
    while i <= bytes.len() {
        let is_sep = i == bytes.len()
            || (bytes[i] == b','
                && !in_single
                && !in_double
                && brace_depth == 0
                && bracket_depth == 0);
        if i < bytes.len() {
            if in_double && bytes[i] == b'\\' {
                i += if i + 1 < bytes.len() { 2 } else { 1 };
                continue;
            }
            match bytes[i] {
                b'\'' if !in_double => in_single = !in_single,
                b'"' if !in_single => in_double = !in_double,
                b'{' if !in_single && !in_double => brace_depth += 1,
                b'}' if !in_single && !in_double => brace_depth = brace_depth.saturating_sub(1),
                b'[' if !in_single && !in_double => bracket_depth += 1,
                b']' if !in_single && !in_double => {
                    bracket_depth = bracket_depth.saturating_sub(1);
                }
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
        i += 1;
    }
    None
}

pub fn scan_provider_yaml_types<R: BufRead>(reader: R, counts: &mut HashMap<String, usize>) {
    let mut in_proxies = false;
    let mut proxies_indent = 0usize;
    let mut item_indent: Option<usize> = None;
    let mut field_indent: Option<usize> = None;
    let mut first_line = true;

    for line_res in reader.lines() {
        let Ok(raw_line) = line_res else {
            break;
        };
        let mut line = raw_line.trim_end_matches('\r');
        if first_line {
            line = line.strip_prefix('\u{FEFF}').unwrap_or(line);
            first_line = false;
        }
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
                            field_indent = None;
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
            if let Some(prev_item) = item_indent {
                if indent > prev_item {
                    continue;
                }
            }
            item_indent = Some(indent);
            field_indent = None;
            if let Some(proto) = extract_flow_type(trimmed) {
                *counts.entry(proto).or_insert(0) += 1;
                continue;
            }
            let after_dash = trimmed[1..].trim_start();
            if !after_dash.is_empty() {
                field_indent = Some(line.len() - after_dash.len());
                if let Some((k, v)) = after_dash.split_once(':') {
                    if normalize_key(k) == "type" {
                        let val = unquote_scalar(v).trim().to_ascii_lowercase();
                        if !val.is_empty() {
                            *counts.entry(val).or_insert(0) += 1;
                        }
                    }
                }
            }
            continue;
        }
        if let Some(base_indent) = item_indent {
            if indent > base_indent {
                let expected = *field_indent.get_or_insert(indent);
                if indent == expected {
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
        let yaml = "\u{FEFF}\
proxies:
  - name: hk1
    type: ss # shadowsocks
    server: 1.2.3.4
    plugin-opts:
      mode: websocket
      type: nested-ignored
  - { name: \"us\\\"1,x\", plugin-opts: { type: \"flow-nested\" }, type: \"vless\", port: 443 } # {trailing}
  - type: 'trojan' # trailing comment
    name: jp1
  - name: sg1
    type: \"hy #2\" # inline comment
proxy-groups:
  - name: auto
    type: select
";
        let mut counts = HashMap::new();
        scan_provider_yaml_types(Cursor::new(yaml.as_bytes()), &mut counts);
        assert_eq!(counts.get("ss"), Some(&1));
        assert_eq!(counts.get("vless"), Some(&1));
        assert_eq!(counts.get("trojan"), Some(&1));
        assert_eq!(counts.get("hy #2"), Some(&1));
        assert_eq!(counts.get("nested-ignored"), None);
        assert_eq!(counts.get("select"), None);
    }
}
