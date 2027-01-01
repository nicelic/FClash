use crate::http_hub::{map_reqwest_error, HttpClientHub};
use base64::Engine as _;
use fc_types::BackendError;
use md5::{Digest, Md5};
use reqwest::header::{
    HeaderMap, HeaderValue, AUTHORIZATION, CONTENT_LENGTH, CONTENT_TYPE, LOCATION, WWW_AUTHENTICATE,
};
use reqwest::{Method, Url};
use serde::{Deserialize, Serialize};
use std::sync::atomic::{AtomicU64, Ordering};
use std::time::Duration;
use tokio::sync::Mutex;

const MAX_REDIRECTS: usize = 5;
const WEBDAV_TIMEOUT: Duration = Duration::from_secs(60);
static CNONCE_FALLBACK_COUNTER: AtomicU64 = AtomicU64::new(1);

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct WebDavReply {
    pub status: u16,
    pub body: Vec<u8>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct WebDavErrorInfo {
    pub method: String,
    pub path: String,
    pub status_code: Option<u16>,
    pub reason_phrase: Option<String>,
}

#[derive(Debug, Clone, PartialEq, Eq)]
struct DigestChallenge {
    realm: String,
    nonce: String,
    qop: Option<String>,
    opaque: Option<String>,
    algorithm: Option<String>,
}

fn md5_hex(data: &[u8]) -> String {
    let digest = Md5::digest(data);
    let mut out = String::with_capacity(32);
    const HEX: &[u8; 16] = b"0123456789abcdef";
    for byte in digest {
        out.push(HEX[(byte >> 4) as usize] as char);
        out.push(HEX[(byte & 0x0f) as usize] as char);
    }
    out
}

fn random_cnonce() -> String {
    let mut bytes = [0u8; 8];
    if getrandom::getrandom(&mut bytes).is_err() {
        let nanos = std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .map(|d| d.as_nanos() as u64)
            .unwrap_or(0);
        let seq = CNONCE_FALLBACK_COUNTER.fetch_add(1, Ordering::Relaxed);
        bytes = (nanos ^ seq.rotate_left(17)).to_le_bytes();
    }
    let mut out = String::with_capacity(16);
    const HEX: &[u8; 16] = b"0123456789abcdef";
    for byte in bytes {
        out.push(HEX[(byte >> 4) as usize] as char);
        out.push(HEX[(byte & 0x0f) as usize] as char);
    }
    out
}

fn find_digest_params(header: &str) -> Option<&str> {
    let bytes = header.as_bytes();
    let mut i = 0;
    let mut in_quotes = false;
    let mut at_scheme_start = true;
    while i < bytes.len() {
        let b = bytes[i];
        if in_quotes {
            if b == b'\\' && i + 1 < bytes.len() {
                i += 2;
                continue;
            }
            if b == b'"' {
                in_quotes = false;
            }
            i += 1;
            continue;
        }
        if b == b'"' {
            in_quotes = true;
            at_scheme_start = false;
            i += 1;
            continue;
        }
        if b == b',' {
            at_scheme_start = true;
            i += 1;
            continue;
        }
        if b.is_ascii_whitespace() {
            i += 1;
            continue;
        }
        if at_scheme_start
            && i + 6 <= bytes.len()
            && bytes[i..i + 6].eq_ignore_ascii_case(b"digest")
        {
            let next_ok = i + 6 == bytes.len() || bytes[i + 6].is_ascii_whitespace();
            if next_ok {
                return Some(&header[i + 6..]);
            }
        }
        at_scheme_start = false;
        i += 1;
    }
    None
}

impl DigestChallenge {
    fn parse(header: &str) -> Option<Self> {
        let rest = find_digest_params(header)?;
        let mut realm = String::new();
        let mut nonce: Option<String> = None;
        let mut qop_raw: Option<String> = None;
        let mut opaque: Option<String> = None;
        let mut algorithm: Option<String> = None;

        for (k, v) in parse_digest_params(rest) {
            match k.as_str() {
                "realm" => realm = v,
                "nonce" => nonce = Some(v),
                "qop" => qop_raw = Some(v),
                "opaque" => opaque = Some(v),
                "algorithm" => algorithm = Some(v),
                _ => {}
            }
        }
        let nonce = nonce?;
        if let Some(ref alg) = algorithm {
            if !alg.eq_ignore_ascii_case("MD5") {
                return None;
            }
        }
        let qop = qop_raw.and_then(|raw| {
            raw.split(',')
                .map(|item| item.trim().to_ascii_lowercase())
                .any(|item| item == "auth")
                .then(|| "auth".to_string())
        });
        Some(Self {
            realm,
            nonce,
            qop,
            opaque,
            algorithm,
        })
    }

    fn authorize(
        &self,
        user: &str,
        password: &str,
        method: &str,
        uri: &Url,
        nonce_count: u32,
    ) -> String {
        let path = match uri.query() {
            Some(q) => format!("{}?{q}", uri.path()),
            None => uri.path().to_string(),
        };
        let ha1 = md5_hex(format!("{user}:{}:{password}", self.realm).as_bytes());
        let ha2 = md5_hex(format!("{method}:{path}").as_bytes());
        let count = format!("{nonce_count:08x}");
        let cnonce = random_cnonce();
        let response = match self.qop.as_deref() {
            None => md5_hex(format!("{ha1}:{}:{ha2}", self.nonce).as_bytes()),
            Some(qop) => {
                md5_hex(format!("{ha1}:{}:{count}:{cnonce}:{qop}:{ha2}", self.nonce).as_bytes())
            }
        };
        let mut parts = vec![
            format!("username=\"{user}\""),
            format!("realm=\"{}\"", self.realm),
            format!("nonce=\"{}\"", self.nonce),
            format!("uri=\"{path}\""),
            format!("response=\"{response}\""),
        ];
        if let Some(ref alg) = self.algorithm {
            parts.push(format!("algorithm={alg}"));
        }
        if let Some(ref opq) = self.opaque {
            parts.push(format!("opaque=\"{opq}\""));
        }
        if let Some(ref qop) = self.qop {
            parts.push(format!("qop={qop}"));
            parts.push(format!("nc={count}"));
            parts.push(format!("cnonce=\"{cnonce}\""));
        }
        format!("Digest {}", parts.join(", "))
    }
}

fn parse_digest_params(input: &str) -> Vec<(String, String)> {
    let mut out = Vec::new();
    let bytes = input.as_bytes();
    let mut i = 0;
    while i < bytes.len() {
        while i < bytes.len() && (bytes[i].is_ascii_whitespace() || bytes[i] == b',') {
            i += 1;
        }
        let key_start = i;
        while i < bytes.len() && (bytes[i].is_ascii_alphanumeric() || bytes[i] == b'_') {
            i += 1;
        }
        if i == key_start {
            i += 1;
            continue;
        }
        let key = input[key_start..i].to_ascii_lowercase();
        while i < bytes.len() && bytes[i].is_ascii_whitespace() {
            i += 1;
        }
        if i >= bytes.len() || bytes[i] != b'=' {
            continue;
        }
        i += 1;
        while i < bytes.len() && bytes[i].is_ascii_whitespace() {
            i += 1;
        }
        let value = if i < bytes.len() && bytes[i] == b'"' {
            i += 1;
            let val_start = i;
            while i < bytes.len() && bytes[i] != b'"' {
                i += 1;
            }
            let v = input[val_start..i].to_string();
            if i < bytes.len() {
                i += 1;
            }
            v
        } else {
            let val_start = i;
            while i < bytes.len() && !bytes[i].is_ascii_whitespace() && bytes[i] != b',' {
                i += 1;
            }
            input[val_start..i].to_string()
        };
        out.push((key, value));
    }
    out
}

fn effective_port(url: &Url) -> Option<u16> {
    url.port_or_known_default()
}

fn same_origin(a: &Url, b: &Url) -> bool {
    a.scheme() == b.scheme()
        && a.host_str() == b.host_str()
        && effective_port(a) == effective_port(b)
}

#[derive(Default)]
struct DigestState {
    challenge: Option<DigestChallenge>,
    nonce_count: u32,
}

pub struct WebDavClient {
    base: Url,
    user: String,
    password: String,
    routed: bool,
    insecure: bool,
    state: Mutex<DigestState>,
}

impl WebDavClient {
    pub fn new(
        base_uri: &str,
        user: String,
        password: String,
        routed: bool,
        insecure: bool,
    ) -> Result<Self, BackendError> {
        let base = Url::parse(base_uri.trim())
            .map_err(|err| BackendError::invalid_argument(format!("invalid WebDAV URI: {err}")))?;
        Ok(Self {
            base,
            user,
            password,
            routed,
            insecure,
            state: Mutex::new(DigestState::default()),
        })
    }

    pub fn resolve(&self, path: &str, collection: bool) -> Result<Url, BackendError> {
        let mut out = self.base.clone();
        let mut segments: Vec<&str> = self
            .base
            .path_segments()
            .map(|iter| iter.filter(|s| !s.is_empty()).collect())
            .unwrap_or_default();
        for seg in path.split('/').filter(|s| !s.is_empty()) {
            segments.push(seg);
        }
        let mut joined = segments.join("/");
        if !joined.is_empty() {
            joined.insert(0, '/');
        } else {
            joined.push('/');
        }
        if collection && !joined.ends_with('/') {
            joined.push('/');
        }
        out.set_path(&joined);
        out.set_query(None);
        out.set_fragment(None);
        Ok(out)
    }

    pub async fn options(
        &self,
        hub: &HttpClientHub,
        path: &str,
    ) -> Result<WebDavReply, BackendError> {
        self.send(hub, "OPTIONS", path, true, None, &[200, 204])
            .await
    }

    pub async fn mkcol(
        &self,
        hub: &HttpClientHub,
        path: &str,
    ) -> Result<WebDavReply, BackendError> {
        self.send(hub, "MKCOL", path, true, None, &[200, 201, 204, 405])
            .await
    }

    pub async fn put(
        &self,
        hub: &HttpClientHub,
        path: &str,
        bytes: Vec<u8>,
    ) -> Result<WebDavReply, BackendError> {
        self.send(hub, "PUT", path, false, Some(bytes), &[200, 201, 204])
            .await
    }

    pub async fn get(&self, hub: &HttpClientHub, path: &str) -> Result<WebDavReply, BackendError> {
        self.send(hub, "GET", path, false, None, &[200]).await
    }

    pub async fn execute(
        &self,
        hub: &HttpClientHub,
        method_str: &str,
        path: &str,
        body: Option<Vec<u8>>,
    ) -> Result<WebDavReply, BackendError> {
        match method_str.to_ascii_uppercase().as_str() {
            "OPTIONS" => self.options(hub, path).await,
            "MKCOL" => self.mkcol(hub, path).await,
            "PUT" => self.put(hub, path, body.unwrap_or_default()).await,
            "GET" => self.get(hub, path).await,
            other => Err(BackendError::invalid_argument(format!(
                "unsupported WebDAV method: {other}"
            ))),
        }
    }

    async fn send(
        &self,
        hub: &HttpClientHub,
        method_str: &str,
        path: &str,
        collection: bool,
        body: Option<Vec<u8>>,
        accept: &[u16],
    ) -> Result<WebDavReply, BackendError> {
        let method = Method::from_bytes(method_str.as_bytes())
            .map_err(|err| BackendError::invalid_argument(format!("invalid DAV method: {err}")))?;
        let origin = self.resolve(path, collection)?;
        let mut uri = origin.clone();
        let mut retried_auth = false;
        let client = hub.client(self.routed, self.insecure, false);

        for redirects in 0..=MAX_REDIRECTS {
            let mut headers = HeaderMap::new();
            if let Some(ref payload) = body {
                headers.insert(
                    CONTENT_TYPE,
                    HeaderValue::from_static("application/octet-stream"),
                );
                if let Ok(len_val) = HeaderValue::from_str(&payload.len().to_string()) {
                    headers.insert(CONTENT_LENGTH, len_val);
                }
            }
            if let Some(auth_val) = self.authorization_header(method_str, &uri, &origin).await {
                if let Ok(val) = HeaderValue::from_str(&auth_val) {
                    headers.insert(AUTHORIZATION, val);
                }
            }
            let mut builder = client
                .request(method.clone(), uri.clone())
                .headers(headers)
                .timeout(WEBDAV_TIMEOUT);
            if let Some(ref payload) = body {
                builder = builder.body(payload.clone());
            }
            let resp = builder.send().await.map_err(map_reqwest_error)?;
            let status = resp.status();
            let code = status.as_u16();
            if accept.contains(&code) {
                let bytes = resp.bytes().await.map_err(map_reqwest_error)?;
                return Ok(WebDavReply {
                    status: code,
                    body: bytes.to_vec(),
                });
            }
            if code == 401
                && !retried_auth
                && same_origin(&uri, &origin)
                && self.adopt_challenge(resp.headers()).await
            {
                retried_auth = true;
                continue;
            }
            if matches!(code, 301 | 302 | 303 | 307 | 308) && redirects < MAX_REDIRECTS {
                if let Some(location) = resp.headers().get(LOCATION).and_then(|v| v.to_str().ok()) {
                    if !location.is_empty() {
                        if let Ok(next_uri) = uri.join(location) {
                            uri = next_uri;
                            continue;
                        }
                    }
                }
            }
            let reason = status.canonical_reason().unwrap_or("");
            let detail = if reason.is_empty() {
                code.to_string()
            } else {
                format!("{code} {reason}")
            };
            return Err(BackendError::new(
                format!("webdav_status_{code}"),
                format!("WebDAV {method_str} {path} failed: {detail}"),
            ));
        }
        Err(BackendError::new(
            "webdav_redirect_limit",
            format!("WebDAV {method_str} {path} exceeded redirect limit"),
        ))
    }

    async fn adopt_challenge(&self, headers: &HeaderMap) -> bool {
        for raw in headers.get_all(WWW_AUTHENTICATE) {
            if let Ok(text) = raw.to_str() {
                if let Some(challenge) = DigestChallenge::parse(text) {
                    let mut guard = self.state.lock().await;
                    guard.challenge = Some(challenge);
                    guard.nonce_count = 0;
                    return true;
                }
            }
        }
        false
    }

    async fn authorization_header(&self, method: &str, uri: &Url, origin: &Url) -> Option<String> {
        if !same_origin(uri, origin) {
            return None;
        }
        if self.user.is_empty() && self.password.is_empty() {
            return None;
        }
        let mut guard = self.state.lock().await;
        let state = &mut *guard;
        if let Some(challenge) = state.challenge.as_ref() {
            state.nonce_count = state.nonce_count.wrapping_add(1);
            Some(challenge.authorize(&self.user, &self.password, method, uri, state.nonce_count))
        } else {
            let encoded = base64::engine::general_purpose::STANDARD
                .encode(format!("{}:{}", self.user, self.password).as_bytes());
            Some(format!("Basic {encoded}"))
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::sync::{Arc, Mutex as StdMutex};
    use tokio::io::{AsyncReadExt, AsyncWriteExt};
    use tokio::net::TcpListener;

    async fn read_request(stream: &mut tokio::net::TcpStream) -> (String, String, String) {
        let mut buf = vec![0u8; 4096];
        let n = stream.read(&mut buf).await.unwrap();
        let raw = String::from_utf8_lossy(&buf[..n]).to_string();
        let first = raw.lines().next().unwrap_or("").to_string();
        let mut parts = first.split_whitespace();
        let method = parts.next().unwrap_or("").to_string();
        let path = parts.next().unwrap_or("").to_string();
        (method, path, raw)
    }

    #[test]
    fn digest_challenge_parses_and_authorizes_md5_qop_auth() {
        let ch = DigestChallenge::parse(
            r#"Digest realm="dav", nonce="abc123", qop="auth, auth-int", opaque="xyz", algorithm=MD5"#,
        )
        .unwrap();
        assert_eq!(ch.realm, "dav");
        assert_eq!(ch.nonce, "abc123");
        assert_eq!(ch.qop.as_deref(), Some("auth"));
        assert_eq!(ch.opaque.as_deref(), Some("xyz"));
        let uri = Url::parse("http://127.0.0.1:8080/FlClash/backup.zip").unwrap();
        let header = ch.authorize("alice", "secret", "PUT", &uri, 1);
        assert!(header.starts_with("Digest "));
        assert!(header.contains(r#"username="alice""#));
        assert!(header.contains("qop=auth"));
        assert!(header.contains("nc=00000001"));
        assert!(DigestChallenge::parse(r#"Basic realm="Digest Auth, nonce=fake""#).is_none());
        assert!(
            DigestChallenge::parse(r#"Basic realm="a", Digest realm="dav", nonce="n2""#).is_some()
        );
    }

    #[tokio::test]
    async fn mkcol_treats_405_as_success_and_retries_digest_401() {
        let listener = TcpListener::bind("127.0.0.1:0").await.unwrap();
        let addr = listener.local_addr().unwrap();
        let seen_auth = Arc::new(StdMutex::new(Vec::<String>::new()));
        let seen_clone = Arc::clone(&seen_auth);

        let server = tokio::spawn(async move {
            let (mut s1, _) = listener.accept().await.unwrap();
            let (m1, _, raw1) = read_request(&mut s1).await;
            assert_eq!(m1, "MKCOL");
            seen_clone.lock().unwrap().push(raw1);
            s1.write_all(
                b"HTTP/1.1 401 Unauthorized\r\nWWW-Authenticate: Digest realm=\"dav\", nonce=\"n1\", qop=\"auth\"\r\nConnection: close\r\nContent-Length: 0\r\n\r\n",
            )
            .await
            .unwrap();

            let (mut s2, _) = listener.accept().await.unwrap();
            let (m2, _, raw2) = read_request(&mut s2).await;
            assert_eq!(m2, "MKCOL");
            seen_clone.lock().unwrap().push(raw2);
            s2.write_all(b"HTTP/1.1 405 Method Not Allowed\r\nContent-Length: 0\r\n\r\n")
                .await
                .unwrap();
        });

        let hub = HttpClientHub::new(None).unwrap();
        let dav = WebDavClient::new(
            &format!("http://{addr}/dav"),
            "alice".to_string(),
            "secret".to_string(),
            false,
            false,
        )
        .unwrap();
        dav.mkcol(&hub, "FlClash").await.unwrap();
        server.await.unwrap();

        let logs = seen_auth.lock().unwrap();
        assert!(logs[0]
            .to_ascii_lowercase()
            .contains("authorization: basic"));
        assert!(logs[1]
            .to_ascii_lowercase()
            .contains("authorization: digest"));
    }

    #[tokio::test]
    async fn put_redirect_preserves_method_and_strips_cross_origin_auth() {
        let origin = TcpListener::bind("127.0.0.1:0").await.unwrap();
        let origin_addr = origin.local_addr().unwrap();
        let target = TcpListener::bind("127.0.0.1:0").await.unwrap();
        let target_addr = target.local_addr().unwrap();

        let s_origin = tokio::spawn(async move {
            let (mut s, _) = origin.accept().await.unwrap();
            let (m, _, raw) = read_request(&mut s).await;
            assert_eq!(m, "PUT");
            assert!(raw.to_ascii_lowercase().contains("authorization: basic"));
            let resp = format!(
                "HTTP/1.1 307 Temporary Redirect\r\nLocation: http://{target_addr}/upload\r\nContent-Length: 0\r\n\r\n"
            );
            s.write_all(resp.as_bytes()).await.unwrap();
        });

        let s_target = tokio::spawn(async move {
            let (mut s, _) = target.accept().await.unwrap();
            let (m, path, raw) = read_request(&mut s).await;
            assert_eq!(m, "PUT");
            assert_eq!(path, "/upload");
            assert!(!raw.to_ascii_lowercase().contains("authorization:"));
            s.write_all(b"HTTP/1.1 201 Created\r\nContent-Length: 0\r\n\r\n")
                .await
                .unwrap();
        });

        let hub = HttpClientHub::new(None).unwrap();
        let dav = WebDavClient::new(
            &format!("http://{origin_addr}/dav"),
            "alice".to_string(),
            "secret".to_string(),
            false,
            false,
        )
        .unwrap();
        dav.put(&hub, "backup.zip", b"abc".to_vec()).await.unwrap();
        s_origin.await.unwrap();
        s_target.await.unwrap();
    }
}
