use crate::common::{
    escape_regex_pattern, is_reserved_or_derived_proxy_chain_name, merge_exclude_filter,
    PROXY_CHAIN_RESERVED_NAMES,
};
use crate::rule_fields::parse_raw_rule_fields;
use regex::{Regex, RegexBuilder};
use serde::{Deserialize, Serialize};
use serde_json::{Map, Value};
use std::collections::HashSet;

pub const DIRECT_OUTBOUND: &str = "DIRECT";

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum IpVersion {
    Dual,
    Ipv4,
    Ipv6,
    Ipv4Prefer,
    Ipv6Prefer,
}

impl IpVersion {
    pub fn value(self) -> &'static str {
        match self {
            Self::Dual => "dual",
            Self::Ipv4 => "ipv4",
            Self::Ipv6 => "ipv6",
            Self::Ipv4Prefer => "ipv4-prefer",
            Self::Ipv6Prefer => "ipv6-prefer",
        }
    }

    pub fn base_outbound_name(self) -> Option<&'static str> {
        match self {
            Self::Ipv4Prefer => Some("DIRECT-V4-PREFER"),
            Self::Ipv6Prefer => Some("DIRECT-V6-PREFER"),
            Self::Ipv4 => Some("DIRECT-V4"),
            Self::Ipv6 => Some("DIRECT-V6"),
            Self::Dual => None,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct DirectIpVersionResult {
    pub config: Value,
    pub outbound_name: Option<String>,
    pub rewritten_groups: Vec<String>,
}

fn is_expandable_proxy_type(raw: Option<&Value>) -> bool {
    let ty = raw
        .and_then(Value::as_str)
        .map(|s| s.trim().to_ascii_lowercase())
        .unwrap_or_default();
    ty != "pass" && ty != "pass-rule"
}

fn allocate_direct_outbound_name(base_name: &str, root: &Map<String, Value>) -> String {
    let mut occupied: HashSet<String> = PROXY_CHAIN_RESERVED_NAMES
        .iter()
        .map(|s| (*s).to_string())
        .collect();
    for section in ["proxies", "proxy-groups"] {
        if let Some(list) = root.get(section).and_then(Value::as_array) {
            for item in list {
                if let Some(name) = item.get("name").and_then(Value::as_str) {
                    let trimmed = name.trim();
                    if !trimmed.is_empty() {
                        occupied.insert(trimmed.to_string());
                    }
                }
            }
        }
    }
    for section in ["sub-rules", "proxy-providers"] {
        if let Some(map) = root.get(section).and_then(Value::as_object) {
            for key in map.keys() {
                let trimmed = key.trim();
                if !trimmed.is_empty() {
                    occupied.insert(trimmed.to_string());
                }
            }
        }
    }
    let mut candidate = base_name.to_string();
    let mut suffix = 2usize;
    while occupied.contains(&candidate) || is_reserved_or_derived_proxy_chain_name(&candidate) {
        candidate = format!("{base_name}_{suffix}");
        suffix += 1;
    }
    candidate
}

fn value_as_string(value: &Value) -> String {
    match value {
        Value::String(s) => s.clone(),
        Value::Bool(b) => b.to_string(),
        Value::Number(n) => n.to_string(),
        Value::Null => "null".to_string(),
        other => other.to_string(),
    }
}

fn rewrite_rule_list(rules: &[Value], outbound_name: &str, ensure_match: bool) -> Vec<Value> {
    let mut out = Vec::with_capacity(rules.len() + usize::from(ensure_match));
    let mut has_match = false;
    for item in rules {
        let raw = value_as_string(item);
        let Some(parsed) = parse_raw_rule_fields(&raw) else {
            out.push(Value::String(raw));
            continue;
        };
        if parsed.is_match {
            has_match = true;
        }
        if parsed.is_sub_rule || parsed.target != DIRECT_OUTBOUND {
            out.push(Value::String(raw));
        } else {
            out.push(Value::String(parsed.rebuild_with_target(outbound_name)));
        }
    }
    if ensure_match && !has_match {
        out.push(Value::String(format!("MATCH,{outbound_name}")));
    }
    out
}

fn compile_filter_pattern(raw: &str) -> Option<Regex> {
    let mut pattern = raw;
    let mut case_insensitive = false;
    let mut multi_line = false;
    let mut dot_all = false;
    while let Some(after_open) = pattern.strip_prefix("(?") {
        let Some(close) = after_open.find(')') else {
            break;
        };
        let flags = &after_open[..close];
        if flags.is_empty() || !flags.bytes().all(|b| matches!(b, b'i' | b'm' | b's')) {
            break;
        }
        if flags.contains('i') {
            case_insensitive = true;
        }
        if flags.contains('m') {
            multi_line = true;
        }
        if flags.contains('s') {
            dot_all = true;
        }
        pattern = &after_open[close + 1..];
    }
    RegexBuilder::new(pattern)
        .case_insensitive(case_insensitive)
        .multi_line(multi_line)
        .dot_matches_new_line(dot_all)
        .build()
        .ok()
}

fn expand_all_proxies(original_names: &[String], filter: Option<&Value>) -> Option<Vec<String>> {
    let Some(raw_filter) = filter.and_then(Value::as_str) else {
        return Some(original_names.to_vec());
    };
    if raw_filter.trim().is_empty() {
        return Some(original_names.to_vec());
    }
    let mut patterns = Vec::new();
    for branch in raw_filter.split('`') {
        patterns.push(compile_filter_pattern(branch)?);
    }
    Some(
        original_names
            .iter()
            .filter(|name| patterns.iter().any(|re| re.is_match(name)))
            .cloned()
            .collect(),
    )
}

fn rewrite_proxy_group(
    group: &mut Map<String, Value>,
    outbound_name: &str,
    exclude_pattern: &str,
    original_names: &[String],
    rewritten_groups: &mut HashSet<String>,
) {
    let group_name = group
        .get("name")
        .map(value_as_string)
        .map(|s| s.trim().to_string())
        .unwrap_or_default();
    let is_global = group_name == "GLOBAL";
    let include_all = group.get("include-all").and_then(Value::as_bool) == Some(true);
    let include_all_proxies =
        group.get("include-all-proxies").and_then(Value::as_bool) == Some(true);
    let needs_exclusion = !is_global && (include_all || include_all_proxies);

    if group
        .get("empty-fallback")
        .map(value_as_string)
        .is_some_and(|s| s.trim() == DIRECT_OUTBOUND)
    {
        group.insert(
            "empty-fallback".to_string(),
            Value::String(outbound_name.to_string()),
        );
    }

    let raw_proxies = group.get("proxies").and_then(Value::as_array).cloned();
    let has_direct = raw_proxies.as_ref().is_some_and(|list| {
        list.iter()
            .any(|item| value_as_string(item).trim() == DIRECT_OUTBOUND)
    });
    let Some(list) = raw_proxies else {
        if needs_exclusion {
            let next = merge_exclude_filter(
                group.get("exclude-filter").and_then(Value::as_str),
                exclude_pattern,
            );
            group.insert("exclude-filter".to_string(), Value::String(next));
        }
        return;
    };
    if !has_direct {
        if needs_exclusion {
            let next = merge_exclude_filter(
                group.get("exclude-filter").and_then(Value::as_str),
                exclude_pattern,
            );
            group.insert("exclude-filter".to_string(), Value::String(next));
        }
        return;
    }

    if needs_exclusion {
        let Some(expanded) = expand_all_proxies(original_names, group.get("filter")) else {
            return;
        };
        let mut next_proxies = Vec::new();
        let mut seen = HashSet::new();
        for item in &list {
            let member = value_as_string(item).trim().to_string();
            let mapped = if member == DIRECT_OUTBOUND {
                outbound_name.to_string()
            } else {
                member
            };
            if !mapped.is_empty() && seen.insert(mapped.clone()) {
                next_proxies.push(Value::String(mapped));
            }
        }
        for name in expanded {
            if !name.is_empty() && seen.insert(name.clone()) {
                next_proxies.push(Value::String(name));
            }
        }
        group.insert("proxies".to_string(), Value::Array(next_proxies));
        if include_all {
            group.insert("include-all".to_string(), Value::Bool(false));
            group.insert("include-all-providers".to_string(), Value::Bool(true));
        }
        if include_all_proxies {
            group.insert("include-all-proxies".to_string(), Value::Bool(false));
        }
    } else {
        let mut next_proxies = Vec::with_capacity(list.len());
        let mut seen_outbound = false;
        for item in &list {
            let raw_member = value_as_string(item);
            if raw_member.trim() == DIRECT_OUTBOUND {
                if !seen_outbound {
                    seen_outbound = true;
                    next_proxies.push(Value::String(outbound_name.to_string()));
                }
            } else {
                next_proxies.push(Value::String(raw_member));
            }
        }
        group.insert("proxies".to_string(), Value::Array(next_proxies));
    }

    if !group_name.is_empty() {
        rewritten_groups.insert(group_name);
    }
}

pub fn apply_direct_ip_version(
    mut raw_config: Value,
    version: Option<IpVersion>,
) -> DirectIpVersionResult {
    let Some(version) = version else {
        return DirectIpVersionResult {
            config: raw_config,
            outbound_name: None,
            rewritten_groups: Vec::new(),
        };
    };
    let Some(base_name) = version.base_outbound_name() else {
        return DirectIpVersionResult {
            config: raw_config,
            outbound_name: None,
            rewritten_groups: Vec::new(),
        };
    };
    let Some(root) = raw_config.as_object_mut() else {
        return DirectIpVersionResult {
            config: raw_config,
            outbound_name: None,
            rewritten_groups: Vec::new(),
        };
    };

    let mut raw_proxies = root
        .get("proxies")
        .and_then(Value::as_array)
        .cloned()
        .unwrap_or_default();
    let original_names: Vec<String> = raw_proxies
        .iter()
        .filter_map(|item| {
            let map = item.as_object()?;
            if !is_expandable_proxy_type(map.get("type")) {
                return None;
            }
            let name = map.get("name")?.as_str()?.trim();
            (!name.is_empty()).then(|| name.to_string())
        })
        .collect();

    let outbound_name = allocate_direct_outbound_name(base_name, root);
    let exclude_pattern = format!("^{}$", escape_regex_pattern(&outbound_name));
    let mut rewritten_groups = HashSet::new();

    if let Some(groups) = root.get_mut("proxy-groups").and_then(Value::as_array_mut) {
        for item in groups.iter_mut() {
            if let Some(group) = item.as_object_mut() {
                rewrite_proxy_group(
                    group,
                    &outbound_name,
                    &exclude_pattern,
                    &original_names,
                    &mut rewritten_groups,
                );
            }
        }
    }

    let raw_rules = root
        .get("rules")
        .and_then(Value::as_array)
        .cloned()
        .unwrap_or_default();
    root.insert(
        "rules".to_string(),
        Value::Array(rewrite_rule_list(&raw_rules, &outbound_name, true)),
    );

    if let Some(sub_rules) = root.get_mut("sub-rules").and_then(Value::as_object_mut) {
        for value in sub_rules.values_mut() {
            if let Some(list) = value.as_array() {
                *value = Value::Array(rewrite_rule_list(list, &outbound_name, false));
            }
        }
    }

    let mut outbound = Map::new();
    outbound.insert("name".to_string(), Value::String(outbound_name.clone()));
    outbound.insert("type".to_string(), Value::String("direct".to_string()));
    outbound.insert(
        "ip-version".to_string(),
        Value::String(version.value().to_string()),
    );
    raw_proxies.push(Value::Object(outbound));
    root.insert("proxies".to_string(), Value::Array(raw_proxies));

    let mut groups_sorted: Vec<String> = rewritten_groups.into_iter().collect();
    groups_sorted.sort();
    DirectIpVersionResult {
        config: raw_config,
        outbound_name: Some(outbound_name),
        rewritten_groups: groups_sorted,
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    #[test]
    fn rewrites_direct_rules_groups_and_avoids_name_collision() {
        let cfg = json!({
            "proxies": [
                {"name": "DIRECT-V4", "type": "ss"},
                {"name": "HK", "type": "ss"}
            ],
            "proxy-groups": [
                {"name": "Proxy", "type": "select", "proxies": ["DIRECT", "HK"]},
                {"name": "Auto", "type": "url-test", "include-all": true}
            ],
            "rules": ["DOMAIN-SUFFIX,example.com,DIRECT"]
        });
        let res = apply_direct_ip_version(cfg, Some(IpVersion::Ipv4));
        assert_eq!(res.outbound_name.as_deref(), Some("DIRECT-V4_2"));
        assert_eq!(res.rewritten_groups, vec!["Proxy"]);
        assert_eq!(
            res.config["rules"],
            json!(["DOMAIN-SUFFIX,example.com,DIRECT-V4_2", "MATCH,DIRECT-V4_2"])
        );
        assert_eq!(
            res.config["proxy-groups"][1]["exclude-filter"],
            "^DIRECT-V4_2$"
        );
    }
}
