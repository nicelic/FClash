use serde::Serialize;
use std::collections::{HashMap, HashSet};
use std::path::Path;

#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct NodeServerExtractResult {
    pub provider_paths: Vec<String>,
    pub servers: HashMap<String, String>,
}

fn find_closing_quote(bytes: &[u8], quote: u8) -> Option<usize> {
    let mut i = 1usize;
    while i < bytes.len() {
        if quote == b'"' && bytes[i] == b'\\' {
            i += if i + 1 < bytes.len() { 2 } else { 1 };
            continue;
        }
        if bytes[i] == quote {
            if quote == b'\'' && i + 1 < bytes.len() && bytes[i + 1] == b'\'' {
                i += 2;
                continue;
            }
            return Some(i);
        }
        i += 1;
    }
    None
}

fn unquote(raw: &str) -> String {
    let mut s = raw.trim();
    if s.starts_with('#') {
        return String::new();
    }
    let bytes = s.as_bytes();
    let search_from = if bytes.first().is_some_and(|&b| b == b'\'' || b == b'"') {
        find_closing_quote(bytes, bytes[0]).map_or(0, |end| end + 1)
    } else {
        0
    };
    if let Some(rel) = s[search_from..].find(" #") {
        s = s[..search_from + rel].trim_end();
    }
    let bytes = s.as_bytes();
    if bytes.len() >= 2
        && (bytes[0] == b'\'' || bytes[0] == b'"')
        && find_closing_quote(bytes, bytes[0]) == Some(bytes.len() - 1)
    {
        let inner = &s[1..s.len() - 1];
        if bytes[0] == b'\'' {
            return inner.replace("''", "'");
        }
        return unescape_double_quoted(inner);
    }
    s.to_string()
}

fn unescape_double_quoted(inner: &str) -> String {
    let mut out = String::with_capacity(inner.len());
    let mut chars = inner.chars();
    while let Some(ch) = chars.next() {
        if ch == '\\' {
            match chars.next() {
                Some('"') => out.push('"'),
                Some('\\') => out.push('\\'),
                Some('n') => out.push('\n'),
                Some('r') => out.push('\r'),
                Some('t') => out.push('\t'),
                Some(other) => {
                    out.push('\\');
                    out.push(other);
                }
                None => out.push('\\'),
            }
        } else {
            out.push(ch);
        }
    }
    out
}

fn join_server_port(server: &str, port: &str, ports: &str) -> String {
    let p = if !port.is_empty() && port != "0" {
        port
    } else {
        ports
    };
    if p.is_empty() {
        return server.to_string();
    }
    if server.contains(':') && !server.starts_with('[') {
        format!("[{server}]:{p}")
    } else {
        format!("{server}:{p}")
    }
}

fn split_flow_entries(line: &str) -> Option<Vec<(String, String)>> {
    let rest = line.trim();
    if !rest.starts_with('{') {
        return None;
    }
    let bytes = rest.as_bytes();
    let mut depth = 0usize;
    let mut in_single = false;
    let mut in_double = false;
    let mut end = None;
    let mut i = 0usize;
    while i < bytes.len() {
        if in_double && bytes[i] == b'\\' {
            i += if i + 1 < bytes.len() { 2 } else { 1 };
            continue;
        }
        match bytes[i] {
            b'\'' if !in_double => in_single = !in_single,
            b'"' if !in_single => in_double = !in_double,
            b'{' if !in_single && !in_double => depth += 1,
            b'}' if !in_single && !in_double => {
                depth = depth.saturating_sub(1);
                if depth == 0 {
                    end = Some(i);
                    break;
                }
            }
            _ => {}
        }
        i += 1;
    }
    let end = end?;
    let body = &rest[1..end];
    let mut pairs = Vec::new();
    let b = body.as_bytes();
    let mut start = 0usize;
    let mut bd = 0usize;
    let mut kd = 0usize;
    in_single = false;
    in_double = false;
    i = 0;
    while i <= b.len() {
        let is_sep =
            i == b.len() || (b[i] == b',' && !in_single && !in_double && bd == 0 && kd == 0);
        if i < b.len() {
            if in_double && b[i] == b'\\' {
                i += if i + 1 < b.len() { 2 } else { 1 };
                continue;
            }
            match b[i] {
                b'\'' if !in_double => in_single = !in_single,
                b'"' if !in_single => in_double = !in_double,
                b'{' if !in_single && !in_double => bd += 1,
                b'}' if !in_single && !in_double => bd = bd.saturating_sub(1),
                b'[' if !in_single && !in_double => kd += 1,
                b']' if !in_single && !in_double => kd = kd.saturating_sub(1),
                _ => {}
            }
        }
        if is_sep {
            let part = body[start..i].trim();
            start = i + 1;
            if let Some((k, v)) = part.split_once(':') {
                pairs.push((unquote(k), unquote(v)));
            }
        }
        i += 1;
    }
    Some(pairs)
}

