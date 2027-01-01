use fc_types::BackendError;
use serde_json::{Map, Number, Value};
use yaml_rust2::{Yaml, YamlLoader};

const MAX_YAML_DEPTH: usize = 128;

pub fn parse_yaml_to_json(content: &str) -> Result<Value, BackendError> {
    let docs = YamlLoader::load_from_str(content)
        .map_err(|err| BackendError::new("yaml_parse_error", err.to_string()))?;
    let Some(first) = docs.into_iter().next() else {
        return Ok(Value::Null);
    };
    yaml_to_value_checked(first, false, 0)
}

pub fn parse_profile_config_to_json(content: &str) -> Result<Value, BackendError> {
    let trimmed = content.strip_prefix('\u{feff}').unwrap_or(content);
    let docs = YamlLoader::load_from_str(trimmed)
        .map_err(|err| BackendError::new("yaml_parse_error", err.to_string()))?;
    let Some(first) = docs.into_iter().next() else {
        return Ok(Value::Object(Map::new()));
    };
    if matches!(first, Yaml::Null | Yaml::BadValue) {
        return Ok(Value::Object(Map::new()));
    }
    let Value::Object(mut map) = yaml_to_value_checked(first, true, 0)? else {
        return Err(BackendError::new(
            "yaml_parse_error",
            "profile root must be a YAML mapping",
        ));
    };
    if let Some(rules) = map.remove("rules") {
        if !rules.is_null() || !map.contains_key("rule") {
            map.insert("rule".to_string(), rules);
        }
    }
    Ok(Value::Object(map))
}

pub fn parse_yaml_scalar(text: &str) -> Option<Value> {
    parse_yaml_to_json(text).ok()
}

fn float_marker(label: &'static str) -> Value {
    let mut map = Map::new();
    map.insert(
        "__fc_yaml_float__".to_string(),
        Value::String(label.to_string()),
    );
    Value::Object(map)
}

fn real_to_value(raw: &str) -> Value {
    let lower = raw.to_ascii_lowercase();
    match lower.as_str() {
        ".nan" | "+.nan" | "-.nan" | "nan" => return float_marker("nan"),
        ".inf" | "+.inf" | "inf" | "+inf" => return float_marker("inf"),
        "-.inf" | "-inf" => return float_marker("-inf"),
        _ => {}
    }
    match raw.parse::<f64>() {
        Ok(num) if num.is_nan() => float_marker("nan"),
        Ok(num) if num.is_infinite() => {
            if num.is_sign_negative() {
                float_marker("-inf")
            } else {
                float_marker("inf")
            }
        }
        Ok(num) => {
            Number::from_f64(num).map_or_else(|| Value::String(raw.to_string()), Value::Number)
        }
        Err(_) => Value::String(raw.to_string()),
    }
}

fn key_to_string(key: Yaml, strict_alias: bool, depth: usize) -> Result<String, BackendError> {
    match key {
        Yaml::String(s) => Ok(s),
        Yaml::Integer(i) => Ok(i.to_string()),
        Yaml::Real(r) => Ok(r),
        Yaml::Boolean(b) => Ok(b.to_string()),
        Yaml::Null | Yaml::BadValue => Ok("null".to_string()),
        other => Ok(yaml_to_value_checked(other, strict_alias, depth)?.to_string()),
    }
}

fn check_depth(depth: usize) -> Result<(), BackendError> {
    if depth > MAX_YAML_DEPTH {
        return Err(BackendError::new(
            "yaml_parse_error",
            "YAML nesting depth limit exceeded",
        ));
    }
    Ok(())
}

