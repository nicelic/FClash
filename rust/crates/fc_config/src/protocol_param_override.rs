use crate::common::PROXY_CHAIN_DERIVED_PREFIX;
use serde::{Deserialize, Serialize};
use serde_json::{Map, Value};
use std::collections::HashMap;

const BYTES_PER_MIB: u128 = 1_048_576;
const MAX_RATE_MB_PER_SEC: u64 = 100_000;
const MAX_WINDOW_MB: u64 = 4_096;
const MAX_STREAMS: u64 = 1_000_000;
const MAX_CWND: u64 = 1_000_000;
const MAX_KEEP_ALIVE_MILLIS: u64 = 86_400_000;

pub const UDP_OVERRIDE_PROTOCOLS: &[&str] = &[
    "ss",
    "ssr",
    "socks5",
    "vmess",
    "vless",
    "trojan",
    "snell",
    "anytls",
    "mieru",
    "naive",
    "trusttunnel",
    "gost-relay",
    "wireguard",
    "masque",
    "tailscale",
    "zerotier",
    "easytier",
];

pub const UDP_OVER_TCP_OVERRIDE_PROTOCOLS: &[&str] = &["ss", "naive"];

pub const SMUX_OVERRIDE_EXCLUDED_PROTOCOLS: &[&str] = &["direct", "dns", "reject", "rematch"];

pub const SMUX_PROTOCOL_OPTIONS: &[&str] = &["smux", "yamux", "h2mux"];

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum ProtocolParamType {
    Hysteria,
    Hysteria2,
    Shadowquic,
}

