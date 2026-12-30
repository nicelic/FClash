use serde_json::{Map, Value};
use std::collections::HashSet;

const EXCLUDED_SUB_PROXY_TYPES: &[&str] =
    &["direct", "reject", "reject-drop", "pass", "compatible"];

const EXCLUDED_SUB_PROXY_NAMES: &[&str] = &[
    "DIRECT",
    "REJECT",
    "REJECT-DROP",
    "COMPATIBLE",
    "PASS",
    "PASS-RULE",
    "GLOBAL",
];

const RESERVED_GROUP_NAMES: &[&str] = &[
    "DIRECT",
    "REJECT",
    "REJECT-DROP",
    "COMPATIBLE",
    "PASS",
    "PASS-RULE",
    "GLOBAL",
];

const DERIVED_CHAIN_PREFIX: &str = "__fc_chain__";

fn is_excluded_sub_proxy(proxy: &Map<String, Value>) -> bool {
    if let Some(t) = proxy.get("type").and_then(Value::as_str) {
        let lower = t.to_ascii_lowercase();
        if EXCLUDED_SUB_PROXY_TYPES.contains(&lower.as_str()) {
            return true;
        }
    }
    if let Some(n) = proxy.get("name").and_then(Value::as_str) {
        let trimmed = n.trim();
        if EXCLUDED_SUB_PROXY_NAMES.contains(&trimmed) || trimmed.starts_with(DERIVED_CHAIN_PREFIX)
        {
            return true;
        }
    }
    false
}

fn has_non_empty_list(value: Option<&Value>) -> bool {
    value
        .and_then(Value::as_array)
        .is_some_and(|a| !a.is_empty())
}

fn has_non_empty_string(value: Option<&Value>) -> bool {
    value
        .and_then(Value::as_str)
        .is_some_and(|s| !s.trim().is_empty())
}

fn should_inject_sub_nodes(group: &Map<String, Value>) -> bool {
    if group.get("hidden").and_then(Value::as_bool) == Some(true)
        || group.get("name").and_then(Value::as_str) == Some("GLOBAL")
    {
        return false;
    }
    if group.get("include-all").and_then(Value::as_bool) == Some(true)
        || group.get("include-all-proxies").and_then(Value::as_bool) == Some(true)
        || group.get("include-all-providers").and_then(Value::as_bool) == Some(true)
        || has_non_empty_list(group.get("use"))
        || has_non_empty_string(group.get("filter"))
        || has_non_empty_string(group.get("exclude-filter"))
    {
        return false;
    }
    if let Some(members) = group.get("proxies").and_then(Value::as_array) {
        if !members.is_empty()
            && members.iter().all(|item| {
                let text = value_to_string(item);
                RESERVED_GROUP_NAMES.contains(&text.trim())
            })
        {
            return false;
        }
    }
    true
}

fn value_to_string(value: &Value) -> String {
    match value {
        Value::String(s) => s.clone(),
        Value::Number(n) => n.to_string(),
        Value::Bool(b) => b.to_string(),
        Value::Null => "null".to_string(),
        other => other.to_string(),
    }
}

fn allocate_sub_proxy_name(raw_name: &str, tag: &str, taken: &mut HashSet<String>) -> String {
    if taken.insert(raw_name.to_string()) {
        return raw_name.to_string();
    }
    let tagged = format!("{raw_name}-{tag}");
    if taken.insert(tagged.clone()) {
        return tagged;
    }
    let mut fallback = 2usize;
    loop {
        let candidate = format!("{tagged}-{fallback}");
        if taken.insert(candidate.clone()) {
            return candidate;
        }
        fallback += 1;
    }
}

