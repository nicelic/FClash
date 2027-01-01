use serde::{Deserialize, Serialize};
use std::collections::HashSet;
use std::net::IpAddr;
use std::str::FromStr;

pub const NODE_REGION_MAX_IPS: usize = 20;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum IpCategory {
    Public,
    Lan,
    Tun,
}

pub fn normalize_ip_input(raw_ip: &str) -> String {
    let clean = raw_ip.trim();
    if let Some(after_open) = clean.strip_prefix('[') {
        if let Some(close) = after_open.find(']') {
            return after_open[..close].to_string();
        }
    } else if clean.contains(':') && !clean.contains("::") {
        if let Some((host, port)) = clean.split_once(':') {
            if !port.contains(':') && port.parse::<u16>().is_ok() {
                return host.to_string();
            }
        }
    }
    clean.to_string()
}

fn unwrap_v4_mapped(addr: IpAddr) -> IpAddr {
    match addr {
        IpAddr::V6(v6) => match v6.to_ipv4_mapped() {
            Some(v4) => IpAddr::V4(v4),
            None => IpAddr::V6(v6),
        },
        v4 => v4,
    }
}

pub fn is_tun_ip(ip: &str) -> bool {
    let trimmed = ip.trim();
    let Ok(addr) = IpAddr::from_str(trimmed) else {
        return false;
    };
    match unwrap_v4_mapped(addr) {
        IpAddr::V4(v4) => {
            let [p0, p1, p2, _] = v4.octets();
            (p0 == 198 && p1 == 51 && p2 == 100) || (p0 == 198 && (p1 == 18 || p1 == 19))
        }
        IpAddr::V6(_) => trimmed.to_ascii_lowercase().starts_with("fdfe:dcba:9876:"),
    }
}

pub fn is_private_or_reserved_ip(ip: &str) -> bool {
    let trimmed = ip.trim();
    let Ok(raw_addr) = IpAddr::from_str(trimmed) else {
        return false;
    };
    let addr = unwrap_v4_mapped(raw_addr);
    if addr.is_loopback() || addr.is_multicast() {
        return true;
    }
    match addr {
        IpAddr::V4(v4) => {
            if v4.is_link_local() {
                return true;
            }
            let [p0, p1, p2, _] = v4.octets();
            if p0 == 0 || p0 == 10 || p0 == 127 || p0 >= 224 {
                return true;
            }
            if p0 == 100 && (64..=127).contains(&p1) {
                return true;
            }
            if p0 == 169 && p1 == 254 {
                return true;
            }
            if p0 == 172 && (16..=31).contains(&p1) {
                return true;
            }
            if p0 == 192
                && (p1 == 168 || (p1 == 0 && (p2 == 0 || p2 == 2)) || (p1 == 88 && p2 == 99))
            {
                return true;
            }
            if p0 == 198 && (p1 == 18 || p1 == 19 || (p1 == 51 && p2 == 100)) {
                return true;
            }
            p0 == 203 && p1 == 0 && p2 == 113
        }
        IpAddr::V6(v6) => {
            if v6.is_unspecified() || v6.is_loopback() {
                return true;
            }
            let segs = v6.segments();
            (segs[0] & 0xfe00) == 0xfc00
                || (segs[0] & 0xffc0) == 0xfe80
                || (segs[0] & 0xff00) == 0xff00
                || (segs[0] == 0x2001 && segs[1] == 0x0db8)
        }
    }
}

pub fn classify_ip(ip: &str) -> IpCategory {
    let clean = ip.trim();
    if IpAddr::from_str(clean).is_err() {
        return IpCategory::Public;
    }
    if is_tun_ip(clean) {
        return IpCategory::Tun;
    }
    if is_private_or_reserved_ip(clean) {
        return IpCategory::Lan;
    }
    IpCategory::Public
}

pub fn normalize_public_ip(raw: &str) -> Option<String> {
    let clean = normalize_ip_input(raw);
    let addr = IpAddr::from_str(&clean).ok()?;
    if is_tun_ip(&clean) || is_private_or_reserved_ip(&clean) {
        return None;
    }
    Some(addr.to_string().to_ascii_lowercase())
}

pub fn canonical_public_ip_key(ip: &str) -> Option<String> {
    let addr = unwrap_v4_mapped(IpAddr::from_str(ip.trim()).ok()?);
    if is_tun_ip(&addr.to_string()) || is_private_or_reserved_ip(&addr.to_string()) {
        return None;
    }
    let mut out = String::new();
    let bytes: &[u8] = match &addr {
        IpAddr::V4(v4) => &v4.octets(),
        IpAddr::V6(v6) => &v6.octets(),
    };
    const HEX: &[u8; 16] = b"0123456789abcdef";
    for &b in bytes {
        out.push(HEX[(b >> 4) as usize] as char);
        out.push(HEX[(b & 0x0f) as usize] as char);
    }
    Some(out)
}

