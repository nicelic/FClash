use crate::common::{
    fnv1a_hex, is_reserved_or_derived_proxy_chain_name, merge_exclude_filter,
    PROXY_CHAIN_DERIVED_PREFIX, PROXY_CHAIN_RESERVED_NAMES,
};
use serde::{Deserialize, Serialize};
use serde_json::{Map, Value};
use std::collections::{HashMap, HashSet};

pub const DEFAULT_TEST_URL: &str = "http://1.1.1.1";
pub const PROXY_CHAIN_DEFAULT_INTERVAL_SECONDS: i64 = 15;
pub const PROXY_CHAIN_DEFAULT_TIMEOUT_MILLIS: i64 = 6000;
pub const PROXY_CHAIN_DEFAULT_MAX_FAILED_TIMES: i64 = 2;
pub const PROXY_CHAIN_DEFAULT_TOLERANCE_MILLIS: i64 = 50;
pub const PROXY_CHAIN_MAX_DUAL_SIDE_COUNT: usize = 10;
pub const PROXY_CHAIN_MAX_HOPS: usize = 6;
pub const PROXY_CHAIN_MAX_TOTAL_COMBINATIONS: usize = 100;

const AUTO_GROUP_TYPES: &[&str] = &["url-test", "fallback", "load-balance"];
const SUSPICIOUS_SHRINK_MAX_NODES: usize = 3;
const RULE_TRAILING_FLAGS: &[&str] = &["no-resolve", "src"];
const PROXY_CHAIN_EXCLUDE_PATTERN: &str = "^__fc_chain__";

fn default_test_url() -> String {
    DEFAULT_TEST_URL.to_string()
}

fn default_interval() -> i64 {
    PROXY_CHAIN_DEFAULT_INTERVAL_SECONDS
}

fn default_timeout() -> i64 {
    PROXY_CHAIN_DEFAULT_TIMEOUT_MILLIS
}

fn default_max_failed_times() -> i64 {
    PROXY_CHAIN_DEFAULT_MAX_FAILED_TIMES
}

