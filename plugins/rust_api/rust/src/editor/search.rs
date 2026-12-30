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

fn build_byte_to_utf16_map(text: &str) -> Vec<u32> {
    let mut map = vec![0u32; text.len() + 1];
    let mut u16_pos = 0u32;
    for (byte_idx, ch) in text.char_indices() {
        map[byte_idx] = u16_pos;
        u16_pos += ch.len_utf16() as u32;
    }
    map[text.len()] = u16_pos;
    map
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
    let map = build_byte_to_utf16_map(text);
    Ok(raw_hits
        .into_iter()
        .map(|(s, e)| MatchRange {
            start: map[s],
            end: map[e],
        })
        .collect())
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
}