impl ProtocolParamType {
    pub fn yaml_value(self) -> &'static str {
        match self {
            Self::Hysteria => "hysteria",
            Self::Hysteria2 => "hysteria2",
            Self::Shadowquic => "shadowquic",
        }
    }

    pub fn from_yaml(raw: &str) -> Option<Self> {
        match raw.trim().to_ascii_lowercase().as_str() {
            "hysteria" => Some(Self::Hysteria),
            "hysteria2" => Some(Self::Hysteria2),
            "shadowquic" => Some(Self::Shadowquic),
            _ => None,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum ProtocolParamValueKind {
    RateMbPerSec,
    WindowMb,
    PositiveInt,
    NonNegativeInt,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum ProtocolParamInputError {
    InvalidNumber,
    IntegerOnly,
    NegativeNotAllowed,
    OutOfRange,
    InitialExceedsMax,
    TooSmallRoundedToZero,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct ProtocolParamFieldSpec {
    pub key: &'static str,
    pub kind: ProtocolParamValueKind,
    pub max_value: u64,
    pub default_hint: Option<u64>,
    pub is_half_width: bool,
}

pub const HYSTERIA_FIELDS: &[ProtocolParamFieldSpec] = &[
    ProtocolParamFieldSpec {
        key: "up",
        kind: ProtocolParamValueKind::RateMbPerSec,
        max_value: MAX_RATE_MB_PER_SEC,
        default_hint: None,
        is_half_width: true,
    },
    ProtocolParamFieldSpec {
        key: "down",
        kind: ProtocolParamValueKind::RateMbPerSec,
        max_value: MAX_RATE_MB_PER_SEC,
        default_hint: None,
        is_half_width: true,
    },
    ProtocolParamFieldSpec {
        key: "recv-window-conn",
        kind: ProtocolParamValueKind::WindowMb,
        max_value: MAX_WINDOW_MB,
        default_hint: None,
        is_half_width: false,
    },
    ProtocolParamFieldSpec {
        key: "recv-window",
        kind: ProtocolParamValueKind::WindowMb,
        max_value: MAX_WINDOW_MB,
        default_hint: None,
        is_half_width: false,
    },
];

pub const HYSTERIA2_FIELDS: &[ProtocolParamFieldSpec] = &[
    ProtocolParamFieldSpec {
        key: "up",
        kind: ProtocolParamValueKind::RateMbPerSec,
        max_value: MAX_RATE_MB_PER_SEC,
        default_hint: None,
        is_half_width: true,
    },
    ProtocolParamFieldSpec {
        key: "down",
        kind: ProtocolParamValueKind::RateMbPerSec,
        max_value: MAX_RATE_MB_PER_SEC,
        default_hint: None,
        is_half_width: true,
    },
    ProtocolParamFieldSpec {
        key: "initial-stream-receive-window",
        kind: ProtocolParamValueKind::WindowMb,
        max_value: MAX_WINDOW_MB,
        default_hint: None,
        is_half_width: false,
    },
    ProtocolParamFieldSpec {
        key: "max-stream-receive-window",
        kind: ProtocolParamValueKind::WindowMb,
        max_value: MAX_WINDOW_MB,
        default_hint: None,
        is_half_width: false,
    },
    ProtocolParamFieldSpec {
        key: "initial-connection-receive-window",
        kind: ProtocolParamValueKind::WindowMb,
        max_value: MAX_WINDOW_MB,
        default_hint: None,
        is_half_width: false,
    },
    ProtocolParamFieldSpec {
        key: "max-connection-receive-window",
        kind: ProtocolParamValueKind::WindowMb,
        max_value: MAX_WINDOW_MB,
        default_hint: None,
        is_half_width: false,
    },
];

pub const SHADOWQUIC_FIELDS: &[ProtocolParamFieldSpec] = &[
    ProtocolParamFieldSpec {
        key: "up",
        kind: ProtocolParamValueKind::RateMbPerSec,
        max_value: MAX_RATE_MB_PER_SEC,
        default_hint: None,
        is_half_width: true,
    },
    ProtocolParamFieldSpec {
        key: "down",
        kind: ProtocolParamValueKind::RateMbPerSec,
        max_value: MAX_RATE_MB_PER_SEC,
        default_hint: None,
        is_half_width: true,
    },
    ProtocolParamFieldSpec {
        key: "max-open-streams",
        kind: ProtocolParamValueKind::PositiveInt,
        max_value: MAX_STREAMS,
        default_hint: Some(1024),
        is_half_width: false,
    },
    ProtocolParamFieldSpec {
        key: "recv-window-conn",
        kind: ProtocolParamValueKind::WindowMb,
        max_value: MAX_WINDOW_MB,
        default_hint: Some(0),
        is_half_width: false,
    },
    ProtocolParamFieldSpec {
        key: "recv-window",
        kind: ProtocolParamValueKind::WindowMb,
        max_value: MAX_WINDOW_MB,
        default_hint: Some(0),
        is_half_width: false,
    },
    ProtocolParamFieldSpec {
        key: "cwnd",
        kind: ProtocolParamValueKind::PositiveInt,
        max_value: MAX_CWND,
        default_hint: Some(32),
        is_half_width: false,
    },
    ProtocolParamFieldSpec {
        key: "keep-alive-interval",
        kind: ProtocolParamValueKind::NonNegativeInt,
        max_value: MAX_KEEP_ALIVE_MILLIS,
        default_hint: Some(10_000),
        is_half_width: false,
    },
];

pub fn fields_for_protocol(protocol: ProtocolParamType) -> &'static [ProtocolParamFieldSpec] {
    match protocol {
        ProtocolParamType::Hysteria => HYSTERIA_FIELDS,
        ProtocolParamType::Hysteria2 => HYSTERIA2_FIELDS,
        ProtocolParamType::Shadowquic => SHADOWQUIC_FIELDS,
    }
}

fn default_true() -> bool {
    true
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ProtocolParamOverride {
    pub id: i64,
    pub profile_id: i64,
    pub protocol: ProtocolParamType,
    #[serde(default)]
    pub values: HashMap<String, String>,
    #[serde(default = "default_true")]
    pub fast_open: bool,
    #[serde(default = "default_true")]
    pub zero_rtt: bool,
    #[serde(default)]
    pub disable_mtu_discovery: bool,
    #[serde(default)]
    pub order: Option<i64>,
}

#[derive(Debug, Clone, PartialEq, Eq, Default, Serialize, Deserialize)]
pub struct SmuxOverride {
    #[serde(default)]
    pub enabled: bool,
    #[serde(default)]
    pub protocol: Option<String>,
    #[serde(rename = "max-connections", default)]
    pub max_connections: Option<i64>,
    #[serde(rename = "min-streams", default)]
    pub min_streams: Option<i64>,
    #[serde(rename = "max-streams", default)]
    pub max_streams: Option<i64>,
    #[serde(default)]
    pub statistic: bool,
    #[serde(rename = "only-tcp", default)]
    pub only_tcp: bool,
}

#[derive(Debug, Clone, PartialEq, Eq, Default, Serialize, Deserialize)]
pub struct OutboundOverride {
    #[serde(default)]
    pub udp: Option<bool>,
    #[serde(rename = "udp-over-tcp", default)]
    pub udp_over_tcp: Option<bool>,
    #[serde(default)]
    pub smux: SmuxOverride,
}

impl OutboundOverride {
    pub fn is_active(&self) -> bool {
        self.udp.is_some() || self.udp_over_tcp.is_some() || self.smux.enabled
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ProtocolParamParseResult {
    pub normalized_input: Option<String>,
    pub yaml_value: Option<String>,
    pub numeric_value: Option<u128>,
    pub error: Option<ProtocolParamInputError>,
}

impl ProtocolParamParseResult {
    pub fn is_valid(&self) -> bool {
        self.error.is_none()
    }

    fn err(error: ProtocolParamInputError) -> Self {
        Self {
            error: Some(error),
            ..Self::default()
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ProtocolValidationResult {
    pub normalized_values: HashMap<String, String>,
    pub field_errors: HashMap<String, ProtocolParamInputError>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct NodeOverrideApplyResult {
    pub config: Value,
    pub matched: usize,
    pub modified: usize,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct OutboundOverrideTargetCounts {
    pub udp: usize,
    pub udp_over_tcp: usize,
    pub smux: usize,
}

pub fn normalize_protocol_yaml_key(raw: &str) -> String {
    raw.trim().to_ascii_lowercase().replace('_', "-")
}

fn format_tenths(tenths: u128) -> String {
    let whole = tenths / 10;
    let frac = tenths % 10;
    if frac == 0 {
        whole.to_string()
    } else {
        format!("{whole}.{frac}")
    }
}

fn is_valid_decimal(s: &str) -> bool {
    let (whole, frac) = match s.split_once('.') {
        Some((w, f)) => {
            if f.is_empty() || f.contains('.') {
                return false;
            }
            (w, f)
        }
        None => (s, "0"),
    };
    !whole.is_empty()
        && whole.bytes().all(|b| b.is_ascii_digit())
        && frac.bytes().all(|b| b.is_ascii_digit())
}

fn is_valid_integer(s: &str) -> bool {
    !s.is_empty() && s.bytes().all(|b| b.is_ascii_digit())
}

fn is_all_zero_decimal(trimmed: &str) -> bool {
    trimmed.bytes().all(|b| b == b'0' || b == b'.')
}

/// Returns Ok(None) for invalid decimal syntax, Ok(Some(tenths)) on success,
/// Err(()) when the valid decimal overflows u128 (always out of range).
fn parse_rounded_tenths(trimmed: &str) -> Result<Option<u128>, ()> {
    if !is_valid_decimal(trimmed) {
        return Ok(None);
    }
    let (whole_s, frac_s) = match trimmed.split_once('.') {
        Some((w, f)) => (w, f),
        None => (trimmed, ""),
    };
    let whole = whole_s.parse::<u128>().map_err(|_| ())?;
    let mut frac_bytes = frac_s.bytes();
    let first = u128::from(frac_bytes.next().map_or(0, |b| b - b'0'));
    let second = frac_bytes.next().map_or(0, |b| b - b'0');
    let round_up = u128::from(second >= 5);
    let tenths = whole
        .checked_mul(10)
        .and_then(|v| v.checked_add(first))
        .and_then(|v| v.checked_add(round_up))
        .ok_or(())?;
    Ok(Some(tenths))
}

fn parse_rate_mb_per_sec(spec: &ProtocolParamFieldSpec, trimmed: &str) -> ProtocolParamParseResult {
    let tenths = match parse_rounded_tenths(trimmed) {
        Ok(Some(v)) => v,
        Ok(None) => return ProtocolParamParseResult::err(ProtocolParamInputError::InvalidNumber),
        Err(()) => {
            return if is_all_zero_decimal(trimmed) {
                ProtocolParamParseResult::default()
            } else {
                ProtocolParamParseResult::err(ProtocolParamInputError::OutOfRange)
            };
        }
    };
    if is_all_zero_decimal(trimmed) {
        return ProtocolParamParseResult::default();
    }
    if tenths == 0 {
        return ProtocolParamParseResult::err(ProtocolParamInputError::TooSmallRoundedToZero);
    }
    if tenths > u128::from(spec.max_value) * 10 {
        return ProtocolParamParseResult::err(ProtocolParamInputError::OutOfRange);
    }
    let mbps = (tenths * 8 + 5) / 10;
    ProtocolParamParseResult {
        normalized_input: Some(format_tenths(tenths)),
        yaml_value: Some(format!("{mbps} Mbps")),
        numeric_value: Some(mbps),
        error: None,
    }
}

fn parse_window_mb(spec: &ProtocolParamFieldSpec, trimmed: &str) -> ProtocolParamParseResult {
    let tenths = match parse_rounded_tenths(trimmed) {
        Ok(Some(v)) => v,
        Ok(None) => return ProtocolParamParseResult::err(ProtocolParamInputError::InvalidNumber),
        Err(()) => {
            return if is_all_zero_decimal(trimmed) {
                ProtocolParamParseResult::default()
            } else {
                ProtocolParamParseResult::err(ProtocolParamInputError::OutOfRange)
            };
        }
    };
    if is_all_zero_decimal(trimmed) {
        return ProtocolParamParseResult::default();
    }
    if tenths == 0 {
        return ProtocolParamParseResult::err(ProtocolParamInputError::TooSmallRoundedToZero);
    }
    if tenths > u128::from(spec.max_value) * 10 {
        return ProtocolParamParseResult::err(ProtocolParamInputError::OutOfRange);
    }
    let bytes = (tenths * BYTES_PER_MIB + 5) / 10;
    ProtocolParamParseResult {
        normalized_input: Some(format_tenths(tenths)),
        yaml_value: Some(bytes.to_string()),
        numeric_value: Some(bytes),
        error: None,
    }
}

fn parse_integer(spec: &ProtocolParamFieldSpec, trimmed: &str) -> ProtocolParamParseResult {
    if !is_valid_integer(trimmed) {
        let error = if is_valid_decimal(trimmed) {
            ProtocolParamInputError::IntegerOnly
        } else {
            ProtocolParamInputError::InvalidNumber
        };
        return ProtocolParamParseResult::err(error);
    }
    let value = match trimmed.parse::<u128>() {
        Ok(v) => v,
        Err(_) => return ProtocolParamParseResult::err(ProtocolParamInputError::OutOfRange),
    };
    if value == 0 {
        return ProtocolParamParseResult::default();
    }
    if value > u128::from(spec.max_value) {
        return ProtocolParamParseResult::err(ProtocolParamInputError::OutOfRange);
    }
    ProtocolParamParseResult {
        normalized_input: Some(value.to_string()),
        yaml_value: Some(value.to_string()),
        numeric_value: Some(value),
        error: None,
    }
}

pub fn parse_protocol_param_field(
    spec: &ProtocolParamFieldSpec,
    raw: &str,
) -> ProtocolParamParseResult {
    let trimmed = raw.trim();
    if trimmed.is_empty() {
        return ProtocolParamParseResult::default();
    }
    if trimmed.starts_with('-') {
        return ProtocolParamParseResult::err(ProtocolParamInputError::NegativeNotAllowed);
    }
    match spec.kind {
        ProtocolParamValueKind::RateMbPerSec => parse_rate_mb_per_sec(spec, trimmed),
        ProtocolParamValueKind::WindowMb => parse_window_mb(spec, trimmed),
        ProtocolParamValueKind::PositiveInt | ProtocolParamValueKind::NonNegativeInt => {
            parse_integer(spec, trimmed)
        }
    }
}

fn validate_window_pair(
    errors: &mut HashMap<String, ProtocolParamInputError>,
    parsed: &HashMap<String, u128>,
    initial_key: &str,
    max_key: &str,
) {
    if errors.contains_key(initial_key) || errors.contains_key(max_key) {
        return;
    }
    if let (Some(&initial), Some(&max)) = (parsed.get(initial_key), parsed.get(max_key)) {
        if initial > max {
            errors.insert(
                initial_key.to_string(),
                ProtocolParamInputError::InitialExceedsMax,
            );
        }
    }
}

pub fn validate_protocol_param_inputs(
    protocol: ProtocolParamType,
    raw_inputs: &HashMap<String, String>,
) -> ProtocolValidationResult {
    let mut normalized = HashMap::new();
    let mut parsed_numeric = HashMap::new();
    let mut errors = HashMap::new();
    for spec in fields_for_protocol(protocol) {
        let raw = raw_inputs.get(spec.key).map_or("", String::as_str);
        let result = parse_protocol_param_field(spec, raw);
        if let Some(err) = result.error {
            errors.insert(spec.key.to_string(), err);
            continue;
        }
        if let Some(norm) = result.normalized_input {
            normalized.insert(spec.key.to_string(), norm);
        }
        if let Some(num) = result.numeric_value {
            parsed_numeric.insert(spec.key.to_string(), num);
        }
    }
    if protocol == ProtocolParamType::Hysteria2 {
        validate_window_pair(
            &mut errors,
            &parsed_numeric,
            "initial-stream-receive-window",
            "max-stream-receive-window",
        );
        validate_window_pair(
            &mut errors,
            &parsed_numeric,
            "initial-connection-receive-window",
            "max-connection-receive-window",
        );
    }
    ProtocolValidationResult {
        normalized_values: normalized,
        field_errors: errors,
    }
}

pub fn normalize_outbound_override(ov: &OutboundOverride) -> OutboundOverride {
    let protocol = ov
        .smux
        .protocol
        .as_deref()
        .map(|s| s.trim().to_ascii_lowercase())
        .filter(|s| SMUX_PROTOCOL_OPTIONS.contains(&s.as_str()));
    let positive = |v: Option<i64>| v.filter(|&x| x > 0);
    OutboundOverride {
        udp: ov.udp,
        udp_over_tcp: ov.udp_over_tcp,
        smux: SmuxOverride {
            enabled: ov.smux.enabled,
            protocol,
            max_connections: positive(ov.smux.max_connections),
            min_streams: positive(ov.smux.min_streams),
            max_streams: positive(ov.smux.max_streams),
            statistic: ov.smux.statistic,
            only_tcp: ov.smux.only_tcp,
        },
    }
}

pub fn build_smux_override_map(smux: &SmuxOverride) -> Option<Map<String, Value>> {
    if !smux.enabled {
        return None;
    }
    let mut map = Map::new();
    map.insert("enabled".to_string(), Value::Bool(true));
    if let Some(proto) = smux
        .protocol
        .as_deref()
        .map(|s| s.trim().to_ascii_lowercase())
        .filter(|s| SMUX_PROTOCOL_OPTIONS.contains(&s.as_str()))
    {
        map.insert("protocol".to_string(), Value::String(proto));
    }
    if let Some(v) = smux.max_connections.filter(|&x| x > 0) {
        map.insert("max-connections".to_string(), Value::from(v));
    }
    if let Some(v) = smux.min_streams.filter(|&x| x > 0) {
        map.insert("min-streams".to_string(), Value::from(v));
    }
    if let Some(v) = smux.max_streams.filter(|&x| x > 0) {
        map.insert("max-streams".to_string(), Value::from(v));
    }
    map.insert("statistic".to_string(), Value::Bool(smux.statistic));
    map.insert("only-tcp".to_string(), Value::Bool(smux.only_tcp));
    Some(map)
}

pub fn build_protocol_yaml_entries(rule: &ProtocolParamOverride) -> HashMap<String, String> {
    let mut entries = HashMap::new();
    for spec in fields_for_protocol(rule.protocol) {
        let Some(raw) = rule.values.get(spec.key).filter(|s| !s.trim().is_empty()) else {
            continue;
        };
        let parsed = parse_protocol_param_field(spec, raw);
        if parsed.is_valid() {
            if let Some(val) = parsed.yaml_value {
                entries.insert(spec.key.to_string(), val);
            }
        }
    }
    match rule.protocol {
        ProtocolParamType::Hysteria => {
            entries.insert(
                "fast-open".to_string(),
                if rule.fast_open { "true" } else { "false" }.to_string(),
            );
        }
        ProtocolParamType::Hysteria2 => {}
        ProtocolParamType::Shadowquic => {
            entries.insert(
                "zero-rtt".to_string(),
                if rule.zero_rtt { "true" } else { "false" }.to_string(),
            );
            entries.insert(
                "disable-mtu-discovery".to_string(),
                if rule.disable_mtu_discovery {
                    "true"
                } else {
                    "false"
                }
                .to_string(),
            );
        }
    }
    entries
}

fn build_protocol_typed_entries(rule: &ProtocolParamOverride) -> Map<String, Value> {
    let mut entries = Map::new();
    for spec in fields_for_protocol(rule.protocol) {
        let Some(raw) = rule.values.get(spec.key).filter(|s| !s.trim().is_empty()) else {
            continue;
        };
        let parsed = parse_protocol_param_field(spec, raw);
        if !parsed.is_valid() {
            continue;
        }
        let Some(yaml_val) = parsed.yaml_value else {
            continue;
        };
        let val = if spec.kind == ProtocolParamValueKind::RateMbPerSec {
            Value::String(yaml_val)
        } else {
            match parsed.numeric_value.and_then(|n| u64::try_from(n).ok()) {
                Some(n) => Value::from(n),
                None => continue,
            }
        };
        entries.insert(spec.key.to_string(), val);
    }
    match rule.protocol {
        ProtocolParamType::Hysteria => {
            entries.insert("fast-open".to_string(), Value::Bool(rule.fast_open));
        }
        ProtocolParamType::Hysteria2 => {}
        ProtocolParamType::Shadowquic => {
            entries.insert("zero-rtt".to_string(), Value::Bool(rule.zero_rtt));
            entries.insert(
                "disable-mtu-discovery".to_string(),
                Value::Bool(rule.disable_mtu_discovery),
            );
        }
    }
    entries
}

fn build_hysteria_speed_mbps(rule: &ProtocolParamOverride) -> HashMap<&'static str, u64> {
    let mut out = HashMap::new();
    let specs = fields_for_protocol(rule.protocol);
    for key in ["up", "down"] {
        let Some(spec) = specs.iter().find(|s| s.key == key) else {
            continue;
        };
        let Some(raw) = rule.values.get(key).filter(|s| !s.trim().is_empty()) else {
            continue;
        };
        let parsed = parse_protocol_param_field(spec, raw);
        if parsed.is_valid() {
            if let Some(v) = parsed.numeric_value.and_then(|n| u64::try_from(n).ok()) {
                out.insert(key, v);
            }
        }
    }
    out
}

pub fn count_active_protocol_param_items(rule: &ProtocolParamOverride) -> usize {
    let count = fields_for_protocol(rule.protocol)
        .iter()
        .filter(|spec| {
            rule.values
                .get(spec.key)
                .filter(|s| !s.trim().is_empty())
                .is_some_and(|raw| parse_protocol_param_field(spec, raw).yaml_value.is_some())
        })
        .count();
    match rule.protocol {
        ProtocolParamType::Hysteria => count + 1,
        ProtocolParamType::Hysteria2 => count,
        ProtocolParamType::Shadowquic => count + 2,
    }
}

fn encode_override_expr_literal(value: &Value) -> String {
    match value {
        Value::String(_) => serde_json::to_string(value).unwrap_or_else(|_| "\"\"".to_string()),
        Value::Bool(b) => if *b { "true" } else { "false" }.to_string(),
        other => other.to_string(),
    }
}

pub fn build_protocol_override_exprs(overrides: &[ProtocolParamOverride]) -> Vec<String> {
    let mut exprs = Vec::new();
    for rule in overrides {
        let typed = build_protocol_typed_entries(rule);
        if typed.is_empty() {
            continue;
        }
        let proto = rule.protocol.yaml_value();
        let m = format!("((.type // \"\") | tostring | downcase) == \"{proto}\"");
        for (key, value) in &typed {
            let literal = encode_override_expr_literal(value);
            let snake = key.replace('-', "_");
            if snake != *key {
                exprs.push(format!(
                    "(select({m} and has(\"{snake}\")) | .[\"{snake}\"]) = {literal}"
                ));
            }
            exprs.push(format!("(select({m}) | .[\"{key}\"]) = {literal}"));
        }
        if rule.protocol == ProtocolParamType::Hysteria {
            let speeds = build_hysteria_speed_mbps(rule);
            for key in ["up", "down"] {
                if let Some(&mbps) = speeds.get(key) {
                    let speed_key = format!("{key}-speed");
                    let speed_snake = format!("{key}_speed");
                    exprs.push(format!(
                        "(select({m} and has(\"{speed_snake}\")) | .[\"{speed_snake}\"]) = {mbps}"
                    ));
                    exprs.push(format!("(select({m}) | .[\"{speed_key}\"]) = {mbps}"));
                }
            }
        }
    }
    exprs
}

pub fn build_outbound_override_exprs(outbound: &OutboundOverride) -> Vec<String> {
    let normalized = normalize_outbound_override(outbound);
    let mut exprs = Vec::new();
    let type_expr = "((.type // \"\") | tostring | downcase)";

    if let Some(udp) = normalized.udp {
        let m = UDP_OVERRIDE_PROTOCOLS
            .iter()
            .map(|p| format!("{type_expr} == \"{p}\""))
            .collect::<Vec<_>>()
            .join(" or ");
        exprs.push(format!("(select({m}) | .[\"udp\"]) = {udp}"));
    }

    if let Some(uot) = normalized.udp_over_tcp {
        let m = UDP_OVER_TCP_OVERRIDE_PROTOCOLS
            .iter()
            .map(|p| format!("{type_expr} == \"{p}\""))
            .collect::<Vec<_>>()
            .join(" or ");
        exprs.push(format!(
            "(select(({m}) and has(\"udp_over_tcp\")) | .[\"udp_over_tcp\"]) = {uot}"
        ));
        exprs.push(format!("(select({m}) | .[\"udp-over-tcp\"]) = {uot}"));
    }

    if let Some(smux_map) = build_smux_override_map(&normalized.smux) {
        let exclusions = SMUX_OVERRIDE_EXCLUDED_PROTOCOLS
            .iter()
            .map(|p| format!("{type_expr} != \"{p}\""))
            .collect::<Vec<_>>()
            .join(" and ");
        let m = format!("{type_expr} != \"\" and {exclusions}");
        for (key, value) in &smux_map {
            let literal = encode_override_expr_literal(value);
            let snake = key.replace('-', "_");
            if snake != *key {
                exprs.push(format!(
                    "(select(({m}) and ((.smux // {{}}) | has(\"{snake}\"))) | .smux.{snake}) = {literal}"
                ));
            }
            exprs.push(format!("(select({m}) | .smux.{key}) = {literal}"));
        }
    }

    exprs
}

pub fn build_all_node_override_exprs(
    protocol_overrides: &[ProtocolParamOverride],
    outbound_override: &OutboundOverride,
) -> Vec<String> {
    let mut exprs = build_protocol_override_exprs(protocol_overrides);
    exprs.extend(build_outbound_override_exprs(outbound_override));
    exprs
}

pub fn find_protocol_map_key_normalized<'a>(
    map: &'a Map<String, Value>,
    canonical: &str,
) -> Option<&'a str> {
    map.keys()
        .find(|key| normalize_protocol_yaml_key(key) == canonical)
        .map(String::as_str)
}

pub fn has_non_inline_proxy_providers(raw_config: &Value) -> bool {
    let Some(root) = raw_config.as_object() else {
        return false;
    };
    let Some(providers) = find_protocol_map_key_normalized(root, "proxy-providers")
        .and_then(|k| root.get(k))
        .and_then(Value::as_object)
    else {
        return false;
    };
    providers.values().any(|value| {
        let Some(obj) = value.as_object() else {
            return false;
        };
        let ty = find_protocol_map_key_normalized(obj, "type")
            .and_then(|k| obj.get(k))
            .map(value_as_string)
            .map(|s| s.trim().to_ascii_lowercase())
            .unwrap_or_default();
        ty != "inline"
    })
}

fn value_as_string(v: &Value) -> String {
    match v {
        Value::String(s) => s.clone(),
        Value::Bool(b) => b.to_string(),
        Value::Number(n) => n.to_string(),
        Value::Null => String::new(),
        other => other.to_string(),
    }
}

pub fn apply_node_overrides_to_providers_map(
    raw_providers: &Map<String, Value>,
    protocol_overrides: &[ProtocolParamOverride],
    outbound_override: &OutboundOverride,
) -> Map<String, Value> {
    if raw_providers.is_empty() {
        return raw_providers.clone();
    }
    let exprs = build_all_node_override_exprs(protocol_overrides, outbound_override);
    if exprs.is_empty() {
        return raw_providers.clone();
    }
    let mut next_providers = Map::with_capacity(raw_providers.len());
    for (name, value) in raw_providers {
        let Some(provider_obj) = value.as_object() else {
            next_providers.insert(name.clone(), value.clone());
            continue;
        };
        let mut next_provider = provider_obj.clone();
        let override_key =
            find_protocol_map_key_normalized(&next_provider, "override").map(str::to_string);
        let mut next_override = override_key
            .as_deref()
            .and_then(|k| next_provider.get(k))
            .and_then(Value::as_object)
            .cloned()
            .unwrap_or_default();
        let expr_key =
            find_protocol_map_key_normalized(&next_override, "override-expr").map(str::to_string);
        let mut merged = Vec::new();
        if let Some(existing) = expr_key.as_deref().and_then(|k| next_override.get(k)) {
            match existing {
                Value::Array(arr) => {
                    for item in arr {
                        if !item.is_null() {
                            merged.push(Value::String(value_as_string(item)));
                        }
                    }
                }
                Value::String(s) if !s.trim().is_empty() => {
                    merged.push(Value::String(s.clone()));
                }
                _ => {}
            }
        }
        merged.extend(exprs.iter().cloned().map(Value::String));
        if let Some(k) = expr_key.as_deref() {
            if k != "override-expr" {
                next_override.remove(k);
            }
        }
        next_override.insert("override-expr".to_string(), Value::Array(merged));
        if let Some(k) = override_key.as_deref() {
            if k != "override" {
                next_provider.remove(k);
            }
        }
        next_provider.insert("override".to_string(), Value::Object(next_override));
        next_providers.insert(name.clone(), Value::Object(next_provider));
    }
    next_providers
}

fn shallow_merge_map(
    existing: &Map<String, Value>,
    desired: &Map<String, Value>,
) -> (Map<String, Value>, bool) {
    let mut next = existing.clone();
    let mut changed = false;
    for (key, value) in desired {
        let matching: Vec<String> = next
            .keys()
            .filter(|k| normalize_protocol_yaml_key(k) == *key)
            .cloned()
            .collect();
        if matching.is_empty() {
            next.insert(key.clone(), value.clone());
            changed = true;
            continue;
        }
        for existing_key in matching {
            if next.get(&existing_key) != Some(value) {
                next.insert(existing_key, value.clone());
                changed = true;
            }
        }
    }
    (next, changed)
}

fn apply_desired_to_map(
    source: &Map<String, Value>,
    scalars: &Map<String, Value>,
    smux: Option<&Map<String, Value>>,
) -> (Map<String, Value>, bool) {
    let (mut next, mut changed) = shallow_merge_map(source, scalars);
    if let Some(smux_desired) = smux {
        let matching_smux: Vec<String> = next
            .keys()
            .filter(|k| normalize_protocol_yaml_key(k) == "smux")
            .cloned()
            .collect();
        if matching_smux.is_empty() {
            next.insert("smux".to_string(), Value::Object(smux_desired.clone()));
            changed = true;
        } else {
            for existing_key in matching_smux {
                let updated = match next.get(&existing_key).and_then(Value::as_object) {
                    Some(existing_obj) => {
                        let (merged, did_change) = shallow_merge_map(existing_obj, smux_desired);
                        if did_change {
                            Some(Value::Object(merged))
                        } else {
                            None
                        }
                    }
                    None => Some(Value::Object(smux_desired.clone())),
                };
                if let Some(val) = updated {
                    next.insert(existing_key, val);
                    changed = true;
                }
            }
        }
    }
    (next, changed)
}

fn apply_node_overrides_to_proxy_list(
    raw_proxies: &[Value],
    protocol_entries: &HashMap<String, Map<String, Value>>,
    hysteria_speeds: &HashMap<String, HashMap<&'static str, u64>>,
    outbound: &OutboundOverride,
    smux_map: Option<&Map<String, Value>>,
) -> (Vec<Value>, usize, usize) {
    let mut matched = 0usize;
    let mut modified = 0usize;
    let mut next_proxies = Vec::with_capacity(raw_proxies.len());
    for item in raw_proxies {
        let Some(obj) = item.as_object() else {
            next_proxies.push(item.clone());
            continue;
        };
        let is_derived = find_protocol_map_key_normalized(obj, "name")
            .and_then(|k| obj.get(k))
            .and_then(Value::as_str)
            .is_some_and(|n| n.trim().starts_with(PROXY_CHAIN_DERIVED_PREFIX));
        if is_derived {
            next_proxies.push(item.clone());
            continue;
        }
        let ty = find_protocol_map_key_normalized(obj, "type")
            .and_then(|k| obj.get(k))
            .map(value_as_string)
            .map(|s| s.trim().to_ascii_lowercase())
            .unwrap_or_default();
        if ty.is_empty() {
            next_proxies.push(item.clone());
            continue;
        }
        let mut scalar_desired = Map::new();
        if let Some(proto_entries) = protocol_entries.get(&ty) {
            for (k, v) in proto_entries {
                scalar_desired.insert(k.clone(), v.clone());
            }
            if ty == ProtocolParamType::Hysteria.yaml_value() {
                if let Some(speeds) = hysteria_speeds.get(&ty) {
                    if let Some(&up) = speeds.get("up") {
                        if find_protocol_map_key_normalized(obj, "up-speed").is_some() {
                            scalar_desired.insert("up-speed".to_string(), Value::from(up));
                        }
                    }
                    if let Some(&down) = speeds.get("down") {
                        if find_protocol_map_key_normalized(obj, "down-speed").is_some() {
                            scalar_desired.insert("down-speed".to_string(), Value::from(down));
                        }
                    }
                }
            }
        }
        if let Some(udp) = outbound.udp {
            if UDP_OVERRIDE_PROTOCOLS.contains(&ty.as_str()) {
                scalar_desired.insert("udp".to_string(), Value::Bool(udp));
            }
        }
        if let Some(uot) = outbound.udp_over_tcp {
            if UDP_OVER_TCP_OVERRIDE_PROTOCOLS.contains(&ty.as_str()) {
                scalar_desired.insert("udp-over-tcp".to_string(), Value::Bool(uot));
            }
        }
        let apply_smux =
            smux_map.is_some() && !SMUX_OVERRIDE_EXCLUDED_PROTOCOLS.contains(&ty.as_str());
        if scalar_desired.is_empty() && !apply_smux {
            next_proxies.push(item.clone());
            continue;
        }
        matched += 1;
        let (applied, did_change) = apply_desired_to_map(
            obj,
            &scalar_desired,
            if apply_smux { smux_map } else { None },
        );
        if did_change {
            modified += 1;
        }
        next_proxies.push(Value::Object(applied));
    }
    (next_proxies, matched, modified)
}

pub fn apply_node_overrides_to_config(
    raw_config: &Value,
    protocol_overrides: &[ProtocolParamOverride],
    outbound_override: &OutboundOverride,
) -> NodeOverrideApplyResult {
    let Some(root) = raw_config.as_object() else {
        return NodeOverrideApplyResult {
            config: raw_config.clone(),
            matched: 0,
            modified: 0,
        };
    };
    let normalized_outbound = normalize_outbound_override(outbound_override);
    let mut protocol_entries = HashMap::new();
    let mut hysteria_speeds = HashMap::new();
    for rule in protocol_overrides {
        let typed = build_protocol_typed_entries(rule);
        if typed.is_empty() {
            continue;
        }
        let key = rule.protocol.yaml_value().to_string();
        protocol_entries.insert(key.clone(), typed);
        if rule.protocol == ProtocolParamType::Hysteria {
            hysteria_speeds.insert(key, build_hysteria_speed_mbps(rule));
        }
    }
    let smux_map = build_smux_override_map(&normalized_outbound.smux);
    let has_any = !protocol_entries.is_empty() || normalized_outbound.is_active();
    if !has_any || root.is_empty() {
        return NodeOverrideApplyResult {
            config: raw_config.clone(),
            matched: 0,
            modified: 0,
        };
    }

    let mut next_root = root.clone();
    let mut matched = 0usize;
    let mut modified = 0usize;

    if let Some(proxies_key) =
        find_protocol_map_key_normalized(&next_root, "proxies").map(str::to_string)
    {
        if let Some(raw_proxies) = next_root.get(&proxies_key).and_then(Value::as_array) {
            let (next_list, m, mod_cnt) = apply_node_overrides_to_proxy_list(
                raw_proxies,
                &protocol_entries,
                &hysteria_speeds,
                &normalized_outbound,
                smux_map.as_ref(),
            );
            next_root.insert(proxies_key, Value::Array(next_list));
            matched += m;
            modified += mod_cnt;
        }
    }

    if let Some(providers_key) =
        find_protocol_map_key_normalized(&next_root, "proxy-providers").map(str::to_string)
    {
        if let Some(raw_providers) = next_root
            .get(&providers_key)
            .and_then(Value::as_object)
            .filter(|m| !m.is_empty())
        {
            let mut patched = Map::with_capacity(raw_providers.len());
            for (name, value) in raw_providers {
                let Some(provider_obj) = value.as_object() else {
                    patched.insert(name.clone(), value.clone());
                    continue;
                };
                let mut next_provider = provider_obj.clone();
                let ty = find_protocol_map_key_normalized(&next_provider, "type")
                    .and_then(|k| next_provider.get(k))
                    .map(value_as_string)
                    .map(|s| s.trim().to_ascii_lowercase())
                    .unwrap_or_default();
                if ty == "inline" {
                    if let Some(payload_key) =
                        find_protocol_map_key_normalized(&next_provider, "payload")
                            .map(str::to_string)
                    {
                        if let Some(payload) =
                            next_provider.get(&payload_key).and_then(Value::as_array)
                        {
                            let (next_list, m, mod_cnt) = apply_node_overrides_to_proxy_list(
                                payload,
                                &protocol_entries,
                                &hysteria_speeds,
                                &normalized_outbound,
                                smux_map.as_ref(),
                            );
                            next_provider.insert(payload_key, Value::Array(next_list));
                            matched += m;
                            modified += mod_cnt;
                        }
                    }
                }
                patched.insert(name.clone(), Value::Object(next_provider));
            }
            let final_providers = apply_node_overrides_to_providers_map(
                &patched,
                protocol_overrides,
                &normalized_outbound,
            );
            next_root.insert(providers_key, Value::Object(final_providers));
        }
    }

    NodeOverrideApplyResult {
        config: Value::Object(next_root),
        matched,
        modified,
    }
}

pub fn count_outbound_override_targets(raw_config: &Value) -> OutboundOverrideTargetCounts {
    let mut udp = 0usize;
    let mut udp_over_tcp = 0usize;
    let mut smux = 0usize;

    let mut scan = |list: &[Value]| {
        for entry in list {
            let Some(obj) = entry.as_object() else {
                continue;
            };
            let is_derived = find_protocol_map_key_normalized(obj, "name")
                .and_then(|k| obj.get(k))
                .and_then(Value::as_str)
                .is_some_and(|n| n.trim().starts_with(PROXY_CHAIN_DERIVED_PREFIX));
            if is_derived {
                continue;
            }
            let Some(ty) = find_protocol_map_key_normalized(obj, "type")
                .and_then(|k| obj.get(k))
                .and_then(Value::as_str)
                .map(|s| s.trim().to_ascii_lowercase())
                .filter(|s| !s.is_empty())
            else {
                continue;
            };
            if UDP_OVERRIDE_PROTOCOLS.contains(&ty.as_str()) {
                udp += 1;
            }
            if UDP_OVER_TCP_OVERRIDE_PROTOCOLS.contains(&ty.as_str()) {
                udp_over_tcp += 1;
            }
            if !SMUX_OVERRIDE_EXCLUDED_PROTOCOLS.contains(&ty.as_str()) {
                smux += 1;
            }
        }
    };

    if let Some(root) = raw_config.as_object() {
        if let Some(list) = find_protocol_map_key_normalized(root, "proxies")
            .and_then(|k| root.get(k))
            .and_then(Value::as_array)
        {
            scan(list);
        }
        if let Some(providers) = find_protocol_map_key_normalized(root, "proxy-providers")
            .and_then(|k| root.get(k))
            .and_then(Value::as_object)
        {
            for value in providers.values() {
                let Some(obj) = value.as_object() else {
                    continue;
                };
                let ty = find_protocol_map_key_normalized(obj, "type")
                    .and_then(|k| obj.get(k))
                    .map(value_as_string)
                    .map(|s| s.trim().to_ascii_lowercase())
                    .unwrap_or_default();
                if ty == "inline" {
                    if let Some(payload) = find_protocol_map_key_normalized(obj, "payload")
                        .and_then(|k| obj.get(k))
                        .and_then(Value::as_array)
                    {
                        scan(payload);
                    }
                }
            }
        }
    }

    OutboundOverrideTargetCounts {
        udp,
        udp_over_tcp,
        smux,
    }
}

pub fn count_proxies_by_protocol(raw_config: &Value) -> HashMap<ProtocolParamType, usize> {
    let mut counts = HashMap::from([
        (ProtocolParamType::Hysteria, 0usize),
        (ProtocolParamType::Hysteria2, 0usize),
        (ProtocolParamType::Shadowquic, 0usize),
    ]);
    let mut scan = |list: &[Value]| {
        for entry in list {
            let Some(obj) = entry.as_object() else {
                continue;
            };
            let is_derived = find_protocol_map_key_normalized(obj, "name")
                .and_then(|k| obj.get(k))
                .and_then(Value::as_str)
                .is_some_and(|n| n.trim().starts_with(PROXY_CHAIN_DERIVED_PREFIX));
            if is_derived {
                continue;
            }
            let Some(proto) = find_protocol_map_key_normalized(obj, "type")
                .and_then(|k| obj.get(k))
                .and_then(Value::as_str)
                .and_then(ProtocolParamType::from_yaml)
            else {
                continue;
            };
            *counts.entry(proto).or_insert(0) += 1;
        }
    };
    if let Some(root) = raw_config.as_object() {
        if let Some(list) = find_protocol_map_key_normalized(root, "proxies")
            .and_then(|k| root.get(k))
            .and_then(Value::as_array)
        {
            scan(list);
        }
        if let Some(providers) = find_protocol_map_key_normalized(root, "proxy-providers")
            .and_then(|k| root.get(k))
            .and_then(Value::as_object)
        {
            for value in providers.values() {
                let Some(obj) = value.as_object() else {
                    continue;
                };
                let ty = find_protocol_map_key_normalized(obj, "type")
                    .and_then(|k| obj.get(k))
                    .map(value_as_string)
                    .map(|s| s.trim().to_ascii_lowercase())
                    .unwrap_or_default();
                if ty == "inline" {
                    if let Some(payload) = find_protocol_map_key_normalized(obj, "payload")
                        .and_then(|k| obj.get(k))
                        .and_then(Value::as_array)
                    {
                        scan(payload);
                    }
                }
            }
        }
    }
    counts
}

pub fn has_hysteria_single_stream_window(rule: &ProtocolParamOverride) -> bool {
    if rule.protocol != ProtocolParamType::Hysteria {
        return false;
    }
    let Some(conn_spec) = HYSTERIA_FIELDS.iter().find(|s| s.key == "recv-window-conn") else {
        return false;
    };
    let Some(total_spec) = HYSTERIA_FIELDS.iter().find(|s| s.key == "recv-window") else {
        return false;
    };
    let conn = parse_protocol_param_field(
        conn_spec,
        rule.values
            .get("recv-window-conn")
            .map_or("", String::as_str),
    );
    let total = parse_protocol_param_field(
        total_spec,
        rule.values.get("recv-window").map_or("", String::as_str),
    );
    conn.is_valid()
        && conn.yaml_value.is_some()
        && (!total.is_valid() || total.yaml_value.is_none())
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    #[test]
    fn parses_rates_windows_and_validates_pairs() {
        let up = &HYSTERIA2_FIELDS[0];
        let r = parse_protocol_param_field(up, "12.55");
        assert_eq!(r.normalized_input.as_deref(), Some("12.6"));
        assert_eq!(r.yaml_value.as_deref(), Some("101 Mbps"));

        let win = &HYSTERIA2_FIELDS[2];
        let w = parse_protocol_param_field(win, "0.01");
        assert_eq!(
            w.error,
            Some(ProtocolParamInputError::TooSmallRoundedToZero)
        );

        let ov = validate_protocol_param_inputs(
            ProtocolParamType::Hysteria2,
            &HashMap::from([
                ("initial-stream-receive-window".into(), "8".into()),
                ("max-stream-receive-window".into(), "4".into()),
            ]),
        );
        assert_eq!(
            ov.field_errors.get("initial-stream-receive-window"),
            Some(&ProtocolParamInputError::InitialExceedsMax)
        );
    }

    #[test]
    fn applies_overrides_skipping_derived_chain_proxies() {
        let cfg = json!({
            "proxies": [
                {"name": "h1", "type": "hysteria", "up_speed": 10},
                {"name": "__fc_chain__1_h1 <- a", "type": "hysteria", "up_speed": 10},
                {"name": "s1", "type": "ss"}
            ]
        });
        let rule = ProtocolParamOverride {
            id: 1,
            profile_id: 1,
            protocol: ProtocolParamType::Hysteria,
            values: HashMap::from([("up".into(), "10".into())]),
            fast_open: true,
            zero_rtt: true,
            disable_mtu_discovery: false,
            order: None,
        };
        let out = apply_node_overrides_to_config(
            &cfg,
            &[rule],
            &OutboundOverride {
                udp: Some(true),
                udp_over_tcp: Some(true),
                smux: SmuxOverride::default(),
            },
        );
        assert_eq!(out.matched, 2);
        assert_eq!(out.modified, 2);
        assert_eq!(out.config["proxies"][0]["up"], "80 Mbps");
        assert_eq!(out.config["proxies"][0]["up_speed"], 80);
        assert_eq!(out.config["proxies"][1]["up"], Value::Null);
        assert_eq!(out.config["proxies"][2]["udp"], true);
        assert_eq!(out.config["proxies"][2]["udp-over-tcp"], true);
    }
}
