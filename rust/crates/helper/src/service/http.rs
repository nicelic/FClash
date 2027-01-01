use std::future::Future;
use std::io;
use std::time::Duration;
use tokio::io::{AsyncBufReadExt, AsyncRead, AsyncReadExt, AsyncWrite, AsyncWriteExt, BufReader};

const MAX_REQUEST_LINE_BYTES: usize = 8192;
const MAX_HEADER_LINE_BYTES: usize = 8192;
const MAX_HEADERS: usize = 64;
const REQUEST_IO_TIMEOUT: Duration = Duration::from_secs(10);

pub const STATUS_OK: u16 = 200;
pub const STATUS_BAD_REQUEST: u16 = 400;
pub const STATUS_FORBIDDEN: u16 = 403;
pub const STATUS_NOT_FOUND: u16 = 404;
pub const STATUS_METHOD_NOT_ALLOWED: u16 = 405;
pub const STATUS_CONFLICT: u16 = 409;
pub const STATUS_LENGTH_REQUIRED: u16 = 411;
pub const STATUS_PAYLOAD_TOO_LARGE: u16 = 413;
pub const STATUS_INTERNAL_SERVER_ERROR: u16 = 500;

#[derive(Debug, Clone)]
pub struct HttpRequest {
    pub method: String,
    pub path: String,
    pub query: Option<String>,
    pub headers: Vec<(String, String)>,
    pub content_length: Option<u64>,
    pub chunked: bool,
    pub body: Vec<u8>,
}

impl HttpRequest {
    pub fn header(&self, name: &str) -> Option<&str> {
        self.headers
            .iter()
            .find(|(key, _)| key.eq_ignore_ascii_case(name))
            .map(|(_, value)| value.as_str())
    }

    #[cfg(test)]
    pub fn test(method: &str, target: &str) -> Self {
        let (path, query) = split_target(target);
        Self {
            method: method.to_string(),
            path,
            query,
            headers: Vec::new(),
            content_length: None,
            chunked: false,
            body: Vec::new(),
        }
    }

    #[cfg(test)]
    pub fn with_header(mut self, name: &str, value: &str) -> Self {
        self.headers
            .push((name.to_ascii_lowercase(), value.to_string()));
        self
    }

    #[cfg(test)]
    pub fn with_body(mut self, body: impl Into<Vec<u8>>) -> Self {
        let body = body.into();
        self.content_length = Some(body.len() as u64);
        self.body = body;
        self
    }
}

#[derive(Debug, Clone)]
pub struct HttpResponse {
    pub status: u16,
    pub headers: Vec<(&'static str, String)>,
    pub body: Vec<u8>,
}

impl HttpResponse {
    pub fn new(status: u16, body: Vec<u8>) -> Self {
        Self {
            status,
            headers: Vec::new(),
            body,
        }
    }

    pub fn text(status: u16, body: impl Into<String>) -> Self {
        Self::new(status, body.into().into_bytes())
    }

    pub fn with_header(mut self, name: &'static str, value: impl Into<String>) -> Self {
        self.headers.push((name, value.into()));
        self
    }

    pub fn status(&self) -> u16 {
        self.status
    }

    pub fn body(&self) -> &[u8] {
        &self.body
    }

