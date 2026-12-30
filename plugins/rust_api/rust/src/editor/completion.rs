use std::collections::HashSet;

const MAX_SUGGESTIONS: usize = 60;

fn starts_segment(chars: &[char], index: usize) -> bool {
    let previous = chars[index - 1];
    if matches!(previous, '-' | '_' | '.') {
        return true;
    }
    let current = chars[index];
    previous.is_lowercase() && current.is_uppercase()
}

pub fn completion_score(candidate: &str, typed: &str) -> Option<i32> {
    if typed.is_empty() {
        return Some(0);
    }
    let lower = candidate.to_lowercase();
    let lower_typed = typed.to_lowercase();
    let cand_len = candidate.chars().count() as i32;
    if lower.starts_with(&lower_typed) {
        let bonus = if candidate.starts_with(typed) { 100 } else { 0 };
        return Some(3000 - cand_len + bonus);
    }
    let orig_chars: Vec<char> = candidate.chars().collect();
    let lower_chars: Vec<char> = lower.chars().collect();
    let typed_chars: Vec<char> = lower_typed.chars().collect();
    let mut lower_pos = 0usize;
    for i in 0..orig_chars.len() {
        if i >= 1
            && starts_segment(&orig_chars, i)
            && lower_chars.len() >= lower_pos + typed_chars.len()
            && lower_chars[lower_pos..lower_pos + typed_chars.len()] == typed_chars[..]
        {
            return Some(2000 - i as i32 - cand_len);
        }
        lower_pos += orig_chars[i].to_lowercase().count();
    }
    if lower_chars.is_empty() || lower_chars[0] != typed_chars[0] {
        return None;
    }
    let mut matched = 1usize;
    for &ch in &lower_chars[1..] {
        if matched >= typed_chars.len() {
            break;
        }
        if ch == typed_chars[matched] {
            matched += 1;
        }
    }
    if matched == typed_chars.len() {
        Some(1000 - cand_len)
    } else {
        None
    }
}

pub fn rank_indices(typed: &str, candidates: &[String]) -> Vec<usize> {
    rank_indices_with_flags(typed, candidates, &[])
}

pub fn rank_indices_with_flags(
    typed: &str,
    candidates: &[String],
    has_snippet: &[bool],
) -> Vec<usize> {
    if typed.is_empty() {
        return Vec::new();
    }
    let mut seen: HashSet<&str> = HashSet::new();
    let mut scored: Vec<(i32, usize)> = Vec::new();
    for (index, label) in candidates.iter().enumerate() {
        let allow_exact = has_snippet.get(index).copied().unwrap_or(false);
        if !seen.insert(label.as_str()) || (label == typed && !allow_exact) {
            continue;
        }
        if let Some(score) = completion_score(label, typed) {
            scored.push((score, index));
        }
    }
    scored.sort_by(|a, b| b.0.cmp(&a.0).then_with(|| a.1.cmp(&b.1)));
    scored
        .into_iter()
        .take(MAX_SUGGESTIONS)
        .map(|(_, idx)| idx)
        .collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn ranks_prefix_before_segment_before_subsequence() {
        let items = vec![
            "mixed-port".to_string(),
            "my-proxy".to_string(),
            "proxy-port".to_string(),
            "port-map".to_string(),
        ];
        let ranked = rank_indices("po", &items);
        let labels: Vec<&str> = ranked.iter().map(|&i| items[i].as_str()).collect();
        assert_eq!(labels, vec!["port-map", "mixed-port", "proxy-port"]);
    }

    #[test]
    fn handles_multi_char_lowercase_segment_boundaries() {
        assert!(completion_score("İ-proxy", "pr").is_some());
    }
}
