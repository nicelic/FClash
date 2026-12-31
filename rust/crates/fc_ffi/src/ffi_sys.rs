use crate::ffi_common::FfiSlice;
use serde::Serialize;
use std::collections::HashMap;

#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct DefaultRouteEntry {
    pub interface_name: String,
    pub gateway: String,
    pub metric: i32,
}

/// Checks process liveness without spawning a subprocess.
/// Returns 1 if alive (non-zombie), 0 if dead or zombie.
pub fn is_process_alive(pid: i32) -> bool {
    if pid <= 0 {
        return false;
    }
    #[cfg(target_os = "macos")]
    {
        macos_process_alive(pid)
    }
    #[cfg(all(unix, not(target_os = "macos")))]
    {
        linux_process_alive(pid)
    }
    #[cfg(not(unix))]
    {
        false
    }
}

#[cfg(all(unix, not(target_os = "macos")))]
fn linux_process_alive(pid: i32) -> bool {
    let path = format!("/proc/{pid}/stat");
    let Ok(stat) = std::fs::read_to_string(path) else {
        return false;
    };
    let Some(pos) = stat.rfind(')') else {
        return false;
    };
    let state = stat[pos + 1..].trim_start();
    match state.as_bytes().first() {
        Some(&b'Z') | Some(&b'X') | None => false,
        Some(_) => true,
    }
}

#[cfg(target_os = "macos")]
fn macos_process_alive(pid: i32) -> bool {
    extern "C" {
        fn proc_pidinfo(
            pid: libc::c_int,
            flavor: libc::c_int,
            arg: u64,
            buffer: *mut libc::c_void,
            buffersize: libc::c_int,
        ) -> libc::c_int;
    }
    // SAFETY: kill(pid, 0) only probes existence and permission.
    let rc = unsafe { libc::kill(pid, 0) };
    if rc != 0 {
        let err = std::io::Error::last_os_error().raw_os_error();
        return err == Some(libc::EPERM);
    }
    // PROC_PIDTBSDINFO (flavor 3) writes struct proc_bsdinfo (136 bytes on Darwin);
    // pbi_status sits at byte offset 4, and SZOMB == 5.
    const PROC_PIDTBSDINFO: libc::c_int = 3;
    const PROC_BSDINFO_SIZE: usize = 136;
    const SZOMB: u32 = 5;
    let mut buf = [0u8; PROC_BSDINFO_SIZE];
    let n = unsafe {
        proc_pidinfo(
            pid,
            PROC_PIDTBSDINFO,
            0,
            buf.as_mut_ptr() as *mut libc::c_void,
            PROC_BSDINFO_SIZE as libc::c_int,
        )
    };
    if n < 8 {
        return true;
    }
    let status = u32::from_ne_bytes([buf[4], buf[5], buf[6], buf[7]]);
    status != SZOMB
}

pub fn parse_proc_net_route(content: &str) -> Vec<DefaultRouteEntry> {
    let mut routes = Vec::new();
    for line in content.lines().skip(1) {
        let mut fields = line.split_whitespace();
        let Some(iface) = fields.next() else {
            continue;
        };
        let Some(dest) = fields.next() else {
            continue;
        };
        let Some(gateway_hex) = fields.next() else {
            continue;
        };
        let Some(flags_hex) = fields.next() else {
            continue;
        };
        let _refcnt = fields.next();
        let _use = fields.next();
        let metric_str = fields.next().unwrap_or("0");
        let Some(mask) = fields.next() else {
            continue;
        };
        if dest != "00000000" || mask != "00000000" {
            continue;
        }
        let Ok(flags) = u32::from_str_radix(flags_hex, 16) else {
            continue;
        };
        if flags & 0x1 == 0 {
            continue;
        }
        let gateway = u32::from_str_radix(gateway_hex, 16)
            .ok()
            .filter(|&v| v != 0)
            .map(|v| {
                let b = v.to_ne_bytes();
                format!("{}.{}.{}.{}", b[0], b[1], b[2], b[3])
            })
            .unwrap_or_default();
        let metric = metric_str.parse::<i32>().unwrap_or(0);
        routes.push(DefaultRouteEntry {
            interface_name: iface.to_string(),
            gateway,
            metric,
        });
    }
    routes.sort_by_key(|r| r.metric);
    routes
}