    pub fn header(&self, name: &str) -> Option<&str> {
        self.headers
            .iter()
            .find(|(key, _)| key.eq_ignore_ascii_case(name))
            .map(|(_, value)| value.as_str())
    }
}

pub fn split_target(target: &str) -> (String, Option<String>) {
    match target.split_once('?') {
        Some((path, query)) => (path.to_string(), Some(query.to_string())),
        None => (target.to_string(), None),
    }
}

pub fn parse_query_params(query: Option<&str>) -> Option<Vec<(String, String)>> {
    let query = query?;
    if query.is_empty() {
        return None;
    }
    let mut out = Vec::new();
    for pair in query.split('&') {
        if pair.is_empty() {
            return None;
        }
        let (raw_key, raw_value) = pair.split_once('=')?;
        let key = percent_decode(raw_key)?;
        if key.is_empty() || out.iter().any(|(existing, _)| existing == &key) {
            return None;
        }
        let value = percent_decode(raw_value)?;
        out.push((key, value));
    }
    Some(out)
}

pub fn parse_single_query_param(query: Option<&str>, expected_key: &str) -> Option<String> {
    let params = parse_query_params(query)?;
    if params.len() != 1 || params[0].0 != expected_key {
        return None;
    }
    Some(params[0].1.clone())
}

fn percent_decode(input: &str) -> Option<String> {
    let bytes = input.as_bytes();
    let mut out = Vec::with_capacity(bytes.len());
    let mut idx = 0;
    while idx < bytes.len() {
        match bytes[idx] {
            b'+' => {
                out.push(b' ');
                idx += 1;
            }
            b'%' => {
                if idx + 2 >= bytes.len() {
                    return None;
                }
                let hi = hex_digit(bytes[idx + 1])?;
                let lo = hex_digit(bytes[idx + 2])?;
                out.push((hi << 4) | lo);
                idx += 3;
            }
            byte => {
                out.push(byte);
                idx += 1;
            }
        }
    }
    String::from_utf8(out).ok()
}

fn hex_digit(byte: u8) -> Option<u8> {
    match byte {
        b'0'..=b'9' => Some(byte - b'0'),
        b'a'..=b'f' => Some(byte - b'a' + 10),
        b'A'..=b'F' => Some(byte - b'A' + 10),
        _ => None,
    }
}

pub fn is_local_host(host: &str) -> bool {
    if host.is_empty()
        || host
            .bytes()
            .any(|b| b <= 0x20 || b == 0x7f || matches!(b, b'@' | b'/' | b'\\' | b'[' | b']'))
    {
        return false;
    }
    let host_part = match host.rsplit_once(':') {
        Some((name, port)) => {
            if port.is_empty() || port.parse::<u16>().is_err() {
                return false;
            }
            name
        }
        None => host,
    };
    ["127.0.0.1", "localhost", "FlClashHelperService"]
        .iter()
        .any(|allowed| host_part.eq_ignore_ascii_case(allowed))
}

fn reason_phrase(status: u16) -> &'static str {
    match status {
        STATUS_OK => "OK",
        STATUS_BAD_REQUEST => "Bad Request",
        STATUS_FORBIDDEN => "Forbidden",
        STATUS_NOT_FOUND => "Not Found",
        STATUS_METHOD_NOT_ALLOWED => "Method Not Allowed",
        STATUS_CONFLICT => "Conflict",
        STATUS_LENGTH_REQUIRED => "Length Required",
        STATUS_PAYLOAD_TOO_LARGE => "Payload Too Large",
        STATUS_INTERNAL_SERVER_ERROR => "Internal Server Error",
        _ => "Error",
    }
}

async fn read_line_limited<R: AsyncRead + Unpin>(
    reader: &mut BufReader<R>,
    max_bytes: usize,
) -> io::Result<Option<String>> {
    let mut raw = Vec::new();
    loop {
        let available = reader.fill_buf().await?;
        if available.is_empty() {
            if raw.is_empty() {
                return Ok(None);
            }
            return Err(io::Error::new(
                io::ErrorKind::UnexpectedEof,
                "truncated HTTP header line",
            ));
        }
        if let Some(pos) = available.iter().position(|&b| b == b'\n') {
            let take = pos + 1;
            if raw.len() + take > max_bytes {
                return Err(io::Error::new(
                    io::ErrorKind::InvalidData,
                    "HTTP header line too long",
                ));
            }
            raw.extend_from_slice(&available[..take]);
            reader.consume(take);
            break;
        }
        let len = available.len();
        if raw.len() + len > max_bytes {
            return Err(io::Error::new(
                io::ErrorKind::InvalidData,
                "HTTP header line too long",
            ));
        }
        raw.extend_from_slice(available);
        reader.consume(len);
    }
    if raw.ends_with(b"\n") {
        raw.pop();
    }
    if raw.ends_with(b"\r") {
        raw.pop();
    }
    String::from_utf8(raw)
        .map(Some)
        .map_err(|_| io::Error::new(io::ErrorKind::InvalidData, "non-UTF-8 HTTP header"))
}

fn is_header_token(byte: u8) -> bool {
    byte.is_ascii_alphanumeric()
        || matches!(
            byte,
            b'!' | b'#'
                | b'$'
                | b'%'
                | b'&'
                | b'\''
                | b'*'
                | b'+'
                | b'-'
                | b'.'
                | b'^'
                | b'_'
                | b'`'
                | b'|'
                | b'~'
        )
}

enum ParsedRequest {
    Eof,
    Request(HttpRequest),
    BadHeader,
}

