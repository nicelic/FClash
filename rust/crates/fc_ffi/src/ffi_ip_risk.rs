use crate::ffi_common::FfiSlice;
use crate::ffi_compress::decode_gzip_if_needed;
use regex::Regex;
use serde::Serialize;
use std::collections::HashMap;
use std::sync::OnceLock;

const MAX_IP_RISK_BYTES: u64 = 16 * 1024 * 1024;

struct Patterns {
    comment: Regex,
    score: Regex,
    json_score: Regex,
    json_risk: Regex,
    panel_risk: Regex,
    row: Regex,
    tag: Regex,
    panel: Regex,
    indirect: Regex,
    amount: Regex,
    share: Regex,
    operator: Regex,
    owner: Regex,
    device: Regex,
    warning: Regex,
    space: Regex,
}

fn patterns() -> &'static Patterns {
    static PATTERNS: OnceLock<Patterns> = OnceLock::new();
    PATTERNS.get_or_init(|| Patterns {
        comment: Regex::new(r"(?s)<!--.*?-->").unwrap(),
        score: Regex::new(r"Fraud Score:\s*(\d+)").unwrap(),
        json_score: Regex::new(r#""score"\s*:\s*"(\d+)""#).unwrap(),
        json_risk: Regex::new(r#""risk"\s*:\s*"([^"]+)""#).unwrap(),
        panel_risk: Regex::new(r#"class="panel_title[^"]*"[^>]*>([^<]+)<"#).unwrap(),
        row: Regex::new(
            r#"(?s)<th\s+class="title[^"]*"[^>]*>(.*?)</th>|<th>(.*?)</th>\s*<td[^>]*>(.*?)</td>"#,
        )
        .unwrap(),
        tag: Regex::new(r"<[^>]+>").unwrap(),
        panel: Regex::new(r#"(?s)<div class="panel_body">(.*?)</div>"#).unwrap(),
        indirect: Regex::new(
            r"(?s)no visibility into the web traffic directly from.*?overall risk from <b>([^<]+)</b>",
        )
        .unwrap(),
        amount: Regex::new(r"see (\w+) levels of").unwrap(),
        share: Regex::new(r"network, ([a-z ]+?) of which").unwrap(),
        operator: Regex::new(
            r"operated by <b>([^<]+)</b> whose (?:<b>)?web traffic(?:</b>)? we (?:also )?consider to present a potentially <b>([^<]+)</b>",
        )
        .unwrap(),
        owner: Regex::new(
            r"owned by <b>([^<]+)</b> whose web traffic we (?:also )?consider to present a potentially <b>([^<]+)</b>",
        )
        .unwrap(),
        device: Regex::new(r"is operating an? ([A-Za-z ]+?), which could be proxying").unwrap(),
        warning: Regex::new(r"(?i)there is potentially an? ([a-z ]+?) risk that").unwrap(),
        space: Regex::new(r"\s+").unwrap(),
    })
}

fn unescape_html(input: &str) -> String {
    if !input.contains('&') {
        return input.to_string();
    }
    input
        .replace("&amp;", "&")
        .replace("&nbsp;", " ")
        .replace("&lt;", "<")
        .replace("&gt;", ">")
        .replace("&quot;", "\"")
        .replace("&#39;", "'")
        .replace("&rsquo;", "\u{2019}")
}

fn strip_tags_keep_b(html: &str) -> String {
    let bytes = html.as_bytes();
    let mut out = String::with_capacity(html.len());
    let mut i = 0;
    while i < bytes.len() {
        if bytes[i] == b'<' {
            let rest = &html[i..];
            if rest.len() >= 3 && rest.as_bytes()[..3].eq_ignore_ascii_case(b"<b>") {
                out.push_str("<b>");
                i += 3;
                continue;
            }
            if rest.len() >= 4 && rest.as_bytes()[..4].eq_ignore_ascii_case(b"</b>") {
                out.push_str("</b>");
                i += 4;
                continue;
            }
            if let Some(close) = bytes[i + 1..].iter().position(|&b| b == b'>') {
                out.push(' ');
                i += close + 2;
                continue;
            }
        }
        let ch = html[i..].chars().next().unwrap();
        out.push(ch);
        i += ch.len_utf8();
    }
    out
}

fn clean_text(html: &str, p: &Patterns) -> String {
    let stripped = p.tag.replace_all(html, " ");
    let unescaped = unescape_html(&stripped);
    p.space.replace_all(&unescaped, " ").trim().to_string()
}

fn level_word(word: Option<&str>) -> Option<&'static str> {
    match word?.trim().to_ascii_lowercase().as_str() {
        "low" => Some("low"),
        "medium" => Some("medium"),
        "high" => Some("high"),
        "very high" => Some("veryHigh"),
        _ => None,
    }
}

fn level_of(text: &str, score: i32) -> &'static str {
    let lower = text.to_ascii_lowercase();
    if lower.contains("very high") {
        "veryHigh"
    } else if lower.contains("high") {
        "high"
    } else if lower.contains("medium") {
        "medium"
    } else if lower.contains("low") {
        "low"
    } else if score >= 90 {
        "veryHigh"
    } else if score >= 60 {
        "high"
    } else if score >= 30 {
        "medium"
    } else {
        "low"
    }
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
struct ParsedCheck {
    group: &'static str,
    name: String,
    hit: Option<bool>,
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
struct ParsedNote {
    direct: Option<bool>,
    isp: String,
    amount: Option<&'static str>,
    share: Option<&'static str>,
    operator_name: String,
    operator_level: Option<&'static str>,
    owner_name: String,
    owner_level: Option<&'static str>,
    connection: Option<&'static str>,
    warning: Option<&'static str>,
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
struct ParsedIpRisk {
    score: i32,
    level: &'static str,
    hostname: String,
    country_code: String,
    country_name: String,
    region: String,
    city: String,
    asn: String,
    isp: String,
    organization: String,
    checks: Vec<ParsedCheck>,
    note: Option<ParsedNote>,
}

fn parse_note(body: &str, p: &Patterns) -> Option<ParsedNote> {
    let panel = p.panel.captures(body)?.get(1)?.as_str();
    let kept = strip_tags_keep_b(panel);
    let unescaped = unescape_html(&kept);
    let text = p.space.replace_all(&unescaped, " ");
    let lower = text.to_ascii_lowercase();
    let indirect = p.indirect.captures(&text);
    let operator = p.operator.captures(&text);
    let owner = p.owner.captures(&text);
    let device = p
        .device
        .captures(&text)
        .and_then(|c| c.get(1))
        .map(|m| m.as_str().to_ascii_lowercase());
    let amount = match p
        .amount
        .captures(&text)
        .and_then(|c| c.get(1))
        .map(|m| m.as_str())
    {
        Some("low") => Some("low"),
        Some("medium") => Some("medium"),
        Some("high") => Some("high"),
        _ => None,
    };
    let share = match p
        .share
        .captures(&text)
        .and_then(|c| c.get(1))
        .map(|m| m.as_str())
    {
        Some("little") => Some("little"),
        Some("some") => Some("some"),
        Some("almost all") => Some("almostAll"),
        _ => None,
    };
    let connection = if lower.contains("it is a commercial server") {
        Some("server")
    } else {
        match device.as_deref() {
            Some("anonymising vpn") | Some("anonymizing vpn") => Some("vpn"),
            Some("public proxy") => Some("publicProxy"),
            Some("tor exit node") => Some("tor"),
            Some("web proxy") => Some("webProxy"),
            _ => None,
        }
    };
    let direct = if lower.contains("where we have visibility, we apply") {
        Some(true)
    } else if indirect.is_some() {
        Some(false)
    } else {
        None
    };
    Some(ParsedNote {
        direct,
        isp: indirect
            .and_then(|c| c.get(1))
            .map(|m| m.as_str().trim().to_string())
            .unwrap_or_default(),
        amount,
        share,
        operator_name: operator
            .as_ref()
            .and_then(|c| c.get(1))
            .map(|m| m.as_str().trim().to_string())
            .unwrap_or_default(),
        operator_level: level_word(operator.as_ref().and_then(|c| c.get(2)).map(|m| m.as_str())),
        owner_name: owner
            .as_ref()
            .and_then(|c| c.get(1))
            .map(|m| m.as_str().trim().to_string())
            .unwrap_or_default(),
        owner_level: level_word(owner.as_ref().and_then(|c| c.get(2)).map(|m| m.as_str())),
        connection,
        warning: level_word(
            p.warning
                .captures(&text)
                .and_then(|c| c.get(1))
                .map(|m| m.as_str()),
        ),
    })
}

pub fn parse_ip_risk_json(data: &[u8]) -> Option<Vec<u8>> {
    let p = patterns();
    let decoded = decode_gzip_if_needed(data, MAX_IP_RISK_BYTES);
    let raw_bytes = decoded.as_deref().unwrap_or(data);
    let text = String::from_utf8_lossy(raw_bytes);
    let body = p.comment.replace_all(&text, "");

    let raw_score_str = p
        .score
        .captures(&body)
        .and_then(|c| c.get(1))
        .or_else(|| p.json_score.captures(&body).and_then(|c| c.get(1)))?
        .as_str();
    let score = raw_score_str.parse::<i32>().ok()?.clamp(0, 100);

    let mut fields: HashMap<String, String> = HashMap::new();
    let mut checks: Vec<ParsedCheck> = Vec::new();
    let mut section = String::new();
    for caps in p.row.captures_iter(&body) {
        if let Some(title) = caps.get(1) {
            section = clean_text(title.as_str(), p).to_ascii_lowercase();
            continue;
        }
        let name = clean_text(caps.get(2).map_or("", |m| m.as_str()), p);
        let value = clean_text(caps.get(3).map_or("", |m| m.as_str()), p);
        if name.is_empty() || value.is_empty() {
            continue;
        }
        let group = match section.as_str() {
            "datacenter" => Some("datacenter"),
            "external blacklists" => Some("blacklist"),
            "proxies" => Some("proxy"),
            "residential proxy" if name == "Residential Proxy" => Some("datacenter"),
            _ => None,
        };
        if let Some(group) = group {
            let hit = match value.to_ascii_lowercase().as_str() {
                "yes" => Some(true),
                "no" => Some(false),
                _ => None,
            };
            checks.push(ParsedCheck { group, name, hit });
        } else if value.to_ascii_lowercase() != "n/a" {
            fields.entry(name).or_insert(value);
        }
    }

    let is_server = checks
        .iter()
        .any(|c| c.group == "proxy" && c.name == "Server" && c.hit == Some(true));
    if is_server {
        for check in &mut checks {
            if check.name == "Datacenter" && check.hit.is_none() {
                check.hit = Some(true);
            }
        }
    }

    let risk_text = p
        .json_risk
        .captures(&body)
        .and_then(|c| c.get(1))
        .or_else(|| p.panel_risk.captures(&body).and_then(|c| c.get(1)))
        .map_or("", |m| m.as_str());
    let raw_asn = fields.remove("ASN").unwrap_or_default();
    let asn = if raw_asn.is_empty() || raw_asn.starts_with("AS") {
        raw_asn
    } else {
        format!("AS{raw_asn}")
    };

    let parsed = ParsedIpRisk {
        score,
        level: level_of(risk_text, score),
        hostname: fields.remove("Hostname").unwrap_or_default(),
        country_code: fields.remove("Country Code").unwrap_or_default(),
        country_name: fields.remove("Country Name").unwrap_or_default(),
        region: fields.remove("State / Province").unwrap_or_default(),
        city: fields.remove("City").unwrap_or_default(),
        asn,
        isp: fields.remove("ISP Name").unwrap_or_default(),
        organization: fields.remove("Organization Name").unwrap_or_default(),
        checks,
        note: parse_note(&body, p),
    };
    serde_json::to_vec(&parsed).ok()
}

#[no_mangle]
pub unsafe extern "C" fn flclash_parse_ip_risk(ptr: *const u8, len: usize) -> FfiSlice {
    crate::panic_guard::guard_slice(|| {
        if ptr.is_null() || len == 0 {
            return FfiSlice::empty();
        }
        match parse_ip_risk_json(std::slice::from_raw_parts(ptr, len)) {
            Some(encoded) => FfiSlice::from_vec(encoded),
            None => FfiSlice::empty(),
        }
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_score_checks_and_note() {
        let html = r#"
            <!-- Fraud Score: 99 -->
            <div class="panel_title high_risk">High Risk</div>
            <table>
              <tr><th class="title">Info</th></tr>
              <tr><th>ASN</th><td>15169</td></tr>
              <tr><th>Country Code</th><td>US</td></tr>
              <tr><th class="title">Proxies</th></tr>
              <tr><th>Server</th><td>Yes</td></tr>
              <tr><th class="title">Datacenter</th></tr>
              <tr><th>Datacenter</th><td>Unknown</td></tr>
            </table>
            <div class="panel_body">We see low levels of traffic. It is a commercial server.</div>
            Fraud Score: 68
        "#;
        let json = parse_ip_risk_json(html.as_bytes()).unwrap();
        let value: serde_json::Value = serde_json::from_slice(&json).unwrap();
        assert_eq!(value["score"], 68);
        assert_eq!(value["level"], "high");
        assert_eq!(value["asn"], "AS15169");
        assert_eq!(value["checks"][1]["hit"], true);
        assert_eq!(value["note"]["amount"], "low");
        assert_eq!(value["note"]["connection"], "server");
    }

    #[test]
    fn strip_tags_preserves_bold_tags_only() {
        assert_eq!(
            strip_tags_keep_b("<span>hello</span> <B>world</B> <a href='x'>!</a>"),
            " hello  <b>world</b>  ! "
        );
    }
}
