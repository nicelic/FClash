use regex::Regex;
use serde::Serialize;
use std::sync::OnceLock;

#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct LogRoute {
    pub source: String,
    pub source_detail: String,
    pub destination: String,
    pub rule: String,
    pub proxy: String,
    pub error: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct LogPayload {
    pub tag: String,
    pub message: String,
    pub route: Option<LogRoute>,
}

struct Patterns {
    tag: Regex,
    route: Regex,
    dial: Regex,
}

fn patterns() -> &'static Patterns {
    static PATTERNS: OnceLock<Patterns> = OnceLock::new();
    const ENDPOINT: &str = r"((?:\[[^\]]+\]|[^\s\[\]()]+):\d+|mihomo)(?:\((.*)\))?";
    PATTERNS.get_or_init(|| Patterns {
        tag: Regex::new(r"(?s)^\[([^\]]+)\] (.+)$").unwrap(),
        route: Regex::new(&format!(
            "^{ENDPOINT} --> (\\S+) (?:(?:match (.+?)|(doesn't match any rule)) )?using (.+)$"
        ))
        .unwrap(),
        dial: Regex::new(&format!(
            r"(?s)^dial (.+?) (?:\(match (.+?)\) )?{ENDPOINT} --> (\S+) error: (.+)$"
        ))
        .unwrap(),
    })
}

pub fn parse_log_payload(payload: &str) -> LogPayload {
    if !payload.starts_with('[') {
        return LogPayload {
            tag: String::new(),
            message: payload.to_string(),
            route: None,
        };
    }
    let p = patterns();
    let Some(tagged) = p.tag.captures(payload) else {
        return LogPayload {
            tag: String::new(),
            message: payload.to_string(),
            route: None,
        };
    };
    let tag = tagged.get(1).map_or("", |m| m.as_str()).to_string();
    let message = tagged.get(2).map_or("", |m| m.as_str()).to_string();
    let route = parse_route(&message, p);
    LogPayload {
        tag,
        message,
        route,
    }
}

fn parse_route(message: &str, p: &Patterns) -> Option<LogRoute> {
    if !message.contains(" --> ") {
        return None;
    }
    if let Some(route) = p.route.captures(message) {
        let rule = route
            .get(4)
            .or_else(|| route.get(5))
            .map_or("", |m| m.as_str());
        return Some(LogRoute {
            source: route.get(1).map_or("", |m| m.as_str()).to_string(),
            source_detail: route.get(2).map_or("", |m| m.as_str()).to_string(),
            destination: route.get(3).map_or("", |m| m.as_str()).to_string(),
            rule: rule.to_string(),
            proxy: route.get(6).map_or("", |m| m.as_str()).to_string(),
            error: String::new(),
        });
    }
    if message.starts_with("dial ") {
        if let Some(dial) = p.dial.captures(message) {
            return Some(LogRoute {
                proxy: dial.get(1).map_or("", |m| m.as_str()).to_string(),
                rule: dial.get(2).map_or("", |m| m.as_str()).to_string(),
                source: dial.get(3).map_or("", |m| m.as_str()).to_string(),
                source_detail: dial.get(4).map_or("", |m| m.as_str()).to_string(),
                destination: dial.get(5).map_or("", |m| m.as_str()).to_string(),
                error: dial.get(6).map_or("", |m| m.as_str()).to_string(),
            });
        }
    }
    None
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_route_and_dial_error_lines() {
        let routed = parse_log_payload(
            "[TCP] 127.0.0.1:1234(curl) --> example.com:443 match Domain(example.com) using Proxy",
        );
        assert_eq!(routed.tag, "TCP");
        let route = routed.route.unwrap();
        assert_eq!(route.source, "127.0.0.1:1234");
        assert_eq!(route.source_detail, "curl");
        assert_eq!(route.destination, "example.com:443");
        assert_eq!(route.rule, "Domain(example.com)");
        assert_eq!(route.proxy, "Proxy");

        let failed = parse_log_payload(
            "[TCP] dial DIRECT (match GeoIP(CN)) 127.0.0.1:1234 --> 1.1.1.1:443 error: timeout",
        );
        let err_route = failed.route.unwrap();
        assert_eq!(err_route.proxy, "DIRECT");
        assert_eq!(err_route.rule, "GeoIP(CN)");
        assert_eq!(err_route.error, "timeout");
    }

    #[test]
    fn leaves_untagged_plain_text_alone() {
        let plain = parse_log_payload("hello world");
        assert!(plain.tag.is_empty());
        assert_eq!(plain.message, "hello world");
        assert!(plain.route.is_none());
    }
}
