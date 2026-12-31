use regex::RegexBuilder;
use ropey::Rope;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct MatchRange {
    pub start: u32,
    pub end: u32,
}

fn is_word_byte_or_char(ch: char) -> bool {
    ch.is_alphanumeric() || ch == '_'
}

fn map_byte_ranges_to_utf16(text: &str, raw_hits: Vec<(usize, usize)>) -> Vec<MatchRange> {
    let mut cursor_byte = 0usize;
    let mut cursor_u16 = 0u32;
    let mut out = Vec::with_capacity(raw_hits.len());
    for (start_b, end_b) in raw_hits {
        if start_b > cursor_byte {
            cursor_u16 += text[cursor_byte..start_b].encode_utf16().count() as u32;
            cursor_byte = start_b;
        }
        let start_u16 = cursor_u16;
        if end_b > cursor_byte {
            cursor_u16 += text[cursor_byte..end_b].encode_utf16().count() as u32;
            cursor_byte = end_b;
        }
        out.push(MatchRange {
            start: start_u16,
            end: cursor_u16,
        });
    }
    out
}

fn matches_whole_word(text: &str, start: usize, end: usize) -> bool {
    let before_ok = text[..start]
        .chars()
        .next_back()
        .is_none_or(|ch| !is_word_byte_or_char(ch));
    let after_ok = text[end..]
        .chars()
        .next()
        .is_none_or(|ch| !is_word_byte_or_char(ch));
    before_ok && after_ok
}

pub fn find_all(
    rope: &Rope,
    query: &str,
    is_regex: bool,
    case_sensitive: bool,
    whole_word: bool,
    max_matches: usize,
) -> Result<Vec<MatchRange>, String> {
    if query.is_empty() || max_matches == 0 {
        return Ok(Vec::new());
    }
    let text = rope.to_string();
    find_in_str(
        &text,
        query,
        is_regex,
        case_sensitive,
        whole_word,
        max_matches,
    )
}

pub fn find_in_str(
    text: &str,
    query: &str,
    is_regex: bool,
    case_sensitive: bool,
    whole_word: bool,
    max_matches: usize,
) -> Result<Vec<MatchRange>, String> {
    if query.is_empty() || max_matches == 0 {
        return Ok(Vec::new());
    }
    let mut raw_hits: Vec<(usize, usize)> = Vec::new();
    if is_regex {
        let re = RegexBuilder::new(query)
            .case_insensitive(!case_sensitive)
            .multi_line(true)
            .build()
            .map_err(|err| err.to_string())?;
        for m in re.find_iter(text) {
            if whole_word && !matches_whole_word(text, m.start(), m.end()) {
                continue;
            }
            raw_hits.push((m.start(), m.end()));
            if raw_hits.len() >= max_matches {
                break;
            }
        }
    } else if case_sensitive {
        for pos in memchr::memmem::find_iter(text.as_bytes(), query.as_bytes()) {
            let end = pos + query.len();
            if whole_word && !matches_whole_word(text, pos, end) {
                continue;
            }
            raw_hits.push((pos, end));
            if raw_hits.len() >= max_matches {
                break;
            }
        }
    } else {
        let escaped = regex::escape(query);
        let re = RegexBuilder::new(&escaped)
            .case_insensitive(true)
            .build()
            .map_err(|err| err.to_string())?;
        for m in re.find_iter(text) {
            if whole_word && !matches_whole_word(text, m.start(), m.end()) {
                continue;
            }
            raw_hits.push((m.start(), m.end()));
            if raw_hits.len() >= max_matches {
                break;
            }
        }
    }

    if raw_hits.is_empty() {
        return Ok(Vec::new());
    }
    Ok(map_byte_ranges_to_utf16(text, raw_hits))
}

pub fn replace_all_in_str(
    text: &str,
    query: &str,
    replacement: &str,
    is_regex: bool,
    case_sensitive: bool,
    whole_word: bool,
) -> Result<String, String> {
    if text.is_empty() || query.is_empty() {
        return Ok(text.to_string());
    }
    if !is_regex && case_sensitive && !whole_word {
        return Ok(text.replace(query, replacement));
    }
    let pattern = if is_regex {
        query.to_string()
    } else {
        regex::escape(query)
    };
    let re = RegexBuilder::new(&pattern)
        .case_insensitive(!case_sensitive)
        .multi_line(true)
        .build()
        .map_err(|err| err.to_string())?;
    if !whole_word {
        return Ok(re
            .replace_all(text, regex::NoExpand(replacement))
            .into_owned());
    }
    let mut out = String::with_capacity(text.len());
    let mut cursor = 0usize;
    for m in re.find_iter(text) {
        if !matches_whole_word(text, m.start(), m.end()) {
            continue;
        }
        out.push_str(&text[cursor..m.start()]);
        out.push_str(replacement);
        cursor = m.end();
    }
    if cursor == 0 {
        return Ok(text.to_string());
    }
    out.push_str(&text[cursor..]);
    Ok(out)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn finds_literal_and_whole_word_with_utf16_offsets() {
        let rope = Rope::from_str("你foo foo bar foobar");
        let hits = find_all(&rope, "foo", false, true, true, 10).unwrap();
        assert_eq!(hits, vec![MatchRange { start: 5, end: 8 }]);
    }

    #[test]
    fn computes_utf16_offsets_across_astral_chars() {
        let hits = find_in_str("🚀 a 你 🚀 b", "b", false, true, true, 10).unwrap();
        assert_eq!(hits, vec![MatchRange { start: 10, end: 11 }]);
    }

    #[test]
    fn finds_case_insensitive_regex() {
        let hits = find_in_str("alpha BETA gamma", r"beta|gamma", true, false, false, 10).unwrap();
        assert_eq!(
            hits,
            vec![
                MatchRange { start: 6, end: 10 },
                MatchRange { start: 11, end: 16 }
            ]
        );
    }

    #[test]
    fn replaces_all_literally_and_whole_word() {
        let out = replace_all_in_str("foo foobar FOO", "foo", "$1!", false, false, true).unwrap();
        assert_eq!(out, "$1! foobar $1!");
        let out2 = replace_all_in_str("a1 b2", r"([a-z])\d", "X", true, true, false).unwrap();
        assert_eq!(out2, "X X");
    }
}
