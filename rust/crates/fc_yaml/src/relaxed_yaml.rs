use crate::yaml_lines::relax_yaml_scalar;
use serde::Deserialize;
use std::collections::BTreeMap;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum SchemaKind {
    Map,
    List,
    Scalar,
}

#[derive(Debug, Clone, Deserialize)]
pub struct SchemaNode {
    pub kind: SchemaKind,
    #[serde(default)]
    pub fields: BTreeMap<String, SchemaNode>,
    #[serde(default)]
    pub entry: Option<Box<SchemaNode>>,
}

impl SchemaNode {
    fn opaque_map() -> Self {
        Self {
            kind: SchemaKind::Map,
            fields: BTreeMap::new(),
            entry: None,
        }
    }

    fn find_field(&self, name: &str) -> Option<(&str, &SchemaNode)> {
        self.fields
            .iter()
            .find(|(k, _)| k.eq_ignore_ascii_case(name))
            .map(|(k, v)| (k.as_str(), v))
    }

    fn is_scalar_list(&self) -> bool {
        self.kind == SchemaKind::List
            && self
                .entry
                .as_deref()
                .is_some_and(|e| e.kind == SchemaKind::Scalar)
    }
}

#[derive(Debug, Clone, Deserialize)]
pub struct EditorSchemaSpec {
    pub root: SchemaNode,
    #[serde(default)]
    pub section: Option<String>,
}

struct Frame {
    schema: SchemaNode,
    indent: usize,
    owner_indent: isize,
    child_indent: Option<usize>,
}

struct Block {
    indent: usize,
    is_list: bool,
    base: Option<usize>,
}

/// Rewrites loosely indented YAML using `schema`, dropping an optional leading
/// section header and turning comma-separated scalar lists into block entries.
/// Returns `None` when `schema.root.kind` is not `Map`.
pub fn relax_yaml(content: &str, schema: &EditorSchemaSpec) -> Option<String> {
    if schema.root.kind != SchemaKind::Map {
        return None;
    }
    let mut relaxer = Relaxer {
        frames: vec![Frame {
            schema: schema.root.clone(),
            indent: 0,
            owner_indent: -1,
            child_indent: None,
        }],
        section: schema.section.as_deref(),
        out: Vec::new(),
        block: None,
        started: false,
    };
    Some(relaxer.run(content))
}

struct Relaxer<'a> {
    frames: Vec<Frame>,
    section: Option<&'a str>,
    out: Vec<String>,
    block: Option<Block>,
    started: bool,
}

impl<'a> Relaxer<'a> {
    fn run(&mut self, content: &str) -> String {
        for raw in content.split('\n') {
            let (indent, text) = split_indent(raw);
            if text.is_empty() || text.starts_with('#') {
                continue;
            }
            if !self.started && self.matches_section_header(text) {
                continue;
            }
            self.line(indent, text);
        }
        let mut joined = self.out.join("\n");
        joined.push('\n');
        joined
    }

    fn matches_section_header(&self, text: &str) -> bool {
        let Some(section) = self.section else {
            return false;
        };
        let Some(colon_pos) = text.find([':', '：']) else {
            return false;
        };
        let head = text[..colon_pos].trim_end();
        let tail = &text[colon_pos..];
        let after_colon = tail
            .strip_prefix(':')
            .or_else(|| tail.strip_prefix('：'))
            .unwrap_or("");
        head.eq_ignore_ascii_case(section) && after_colon.trim().is_empty()
    }

    fn line(&mut self, indent: usize, text: &str) {
        if !self.started {
            if let Some(item) = item_of(text, false) {
                let extra = text.len().saturating_sub(item.len());
                if self.key_line(indent + extra, item, true) {
                    return;
                }
            }
        }
        if !self.key_line(indent, text, false) {
            self.value_line(indent, text);
        }
    }