#[cfg(target_os = "macos")]
fn macos_default_routes() -> Vec<DefaultRouteEntry> {
    const CTL_NET: libc::c_int = 4;
    const PF_ROUTE: libc::c_int = 17;
    const NET_RT_FLAGS: libc::c_int = 2;
    const RTF_GATEWAY: libc::c_int = 0x2;
    const RTAX_DST: u32 = 0;
    const RTAX_GATEWAY: u32 = 1;
    const RTAX_NETMASK: u32 = 2;
    const RTA_DST: i32 = 1 << RTAX_DST;
    const RTA_GATEWAY: i32 = 1 << RTAX_GATEWAY;
    const RTA_NETMASK: i32 = 1 << RTAX_NETMASK;

    let mut mib: [libc::c_int; 6] = [
        CTL_NET,
        PF_ROUTE,
        0,
        libc::AF_INET,
        NET_RT_FLAGS,
        RTF_GATEWAY,
    ];
    let mut len: usize = 0;
    if unsafe {
        libc::sysctl(
            mib.as_mut_ptr(),
            6,
            std::ptr::null_mut(),
            &mut len,
            std::ptr::null_mut(),
            0,
        )
    } != 0
        || len == 0
    {
        return Vec::new();
    }
    let mut buf = vec![0u8; len];
    if unsafe {
        libc::sysctl(
            mib.as_mut_ptr(),
            6,
            buf.as_mut_ptr() as *mut libc::c_void,
            &mut len,
            std::ptr::null_mut(),
            0,
        )
    } != 0
    {
        return Vec::new();
    }
    buf.truncate(len);

    let mut routes = Vec::new();
    let mut offset = 0usize;
    while offset + 4 <= buf.len() {
        let msg_len = u16::from_ne_bytes([buf[offset], buf[offset + 1]]) as usize;
        if msg_len < 92 || offset + msg_len > buf.len() {
            break;
        }
        let msg = &buf[offset..offset + msg_len];
        offset += msg_len;
        let if_index = u16::from_ne_bytes([msg[4], msg[5]]) as u32;
        let addrs = i32::from_ne_bytes([msg[12], msg[13], msg[14], msg[15]]);
        if addrs & (RTA_DST | RTA_GATEWAY) != (RTA_DST | RTA_GATEWAY) {
            continue;
        }
        // Darwin struct rt_msghdr is 92 bytes (sizeof(rt_msghdr) on 64-bit macOS).
        let mut cursor = 92usize;
        let mut dst_zero = false;
        let mut mask_zero = (addrs & RTA_NETMASK) == 0;
        let mut gateway = String::new();
        for bit in 0..8 {
            if addrs & (1 << bit) == 0 {
                continue;
            }
            if cursor + 2 > msg.len() {
                break;
            }
            let sa_len = msg[cursor] as usize;
            let sa_family = msg[cursor + 1] as i32;
            let step = if sa_len == 0 { 4 } else { (sa_len + 3) & !3 };
            if cursor + step > msg.len() {
                break;
            }
            let sa = &msg[cursor..cursor + sa_len.min(step)];
            if bit == RTAX_DST {
                dst_zero = sa_len == 0
                    || (sa_family == libc::AF_INET && sa.len() >= 8 && sa[4..8] == [0, 0, 0, 0]);
            } else if bit == RTAX_NETMASK {
                mask_zero =
                    sa_len == 0 || (sa.len() >= 8 && sa[4..8] == [0, 0, 0, 0]) || sa.len() <= 4;
            } else if bit == RTAX_GATEWAY && sa_family == libc::AF_INET && sa.len() >= 8 {
                gateway = format!("{}.{}.{}.{}", sa[4], sa[5], sa[6], sa[7]);
            }
            cursor += step;
        }
        if !dst_zero || !mask_zero || if_index == 0 {
            continue;
        }
        let mut name_buf = [0u8; 32];
        let name_ptr =
            unsafe { libc::if_indextoname(if_index, name_buf.as_mut_ptr() as *mut libc::c_char) };
        if name_ptr.is_null() {
            continue;
        }
        let cstr = unsafe { std::ffi::CStr::from_ptr(name_ptr) };
        let iface = cstr.to_string_lossy().into_owned();
        if !iface.is_empty() {
            routes.push(DefaultRouteEntry {
                interface_name: iface,
                gateway,
                metric: routes.len() as i32,
            });
        }
    }
    routes
}

