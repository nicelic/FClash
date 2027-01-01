use serde::{Deserialize, Serialize};
use std::net::Ipv4Addr;

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct DefaultRouteCandidate {
    pub metric: i64,
    pub interface_index: Option<i64>,
    pub interface_name: Option<String>,
    pub next_hop: Option<String>,
}

fn is_virtual_tun_name(name: &str) -> bool {
    if let Some(rest) = name.strip_prefix("utun").or_else(|| name.strip_prefix("tun")) {
        return !rest.is_empty() && rest.bytes().all(|b| b.is_ascii_digit());
    }
    if let Some(rest) = name.strip_prefix("wintun") {
        return rest.bytes().all(|b| b.is_ascii_digit());
    }
    false
}

pub fn is_self_tun_interface(name: &str, device: &str) -> bool {
    let normalized = name.trim().to_ascii_lowercase();
    if normalized.is_empty() {
        return false;
    }
    let target = device.trim().to_ascii_lowercase();
    (!target.is_empty() && normalized == target)
        || normalized == "flclash"
        || normalized == "meta"
        || is_virtual_tun_name(&normalized)
}

pub fn is_wifi_interface_name(name: &str) -> bool {
    let lower = name.to_ascii_lowercase();
    lower.contains("wlan") || lower.contains("wi-fi") || lower == "en0" || lower == "eth0"
}

fn digits_only(s: &str) -> bool {
    s.bytes().all(|b| b.is_ascii_digit())
}

pub fn is_virtual_interface(name: &str) -> bool {
    let lower = name.trim().to_lowercase();
    if lower.is_empty() {
        return false;
    }
    let prefix_hit = lower.starts_with("vethernet")
        || lower.starts_with("veth")
        || lower.starts_with("br-")
        || lower.starts_with("zerotier")
        || lower.starts_with("tap-")
        || lower
            .strip_prefix("vmnet")
            .is_some_and(digits_only)
        || lower
            .strip_prefix("vboxnet")
            .is_some_and(digits_only)
        || lower
            .strip_prefix("docker")
            .is_some_and(digits_only)
        || lower
            .strip_prefix("virbr")
            .is_some_and(digits_only)
        || lower
            .strip_prefix("tailscale")
            .is_some_and(digits_only)
        || lower
            .strip_prefix("zt")
            .is_some_and(|r| !r.is_empty() && r.bytes().all(|b| b.is_ascii_alphanumeric()))
        || lower.strip_prefix("wg").is_some_and(digits_only)
        || lower.strip_prefix("tap").is_some_and(|r| r.is_empty() || digits_only(r))
        || lower.strip_prefix("ppp").is_some_and(digits_only)
        || lower.strip_prefix("dummy").is_some_and(digits_only)
        || lower.strip_prefix("awdl").is_some_and(digits_only)
        || lower.strip_prefix("llw").is_some_and(digits_only)
        || lower.strip_prefix("bridge").is_some_and(digits_only)
        || lower.strip_prefix("anpi").is_some_and(digits_only)
        || lower.strip_prefix("gif").is_some_and(digits_only)
        || lower.strip_prefix("stf").is_some_and(digits_only)
        || lower.strip_prefix("xhc").is_some_and(digits_only)
        || lower.strip_prefix("p2p").is_some_and(digits_only)
        || lower.strip_prefix("ap").is_some_and(digits_only);

    prefix_hit
        || lower.contains("vmware")
        || lower.contains("virtualbox")
        || lower.contains("hamachi")
        || lower.contains("radmin")
        || lower.contains("bluetooth")
        || lower.contains("蓝牙")
        || lower.contains("本地连接*")
        || lower.contains("local area connection*")
}