    fn key_line(&mut self, indent: usize, text: &str, known_only: bool) -> bool {
        if let Some((name, spaced, rest)) = match_named_key(text) {
            let known: Vec<usize> = self
                .frames
                .iter()
                .enumerate()
                .filter_map(|(i, f)| f.schema.find_field(name).map(|_| i))
                .collect();
            if !known.is_empty() && (spaced || !rest.contains(':')) {
                let target = self.pick(&known, indent);
                let frame_indent = self.enter(target, indent);
                let field_pair = self
                    .frames
                    .get(target)
                    .and_then(|f| f.schema.find_field(name))
                    .map(|(k, v)| (k.to_string(), v.clone()));
                if let Some((key, node)) = field_pair {
                    self.emit_key(frame_indent, &key, &node, rest, indent);
                    return true;
                }
            }
        }
        if known_only {
            return false;
        }
        let Some((key, rest)) = match_free_key(text) else {
            return false;
        };
        let all: Vec<usize> = (0..self.frames.len()).collect();
        let target = self.pick(&all, indent);
        let frame_indent = self.enter(target, indent);
        let node = self
            .frames
            .get(target)
            .and_then(|f| f.schema.entry.as_deref())
            .cloned()
            .unwrap_or_else(SchemaNode::opaque_map);
        self.emit_key(frame_indent, key, &node, rest, indent);
        true
    }

    fn pick(&self, candidates: &[usize], indent: usize) -> usize {
        if let Some(&idx) = candidates
            .iter()
            .rev()
            .find(|&&i| self.frames.get(i).and_then(|f| f.child_indent) == Some(indent))
        {
            return idx;
        }
        if let Some(&idx) = candidates.iter().rev().find(|&&i| {
            let Some(frame) = self.frames.get(i) else {
                return false;
            };
            match frame.child_indent {
                Some(child) => child <= indent,
                None => (indent as isize) > frame.owner_indent,
            }
        }) {
            return idx;
        }
        candidates.first().copied().unwrap_or(0)
    }

    fn enter(&mut self, index: usize, indent: usize) -> usize {
        self.frames.truncate(index + 1);
        self.started = true;
        if let Some(frame) = self.frames.get_mut(index) {
            if frame.child_indent.is_none() {
                frame.child_indent = Some(indent);
            }
            return frame.indent;
        }
        0
    }

    fn emit_key(
        &mut self,
        frame_indent: usize,
        key: &str,
        schema: &SchemaNode,
        value: &str,
        indent: usize,
    ) {
        let pad = " ".repeat(frame_indent);
        let inline = strip_comment(value);
        let is_list = schema.is_scalar_list();
        if !inline.is_empty() && (!is_list || is_node_start(inline)) {
            self.block = Some(Block {
                indent: frame_indent + 2,
                is_list: false,
                base: None,
            });
            self.out.push(format!("{pad}{key}: {value}"));
            return;
        }
        self.block = Some(Block {
            indent: frame_indent + 2,
            is_list,
            base: None,
        });
        self.out.push(format!("{pad}{key}:"));
        if !inline.is_empty() {
            self.entries(inline);
        } else if schema.kind == SchemaKind::Map {
            self.frames.push(Frame {
                schema: schema.clone(),
                indent: frame_indent + 2,
                owner_indent: indent as isize,
                child_indent: None,
            });
        }
    }

    fn value_line(&mut self, indent: usize, text: &str) {
        let Some(block) = self.block.as_mut() else {
            self.out.push(format!("{}{text}", " ".repeat(indent)));
            return;
        };
        let block_indent = block.indent;
        if block.is_list {
            if let Some(item) = item_of(text, true) {
                let entry = strip_comment(item);
                let pad = " ".repeat(block_indent);
                if entry.is_empty() {
                    self.out.push(format!("{pad}-"));
                } else {
                    self.out
                        .push(format!("{pad}- {}", relax_yaml_scalar(entry)));
                }
                return;
            }
            if !is_node_start(text) {
                self.entries(strip_comment(text));
                return;
            }
        }
        let base = *block.base.get_or_insert(indent);
        let extra = indent.saturating_sub(base);
        self.out
            .push(format!("{}{text}", " ".repeat(block_indent + extra)));
    }

    fn entries(&mut self, text: &str) {
        let pad = " ".repeat(self.block.as_ref().map_or(0, |b| b.indent));
        for part in text.split([',', '，']) {
            let entry = part.trim();
            if !entry.is_empty() {
                self.out
                    .push(format!("{pad}- {}", relax_yaml_scalar(entry)));
            }
        }
    }
}

