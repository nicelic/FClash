use regex::Regex;
use serde_json::{Map, Value};
use std::collections::HashMap;
use std::sync::OnceLock;

fn unsafe_plain_key_re() -> &'static Regex {
    static RE: OnceLock<Regex> = OnceLock::new();
    RE.get_or_init(|| Regex::new(r#"^[\s\-?:\[\]{},#&*!|>'"%@`]|[\t\n]|\s$|: |\s#|:$"#).unwrap())
}

fn non_string_plain_key_re() -> &'static Regex {
    static RE: OnceLock<Regex> = OnceLock::new();
    RE.get_or_init(|| {
        Regex::new(
            r"^(?:~|null|Null|NULL|y|Y|yes|Yes|YES|n|N|no|No|NO|true|True|TRUE|false|False|FALSE|on|On|ON|off|Off|OFF|=)$|^[-+]?\.?[0-9]|^[-+]?\.(?:inf|Inf|INF)$|^\.(?:nan|NaN|NAN)$",
        )
        .unwrap()
    })
}

fn needs_escape(ch: char) -> bool {
    let code = ch as u32;
    (code < 0x20 && code != 0x09 && code != 0x0A)
        || (0x7F..=0x9F).contains(&code)
        || code == 0x2028
        || code == 0x2029
        || (0xD800..=0xDFFF).contains(&code)
        || code == 0xFEFF
        || code == 0xFFFE
        || code == 0xFFFF
}

fn escape_char(out: &mut String, ch: char) {
    let code = ch as u32;
    match code {
        0x00 => out.push_str(r"\0"),
        0x07 => out.push_str(r"\a"),
        0x08 => out.push_str(r"\b"),
        0x09 => out.push_str(r"\t"),
        0x0A => out.push_str(r"\n"),
        0x0B => out.push_str(r"\v"),
        0x0C => out.push_str(r"\f"),
        0x0D => out.push_str(r"\r"),
        0x1B => out.push_str(r"\e"),
        0x85 => out.push_str(r"\N"),
        0x2028 => out.push_str(r"\L"),
        0x2029 => out.push_str(r"\P"),
        c if c <= 0xFF => out.push_str(&format!("\\x{c:02x}")),
        c => out.push_str(&format!("\\u{c:04x}")),
    }
}

pub fn write_yaml(value: &Value) -> String {
    let mut writer = YamlWriter {
        out: String::new(),
        indents: vec![String::new()],
        plain_keys: HashMap::new(),
    };
    writer.document(value);
    writer.out
}

pub fn sanitize_profile_config(root: &mut Value) {
    let Some(map) = root.as_object_mut() else {
        return;
    };
    map.insert(
        "external-controller-tls".to_string(),
        Value::String(String::new()),
    );
    map.insert(
        "external-controller-unix".to_string(),
        Value::String(String::new()),
    );
    map.insert(
        "external-controller-pipe".to_string(),
        Value::String(String::new()),
    );
    map.insert("skip-auth-prefixes".to_string(), Value::Array(Vec::new()));
}

struct YamlWriter {
    out: String,
    indents: Vec<String>,
    plain_keys: HashMap<String, bool>,
}

fn float_sentinel(map: &Map<String, Value>) -> Option<&'static str> {
    if map.len() != 1 {
        return None;
    }
    match map.get("__fc_yaml_float__")?.as_str()? {
        "nan" => Some(".nan"),
        "inf" => Some(".inf"),
        "-inf" => Some("-.inf"),
        _ => None,
    }
}

fn raw_map_sentinel(map: &Map<String, Value>) -> Option<&Vec<Value>> {
    if map.len() != 1 {
        return None;
    }
    map.get("__fc_yaml_map__")?.as_array()
}

fn is_non_empty_container(value: &Value) -> bool {
    match value {
        Value::Object(map) => {
            if float_sentinel(map).is_some() {
                false
            } else if let Some(pairs) = raw_map_sentinel(map) {
                !pairs.is_empty()
            } else {
                !map.is_empty()
            }
        }
        Value::Array(list) => !list.is_empty(),
        _ => false,
    }
}