pub fn is_lan_interface(name: &str) -> bool {
    let lower = name.trim().to_lowercase();
    lower.starts_with("wlan")
        || lower.starts_with("wi-fi")
        || lower.starts_with("ethernet")
        || lower.starts_with("以太网")
        || lower.starts_with("enp")
        || lower.starts_with("eno")
        || lower.starts_with("ens")
        || lower.starts_with("wl")
        || lower.strip_prefix("eth").is_some_and(digits_only)
        || lower
            .strip_prefix("en")
            .is_some_and(|r| !r.is_empty() && digits_only(r))
        || lower == "本地连接"
        || lower
            .strip_prefix("本地连接 ")
            .is_some_and(|r| !r.is_empty() && digits_only(r))
        || lower == "local area connection"
        || lower
            .strip_prefix("local area connection ")
            .is_some_and(|r| !r.is_empty() && digits_only(r))
}

fn find_token_after<'a>(tokens: &[&'a str], keyword: &str) -> Option<&'a str> {
    let pos = tokens.iter().position(|&t| t == keyword)?;
    tokens.get(pos + 1).copied()
}

pub fn parse_linux_default_routes(output: &str) -> Vec<DefaultRouteCandidate> {
    let mut routes = Vec::new();
    for line in output.lines() {
        let trimmed = line.trim();
        if !trimmed.starts_with("default ") {
            continue;
        }
        let cols: Vec<&str> = trimmed.split_whitespace().collect();
        let Some(dev) = find_token_after(&cols, "dev") else {
            continue;
        };
        if dev.is_empty() {
            continue;
        }
        let next_hop = find_token_after(&cols, "via")
            .filter(|raw| raw.parse::<Ipv4Addr>().is_ok())
            .map(ToString::to_string);
        let metric = find_token_after(&cols, "metric")
            .and_then(|s| s.parse::<i64>().ok())
            .unwrap_or(0);
        routes.push(DefaultRouteCandidate {
            metric,
            interface_index: None,
            interface_name: Some(dev.to_string()),
            next_hop,
        });
    }
    routes
}

pub fn parse_macos_default_routes(output: &str) -> Vec<DefaultRouteCandidate> {
    let mut routes = Vec::new();
    let mut order = 0i64;
    for line in output.lines() {
        let trimmed = line.trim();
        if !trimmed.starts_with("default") {
            continue;
        }
        let cols: Vec<&str> = trimmed.split_whitespace().collect();
        if cols.len() < 4 || cols[0] != "default" {
            continue;
        }
        let next_hop = (cols[1].parse::<Ipv4Addr>().is_ok()).then(|| cols[1].to_string());
        let flags = cols[2];
        let device = cols[3];
        if device.is_empty() {
            continue;
        }
        let metric = if flags.contains('I') { 1000 } else { 0 } + order;
        order += 1;
        routes.push(DefaultRouteCandidate {
            metric,
            interface_index: None,
            interface_name: Some(device.to_string()),
            next_hop,
        });
    }
    routes
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn classifies_interfaces() {
        assert!(is_self_tun_interface("utun5", ""));
        assert!(is_self_tun_interface("MyTun", "mytun"));
        assert!(!is_self_tun_interface("eth0", ""));
        assert!(is_virtual_interface("docker0"));
        assert!(is_virtual_interface("VMware Network Adapter"));
        assert!(is_lan_interface("enp3s0"));
        assert!(is_lan_interface("Ethernet"));
    }

    #[test]
    fn parses_linux_and_macos_default_routes() {
        let linux = parse_linux_default_routes(
            "default via 192.168.1.1 dev wlan0 proto dhcp metric 600\n",
        );
        assert_eq!(linux.len(), 1);
        assert_eq!(linux[0].interface_name.as_deref(), Some("wlan0"));
        assert_eq!(linux[0].metric, 600);
        assert_eq!(linux[0].next_hop.as_deref(), Some("192.168.1.1"));

        let mac = parse_macos_default_routes(
            "default 10.0.0.1 UGScg en0\ndefault 10.0.0.2 UGScIg en1\n",
        );
        assert_eq!(mac.len(), 2);
        assert_eq!(mac[0].metric, 0);
        assert_eq!(mac[1].metric, 1001);
    }
}
