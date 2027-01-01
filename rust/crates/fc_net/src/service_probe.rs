use crate::ip_info::{normalize_country_code, normalize_ip_input, normalize_region_code};
use serde::{Deserialize, Serialize};
use serde_json::Value;
use std::net::IpAddr;
use std::str::FromStr;

const UNKNOWN_COUNTRY_CODES: &[&str] = &["XX", "ZZ", "AA", "XA", "XB", "UN", "EU", "AP"];

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct OutboundIpSnapshot {
    pub ip: String,
    pub country_code: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub country: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub province: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub city: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub asn: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub as_name: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub isp: Option<String>,
    pub source_url: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct NodeProbeResult {
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub ip: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub country_code: Option<String>,
}

fn non_empty(value: Option<&Value>) -> Option<String> {
    value
        .and_then(Value::as_str)
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(ToString::to_string)
}

fn format_asn(value: Option<&Value>) -> Option<String> {
    if let Some(n) = value.and_then(Value::as_i64) {
        return (n > 0).then(|| format!("AS{n}"));
    }
    let text = non_empty(value)?;
    if text.bytes().all(|b| b.is_ascii_digit()) {
        return Some(format!("AS{text}"));
    }
    if let Some((asn, _)) = split_asn_and_name(Some(&Value::String(text.clone()))) {
        return Some(asn);
    }
    Some(text)
}

fn split_asn_and_name(value: Option<&Value>) -> Option<(String, Option<String>)> {
    let text = non_empty(value)?;
    let bytes = text.as_bytes();
    if bytes.len() < 3
        || !bytes[0].eq_ignore_ascii_case(&b'a')
        || !bytes[1].eq_ignore_ascii_case(&b's')
    {
        return None;
    }
    let mut i = 2usize;
    while i < bytes.len() && bytes[i].is_ascii_digit() {
        i += 1;
    }
    if i == 2 {
        return None;
    }
    let rest = text[i..].trim();
    if i < bytes.len() && !bytes[i].is_ascii_whitespace() {
        return None;
    }
    let name = (!rest.is_empty()).then(|| rest.to_string());
    Some((text[..i].to_ascii_uppercase(), name))
}

fn is_valid_country_code(code: &str) -> bool {
    code.len() == 2
        && code.bytes().all(|b| b.is_ascii_uppercase())
        && !UNKNOWN_COUNTRY_CODES.contains(&code)
}

fn is_public_ipv4_bytes(p0: u8, p1: u8) -> bool {
    if p0 == 0 || p0 == 10 || p0 == 127 || p0 >= 224 {
        return false;
    }
    if p0 == 100 && (64..=127).contains(&p1) {
        return false;
    }
    if p0 == 169 && p1 == 254 {
        return false;
    }
    if p0 == 172 && (16..=31).contains(&p1) {
        return false;
    }
    if p0 == 192 && p1 == 168 {
        return false;
    }
    true
}

pub fn is_usable_public_ip(ip: &str) -> bool {
    let Ok(addr) = IpAddr::from_str(ip.trim()) else {
        return false;
    };
    if addr.is_loopback() || addr.is_multicast() || addr.is_unspecified() {
        return false;
    }
    match addr {
        IpAddr::V4(v4) => {
            let [p0, p1, _, _] = v4.octets();
            is_public_ipv4_bytes(p0, p1)
        }
        IpAddr::V6(v6) => {
            if let Some(v4) = v6.to_ipv4_mapped() {
                let [p0, p1, _, _] = v4.octets();
                return is_public_ipv4_bytes(p0, p1);
            }
            let segs = v6.segments();
            (segs[0] & 0xfe00) != 0xfc00
                && (segs[0] & 0xffc0) != 0xfe80
                && (segs[0] & 0xff00) != 0xff00
        }
    }
}

pub fn normalize_outbound_public_ip(raw: &str) -> Option<String> {
    let trimmed = normalize_ip_input(raw).to_ascii_lowercase();
    if trimmed.is_empty() || !is_usable_public_ip(&trimmed) {
        return None;
    }
    Some(trimmed)
}

pub fn canonical_outbound_ip_key(raw: &str) -> Option<String> {
    let trimmed = raw.trim();
    if !is_usable_public_ip(trimmed) {
        return None;
    }
    let addr = IpAddr::from_str(trimmed).ok()?;
    let bytes: Vec<u8> = match addr {
        IpAddr::V4(v4) => v4.octets().to_vec(),
        IpAddr::V6(v6) => match v6.to_ipv4_mapped() {
            Some(v4) => v4.octets().to_vec(),
            None => v6.octets().to_vec(),
        },
    };
    const HEX: &[u8; 16] = b"0123456789abcdef";
    let mut out = String::with_capacity(bytes.len() * 2);
    for b in bytes {
        out.push(HEX[(b >> 4) as usize] as char);
        out.push(HEX[(b & 0x0f) as usize] as char);
    }
    Some(out)
}

pub fn merge_node_ips(existing: &[String], incoming: &[String], max_ips: usize) -> Vec<String> {
    let cap = if max_ips == 0 {
        crate::ip_info::NODE_REGION_MAX_IPS
    } else {
        max_ips
    };
    let mut seen = std::collections::HashSet::new();
    let mut result = Vec::new();
    for raw in incoming.iter().chain(existing.iter()) {
        if result.len() >= cap {
            break;
        }
        let Some(ip) = normalize_outbound_public_ip(raw) else {
            continue;
        };
        let Some(key) = canonical_outbound_ip_key(&ip) else {
            continue;
        };
        if seen.insert(key) {
            result.push(ip);
        }
    }
    result
}

fn parse_cloudflare_trace(body: &str, url: &str) -> Option<OutboundIpSnapshot> {
    let mut ip: Option<String> = None;
    let mut loc: Option<String> = None;
    for line in body.lines() {
        let trimmed = line.trim();
        if let Some(v) = trimmed.strip_prefix("ip=") {
            let clean = v.trim();
            if !clean.is_empty() {
                ip = Some(clean.to_string());
            }
        } else if let Some(v) = trimmed.strip_prefix("loc=") {
            let clean = v.trim();
            if !clean.is_empty() {
                loc = Some(clean.to_string());
            }
        }
    }
    Some(OutboundIpSnapshot {
        ip: ip?,
        country_code: loc?.to_ascii_uppercase(),
        country: None,
        province: None,
        city: None,
        asn: None,
        as_name: None,
        isp: None,
        source_url: url.to_string(),
    })
}

fn parse_myip_ipip_net(body: &str, url: &str) -> Option<OutboundIpSnapshot> {
    let ip_pos = body.find("IP")?;
    let after_ip = &body[ip_pos + 2..];
    let after_colon = after_ip
        .strip_prefix('：')
        .or_else(|| after_ip.strip_prefix(':'))?
        .trim_start();
    let ip_end = after_colon
        .find(|c: char| !c.is_ascii_hexdigit() && c != '.' && c != ':')
        .unwrap_or(after_colon.len());
    let ip = after_colon[..ip_end].trim();
    if ip.is_empty() {
        return None;
    }
    let from_pos = after_colon.find("来自于")?;
    let after_from = &after_colon[from_pos + "来自于".len()..];
    let loc_raw = after_from
        .strip_prefix('：')
        .or_else(|| after_from.strip_prefix(':'))?
        .lines()
        .next()?
        .trim();
    let parts: Vec<&str> = loc_raw.split_whitespace().collect();
    let country = *parts.first()?;
    let country_code = match country {
        "中国" => "CN",
        "香港" => "HK",
        "台湾" | "台灣" | "臺灣" => "TW",
        "澳门" | "澳門" => "MO",
        _ => return None,
    };
    let province = parts.get(1).map(|s| (*s).to_string());
    let city = parts.get(2).map(|s| (*s).to_string());
    let isp = (parts.len() >= 4).then(|| parts[3..].join(" "));
    Some(OutboundIpSnapshot {
        ip: ip.to_string(),
        country_code: country_code.to_string(),
        country: Some(country.to_string()),
        province,
        city,
        asn: None,
        as_name: None,
        isp,
        source_url: url.to_string(),
    })
}

fn parse_json_snapshot(url: &str, json: &Value) -> Option<OutboundIpSnapshot> {
    let obj = json.as_object()?;
    match url {
        "https://api.ip.sb/geoip" => {
            let ip = non_empty(obj.get("ip"))?;
            let country_code = normalize_country_code(
                obj.get("country_code")
                    .and_then(Value::as_str)
                    .unwrap_or(""),
                obj.get("country").and_then(Value::as_str),
                obj.get("region").and_then(Value::as_str),
            );
            Some(OutboundIpSnapshot {
                ip,
                country_code,
                country: non_empty(obj.get("country")),
                province: non_empty(obj.get("region")),
                city: non_empty(obj.get("city")),
                asn: format_asn(obj.get("asn")),
                as_name: non_empty(obj.get("asn_organization"))
                    .or_else(|| non_empty(obj.get("organization"))),
                isp: non_empty(obj.get("isp")),
                source_url: url.to_string(),
            })
        }
        "https://ipwho.is" => {
            if obj.get("success").and_then(Value::as_bool) == Some(false) {
                return None;
            }
            let ip = non_empty(obj.get("ip"))?;
            let conn = obj.get("connection").and_then(Value::as_object);
            let country_code = normalize_country_code(
                obj.get("country_code")
                    .and_then(Value::as_str)
                    .unwrap_or(""),
                obj.get("country").and_then(Value::as_str),
                obj.get("region").and_then(Value::as_str),
            );
            Some(OutboundIpSnapshot {
                ip,
                country_code,
                country: non_empty(obj.get("country")),
                province: non_empty(obj.get("region")),
                city: non_empty(obj.get("city")),
                asn: format_asn(conn.and_then(|c| c.get("asn"))),
                as_name: non_empty(conn.and_then(|c| c.get("org"))),
                isp: non_empty(conn.and_then(|c| c.get("isp"))),
                source_url: url.to_string(),
            })
        }
        "http://ip-api.com/json" => {
            if let Some(status) = non_empty(obj.get("status")) {
                if status != "success" {
                    return None;
                }
            }
            let ip = non_empty(obj.get("query"))?;
            let (asn, as_name) = match split_asn_and_name(obj.get("as")) {
                Some((a, n)) => (Some(a), n),
                None => (None, non_empty(obj.get("as"))),
            };
            let country_code = normalize_country_code(
                obj.get("countryCode").and_then(Value::as_str).unwrap_or(""),
                obj.get("country").and_then(Value::as_str),
                obj.get("regionName").and_then(Value::as_str),
            );
            Some(OutboundIpSnapshot {
                ip,
                country_code,
                country: non_empty(obj.get("country")),
                province: non_empty(obj.get("regionName")),
                city: non_empty(obj.get("city")),
                asn,
                as_name: non_empty(obj.get("org")).or(as_name),
                isp: non_empty(obj.get("isp")),
                source_url: url.to_string(),
            })
        }
        "https://get.geojs.io/v1/ip/geo.json" => {
            let ip = non_empty(obj.get("ip"))?;
            let country_code = normalize_country_code(
                obj.get("country_code")
                    .and_then(Value::as_str)
                    .unwrap_or(""),
                obj.get("country").and_then(Value::as_str),
                obj.get("region").and_then(Value::as_str),
            );
            Some(OutboundIpSnapshot {
                ip,
                country_code,
                country: non_empty(obj.get("country")),
                province: non_empty(obj.get("region")),
                city: non_empty(obj.get("city")),
                asn: format_asn(obj.get("asn")),
                as_name: non_empty(obj.get("organization_name"))
                    .or_else(|| non_empty(obj.get("organization"))),
                isp: None,
                source_url: url.to_string(),
            })
        }
        "https://api.country.is" => {
            let ip = non_empty(obj.get("ip"))?;
            let country_code = normalize_country_code(
                obj.get("country").and_then(Value::as_str).unwrap_or(""),
                None,
                None,
            );
            Some(OutboundIpSnapshot {
                ip,
                country_code,
                country: None,
                province: None,
                city: None,
                asn: None,
                as_name: None,
                isp: None,
                source_url: url.to_string(),
            })
        }
        "https://api.ipquery.io/?format=json" => {
            let ip = non_empty(obj.get("ip"))?;
            let loc = obj.get("location").and_then(Value::as_object);
            let isp_obj = obj.get("isp").and_then(Value::as_object);
            let country_code = normalize_country_code(
                loc.and_then(|l| l.get("country_code"))
                    .and_then(Value::as_str)
                    .unwrap_or(""),
                loc.and_then(|l| l.get("country")).and_then(Value::as_str),
                loc.and_then(|l| l.get("state")).and_then(Value::as_str),
            );
            Some(OutboundIpSnapshot {
                ip,
                country_code,
                country: non_empty(loc.and_then(|l| l.get("country"))),
                province: non_empty(loc.and_then(|l| l.get("state"))),
                city: non_empty(loc.and_then(|l| l.get("city"))),
                asn: format_asn(isp_obj.and_then(|i| i.get("asn"))),
                as_name: non_empty(isp_obj.and_then(|i| i.get("org"))),
                isp: non_empty(isp_obj.and_then(|i| i.get("isp"))),
                source_url: url.to_string(),
            })
        }
        "https://ident.me/json" => {
            let ip = non_empty(obj.get("ip"))?;
            let country_code = normalize_country_code(
                obj.get("cc").and_then(Value::as_str).unwrap_or(""),
                obj.get("country").and_then(Value::as_str),
                None,
            );
            Some(OutboundIpSnapshot {
                ip,
                country_code,
                country: non_empty(obj.get("country")),
                province: None,
                city: non_empty(obj.get("city")),
                asn: format_asn(obj.get("asn")),
                as_name: non_empty(obj.get("aso")),
                isp: None,
                source_url: url.to_string(),
            })
        }
        "https://free.freeipapi.com/api/json" => {
            let ip = non_empty(obj.get("ipAddress"))?;
            let country_code = non_empty(obj.get("countryCode"))?.to_ascii_uppercase();
            Some(OutboundIpSnapshot {
                ip,
                country_code,
                country: non_empty(obj.get("countryName")),
                province: non_empty(obj.get("regionName")),
                city: non_empty(obj.get("cityName")),
                asn: format_asn(obj.get("asn")),
                as_name: non_empty(obj.get("asnOrganization")),
                isp: None,
                source_url: url.to_string(),
            })
        }
        "https://api.ip2location.io/" => {
            let ip = non_empty(obj.get("ip"))?;
            let country_code = non_empty(obj.get("country_code"))?.to_ascii_uppercase();
            Some(OutboundIpSnapshot {
                ip,
                country_code,
                country: non_empty(obj.get("country_name")),
                province: non_empty(obj.get("region_name")),
                city: non_empty(obj.get("city_name")),
                asn: format_asn(obj.get("asn")),
                as_name: non_empty(obj.get("as")),
                isp: None,
                source_url: url.to_string(),
            })
        }
        "https://api.seeip.org/geoip" => {
            let ip = non_empty(obj.get("ip"))?;
            let country_code = non_empty(obj.get("country_code"))?.to_ascii_uppercase();
            Some(OutboundIpSnapshot {
                ip,
                country_code,
                country: non_empty(obj.get("country")),
                province: non_empty(obj.get("region")),
                city: non_empty(obj.get("city")),
                asn: format_asn(obj.get("asn")),
                as_name: non_empty(obj.get("organization")),
                isp: None,
                source_url: url.to_string(),
            })
        }
        "https://ifconfig.co/json" => {
            let ip = non_empty(obj.get("ip"))?;
            let country_code = non_empty(obj.get("country_iso"))?.to_ascii_uppercase();
            Some(OutboundIpSnapshot {
                ip,
                country_code,
                country: non_empty(obj.get("country")),
                province: non_empty(obj.get("region_name")),
                city: non_empty(obj.get("city")),
                asn: format_asn(obj.get("asn")),
                as_name: non_empty(obj.get("asn_org")),
                isp: None,
                source_url: url.to_string(),
            })
        }
        "https://api.myip.la/en?json" => {
            let ip = non_empty(obj.get("ip"))?;
            let loc = obj.get("location").and_then(Value::as_object)?;
            let country_code = non_empty(loc.get("country_code"))?.to_ascii_uppercase();
            Some(OutboundIpSnapshot {
                ip,
                country_code,
                country: non_empty(loc.get("country_name")),
                province: non_empty(loc.get("province")),
                city: non_empty(loc.get("city")),
                asn: None,
                as_name: None,
                isp: None,
                source_url: url.to_string(),
            })
        }
        _ => None,
    }
}

pub fn parse_outbound_ip_snapshot(url: &str, body: &str) -> Option<OutboundIpSnapshot> {
    if body.is_empty() {
        return None;
    }
    let snapshot = match url {
        "https://www.cloudflare.com/cdn-cgi/trace" => parse_cloudflare_trace(body, url)?,
        "https://myip.ipip.net" => parse_myip_ipip_net(body, url)?,
        _ => {
            let value: Value = serde_json::from_str(body).ok()?;
            parse_json_snapshot(url, &value)?
        }
    };
    if !is_usable_public_ip(&snapshot.ip) {
        return None;
    }
    if !is_valid_country_code(&snapshot.country_code) {
        return None;
    }
    Some(snapshot)
}

pub fn matches_ip_family(ip: &str, family: &str) -> bool {
    if family == "any" {
        return true;
    }
    let Ok(addr) = IpAddr::from_str(ip.trim()) else {
        return false;
    };
    let is_v4 = match addr {
        IpAddr::V4(_) => true,
        IpAddr::V6(v6) => v6.to_ipv4_mapped().is_some(),
    };
    if family == "v4" {
        is_v4
    } else {
        !is_v4
    }
}

pub fn parse_node_probe_result(url: &str, body: &str, family: &str) -> Option<NodeProbeResult> {
    let trimmed = body.trim();
    if trimmed.is_empty() {
        return None;
    }
    let (mut ip, country_code) = if url.ends_with("/cdn-cgi/trace") {
        let snap = parse_cloudflare_trace(trimmed, url)?;
        (
            normalize_outbound_public_ip(&snap.ip),
            normalize_region_code(Some(&snap.country_code)),
        )
    } else if url == "https://api.country.is" {
        let val: Value = serde_json::from_str(trimmed).ok()?;
        let obj = val.as_object()?;
        (
            obj.get("ip")
                .and_then(Value::as_str)
                .and_then(normalize_outbound_public_ip),
            obj.get("country")
                .and_then(Value::as_str)
                .and_then(|c| normalize_region_code(Some(c))),
        )
    } else {
        (normalize_outbound_public_ip(trimmed), None)
    };
    if let Some(ref candidate) = ip {
        if !matches_ip_family(candidate, family) {
            ip = None;
        }
    }
    if ip.is_none() && country_code.is_none() {
        return None;
    }
    Some(NodeProbeResult { ip, country_code })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_cloudflare_and_ipip_and_node_probe() {
        let trace = "fl=1\nip=1.1.1.1\nloc=us\n";
        let snap =
            parse_outbound_ip_snapshot("https://www.cloudflare.com/cdn-cgi/trace", trace).unwrap();
        assert_eq!(snap.ip, "1.1.1.1");
        assert_eq!(snap.country_code, "US");

        let ipip = "当前 IP：8.8.8.8  来自于：中国 上海 上海  电信";
        let cn = parse_outbound_ip_snapshot("https://myip.ipip.net", ipip).unwrap();
        assert_eq!(cn.country_code, "CN");
        assert_eq!(cn.province.as_deref(), Some("上海"));
        assert_eq!(cn.isp.as_deref(), Some("电信"));

        assert!(parse_node_probe_result("https://api4.ipify.org", "2606:4700::1", "v4").is_none());
        let v4 = parse_node_probe_result("https://api4.ipify.org", "8.8.4.4", "v4").unwrap();
        assert_eq!(v4.ip.as_deref(), Some("8.8.4.4"));
    }

    #[test]
    fn rejects_private_and_unknown_country_snapshots() {
        let trace = "ip=192.168.1.1\nloc=US\n";
        assert!(
            parse_outbound_ip_snapshot("https://www.cloudflare.com/cdn-cgi/trace", trace).is_none()
        );
        let xx = r#"{"ip":"1.1.1.1","country":"XX"}"#;
        assert!(parse_outbound_ip_snapshot("https://api.country.is", xx).is_none());
    }
}
