use crate::binary_proto::{
    parse_binary_header, BIN_KIND_CONN_DELTA, BIN_KIND_RESPONSE_JSON, BIN_KIND_TRAFFIC_PAIR,
};
use serde::{Deserialize, Serialize};

const RPC_ID_PREFIX: &[u8] = br#"{"id":"#;
const MAX_PEEKED_ID_LENGTH: usize = 64;

pub fn looks_like_rpc_response(frame: &[u8]) -> bool {
    if let Some(header) = parse_binary_header(frame) {
        return matches!(
            header.kind,
            BIN_KIND_RESPONSE_JSON | BIN_KIND_TRAFFIC_PAIR | BIN_KIND_CONN_DELTA
        );
    }
    frame.starts_with(RPC_ID_PREFIX)
}

pub fn peek_rpc_response_id(frame: &[u8]) -> Option<String> {
    if let Some(header) = parse_binary_header(frame) {
        return matches!(
            header.kind,
            BIN_KIND_RESPONSE_JSON | BIN_KIND_TRAFFIC_PAIR | BIN_KIND_CONN_DELTA
        )
        .then(|| header.req_id.to_string());
    }
    if !frame.starts_with(RPC_ID_PREFIX) || frame.get(RPC_ID_PREFIX.len()) != Some(&b'"') {
        return None;
    }
    let start = RPC_ID_PREFIX.len() + 1;
    let end_limit = frame.len().min(start + MAX_PEEKED_ID_LENGTH);
    for (i, &byte) in frame.iter().enumerate().take(end_limit).skip(start) {
        if byte == b'"' {
            return std::str::from_utf8(&frame[start..i])
                .ok()
                .map(str::to_string);
        }
        if byte == b'\\' || !(0x20..=0x7e).contains(&byte) {
            return None;
        }
    }
    None
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum EndpointSortOrder {
    #[default]
    CountDesc,
    CountAsc,
    RecentDesc,
    RecentAsc,
    NameAsc,
    NameDesc,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct EndpointLayoutMetrics {
    pub max_chars_per_line: i64,
    pub first_line_height: f64,
    pub line_advance: f64,
    pub bubble_vertical_chrome: f64,
    pub item_gap: f64,
    pub body_height: f64,
}

impl EndpointLayoutMetrics {
    pub fn matches_bucket(&self, other: &Self) -> bool {
        self.max_chars_per_line == other.max_chars_per_line
            && (self.first_line_height - other.first_line_height).abs() < 0.1
            && (self.line_advance - other.line_advance).abs() < 0.1
            && (self.bubble_vertical_chrome - other.bubble_vertical_chrome).abs() < 0.1
            && (self.item_gap - other.item_gap).abs() < 0.1
            && (self.body_height - other.body_height).abs() < 0.5
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ProcessEndpointItem {
    #[serde(default)]
    pub value: String,
    #[serde(default)]
    pub count: i64,
    #[serde(default)]
    pub last_seen_millis: i64,
    #[serde(default)]
    pub lines: Vec<String>,
    #[serde(default)]
    pub suffix_on_new_line: bool,
}

#[derive(Debug, Clone, PartialEq, Eq, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ProcessTrafficItem {
    #[serde(default)]
    pub key: String,
    #[serde(default)]
    pub direct_up: i64,
    #[serde(default)]
    pub direct_down: i64,
    #[serde(default)]
    pub proxy_up: i64,
    #[serde(default)]
    pub proxy_down: i64,
}

impl ProcessTrafficItem {
    pub fn has_direct(&self) -> bool {
        self.direct_up > 0 || self.direct_down > 0
    }

    pub fn has_proxy(&self) -> bool {
        self.proxy_up > 0 || self.proxy_down > 0
    }

    pub fn total(&self) -> i64 {
        self.direct_up + self.direct_down + self.proxy_up + self.proxy_down
    }

    pub fn add(&self, other: &Self) -> Self {
        Self {
            key: if self.key.is_empty() {
                other.key.clone()
            } else {
                self.key.clone()
            },
            direct_up: self.direct_up + other.direct_up,
            direct_down: self.direct_down + other.direct_down,
            proxy_up: self.proxy_up + other.proxy_up,
            proxy_down: self.proxy_down + other.proxy_down,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ProcessTrafficSnapshot {
    #[serde(default)]
    pub rev: i64,
    #[serde(default)]
    pub unchanged: bool,
    #[serde(default)]
    pub reset_days: i64,
    #[serde(default)]
    pub cycle_start_millis: i64,
    #[serde(default)]
    pub items: Vec<ProcessTrafficItem>,
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::binary_proto::{BIN_FRAME_MAGIC, BIN_FRAME_VERSION};

    #[test]
    fn peeks_json_and_binary_rpc_ids() {
        assert!(looks_like_rpc_response(br#"{"id":"abc-12","result":{}}"#));
        assert_eq!(
            peek_rpc_response_id(br#"{"id":"abc-12","result":{}}"#).as_deref(),
            Some("abc-12")
        );
        assert_eq!(peek_rpc_response_id(br#"{"id":"a\nb"}"#), None);

        let mut bin = vec![
            BIN_FRAME_MAGIC,
            BIN_FRAME_VERSION,
            BIN_KIND_RESPONSE_JSON,
            0,
        ];
        bin.extend_from_slice(&99u32.to_le_bytes());
        assert!(looks_like_rpc_response(&bin));
        assert_eq!(peek_rpc_response_id(&bin).as_deref(), Some("99"));
    }
}