#[derive(Default)]
struct AnchorFields {
    name: String,
    server: String,
    port: String,
    ports: String,
}

#[derive(Default)]
struct ProxyBuilder {
    name: String,
    server: String,
    port: String,
    ports: String,
    merge_anchors: Vec<String>,
    peer_count: usize,
    peer_server: String,
    peer_port: String,
    peer_ports: String,
}

fn parse_anchor_def(val: &str) -> Option<String> {
    let name = val.strip_prefix('&')?.trim();
    if name.is_empty() || name.contains(char::is_whitespace) {
        return None;
    }
    Some(name.to_string())
}

fn parse_merge_refs(val: &str) -> Vec<String> {
    let trimmed = val.trim();
    let body = trimmed
        .strip_prefix('[')
        .and_then(|s| s.strip_suffix(']'))
        .unwrap_or(trimmed);
    body.split(',')
        .filter_map(|part| {
            let name = part.trim().strip_prefix('*')?.trim();
            (!name.is_empty()).then(|| name.to_string())
        })
        .collect()
}

impl ProxyBuilder {
    fn flush(mut self, anchors: &HashMap<String, AnchorFields>, out: &mut HashMap<String, String>) {
        for anchor_name in &self.merge_anchors {
            if let Some(base) = anchors.get(anchor_name) {
                if self.name.trim().is_empty() && !base.name.is_empty() {
                    self.name = base.name.clone();
                }
                if self.server.trim().is_empty() && !base.server.is_empty() {
                    self.server = base.server.clone();
                }
                if self.port.trim().is_empty() && !base.port.is_empty() {
                    self.port = base.port.clone();
                }
                if self.ports.trim().is_empty() && !base.ports.is_empty() {
                    self.ports = base.ports.clone();
                }
            }
        }
        let name = self.name.trim();
        if name.is_empty() {
            return;
        }
        let server = self.server.trim();
        if !server.is_empty() {
            out.insert(
                name.to_string(),
                join_server_port(server, self.port.trim(), self.ports.trim()),
            );
            return;
        }
        if self.peer_count == 1 {
            let ps = self.peer_server.trim();
            if !ps.is_empty() {
                out.insert(
                    name.to_string(),
                    join_server_port(ps, self.peer_port.trim(), self.peer_ports.trim()),
                );
            }
        }
    }

    fn apply_kv(&mut self, key: &str, val: &str) {
        match key {
            "name" => self.name = val.to_string(),
            "server" => self.server = val.to_string(),
            "port" => self.port = val.to_string(),
            "ports" => self.ports = val.to_string(),
            "<<" => self.merge_anchors.extend(parse_merge_refs(val)),
            _ => {}
        }
    }

    fn apply_peer_kv(&mut self, key: &str, val: &str) {
        if self.peer_count != 1 {
            return;
        }
        match key {
            "server" => self.peer_server = val.to_string(),
            "port" => self.peer_port = val.to_string(),
            "ports" => self.peer_ports = val.to_string(),
            _ => {}
        }
    }
}

