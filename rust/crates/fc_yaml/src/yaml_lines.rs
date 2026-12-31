use serde::Serialize;

#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct ParsedYamlLine {
    pub indent: usize,
    pub is_item: bool,
    pub content_column: usize,
    pub content: String,
    pub key: Option<String>,
    pub value: Option<String>,
}

fn find_closing_quote(bytes: &[u8], quote: u8) -> Option<usize> {
    let mut i = 1usize;
    while i < bytes.len() {
        if quote == b'"' && bytes.get(i) == Some(&b'\\') {
            i += if i + 1 < bytes.len() { 2 } else { 1 };
            continue;
        }
        if bytes.get(i) == Some(&quote) {
            if quote == b'\'' && bytes.get(i + 1) == Some(&b'\'') {
                i += 2;
                continue;
            }
            return Some(i);
        }
        i += 1;
    }
    None
}

pub fn unquote_yaml(text: &str) -> String {
    let mut value = text.trim();
    let bytes = value.as_bytes();
    let search_from = match bytes.first() {
        Some(&q @ (b'\'' | b'"')) => find_closing_quote(bytes, q).map_or(0, |end| end + 1),
        _ => 0,
    };
    let comment = if value.starts_with('#') {
        Some(0)
    } else {
        value[search_from..].find(" #").map(|rel| search_from + rel)
    };
    if let Some(idx) = comment {
        value = value[..idx].trim_end();
    }
    let bytes = value.as_bytes();
    if bytes.len() >= 2 {
        if let Some(&q @ (b'\'' | b'"')) = bytes.first() {
            if find_closing_quote(bytes, q) == Some(bytes.len() - 1) {
                return value[1..value.len() - 1].to_string();
            }
        }
    }
    value.to_string()
}

pub fn parse_yaml_line(text: &str) -> Option<ParsedYamlLine> {
    let bytes = text.as_bytes();
    let mut indent = 0usize;
    while bytes.get(indent) == Some(&b' ') {
        indent += 1;
    }
    let rest = &text[indent..];
    let (is_item, dash_len, content) = if let Some(after_dash) = rest.strip_prefix('-') {
        if after_dash.is_empty() {
            (true, 1, "")
        } else if after_dash.starts_with(' ') {
            let trimmed = after_dash.trim_start_matches(' ');
            (true, 1 + (after_dash.len() - trimmed.len()), trimmed)
        } else {
            (false, 0, rest)
        }
    } else {
        (false, 0, rest)
    };
    if !is_item && (content.is_empty() || content.starts_with('#')) {
        return None;
    }
    let (key, value) = split_yaml_mapping(content)
        .map(|(k, v)| (Some(unquote_yaml(k)), Some(unquote_yaml(v))))
        .unwrap_or((None, None));
    Some(ParsedYamlLine {
        indent,
        is_item,
        content_column: indent + dash_len,
        content: content.to_string(),
        key,
        value,
    })
}

fn split_yaml_mapping(content: &str) -> Option<(&str, &str)> {
    let bytes = content.as_bytes();
    let first = *bytes.first()?;
    if matches!(first, b'#' | b'{' | b'[') {
        return None;
    }
    if first == b'\'' || first == b'"' {
        let end = find_closing_quote(bytes, first)?;
        let i = end + 1;
        let after = &content[i..];
        let colon = after.strip_prefix(':')?;
        if colon.is_empty() {
            return Some((&content[..i], ""));
        }
        if colon.starts_with(|c: char| c.is_whitespace()) {
            return Some((&content[..i], colon.trim_start()));
        }
        return None;
    }
    if first == b'-' && bytes.get(1).is_none_or(u8::is_ascii_whitespace) {
        return None;
    }
    let mut i = 0usize;
    while i < bytes.len() {
        let b = bytes.get(i).copied()?;
        if b == b'#' && i > 0 && bytes.get(i - 1).is_some_and(u8::is_ascii_whitespace) {
            return None;
        }
        if b == b':' {
            let key = &content[..i];
            let after = &content[i + 1..];
            if after.is_empty() {
                return Some((key, ""));
            }
            if after.starts_with(|c: char| c.is_whitespace()) {
                return Some((key, after.trim_start()));
            }
        }
        i += 1;
    }
    None
}

pub fn relax_yaml_scalar(text: &str) -> String {
    let bytes = text.as_bytes();
    if bytes.len() > 1 {
        if let Some(&q @ (b'\'' | b'"')) = bytes.first() {
            if find_closing_quote(bytes, q) == Some(bytes.len() - 1) {
                return text.to_string();
            }
        }
    }
    let unsafe_start = bytes.first().is_some_and(|b| {
        matches!(
            b,
            b'-' | b'?'
                | b':'
                | b','
                | b'['
                | b']'
                | b'{'
                | b'}'
                | b'#'
                | b'&'
                | b'*'
                | b'!'
                | b'|'
                | b'>'
                | b'%'
                | b'@'
                | b'`'
                | b'\''
                | b'"'
        )
    });
    if !unsafe_start && !text.contains(": ") && !text.contains(" #") && !text.ends_with(':') {
        text.to_string()
    } else {
        format!("'{}'", text.replace('\'', "''"))
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_mapping_and_list_items() {
        let item = parse_yaml_line("  - name: 'hk' # node").unwrap();
        assert_eq!(item.indent, 2);
        assert!(item.is_item);
        assert_eq!(item.content_column, 4);
        assert_eq!(item.key.as_deref(), Some("name"));
        assert_eq!(item.value.as_deref(), Some("hk"));
        assert!(parse_yaml_line("   # comment").is_none());
    }

    #[test]
    fn quotes_unsafe_scalars() {
        assert_eq!(relax_yaml_scalar("plain"), "plain");
        assert_eq!(relax_yaml_scalar("a: b"), "'a: b'");
        assert_eq!(relax_yaml_scalar("it's"), "it's");
        assert_eq!(relax_yaml_scalar(":bad"), "':bad'");
        assert_eq!(relax_yaml_scalar("'a' 'b'"), "'''a'' ''b'''");
        assert_eq!(unquote_yaml("\"a #b\" # comment"), "a #b");
        let escaped = parse_yaml_line("\"a\\\"b\": 'c #d'").unwrap();
        assert_eq!(escaped.key.as_deref(), Some("a\\\"b"));
        assert_eq!(escaped.value.as_deref(), Some("c #d"));
    }
}