fn is_taiwan_text(text: Option<&str>) -> bool {
    let Some(t) = text.map(str::trim).filter(|s| !s.is_empty()) else {
        return false;
    };
    let lower = t.to_ascii_lowercase();
    if matches!(
        lower.as_str(),
        "tw" | "twn"
            | "taiwan"
            | "taiwan (china)"
            | "taiwan, china"
            | "taiwan, province of china"
            | "republic of china"
            | "republic of china (taiwan)"
            | "taiwan (roc)"
            | "taiwan, roc"
            | "roc"
    ) {
        return true;
    }
    t.contains("中华民国")
        || t.contains("中華民國")
        || t.contains("台湾")
        || t.contains("台灣")
        || t.contains("臺灣")
}

fn is_alpha2(code: &str) -> bool {
    code.len() == 2 && code.bytes().all(|b| b.is_ascii_uppercase())
}

pub fn normalize_country_code(
    country_code: &str,
    country: Option<&str>,
    province: Option<&str>,
) -> String {
    let clean = country_code.trim().to_ascii_uppercase();
    if is_alpha2(&clean) {
        if clean == "CN" {
            if is_taiwan_text(province) || is_taiwan_text(country) {
                return "TW".to_string();
            }
            if province == Some("香港") || country == Some("香港") {
                return "HK".to_string();
            }
            if matches!(province, Some("澳门" | "澳門")) || matches!(country, Some("澳门" | "澳門"))
            {
                return "MO".to_string();
            }
        }
        return clean;
    }
    if is_taiwan_text(Some(&clean)) || is_taiwan_text(country) || is_taiwan_text(province) {
        return "TW".to_string();
    }
    if matches!(clean.as_str(), "HK" | "HKG") || country == Some("香港") || province == Some("香港")
    {
        return "HK".to_string();
    }
    if matches!(clean.as_str(), "MO" | "MAC" | "MFM")
        || matches!(country, Some("澳门" | "澳門"))
        || matches!(province, Some("澳门" | "澳門"))
    {
        return "MO".to_string();
    }
    clean
}

pub fn normalize_region_code(raw: Option<&str>) -> Option<String> {
    let code = normalize_country_code(raw.unwrap_or(""), None, None);
    if is_alpha2(&code) && code != "XX" && code != "ZZ" {
        Some(code)
    } else {
        None
    }
}

pub fn merge_node_ips(existing: &[String], incoming: &[String], max_ips: usize) -> Vec<String> {
    let cap = if max_ips == 0 {
        NODE_REGION_MAX_IPS
    } else {
        max_ips
    };
    let mut seen = HashSet::new();
    let mut result = Vec::new();
    for raw in incoming.iter().chain(existing.iter()) {
        if result.len() >= cap {
            break;
        }
        let Some(ip) = normalize_public_ip(raw) else {
            continue;
        };
        let Some(key) = canonical_public_ip_key(&ip) else {
            continue;
        };
        if seen.insert(key) {
            result.push(ip);
        }
    }
    result
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn classifies_ips_and_normalizes_regions() {
        assert_eq!(normalize_ip_input("[2606:4700::1]:443"), "2606:4700::1");
        assert_eq!(normalize_ip_input("1.1.1.1:8080"), "1.1.1.1");
        assert_eq!(classify_ip("198.18.0.1"), IpCategory::Tun);
        assert_eq!(classify_ip("192.168.1.2"), IpCategory::Lan);
        assert_eq!(classify_ip("1.1.1.1"), IpCategory::Public);
        assert_eq!(normalize_country_code("CN", None, Some("香港")), "HK");
        assert_eq!(normalize_region_code(Some("XX")), None);
        assert_eq!(normalize_region_code(Some("jp")).as_deref(), Some("JP"));

        let merged = merge_node_ips(
            &["1.1.1.1".into(), "192.168.0.1".into()],
            &["8.8.8.8".into(), "::ffff:1.1.1.1".into()],
            5,
        );
        assert_eq!(merged, vec!["8.8.8.8", "::ffff:1.1.1.1"]);
        assert!(is_private_or_reserved_ip("::ffff:192.168.1.1"));
        assert!(is_tun_ip("::ffff:198.18.0.1"));
        assert_eq!(normalize_public_ip("::ffff:192.168.1.1"), None);
        assert_eq!(
            canonical_public_ip_key("::ffff:1.1.1.1"),
            canonical_public_ip_key("1.1.1.1")
        );
    }
}