fn default_tolerance() -> i64 {
    PROXY_CHAIN_DEFAULT_TOLERANCE_MILLIS
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum ProxyChainStrategy {
    #[default]
    Fallback,
    UrlTest,
}

impl ProxyChainStrategy {
    pub fn yaml_value(self) -> &'static str {
        match self {
            Self::Fallback => "fallback",
            Self::UrlTest => "url-test",
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ProxyChain {
    pub id: i64,
    pub profile_id: i64,
    pub name: String,
    #[serde(default)]
    pub relay_nodes: Vec<String>,
    #[serde(default)]
    pub extra_relay_hops: Vec<Vec<String>>,
    #[serde(default)]
    pub landing_nodes: Vec<String>,
    #[serde(default)]
    pub strategy: ProxyChainStrategy,
    #[serde(default = "default_test_url")]
    pub test_url: String,
    #[serde(default = "default_interval")]
    pub interval: i64,
    #[serde(default = "default_timeout")]
    pub timeout: i64,
    #[serde(default = "default_max_failed_times")]
    pub max_failed_times: i64,
    #[serde(default)]
    pub lazy: bool,
    #[serde(default = "default_tolerance")]
    pub tolerance: i64,
    #[serde(default)]
    pub expected_status: String,
    #[serde(default)]
    pub order: Option<i64>,
}

impl ProxyChain {
    pub fn relay_stages(&self) -> Vec<&[String]> {
        let mut stages = Vec::with_capacity(1 + self.extra_relay_hops.len());
        stages.push(self.relay_nodes.as_slice());
        for hop in &self.extra_relay_hops {
            stages.push(hop.as_slice());
        }
        stages
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum ProxyChainConflictReason {
    EmptyName,
    ReservedOrDerivedName,
    DuplicateChainName,
    ConflictsWithProxy,
    ConflictsWithGroup,
    DerivedNameCollision,
    DuplicateNormalizedProxy,
    SideCountLimit,
    CombinationLimit,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ProxyChainConflict {
    pub chain_id: i64,
    pub chain_name: String,
    pub reason: ProxyChainConflictReason,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub detail: Option<String>,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum ProxyChainValidationError {
    EmptyName,
    ReservedOrDerivedName,
    DuplicateName,
    ConflictsWithConfig,
    EmptyNodes,
    OverlappingNodes,
    TooManyHops,
    GroupNotAllowedInHop,
    SideCountLimit,
    CombinationLimit,
    InvalidTestUrl,
    InvalidExpectedStatus,
    InvalidInterval,
    InvalidTimeout,
    InvalidMaxFailedTimes,
    InvalidTolerance,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ProxyChainApplyResult {
    pub config: Value,
    pub generated_group_names: HashSet<String>,
    pub conflicts: Vec<ProxyChainConflict>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ProxyChainReconcileResult {
    pub kept_chains: Vec<ProxyChain>,
    pub removed_chains: Vec<ProxyChain>,
    pub removed_nodes_by_chain: HashMap<String, Vec<String>>,
    pub conflicts: Vec<ProxyChainConflict>,
    pub skipped_empty_subscription: bool,
    pub skipped_suspicious_shrink: bool,
    pub available_node_count: usize,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ProfileChainSelectionState {
    #[serde(default)]
    pub selected_map: HashMap<String, String>,
    #[serde(default)]
    pub unfold_set: HashSet<String>,
    #[serde(default)]
    pub current_group_name: Option<String>,
    #[serde(default)]
    pub match_target: Option<String>,
    #[serde(default)]
    pub proxy_fallback_group: Option<String>,
}

pub fn can_set_proxy_chain_side_counts(relay_count: usize, landing_count: usize) -> bool {
    relay_count <= 1
        || landing_count <= 1
        || (relay_count <= PROXY_CHAIN_MAX_DUAL_SIDE_COUNT
            && landing_count <= PROXY_CHAIN_MAX_DUAL_SIDE_COUNT)
}

pub fn can_set_proxy_chain_hop_counts(stage_counts: &[usize]) -> bool {
    if stage_counts.len() < 2 || stage_counts.len() > PROXY_CHAIN_MAX_HOPS {
        return false;
    }
    if stage_counts.len() == 2 {
        return can_set_proxy_chain_side_counts(stage_counts[0], stage_counts[1]);
    }
    let mut product = 1usize;
    for &count in stage_counts {
        if count == 0 {
            continue;
        }
        match product.checked_mul(count) {
            Some(next) if next <= PROXY_CHAIN_MAX_TOTAL_COMBINATIONS => product = next,
            _ => return false,
        }
    }
    true
}

pub fn is_valid_proxy_chain_test_url(raw: &str) -> bool {
    let trimmed = raw.trim();
    if trimmed.is_empty() {
        return true;
    }
    let rest = if let Some(r) = trimmed.strip_prefix("http://") {
        r
    } else if let Some(r) = trimmed.strip_prefix("https://") {
        r
    } else {
        return false;
    };
    let authority = rest.split(['/', '?', '#']).next().unwrap_or("");
    let host_port = authority.rsplit('@').next().unwrap_or("");
    if host_port.is_empty() {
        return false;
    }
    if let Some(after_open) = host_port.strip_prefix('[') {
        after_open.split_once(']').is_some_and(|(h, _)| !h.is_empty())
    } else {
        host_port
            .split(':')
            .next()
            .is_some_and(|h| !h.is_empty() && !h.chars().any(char::is_whitespace))
    }
}

pub fn is_valid_proxy_chain_expected_status(raw: &str) -> bool {
    let trimmed = raw.trim();
    if trimmed.is_empty() {
        return true;
    }
    for part in trimmed.split([',', '/']) {
        let token = part.trim();
        if token.is_empty() {
            continue;
        }
        let (start_s, end_s) = match token.split_once('-') {
            Some((a, b)) => (a, Some(b)),
            None => (token, None),
        };
        if start_s.len() != 3 || !start_s.bytes().all(|b| b.is_ascii_digit()) {
            return false;
        }
        let Ok(start) = start_s.parse::<u16>() else {
            return false;
        };
        let end = match end_s {
            Some(es) => {
                if es.len() != 3 || !es.bytes().all(|b| b.is_ascii_digit()) {
                    return false;
                }
                let Ok(v) = es.parse::<u16>() else {
                    return false;
                };
                v
            }
            None => start,
        };
        if start < 100 || end > 599 || start > end {
            return false;
        }
    }
    true
}

pub fn parse_non_negative_int(raw: &str) -> Option<i64> {
    let value = raw.trim().parse::<i64>().ok()?;
    (value >= 0).then_some(value)
}

pub fn estimate_proxy_chain_derived_proxy_count(stage_counts: &[usize]) -> usize {
    if stage_counts.len() < 2 || stage_counts.iter().any(|&c| c == 0) {
        return 0;
    }
    let relay_stages = &stage_counts[..stage_counts.len() - 1];
    let landing_count = stage_counts[stage_counts.len() - 1];
    let mut prefix_products = 0usize;
    let mut running = relay_stages[0];
    for &count in &relay_stages[1..] {
        running = running.saturating_mul(count);
        prefix_products = prefix_products.saturating_add(running);
    }
    prefix_products.saturating_add(running.saturating_mul(landing_count))
}

pub fn validate_proxy_chain_test_settings(
    test_url: &str,
    expected_status: &str,
    interval: i64,
    timeout: i64,
    max_failed_times: i64,
    tolerance: i64,
    strategy: ProxyChainStrategy,
) -> Option<ProxyChainValidationError> {
    if !is_valid_proxy_chain_test_url(test_url) {
        return Some(ProxyChainValidationError::InvalidTestUrl);
    }
    if !is_valid_proxy_chain_expected_status(expected_status) {
        return Some(ProxyChainValidationError::InvalidExpectedStatus);
    }
    if interval < 0 {
        return Some(ProxyChainValidationError::InvalidInterval);
    }
    if timeout < 0 {
        return Some(ProxyChainValidationError::InvalidTimeout);
    }
    if max_failed_times < 0 {
        return Some(ProxyChainValidationError::InvalidMaxFailedTimes);
    }
    if strategy == ProxyChainStrategy::UrlTest && tolerance < 0 {
        return Some(ProxyChainValidationError::InvalidTolerance);
    }
    None
}

pub fn build_proxy_chain_derived_name(
    chain_id: i64,
    landing_name: &str,
    relays_in_order: &[String],
    taken_in_chain: &mut HashSet<String>,
    is_intermediate: bool,
) -> String {
    let mut path = Vec::with_capacity(relays_in_order.len() + usize::from(!is_intermediate));
    if !is_intermediate {
        path.push(landing_name.to_string());
    }
    for relay in relays_in_order.iter().rev() {
        path.push(relay.clone());
    }
    let kind_prefix = if is_intermediate { "hop_" } else { "" };
    let base = format!(
        "{PROXY_CHAIN_DERIVED_PREFIX}{chain_id}_{kind_prefix}{}",
        path.join(" <- ")
    );
    if taken_in_chain.insert(base.clone()) {
        return base;
    }
    let encoded = serde_json::to_string(&path).unwrap_or_default();
    let hash = fnv1a_hex(&encoded);
    let hashed = format!("{base} [h:{hash}]");
    if taken_in_chain.insert(hashed.clone()) {
        return hashed;
    }
    let mut suffix = 2usize;
    loop {
        let candidate = format!("{hashed} ({suffix})");
        if taken_in_chain.insert(candidate.clone()) {
            return candidate;
        }
        suffix += 1;
    }
}

pub fn format_proxy_chain_display_name(raw_name: &str) -> String {
    let Some(rest) = raw_name.strip_prefix(PROXY_CHAIN_DERIVED_PREFIX) else {
        return raw_name.to_string();
    };
    let digit_len = rest.bytes().take_while(u8::is_ascii_digit).count();
    if digit_len == 0 {
        return raw_name.to_string();
    }
    let Some(after_underscore) = rest[digit_len..].strip_prefix('_') else {
        return raw_name.to_string();
    };
    let mut body = after_underscore
        .strip_prefix("hop_")
        .unwrap_or(after_underscore);
    if let Some(idx) = body.rfind(" (") {
        let tail = &body[idx + 2..];
        if let Some(digits) = tail.strip_suffix(')') {
            if !digits.is_empty() && digits.bytes().all(|b| b.is_ascii_digit()) {
                body = &body[..idx];
            }
        }
    }
    if let Some(idx) = body.rfind(" [h:") {
        let tail = &body[idx + 4..];
        if let Some(hex) = tail.strip_suffix(']') {
            if hex.len() == 8
                && hex
                    .bytes()
                    .all(|b| b.is_ascii_digit() || (b'a'..=b'f').contains(&b))
            {
                body = &body[..idx];
            }
        }
    }
    if body.is_empty() {
        raw_name.to_string()
    } else {
        body.to_string()
    }
}

fn rewrite_rule_target(
    raw_rule: &str,
    rename_map: &HashMap<String, String>,
    all_trimmed_names: &HashSet<String>,
) -> String {
    let mut parts: Vec<&str> = raw_rule.split(',').collect();
    if parts.len() < 2 {
        return raw_rule.to_string();
    }
    let action = parts[0].trim().to_ascii_uppercase();
    if action == "SUB-RULE" {
        return raw_rule.to_string();
    }
    let mut target_index = parts.len() - 1;
    while target_index > 1
        && RULE_TRAILING_FLAGS.contains(&parts[target_index].trim().to_ascii_lowercase().as_str())
    {
        target_index -= 1;
    }
    if target_index < 1 {
        return raw_rule.to_string();
    }
    let raw_target = parts[target_index];
    if let Some(mapped) = rename_map.get(raw_target) {
        parts[target_index] = mapped.as_str();
        return parts.join(",");
    }
    let trimmed = raw_target.trim();
    if trimmed != raw_target && all_trimmed_names.contains(trimmed) {
        parts[target_index] = trimmed;
        return parts.join(",");
    }
    raw_rule.to_string()
}

fn resolve_ref(
    raw: &str,
    rename_map: &HashMap<String, String>,
    all_trimmed_names: &HashSet<String>,
) -> String {
    if let Some(mapped) = rename_map.get(raw) {
        return mapped.clone();
    }
    let trimmed = raw.trim();
    if trimmed != raw && all_trimmed_names.contains(trimmed) {
        return trimmed.to_string();
    }
    raw.to_string()
}

pub fn normalize_config_names(raw_config: &Value) -> Value {
    let Some(root) = raw_config.as_object() else {
        return raw_config.clone();
    };
    let raw_proxies = root.get("proxies").and_then(Value::as_array);
    let raw_groups = root.get("proxy-groups").and_then(Value::as_array);
    let mut rename_map = HashMap::new();
    let mut all_trimmed_names = HashSet::new();
    let mut changed = false;

    for list in [raw_proxies, raw_groups].into_iter().flatten() {
        for entry in list {
            let Some(name) = entry.get("name").and_then(Value::as_str) else {
                continue;
            };
            let trimmed = name.trim();
            if trimmed.is_empty() {
                continue;
            }
            all_trimmed_names.insert(trimmed.to_string());
            if trimmed != name {
                rename_map.insert(name.to_string(), trimmed.to_string());
                changed = true;
            }
        }
    }

    if !changed {
        let mut has_dirty_ref = false;
        if let Some(list) = raw_proxies {
            for entry in list {
                if let Some(dialer) = entry.get("dialer-proxy").and_then(Value::as_str) {
                    let trimmed = dialer.trim();
                    if trimmed != dialer && all_trimmed_names.contains(trimmed) {
                        has_dirty_ref = true;
                        break;
                    }
                }
            }
        }
        if !has_dirty_ref {
            if let Some(list) = raw_groups {
                'outer: for entry in list {
                    if let Some(fb) = entry.get("empty-fallback").and_then(Value::as_str) {
                        let trimmed = fb.trim();
                        if trimmed != fb && all_trimmed_names.contains(trimmed) {
                            has_dirty_ref = true;
                            break;
                        }
                    }
                    if let Some(members) = entry.get("proxies").and_then(Value::as_array) {
                        for item in members {
                            if let Some(s) = item.as_str() {
                                let trimmed = s.trim();
                                if trimmed != s && all_trimmed_names.contains(trimmed) {
                                    has_dirty_ref = true;
                                    break 'outer;
                                }
                            }
                        }
                    }
                }
            }
        }
        if !has_dirty_ref {
            return raw_config.clone();
        }
    }

    let mut next_root = root.clone();
    if let Some(list) = raw_proxies {
        let next_list: Vec<Value> = list
            .iter()
            .map(|entry| {
                let Some(obj) = entry.as_object() else {
                    return entry.clone();
                };
                let mut proxy = obj.clone();
                if let Some(name) = obj.get("name").and_then(Value::as_str) {
                    let trimmed = name.trim();
                    if !trimmed.is_empty() && trimmed != name {
                        proxy.insert("name".to_string(), Value::String(trimmed.to_string()));
                    }
                }
                if let Some(dialer) = obj.get("dialer-proxy").and_then(Value::as_str) {
                    let next_dialer = resolve_ref(dialer, &rename_map, &all_trimmed_names);
                    if next_dialer != dialer {
                        proxy.insert("dialer-proxy".to_string(), Value::String(next_dialer));
                    }
                }
                Value::Object(proxy)
            })
            .collect();
        next_root.insert("proxies".to_string(), Value::Array(next_list));
    }

    if let Some(list) = raw_groups {
        let next_list: Vec<Value> = list
            .iter()
            .map(|entry| {
                let Some(obj) = entry.as_object() else {
                    return entry.clone();
                };
                let mut group = obj.clone();
                if let Some(name) = obj.get("name").and_then(Value::as_str) {
                    let trimmed = name.trim();
                    if !trimmed.is_empty() && trimmed != name {
                        group.insert("name".to_string(), Value::String(trimmed.to_string()));
                    }
                }
                if let Some(fb) = obj.get("empty-fallback").and_then(Value::as_str) {
                    let next_fb = resolve_ref(fb, &rename_map, &all_trimmed_names);
                    if next_fb != fb {
                        group.insert("empty-fallback".to_string(), Value::String(next_fb));
                    }
                }
                if let Some(members) = obj.get("proxies").and_then(Value::as_array) {
                    let next_members: Vec<Value> = members
                        .iter()
                        .map(|item| match item.as_str() {
                            Some(s) => {
                                Value::String(resolve_ref(s, &rename_map, &all_trimmed_names))
                            }
                            None => item.clone(),
                        })
                        .collect();
                    group.insert("proxies".to_string(), Value::Array(next_members));
                }
                Value::Object(group)
            })
            .collect();
        next_root.insert("proxy-groups".to_string(), Value::Array(next_list));
    }

    if !rename_map.is_empty() {
        if let Some(rules) = root.get("rules").and_then(Value::as_array) {
            let next_rules: Vec<Value> = rules
                .iter()
                .map(|item| match item.as_str() {
                    Some(s) => {
                        Value::String(rewrite_rule_target(s, &rename_map, &all_trimmed_names))
                    }
                    None => item.clone(),
                })
                .collect();
            next_root.insert("rules".to_string(), Value::Array(next_rules));
        }
        if let Some(sub_rules) = root.get("sub-rules").and_then(Value::as_object) {
            let mut next_sub = Map::with_capacity(sub_rules.len());
            for (key, value) in sub_rules {
                let next_val = match value.as_array() {
                    Some(arr) => Value::Array(
                        arr.iter()
                            .map(|item| match item.as_str() {
                                Some(s) => Value::String(rewrite_rule_target(
                                    s,
                                    &rename_map,
                                    &all_trimmed_names,
                                )),
                                None => item.clone(),
                            })
                            .collect(),
                    ),
                    None => value.clone(),
                };
                next_sub.insert(key.clone(), next_val);
            }
            next_root.insert("sub-rules".to_string(), Value::Object(next_sub));
        }
    }

    Value::Object(next_root)
}

fn value_as_string(v: &Value) -> String {
    match v {
        Value::String(s) => s.clone(),
        Value::Bool(b) => b.to_string(),
        Value::Number(n) => n.to_string(),
        Value::Null => "null".to_string(),
        other => other.to_string(),
    }
}

fn dedupe_existing(names: &[String], available: &HashSet<String>) -> Vec<String> {
    let mut seen = HashSet::new();
    let mut result = Vec::new();
    for raw in names {
        let name = raw.trim();
        if available.contains(name) && seen.insert(name.to_string()) {
            result.push(name.to_string());
        }
    }
    result
}

fn is_pure_reserved_group(group: &Map<String, Value>) -> bool {
    if group.get("include-all").and_then(Value::as_bool) == Some(true)
        || group.get("include-all-proxies").and_then(Value::as_bool) == Some(true)
        || group.get("include-all-providers").and_then(Value::as_bool) == Some(true)
        || group
            .get("use")
            .and_then(Value::as_array)
            .is_some_and(|a| !a.is_empty())
    {
        return false;
    }
    let Some(members) = group.get("proxies").and_then(Value::as_array) else {
        return false;
    };
    if members.is_empty() {
        return false;
    }
    members
        .iter()
        .all(|item| PROXY_CHAIN_RESERVED_NAMES.contains(&value_as_string(item).trim()))
}

pub fn extract_all_raw_proxy_names(raw_config: &Value) -> HashSet<String> {
    let mut names = HashSet::new();
    let Some(list) = raw_config.get("proxies").and_then(Value::as_array) else {
        return names;
    };
    for entry in list {
        if let Some(name) = entry.get("name").and_then(Value::as_str) {
            let trimmed = name.trim();
            if !trimmed.is_empty() {
                names.insert(trimmed.to_string());
            }
        }
    }
    names
}

pub fn extract_duplicate_raw_proxy_names(raw_config: &Value) -> HashSet<String> {
    let mut seen = HashSet::new();
    let mut dups = HashSet::new();
    let Some(list) = raw_config.get("proxies").and_then(Value::as_array) else {
        return dups;
    };
    for entry in list {
        if let Some(name) = entry.get("name").and_then(Value::as_str) {
            let trimmed = name.trim();
            if !trimmed.is_empty() && !seen.insert(trimmed.to_string()) {
                dups.insert(trimmed.to_string());
            }
        }
    }
    dups
}

pub fn extract_raw_proxy_names(raw_config: &Value) -> HashSet<String> {
    let mut names = HashSet::new();
    let Some(list) = raw_config.get("proxies").and_then(Value::as_array) else {
        return names;
    };
    for entry in list {
        if let Some(name) = entry.get("name").and_then(Value::as_str) {
            let trimmed = name.trim();
            if !trimmed.is_empty() && !trimmed.starts_with(PROXY_CHAIN_DERIVED_PREFIX) {
                names.insert(trimmed.to_string());
            }
        }
    }
    names
}

pub fn extract_raw_group_names(raw_config: &Value) -> HashSet<String> {
    let mut names = HashSet::new();
    let Some(list) = raw_config.get("proxy-groups").and_then(Value::as_array) else {
        return names;
    };
    for entry in list {
        if let Some(name) = entry.get("name").and_then(Value::as_str) {
            let trimmed = name.trim();
            if !trimmed.is_empty() {
                names.insert(trimmed.to_string());
            }
        }
    }
    names
}

pub fn extract_selectable_relay_group_names(raw_config: &Value) -> HashSet<String> {
    extract_raw_group_names(raw_config)
        .into_iter()
        .filter(|name| !is_reserved_or_derived_proxy_chain_name(name))
        .collect()
}

fn build_group_edges(
    raw_groups_list: &[Value],
    raw_group_names: &HashSet<String>,
) -> HashMap<String, HashSet<String>> {
    let mut edges = HashMap::new();
    for entry in raw_groups_list {
        let Some(name) = entry.get("name").and_then(Value::as_str) else {
            continue;
        };
        let group_name = name.trim();
        if group_name.is_empty() {
            continue;
        }
        let Some(members) = entry.get("proxies").and_then(Value::as_array) else {
            continue;
        };
        let mut targets = HashSet::new();
        for item in members {
            let member = value_as_string(item);
            let member_trimmed = member.trim();
            if raw_group_names.contains(member_trimmed) {
                targets.insert(member_trimmed.to_string());
            }
        }
        if !targets.is_empty() {
            edges.insert(group_name.to_string(), targets);
        }
    }
    edges
}

fn reachable_groups_from(
    seeds: &[String],
    edges: &HashMap<String, HashSet<String>>,
) -> HashSet<String> {
    let mut visited = HashSet::new();
    let mut stack = Vec::new();
    for seed in seeds {
        if visited.insert(seed.clone()) {
            stack.push(seed.clone());
        }
    }
    while let Some(current) = stack.pop() {
        if let Some(next) = edges.get(&current) {
            for target in next {
                if visited.insert(target.clone()) {
                    stack.push(target.clone());
                }
            }
        }
    }
    visited
}

pub fn validate_proxy_chain_fields(
    chain: &ProxyChain,
    existing_chain_names: &HashSet<String>,
    raw_proxy_all_names: &HashSet<String>,
    raw_group_names: &HashSet<String>,
) -> Option<ProxyChainValidationError> {
    let trimmed_name = chain.name.trim();
    if trimmed_name.is_empty() {
        return Some(ProxyChainValidationError::EmptyName);
    }
    if is_reserved_or_derived_proxy_chain_name(trimmed_name) {
        return Some(ProxyChainValidationError::ReservedOrDerivedName);
    }
    if existing_chain_names.contains(trimmed_name) {
        return Some(ProxyChainValidationError::DuplicateName);
    }
    if raw_proxy_all_names.contains(trimmed_name) || raw_group_names.contains(trimmed_name) {
        return Some(ProxyChainValidationError::ConflictsWithConfig);
    }
    let mut stages: Vec<Vec<String>> = chain
        .relay_stages()
        .into_iter()
        .map(|stage| {
            stage
                .iter()
                .map(|n| n.trim())
                .filter(|n| !n.is_empty())
                .map(str::to_string)
                .collect()
        })
        .collect();
    stages.push(
        chain
            .landing_nodes
            .iter()
            .map(|n| n.trim())
            .filter(|n| !n.is_empty())
            .map(str::to_string)
            .collect(),
    );
    if stages.len() > PROXY_CHAIN_MAX_HOPS {
        return Some(ProxyChainValidationError::TooManyHops);
    }
    let mut stage_sets = Vec::with_capacity(stages.len());
    for stage in stages {
        if stage.is_empty() {
            return Some(ProxyChainValidationError::EmptyNodes);
        }
        stage_sets.push(stage.into_iter().collect::<HashSet<_>>());
    }
    for stage_set in stage_sets.iter().skip(1) {
        if stage_set.iter().any(|n| raw_group_names.contains(n)) {
            return Some(ProxyChainValidationError::GroupNotAllowedInHop);
        }
    }
    let mut seen_across = HashSet::new();
    for stage_set in &stage_sets {
        for node in stage_set {
            if !seen_across.insert(node.clone()) {
                return Some(ProxyChainValidationError::OverlappingNodes);
            }
        }
    }
    let counts: Vec<usize> = stage_sets.iter().map(HashSet::len).collect();
    if !can_set_proxy_chain_hop_counts(&counts) {
        return Some(if counts.len() == 2 {
            ProxyChainValidationError::SideCountLimit
        } else {
            ProxyChainValidationError::CombinationLimit
        });
    }
    if counts.iter().any(|&c| c > 1) {
        return validate_proxy_chain_test_settings(
            &chain.test_url,
            &chain.expected_status,
            chain.interval,
            chain.timeout,
            chain.max_failed_times,
            chain.tolerance,
            chain.strategy,
        );
    }
    None
}

pub fn find_proxy_chain_name_conflicts(
    chains: &[ProxyChain],
    raw_config: &Value,
) -> Vec<ProxyChainConflict> {
    let normalized = normalize_config_names(raw_config);
    let raw_proxy_all_names = extract_all_raw_proxy_names(&normalized);
    let raw_group_names = extract_raw_group_names(&normalized);
    let duplicate_proxies = extract_duplicate_raw_proxy_names(&normalized);
    let mut seen_chain_names = HashSet::new();
    let mut conflicts = Vec::new();
    for chain in chains {
        let trimmed_name = chain.name.trim();
        if trimmed_name.is_empty() {
            conflicts.push(ProxyChainConflict {
                chain_id: chain.id,
                chain_name: chain.name.clone(),
                reason: ProxyChainConflictReason::EmptyName,
                detail: None,
            });
            continue;
        }
        if is_reserved_or_derived_proxy_chain_name(trimmed_name) {
            conflicts.push(ProxyChainConflict {
                chain_id: chain.id,
                chain_name: trimmed_name.to_string(),
                reason: ProxyChainConflictReason::ReservedOrDerivedName,
                detail: None,
            });
            continue;
        }
        if !seen_chain_names.insert(trimmed_name.to_string()) {
            conflicts.push(ProxyChainConflict {
                chain_id: chain.id,
                chain_name: trimmed_name.to_string(),
                reason: ProxyChainConflictReason::DuplicateChainName,
                detail: None,
            });
            continue;
        }
        if raw_proxy_all_names.contains(trimmed_name) {
            conflicts.push(ProxyChainConflict {
                chain_id: chain.id,
                chain_name: trimmed_name.to_string(),
                reason: ProxyChainConflictReason::ConflictsWithProxy,
                detail: None,
            });
            continue;
        }
        if raw_group_names.contains(trimmed_name) {
            conflicts.push(ProxyChainConflict {
                chain_id: chain.id,
                chain_name: trimmed_name.to_string(),
                reason: ProxyChainConflictReason::ConflictsWithGroup,
                detail: None,
            });
            continue;
        }
        let mut referenced = HashSet::new();
        for stage in chain.relay_stages() {
            for name in stage {
                referenced.insert(name.trim().to_string());
            }
        }
        for name in &chain.landing_nodes {
            referenced.insert(name.trim().to_string());
        }
        let dup_ref: Vec<String> = referenced
            .intersection(&duplicate_proxies)
            .cloned()
            .collect();
        if !dup_ref.is_empty() {
            conflicts.push(ProxyChainConflict {
                chain_id: chain.id,
                chain_name: trimmed_name.to_string(),
                reason: ProxyChainConflictReason::DuplicateNormalizedProxy,
                detail: Some(dup_ref.join(", ")),
            });
        }
    }
    conflicts
}

pub fn reconcile_proxy_chains(
    chains: &[ProxyChain],
    available_proxy_names: &HashSet<String>,
    available_group_names: &HashSet<String>,
    raw_config: Option<&Value>,
    allow_tiny_replace: bool,
) -> ProxyChainReconcileResult {
    let trimmed_available: HashSet<String> = available_proxy_names
        .iter()
        .map(|n| n.trim())
        .filter(|n| !n.is_empty())
        .map(str::to_string)
        .collect();
    let trimmed_groups: HashSet<String> = available_group_names
        .iter()
        .map(|n| n.trim())
        .filter(|n| !n.is_empty() && !is_reserved_or_derived_proxy_chain_name(n))
        .map(str::to_string)
        .collect();
    let available_entry_names: HashSet<String> = trimmed_available
        .union(&trimmed_groups)
        .cloned()
        .collect();
    if chains.is_empty() || trimmed_available.is_empty() {
        return ProxyChainReconcileResult {
            kept_chains: chains.to_vec(),
            removed_chains: Vec::new(),
            removed_nodes_by_chain: HashMap::new(),
            conflicts: Vec::new(),
            skipped_empty_subscription: !chains.is_empty() && trimmed_available.is_empty(),
            skipped_suspicious_shrink: false,
            available_node_count: trimmed_available.len(),
        };
    }

    let mut kept = Vec::new();
    let mut removed = Vec::new();
    let mut removed_nodes_by_chain = HashMap::new();
    let mut any_overlap = false;

    for chain in chains {
        if chain
            .relay_nodes
            .iter()
            .any(|n| available_entry_names.contains(n.trim()))
            || chain
                .extra_relay_hops
                .iter()
                .flatten()
                .any(|n| trimmed_available.contains(n.trim()))
            || chain
                .landing_nodes
                .iter()
                .any(|n| trimmed_available.contains(n.trim()))
        {
            any_overlap = true;
        }
        let valid_landings = dedupe_existing(&chain.landing_nodes, &trimmed_available);
        let mut used_in_later: HashSet<String> = valid_landings.iter().cloned().collect();
        let mut valid_extra_rev = Vec::with_capacity(chain.extra_relay_hops.len());
        for stage in chain.extra_relay_hops.iter().rev() {
            let valid_stage: Vec<String> = dedupe_existing(stage, &trimmed_available)
                .into_iter()
                .filter(|n| !used_in_later.contains(n))
                .collect();
            used_in_later.extend(valid_stage.iter().cloned());
            valid_extra_rev.push(valid_stage);
        }
        valid_extra_rev.reverse();
        let valid_extra_hops = valid_extra_rev;
        let valid_relays: Vec<String> = dedupe_existing(&chain.relay_nodes, &available_entry_names)
            .into_iter()
            .filter(|n| !used_in_later.contains(n))
            .collect();

        let mut removed_nodes = Vec::new();
        let mut seen_removed = HashSet::new();
        for n in &chain.relay_nodes {
            if !valid_relays.iter().any(|v| v == n.trim()) && seen_removed.insert(n.clone()) {
                removed_nodes.push(n.clone());
            }
        }
        for (i, stage) in chain.extra_relay_hops.iter().enumerate() {
            if let Some(valid_stage) = valid_extra_hops.get(i) {
                for n in stage {
                    if !valid_stage.iter().any(|v| v == n.trim())
                        && seen_removed.insert(n.clone())
                    {
                        removed_nodes.push(n.clone());
                    }
                }
            }
        }
        for n in &chain.landing_nodes {
            if !valid_landings.iter().any(|v| v == n.trim()) && seen_removed.insert(n.clone()) {
                removed_nodes.push(n.clone());
            }
        }

        if valid_relays.is_empty()
            || valid_extra_hops.iter().any(Vec::is_empty)
            || valid_landings.is_empty()
        {
            removed.push(chain.clone());
            continue;
        }
        let trimmed_name = chain.name.trim().to_string();
        if !removed_nodes.is_empty() {
            removed_nodes_by_chain.insert(trimmed_name.clone(), removed_nodes);
        }
        let mut updated = chain.clone();
        updated.name = trimmed_name;
        updated.relay_nodes = valid_relays;
        updated.extra_relay_hops = valid_extra_hops;
        updated.landing_nodes = valid_landings;
        kept.push(updated);
    }

    if !allow_tiny_replace
        && removed.len() == chains.len()
        && !any_overlap
        && trimmed_available.len() <= SUSPICIOUS_SHRINK_MAX_NODES
    {
        return ProxyChainReconcileResult {
            kept_chains: chains.to_vec(),
            removed_chains: Vec::new(),
            removed_nodes_by_chain: HashMap::new(),
            conflicts: Vec::new(),
            skipped_empty_subscription: false,
            skipped_suspicious_shrink: true,
            available_node_count: trimmed_available.len(),
        };
    }

    let conflicts = match raw_config {
        Some(cfg) => find_proxy_chain_name_conflicts(&kept, cfg),
        None => Vec::new(),
    };
    ProxyChainReconcileResult {
        kept_chains: kept,
        removed_chains: removed,
        removed_nodes_by_chain,
        conflicts,
        skipped_empty_subscription: false,
        skipped_suspicious_shrink: false,
        available_node_count: trimmed_available.len(),
    }
}

pub fn extract_raw_proxy_map(raw_config: &Value) -> HashMap<String, Map<String, Value>> {
    let mut result = HashMap::new();
    let Some(list) = raw_config.get("proxies").and_then(Value::as_array) else {
        return result;
    };
    for entry in list {
        let Some(obj) = entry.as_object() else {
            continue;
        };
        let Some(name) = obj.get("name").and_then(Value::as_str) else {
            continue;
        };
        let trimmed = name.trim();
        if !trimmed.is_empty()
            && !trimmed.starts_with(PROXY_CHAIN_DERIVED_PREFIX)
            && !result.contains_key(trimmed)
        {
            let mut copy = obj.clone();
            copy.insert("name".to_string(), Value::String(trimmed.to_string()));
            result.insert(trimmed.to_string(), copy);
        }
    }
    result
}

struct BuiltDerivedProxies {
    proxies: Vec<Value>,
    exposed_derived_names: Vec<String>,
    all_derived_names: HashSet<String>,
    entry_relay_groups: Vec<String>,
    error_reason: Option<ProxyChainConflictReason>,
    error_detail: Option<String>,
}

fn expand_relays(relay_stages: &[Vec<String>], stage_index: usize) -> Vec<Vec<String>> {
    let stage = &relay_stages[stage_index];
    if stage_index + 1 >= relay_stages.len() {
        return stage.iter().map(|n| vec![n.clone()]).collect();
    }
    let inner = expand_relays(relay_stages, stage_index + 1);
    let mut out = Vec::with_capacity(inner.len().saturating_mul(stage.len()));
    for suffix in &inner {
        for node in stage {
            let mut path = Vec::with_capacity(1 + suffix.len());
            path.push(node.clone());
            path.extend(suffix.iter().cloned());
            out.push(path);
        }
    }
    out
}

fn build_chain_derived_proxies(
    chain: &ProxyChain,
    proxy_map: &HashMap<String, Map<String, Value>>,
    available_proxy_names: &HashSet<String>,
    available_entry_group_names: &HashSet<String>,
    duplicate_proxies: &HashSet<String>,
    taken_global_names: &HashSet<String>,
) -> BuiltDerivedProxies {
    let empty_with = |reason: Option<ProxyChainConflictReason>, detail: Option<String>| {
        BuiltDerivedProxies {
            proxies: Vec::new(),
            exposed_derived_names: Vec::new(),
            all_derived_names: HashSet::new(),
            entry_relay_groups: Vec::new(),
            error_reason: reason,
            error_detail: detail,
        }
    };

    let all_entry_names: HashSet<String> = available_proxy_names
        .union(available_entry_group_names)
        .cloned()
        .collect();
    let landings = dedupe_existing(&chain.landing_nodes, available_proxy_names);
    let mut used_in_later: HashSet<String> = landings.iter().cloned().collect();
    let mut extra_rev = Vec::with_capacity(chain.extra_relay_hops.len());
    for stage in chain.extra_relay_hops.iter().rev() {
        let valid_stage: Vec<String> = dedupe_existing(stage, available_proxy_names)
            .into_iter()
            .filter(|n| !used_in_later.contains(n))
            .collect();
        used_in_later.extend(valid_stage.iter().cloned());
        extra_rev.push(valid_stage);
    }
    extra_rev.reverse();
    let extra_hops = extra_rev;
    let entry_relays: Vec<String> = dedupe_existing(&chain.relay_nodes, &all_entry_names)
        .into_iter()
        .filter(|n| !used_in_later.contains(n))
        .collect();
    let mut relay_stages = Vec::with_capacity(1 + extra_hops.len());
    relay_stages.push(entry_relays.clone());
    relay_stages.extend(extra_hops.iter().cloned());

    if landings.is_empty() || relay_stages.iter().any(Vec::is_empty) {
        return empty_with(None, None);
    }

    let mut referenced_proxies = HashSet::new();
    for name in &entry_relays {
        if available_proxy_names.contains(name) {
            referenced_proxies.insert(name.clone());
        }
    }
    for stage in &extra_hops {
        for name in stage {
            referenced_proxies.insert(name.clone());
        }
    }
    for name in &landings {
        referenced_proxies.insert(name.clone());
    }
    let dup_ref: Vec<String> = referenced_proxies
        .intersection(duplicate_proxies)
        .cloned()
        .collect();
    if !dup_ref.is_empty() {
        return empty_with(
            Some(ProxyChainConflictReason::DuplicateNormalizedProxy),
            Some(dup_ref.join(", ")),
        );
    }

    let mut stage_counts: Vec<usize> = relay_stages.iter().map(Vec::len).collect();
    stage_counts.push(landings.len());
    if !can_set_proxy_chain_hop_counts(&stage_counts) {
        let reason = if stage_counts.len() == 2 {
            ProxyChainConflictReason::SideCountLimit
        } else {
            ProxyChainConflictReason::CombinationLimit
        };
        return empty_with(Some(reason), None);
    }

    let mut taken_in_chain = HashSet::new();
    let mut intermediate_key_to_name: HashMap<String, String> = HashMap::new();
    let mut chain_proxies = Vec::new();
    let mut derived_names = Vec::new();
    let mut all_derived_names = HashSet::new();
    let entry_relay_groups: Vec<String> = entry_relays
        .iter()
        .filter(|n| available_entry_group_names.contains(*n))
        .cloned()
        .collect();

    let relay_paths = expand_relays(&relay_stages, 0);
    for landing_name in &landings {
        let Some(landing_map) = proxy_map.get(landing_name) else {
            continue;
        };
        for relay_path in &relay_paths {
            let Some(first_relay) = relay_path.first() else {
                continue;
            };
            let mut prev_name = first_relay.clone();
            for hop in 1..relay_path.len() {
                let hop_node = &relay_path[hop];
                let prefix = &relay_path[..=hop];
                let prefix_key = serde_json::to_string(prefix).unwrap_or_default();
                let inter_name = match intermediate_key_to_name.get(&prefix_key) {
                    Some(existing) => existing.clone(),
                    None => {
                        let name = build_proxy_chain_derived_name(
                            chain.id,
                            "",
                            prefix,
                            &mut taken_in_chain,
                            true,
                        );
                        if taken_global_names.contains(&name) {
                            return empty_with(
                                Some(ProxyChainConflictReason::DerivedNameCollision),
                                Some(name),
                            );
                        }
                        let Some(hop_map) = proxy_map.get(hop_node) else {
                            continue;
                        };
                        let mut inter_map = hop_map.clone();
                        inter_map.insert("name".to_string(), Value::String(name.clone()));
                        inter_map.insert(
                            "dialer-proxy".to_string(),
                            Value::String(prev_name.clone()),
                        );
                        intermediate_key_to_name.insert(prefix_key, name.clone());
                        chain_proxies.push(Value::Object(inter_map));
                        all_derived_names.insert(name.clone());
                        name
                    }
                };
                prev_name = inter_name;
            }
            let derived_name = build_proxy_chain_derived_name(
                chain.id,
                landing_name,
                relay_path,
                &mut taken_in_chain,
                false,
            );
            if taken_global_names.contains(&derived_name) {
                return empty_with(
                    Some(ProxyChainConflictReason::DerivedNameCollision),
                    Some(derived_name),
                );
            }
            let mut derived_map = landing_map.clone();
            derived_map.insert("name".to_string(), Value::String(derived_name.clone()));
            derived_map.insert("dialer-proxy".to_string(), Value::String(prev_name));
            chain_proxies.push(Value::Object(derived_map));
            derived_names.push(derived_name.clone());
            all_derived_names.insert(derived_name);
        }
    }

    BuiltDerivedProxies {
        proxies: chain_proxies,
        exposed_derived_names: derived_names,
        all_derived_names,
        entry_relay_groups,
        error_reason: None,
        error_detail: None,
    }
}

pub fn compute_proxy_chain_derived_names(
    chain: &ProxyChain,
    raw_config: &Value,
) -> HashSet<String> {
    let normalized = normalize_config_names(raw_config);
    let proxy_map = extract_raw_proxy_map(&normalized);
    if proxy_map.is_empty() {
        return HashSet::new();
    }
    let available: HashSet<String> = proxy_map.keys().cloned().collect();
    let entry_groups = extract_selectable_relay_group_names(&normalized);
    build_chain_derived_proxies(
        chain,
        &proxy_map,
        &available,
        &entry_groups,
        &HashSet::new(),
        &HashSet::new(),
    )
    .all_derived_names
}

pub fn apply_proxy_chains_to_config(raw_config: &Value, chains: &[ProxyChain]) -> Value {
    apply_proxy_chains_with_metadata(raw_config, chains).config
}

pub fn apply_proxy_chains_with_metadata(
    raw_config: &Value,
    chains: &[ProxyChain],
) -> ProxyChainApplyResult {
    let normalized_config = normalize_config_names(raw_config);
    let unchanged = |cfg: Value, conflicts: Vec<ProxyChainConflict>| ProxyChainApplyResult {
        config: cfg,
        generated_group_names: HashSet::new(),
        conflicts,
    };
    if chains.is_empty() {
        return unchanged(normalized_config, Vec::new());
    }
    let Some(raw_proxies) = normalized_config.get("proxies").and_then(Value::as_array) else {
        return unchanged(normalized_config, Vec::new());
    };
    let proxy_map = extract_raw_proxy_map(&normalized_config);
    if proxy_map.is_empty() {
        return unchanged(normalized_config, Vec::new());
    }
    let available_names: HashSet<String> = proxy_map.keys().cloned().collect();
    let raw_proxy_all_names = extract_all_raw_proxy_names(&normalized_config);
    let raw_group_names = extract_raw_group_names(&normalized_config);
    let duplicate_proxies = extract_duplicate_raw_proxy_names(&normalized_config);
    let raw_groups_list: &[Value] = normalized_config
        .get("proxy-groups")
        .and_then(Value::as_array)
        .map_or(&[], Vec::as_slice);
    let mut taken_global_names: HashSet<String> = PROXY_CHAIN_RESERVED_NAMES
        .iter()
        .map(|s| (*s).to_string())
        .collect();
    taken_global_names.extend(raw_proxy_all_names.iter().cloned());
    taken_global_names.extend(raw_group_names.iter().cloned());

    let mut added_proxies = Vec::new();
    let mut added_groups = Vec::new();
    let mut exposed_group_names = Vec::new();
    let mut blocked_target_groups: HashMap<String, HashSet<String>> = HashMap::new();
    let mut conflicts = Vec::new();
    let mut seen_chain_names = HashSet::new();
    let selectable_relay_groups = extract_selectable_relay_group_names(&normalized_config);
    let group_edges = build_group_edges(raw_groups_list, &raw_group_names);

    for chain in chains {
        let group_name = chain.name.trim();
        if group_name.is_empty() {
            conflicts.push(ProxyChainConflict {
                chain_id: chain.id,
                chain_name: chain.name.clone(),
                reason: ProxyChainConflictReason::EmptyName,
                detail: None,
            });
            continue;
        }
        if is_reserved_or_derived_proxy_chain_name(group_name) {
            conflicts.push(ProxyChainConflict {
                chain_id: chain.id,
                chain_name: group_name.to_string(),
                reason: ProxyChainConflictReason::ReservedOrDerivedName,
                detail: None,
            });
            continue;
        }
        if !seen_chain_names.insert(group_name.to_string()) {
            conflicts.push(ProxyChainConflict {
                chain_id: chain.id,
                chain_name: group_name.to_string(),
                reason: ProxyChainConflictReason::DuplicateChainName,
                detail: None,
            });
            continue;
        }
        if raw_proxy_all_names.contains(group_name) {
            conflicts.push(ProxyChainConflict {
                chain_id: chain.id,
                chain_name: group_name.to_string(),
                reason: ProxyChainConflictReason::ConflictsWithProxy,
                detail: None,
            });
            continue;
        }
        if raw_group_names.contains(group_name) {
            conflicts.push(ProxyChainConflict {
                chain_id: chain.id,
                chain_name: group_name.to_string(),
                reason: ProxyChainConflictReason::ConflictsWithGroup,
                detail: None,
            });
            continue;
        }

        let built = build_chain_derived_proxies(
            chain,
            &proxy_map,
            &available_names,
            &selectable_relay_groups,
            &duplicate_proxies,
            &taken_global_names,
        );
        if let Some(reason) = built.error_reason {
            conflicts.push(ProxyChainConflict {
                chain_id: chain.id,
                chain_name: group_name.to_string(),
                reason,
                detail: built.error_detail,
            });
            continue;
        }
        if built.exposed_derived_names.is_empty() {
            continue;
        }

        let derived_names = built.exposed_derived_names;
        taken_global_names.insert(group_name.to_string());
        taken_global_names.extend(built.all_derived_names);
        added_proxies.extend(built.proxies);
        if !built.entry_relay_groups.is_empty() {
            blocked_target_groups.insert(
                group_name.to_string(),
                reachable_groups_from(&built.entry_relay_groups, &group_edges),
            );
        }

        let derived_vals: Vec<Value> = derived_names.iter().cloned().map(Value::String).collect();
        let mut group_obj = Map::new();
        group_obj.insert("name".to_string(), Value::String(group_name.to_string()));
        if derived_names.len() == 1 {
            group_obj.insert("type".to_string(), Value::String("select".to_string()));
            group_obj.insert("proxies".to_string(), Value::Array(derived_vals));
        } else {
            let raw_expected = chain.expected_status.trim();
            let expected_status =
                if !raw_expected.is_empty() && is_valid_proxy_chain_expected_status(raw_expected) {
                    raw_expected
                } else {
                    ""
                };
            let raw_url = chain.test_url.trim();
            let test_url = if !raw_url.is_empty() && is_valid_proxy_chain_test_url(raw_url) {
                raw_url
            } else {
                DEFAULT_TEST_URL
            };
            group_obj.insert(
                "type".to_string(),
                Value::String(chain.strategy.yaml_value().to_string()),
            );
            group_obj.insert("proxies".to_string(), Value::Array(derived_vals));
            group_obj.insert("url".to_string(), Value::String(test_url.to_string()));
            if chain.interval > 0 {
                group_obj.insert("interval".to_string(), Value::from(chain.interval));
            }
            if chain.timeout > 0 {
                group_obj.insert("timeout".to_string(), Value::from(chain.timeout));
            }
            if chain.max_failed_times > 0 {
                group_obj.insert(
                    "max-failed-times".to_string(),
                    Value::from(chain.max_failed_times),
                );
            }
            group_obj.insert("lazy".to_string(), Value::Bool(chain.lazy));
            group_obj.insert(
                "empty-fallback".to_string(),
                Value::String("REJECT".to_string()),
            );
            if !expected_status.is_empty() {
                group_obj.insert(
                    "expected-status".to_string(),
                    Value::String(expected_status.to_string()),
                );
            }
            if chain.strategy == ProxyChainStrategy::UrlTest && chain.tolerance > 0 {
                group_obj.insert("tolerance".to_string(), Value::from(chain.tolerance));
            }
        }
        added_groups.push(Value::Object(group_obj));
        exposed_group_names.push(group_name.to_string());
    }

    if exposed_group_names.is_empty() {
        return unchanged(normalized_config, conflicts);
    }

    let mut updated_groups = Vec::with_capacity(raw_groups_list.len());
    for raw_group in raw_groups_list {
        let Some(obj) = raw_group.as_object() else {
            continue;
        };
        let mut group = obj.clone();
        if group.get("include-all").and_then(Value::as_bool) == Some(true)
            || group.get("include-all-proxies").and_then(Value::as_bool) == Some(true)
        {
            let existing = group.get("exclude-filter").and_then(Value::as_str);
            let merged = merge_exclude_filter(existing, PROXY_CHAIN_EXCLUDE_PATTERN);
            group.insert("exclude-filter".to_string(), Value::String(merged));
        }
        let ty = group.get("type").and_then(Value::as_str);
        let name = group.get("name").and_then(Value::as_str).unwrap_or("");
        let is_hidden = group.get("hidden").and_then(Value::as_bool) == Some(true);
        let is_auto = ty.is_some_and(|t| AUTO_GROUP_TYPES.contains(&t));
        if !is_auto && !is_hidden && name != "GLOBAL" && !is_pure_reserved_group(&group) {
            let mut proxies: Vec<String> = group
                .get("proxies")
                .and_then(Value::as_array)
                .map(|arr| arr.iter().map(value_as_string).collect())
                .unwrap_or_default();
            for chain_name in &exposed_group_names {
                if blocked_target_groups
                    .get(chain_name)
                    .is_some_and(|blocked| blocked.contains(name))
                {
                    continue;
                }
                if !proxies.contains(chain_name) {
                    proxies.push(chain_name.clone());
                }
            }
            group.insert(
                "proxies".to_string(),
                Value::Array(proxies.into_iter().map(Value::String).collect()),
            );
        }
        updated_groups.push(Value::Object(group));
    }

    let mut next_root = normalized_config.as_object().cloned().unwrap_or_default();
    let mut next_proxies = raw_proxies.clone();
    next_proxies.extend(added_proxies);
    next_root.insert("proxies".to_string(), Value::Array(next_proxies));
    updated_groups.extend(added_groups);
    next_root.insert("proxy-groups".to_string(), Value::Array(updated_groups));
    ProxyChainApplyResult {
        config: Value::Object(next_root),
        generated_group_names: exposed_group_names.into_iter().collect(),
        conflicts,
    }
}

pub fn clean_removed_proxy_chains_from_profile(
    state: &ProfileChainSelectionState,
    removed_names: &HashSet<String>,
    removed_chain_ids: &HashSet<i64>,
) -> ProfileChainSelectionState {
    if removed_names.is_empty() && removed_chain_ids.is_empty() {
        return state.clone();
    }
    let prefixes: Vec<String> = removed_chain_ids
        .iter()
        .map(|id| format!("{PROXY_CHAIN_DERIVED_PREFIX}{id}_"))
        .collect();
    let is_removed = |v: &str| {
        removed_names.contains(v) || prefixes.iter().any(|p| v.starts_with(p.as_str()))
    };
    ProfileChainSelectionState {
        selected_map: state
            .selected_map
            .iter()
            .filter(|(k, v)| !is_removed(k) && !is_removed(v))
            .map(|(k, v)| (k.clone(), v.clone()))
            .collect(),
        unfold_set: state
            .unfold_set
            .iter()
            .filter(|n| !is_removed(n))
            .cloned()
            .collect(),
        current_group_name: state
            .current_group_name
            .clone()
            .filter(|n| !is_removed(n)),
        match_target: state.match_target.clone().filter(|n| !is_removed(n)),
        proxy_fallback_group: state
            .proxy_fallback_group
            .clone()
            .filter(|n| !is_removed(n)),
    }
}

pub fn prune_stale_proxy_chain_selections(
    state: &ProfileChainSelectionState,
    chain_id: i64,
    chain_name: &str,
    valid_derived_names: &HashSet<String>,
    is_select_group: bool,
) -> ProfileChainSelectionState {
    let prefix = format!("{PROXY_CHAIN_DERIVED_PREFIX}{chain_id}_");
    let is_stale = |v: &str| v.starts_with(&prefix) && !valid_derived_names.contains(v);
    ProfileChainSelectionState {
        selected_map: state
            .selected_map
            .iter()
            .filter(|(k, v)| {
                !is_stale(k)
                    && !is_stale(v)
                    && !(k.as_str() == chain_name && !is_select_group && v.starts_with(&prefix))
            })
            .map(|(k, v)| (k.clone(), v.clone()))
            .collect(),
        unfold_set: state
            .unfold_set
            .iter()
            .filter(|n| !is_stale(n))
            .cloned()
            .collect(),
        current_group_name: state.current_group_name.clone().filter(|n| !is_stale(n)),
        match_target: state.match_target.clone().filter(|n| !is_stale(n)),
        proxy_fallback_group: state.proxy_fallback_group.clone().filter(|n| !is_stale(n)),
    }
}

pub fn rename_proxy_chain_in_profile(
    state: &ProfileChainSelectionState,
    old_name: &str,
    new_name: &str,
) -> ProfileChainSelectionState {
    if old_name == new_name {
        return state.clone();
    }
    let map_name = |v: &str| {
        if v == old_name {
            new_name.to_string()
        } else {
            v.to_string()
        }
    };
    ProfileChainSelectionState {
        selected_map: state
            .selected_map
            .iter()
            .map(|(k, v)| (map_name(k), map_name(v)))
            .collect(),
        unfold_set: state.unfold_set.iter().map(|n| map_name(n)).collect(),
        current_group_name: state.current_group_name.as_deref().map(map_name),
        match_target: state.match_target.as_deref().map(map_name),
        proxy_fallback_group: state.proxy_fallback_group.as_deref().map(map_name),
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    fn sample_chain(id: i64, name: &str, relay: &[&str], landing: &[&str]) -> ProxyChain {
        ProxyChain {
            id,
            profile_id: 1,
            name: name.to_string(),
            relay_nodes: relay.iter().map(|s| (*s).to_string()).collect(),
            extra_relay_hops: Vec::new(),
            landing_nodes: landing.iter().map(|s| (*s).to_string()).collect(),
            strategy: ProxyChainStrategy::Fallback,
            test_url: DEFAULT_TEST_URL.to_string(),
            interval: 15,
            timeout: 6000,
            max_failed_times: 2,
            lazy: false,
            tolerance: 50,
            expected_status: String::new(),
            order: None,
        }
    }

    #[test]
    fn validates_and_expands_chain_with_relay_cycle_guard() {
        let cfg = json!({
            "proxies": [
                {"name": "R1", "type": "ss"},
                {"name": "L1", "type": "vmess"}
            ],
            "proxy-groups": [
                {"name": "Main", "type": "select", "proxies": ["R1", "L1"], "include-all": true},
                {"name": "RelayGrp", "type": "select", "proxies": ["SubRelay"]},
                {"name": "SubRelay", "type": "select", "proxies": ["R1"]}
            ]
        });
        let chain = sample_chain(7, "ChainA", &["RelayGrp"], &["L1"]);
        let res = apply_proxy_chains_with_metadata(&cfg, &[chain]);
        assert!(res.conflicts.is_empty());
        assert!(res.generated_group_names.contains("ChainA"));

        let groups = res.config["proxy-groups"].as_array().unwrap();
        let main = groups.iter().find(|g| g["name"] == "Main").unwrap();
        assert_eq!(main["exclude-filter"], "^__fc_chain__");
        assert!(main["proxies"]
            .as_array()
            .unwrap()
            .contains(&json!("ChainA")));

        let relay = groups.iter().find(|g| g["name"] == "RelayGrp").unwrap();
        assert!(!relay["proxies"]
            .as_array()
            .unwrap()
            .contains(&json!("ChainA")));
        let sub_relay = groups.iter().find(|g| g["name"] == "SubRelay").unwrap();
        assert!(!sub_relay["proxies"]
            .as_array()
            .unwrap()
            .contains(&json!("ChainA")));
    }

    #[test]
    fn formats_derived_display_names_and_handles_collisions() {
        let mut taken = HashSet::new();
        let a = build_proxy_chain_derived_name(1, "US", &["HK".into()], &mut taken, false);
        assert_eq!(a, "__fc_chain__1_US <- HK");
        assert_eq!(format_proxy_chain_display_name(&a), "US <- HK");
        let b = build_proxy_chain_derived_name(1, "US", &["HK".into()], &mut taken, false);
        assert!(b.contains("[h:"));
        assert_eq!(format_proxy_chain_display_name(&b), "US <- HK");
    }

    #[test]
    fn skips_suspicious_shrink_when_nodes_collapse() {
        let chains = vec![sample_chain(1, "C", &["R1"], &["L1"])];
        let available: HashSet<String> = ["notice-1".to_string(), "notice-2".to_string()]
            .into_iter()
            .collect();
        let res = reconcile_proxy_chains(&chains, &available, &HashSet::new(), None, false);
        assert!(res.skipped_suspicious_shrink);
        assert_eq!(res.kept_chains.len(), 1);
    }

    #[test]
    fn expected_status_and_url_checks() {
        assert!(is_valid_proxy_chain_expected_status("200,204/301-302"));
        assert!(!is_valid_proxy_chain_expected_status("99-200"));
        assert!(!is_valid_proxy_chain_expected_status("200-199"));
        assert!(is_valid_proxy_chain_test_url("https://1.1.1.1/generate_204"));
        assert!(!is_valid_proxy_chain_test_url("ftp://example.com"));
    }
}