async fn read_request_head<R: AsyncRead + Unpin>(
    reader: &mut BufReader<R>,
) -> io::Result<ParsedRequest> {
    let Some(request_line) = read_line_limited(reader, MAX_REQUEST_LINE_BYTES).await? else {
        return Ok(ParsedRequest::Eof);
    };
    let mut parts = request_line.split(' ');
    let (Some(method), Some(target), Some(version), None) =
        (parts.next(), parts.next(), parts.next(), parts.next())
    else {
        return Ok(ParsedRequest::BadHeader);
    };
    if method.is_empty() || !target.starts_with('/') || !matches!(version, "HTTP/1.0" | "HTTP/1.1")
    {
        return Ok(ParsedRequest::BadHeader);
    }

    if target.bytes().any(|b| b <= 0x20 || b == 0x7f) {
        return Ok(ParsedRequest::BadHeader);
    }

    let mut headers = Vec::new();
    let mut content_length: Option<u64> = None;
    let mut has_host = false;
    let mut chunked = false;
    loop {
        if headers.len() >= MAX_HEADERS {
            return Ok(ParsedRequest::BadHeader);
        }
        let Some(line) = read_line_limited(reader, MAX_HEADER_LINE_BYTES).await? else {
            return Ok(ParsedRequest::BadHeader);
        };
        if line.is_empty() {
            break;
        }
        let Some((raw_name, raw_value)) = line.split_once(':') else {
            return Ok(ParsedRequest::BadHeader);
        };
        let name = raw_name.trim_matches(|c: char| c == ' ' || c == '\t');
        if name.is_empty() || name.len() != raw_name.len() || !name.bytes().all(is_header_token) {
            return Ok(ParsedRequest::BadHeader);
        }
        let value = raw_value.trim_matches(|c: char| c == ' ' || c == '\t');
        if value.bytes().any(|b| (b < 0x20 && b != b'\t') || b == 0x7f) {
            return Ok(ParsedRequest::BadHeader);
        }
        let lower = name.to_ascii_lowercase();
        if lower == "host" {
            if has_host {
                return Ok(ParsedRequest::BadHeader);
            }
            has_host = true;
        } else if lower == "content-length" {
            if value.is_empty() || !value.bytes().all(|b| b.is_ascii_digit()) {
                return Ok(ParsedRequest::BadHeader);
            }
            let Ok(parsed) = value.parse::<u64>() else {
                return Ok(ParsedRequest::BadHeader);
            };
            if content_length.is_some_and(|prev| prev != parsed) {
                return Ok(ParsedRequest::BadHeader);
            }
            content_length = Some(parsed);
        } else if lower == "transfer-encoding" {
            chunked = true;
        }
        headers.push((lower, value.to_string()));
    }

    let (path, query) = split_target(target);
    Ok(ParsedRequest::Request(HttpRequest {
        method: method.to_string(),
        path,
        query,
        headers,
        content_length,
        chunked,
        body: Vec::new(),
    }))
}

async fn write_response<W: AsyncWrite + Unpin>(
    writer: &mut W,
    response: &HttpResponse,
) -> io::Result<()> {
    let mut head = String::with_capacity(128 + response.headers.len() * 32);
    head.push_str("HTTP/1.1 ");
    head.push_str(&response.status.to_string());
    head.push(' ');
    head.push_str(reason_phrase(response.status));
    head.push_str("\r\nContent-Length: ");
    head.push_str(&response.body.len().to_string());
    head.push_str("\r\n");
    let mut has_connection = false;
    for (name, value) in &response.headers {
        if name.eq_ignore_ascii_case("content-length") {
            continue;
        }
        if name.eq_ignore_ascii_case("connection") {
            has_connection = true;
        }
        head.push_str(name);
        head.push_str(": ");
        head.push_str(value);
        head.push_str("\r\n");
    }
    if !has_connection {
        head.push_str("Connection: close\r\n");
    }
    head.push_str("\r\n");
    writer.write_all(head.as_bytes()).await?;
    writer.write_all(&response.body).await?;
    writer.flush().await
}

pub async fn serve_stream<S, F, Fut>(stream: S, max_body_bytes: u64, handle: F)
where
    S: AsyncRead + AsyncWrite + Unpin,
    F: FnOnce(HttpRequest) -> Fut,
    Fut: Future<Output = HttpResponse>,
{
    let (read_half, mut write_half) = tokio::io::split(stream);
    let mut reader = BufReader::new(read_half);
    let head = tokio::time::timeout(REQUEST_IO_TIMEOUT, read_request_head(&mut reader)).await;
    let mut request = match head {
        Ok(Ok(ParsedRequest::Request(req))) => req,
        Ok(Ok(ParsedRequest::BadHeader)) => {
            let response = HttpResponse::text(STATUS_BAD_REQUEST, "invalid HTTP request");
            let _ = tokio::time::timeout(
                REQUEST_IO_TIMEOUT,
                write_response(&mut write_half, &response),
            )
            .await;
            return;
        }
        _ => return,
    };

    if request.method == "POST"
        && !request.chunked
        && request.header("origin").is_none()
        && request.header("host").is_none_or(is_local_host)
    {
        if let Some(len) = request.content_length {
            if len > 0 && len <= max_body_bytes {
                let mut body = vec![0u8; len as usize];
                let read =
                    tokio::time::timeout(REQUEST_IO_TIMEOUT, reader.read_exact(&mut body)).await;
                if !matches!(read, Ok(Ok(_))) {
                    let response = HttpResponse::text(STATUS_BAD_REQUEST, "truncated request body");
                    let _ = tokio::time::timeout(
                        REQUEST_IO_TIMEOUT,
                        write_response(&mut write_half, &response),
                    )
                    .await;
                    return;
                }
                request.body = body;
            }
        }
    }

    let response = handle(request).await;
    let _ = tokio::time::timeout(
        REQUEST_IO_TIMEOUT,
        write_response(&mut write_half, &response),
    )
    .await;
}

