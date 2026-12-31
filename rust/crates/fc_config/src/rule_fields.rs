use serde::{Deserialize, Serialize};

const KNOWN_STANDARD_RULE_ACTIONS: &[&str] = &[
    "DOMAIN",
    "DOMAIN-SUFFIX",
    "DOMAIN-KEYWORD",
    "DOMAIN-WILDCARD",
    "GEOSITE",
    "IP-CIDR",
    "IP-CIDR6",
    "IP-SUFFIX",
    "IP-ASN",
    "GEOIP",
    "SRC-GEOIP",
    "SRC-IP-ASN",
    "SRC-IP-CIDR",
    "SRC-IP-SUFFIX",
    "DST-PORT",
    "SRC-PORT",
    "IN-PORT",
    "IN-TYPE",
    "IN-USER",
    "IN-NAME",
    "REMATCH-NAME",
    "PROCESS-PATH",
    "PROCESS-PATH-WILDCARD",
    "PROCESS-NAME",
    "PROCESS-NAME-WILDCARD",
    "UID",
    "NETWORK",
    "DSCP",
    "RULE-SET",
];

const COMMA_PAYLOAD_RULE_ACTIONS: &[&str] = &[
    "AND",
    "OR",
    "NOT",
    "SUB-RULE",
    "DOMAIN-REGEX",
    "PROCESS-NAME-REGEX",
    "PROCESS-PATH-REGEX",
];

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct RawRuleFields {
    pub raw_action: String,
    pub upper_action: String,
    pub payload: String,
    pub target: String,
    pub tail: Vec<String>,
    pub is_match: bool,
    pub is_sub_rule: bool,
}

impl RawRuleFields {
    pub fn rebuild_with_target(&self, next_target: &str) -> String {
        if self.is_match {
            return format!("{},{}", self.raw_action, next_target);
        }
        if self.tail.is_empty() {
            return format!("{},{},{}", self.raw_action, self.payload, next_target);
        }
        format!(
            "{},{},{},{}",
            self.raw_action,
            self.payload,
            next_target,
            self.tail.join(",")
        )
    }
}

pub fn parse_raw_rule_fields(raw: &str) -> Option<RawRuleFields> {
    let trimmed = raw.trim();
    if trimmed.is_empty() {
        return None;
    }
    let fields: Vec<&str> = trimmed.split(',').map(str::trim).collect();
    let raw_action = *fields.first()?;
    if fields.len() < 2 {
        return None;
    }
    let upper_action = raw_action.to_ascii_uppercase();
    if upper_action == "MATCH" {
        let target = *fields.get(1)?;
        if target.is_empty() {
            return None;
        }
        return Some(RawRuleFields {
            raw_action: raw_action.to_string(),
            upper_action,
            payload: String::new(),
            target: target.to_string(),
            tail: Vec::new(),
            is_match: true,
            is_sub_rule: false,
        });
    }
    if fields.len() < 3 {
        return None;
    }
    if COMMA_PAYLOAD_RULE_ACTIONS.contains(&upper_action.as_str()) {
        let target = *fields.last()?;
        let payload = fields.get(1..fields.len() - 1)?.join(",");
        if target.is_empty() || payload.is_empty() {
            return None;
        }
        let is_sub_rule = upper_action == "SUB-RULE";
        return Some(RawRuleFields {
            raw_action: raw_action.to_string(),
            upper_action,
            payload,
            target: target.to_string(),
            tail: Vec::new(),
            is_match: false,
            is_sub_rule,
        });
    }
    if !KNOWN_STANDARD_RULE_ACTIONS.contains(&upper_action.as_str()) {
        return None;
    }
    let payload = *fields.get(1)?;
    let target = *fields.get(2)?;
    if target.is_empty() {
        return None;
    }
    let tail = fields
        .get(3..)
        .map_or_else(Vec::new, |rest| rest.iter().map(|s| (*s).to_string()).collect());
    Some(RawRuleFields {
        raw_action: raw_action.to_string(),
        upper_action,
        payload: payload.to_string(),
        target: target.to_string(),
        tail,
        is_match: false,
        is_sub_rule: false,
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_standard_comma_and_match_rules() {
        let match_rule = parse_raw_rule_fields("MATCH, Proxy").unwrap();
        assert!(match_rule.is_match);
        assert_eq!(match_rule.rebuild_with_target("DIRECT"), "MATCH,DIRECT");

        let sub = parse_raw_rule_fields("SUB-RULE,(AND,((NETWORK,TCP))),target").unwrap();
        assert!(sub.is_sub_rule);
        assert_eq!(sub.payload, "(AND,((NETWORK,TCP)))");
        assert_eq!(sub.target, "target");

        let cidr = parse_raw_rule_fields("IP-CIDR,10.0.0.0/8,DIRECT,no-resolve").unwrap();
        assert_eq!(cidr.tail, vec!["no-resolve"]);
        assert_eq!(
            cidr.rebuild_with_target("REJECT"),
            "IP-CIDR,10.0.0.0/8,REJECT,no-resolve"
        );
    }
}