pub fn extract_proxy_provider_paths(yaml: &str, home_dir: &str) -> Vec<String> {
    let mut in_providers = false;
    let mut provider_indent: Option<usize> = None;
    let mut field_indent: Option<usize> = None;
    let mut seen = HashSet::new();
    let mut out = Vec::new();
    let mut first_line = true;

    for raw in yaml.lines() {
        let mut line = raw.trim_end_matches('\r');
        if first_line {
            line = line.strip_prefix('\u{FEFF}').unwrap_or(line);
            first_line = false;
        }
        let trimmed = line.trim_start_matches(' ');
        if trimmed.is_empty() || trimmed.starts_with('#') {
            continue;
        }
        let indent = line.len() - trimmed.len();
        if !in_providers {
            if indent == 0 {
                if let Some((k, v)) = trimmed.split_once(':') {
                    if unquote(k) == "proxy-providers" && unquote(v).is_empty() {
                        in_providers = true;
                    }
                }
            }
            continue;
        }
        if indent == 0 {
            break;
        }
        let p_indent = *provider_indent.get_or_insert(indent);
        if indent == p_indent {
            field_indent = None;
            continue;
        }
        if indent > p_indent {
            let f_indent = *field_indent.get_or_insert(indent);
            if indent == f_indent {
                if let Some((k, v)) = trimmed.split_once(':') {
                    if unquote(k) == "path" {
                        let raw_path = unquote(v);
                        let trimmed_path = raw_path.trim();
                        if !trimmed_path.is_empty() {
                            let path_obj = Path::new(trimmed_path);
                            let resolved = if path_obj.is_absolute() || home_dir.is_empty() {
                                trimmed_path.to_string()
                            } else {
                                Path::new(home_dir)
                                    .join(trimmed_path)
                                    .to_string_lossy()
                                    .into_owned()
                            };
                            if seen.insert(resolved.clone()) {
                                out.push(resolved);
                            }
                        }
                    }
                }
            }
        }
    }
    out
}

pub fn parse_node_server_map(yaml: &str, out: &mut HashMap<String, String>) {
    let mut in_proxies = false;
    let mut item_indent: Option<usize> = None;
    let mut field_indent: Option<usize> = None;
    let mut in_peers = false;
    let mut peers_indent = 0usize;
    let mut peer_item_indent: Option<usize> = None;
    let mut peer_field_indent: Option<usize> = None;
    let mut current: Option<ProxyBuilder> = None;
    let mut anchors: HashMap<String, AnchorFields> = HashMap::new();
    let mut active_anchor: Option<(usize, String)> = None;
    let mut first_line = true;

    for raw in yaml.lines() {
        let mut line = raw.trim_end_matches('\r');
        if first_line {
            line = line.strip_prefix('\u{FEFF}').unwrap_or(line);
            first_line = false;
        }
        let trimmed = line.trim_start_matches(' ');
        if trimmed.is_empty() || trimmed.starts_with('#') {
            continue;
        }
        let indent = line.len() - trimmed.len();
        if !in_proxies {
            if let Some((a_indent, ref a_name)) = active_anchor {
                if indent > a_indent {
                    if let Some((k, v)) = trimmed.split_once(':') {
                        let key = unquote(k);
                        let val = unquote(v);
                        let entry = anchors.entry(a_name.clone()).or_default();
                        match key.as_str() {
                            "name" => entry.name = val,
                            "server" => entry.server = val,
                            "port" => entry.port = val,
                            "ports" => entry.ports = val,
                            _ => {}
                        }
                    }
                    continue;
                }
                active_anchor = None;
            }
            if let Some((k, v)) = trimmed.split_once(':') {
                let key = unquote(k);
                let val = unquote(v);
                if indent == 0 && key == "proxies" && val.is_empty() {
                    in_proxies = true;
                } else if let Some(name) = parse_anchor_def(&val) {
                    active_anchor = Some((indent, name));
                }
            }
            continue;
        }
        if indent == 0 && !trimmed.starts_with('-') {
            break;
        }
        let is_dash = trimmed.starts_with('-')
            && (trimmed.len() == 1
                || trimmed.as_bytes()[1] == b' '
                || trimmed.as_bytes()[1] == b'\t');
        if is_dash {
            if let Some(base) = item_indent {
                if indent > base {
                    if in_peers && indent > peers_indent {
                        let pi = *peer_item_indent.get_or_insert(indent);
                        if indent == pi {
                            if let Some(builder) = current.as_mut() {
                                builder.peer_count += 1;
                            }
                            peer_field_indent = None;
                            let after = trimmed[1..].trim_start();
                            if !after.is_empty() {
                                peer_field_indent = Some(line.len() - after.len());
                                if let Some(pairs) = split_flow_entries(after) {
                                    if let Some(builder) = current.as_mut() {
                                        for (k, v) in pairs {
                                            builder.apply_peer_kv(&k, &v);
                                        }
                                    }
                                } else if let Some((k, v)) = after.split_once(':') {
                                    if let Some(builder) = current.as_mut() {
                                        builder.apply_peer_kv(&unquote(k), &unquote(v));
                                    }
                                }
                            }
                        }
                    }
                    continue;
                }
            }
            if let Some(prev) = current.take() {
                prev.flush(&anchors, out);
            }
            item_indent = Some(indent);
            field_indent = None;
            in_peers = false;
            peer_item_indent = None;
            peer_field_indent = None;
            let mut builder = ProxyBuilder::default();
            let after = trimmed[1..].trim_start();
            if !after.is_empty() {
                if let Some(pairs) = split_flow_entries(after) {
                    for (k, v) in pairs {
                        builder.apply_kv(&k, &v);
                    }
                    builder.flush(&anchors, out);
                    continue;
                }
                field_indent = Some(line.len() - after.len());
                if let Some((k, v)) = after.split_once(':') {
                    let key = unquote(k);
                    let val = unquote(v);
                    if key == "peers" && val.is_empty() {
                        in_peers = true;
                        peers_indent = line.len() - after.len();
                    } else {
                        builder.apply_kv(&key, &val);
                    }
                }
            }
            current = Some(builder);
            continue;
        }
        if let Some(base) = item_indent {
            if indent > base {
                let expected = *field_indent.get_or_insert(indent);
                if indent == expected {
                    in_peers = false;
                    peer_item_indent = None;
                    peer_field_indent = None;
                    if let Some((k, v)) = trimmed.split_once(':') {
                        let key = unquote(k);
                        let val = unquote(v);
                        if key == "peers" && val.is_empty() {
                            in_peers = true;
                            peers_indent = indent;
                        } else if let Some(builder) = current.as_mut() {
                            builder.apply_kv(&key, &val);
                        }
                    }
                } else if in_peers && indent > peers_indent {
                    let pf = *peer_field_indent.get_or_insert(indent);
                    if indent == pf {
                        if let Some((k, v)) = trimmed.split_once(':') {
                            if let Some(builder) = current.as_mut() {
                                builder.apply_peer_kv(&unquote(k), &unquote(v));
                            }
                        }
                    }
                }
            }
        }
    }
    if let Some(prev) = current.take() {
        prev.flush(&anchors, out);
    }
}

