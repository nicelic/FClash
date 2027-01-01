use crate::common::PROXY_CHAIN_RESERVED_NAMES;
use crate::rule_fields::parse_raw_rule_fields;
use fc_yaml::{parse_yaml_to_json, write_yaml};
use serde::{Deserialize, Serialize};
use serde_json::{Map, Value};
use std::collections::{HashMap, HashSet};

pub const TEXT_INPUT_MAX_NAME: usize = 64;

const IMPORTED_SECTIONS: &[&str] = &[
    "proxies",
    "proxy-groups",
    "proxy-providers",
    "rule-providers",
    "rules",
    "dns",
    "ntp",
    "sniffer",
];

const PROXY_GROUP_TEXT_KEYS: &[&str] = &[
    "name",
    "url",
    "filter",
    "exclude-filter",
    "exclude-type",
    "expected-status",
    "hash-key",
    "default-selected",
    "empty-fallback",
    "icon",
];

const RULE_ACTIONS: &[&str] = &[
    "DOMAIN",
    "DOMAIN-SUFFIX",
    "DOMAIN-KEYWORD",
    "DOMAIN-REGEX",
    "DOMAIN-WILDCARD",
    "GEOSITE",
    "IP-CIDR",
    "IP-CIDR6",
    "IP-SUFFIX",
    "IP-ASN",
    "GEOIP",
    "SRC-GEOIP",
    "SRC-IP-ASN",
    "SRC-IP-CIDR",
    "SRC-IP-SUFFIX",
    "DST-PORT",
    "SRC-PORT",
    "IN-PORT",
    "IN-TYPE",
    "IN-USER",
    "IN-NAME",
    "REMATCH-NAME",
    "PROCESS-PATH",
    "PROCESS-PATH-REGEX",
    "PROCESS-PATH-WILDCARD",
    "PROCESS-NAME",
    "PROCESS-NAME-REGEX",
    "PROCESS-NAME-WILDCARD",
    "UID",
    "NETWORK",
    "DSCP",
    "RULE-SET",
    "AND",
    "OR",
    "NOT",
    "SUB-RULE",
    "MATCH",
];

const DNS_OVERRIDE_KEYS: &[&str] = &[
    "enable",
    "listen",
    "listen-routing-mark",
    "use-hosts",
    "use-system-hosts",
    "ipv6",
    "ipv6-timeout",
    "respect-rules",
    "prefer-h3",
    "cache-algorithm",
    "cache-max-size",
    "enhanced-mode",
    "fake-ip-range",
    "fake-ip-range6",
    "fake-ip-filter",
    "fake-ip-filter-mode",
    "fake-ip-disable-mapping",
    "fake-ip-ttl",
    "default-nameserver",
    "nameserver-policy",
    "nameserver",
    "fallback",
    "fallback-lazy-query",
    "proxy-server-nameserver",
    "proxy-server-nameserver-policy",
    "direct-nameserver",
    "direct-nameserver-follow-policy",
    "fallback-filter.geoip",
    "fallback-filter.geoip-code",
    "fallback-filter.geosite",
    "fallback-filter.ipcidr",
    "fallback-filter.domain",
];

const NTP_OVERRIDE_KEYS: &[&str] = &[
    "enable",
    "server",
    "port",
    "interval",
    "dialer-proxy",
    "write-to-system",
];

const SNIFFER_OVERRIDE_KEYS: &[&str] = &[
    "enable",
    "override-destination",
    "force-dns-mapping",
    "parse-pure-ip",
    "force-domain",
    "skip-domain",
    "skip-src-address",
    "skip-dst-address",
    "sniff.HTTP",
    "sniff.TLS",
    "sniff.QUIC",
];