fn merge_hash_checked(
    hash: yaml_rust2::yaml::Hash,
    strict_alias: bool,
    depth: usize,
) -> Result<Map<String, Value>, BackendError> {
    check_depth(depth)?;
    let mut map = Map::new();
    let mut merged: Vec<Yaml> = Vec::new();
    for (k, v) in hash {
        let key = key_to_string(k, strict_alias, depth + 1)?;
        if key == "<<" {
            match v {
                Yaml::Array(items) => merged.extend(items),
                other => merged.push(other),
            }
        } else {
            map.insert(key, yaml_to_value_checked(v, strict_alias, depth + 1)?);
        }
    }
    for item in merged {
        match item {
            Yaml::Hash(sub) => {
                for (mk, mv) in merge_hash_checked(sub, strict_alias, depth + 1)? {
                    map.entry(mk).or_insert(mv);
                }
            }
            Yaml::Alias(_) if strict_alias => {
                return Err(BackendError::new(
                    "yaml_parse_error",
                    "unresolved YAML alias",
                ));
            }
            _ => {}
        }
    }
    Ok(map)
}

fn yaml_to_value_checked(
    node: Yaml,
    strict_alias: bool,
    depth: usize,
) -> Result<Value, BackendError> {
    check_depth(depth)?;
    match node {
        Yaml::Null | Yaml::BadValue => Ok(Value::Null),
        Yaml::Alias(_) if strict_alias => Err(BackendError::new(
            "yaml_parse_error",
            "unresolved YAML alias",
        )),
        Yaml::Alias(_) => Ok(Value::Null),
        Yaml::Boolean(b) => Ok(Value::Bool(b)),
        Yaml::Integer(i) => Ok(Value::Number(Number::from(i))),
        Yaml::Real(r) => Ok(real_to_value(&r)),
        Yaml::String(s) => Ok(Value::String(s)),
        Yaml::Array(items) => {
            let mut out = Vec::with_capacity(items.len());
            for item in items {
                out.push(yaml_to_value_checked(item, strict_alias, depth + 1)?);
            }
            Ok(Value::Array(out))
        }
        Yaml::Hash(hash) => Ok(Value::Object(merge_hash_checked(
            hash,
            strict_alias,
            depth + 1,
        )?)),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn expands_merge_keys_with_explicit_precedence() {
        let src = r#"
base: &base
  a: 1
  b: 2
child:
  <<: *base
  b: 99
  c: 3
"#;
        let parsed = parse_yaml_to_json(src).unwrap();
        assert_eq!(parsed["child"]["a"], 1);
        assert_eq!(parsed["child"]["b"], 99);
        assert_eq!(parsed["child"]["c"], 3);
        assert!(parsed["child"].get("<<").is_none());
    }

    #[test]
    fn handles_multi_merge_list_and_special_floats() {
        let src = r#"
a: &a
  k1: 1
  shared: from_a
b: &b
  k2: 2
  shared: from_b
out:
  <<: [*a, *b]
n: .nan
p: .inf
m: -.inf
"#;
        let parsed = parse_yaml_to_json(src).unwrap();
        assert_eq!(parsed["out"]["k1"], 1);
        assert_eq!(parsed["out"]["k2"], 2);
        assert_eq!(parsed["out"]["shared"], "from_a");
        assert_eq!(parsed["n"]["__fc_yaml_float__"], "nan");
        assert_eq!(parsed["p"]["__fc_yaml_float__"], "inf");
        assert_eq!(parsed["m"]["__fc_yaml_float__"], "-inf");
    }

    #[test]
    fn handles_empty_and_scalar_documents() {
        assert_eq!(parse_yaml_to_json("").unwrap(), Value::Null);
        assert_eq!(parse_yaml_scalar("42"), Some(serde_json::json!(42)));
        assert_eq!(parse_yaml_scalar("true"), Some(serde_json::json!(true)));
    }

    #[test]
    fn parses_full_profile_preserving_bulk_sections_and_normalizing_rules() {
        let src = "\u{feff}x-base: &base\n  type: socks5\n  server: 192.0.2.1\n\
                   mixed-port: 7890\n\
                   proxies:\n\
                     - {<<: *base, name: node-a, port: 1080}\n\
                   proxy-groups:\n\
                     - {name: PROXY, type: select, proxies: [node-a, DIRECT]}\n\
                   proxy-providers:\n\
                     sub:\n\
                       type: file\n\
                       path: providers/sub.yaml\n\
                   rule-providers:\n\
                     ads:\n\
                       type: file\n\
                       path: providers/ads.yaml\n\
                   sub-rules:\n\
                     extra:\n\
                       - MATCH,PROXY\n\
                   rules:\n\
                     - DOMAIN-SUFFIX,example.com,PROXY\n\
                     - MATCH,DIRECT\n";
        let parsed = parse_profile_config_to_json(src).unwrap();
        assert_eq!(parsed["mixed-port"], 7890);
        assert_eq!(parsed["proxies"][0]["name"], "node-a");
        assert_eq!(parsed["proxies"][0]["server"], "192.0.2.1");
        assert_eq!(parsed["proxies"][0]["port"], 1080);
        assert_eq!(parsed["proxy-groups"][0]["name"], "PROXY");
        assert_eq!(parsed["proxy-providers"]["sub"]["type"], "file");
        assert_eq!(parsed["rule-providers"]["ads"]["type"], "file");
        assert_eq!(parsed["sub-rules"]["extra"][0], "MATCH,PROXY");
        assert!(parsed.get("rules").is_none());
        assert_eq!(parsed["rule"][0], "DOMAIN-SUFFIX,example.com,PROXY");
        assert_eq!(parsed["rule"][1], "MATCH,DIRECT");
    }

    #[test]
    fn profile_parser_handles_empty_legacy_rule_and_rejects_non_mappings() {
        assert_eq!(
            parse_profile_config_to_json("").unwrap(),
            serde_json::json!({})
        );
        assert_eq!(
            parse_profile_config_to_json("\u{feff}# comment only\n").unwrap(),
            serde_json::json!({})
        );
        let legacy = parse_profile_config_to_json("rule:\n  - MATCH,DIRECT\n").unwrap();
        assert_eq!(legacy["rule"][0], "MATCH,DIRECT");
        let both =
            parse_profile_config_to_json("rule:\n  - MATCH,REJECT\nrules:\n  - MATCH,DIRECT\n")
                .unwrap();
        assert_eq!(both["rule"][0], "MATCH,DIRECT");
        let null_rules =
            parse_profile_config_to_json("rule:\n  - MATCH,DIRECT\nrules: null\n").unwrap();
        assert_eq!(null_rules["rule"][0], "MATCH,DIRECT");
        assert!(parse_profile_config_to_json("ss://not-a-mapping").is_err());
        assert!(parse_profile_config_to_json("- item-a\n- item-b\n").is_err());
    }

    #[test]
    fn profile_parser_expands_nested_merges_and_aliases() {
        let src = r#"
root: &root
  cipher: aes-128-gcm
  udp: true
mid: &mid
  <<: *root
  password: secret
label: &lbl "hk-01"
proxies:
  - <<: *mid
    name: *lbl
    type: ss
    server: 192.0.2.9
    port: 8388
proxy-groups:
  - name: AUTO
    type: url-test
    proxies: [*lbl]
"#;
        let parsed = parse_profile_config_to_json(src).unwrap();
        assert_eq!(parsed["proxies"][0]["name"], "hk-01");
        assert_eq!(parsed["proxies"][0]["cipher"], "aes-128-gcm");
        assert_eq!(parsed["proxies"][0]["password"], "secret");
        assert_eq!(parsed["proxies"][0]["udp"], true);
        assert_eq!(parsed["proxy-groups"][0]["proxies"][0], "hk-01");
    }

    #[test]
    fn profile_parser_rejects_excessive_nesting_depth() {
        let mut src = String::new();
        for _ in 0..(MAX_YAML_DEPTH + 4) {
            src.push_str("a:\n  ");
        }
        src.push_str("leaf: 1\n");
        let err = parse_profile_config_to_json(&src).unwrap_err();
        assert!(err.message.contains("depth"));
    }

    #[test]
    fn profile_parser_rejects_unresolved_alias() {
        let err = yaml_to_value_checked(Yaml::Alias(1), true, 0).unwrap_err();
        assert!(err.message.contains("alias"));
    }
}