pub fn merge_profile_group_configs(
    main_config: &Value,
    sub_configs: &[Value],
    sub_tags: &[String],
) -> Value {
    let mut merged = main_config.as_object().cloned().unwrap_or_default();
    let mut taken_names: HashSet<String> = HashSet::new();
    let mut merged_proxies: Vec<Value> = Vec::new();

    if let Some(raw_main_proxies) = merged.get("proxies").and_then(Value::as_array) {
        for entry in raw_main_proxies {
            let Some(proxy) = entry.as_object() else {
                continue;
            };
            if let Some(name) = proxy.get("name").and_then(Value::as_str) {
                let trimmed = name.trim();
                if !trimmed.is_empty() {
                    taken_names.insert(trimmed.to_string());
                }
            }
            merged_proxies.push(Value::Object(proxy.clone()));
        }
    }

    let raw_main_groups = merged
        .get("proxy-groups")
        .and_then(Value::as_array)
        .cloned();
    if let Some(groups) = &raw_main_groups {
        for entry in groups {
            if let Some(name) = entry
                .as_object()
                .and_then(|g| g.get("name"))
                .and_then(Value::as_str)
            {
                let trimmed = name.trim();
                if !trimmed.is_empty() {
                    taken_names.insert(trimmed.to_string());
                }
            }
        }
    }

    let mut added_sub_proxy_names: Vec<String> = Vec::new();
    for (i, sub_config) in sub_configs.iter().enumerate() {
        let Some(sub_proxies) = sub_config
            .as_object()
            .and_then(|obj| obj.get("proxies"))
            .and_then(Value::as_array)
        else {
            continue;
        };
        let tag = sub_tags
            .get(i)
            .filter(|s| !s.is_empty())
            .cloned()
            .unwrap_or_else(|| format!("{}", i + 1));

        let mut kept: Vec<(Map<String, Value>, String)> = Vec::new();
        let mut rename_map: std::collections::HashMap<String, String> =
            std::collections::HashMap::new();
        for entry in sub_proxies {
            let Some(proxy) = entry.as_object() else {
                continue;
            };
            if is_excluded_sub_proxy(proxy) {
                continue;
            }
            let Some(raw_name) = proxy.get("name").and_then(Value::as_str) else {
                continue;
            };
            let trimmed_name = raw_name.trim();
            if trimmed_name.is_empty() {
                continue;
            }
            let unique_name = allocate_sub_proxy_name(trimmed_name, &tag, &mut taken_names);
            if unique_name != trimmed_name {
                rename_map
                    .entry(trimmed_name.to_string())
                    .or_insert_with(|| unique_name.clone());
            }
            kept.push((proxy.clone(), unique_name));
        }

        for (mut proxy, unique_name) in kept {
            proxy.insert("name".to_string(), Value::String(unique_name.clone()));
            if let Some(dialer) = proxy.get("dialer-proxy").and_then(Value::as_str) {
                let trimmed_dialer = dialer.trim();
                if let Some(mapped) = rename_map.get(trimmed_dialer) {
                    proxy.insert("dialer-proxy".to_string(), Value::String(mapped.clone()));
                }
            }
            merged_proxies.push(Value::Object(proxy));
            added_sub_proxy_names.push(unique_name);
        }
    }

    merged.insert("proxies".to_string(), Value::Array(merged_proxies));

    if let Some(groups) = raw_main_groups {
        if !added_sub_proxy_names.is_empty() {
            let mut updated_groups = Vec::with_capacity(groups.len());
            for entry in groups {
                let Some(mut group) = entry.as_object().cloned() else {
                    continue;
                };
                if should_inject_sub_nodes(&group) {
                    let mut proxies: Vec<String> = group
                        .get("proxies")
                        .and_then(Value::as_array)
                        .map(|arr| arr.iter().map(value_to_string).collect())
                        .unwrap_or_default();
                    let mut seen: HashSet<String> = proxies.iter().cloned().collect();
                    for name in &added_sub_proxy_names {
                        if seen.insert(name.clone()) {
                            proxies.push(name.clone());
                        }
                    }
                    group.insert(
                        "proxies".to_string(),
                        Value::Array(proxies.into_iter().map(Value::String).collect()),
                    );
                }
                updated_groups.push(Value::Object(group));
            }
            merged.insert("proxy-groups".to_string(), Value::Array(updated_groups));
        }
    }

    Value::Object(merged)
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    #[test]
    fn merges_sub_proxies_renames_conflicts_and_updates_dialer_proxy() {
        let main = json!({
            "proxies": [{"name": "HK", "type": "ss"}],
            "proxy-groups": [
                {"name": "Auto", "type": "select", "proxies": ["HK"]},
                {"name": "DirectOnly", "type": "select", "proxies": ["DIRECT"]}
            ]
        });
        let subs = vec![json!({
            "proxies": [
                {"name": "HK", "type": "vless"},
                {"name": "Relay", "type": "ss", "dialer-proxy": "HK"},
                {"name": "DIRECT", "type": "direct"},
                {"name": "__fc_chain__tmp", "type": "ss"}
            ]
        })];
        let merged = merge_profile_group_configs(&main, &subs, &["s1".to_string()]);
        let proxies = merged["proxies"].as_array().unwrap();
        assert_eq!(proxies.len(), 3);
        assert_eq!(proxies[1]["name"], "HK-s1");
        assert_eq!(proxies[2]["dialer-proxy"], "HK-s1");
        let auto_members = merged["proxy-groups"][0]["proxies"].as_array().unwrap();
        assert_eq!(
            auto_members,
            &vec![json!("HK"), json!("HK-s1"), json!("Relay")]
        );
        let direct_members = merged["proxy-groups"][1]["proxies"].as_array().unwrap();
        assert_eq!(direct_members, &vec![json!("DIRECT")]);
    }
}