pub fn read_default_routes() -> Vec<DefaultRouteEntry> {
    #[cfg(target_os = "macos")]
    {
        macos_default_routes()
    }
    #[cfg(target_os = "linux")]
    {
        std::fs::read_to_string("/proc/net/route")
            .map(|content| parse_proc_net_route(&content))
            .unwrap_or_default()
    }
    #[cfg(not(any(target_os = "macos", target_os = "linux")))]
    {
        Vec::new()
    }
}

fn strip_xml_comments(xml: &str) -> String {
    if !xml.contains("<!--") {
        return xml.to_string();
    }
    let bytes = xml.as_bytes();
    let mut out = String::with_capacity(xml.len());
    let mut i = 0usize;
    while let Some(rel) = memchr::memmem::find(&bytes[i..], b"<!--") {
        let start = i + rel;
        out.push_str(&xml[i..start]);
        let after_open = start + 4;
        if let Some(close_rel) = memchr::memmem::find(&bytes[after_open..], b"-->") {
            i = after_open + close_rel + 3;
        } else {
            return out;
        }
    }
    out.push_str(&xml[i..]);
    out
}

pub fn parse_android_fonts_xml(xml: &str) -> Vec<String> {
    let stripped = strip_xml_comments(xml);
    let bytes = stripped.as_bytes();
    let mut unique: HashMap<String, String> = HashMap::new();
    let mut i = 0usize;
    while let Some(rel) = memchr::memmem::find(&bytes[i..], b"<family") {
        let start = i + rel + 7;
        if start >= bytes.len() {
            break;
        }
        let next_b = bytes[start];
        if !next_b.is_ascii_whitespace() && next_b != b'>' && next_b != b'/' {
            i = start;
            continue;
        }
        let Some(end_rel) = memchr::memchr(b'>', &bytes[start..]) else {
            break;
        };
        let tag = &stripped[start..start + end_rel];
        i = start + end_rel + 1;
        if let Some(name) = extract_name_attr(tag) {
            let trimmed = name.trim();
            if !trimmed.is_empty() && !trimmed.starts_with('.') {
                unique
                    .entry(trimmed.to_ascii_lowercase())
                    .or_insert_with(|| trimmed.to_string());
            }
        }
    }
    let mut out: Vec<String> = unique.into_values().collect();
    out.sort_by_key(|a| a.to_ascii_lowercase());
    out
}

fn extract_name_attr(tag_attrs: &str) -> Option<&str> {
    let bytes = tag_attrs.as_bytes();
    let mut pos = 0usize;
    while let Some(rel) = memchr::memmem::find(&bytes[pos..], b"name=\"") {
        let idx = pos + rel;
        let preceded_by_boundary = idx == 0 || bytes[idx - 1].is_ascii_whitespace();
        if !preceded_by_boundary {
            pos = idx + 6;
            continue;
        }
        let val_start = idx + 6;
        let val_end = memchr::memchr(b'"', &bytes[val_start..])?;
        return Some(&tag_attrs[val_start..val_start + val_end]);
    }
    None
}

#[no_mangle]
pub extern "C" fn flclash_process_alive(pid: i32) -> i32 {
    crate::panic_guard::guard_i32(0, || i32::from(is_process_alive(pid)))
}

#[no_mangle]
pub extern "C" fn flclash_default_routes() -> FfiSlice {
    crate::panic_guard::guard_slice(|| match serde_json::to_vec(&read_default_routes()) {
        Ok(encoded) => FfiSlice::from_vec(encoded),
        Err(_) => FfiSlice::empty(),
    })
}

#[no_mangle]
pub unsafe extern "C" fn flclash_parse_android_fonts_xml(ptr: *const u8, len: usize) -> FfiSlice {
    crate::panic_guard::guard_slice(|| {
        if ptr.is_null() || len == 0 {
            return FfiSlice::empty();
        }
        let Ok(xml) = std::str::from_utf8(std::slice::from_raw_parts(ptr, len)) else {
            return FfiSlice::empty();
        };
        let fonts = parse_android_fonts_xml(xml);
        match serde_json::to_vec(&fonts) {
            Ok(encoded) => FfiSlice::from_vec(encoded),
            Err(_) => FfiSlice::empty(),
        }
    })
}

#[derive(serde::Deserialize)]
struct MatchIconsRequest {
    names: Vec<String>,
    target: String,
}

