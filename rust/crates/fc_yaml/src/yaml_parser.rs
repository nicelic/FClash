use fc_types::BackendError;
use serde_json::{Map, Number, Value};
use yaml_rust2::{Yaml, YamlLoader};

pub fn parse_yaml_to_json(content: &str) -> Result<Value, BackendError> {
    let docs = YamlLoader::load_from_str(content)
        .map_err(|err| BackendError::new("yaml_parse_error", err.to_string()))?;
    let Some(first) = docs.into_iter().next() else {
        return Ok(Value::Null);
    };
    Ok(yaml_to_value(first))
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

fn key_to_string(key: Yaml) -> String {
    match key {
        Yaml::String(s) => s,
        Yaml::Integer(i) => i.to_string(),
        Yaml::Real(r) => r,
        Yaml::Boolean(b) => b.to_string(),
        Yaml::Null | Yaml::BadValue => "null".to_string(),
        other => yaml_to_value(other).to_string(),
    }
}

fn merge_hash(hash: yaml_rust2::yaml::Hash) -> Map<String, Value> {
    let mut map = Map::new();
    let mut merged: Vec<Yaml> = Vec::new();
    for (k, v) in hash {
        let key = key_to_string(k);
        if key == "<<" {
            match v {
                Yaml::Array(items) => merged.extend(items),
                other => merged.push(other),
            }
        } else {
            map.insert(key, yaml_to_value(v));
        }
    }
    for item in merged {
        if let Yaml::Hash(sub) = item {
            for (mk, mv) in merge_hash(sub) {
                map.entry(mk).or_insert(mv);
            }
        }
    }
    map
}

fn yaml_to_value(node: Yaml) -> Value {
    match node {
        Yaml::Null | Yaml::BadValue | Yaml::Alias(_) => Value::Null,
        Yaml::Boolean(b) => Value::Bool(b),
        Yaml::Integer(i) => Value::Number(Number::from(i)),
        Yaml::Real(r) => real_to_value(&r),
        Yaml::String(s) => Value::String(s),
        Yaml::Array(items) => Value::Array(items.into_iter().map(yaml_to_value).collect()),
        Yaml::Hash(hash) => Value::Object(merge_hash(hash)),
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
}