fn format_number(n: &serde_json::Number) -> String {
    let s = n.to_string();
    if n.is_f64() && !s.contains('.') {
        if let Some(pos) = s.find(['e', 'E']) {
            return format!("{}.0{}", &s[..pos], &s[pos..]);
        }
        return format!("{s}.0");
    }
    s
}

impl YamlWriter {
    fn document(&mut self, value: &Value) {
        if is_non_empty_container(value) {
            match value {
                Value::Object(map) => {
                    if let Some(pairs) = raw_map_sentinel(map) {
                        self.pair_entries(pairs, 0, false);
                    } else {
                        self.entries(map, 0, false);
                    }
                }
                Value::Array(list) => self.items(list, 0, false),
                _ => unreachable!(),
            }
        } else {
            self.scalar(value, 2);
        }
    }

    fn indent(&mut self, width: usize) -> &str {
        while self.indents.len() <= width {
            let next = " ".repeat(self.indents.len());
            self.indents.push(next);
        }
        &self.indents[width]
    }

    fn write_value_after_key(&mut self, value: &Value, indent: usize) {
        self.out.push(':');
        if is_non_empty_container(value) {
            self.out.push('\n');
            match value {
                Value::Object(child) => {
                    if let Some(pairs) = raw_map_sentinel(child) {
                        self.pair_entries(pairs, indent + 2, false);
                    } else {
                        self.entries(child, indent + 2, false);
                    }
                }
                Value::Array(child) => self.items(child, indent + 2, false),
                _ => unreachable!(),
            }
        } else {
            self.out.push(' ');
            self.scalar(value, indent + 2);
        }
    }

    fn entries(&mut self, map: &Map<String, Value>, indent: usize, continues_line: bool) {
        let mut inline = continues_line;
        for (key, value) in map {
            if !inline {
                let pad = self.indent(indent).to_string();
                self.out.push_str(&pad);
            }
            inline = false;
            self.key(key);
            self.write_value_after_key(value, indent);
        }
    }

    fn pair_entries(&mut self, pairs: &[Value], indent: usize, continues_line: bool) {
        let mut inline = continues_line;
        for pair in pairs {
            let Some(arr) = pair.as_array() else {
                continue;
            };
            if arr.len() != 2 {
                continue;
            }
            if !inline {
                let pad = self.indent(indent).to_string();
                self.out.push_str(&pad);
            }
            inline = false;
            self.value_key(&arr[0]);
            self.write_value_after_key(&arr[1], indent);
        }
    }

    fn items(&mut self, list: &[Value], indent: usize, continues_line: bool) {
        let mut inline = continues_line;
        for item in list {
            if !inline {
                let pad = self.indent(indent).to_string();
                self.out.push_str(&pad);
            }
            inline = false;
            self.out.push_str("- ");
            if is_non_empty_container(item) {
                match item {
                    Value::Object(child) => {
                        if let Some(pairs) = raw_map_sentinel(child) {
                            self.pair_entries(pairs, indent + 2, true);
                        } else {
                            self.entries(child, indent + 2, true);
                        }
                    }
                    Value::Array(child) => self.items(child, indent + 2, true),
                    _ => unreachable!(),
                }
            } else {
                self.scalar(item, indent + 2);
            }
        }
    }

    fn value_key(&mut self, key: &Value) {
        match key {
            Value::String(text) => self.key(text),
            Value::Null => self.out.push_str("null"),
            Value::Bool(b) => self.out.push_str(if *b { "true" } else { "false" }),
            Value::Number(n) => self.out.push_str(&format_number(n)),
            Value::Object(map) => {
                if let Some(token) = float_sentinel(map) {
                    self.out.push_str(token);
                } else {
                    self.quoted(&key.to_string());
                }
            }
            _ => self.quoted(&key.to_string()),
        }
    }

    fn key(&mut self, key: &str) {
        let is_plain = if let Some(&cached) = self.plain_keys.get(key) {
            cached
        } else {
            let plain = !key.is_empty()
                && !unsafe_plain_key_re().is_match(key)
                && !non_string_plain_key_re().is_match(key)
                && !key.chars().any(needs_escape);
            self.plain_keys.insert(key.to_string(), plain);
            plain
        };
        if is_plain {
            self.out.push_str(key);
        } else {
            self.quoted(key);
        }
    }

