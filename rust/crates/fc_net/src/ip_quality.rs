use crate::http_hub::HttpClientHub;
use serde::{Deserialize, Serialize};
use serde_json::Value;
use std::sync::Arc;
use std::time::Duration;
use tokio::sync::oneshot;
use tokio::task::JoinSet;

#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum IpQualitySource {
    IdentMe,
    IpApiCom,
    IpQuery,
    IpLocate,
    IpApiIs,
    ProxyCheck,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum IpQualitySourceStatus {
    RateLimited,
    Timeout,
    IpMismatch,
    NoType,
    Failed,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum IpType {
    Residential,
    Business,
    Mobile,
    Hosting,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct IpQualityResult {
    pub ip: String,
    pub source: IpQualitySource,
    #[serde(rename = "type")]
    pub ip_type: IpType,
    pub organization: Option<String>,
    pub asn: Option<i64>,
    pub is_proxy: bool,
    pub is_vpn: bool,
    pub is_tor: bool,
    pub is_abuser: bool,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct IpQualityFailure {
    pub source: IpQualitySource,
    pub status: IpQualitySourceStatus,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(tag = "kind", rename_all = "camelCase")]
pub enum IpQualityOutcome {
    Ok { result: IpQualityResult },
    Err { failures: Vec<IpQualityFailure> },
}

#[derive(Debug, Clone)]
struct Answer {
    quality: IpQualityResult,
    inferred: bool,
}

const WAVES: &[&[IpQualitySource]] = &[
    &[
        IpQualitySource::IdentMe,
        IpQualitySource::IpApiCom,
        IpQualitySource::IpQuery,
    ],
    &[IpQualitySource::IpLocate],
    &[IpQualitySource::IpApiIs],
    &[IpQualitySource::ProxyCheck],
];

pub fn source_url(source: IpQualitySource, ip: &str) -> String {
    match source {
        IpQualitySource::IdentMe => "https://ident.me/json".to_string(),
        IpQualitySource::IpApiCom => {
            format!("http://ip-api.com/json/{ip}?fields=status,isp,org,as,mobile,proxy,hosting")
        }
        IpQualitySource::IpQuery => format!("https://api.ipquery.io/{ip}?format=json"),
        IpQualitySource::IpLocate => format!("https://iplocate.io/api/lookup/{ip}"),
        IpQualitySource::ProxyCheck => format!("https://proxycheck.io/v3/{ip}"),
        IpQualitySource::IpApiIs => format!("https://api.ipapi.is/?q={ip}"),
    }
}

pub async fn lookup_ip_quality(
    hub: Arc<HttpClientHub>,
    ip: &str,
    routed: bool,
    timeout: Duration,
    hedge: Duration,
) -> IpQualityOutcome {
    lookup_ip_quality_cancellable(hub, ip, routed, timeout, hedge, None).await
}

pub async fn lookup_ip_quality_cancellable(
    hub: Arc<HttpClientHub>,
    ip: &str,
    routed: bool,
    timeout: Duration,
    hedge: Duration,
    mut cancel_rx: Option<oneshot::Receiver<()>>,
) -> IpQualityOutcome {
    let mut wave_idx = 0usize;
    let mut in_flight = 0usize;
    let mut fallback: Option<IpQualityResult> = None;
    let mut failures: Vec<IpQualityFailure> = Vec::new();
    let mut next_wave_at: Option<tokio::time::Instant> = None;
    let mut tasks: JoinSet<(IpQualitySource, Result<Answer, IpQualitySourceStatus>)> =
        JoinSet::new();

    loop {
        if in_flight == 0 && wave_idx < WAVES.len() {
            spawn_wave(&mut tasks, &hub, WAVES[wave_idx], ip, routed, timeout);
            in_flight += WAVES[wave_idx].len();
            wave_idx += 1;
            next_wave_at = (wave_idx < WAVES.len()).then(|| tokio::time::Instant::now() + hedge);
        }
        if in_flight == 0 {
            break;
        }
        let deadline = next_wave_at.unwrap_or_else(tokio::time::Instant::now);
        let hedge_active = next_wave_at.is_some();

        tokio::select! {
            biased;
            _ = async {
                if let Some(rx) = cancel_rx.as_mut() {
                    let _ = rx.await;
                } else {
                    std::future::pending::<()>().await;
                }
            }, if cancel_rx.is_some() => {
                tasks.abort_all();
                return IpQualityOutcome::Err { failures };
            }
            joined = tasks.join_next() => {
                let Some(join_res) = joined else {
                    break;
                };
                in_flight = in_flight.saturating_sub(1);
                if let Ok((source, outcome)) = join_res {
                    match outcome {
                        Ok(answer) => {
                            if answer.inferred {
                                if fallback.is_none() {
                                    fallback = Some(answer.quality);
                                }
                            } else {
                                tasks.abort_all();
                                return IpQualityOutcome::Ok { result: answer.quality };
                            }
                        }
                        Err(status) => failures.push(IpQualityFailure { source, status }),
                    }
                }
            }
            () = tokio::time::sleep_until(deadline), if hedge_active => {
                spawn_wave(&mut tasks, &hub, WAVES[wave_idx], ip, routed, timeout);
                in_flight += WAVES[wave_idx].len();
                wave_idx += 1;
                next_wave_at = (wave_idx < WAVES.len()).then(|| tokio::time::Instant::now() + hedge);
            }
        }
    }

    if let Some(result) = fallback {
        return IpQualityOutcome::Ok { result };
    }
    failures.sort_by_key(|f| f.source);
    IpQualityOutcome::Err { failures }
}

fn spawn_wave(
    tasks: &mut JoinSet<(IpQualitySource, Result<Answer, IpQualitySourceStatus>)>,
    hub: &Arc<HttpClientHub>,
    sources: &[IpQualitySource],
    ip: &str,
    routed: bool,
    timeout: Duration,
) {
    for &source in sources {
        let client = hub.client(routed, false, true);
        let url = source_url(source, ip);
        let ip_owned = ip.to_string();
        tasks.spawn(async move {
            let outcome = query_source(&client, source, &ip_owned, &url, timeout).await;
            (source, outcome)
        });
    }
}

async fn query_source(
    client: &reqwest::Client,
    source: IpQualitySource,
    ip: &str,
    url: &str,
    timeout: Duration,
) -> Result<Answer, IpQualitySourceStatus> {
    let resp = client
        .get(url)
        .timeout(timeout)
        .send()
        .await
        .map_err(|err| {
            if err.is_timeout() {
                IpQualitySourceStatus::Timeout
            } else {
                IpQualitySourceStatus::Failed
            }
        })?;
    let status = resp.status().as_u16();
    if status == 429 {
        return Err(IpQualitySourceStatus::RateLimited);
    }
    if status != 200 {
        return Err(IpQualitySourceStatus::Failed);
    }
    let body = resp.text().await.map_err(|err| {
        if err.is_timeout() {
            IpQualitySourceStatus::Timeout
        } else {
            IpQualitySourceStatus::Failed
        }
    })?;
    let value: Value = serde_json::from_str(&body).map_err(|_| IpQualitySourceStatus::Failed)?;
    parse_source_response(source, ip, &value)
}

fn parse_source_response(
    source: IpQualitySource,
    ip: &str,
    json: &Value,
) -> Result<Answer, IpQualitySourceStatus> {
    let maybe = match source {
        IpQualitySource::IdentMe => from_ident_me(ip, json)?,
        IpQualitySource::IpApiCom => from_ip_api_com(ip, json)?,
        IpQualitySource::IpQuery => from_ip_query(ip, json)?,
        IpQualitySource::IpLocate => from_ip_locate(ip, json)?,
        IpQualitySource::ProxyCheck => from_proxy_check(ip, json)?,
        IpQualitySource::IpApiIs => from_ip_api_is(ip, json)?,
    };
    maybe.ok_or(IpQualitySourceStatus::NoType)
}

fn from_ident_me(ip: &str, json: &Value) -> Result<Option<Answer>, IpQualitySourceStatus> {
    if json.get("ip").and_then(Value::as_str) != Some(ip) {
        return Err(IpQualitySourceStatus::IpMismatch);
    }
    Ok(build_quality(
        ip,
        IpQualitySource::IdentMe,
        declared_type(json.get("type")),
        false,
        non_empty_text(json.get("aso")),
        parse_asn(json.get("asn")),
        false,
        false,
        false,
        false,
    ))
}

fn from_ip_api_com(ip: &str, json: &Value) -> Result<Option<Answer>, IpQualitySourceStatus> {
    if json.get("status").and_then(Value::as_str) != Some("success") {
        return Err(IpQualitySourceStatus::Failed);
    }
    let picked = pick_type(flag(json.get("hosting")), flag(json.get("mobile")), None);
    Ok(build_quality(
        ip,
        IpQualitySource::IpApiCom,
        Some(picked.unwrap_or(IpType::Residential)),
        picked.is_none(),
        non_empty_text(json.get("org")).or_else(|| non_empty_text(json.get("isp"))),
        parse_asn(json.get("as")),
        flag(json.get("proxy")),
        false,
        false,
        false,
    ))
}

fn from_ip_query(ip: &str, json: &Value) -> Result<Option<Answer>, IpQualitySourceStatus> {
    let risk = json.get("risk");
    let isp = json.get("isp");
    let picked = pick_type(
        flag(risk.and_then(|v| v.get("is_datacenter"))),
        flag(risk.and_then(|v| v.get("is_mobile"))),
        None,
    );
    Ok(build_quality(
        ip,
        IpQualitySource::IpQuery,
        Some(picked.unwrap_or(IpType::Residential)),
        picked.is_none(),
        non_empty_text(isp.and_then(|v| v.get("org")))
            .or_else(|| non_empty_text(isp.and_then(|v| v.get("isp")))),
        parse_asn(isp.and_then(|v| v.get("asn"))),
        flag(risk.and_then(|v| v.get("is_proxy"))),
        flag(risk.and_then(|v| v.get("is_vpn"))),
        flag(risk.and_then(|v| v.get("is_tor"))),
        false,
    ))
}

fn from_ip_locate(ip: &str, json: &Value) -> Result<Option<Answer>, IpQualitySourceStatus> {
    let privacy = json.get("privacy");
    let company = json.get("company");
    let asn = json.get("asn");
    let picked = pick_type(
        flag(privacy.and_then(|v| v.get("is_hosting"))),
        false,
        declared_type(company.and_then(|v| v.get("type")))
            .or_else(|| declared_type(asn.and_then(|v| v.get("type")))),
    );
    Ok(build_quality(
        ip,
        IpQualitySource::IpLocate,
        picked,
        false,
        non_empty_text(company.and_then(|v| v.get("name")))
            .or_else(|| non_empty_text(asn.and_then(|v| v.get("name")))),
        parse_asn(asn.and_then(|v| v.get("asn"))),
        flag(privacy.and_then(|v| v.get("is_proxy"))),
        flag(privacy.and_then(|v| v.get("is_vpn"))),
        flag(privacy.and_then(|v| v.get("is_tor"))),
        flag(privacy.and_then(|v| v.get("is_abuser"))),
    ))
}

fn from_proxy_check(ip: &str, json: &Value) -> Result<Option<Answer>, IpQualitySourceStatus> {
    let status = json.get("status").and_then(Value::as_str);
    if status == Some("denied") {
        return Err(IpQualitySourceStatus::RateLimited);
    }
    if status != Some("ok") && status != Some("warning") {
        return Err(IpQualitySourceStatus::Failed);
    }
    let result = json.get(ip);
    let network = result.and_then(|v| v.get("network"));
    let detections = result.and_then(|v| v.get("detections"));
    let network_type = network.and_then(|v| v.get("type")).and_then(Value::as_str);
    let declared = match network_type {
        Some("Residential") => Some(IpType::Residential),
        Some("Business") => Some(IpType::Business),
        _ => None,
    };
    let picked = pick_type(
        flag(detections.and_then(|v| v.get("hosting"))) || network_type == Some("Hosting"),
        network_type == Some("Wireless"),
        declared,
    );
    Ok(build_quality(
        ip,
        IpQualitySource::ProxyCheck,
        picked,
        false,
        non_empty_text(network.and_then(|v| v.get("organisation"))),
        parse_asn(network.and_then(|v| v.get("asn"))),
        flag(detections.and_then(|v| v.get("proxy"))),
        flag(detections.and_then(|v| v.get("vpn"))),
        flag(detections.and_then(|v| v.get("tor"))),
        false,
    ))
}

fn from_ip_api_is(ip: &str, json: &Value) -> Result<Option<Answer>, IpQualitySourceStatus> {
    let company = json.get("company");
    let asn = json.get("asn");
    let picked = pick_type(
        flag(json.get("is_datacenter")),
        flag(json.get("is_mobile")),
        declared_type(company.and_then(|v| v.get("type")))
            .or_else(|| declared_type(asn.and_then(|v| v.get("type")))),
    );
    Ok(build_quality(
        ip,
        IpQualitySource::IpApiIs,
        picked,
        false,
        non_empty_text(company.and_then(|v| v.get("name")))
            .or_else(|| non_empty_text(asn.and_then(|v| v.get("org")))),
        parse_asn(asn.and_then(|v| v.get("asn"))),
        flag(json.get("is_proxy")),
        flag(json.get("is_vpn")),
        flag(json.get("is_tor")),
        flag(json.get("is_abuser")),
    ))
}

#[allow(clippy::too_many_arguments)]
fn build_quality(
    ip: &str,
    source: IpQualitySource,
    ip_type: Option<IpType>,
    inferred: bool,
    organization: Option<String>,
    asn: Option<i64>,
    is_proxy: bool,
    is_vpn: bool,
    is_tor: bool,
    is_abuser: bool,
) -> Option<Answer> {
    let ip_type = ip_type?;
    Some(Answer {
        quality: IpQualityResult {
            ip: ip.to_string(),
            source,
            ip_type,
            organization,
            asn,
            is_proxy,
            is_vpn,
            is_tor,
            is_abuser,
        },
        inferred,
    })
}

fn pick_type(hosting: bool, mobile: bool, declared: Option<IpType>) -> Option<IpType> {
    if hosting || declared == Some(IpType::Hosting) {
        return Some(IpType::Hosting);
    }
    if mobile {
        return Some(IpType::Mobile);
    }
    declared
}

fn declared_type(val: Option<&Value>) -> Option<IpType> {
    match val.and_then(Value::as_str)? {
        "isp" => Some(IpType::Residential),
        "business" | "education" | "government" | "banking" => Some(IpType::Business),
        "hosting" => Some(IpType::Hosting),
        _ => None,
    }
}

fn flag(val: Option<&Value>) -> bool {
    val.and_then(Value::as_bool) == Some(true)
}

fn non_empty_text(val: Option<&Value>) -> Option<String> {
    let s = val.and_then(Value::as_str)?;
    if s.is_empty() {
        None
    } else {
        Some(s.to_string())
    }
}

fn parse_asn(val: Option<&Value>) -> Option<i64> {
    let num = match val? {
        Value::Number(n) => n.as_i64()?,
        Value::String(text) => {
            let start = text.find(|c: char| c.is_ascii_digit())?;
            let digits: String = text[start..]
                .chars()
                .take_while(|c| c.is_ascii_digit())
                .collect();
            digits.parse::<i64>().ok()?
        }
        _ => return None,
    };
    (num != 0).then_some(num)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_ident_me_and_rejects_mismatch() {
        let ok = serde_json::json!({"ip": "1.2.3.4", "type": "hosting", "aso": "Cloud", "asn": "AS13335"});
        let parsed = parse_source_response(IpQualitySource::IdentMe, "1.2.3.4", &ok).unwrap();
        assert_eq!(parsed.quality.ip_type, IpType::Hosting);
        assert_eq!(parsed.quality.asn, Some(13335));
        assert!(!parsed.inferred);

        let mismatch = serde_json::json!({"ip": "9.9.9.9", "type": "isp"});
        assert_eq!(
            parse_source_response(IpQualitySource::IdentMe, "1.2.3.4", &mismatch).unwrap_err(),
            IpQualitySourceStatus::IpMismatch
        );
    }

    #[test]
    fn parses_inferred_ip_api_com_and_proxy_check_denied() {
        let api = serde_json::json!({"status": "success", "org": "Home ISP", "as": "AS4134 Chinanet", "hosting": false, "mobile": false, "proxy": true});
        let ans = parse_source_response(IpQualitySource::IpApiCom, "1.2.3.4", &api).unwrap();
        assert!(ans.inferred);
        assert_eq!(ans.quality.ip_type, IpType::Residential);
        assert!(ans.quality.is_proxy);

        let denied = serde_json::json!({"status": "denied"});
        assert_eq!(
            parse_source_response(IpQualitySource::ProxyCheck, "1.2.3.4", &denied).unwrap_err(),
            IpQualitySourceStatus::RateLimited
        );
    }

    #[test]
    fn parses_iplocate_and_ipapi_is() {
        let loc = serde_json::json!({
            "privacy": {"is_vpn": true, "is_abuser": true},
            "company": {"name": "EduNet", "type": "education"},
            "asn": {"asn": 64500}
        });
        let ans = parse_source_response(IpQualitySource::IpLocate, "1.2.3.4", &loc).unwrap();
        assert_eq!(ans.quality.ip_type, IpType::Business);
        assert!(ans.quality.is_vpn);
        assert!(ans.quality.is_abuser);

        let is_val = serde_json::json!({
            "is_mobile": true,
            "company": {"name": "Carrier"},
            "asn": {"asn": 12345}
        });
        let ans2 = parse_source_response(IpQualitySource::IpApiIs, "1.2.3.4", &is_val).unwrap();
        assert_eq!(ans2.quality.ip_type, IpType::Mobile);
        assert_eq!(ans2.quality.asn, Some(12345));
    }
}
