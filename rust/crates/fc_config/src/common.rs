use std::net::IpAddr;

use crate::cidr::ip_in_cidr;

/// Core proxy-chain reserved names matching Go/Dart contracts.
pub const PROXY_CHAIN_RESERVED_NAMES: &[&str] = &[
    "DIRECT",
    "REJECT",
    "REJECT-DROP",
    "COMPATIBLE",
    "PASS",
    "PASS-RULE",
    "GLOBAL",
];

pub const PROXY_CHAIN_DERIVED_PREFIX: &str = "__fc_chain__";

pub fn is_reserved_or_derived_proxy_chain_name(name: &str) -> bool {
    let trimmed = name.trim();
    PROXY_CHAIN_RESERVED_NAMES.contains(&trimmed) || trimmed.starts_with(PROXY_CHAIN_DERIVED_PREFIX)
}

pub fn fnv1a_32(bytes: &[u8], seed: u32) -> u32 {
    let mut hash = seed;
    for &byte in bytes {
        hash ^= u32::from(byte);
        hash = hash.wrapping_mul(0x0100_0193);
    }
    hash
}

pub fn fnv1a_hex(input: &str) -> String {
    format!("{:08x}", fnv1a_32(input.as_bytes(), 0x811c_9dc5))
}

pub fn is_private_ipv4(ip: IpAddr) -> bool {
    const PRIVATE_CIDRS: &[&str] = &[
        "0.0.0.0/8",
        "10.0.0.0/8",
        "100.64.0.0/10",
        "127.0.0.0/8",
        "169.254.0.0/16",
        "172.16.0.0/12",
        "192.168.0.0/16",
        "224.0.0.0/4",
        "255.255.255.255/32",
    ];
    PRIVATE_CIDRS.iter().any(|cidr| ip_in_cidr(ip, cidr))
}

/// Escapes regex metacharacters identically to Dart's `RegExp.escape` (leaves `-` unescaped).
pub fn escape_regex_pattern(input: &str) -> String {
    let mut out = String::with_capacity(input.len() + 8);
    for ch in input.chars() {
        if matches!(
            ch,
            '.' | '*' | '+' | '?' | '^' | '$' | '{' | '}' | '(' | ')' | '|' | '[' | ']' | '\\'
        ) {
            out.push('\\');
        }
        out.push(ch);
    }
    out
}

pub fn merge_exclude_filter(existing: Option<&str>, addition: &str) -> String {
    let trimmed_add = addition.trim();
    let trimmed_existing = existing.map(str::trim).unwrap_or("");
    if trimmed_existing.is_empty() {
        return trimmed_add.to_string();
    }
    if trimmed_add.is_empty()
        || trimmed_existing
            .split('`')
            .map(str::trim)
            .any(|p| p == trimmed_add)
    {
        return trimmed_existing.to_string();
    }
    format!("{trimmed_existing}`{trimmed_add}")
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::net::Ipv4Addr;

    #[test]
    fn checks_reserved_names_and_private_cidrs() {
        assert!(is_reserved_or_derived_proxy_chain_name("DIRECT"));
        assert!(is_reserved_or_derived_proxy_chain_name("__fc_chain__1_a"));
        assert!(!is_reserved_or_derived_proxy_chain_name("HK-01"));
        assert!(is_private_ipv4(IpAddr::V4(Ipv4Addr::new(192, 168, 1, 5))));
        assert!(!is_private_ipv4(IpAddr::V4(Ipv4Addr::new(1, 1, 1, 1))));
        assert_eq!(merge_exclude_filter(Some("a`b"), "c"), "a`b`c");
        assert_eq!(merge_exclude_filter(Some("a`b"), "b"), "a`b");
        assert_eq!(merge_exclude_filter(Some("a ` b"), "b"), "a ` b");
        assert_eq!(merge_exclude_filter(None, "^__fc_chain__"), "^__fc_chain__");
    }
}