pub fn load_node_servers(
    config_content: &str,
    provider_contents: &[String],
    home_dir: &str,
) -> NodeServerExtractResult {
    let provider_paths = extract_proxy_provider_paths(config_content, home_dir);
    let mut servers = HashMap::new();
    for provider_yaml in provider_contents {
        parse_node_server_map(provider_yaml, &mut servers);
    }
    parse_node_server_map(config_content, &mut servers);
    NodeServerExtractResult {
        provider_paths,
        servers,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn extracts_provider_paths_and_node_servers_with_precedence() {
        let config = "\
base: &base
  type: ss
  port: 8443
proxy-providers:
  p1:
    type: http
    path: providers/p1.yaml
proxies:
  - name: hk1
    server: 2001:db8::1
    port: 443
  - name: domain-node
    <<: *base
    server: sg.example.com
  - { name: \"us1\", server: \"us.example\", ports: \"1000-2000\" }
  - name: wg1
    type: wireguard
    peers:
      - server: wg.example
        port: 51820
";
        let provider = "\
proxies:
  - name: hk1
    server: old.example
    port: 80
  - name: jp1
    server: jp.example
    port: 8443
";
        let res = load_node_servers(config, &[provider.to_string()], "/home/u");
        assert_eq!(res.provider_paths, vec!["/home/u/providers/p1.yaml"]);
        assert_eq!(
            res.servers.get("hk1").map(String::as_str),
            Some("[2001:db8::1]:443")
        );
        assert_eq!(
            res.servers.get("domain-node").map(String::as_str),
            Some("sg.example.com:8443")
        );
        assert_eq!(
            res.servers.get("jp1").map(String::as_str),
            Some("jp.example:8443")
        );
        assert_eq!(
            res.servers.get("us1").map(String::as_str),
            Some("us.example:1000-2000")
        );
        assert_eq!(
            res.servers.get("wg1").map(String::as_str),
            Some("wg.example:51820")
        );
    }
}