fn file_stem(name: &str) -> &str {
    name.rfind('.')
        .filter(|&dot| dot > 0)
        .map_or(name, |dot| &name[..dot])
}

fn compact_icon_name(value: &str) -> String {
    value
        .bytes()
        .filter_map(|b| {
            let lower = b.to_ascii_lowercase();
            lower.is_ascii_alphanumeric().then_some(lower as char)
        })
        .collect()
}

pub fn match_icon_names(names: &[String], target: &str) -> Vec<(u32, u32, u32)> {
    let compact_target = compact_icon_name(target);
    if compact_target.is_empty() {
        return Vec::new();
    }
    let mut matches = Vec::new();
    for (index, name) in names.iter().enumerate() {
        let compact = compact_icon_name(file_stem(name));
        if compact.is_empty() {
            continue;
        }
        let score = if compact == compact_target {
            3u32
        } else if compact.len() >= 3 && compact_target.contains(&compact) {
            2u32
        } else if compact_target.len() >= 3 && compact.contains(&compact_target) {
            1u32
        } else {
            0u32
        };
        if score > 0 {
            matches.push((index as u32, score, compact.len() as u32));
        }
    }
    matches
}

/// Returns packed little-endian `[u32 index, u32 score, u32 length]` triples.
#[no_mangle]
pub unsafe extern "C" fn flclash_match_icon_names(ptr: *const u8, len: usize) -> FfiSlice {
    crate::panic_guard::guard_slice(|| {
        if ptr.is_null() || len == 0 {
            return FfiSlice::empty();
        }
        let Ok(req) =
            serde_json::from_slice::<MatchIconsRequest>(std::slice::from_raw_parts(ptr, len))
        else {
            return FfiSlice::empty();
        };
        let matches = match_icon_names(&req.names, &req.target);
        if matches.is_empty() {
            return FfiSlice::empty();
        }
        let mut out = Vec::with_capacity(matches.len() * 12);
        for (idx, score, length) in matches {
            out.extend_from_slice(&idx.to_le_bytes());
            out.extend_from_slice(&score.to_le_bytes());
            out.extend_from_slice(&length.to_le_bytes());
        }
        FfiSlice::from_vec(out)
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_linux_proc_net_route_defaults() {
        let table = "\
Iface\tDestination\tGateway\tFlags\tRefCnt\tUse\tMetric\tMask\tMTU\tWindow\tIRTT
eth0\t00000000\t0101A8C0\t0003\t0\t0\t100\t00000000\t0\t0\t0
wlan0\t00000000\t0100A8C0\t0003\t0\t0\t50\t00000000\t0\t0\t0
eth0\t0001A8C0\t00000000\t0001\t0\t0\t100\t00FFFFFF\t0\t0\t0
";
        let routes = parse_proc_net_route(table);
        assert_eq!(routes.len(), 2);
        assert_eq!(routes[0].interface_name, "wlan0");
        assert_eq!(routes[0].metric, 50);
        assert_eq!(routes[1].interface_name, "eth0");
    }

    #[test]
    fn parses_and_dedups_android_fonts_xml() {
        let xml = r#"
<familyset>
  <!-- <family name="Commented Out"></family> -->
  <family name="sans-serif"><font>Roboto.ttf</font></family>
  <family lang="zh-Hans" name="Noto Sans CJK SC"></family>
  <family name="SANS-SERIF"></family>
  <family name=".hidden"></family>
  <familyx name="ignored"></familyx>
</familyset>
"#;
        assert_eq!(
            parse_android_fonts_xml(xml),
            vec!["Noto Sans CJK SC", "sans-serif"]
        );
    }

    #[test]
    fn matches_icon_names_with_scores() {
        let names = vec![
            "Hong_Kong.png".to_string(),
            "hk.svg".to_string(),
            "Hong Kong Special.png".to_string(),
            "香港.png".to_string(),
            ".png".to_string(),
        ];
        assert_eq!(
            match_icon_names(&names, "hong-kong"),
            vec![(0, 3, 8), (2, 1, 15)]
        );
        assert_eq!(match_icon_names(&names, "香港"), Vec::new());
        assert_eq!(
            match_icon_names(&["net.png".to_string()], "netflix"),
            vec![(0, 2, 3)]
        );
    }

    #[cfg(unix)]
    #[test]
    fn detects_current_process_as_alive() {
        assert!(is_process_alive(std::process::id() as i32));
        assert!(!is_process_alive(-1));
    }
}
