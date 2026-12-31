#[repr(u8)]
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum TokenKind {
    Plain = 0,
    Comment = 1,
    String = 2,
    Key = 3,
    Number = 4,
    BoolNull = 5,
    Keyword = 6,
    Punct = 7,
    Operator = 8,
    Tag = 9,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct TokenSpan {
    pub start: u32,
    pub end: u32,
    pub kind: TokenKind,
}

fn push_span(out: &mut Vec<TokenSpan>, start: u32, end: u32, kind: TokenKind) {
    if end <= start || kind == TokenKind::Plain {
        return;
    }
    if let Some(last) = out.last_mut() {
        if last.kind == kind && last.end == start {
            last.end = end;
            return;
        }
    }
    out.push(TokenSpan { start, end, kind });
}

fn utf16_len(s: &str) -> u32 {
    s.encode_utf16().count() as u32
}

pub fn highlight_line(lang: &str, line: &str) -> Vec<TokenSpan> {
    if line.is_empty() {
        return Vec::new();
    }
    match lang {
        "js" | "javascript" => lex_js_line(line),
        _ => lex_yaml_line(line),
    }
}

fn lex_yaml_line(line: &str) -> Vec<TokenSpan> {
    let mut out = Vec::new();
    let bytes = line.as_bytes();
    let mut i = 0usize;
    let mut u16_pos = 0u32;

    while i < bytes.len() && (bytes[i] == b' ' || bytes[i] == b'\t') {
        i += 1;
        u16_pos += 1;
    }
    if i >= bytes.len() {
        return out;
    }
    if bytes[i] == b'#' {
        push_span(&mut out, u16_pos, utf16_len(line), TokenKind::Comment);
        return out;
    }
    if bytes[i] == b'-' && (i + 1 == bytes.len() || bytes[i + 1] == b' ' || bytes[i + 1] == b'\t') {
        push_span(&mut out, u16_pos, u16_pos + 1, TokenKind::Punct);
        i += 1;
        u16_pos += 1;
        while i < bytes.len() && (bytes[i] == b' ' || bytes[i] == b'\t') {
            i += 1;
            u16_pos += 1;
        }
    }

    if let Some((key_end_byte, colon_byte)) = find_yaml_key(&line[i..]) {
        let key_slice = &line[i..i + key_end_byte];
        let key_u16_len = utf16_len(key_slice);
        push_span(&mut out, u16_pos, u16_pos + key_u16_len, TokenKind::Key);
        let colon_u16 = u16_pos + utf16_len(&line[i..i + colon_byte]);
        push_span(&mut out, colon_u16, colon_u16 + 1, TokenKind::Punct);
        i += colon_byte + 1;
        u16_pos = colon_u16 + 1;
    }

    lex_yaml_value(&line[i..], u16_pos, &mut out);
    out
}

fn find_yaml_key(s: &str) -> Option<(usize, usize)> {
    let bytes = s.as_bytes();
    if bytes.is_empty() {
        return None;
    }
    let first = bytes[0];
    if matches!(
        first,
        b'#' | b'{' | b'[' | b'|' | b'>' | b':' | b'&' | b'*' | b'!'
    ) {
        return None;
    }
    let mut i = 0usize;
    if first == b'\'' || first == b'"' {
        let quote = first;
        i += 1;
        while i < bytes.len() {
            if bytes[i] == b'\\' && quote == b'"' {
                i += if i + 1 < bytes.len() { 2 } else { 1 };
                continue;
            }
            if bytes[i] == quote {
                if quote == b'\'' && i + 1 < bytes.len() && bytes[i + 1] == b'\'' {
                    i += 2;
                    continue;
                }
                i += 1;
                break;
            }
            i += 1;
        }
        let key_end = i;
        while i < bytes.len() && (bytes[i] == b' ' || bytes[i] == b'\t') {
            i += 1;
        }
        if i < bytes.len()
            && bytes[i] == b':'
            && (i + 1 == bytes.len() || bytes[i + 1] == b' ' || bytes[i + 1] == b'\t')
        {
            return Some((key_end, i));
        }
        return None;
    }

    while i < bytes.len() {
        let b = bytes[i];
        if b == b':' && (i + 1 == bytes.len() || bytes[i + 1] == b' ' || bytes[i + 1] == b'\t') {
            let mut key_end = i;
            while key_end > 0 && (bytes[key_end - 1] == b' ' || bytes[key_end - 1] == b'\t') {
                key_end -= 1;
            }
            if key_end == 0 {
                return None;
            }
            return Some((key_end, i));
        }
        if b == b'#' && i > 0 && (bytes[i - 1] == b' ' || bytes[i - 1] == b'\t') {
            return None;
        }
        i += 1;
    }
    None
}

fn lex_yaml_value(s: &str, mut u16_pos: u32, out: &mut Vec<TokenSpan>) {
    let bytes = s.as_bytes();
    let mut i = 0usize;
    while i < bytes.len() {
        let b = bytes[i];
        if b == b' ' || b == b'\t' {
            i += 1;
            u16_pos += 1;
            continue;
        }
        if b == b'#' && (i == 0 || bytes[i - 1] == b' ' || bytes[i - 1] == b'\t') {
            push_span(
                out,
                u16_pos,
                u16_pos + utf16_len(&s[i..]),
                TokenKind::Comment,
            );
            return;
        }
        if b == b'\'' || b == b'"' {
            let start = u16_pos;
            let quote = b;
            i += 1;
            u16_pos += 1;
            while i < bytes.len() {
                if quote == b'"' && bytes[i] == b'\\' && i + 1 < bytes.len() {
                    let ch = s[i + 1..].chars().next().unwrap();
                    i += 1 + ch.len_utf8();
                    u16_pos += 1 + ch.len_utf16() as u32;
                    continue;
                }
                let ch = s[i..].chars().next().unwrap();
                i += ch.len_utf8();
                u16_pos += ch.len_utf16() as u32;
                if ch == quote as char {
                    if quote == b'\'' && i < bytes.len() && bytes[i] == b'\'' {
                        i += 1;
                        u16_pos += 1;
                        continue;
                    }
                    break;
                }
            }
            push_span(out, start, u16_pos, TokenKind::String);
            continue;
        }
        if matches!(b, b'[' | b']' | b'{' | b'}' | b',' | b'|' | b'>') {
            push_span(out, u16_pos, u16_pos + 1, TokenKind::Punct);
            i += 1;
            u16_pos += 1;
            continue;
        }
        if matches!(b, b'&' | b'*' | b'!') {
            let start = u16_pos;
            while i < bytes.len()
                && !bytes[i].is_ascii_whitespace()
                && !matches!(bytes[i], b',' | b']' | b'}' | b'[' | b'{')
            {
                let ch = s[i..].chars().next().unwrap();
                i += ch.len_utf8();
                u16_pos += ch.len_utf16() as u32;
            }
            push_span(out, start, u16_pos, TokenKind::Tag);
            continue;
        }
        let start_b = i;
        let start_u = u16_pos;
        while i < bytes.len()
            && !matches!(bytes[i], b',' | b']' | b'}' | b'[' | b'{')
            && !(bytes[i] == b'#' && i > 0 && bytes[i - 1].is_ascii_whitespace())
        {
            let ch = s[i..].chars().next().unwrap();
            i += ch.len_utf8();
            u16_pos += ch.len_utf16() as u32;
        }
        let token = s[start_b..i].trim_end();
        let tok_u16_end = start_u + utf16_len(token);
        if matches!(
            token,
            "true" | "false" | "True" | "False" | "TRUE" | "FALSE" | "null" | "Null" | "NULL" | "~"
        ) {
            push_span(out, start_u, tok_u16_end, TokenKind::BoolNull);
        } else if is_number_token(token) {
            push_span(out, start_u, tok_u16_end, TokenKind::Number);
        }
    }
}

fn is_number_token(tok: &str) -> bool {
    if tok.is_empty() {
        return false;
    }
    let s = tok
        .strip_prefix('-')
        .or_else(|| tok.strip_prefix('+'))
        .unwrap_or(tok);
    if s.is_empty() {
        return false;
    }
    if let Some(hex) = s.strip_prefix("0x").or_else(|| s.strip_prefix("0X")) {
        return !hex.is_empty() && hex.bytes().all(|b| b.is_ascii_hexdigit() || b == b'_');
    }
    let mut seen_dot = false;
    for b in s.bytes() {
        if b == b'.' {
            if seen_dot {
                return false;
            }
            seen_dot = true;
        } else if !b.is_ascii_digit() && b != b'_' {
            return false;
        }
    }
    s.bytes().any(|b| b.is_ascii_digit())
}

fn is_js_keyword(word: &str) -> bool {
    matches!(
        word,
        "const"
            | "let"
            | "var"
            | "function"
            | "return"
            | "if"
            | "else"
            | "for"
            | "while"
            | "do"
            | "switch"
            | "case"
            | "default"
            | "break"
            | "continue"
            | "try"
            | "catch"
            | "finally"
            | "throw"
            | "new"
            | "typeof"
            | "instanceof"
            | "in"
            | "of"
            | "async"
            | "await"
            | "class"
            | "extends"
            | "this"
            | "export"
            | "import"
            | "from"
            | "delete"
            | "void"
    )
}

fn lex_js_line(line: &str) -> Vec<TokenSpan> {
    let mut out = Vec::new();
    let bytes = line.as_bytes();
    let mut i = 0usize;
    let mut u16_pos = 0u32;
    while i < bytes.len() {
        let b = bytes[i];
        if b == b'/' && i + 1 < bytes.len() && bytes[i + 1] == b'/' {
            push_span(&mut out, u16_pos, utf16_len(line), TokenKind::Comment);
            return out;
        }
        if b == b'/' && i + 1 < bytes.len() && bytes[i + 1] == b'*' {
            let start = u16_pos;
            if let Some(rel) = memchr::memmem::find(&bytes[i + 2..], b"*/") {
                let end_b = i + 2 + rel + 2;
                let end_u = u16_pos + utf16_len(&line[i..end_b]);
                push_span(&mut out, start, end_u, TokenKind::Comment);
                i = end_b;
                u16_pos = end_u;
                continue;
            }
            push_span(&mut out, start, utf16_len(line), TokenKind::Comment);
            return out;
        }
        if matches!(b, b'\'' | b'"' | b'`') {
            let start = u16_pos;
            let quote = b;
            i += 1;
            u16_pos += 1;
            while i < bytes.len() {
                if bytes[i] == b'\\' && i + 1 < bytes.len() {
                    let ch = line[i + 1..].chars().next().unwrap();
                    i += 1 + ch.len_utf8();
                    u16_pos += 1 + ch.len_utf16() as u32;
                    continue;
                }
                let ch = line[i..].chars().next().unwrap();
                i += ch.len_utf8();
                u16_pos += ch.len_utf16() as u32;
                if ch == quote as char {
                    break;
                }
            }
            push_span(&mut out, start, u16_pos, TokenKind::String);
            continue;
        }
        if b.is_ascii_digit() {
            let start = u16_pos;
            while i < bytes.len()
                && (bytes[i].is_ascii_alphanumeric() || bytes[i] == b'.' || bytes[i] == b'_')
            {
                i += 1;
                u16_pos += 1;
            }
            push_span(&mut out, start, u16_pos, TokenKind::Number);
            continue;
        }
        if b.is_ascii_alphabetic() || b == b'_' || b == b'$' {
            let start_b = i;
            let start_u = u16_pos;
            while i < bytes.len()
                && (bytes[i].is_ascii_alphanumeric() || bytes[i] == b'_' || bytes[i] == b'$')
            {
                i += 1;
                u16_pos += 1;
            }
            let word = &line[start_b..i];
            if matches!(word, "true" | "false" | "null" | "undefined") {
                push_span(&mut out, start_u, u16_pos, TokenKind::BoolNull);
            } else if is_js_keyword(word) {
                push_span(&mut out, start_u, u16_pos, TokenKind::Keyword);
            }
            continue;
        }
        if matches!(
            b,
            b'(' | b')' | b'{' | b'}' | b'[' | b']' | b',' | b';' | b':' | b'.'
        ) {
            push_span(&mut out, u16_pos, u16_pos + 1, TokenKind::Punct);
            i += 1;
            u16_pos += 1;
            continue;
        }
        if matches!(
            b,
            b'=' | b'!'
                | b'<'
                | b'>'
                | b'+'
                | b'-'
                | b'*'
                | b'/'
                | b'%'
                | b'&'
                | b'|'
                | b'^'
                | b'?'
        ) {
            push_span(&mut out, u16_pos, u16_pos + 1, TokenKind::Operator);
            i += 1;
            u16_pos += 1;
            continue;
        }
        let ch = line[i..].chars().next().unwrap();
        i += ch.len_utf8();
        u16_pos += ch.len_utf16() as u32;
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn lexes_yaml_key_value_comment() {
        let spans = highlight_line("yaml", "mixed-port: 7890 # local");
        assert!(spans
            .iter()
            .any(|s| s.kind == TokenKind::Key && s.start == 0 && s.end == 10));
        assert!(spans
            .iter()
            .any(|s| s.kind == TokenKind::Number && s.start == 12 && s.end == 16));
        assert!(spans
            .iter()
            .any(|s| s.kind == TokenKind::Comment && s.start == 17));
    }

    #[test]
    fn lexes_js_keywords_and_strings() {
        let spans = highlight_line("javascript", "const name = \"flclash\"; // ok");
        assert!(spans
            .iter()
            .any(|s| s.kind == TokenKind::Keyword && s.start == 0 && s.end == 5));
        assert!(spans.iter().any(|s| s.kind == TokenKind::String));
        assert!(spans.iter().any(|s| s.kind == TokenKind::Comment));
    }

    #[test]
    fn handles_very_long_lines_linearly() {
        let long = format!("key: \"{}\"", "a".repeat(20_000));
        let spans = highlight_line("yaml", &long);
        assert!(spans.iter().any(|s| s.kind == TokenKind::String));
    }
}