fn split_indent(raw: &str) -> (usize, &str) {
    let mut indent = 0usize;
    let mut byte_idx = 0usize;
    for ch in raw.chars() {
        let width = match ch {
            ' ' | '\u{00a0}' => 1,
            '\t' | '\u{3000}' => 2,
            _ => 0,
        };
        if width == 0 {
            break;
        }
        indent += width;
        byte_idx += ch.len_utf8();
    }
    (indent, raw[byte_idx..].trim_end())
}

fn match_named_key(text: &str) -> Option<(&str, bool, &str)> {
    let mut chars = text.char_indices();
    let (_, first) = chars.next()?;
    if !first.is_ascii_alphabetic() {
        return None;
    }
    let mut end = first.len_utf8();
    for (idx, ch) in chars {
        if ch.is_ascii_alphanumeric() || ch == '-' {
            end = idx + ch.len_utf8();
        } else {
            break;
        }
    }
    let key = &text[..end];
    let after_key = text[end..].trim_start();
    let after_colon = after_key
        .strip_prefix(':')
        .or_else(|| after_key.strip_prefix('：'))?;
    let rest = after_colon.trim_start();
    let spaced = rest.len() < after_colon.len() || rest.is_empty();
    Some((key, spaced, rest))
}

fn match_free_key(text: &str) -> Option<(&str, &str)> {
    let bytes = text.as_bytes();
    let &first = bytes.first()?;
    if first == b'\'' || first == b'"' {
        let mut i = 1usize;
        while i < bytes.len() && bytes.get(i) != Some(&first) {
            i += 1;
        }
        if bytes.get(i) != Some(&first) {
            return None;
        }
        let end = i + 1;
        let after_key = text[end..].trim_start();
        let after_colon = after_key.strip_prefix(':')?;
        if after_colon.is_empty() {
            return Some((&text[..end], ""));
        }
        if after_colon.starts_with(char::is_whitespace) {
            return Some((&text[..end], after_colon.trim_start()));
        }
        return None;
    }
    if matches!(first, b'#' | b'{' | b'[' | b'-') || first.is_ascii_whitespace() {
        return None;
    }
    for (idx, ch) in text.char_indices() {
        if ch == '#' {
            return None;
        }
        if ch == ':' {
            let key = text[..idx].trim_end();
            if key.is_empty() {
                return None;
            }
            let after_colon = &text[idx + 1..];
            if after_colon.is_empty() {
                return Some((key, ""));
            }
            if after_colon.starts_with(char::is_whitespace) {
                return Some((key, after_colon.trim_start()));
            }
        }
    }
    None
}

fn is_node_start(text: &str) -> bool {
    text.as_bytes()
        .first()
        .is_some_and(|b| matches!(b, b'[' | b'{' | b'|' | b'>'))
}

fn item_of(text: &str, loose: bool) -> Option<&str> {
    let rest = text.strip_prefix('-')?;
    let trimmed = rest.trim_start();
    if rest.is_empty() || trimmed.len() < rest.len() {
        return Some(trimmed);
    }
    if loose && !rest.starts_with('-') {
        Some(rest)
    } else {
        None
    }
}

fn strip_comment(text: &str) -> &str {
    let from = if let Some(&q @ (b'\'' | b'"')) = text.as_bytes().first() {
        text[1..].find(q as char).map_or(0, |rel| rel + 1)
    } else {
        0
    };
    if text.starts_with('#') {
        return "";
    }
    text[from..]
        .find(" #")
        .map_or(text, |rel| text[..from + rel].trim_end())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn relaxes_section_header_and_inline_list() {
        let mut nameserver_fields = BTreeMap::new();
        nameserver_fields.insert(
            "nameserver".to_string(),
            SchemaNode {
                kind: SchemaKind::List,
                fields: BTreeMap::new(),
                entry: Some(Box::new(SchemaNode {
                    kind: SchemaKind::Scalar,
                    fields: BTreeMap::new(),
                    entry: None,
                })),
            },
        );
        let schema = EditorSchemaSpec {
            root: SchemaNode {
                kind: SchemaKind::Map,
                fields: nameserver_fields,
                entry: None,
            },
            section: Some("dns".to_string()),
        };
        let out = relax_yaml("dns:\nnameserver: 1.1.1.1，8.8.8.8\n", &schema).unwrap();
        assert_eq!(out, "nameserver:\n  - 1.1.1.1\n  - 8.8.8.8\n");
    }
}
