use arc_swap::ArcSwap;
use base64::Engine as _;
use fc_types::BackendError;
use reqwest::header::{HeaderMap, HeaderName, HeaderValue, AUTHORIZATION, LOCATION, USER_AGENT};
use reqwest::{redirect::Policy, Client, Method, Proxy, Url};
use serde::{Deserialize, Serialize};
use std::collections::{BTreeMap, HashMap, HashSet, VecDeque};
use std::error::Error as _;
use std::str::FromStr;
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::{Arc, Mutex, OnceLock};
use std::time::Duration;
use tokio::sync::oneshot;

pub const DEFAULT_DOWNLOAD_TIMEOUT: Duration = Duration::from_secs(60);
pub const DEFAULT_CONNECT_TIMEOUT: Duration = Duration::from_secs(8);
pub const DEFAULT_BROWSER_UA: &str =
    "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36";

static GLOBAL_RUNTIME: OnceLock<Result<tokio::runtime::Runtime, String>> = OnceLock::new();
static TLS_PROVIDER_INIT: OnceLock<()> = OnceLock::new();

pub fn ensure_tls_provider() {
    TLS_PROVIDER_INIT.get_or_init(|| {
        let _ = rustls::crypto::aws_lc_rs::default_provider().install_default();
    });
}

pub fn global_runtime() -> Result<&'static tokio::runtime::Runtime, BackendError> {
    let entry = GLOBAL_RUNTIME.get_or_init(|| {
        tokio::runtime::Builder::new_multi_thread()
            .worker_threads(2)
            .thread_name("fc-net")
            .enable_all()
            .build()
            .map_err(|err| err.to_string())
    });
    entry
        .as_ref()
        .map_err(|msg| BackendError::internal(format!("tokio runtime init failed: {msg}")))
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ProxyConfig {
    pub url: String,
    pub username: Option<String>,
    pub password: Option<String>,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct DownloadTarget {
    pub url: String,
    pub headers: BTreeMap<String, String>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct HttpRequestSpec {
    pub method: String,
    pub url: String,
    #[serde(default)]
    pub headers: BTreeMap<String, String>,
    #[serde(default)]
    pub body: Option<Vec<u8>>,
    #[serde(default)]
    pub timeout_ms: Option<u64>,
    #[serde(default)]
    pub connect_timeout_ms: Option<u64>,
    #[serde(default = "default_true")]
    pub routed: bool,
    #[serde(default)]
    pub insecure: bool,
    #[serde(default = "default_true")]
    pub follow_redirects: bool,
}

fn default_true() -> bool {
    true
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct HttpResponseData {
    pub status: u16,
    pub reason: String,
    pub headers: BTreeMap<String, Vec<String>>,
    pub body: Vec<u8>,
}

fn build_client(
    proxy: Option<&ProxyConfig>,
    insecure: bool,
    follow_redirects: bool,
    connect_timeout: Duration,
    user_agent: &str,
) -> Result<Client, BackendError> {
    ensure_tls_provider();
    let mut builder = Client::builder()
        .connect_timeout(connect_timeout)
        .danger_accept_invalid_certs(insecure)
        .user_agent(user_agent)
        .redirect(if follow_redirects {
            Policy::limited(10)
        } else {
            Policy::none()
        });
    if let Some(cfg) = proxy {
        let mut req_proxy = Proxy::all(&cfg.url)
            .map_err(|err| BackendError::invalid_argument(format!("invalid proxy URL: {err}")))?;
        if let Some(user) = cfg.username.as_deref() {
            let pass = cfg.password.as_deref().unwrap_or("");
            req_proxy = req_proxy.basic_auth(user, pass);
        }
        builder = builder.proxy(req_proxy);
    } else {
        builder = builder.no_proxy();
    }
    builder
        .build()
        .map_err(|err| BackendError::internal(format!("http client build failed: {err}")))
}

struct ClientSet {
    direct: ArcSwap<Client>,
    direct_no_redirect: ArcSwap<Client>,
    direct_insecure: ArcSwap<Client>,
    direct_insecure_no_redirect: ArcSwap<Client>,
    routed: ArcSwap<Client>,
    routed_no_redirect: ArcSwap<Client>,
    routed_insecure: ArcSwap<Client>,
    routed_insecure_no_redirect: ArcSwap<Client>,
}

const MAX_EARLY_CANCELLED: usize = 1024;

#[derive(Default)]
struct CancelRegistry {
    in_flight: HashMap<u64, oneshot::Sender<()>>,
    early_cancelled: HashSet<u64>,
    early_order: VecDeque<u64>,
}

impl CancelRegistry {
    fn remove_early(&mut self, request_id: u64) -> bool {
        if self.early_cancelled.remove(&request_id) {
            self.early_order.retain(|&id| id != request_id);
            return true;
        }
        false
    }

    fn insert_early(&mut self, request_id: u64) {
        if self.early_cancelled.insert(request_id) {
            self.early_order.push_back(request_id);
            while self.early_cancelled.len() > MAX_EARLY_CANCELLED {
                if let Some(evicted) = self.early_order.pop_front() {
                    self.early_cancelled.remove(&evicted);
                } else {
                    break;
                }
            }
        }
    }
}

pub struct HttpClientHub {
    clients: ClientSet,
    config_lock: Mutex<()>,
    proxy: Mutex<Option<ProxyConfig>>,
    user_agent: ArcSwap<String>,
    next_request_id: AtomicU64,
    cancels: Mutex<CancelRegistry>,
}

pub struct CancelGuard<'a> {
    hub: &'a HttpClientHub,
    id: u64,
}

impl Drop for CancelGuard<'_> {
    fn drop(&mut self) {
        if let Ok(mut reg) = self.hub.cancels.lock() {
            reg.in_flight.remove(&self.id);
            reg.remove_early(self.id);
        }
    }
}

impl HttpClientHub {
    pub fn new(user_agent: Option<&str>) -> Result<Self, BackendError> {
        let ua = user_agent
            .filter(|s| !s.trim().is_empty())
            .unwrap_or(DEFAULT_BROWSER_UA)
            .to_string();
        let clients = ClientSet {
            direct: ArcSwap::from_pointee(build_client(
                None,
                false,
                true,
                DEFAULT_CONNECT_TIMEOUT,
                &ua,
            )?),
            direct_no_redirect: ArcSwap::from_pointee(build_client(
                None,
                false,
                false,
                DEFAULT_CONNECT_TIMEOUT,
                &ua,
            )?),
            direct_insecure: ArcSwap::from_pointee(build_client(
                None,
                true,
                true,
                DEFAULT_CONNECT_TIMEOUT,
                &ua,
            )?),
            direct_insecure_no_redirect: ArcSwap::from_pointee(build_client(
                None,
                true,
                false,
                DEFAULT_CONNECT_TIMEOUT,
                &ua,
            )?),
            routed: ArcSwap::from_pointee(build_client(
                None,
                false,
                true,
                DEFAULT_CONNECT_TIMEOUT,
                &ua,
            )?),
            routed_no_redirect: ArcSwap::from_pointee(build_client(
                None,
                false,
                false,
                DEFAULT_CONNECT_TIMEOUT,
                &ua,
            )?),
            routed_insecure: ArcSwap::from_pointee(build_client(
                None,
                true,
                true,
                DEFAULT_CONNECT_TIMEOUT,
                &ua,
            )?),
            routed_insecure_no_redirect: ArcSwap::from_pointee(build_client(
                None,
                true,
                false,
                DEFAULT_CONNECT_TIMEOUT,
                &ua,
            )?),
        };
        Ok(Self {
            clients,
            config_lock: Mutex::new(()),
            proxy: Mutex::new(None),
            user_agent: ArcSwap::from_pointee(ua),
            next_request_id: AtomicU64::new(1),
            cancels: Mutex::new(CancelRegistry::default()),
        })
    }

    pub fn next_request_id(&self) -> u64 {
        self.next_request_id.fetch_add(1, Ordering::Relaxed)
    }

    pub fn cancel_request(&self, request_id: u64) -> bool {
        if let Ok(mut reg) = self.cancels.lock() {
            if let Some(tx) = reg.in_flight.remove(&request_id) {
                let _ = tx.send(());
                return true;
            }
            reg.insert_early(request_id);
        }
        false
    }

    pub fn register_cancel(&self, request_id: u64) -> (CancelGuard<'_>, oneshot::Receiver<()>) {
        let (tx, rx) = oneshot::channel();
        if let Ok(mut reg) = self.cancels.lock() {
            if reg.remove_early(request_id) {
                let _ = tx.send(());
            } else {
                reg.in_flight.insert(request_id, tx);
            }
        }
        (
            CancelGuard {
                hub: self,
                id: request_id,
            },
            rx,
        )
    }

    pub fn update_proxy(&self, proxy: Option<ProxyConfig>) -> Result<(), BackendError> {
        let _cfg_guard = match self.config_lock.lock() {
            Ok(guard) => guard,
            Err(poisoned) => poisoned.into_inner(),
        };
        if let Ok(guard) = self.proxy.lock() {
            if *guard == proxy {
                return Ok(());
            }
        }
        let ua = self.user_agent.load_full();
        let r = build_client(proxy.as_ref(), false, true, DEFAULT_CONNECT_TIMEOUT, &ua)?;
        let r_nr = build_client(proxy.as_ref(), false, false, DEFAULT_CONNECT_TIMEOUT, &ua)?;
        let r_i = build_client(proxy.as_ref(), true, true, DEFAULT_CONNECT_TIMEOUT, &ua)?;
        let r_i_nr = build_client(proxy.as_ref(), true, false, DEFAULT_CONNECT_TIMEOUT, &ua)?;
        if let Ok(mut guard) = self.proxy.lock() {
            *guard = proxy;
        }
        self.clients.routed.store(Arc::new(r));
        self.clients.routed_no_redirect.store(Arc::new(r_nr));
        self.clients.routed_insecure.store(Arc::new(r_i));
        self.clients
            .routed_insecure_no_redirect
            .store(Arc::new(r_i_nr));
        Ok(())
    }

    pub fn set_user_agent(&self, user_agent: &str) -> Result<(), BackendError> {
        let _cfg_guard = match self.config_lock.lock() {
            Ok(guard) => guard,
            Err(poisoned) => poisoned.into_inner(),
        };
        let ua = if user_agent.trim().is_empty() {
            DEFAULT_BROWSER_UA
        } else {
            user_agent.trim()
        };
        if self.user_agent.load().as_str() == ua {
            return Ok(());
        }
        let proxy = self.proxy.lock().ok().and_then(|g| g.clone());
        let d = build_client(None, false, true, DEFAULT_CONNECT_TIMEOUT, ua)?;
        let d_nr = build_client(None, false, false, DEFAULT_CONNECT_TIMEOUT, ua)?;
        let d_i = build_client(None, true, true, DEFAULT_CONNECT_TIMEOUT, ua)?;
        let d_i_nr = build_client(None, true, false, DEFAULT_CONNECT_TIMEOUT, ua)?;
        let r = build_client(proxy.as_ref(), false, true, DEFAULT_CONNECT_TIMEOUT, ua)?;
        let r_nr = build_client(proxy.as_ref(), false, false, DEFAULT_CONNECT_TIMEOUT, ua)?;
        let r_i = build_client(proxy.as_ref(), true, true, DEFAULT_CONNECT_TIMEOUT, ua)?;
        let r_i_nr = build_client(proxy.as_ref(), true, false, DEFAULT_CONNECT_TIMEOUT, ua)?;
        self.user_agent.store(Arc::new(ua.to_string()));
        self.clients.direct.store(Arc::new(d));
        self.clients.direct_no_redirect.store(Arc::new(d_nr));
        self.clients.direct_insecure.store(Arc::new(d_i));
        self.clients
            .direct_insecure_no_redirect
            .store(Arc::new(d_i_nr));
        self.clients.routed.store(Arc::new(r));
        self.clients.routed_no_redirect.store(Arc::new(r_nr));
        self.clients.routed_insecure.store(Arc::new(r_i));
        self.clients
            .routed_insecure_no_redirect
            .store(Arc::new(r_i_nr));
        Ok(())
    }

    pub fn client(&self, routed: bool, insecure: bool, follow_redirects: bool) -> Arc<Client> {
        match (routed, insecure, follow_redirects) {
            (false, false, true) => self.clients.direct.load_full(),
            (false, false, false) => self.clients.direct_no_redirect.load_full(),
            (false, true, true) => self.clients.direct_insecure.load_full(),
            (false, true, false) => self.clients.direct_insecure_no_redirect.load_full(),
            (true, false, true) => self.clients.routed.load_full(),
            (true, false, false) => self.clients.routed_no_redirect.load_full(),
            (true, true, true) => self.clients.routed_insecure.load_full(),
            (true, true, false) => self.clients.routed_insecure_no_redirect.load_full(),
        }
    }

    pub async fn send(&self, spec: &HttpRequestSpec) -> Result<HttpResponseData, BackendError> {
        self.send_with_cancel(spec, None).await
    }

    pub async fn send_with_cancel(
        &self,
        spec: &HttpRequestSpec,
        request_id: Option<u64>,
    ) -> Result<HttpResponseData, BackendError> {
        let method = Method::from_bytes(spec.method.trim().as_bytes())
            .map_err(|err| BackendError::invalid_argument(format!("invalid HTTP method: {err}")))?;
        let client = if let Some(connect_ms) = spec
            .connect_timeout_ms
            .filter(|ms| *ms != DEFAULT_CONNECT_TIMEOUT.as_millis() as u64)
        {
            let ua = self.user_agent.load_full();
            let proxy = self.proxy.lock().ok().and_then(|g| g.clone());
            Arc::new(build_client(
                if spec.routed { proxy.as_ref() } else { None },
                spec.insecure,
                spec.follow_redirects,
                Duration::from_millis(connect_ms),
                &ua,
            )?)
        } else {
            self.client(spec.routed, spec.insecure, spec.follow_redirects)
        };
        let mut header_map = HeaderMap::new();
        for (k, v) in &spec.headers {
            let name = HeaderName::from_str(k.trim()).map_err(|err| {
                BackendError::invalid_argument(format!("invalid header name '{k}': {err}"))
            })?;
            let val = HeaderValue::from_str(v).map_err(|err| {
                BackendError::invalid_argument(format!("invalid header value for '{k}': {err}"))
            })?;
            header_map.insert(name, val);
        }
        let mut builder = client.request(method, &spec.url).headers(header_map);
        if let Some(timeout_ms) = spec.timeout_ms {
            builder = builder.timeout(Duration::from_millis(timeout_ms));
        }
        if let Some(body) = &spec.body {
            builder = builder.body(body.clone());
        }
        let cancel_pair = request_id.map(|id| self.register_cancel(id));
        let fut = async move {
            let resp = builder.send().await.map_err(map_reqwest_error)?;
            let status = resp.status();
            let reason = status.canonical_reason().unwrap_or("").to_string();
            let mut headers: BTreeMap<String, Vec<String>> = BTreeMap::new();
            for (name, val) in resp.headers() {
                if let Ok(text) = val.to_str() {
                    headers
                        .entry(name.as_str().to_ascii_lowercase())
                        .or_default()
                        .push(text.to_string());
                }
            }
            let body = resp.bytes().await.map_err(map_reqwest_error)?.to_vec();
            Ok(HttpResponseData {
                status: status.as_u16(),
                reason,
                headers,
                body,
            })
        };
        if let Some((_guard, rx)) = cancel_pair {
            tokio::select! {
                biased;
                _ = rx => Err(BackendError::new("http_cancelled", "request cancelled")),
                res = fut => res,
            }
        } else {
            fut.await
        }
    }

    pub async fn download_bytes(
        &self,
        raw_url: &str,
        routed: bool,
        insecure: bool,
        user_agent: Option<&str>,
    ) -> Result<HttpResponseData, BackendError> {
        let target = download_target(raw_url)?;
        let mut headers = target.headers;
        if let Some(ua) = user_agent.filter(|s| !s.is_empty()) {
            headers.insert(USER_AGENT.as_str().to_string(), ua.to_string());
        }
        let spec = HttpRequestSpec {
            method: "GET".to_string(),
            url: target.url,
            headers,
            body: None,
            timeout_ms: Some(DEFAULT_DOWNLOAD_TIMEOUT.as_millis() as u64),
            connect_timeout_ms: None,
            routed,
            insecure,
            follow_redirects: true,
        };
        self.send(&spec).await
    }

    pub async fn fetch_latest_github_release(
        &self,
        repository: &str,
    ) -> Result<serde_json::Value, BackendError> {
        let api_url = format!("https://api.github.com/repos/{repository}/releases/latest");
        let client = self.client(false, false, true);
        let api_res = client
            .get(&api_url)
            .header(USER_AGENT, DEFAULT_BROWSER_UA)
            .timeout(Duration::from_secs(20))
            .send()
            .await;
        if let Ok(resp) = api_res {
            if resp.status().is_success() {
                if let Ok(value) = resp.json::<serde_json::Value>().await {
                    if value.get("tag_name").and_then(|v| v.as_str()).is_some() {
                        return Ok(value);
                    }
                }
            }
        }
        let page_url = format!("https://github.com/{repository}/releases/latest");
        let nr_client = self.client(false, false, false);
        let resp = nr_client
            .get(&page_url)
            .header(USER_AGENT, DEFAULT_BROWSER_UA)
            .timeout(Duration::from_secs(20))
            .send()
            .await
            .map_err(map_reqwest_error)?;
        let status = resp.status().as_u16();
        if status >= 400 {
            return Err(BackendError::new(
                "http_status_error",
                format!("release redirect returned HTTP {status}"),
            ));
        }
        let location = resp
            .headers()
            .get(LOCATION)
            .and_then(|v| v.to_str().ok())
            .unwrap_or("");
        let tag = extract_release_tag_from_location(location).ok_or_else(|| {
            BackendError::new(
                "invalid_release_redirect",
                format!("no release tag in redirect location: {location}"),
            )
        })?;
        Ok(serde_json::json!({ "tag_name": tag }))
    }
}

pub fn map_reqwest_error(err: reqwest::Error) -> BackendError {
    if err.is_timeout() {
        return BackendError::new("http_timeout", err.to_string());
    }
    let mut chain = err.to_string().to_ascii_lowercase();
    let mut cursor = err.source();
    while let Some(source) = cursor {
        chain.push(' ');
        chain.push_str(&source.to_string().to_ascii_lowercase());
        cursor = source.source();
    }
    if chain.contains("failed to lookup")
        || chain.contains("dns error")
        || chain.contains("name or service not known")
        || chain.contains("no such host")
        || chain.contains("temporary failure in name resolution")
    {
        BackendError::new("http_host_lookup", err.to_string())
    } else if chain.contains("certificate")
        || chain.contains("tls")
        || chain.contains("ssl")
        || chain.contains("handshake")
    {
        BackendError::new("http_tls", err.to_string())
    } else if err.is_connect() {
        BackendError::new("http_connect_error", err.to_string())
    } else {
        BackendError::new("http_error", err.to_string())
    }
}

pub fn extract_release_tag_from_location(location: &str) -> Option<String> {
    let trimmed = location.trim();
    if trimmed.is_empty() {
        return None;
    }
    let parsed = Url::parse(trimmed)
        .or_else(|_| Url::parse("https://github.com").and_then(|base| base.join(trimmed)))
        .ok()?;
    let segments: Vec<&str> = parsed.path_segments()?.collect();
    let tag_pos = segments.iter().position(|&s| s == "tag")? + 1;
    let tag = segments.get(tag_pos)?.trim();
    if tag.is_empty() {
        None
    } else {
        Some(tag.to_string())
    }
}

pub fn percent_decode_lossy(input: &str) -> String {
    let bytes = input.as_bytes();
    let mut out = Vec::with_capacity(bytes.len());
    let mut i = 0;
    while i < bytes.len() {
        if bytes[i] == b'%' && i + 2 < bytes.len() {
            if let (Some(hi), Some(lo)) = (hex_val(bytes[i + 1]), hex_val(bytes[i + 2])) {
                out.push((hi << 4) | lo);
                i += 3;
                continue;
            }
            return input.to_string();
        }
        out.push(bytes[i]);
        i += 1;
    }
    String::from_utf8(out).unwrap_or_else(|_| input.to_string())
}

fn hex_val(byte: u8) -> Option<u8> {
    match byte {
        b'0'..=b'9' => Some(byte - b'0'),
        b'a'..=b'f' => Some(byte - b'a' + 10),
        b'A'..=b'F' => Some(byte - b'A' + 10),
        _ => None,
    }
}

pub fn download_target(raw_url: &str) -> Result<DownloadTarget, BackendError> {
    let mut uri = Url::parse(raw_url.trim())
        .map_err(|err| BackendError::invalid_argument(format!("invalid download URL: {err}")))?;
    let user = uri.username().to_string();
    let pass = uri.password().map(ToString::to_string);
    if user.is_empty() && pass.is_none() {
        return Ok(DownloadTarget {
            url: uri.to_string(),
            headers: BTreeMap::new(),
        });
    }
    let decoded_user = percent_decode_lossy(&user);
    let credentials = match pass {
        Some(p) => format!("{decoded_user}:{}", percent_decode_lossy(&p)),
        None => decoded_user,
    };
    let _ = uri.set_username("");
    let _ = uri.set_password(None);
    let encoded = base64::engine::general_purpose::STANDARD.encode(credentials.as_bytes());
    let mut headers = BTreeMap::new();
    headers.insert(
        AUTHORIZATION.as_str().to_string(),
        format!("Basic {encoded}"),
    );
    Ok(DownloadTarget {
        url: uri.to_string(),
        headers,
    })
}

pub fn parse_content_disposition_filename(disposition: &str) -> Option<String> {
    let mut star_value: Option<String> = None;
    let mut plain_value: Option<String> = None;
    for part in disposition.split(';').skip(1) {
        let trimmed = part.trim();
        let Some((raw_key, raw_val)) = trimmed.split_once('=') else {
            continue;
        };
        let key = raw_key.trim().to_ascii_lowercase();
        let value = raw_val.trim().trim_matches('"');
        if key == "filename*" {
            let mut pieces = value.splitn(2, "''");
            let _charset = pieces.next();
            if let Some(encoded) = pieces.next() {
                star_value = Some(percent_decode_lossy(encoded));
            }
        } else if key == "filename" {
            plain_value = Some(value.to_string());
        }
    }
    star_value.or(plain_value).filter(|s| !s.is_empty())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn download_target_moves_decoded_userinfo_to_basic_auth() {
        let target = download_target("https://user%40mail:p%3Ass@example.com/sub").unwrap();
        assert_eq!(target.url, "https://example.com/sub");
        assert_eq!(
            target.headers.get("authorization").map(String::as_str),
            Some("Basic dXNlckBtYWlsOnA6c3M=")
        );
    }

    #[test]
    fn parses_content_disposition_variants() {
        assert_eq!(
            parse_content_disposition_filename(
                "attachment; filename=\"fallback.yaml\"; filename*=UTF-8''my%20sub.yaml"
            )
            .as_deref(),
            Some("my sub.yaml")
        );
        assert_eq!(
            parse_content_disposition_filename("attachment; filename=\"plain.yaml\"").as_deref(),
            Some("plain.yaml")
        );
        assert_eq!(parse_content_disposition_filename("inline"), None);
    }

    #[test]
    fn extracts_release_tag_from_redirect() {
        assert_eq!(
            extract_release_tag_from_location("https://github.com/org/repo/releases/tag/v1.2.3")
                .as_deref(),
            Some("v1.2.3")
        );
        assert_eq!(
            extract_release_tag_from_location("/org/repo/releases/tag/v0.9.19").as_deref(),
            Some("v0.9.19")
        );
        assert_eq!(
            extract_release_tag_from_location("https://github.com/org/repo/releases"),
            None
        );
    }

    #[test]
    fn builds_http_hub_with_aws_lc_rs_provider() {
        ensure_tls_provider();
        let hub = HttpClientHub::new(None).unwrap();
        let _client = hub.client(false, false, true);
        let id = hub.next_request_id();
        assert!(id >= 1);
        let (_guard, mut rx) = hub.register_cancel(id);
        assert!(hub.cancel_request(id));
        assert!(rx.try_recv().is_ok());
        assert!(!hub.cancel_request(id));
        let early_id = hub.next_request_id();
        assert!(!hub.cancel_request(early_id));
        let (_early_guard, mut early_rx) = hub.register_cancel(early_id);
        assert!(early_rx.try_recv().is_ok());
    }
}