    fn scalar(&mut self, value: &Value, content_indent: usize) {
        match value {
            Value::String(text) if fits_literal(text) => self.literal(text, content_indent),
            Value::String(text) => self.quoted(text),
            Value::Object(map) => {
                if let Some(token) = float_sentinel(map) {
                    self.out.push_str(token);
                } else {
                    self.out.push_str("{}");
                }
            }
            Value::Array(_) => self.out.push_str("[]"),
            Value::Null => self.out.push_str("null"),
            Value::Bool(b) => self.out.push_str(if *b { "true" } else { "false" }),
            Value::Number(n) => self.out.push_str(&format_number(n)),
        }
        self.out.push('\n');
    }

    fn literal(&mut self, text: &str, indent: usize) {
        let keeps_break = text.ends_with('\n');
        self.out.push_str(if keeps_break { "|" } else { "|-" });
        let body = if keeps_break {
            &text[..text.len() - 1]
        } else {
            text
        };
        let prefix = self.indent(indent).to_string();
        for line in body.split('\n') {
            self.out.push('\n');
            if !line.is_empty() {
                self.out.push_str(&prefix);
                self.out.push_str(line);
            }
        }
    }

    fn quoted(&mut self, text: &str) {
        self.out.push('"');
        for ch in text.chars() {
            match ch {
                '"' => self.out.push_str(r#"\""#),
                '\\' => self.out.push_str(r"\\"),
                '\t' | '\n' => escape_char(&mut self.out, ch),
                c if needs_escape(c) => escape_char(&mut self.out, c),
                c => self.out.push(c),
            }
        }
        self.out.push('"');
    }
}

fn fits_literal(text: &str) -> bool {
    let Some(first_break) = text.find('\n') else {
        return false;
    };
    if first_break == 0 || text.ends_with("\n\n") {
        return false;
    }
    let first = text.as_bytes()[0];
    first != b' ' && first != b'\t' && !text.chars().any(needs_escape)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn matches_yaml_writer_quoting_and_order() {
        let val: Value = serde_json::from_str(
            r#"{"mixed-port":7890,"yes":"on","note":"line1\nline2","empty":[],"obj":{}}"#,
        )
        .unwrap();
        let yaml = write_yaml(&val);
        assert_eq!(
            yaml,
            "mixed-port: 7890\n\"yes\": \"on\"\nnote: |-\n  line1\n  line2\nempty: []\nobj: {}\n"
        );
    }

    #[test]
    fn sanitize_clears_unauthenticated_controllers() {
        let mut val: Value = serde_json::from_str(
            r#"{"external-controller-unix":"/tmp/x","external-controller-pipe":"\\\\.\\pipe\\x"}"#,
        )
        .unwrap();
        sanitize_profile_config(&mut val);
        assert_eq!(val["external-controller-unix"], "");
        assert_eq!(val["external-controller-pipe"], "");
        assert_eq!(val["external-controller-tls"], "");
        assert_eq!(val["skip-auth-prefixes"], serde_json::json!([]));
    }

    #[test]
    fn handles_non_finite_floats_and_non_string_keys() {
        let val: Value = serde_json::from_str(concat!(
            r#"{"nan":{"__fc_yaml_float__":"nan"},"inf":{"__fc_yaml_float__":"inf"},"#,
            r#""ninf":{"__fc_yaml_float__":"-inf"},"big":1e21,"#,
            r#""raw":{"__fc_yaml_map__":[[1,"one"],[2.5,"half"],[true,"yes"],[null,"none"]]}}"#,
        ))
        .unwrap();
        let yaml = write_yaml(&val);
        assert_eq!(
            yaml,
            concat!(
                "nan: .nan\ninf: .inf\nninf: -.inf\nbig: 1.0e+21\nraw:\n",
                "  1: \"one\"\n  2.5: \"half\"\n  true: \"yes\"\n  null: \"none\"\n",
            )
        );
    }
}