pub fn new_runtime() -> io::Result<tokio::runtime::Runtime> {
    tokio::runtime::Builder::new_current_thread()
        .enable_all()
        .build()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn validates_local_hosts_and_single_query_param() {
        assert!(is_local_host("127.0.0.1"));
        assert!(is_local_host("localhost:47890"));
        assert!(is_local_host("FlClashHelperService"));
        assert!(!is_local_host("evil.example"));
        assert!(!is_local_host("127.0.0.1@evil.example"));
        assert!(!is_local_host("[::1]:80"));
        assert_eq!(
            parse_single_query_param(Some("coreSha256=ab%20cd"), "coreSha256").as_deref(),
            Some("ab cd")
        );
        assert!(parse_single_query_param(Some("coreSha256=a&x=1"), "coreSha256").is_none());
        assert_eq!(
            parse_query_params(Some("concordSha256=aa&concordTsnetSha256=bb")).unwrap(),
            vec![
                ("concordSha256".to_string(), "aa".to_string()),
                ("concordTsnetSha256".to_string(), "bb".to_string()),
            ]
        );
        assert!(parse_query_params(Some("a=1&a=2")).is_none());
        assert!(parse_query_params(Some("a=1&")).is_none());
        assert!(parse_query_params(Some("=1")).is_none());
    }

    #[tokio::test]
    async fn serve_stream_parses_post_and_rejects_bad_headers() {
        let (client, server) = tokio::io::duplex(4096);
        let task = tokio::spawn(serve_stream(server, 64, |req| async move {
            HttpResponse::text(STATUS_OK, String::from_utf8_lossy(&req.body).into_owned())
        }));
        let (read, mut write) = tokio::io::split(client);
        write
            .write_all(b"POST /start HTTP/1.1\r\nHost: 127.0.0.1\r\nContent-Length: 4\r\n\r\nping")
            .await
            .unwrap();
        write.shutdown().await.unwrap();
        let mut resp = String::new();
        BufReader::new(read)
            .read_to_string(&mut resp)
            .await
            .unwrap();
        task.await.unwrap();
        assert!(resp.starts_with("HTTP/1.1 200 OK\r\n"));
        assert!(resp.ends_with("\r\n\r\nping"));
    }

    #[tokio::test]
    async fn serve_stream_rejects_smuggling_headers() {
        for raw in [
            b"POST /start HTTP/1.1\r\nHost: 127.0.0.1\r\nContent-Length: +4\r\n\r\nping".as_slice(),
            b"POST /start HTTP/1.1\r\nHost: 127.0.0.1\r\nHost: localhost\r\n\r\n".as_slice(),
            b"GET /ping?coreSha256=a HTTP/1.1\r\nBad Header: 1\r\nHost: 127.0.0.1\r\n\r\n"
                .as_slice(),
        ] {
            let (client, server) = tokio::io::duplex(4096);
            let task = tokio::spawn(serve_stream(server, 64, |_| async {
                HttpResponse::text(STATUS_OK, "unexpected")
            }));
            let (read, mut write) = tokio::io::split(client);
            write.write_all(raw).await.unwrap();
            write.shutdown().await.unwrap();
            let mut resp = String::new();
            BufReader::new(read)
                .read_to_string(&mut resp)
                .await
                .unwrap();
            task.await.unwrap();
            assert!(
                resp.starts_with("HTTP/1.1 400 Bad Request\r\n"),
                "unexpected response: {resp}"
            );
        }

        let (client, server) = tokio::io::duplex(4096);
        let task = tokio::spawn(serve_stream(server, 64, |req| async move {
            assert!(req.chunked);
            HttpResponse::text(STATUS_LENGTH_REQUIRED, "chunked rejected")
        }));
        let (read, mut write) = tokio::io::split(client);
        write
            .write_all(
                b"POST /start HTTP/1.1\r\nHost: 127.0.0.1\r\nTransfer-Encoding: gzip\r\n\r\n",
            )
            .await
            .unwrap();
        write.shutdown().await.unwrap();
        let mut resp = String::new();
        BufReader::new(read)
            .read_to_string(&mut resp)
            .await
            .unwrap();
        task.await.unwrap();
        assert!(resp.starts_with("HTTP/1.1 411 Length Required\r\n"));
    }
}
