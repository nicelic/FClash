use crate::app_access_control::{
    build_app_access_control_rules, extract_proxy_group_defs, extract_proxy_names,
    extract_sub_rules, AppAccessBuildRequest, AppAccessControlConfig, ProxyFallbackResolution,
};
use crate::direct_ip_version::{apply_direct_ip_version, IpVersion};
use crate::md5::md5_hex;
use crate::protocol_param_override::{
    apply_node_overrides_to_config, OutboundOverride, ProtocolParamOverride,
};
use crate::proxy_chain::{
    apply_proxy_chains_with_metadata, normalize_config_names, ProxyChain, ProxyChainConflict,
};
use crate::rule_fields::parse_raw_rule_fields;
use fc_yaml::{sanitize_profile_config, write_yaml};
use serde::{Deserialize, Serialize};
use serde_json::{Map, Value};
use std::collections::{HashMap, HashSet};
use std::path::PathBuf;

const PROVIDERS_DIR: &str = "providers";
const PROXIES_PROVIDER_DIR: &str = "proxies";
const RULES_PROVIDER_DIR: &str = "rules";
const SNIFF_SECTION: &str = "sniff";
const FALLBACK_FILTER_SECTION: &str = "fallback-filter";
const SYSTEM_DNS: &str = "system://";
const AUTO_TEST_GROUP_TYPES: &[&str] = &["url-test", "fallback", "load-balance"];

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ActiveDirectOutboundSnapshot {
    pub profile_id: i64,
    pub outbound_name: String,
    pub rewritten_groups: Vec<String>,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct MakeRealProfileRequest {
    pub raw_config: Value,
    pub profiles_path: String,
    pub profile_id: i64,
    pub is_android: bool,
    pub safe_mode: bool,
    pub external_controller: String,
    pub secret: String,
    pub interface_name_mode: String,
    pub interface_name: String,
    pub tcp_concurrent: bool,
    pub unified_delay: bool,
    pub ipv6: Option<bool>,
    pub log_level: String,
    pub keep_alive_interval: i64,
    pub keep_alive_idle: i64,
    pub disable_keep_alive: bool,
    pub routing_mark: i64,
    pub mixed_port: i64,
    pub port: i64,
    pub socks_port: i64,
    pub redir_port: i64,
    pub tproxy_port: i64,
    pub find_process_mode: String,
    pub allow_lan: bool,
    #[serde(default)]
    pub authentication: Vec<String>,
    pub mode: String,
    pub tun: Value,
    pub geodata_loader: String,
    pub geo_auto_update: bool,
    pub geo_update_interval: i64,
    pub geo_x_url: Value,
    pub global_ua: String,
    #[serde(default)]
    pub hosts: HashMap<String, String>,
    pub dns_ipv6: Option<bool>,
    #[serde(default)]
    pub dns_has_ipv6_override: bool,
    #[serde(default)]
    pub baseline_dns_override: Map<String, Value>,
    #[serde(default)]
    pub dns_override: Map<String, Value>,
    #[serde(default)]
    pub ntp_override: Map<String, Value>,
    #[serde(default)]
    pub sniffer_override: Map<String, Value>,
    #[serde(default)]
    pub append_system_dns: bool,
    #[serde(default)]
    pub injected_proxy_providers: Map<String, Value>,
    #[serde(default)]
    pub injected_rule_providers: Map<String, Value>,
    #[serde(default)]
    pub rules_override: Vec<String>,
    #[serde(default)]
    pub added_rules: Vec<AddedRuleEntry>,
    pub match_target: Option<String>,
    #[serde(default)]
    pub proxy_groups_override: Vec<Value>,
    #[serde(default)]
    pub protocol_overrides: Vec<ProtocolParamOverride>,
    #[serde(default)]
    pub outbound_override: OutboundOverride,
    #[serde(default)]
    pub proxy_chains: Vec<ProxyChain>,
    #[serde(default)]
    pub test_url_override: String,
    #[serde(default)]
    pub app_access_control_config: AppAccessControlConfig,
    #[serde(default)]
    pub access_control_platform_key: String,
    pub proxy_fallback_group: Option<String>,
    pub direct_ip_version: Option<IpVersion>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct AddedRuleEntry {
    pub raw_value: String,
    pub rule_target: Option<String>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct MakeRealProfileResult {
    pub yaml: String,
    pub md5: String,
    pub access_resolution: ProxyFallbackResolution,
    pub has_proxy_access_entries: bool,
    pub access_candidates: Vec<String>,
    pub access_auto_group: Option<String>,
    pub chain_conflicts: Vec<ProxyChainConflict>,
    pub direct_outbound: Option<ActiveDirectOutboundSnapshot>,
}

fn split_multi_separators(raw: &str) -> Vec<Value> {
    raw.split([',', ';', ' ', '\n', '\r', '\t'])
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(|s| Value::String(s.to_string()))
        .collect()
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

pub fn merge_sniffer_override(
    raw: &Map<String, Value>,
    ov: &Map<String, Value>,
) -> Map<String, Value> {
    let mut merged = raw.clone();
    for (key, value) in ov {
        if key != SNIFF_SECTION {
            merged.insert(key.clone(), value.clone());
            continue;
        }
        let Some(ov_sniff) = value.as_object() else {
            merged.insert(key.clone(), value.clone());
            continue;
        };
        let overridden: HashSet<String> = ov_sniff.keys().map(|k| k.to_ascii_uppercase()).collect();
        let mut next_sniff = Map::new();
        let existing_sniff = raw
            .get(SNIFF_SECTION)
            .and_then(Value::as_object)
            .filter(|m| !m.is_empty());
        if let Some(src) = existing_sniff {
            for (k, v) in src {
                if !overridden.contains(&k.to_ascii_uppercase()) {
                    next_sniff.insert(k.clone(), v.clone());
                }
            }
        } else if let Some(sniffing) = raw.get("sniffing").and_then(Value::as_array) {
            let ports = raw.get("port-whitelist").and_then(Value::as_array);
            for item in sniffing {
                let upper = value_as_string(item).to_ascii_uppercase();
                if !overridden.contains(&upper) {
                    let mut proto_obj = Map::new();
                    if let Some(p) = ports {
                        proto_obj.insert("ports".to_string(), Value::Array(p.clone()));
                    }
                    next_sniff.insert(upper, Value::Object(proto_obj));
                }
            }
        }
        for (k, v) in ov_sniff {
            next_sniff.insert(k.clone(), v.clone());
        }
        merged.insert(key.clone(), Value::Object(next_sniff));
    }
    merged
}

pub fn merge_dns_override(raw: &Map<String, Value>, ov: &Map<String, Value>) -> Map<String, Value> {
    let mut merged = raw.clone();
    for (key, value) in ov {
        if key == FALLBACK_FILTER_SECTION {
            if let (Some(curr_obj), Some(val_obj)) = (
                merged.get(key).and_then(Value::as_object),
                value.as_object(),
            ) {
                let mut combined = curr_obj.clone();
                for (fk, fv) in val_obj {
                    combined.insert(fk.clone(), fv.clone());
                }
                merged.insert(key.clone(), Value::Object(combined));
                continue;
            }
        }
        merged.insert(key.clone(), value.clone());
    }
    merged
}

fn provider_path(
    profiles_path: &str,
    profile_id: i64,
    kind_dir: &str,
    key: &str,
    cache: &mut HashMap<String, String>,
) -> String {
    let hash = cache
        .entry(key.to_string())
        .or_insert_with(|| md5_hex(key.as_bytes()))
        .clone();
    let mut path = PathBuf::from(profiles_path);
    path.push(PROVIDERS_DIR);
    path.push(profile_id.to_string());
    path.push(kind_dir);
    path.push(hash);
    path.to_string_lossy().into_owned()
}

fn confine_providers(
    root: &mut Map<String, Value>,
    section: &str,
    kind_dir: &str,
    profiles_path: &str,
    profile_id: i64,
    md5_cache: &mut HashMap<String, String>,
) {
    let Some(providers) = root.get_mut(section).and_then(Value::as_object_mut) else {
        return;
    };
    for (name, val) in providers.iter_mut() {
        let Some(provider) = val.as_object_mut() else {
            continue;
        };
        if provider.get("type").and_then(Value::as_str) == Some("inline") {
            continue;
        }
        let url = provider
            .get("url")
            .and_then(Value::as_str)
            .filter(|s| !s.is_empty());
        let key = match url {
            Some(u) => format!("{name}@{u}"),
            None => format!("{section}/{name}"),
        };
        let path = provider_path(profiles_path, profile_id, kind_dir, &key, md5_cache);
        provider.insert("path".to_string(), Value::String(path));
    }
}

fn inject_unconfined_providers(
    root: &mut Map<String, Value>,
    section: &str,
    injected: &Map<String, Value>,
) {
    if injected.is_empty() {
        return;
    }
    let mut merged = injected.clone();
    if let Some(existing) = root.get(section).and_then(Value::as_object) {
        for (k, v) in existing {
            merged.insert(k.clone(), v.clone());
        }
    }
    root.insert(section.to_string(), Value::Object(merged));
}

fn apply_test_url_override(
    root: &mut Map<String, Value>,
    test_url: &str,
    skip_groups: &HashSet<String>,
) {
    if test_url.is_empty() {
        return;
    }
    if let Some(groups) = root.get_mut("proxy-groups").and_then(Value::as_array_mut) {
        for item in groups {
            let Some(group) = item.as_object_mut() else {
                continue;
            };
            let name = group.get("name").and_then(Value::as_str).unwrap_or("");
            if skip_groups.contains(name) {
                continue;
            }
            let ty = group.get("type").and_then(Value::as_str).unwrap_or("");
            if group.contains_key("url") || AUTO_TEST_GROUP_TYPES.contains(&ty) {
                group.insert("url".to_string(), Value::String(test_url.to_string()));
                group.remove("expected-status");
            }
        }
    }
    if let Some(providers) = root
        .get_mut("proxy-providers")
        .and_then(Value::as_object_mut)
    {
        for entry in providers.values_mut() {
            let Some(hc) = entry
                .as_object_mut()
                .and_then(|p| p.get_mut("health-check"))
                .and_then(Value::as_object_mut)
            else {
                continue;
            };
            if hc.get("enable").and_then(Value::as_bool) == Some(true) || hc.contains_key("url") {
                hc.insert("url".to_string(), Value::String(test_url.to_string()));
                hc.remove("expected-status");
            }
        }
    }
}

pub fn make_real_profile(req: &MakeRealProfileRequest) -> MakeRealProfileResult {
    let mut root = req.raw_config.as_object().cloned().unwrap_or_default();
    let mut md5_cache = HashMap::new();

    let ext_ctrl = if req.safe_mode || req.secret.is_empty() {
        String::new()
    } else {
        req.external_controller.clone()
    };
    root.insert("external-controller".to_string(), Value::String(ext_ctrl));
    root.insert("secret".to_string(), Value::String(req.secret.clone()));
    root.insert(
        "external-controller-tls".to_string(),
        Value::String(String::new()),
    );
    root.insert(
        "external-controller-unix".to_string(),
        Value::String(String::new()),
    );
    root.insert(
        "external-controller-pipe".to_string(),
        Value::String(String::new()),
    );

    if let Some(iptables) = root.get("iptables").and_then(Value::as_object) {
        if iptables
            .get("inbound-interface")
            .and_then(Value::as_str)
            .is_some_and(|s| s.contains(' '))
        {
            let mut disabled = Map::new();
            disabled.insert("enable".to_string(), Value::Bool(false));
            root.insert("iptables".to_string(), Value::Object(disabled));
        }
    }

    root.insert("external-ui".to_string(), Value::String(String::new()));
    if req.is_android {
        root.remove("interface-name");
    } else if req.interface_name_mode == "custom" {
        root.insert(
            "interface-name".to_string(),
            Value::String(req.interface_name.clone()),
        );
    } else {
        root.remove("interface-name");
    }
    root.insert("external-ui-url".to_string(), Value::String(String::new()));
    root.insert(
        "tcp-concurrent".to_string(),
        Value::Bool(req.tcp_concurrent),
    );
    root.insert("unified-delay".to_string(), Value::Bool(req.unified_delay));
    if let Some(ipv6) = req.ipv6 {
        root.insert("ipv6".to_string(), Value::Bool(ipv6));
    }
    root.insert(
        "log-level".to_string(),
        Value::String(req.log_level.clone()),
    );
    root.insert(
        "keep-alive-interval".to_string(),
        Value::from(req.keep_alive_interval),
    );
    root.insert(
        "keep-alive-idle".to_string(),
        Value::from(req.keep_alive_idle),
    );
    root.insert(
        "disable-keep-alive".to_string(),
        Value::Bool(req.disable_keep_alive),
    );
    root.insert("routing-mark".to_string(), Value::from(req.routing_mark));
    root.insert("mixed-port".to_string(), Value::from(req.mixed_port));
    root.insert("port".to_string(), Value::from(req.port));
    root.insert("socks-port".to_string(), Value::from(req.socks_port));
    root.insert("redir-port".to_string(), Value::from(req.redir_port));
    root.insert("tproxy-port".to_string(), Value::from(req.tproxy_port));
    root.insert(
        "find-process-mode".to_string(),
        Value::String(req.find_process_mode.clone()),
    );
    root.insert("allow-lan".to_string(), Value::Bool(req.allow_lan));
    root.insert(
        "authentication".to_string(),
        Value::Array(
            req.authentication
                .iter()
                .cloned()
                .map(Value::String)
                .collect(),
        ),
    );
    root.insert("skip-auth-prefixes".to_string(), Value::Array(Vec::new()));
    root.insert("mode".to_string(), Value::String(req.mode.clone()));
    root.insert("tun".to_string(), req.tun.clone());
    root.insert(
        "geodata-loader".to_string(),
        Value::String(req.geodata_loader.clone()),
    );
    root.insert(
        "geo-auto-update".to_string(),
        Value::Bool(req.geo_auto_update),
    );
    root.insert(
        "geo-update-interval".to_string(),
        Value::from(req.geo_update_interval),
    );

    if !req.sniffer_override.is_empty() {
        let base_sniffer = root
            .get("sniffer")
            .and_then(Value::as_object)
            .cloned()
            .unwrap_or_default();
        root.insert(
            "sniffer".to_string(),
            Value::Object(merge_sniffer_override(&base_sniffer, &req.sniffer_override)),
        );
    }
    if let Some(sniff_map) = root
        .get_mut("sniffer")
        .and_then(Value::as_object_mut)
        .and_then(|s| s.get_mut(SNIFF_SECTION))
        .and_then(Value::as_object_mut)
    {
        for proto_val in sniff_map.values_mut() {
            if let Some(proto_obj) = proto_val.as_object_mut() {
                if let Some(ports) = proto_obj.get("ports").and_then(Value::as_array) {
                    let normalized: Vec<Value> = ports
                        .iter()
                        .map(|p| Value::String(value_as_string(p)))
                        .collect();
                    proto_obj.insert("ports".to_string(), Value::Array(normalized));
                }
            }
        }
    }

    let profile_section = root
        .entry("profile".to_string())
        .or_insert_with(|| Value::Object(Map::new()));
    if !profile_section.is_object() {
        *profile_section = Value::Object(Map::new());
    }
    if let Some(obj) = profile_section.as_object_mut() {
        obj.insert("store-selected".to_string(), Value::Bool(false));
    }

    confine_providers(
        &mut root,
        "proxy-providers",
        PROXIES_PROVIDER_DIR,
        &req.profiles_path,
        req.profile_id,
        &mut md5_cache,
    );
    confine_providers(
        &mut root,
        "rule-providers",
        RULES_PROVIDER_DIR,
        &req.profiles_path,
        req.profile_id,
        &mut md5_cache,
    );
    inject_unconfined_providers(&mut root, "proxy-providers", &req.injected_proxy_providers);
    inject_unconfined_providers(&mut root, "rule-providers", &req.injected_rule_providers);

    root.insert("geox-url".to_string(), req.geo_x_url.clone());
    root.insert(
        "global-ua".to_string(),
        Value::String(req.global_ua.clone()),
    );

    let hosts_entry = root
        .entry("hosts".to_string())
        .or_insert_with(|| Value::Object(Map::new()));
    if !hosts_entry.is_object() {
        *hosts_entry = Value::Object(Map::new());
    }
    if let Some(hosts_obj) = hosts_entry.as_object_mut() {
        for (k, v) in &req.hosts {
            hosts_obj.insert(k.clone(), Value::Array(split_multi_separators(v)));
        }
    }

    let mut raw_dns = root
        .get("dns")
        .and_then(Value::as_object)
        .cloned()
        .unwrap_or_default();
    if raw_dns.get("enable").and_then(Value::as_bool) != Some(true)
        && !req.baseline_dns_override.is_empty()
    {
        raw_dns = merge_dns_override(&raw_dns, &req.baseline_dns_override);
    }
    if !req.dns_has_ipv6_override {
        if let Some(ipv6) = req.dns_ipv6 {
            raw_dns.insert("ipv6".to_string(), Value::Bool(ipv6));
        }
    }
    if !req.dns_override.is_empty() {
        raw_dns = merge_dns_override(&raw_dns, &req.dns_override);
    }
    if req.append_system_dns {
        let mut ns: Vec<Value> = raw_dns
            .get("nameserver")
            .and_then(Value::as_array)
            .cloned()
            .unwrap_or_default();
        if !ns.iter().any(|v| v.as_str() == Some(SYSTEM_DNS)) {
            ns.push(Value::String(SYSTEM_DNS.to_string()));
        }
        raw_dns.insert("nameserver".to_string(), Value::Array(ns));
    }
    root.insert("dns".to_string(), Value::Object(raw_dns));

    if !req.ntp_override.is_empty() {
        let mut raw_ntp = root
            .get("ntp")
            .and_then(Value::as_object)
            .cloned()
            .unwrap_or_default();
        for (k, v) in &req.ntp_override {
            raw_ntp.insert(k.clone(), v.clone());
        }
        root.insert("ntp".to_string(), Value::Object(raw_ntp));
    }

    if req.safe_mode {
        root.insert("listeners".to_string(), Value::Array(Vec::new()));
        root.insert("tunnels".to_string(), Value::Array(Vec::new()));
        root.insert("ss-config".to_string(), Value::String(String::new()));
        root.insert("vmess-config".to_string(), Value::String(String::new()));
        let mut disabled = Map::new();
        disabled.insert("enable".to_string(), Value::Bool(false));
        root.insert("tuic-server".to_string(), Value::Object(disabled.clone()));
        root.insert("iptables".to_string(), Value::Object(disabled));
        if let Some(dns) = root.get_mut("dns").and_then(Value::as_object_mut) {
            dns.insert("listen".to_string(), Value::String(String::new()));
        }
        if let Some(ntp) = root.get_mut("ntp").and_then(Value::as_object_mut) {
            ntp.insert("write-to-system".to_string(), Value::Bool(false));
        }
    }

    let rules = if !req.rules_override.is_empty() {
        req.rules_override.clone()
    } else {
        let mut base_rules: Vec<String> = root
            .get("rules")
            .and_then(Value::as_array)
            .map(|arr| arr.iter().map(value_as_string).collect())
            .unwrap_or_default();
        if !req.added_rules.is_empty() {
            let has_match_placeholder = req.added_rules.iter().any(|r| {
                r.rule_target
                    .as_deref()
                    .is_some_and(|t| t.eq_ignore_ascii_case("MATCH"))
            });
            let mut replacement = req
                .match_target
                .as_deref()
                .map(str::trim)
                .filter(|s| !s.is_empty())
                .map(str::to_string);
            if has_match_placeholder && replacement.is_none() {
                for raw in base_rules.iter().rev() {
                    if let Some(parsed) = parse_raw_rule_fields(raw) {
                        if parsed.is_match && !parsed.target.is_empty() {
                            replacement = Some(parsed.target);
                            break;
                        }
                    }
                }
            }
            let mut combined = Vec::with_capacity(req.added_rules.len() + base_rules.len());
            for entry in &req.added_rules {
                let is_placeholder = entry
                    .rule_target
                    .as_deref()
                    .is_some_and(|t| t.eq_ignore_ascii_case("MATCH"));
                if is_placeholder {
                    if let Some(ref target) = replacement {
                        if let Some(parsed) = parse_raw_rule_fields(&entry.raw_value) {
                            combined.push(parsed.rebuild_with_target(target));
                            continue;
                        }
                    }
                }
                combined.push(entry.raw_value.clone());
            }
            combined.extend(base_rules);
            base_rules = combined;
        }
        base_rules
    };

    if !req.proxy_groups_override.is_empty() {
        root.insert(
            "proxy-groups".to_string(),
            Value::Array(req.proxy_groups_override.clone()),
        );
    }
    root.insert(
        "rules".to_string(),
        Value::Array(rules.into_iter().map(Value::String).collect()),
    );

    let normalized = normalize_config_names(&Value::Object(root));
    let overridden = if req.protocol_overrides.is_empty() && !req.outbound_override.is_active() {
        normalized
    } else {
        apply_node_overrides_to_config(&normalized, &req.protocol_overrides, &req.outbound_override)
            .config
    };
    let chain_res = apply_proxy_chains_with_metadata(&overridden, &req.proxy_chains);
    let mut next_config = chain_res.config;
    if let Some(obj) = next_config.as_object_mut() {
        apply_test_url_override(
            obj,
            &req.test_url_override,
            &chain_res.generated_group_names,
        );
    }

    let effective_rules: Vec<String> = next_config
        .get("rules")
        .and_then(Value::as_array)
        .map(|arr| arr.iter().map(value_as_string).collect())
        .unwrap_or_default();
    let existing_sub_rules = extract_sub_rules(&next_config);
    let proxy_group_defs = extract_proxy_group_defs(&next_config);
    let proxy_names = extract_proxy_names(&next_config);
    let access_build = build_app_access_control_rules(&AppAccessBuildRequest {
        config: &req.app_access_control_config,
        platform_key: &req.access_control_platform_key,
        effective_rules: &effective_rules,
        existing_sub_rules: &existing_sub_rules,
        proxy_group_defs: &proxy_group_defs,
        proxy_names: &proxy_names,
        manual_group: req.proxy_fallback_group.as_deref(),
        override_match_target: req.match_target.as_deref(),
    });
    if let Some(obj) = next_config.as_object_mut() {
        if !access_build.sub_rules.is_empty() {
            let mut merged_sub = obj
                .get("sub-rules")
                .and_then(Value::as_object)
                .cloned()
                .unwrap_or_default();
            for (k, v) in &access_build.sub_rules {
                merged_sub.insert(
                    k.clone(),
                    Value::Array(v.iter().cloned().map(Value::String).collect()),
                );
            }
            obj.insert("sub-rules".to_string(), Value::Object(merged_sub));
        }
        if !access_build.prepend_rules.is_empty() {
            let mut combined = access_build.prepend_rules.clone();
            combined.extend(effective_rules);
            obj.insert(
                "rules".to_string(),
                Value::Array(combined.into_iter().map(Value::String).collect()),
            );
        }
    }

    let direct_res = apply_direct_ip_version(next_config, req.direct_ip_version);
    let direct_outbound = direct_res
        .outbound_name
        .map(|name| ActiveDirectOutboundSnapshot {
            profile_id: req.profile_id,
            outbound_name: name,
            rewritten_groups: direct_res.rewritten_groups,
        });
    let mut final_config = direct_res.config;
    sanitize_profile_config(&mut final_config);
    let yaml = write_yaml(&final_config);
    let md5 = md5_hex(yaml.as_bytes());
    MakeRealProfileResult {
        yaml,
        md5,
        access_resolution: access_build.resolution,
        has_proxy_access_entries: access_build.has_proxy_entries,
        access_candidates: access_build.candidates,
        access_auto_group: access_build.auto_fallback_group,
        chain_conflicts: chain_res.conflicts,
        direct_outbound,
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    #[test]
    fn synthesizes_profile_end_to_end_without_json_roundtrip() {
        let req = MakeRealProfileRequest {
            raw_config: json!({
                "proxies": [{"name": "N1", "type": "hysteria"}],
                "proxy-groups": [{"name": "Proxy", "type": "select", "proxies": ["N1", "DIRECT"]}],
                "rules": ["DOMAIN-SUFFIX,example.com,DIRECT", "MATCH,Proxy"],
                "proxy-providers": {
                    "sub": {"type": "http", "url": "https://example.com/sub"}
                }
            }),
            profiles_path: "/tmp/profiles".into(),
            profile_id: 42,
            mode: "rule".into(),
            log_level: "info".into(),
            find_process_mode: "strict".into(),
            geodata_loader: "memconservative".into(),
            global_ua: "FClash".into(),
            tun: json!({"enable": false}),
            geo_x_url: json!({}),
            added_rules: vec![AddedRuleEntry {
                raw_value: "DOMAIN,a.example.com,MATCH".into(),
                rule_target: Some("MATCH".into()),
            }],
            protocol_overrides: vec![ProtocolParamOverride {
                id: 1,
                profile_id: 42,
                protocol: crate::protocol_param_override::ProtocolParamType::Hysteria,
                values: HashMap::from([("up".into(), "10".into())]),
                fast_open: true,
                zero_rtt: true,
                disable_mtu_discovery: false,
                order: None,
            }],
            direct_ip_version: Some(IpVersion::Ipv4),
            ..MakeRealProfileRequest::default()
        };
        let res = make_real_profile(&req);
        assert!(res.yaml.contains("80 Mbps"));
        assert!(res.yaml.contains("DOMAIN,a.example.com,Proxy"));
        assert!(res.yaml.contains("DIRECT-V4"));
        assert_eq!(res.md5.len(), 32);
        assert_eq!(
            res.direct_outbound
                .as_ref()
                .map(|d| d.outbound_name.as_str()),
            Some("DIRECT-V4")
        );
    }
}