const TUN_OVERRIDE_KEYS: &[&str] = &["disable-icmp-forwarding", "exclude-interface"];

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum CustomImportIssue {
    Unreadable,
    Entry,
    RuleType,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct CustomImportError {
    pub issue: CustomImportIssue,
    #[serde(default)]
    pub item: String,
    #[serde(default)]
    pub detail: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ProviderSourceKey {
    pub url: String,
    #[serde(default)]
    pub age_secret_key: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ImportedProvider {
    pub label: String,
    pub url: String,
    pub age_secret_key: String,
    pub content: String,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct CustomImportAppState {
    #[serde(default)]
    pub profile_labels: HashSet<String>,
    #[serde(default)]
    pub profile_sources: Vec<(ProviderSourceKey, String)>,
    #[serde(default)]
    pub rule_provider_labels: HashSet<String>,
    #[serde(default)]
    pub rule_provider_sources: Vec<(ProviderSourceKey, String)>,
    #[serde(default)]
    pub proxies: Vec<Map<String, Value>>,
    #[serde(default)]
    pub group_names: HashSet<String>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct CustomProfileImportResult {
    pub proxy_providers: Vec<ImportedProvider>,
    pub rule_providers: Vec<ImportedProvider>,
    pub proxies: Vec<Map<String, Value>>,
    pub dialers: HashMap<String, String>,
    pub proxy_groups: Vec<Map<String, Value>>,
    pub rules: Vec<String>,
    pub dns_override_keys: Vec<String>,
    pub dns_override: Map<String, Value>,
    pub ntp_override_keys: Vec<String>,
    pub ntp_override: Map<String, Value>,
    pub sniffer_override_keys: Vec<String>,
    pub sniffer_override: Map<String, Value>,
    pub tun_override_keys: Vec<String>,
    pub tun_override: Map<String, Value>,
    pub proxy_provider_options: HashMap<String, Map<String, Value>>,
    pub renamed_names: HashMap<String, String>,
    pub renamed_rule_sets: HashMap<String, String>,
}

fn value_as_string(v: &Value) -> String {
    match v {
        Value::String(s) => s.clone(),
        Value::Bool(b) => b.to_string(),
        Value::Number(n) => n.to_string(),
        Value::Null => String::new(),
        other => other.to_string(),
    }
}

fn take_chars(input: &str, max_len: usize) -> String {
    input.chars().take(max_len).collect()
}

pub fn unique_label_for(name: &str, fallback: &str, taken: &HashSet<String>) -> String {
    let base_raw = if !name.trim().is_empty() {
        name.trim()
    } else {
        fallback.trim()
    };
    let label = take_chars(base_raw, TEXT_INPUT_MAX_NAME).trim().to_string();
    if !taken.contains(&label) {
        return label;
    }
    let (stem, start_index) = parse_trailing_counter(&label);
    let mut index = start_index.saturating_add(1);
    loop {
        let suffix = format!("({index})");
        let max_stem = TEXT_INPUT_MAX_NAME.saturating_sub(suffix.len());
        let candidate = format!("{}{suffix}", take_chars(stem, max_stem));
        if !taken.contains(&candidate) {
            return candidate;
        }
        index = index.saturating_add(1);
    }
}

fn parse_trailing_counter(label: &str) -> (&str, u64) {
    let Some(without_close) = label.strip_suffix(')') else {
        return (label, 0);
    };
    let Some(open_idx) = without_close.rfind('(') else {
        return (label, 0);
    };
    let digits = &without_close[open_idx + 1..];
    if digits.is_empty() || digits.len() > 9 || !digits.bytes().all(|b| b.is_ascii_digit()) {
        return (label, 0);
    }
    let Ok(n) = digits.parse::<u64>() else {
        return (label, 0);
    };
    (&label[..open_idx], n)
}

pub fn free_proxy_name(base: &str, taken: &mut HashSet<String>) -> String {
    if taken.insert(base.to_string()) {
        return base.to_string();
    }
    let mut index = 1usize;
    loop {
        let candidate = format!("{base}-{index:02}");
        if taken.insert(candidate.clone()) {
            return candidate;
        }
        index += 1;
    }
}

fn credential_fields_for_type(ty: &str) -> &'static [&'static str] {
    match ty {
        "ss" | "ssr" | "trojan" | "anytls" | "hysteria2" => &["password"],
        "vmess" | "vless" => &["uuid"],
        "tuic" => &["uuid", "password"],
        "mieru" | "socks5" | "http" | "ssh" | "shadowquic" | "trusttunnel" | "naive"
        | "gost-relay" | "openvpn" => &["username", "password"],
        _ => &[],
    }
}

fn weakly_typed(v: &Value) -> Value {
    match v {
        Value::Object(map) => {
            let mut entries: Vec<(String, Value)> = map
                .iter()
                .map(|(k, val)| (k.clone(), weakly_typed(val)))
                .collect();
            entries.sort_by(|a, b| a.0.cmp(&b.0));
            let mut out = Map::with_capacity(entries.len());
            for (k, val) in entries {
                out.insert(k, val);
            }
            Value::Object(out)
        }
        Value::Array(arr) => Value::Array(arr.iter().map(weakly_typed).collect()),
        Value::Number(n) => Value::String(n.to_string()),
        other => other.clone(),
    }
}

fn comparable_key(def: &Map<String, Value>) -> String {
    let mut copy = def.clone();
    copy.remove("name");
    copy.remove("dialer-proxy");
    serde_json::to_string(&weakly_typed(&Value::Object(copy))).unwrap_or_default()
}

fn identity_key(def: &Map<String, Value>) -> Option<String> {
    let server = def.get("server").and_then(Value::as_str).unwrap_or("");
    let ty = def.get("type").and_then(Value::as_str).unwrap_or("");
    let creds = credential_fields_for_type(ty);
    if server.is_empty() || creds.is_empty() {
        return None;
    }
    let name = def.get("name").map(value_as_string).unwrap_or_default();
    let port = def.get("port").map(value_as_string);
    let mut parts = vec![
        Value::String(name),
        Value::String(ty.to_string()),
        Value::String(server.to_string()),
        port.map_or(Value::Null, Value::String),
    ];
    for &field in creds {
        parts.push(def.get(field).map_or(Value::Null, |v| {
            if v.is_null() {
                Value::Null
            } else {
                Value::String(value_as_string(v))
            }
        }));
    }
    serde_json::to_string(&parts).ok()
}

fn import_providers(
    section: Option<&Value>,
    labels: &HashSet<String>,
    sources: &[(ProviderSourceKey, String)],
    payload_key: &str,
    reads_age_secret_key: bool,
) -> (HashMap<String, String>, Vec<ImportedProvider>) {
    let mut taken = labels.clone();
    let mut by_source: HashMap<ProviderSourceKey, String> = sources.iter().cloned().collect();
    let mut by_url: HashMap<String, String> = HashMap::new();
    for (key, val) in sources {
        by_url.entry(key.url.clone()).or_insert_with(|| val.clone());
    }
    let mut names = HashMap::new();
    let mut added = Vec::new();
    let Some(map) = section.and_then(Value::as_object) else {
        return (names, added);
    };
    for (key, value) in map {
        let Some(provider) = value.as_object() else {
            continue;
        };
        if key.trim().is_empty() {
            continue;
        }
        let ty = provider
            .get("type")
            .map(value_as_string)
            .unwrap_or_default();
        let url = if ty == "http" {
            provider
                .get("url")
                .map(value_as_string)
                .map(|s| s.trim().to_string())
                .unwrap_or_default()
        } else {
            String::new()
        };
        let age_secret_key = if reads_age_secret_key && !url.is_empty() {
            provider
                .get("age-secret-key")
                .map(value_as_string)
                .map(|s| s.trim().to_string())
                .unwrap_or_default()
        } else {
            String::new()
        };
        let src_key = ProviderSourceKey {
            url: url.clone(),
            age_secret_key: age_secret_key.clone(),
        };
        let existing_label = if url.is_empty() {
            None
        } else if age_secret_key.is_empty() {
            by_url.get(&url).cloned()
        } else {
            by_source.get(&src_key).cloned()
        };
        let label = match existing_label {
            Some(found) => found,
            None => {
                let next_label = unique_label_for(key, key, &taken);
                taken.insert(next_label.clone());
                if !url.is_empty() {
                    by_source.insert(src_key, next_label.clone());
                    by_url
                        .entry(url.clone())
                        .or_insert_with(|| next_label.clone());
                }
                let content = if ty == "inline" {
                    match provider.get("payload").and_then(Value::as_array) {
                        Some(payload) => {
                            let mut obj = Map::new();
                            obj.insert(payload_key.to_string(), Value::Array(payload.clone()));
                            write_yaml(&Value::Object(obj))
                        }
                        None => String::new(),
                    }
                } else {
                    String::new()
                };
                added.push(ImportedProvider {
                    label: next_label.clone(),
                    url,
                    age_secret_key,
                    content,
                });
                next_label
            }
        };
        names.insert(key.clone(), label);
    }
    (names, added)
}

fn stringify_keys(map: &mut Map<String, Value>, keys: &[&str]) {
    for &key in keys {
        if let Some(val) = map.get(key) {
            if !val.is_null() && !val.is_string() {
                map.insert(key.to_string(), Value::String(value_as_string(val)));
            }
        }
    }
}

fn proxy_provider_options(
    section: Option<&Value>,
    names: &HashMap<String, String>,
) -> HashMap<String, Map<String, Value>> {
    let mut out = HashMap::new();
    let Some(map) = section.and_then(Value::as_object) else {
        return out;
    };
    for (key, value) in map {
        let (Some(label), Some(provider)) = (names.get(key), value.as_object()) else {
            continue;
        };
        let mut opt = Map::new();
        if let Some(hc) = provider.get("health-check").and_then(Value::as_object) {
            if hc.get("enable").and_then(Value::as_bool) == Some(true) {
                let mut hc_copy = hc.clone();
                stringify_keys(&mut hc_copy, &["url", "expected-status"]);
                opt.insert("health-check".to_string(), Value::Object(hc_copy));
            }
        }
        if let Some(f) = provider.get("filter") {
            opt.insert("filter".to_string(), f.clone());
        }
        if let Some(ef) = provider.get("exclude-filter") {
            opt.insert("exclude-filter".to_string(), ef.clone());
        }
        if let Some(ov) = provider.get("override").and_then(Value::as_object) {
            let mut ov_copy = ov.clone();
            stringify_keys(
                &mut ov_copy,
                &["additional-prefix", "additional-suffix", "ip-version"],
            );
            opt.insert("override".to_string(), Value::Object(ov_copy));
        }
        stringify_keys(&mut opt, &["filter", "exclude-filter"]);
        if !opt.is_empty() {
            out.insert(label.clone(), opt);
        }
    }
    out
}

fn renamed_list(value: Option<&Value>, names: &HashMap<String, String>) -> Vec<Value> {
    let Some(arr) = value.and_then(Value::as_array) else {
        return Vec::new();
    };
    let mut seen = HashSet::new();
    let mut out = Vec::new();
    for item in arr {
        let raw = value_as_string(item);
        let mapped = names.get(&raw).cloned().unwrap_or(raw);
        if seen.insert(mapped.clone()) {
            out.push(Value::String(mapped));
        }
    }
    out
}

fn filter_known_keys(
    section: &Map<String, Value>,
    allowed: &[&str],
    uppercase_nested: bool,
) -> (Vec<String>, Map<String, Value>) {
    let paths: HashSet<&str> = allowed.iter().copied().collect();
    let parents: HashSet<&str> = allowed
        .iter()
        .filter_map(|p| p.split_once('.').map(|(parent, _)| parent))
        .collect();
    let mut known = Map::new();
    let mut matched_keys = Vec::new();
    for (key, value) in section {
        if !parents.contains(key.as_str()) {
            if paths.contains(key.as_str()) {
                known.insert(key.clone(), value.clone());
                matched_keys.push(key.clone());
            }
        } else if let Some(nested) = value.as_object() {
            let mut filtered_nested = Map::new();
            for (field, fv) in nested {
                let norm = if uppercase_nested {
                    field.to_ascii_uppercase()
                } else {
                    field.clone()
                };
                let full_path = format!("{key}.{norm}");
                if paths.contains(full_path.as_str()) {
                    filtered_nested.insert(field.clone(), fv.clone());
                    matched_keys.push(full_path);
                }
            }
            if !filtered_nested.is_empty() {
                known.insert(key.clone(), Value::Object(filtered_nested));
            }
        }
    }
    (matched_keys, known)
}

fn map_name(obj: &Map<String, Value>) -> String {
    obj.get("name").map(value_as_string).unwrap_or_default()
}

pub fn read_custom_profile_import(
    yaml_bytes: &[u8],
    app: &CustomImportAppState,
) -> Result<CustomProfileImportResult, CustomImportError> {
    let text = std::str::from_utf8(yaml_bytes).map_err(|_| CustomImportError {
        issue: CustomImportIssue::Unreadable,
        item: String::new(),
        detail: "invalid utf-8".to_string(),
    })?;
    let document = parse_yaml_to_json(text).map_err(|err| CustomImportError {
        issue: CustomImportIssue::Unreadable,
        item: String::new(),
        detail: err.message,
    })?;
    let Some(root) = document.as_object() else {
        return Err(CustomImportError {
            issue: CustomImportIssue::Unreadable,
            item: String::new(),
            detail: "root must be a mapping".to_string(),
        });
    };
    if !IMPORTED_SECTIONS.iter().any(|sec| root.contains_key(*sec)) {
        return Err(CustomImportError {
            issue: CustomImportIssue::Unreadable,
            item: String::new(),
            detail: "no importable sections".to_string(),
        });
    }

    let (proxy_prov_names, proxy_prov_added) = import_providers(
        root.get("proxy-providers"),
        &app.profile_labels,
        &app.profile_sources,
        "proxies",
        true,
    );
    let (rule_prov_names, rule_prov_added) = import_providers(
        root.get("rule-providers"),
        &app.rule_provider_labels,
        &app.rule_provider_sources,
        "payload",
        false,
    );

    let groups: Vec<Map<String, Value>> = root
        .get("proxy-groups")
        .and_then(Value::as_array)
        .map(|arr| arr.iter().filter_map(|v| v.as_object().cloned()).collect())
        .unwrap_or_default();
    let proxies: Vec<Map<String, Value>> = root
        .get("proxies")
        .and_then(Value::as_array)
        .map(|arr| arr.iter().filter_map(|v| v.as_object().cloned()).collect())
        .unwrap_or_default();

    let mut held: HashMap<String, String> = HashMap::new();
    let mut identities: HashSet<String> = HashSet::new();
    let mut existing_names: HashSet<String> = HashSet::new();
    for def in &app.proxies {
        let name = map_name(def);
        if !name.is_empty() {
            held.entry(comparable_key(def))
                .or_insert_with(|| name.clone());
            if let Some(id) = identity_key(def) {
                identities.insert(id);
            }
            existing_names.insert(name);
        }
    }

    let mut kept: HashSet<String> = HashSet::new();
    for proxy in &proxies {
        let name = map_name(proxy);
        if !existing_names.contains(&name) && !app.group_names.contains(&name) {
            kept.insert(name);
        }
    }
    for group in &groups {
        let name = map_name(group);
        if !existing_names.contains(&name) {
            kept.insert(name);
        }
    }
    let mut taken: HashSet<String> = PROXY_CHAIN_RESERVED_NAMES
        .iter()
        .map(|s| (*s).to_string())
        .collect();
    taken.extend(existing_names);
    taken.extend(app.group_names.iter().cloned());
    taken.extend(kept.iter().cloned());

    let mut used = HashSet::new();
    let mut names: HashMap<String, String> = HashMap::new();
    let mut proxy_names: Vec<String> = Vec::with_capacity(proxies.len());
    let mut added_proxies: Vec<Map<String, Value>> = Vec::new();
    for proxy in &proxies {
        let name = map_name(proxy);
        let mut def = proxy.clone();
        def.remove("dialer-proxy");
        let imported = if let Some(same) = held.get(&comparable_key(&def)) {
            same.clone()
        } else if identity_key(&def).is_some_and(|id| identities.contains(&id)) {
            name.clone()
        } else {
            let next_name = if PROXY_CHAIN_RESERVED_NAMES.contains(&name.as_str()) {
                free_proxy_name(&name, &mut taken)
            } else if kept.contains(&name) && used.insert(name.clone()) {
                name.clone()
            } else {
                free_proxy_name(&name, &mut taken)
            };
            def.insert("name".to_string(), Value::String(next_name.clone()));
            added_proxies.push(def);
            next_name
        };
        names.entry(name).or_insert_with(|| imported.clone());
        proxy_names.push(imported);
    }

    let mut imported_group_names = Vec::with_capacity(groups.len());
    for group in &groups {
        let name = map_name(group);
        let imported = if kept.contains(&name) && used.insert(name.clone()) {
            name.clone()
        } else {
            free_proxy_name(&name, &mut taken)
        };
        names.entry(name).or_insert_with(|| imported.clone());
        imported_group_names.push(imported);
    }

    let mut dialers = HashMap::new();
    for (idx, proxy) in proxies.iter().enumerate() {
        if let Some(dialer) = proxy.get("dialer-proxy").map(value_as_string) {
            if !dialer.is_empty() {
                if let Some(target_proxy) = proxy_names.get(idx) {
                    let mapped_dialer = names.get(&dialer).cloned().unwrap_or(dialer);
                    dialers.insert(target_proxy.clone(), mapped_dialer);
                }
            }
        }
    }

    let mut imported_groups = Vec::with_capacity(groups.len());
    for (idx, group) in groups.iter().enumerate() {
        let mut out = Map::new();
        for (k, v) in group {
            if k != "include-all" && k != "include-all-providers" {
                out.insert(k.clone(), v.clone());
            }
        }
        if group.get("include-all").and_then(Value::as_bool) == Some(true) {
            out.insert("include-all-proxies".to_string(), Value::Bool(true));
        }
        out.insert("id".to_string(), Value::from(0));
        if let Some(name) = imported_group_names.get(idx) {
            out.insert("name".to_string(), Value::String(name.clone()));
        }
        if group.contains_key("proxies") {
            out.insert(
                "proxies".to_string(),
                Value::Array(renamed_list(group.get("proxies"), &names)),
            );
        }
        if group.contains_key("use") {
            out.insert(
                "use".to_string(),
                Value::Array(renamed_list(group.get("use"), &proxy_prov_names)),
            );
        }
        if let Some(up) = group.get("use-position").and_then(Value::as_object) {
            let mut mapped_up = Map::new();
            for (k, v) in up {
                let target_k = proxy_prov_names
                    .get(k)
                    .cloned()
                    .unwrap_or_else(|| k.clone());
                if let Ok(pos) = value_as_string(v).parse::<i64>() {
                    mapped_up.insert(target_k, Value::from(pos));
                }
            }
            out.insert("use-position".to_string(), Value::Object(mapped_up));
        }
        if let Some(sel) = group.get("default-selected") {
            let s = value_as_string(sel);
            out.insert(
                "default-selected".to_string(),
                Value::String(names.get(&s).cloned().unwrap_or(s)),
            );
        }
        stringify_keys(&mut out, PROXY_GROUP_TEXT_KEYS);
        imported_groups.push(out);
    }

    let mut imported_rules = Vec::new();
    if let Some(raw_rules) = root.get("rules").and_then(Value::as_array) {
        for item in raw_rules {
            let raw = value_as_string(item);
            let ty = raw
                .split(',')
                .next()
                .unwrap_or("")
                .trim()
                .to_ascii_uppercase();
            if !RULE_ACTIONS.contains(&ty.as_str()) {
                return Err(CustomImportError {
                    issue: CustomImportIssue::RuleType,
                    item: raw,
                    detail: String::new(),
                });
            }
            if let Some(mut parsed) = parse_raw_rule_fields(&raw) {
                if parsed.upper_action == "RULE-SET" {
                    if let Some(mapped_rs) = rule_prov_names.get(&parsed.payload) {
                        parsed.payload = mapped_rs.clone();
                    }
                } else if matches!(
                    parsed.upper_action.as_str(),
                    "AND" | "OR" | "NOT" | "SUB-RULE"
                ) {
                    parsed.payload = rename_nested_rule_sets(&parsed.payload, &rule_prov_names);
                }
                let next_target = names
                    .get(&parsed.target)
                    .cloned()
                    .unwrap_or_else(|| parsed.target.clone());
                imported_rules.push(parsed.rebuild_with_target(&next_target));
            } else {
                imported_rules.push(raw);
            }
        }
    }

    let (dns_override_keys, dns_override) = root
        .get("dns")
        .and_then(Value::as_object)
        .map(|m| filter_known_keys(m, DNS_OVERRIDE_KEYS, false))
        .unwrap_or_default();
    let (ntp_override_keys, ntp_override) = root
        .get("ntp")
        .and_then(Value::as_object)
        .map(|m| filter_known_keys(m, NTP_OVERRIDE_KEYS, false))
        .unwrap_or_default();
    let (sniffer_override_keys, sniffer_override) = root
        .get("sniffer")
        .and_then(Value::as_object)
        .map(|m| filter_known_keys(m, SNIFFER_OVERRIDE_KEYS, true))
        .unwrap_or_default();
    let (tun_override_keys, tun_override) = root
        .get("tun")
        .and_then(Value::as_object)
        .map(|m| filter_known_keys(m, TUN_OVERRIDE_KEYS, false))
        .unwrap_or_default();

    let renamed_names: HashMap<String, String> =
        names.into_iter().filter(|(k, v)| k != v).collect();
    let renamed_rule_sets: HashMap<String, String> = rule_prov_names
        .into_iter()
        .filter(|(k, v)| k != v)
        .collect();

    Ok(CustomProfileImportResult {
        proxy_providers: proxy_prov_added,
        rule_providers: rule_prov_added,
        proxies: added_proxies,
        dialers,
        proxy_groups: imported_groups,
        rules: imported_rules,
        dns_override_keys,
        dns_override,
        ntp_override_keys,
        ntp_override,
        sniffer_override_keys,
        sniffer_override,
        tun_override_keys,
        tun_override,
        proxy_provider_options: proxy_provider_options(
            root.get("proxy-providers"),
            &proxy_prov_names,
        ),
        renamed_names,
        renamed_rule_sets,
    })
}

fn rename_nested_rule_sets(content: &str, names: &HashMap<String, String>) -> String {
    if names.is_empty() {
        return content.to_string();
    }
    let mut out = String::with_capacity(content.len());
    let mut pos = 0;
    while pos < content.len() {
        let Some(open_rel) = content[pos..].find('(') else {
            out.push_str(&content[pos..]);
            break;
        };
        let open = pos + open_rel;
        let after_open = open + 1;
        let ws1_len = content[after_open..]
            .bytes()
            .take_while(|b| b.is_ascii_whitespace())
            .count();
        let kw_start = after_open + ws1_len;
        let Some(kw_slice) = content.get(kw_start..kw_start + 8) else {
            out.push_str(&content[pos..=open]);
            pos = after_open;
            continue;
        };
        if !kw_slice.eq_ignore_ascii_case("RULE-SET") {
            out.push_str(&content[pos..=open]);
            pos = after_open;
            continue;
        }
        let after_kw = kw_start + 8;
        let ws2_len = content[after_kw..]
            .bytes()
            .take_while(|b| b.is_ascii_whitespace())
            .count();
        let comma = after_kw + ws2_len;
        if content.as_bytes().get(comma) != Some(&b',') {
            out.push_str(&content[pos..=open]);
            pos = after_open;
            continue;
        }
        let after_comma = comma + 1;
        let ws3_len = content[after_comma..]
            .bytes()
            .take_while(|b| b.is_ascii_whitespace())
            .count();
        let name_start = after_comma + ws3_len;
        let Some(end_rel) = content[name_start..].find([',', '(', ')']) else {
            out.push_str(&content[pos..]);
            break;
        };
        let delim_pos = name_start + end_rel;
        if content.as_bytes()[delim_pos] == b'(' {
            out.push_str(&content[pos..=open]);
            pos = after_open;
            continue;
        }
        let trimmed = content[name_start..delim_pos].trim_end();
        if trimmed.is_empty() {
            out.push_str(&content[pos..delim_pos]);
            pos = delim_pos;
            continue;
        }
        let trimmed_end = name_start + trimmed.len();
        out.push_str(&content[pos..name_start]);
        out.push_str(names.get(trimmed).map_or(trimmed, String::as_str));
        out.push_str(&content[trimmed_end..delim_pos]);
        pos = delim_pos;
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn imports_custom_profile_and_renames_collisions() {
        let yaml = br#"
proxies:
  - name: NodeA
    type: ss
    server: 1.2.3.4
    port: 443
    password: secret
    dialer-proxy: NodeA
proxy-groups:
  - name: Main
    type: select
    include-all: true
    proxies: [NodeA]
rules:
  - DOMAIN-SUFFIX,example.com,Main
"#;
        let app = CustomImportAppState {
            group_names: HashSet::from(["NodeA".to_string()]),
            ..CustomImportAppState::default()
        };
        let res = read_custom_profile_import(yaml, &app).unwrap();
        assert_eq!(res.proxies.len(), 1);
        assert_eq!(res.proxies[0]["name"], "NodeA-01");
        assert_eq!(res.proxy_groups.len(), 1);
        assert_eq!(res.proxy_groups[0]["name"], "Main");
        assert_eq!(res.proxy_groups[0]["include-all-proxies"], true);
        assert_eq!(res.rules, vec!["DOMAIN-SUFFIX,example.com,Main"]);
        assert_eq!(
            res.dialers.get("NodeA-01").map(String::as_str),
            Some("NodeA-01")
        );
    }

    #[test]
    fn rejects_unknown_rule_action() {
        let yaml = br#"rules: ["BOGUS,foo,DIRECT"]"#;
        let err = read_custom_profile_import(yaml, &CustomImportAppState::default()).unwrap_err();
        assert_eq!(err.issue, CustomImportIssue::RuleType);
    }

    #[test]
    fn renames_nested_rule_sets_in_compound_rules() {
        let names = HashMap::from([
            ("ads".to_string(), "ads(1)".to_string()),
            ("广告".to_string(), "广告(1)".to_string()),
        ]);
        assert_eq!(
            rename_nested_rule_sets("((RULE-SET,ads),(NETWORK,UDP))", &names),
            "((RULE-SET,ads(1)),(NETWORK,UDP))"
        );
        assert_eq!(
            rename_nested_rule_sets(
                "(( rule-set , 广告 , no-resolve ),(NOT,((RULE-SET,other))))",
                &names
            ),
            "(( rule-set , 广告(1) , no-resolve ),(NOT,((RULE-SET,other))))"
        );
    }
}
