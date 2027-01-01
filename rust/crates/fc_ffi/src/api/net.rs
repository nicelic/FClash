use flutter_rust_bridge::frb;

#[frb(sync)]
pub fn compute_auto_update_retry_backoff_secs(fail_count: i64) -> i64 {
    fc_net::auto_update::compute_auto_update_retry_backoff_secs(fail_count)
}

#[frb(sync)]
pub fn compute_next_auto_update_delay_secs(
    now_sec: i64,
    last_success_sec: Option<i64>,
    interval_secs: i64,
    entry_json: Option<String>,
    require_success_timestamp: bool,
) -> i64 {
    let entry = entry_json
        .as_deref()
        .and_then(|s| serde_json::from_str::<fc_net::auto_update::AutoUpdateEntry>(s).ok());
    fc_net::auto_update::compute_next_auto_update_delay_secs(
        now_sec,
        last_success_sec,
        interval_secs,
        entry.as_ref(),
        require_success_timestamp,
    )
}

#[frb(sync)]
pub fn clamp_auto_update_wakeup_secs(delay_secs: i64) -> i64 {
    fc_net::auto_update::clamp_auto_update_wakeup_secs(delay_secs)
}

#[frb(sync)]
pub fn record_auto_update_success_json(now_sec: i64) -> Result<String, String> {
    serde_json::to_string(&fc_net::auto_update::record_auto_update_success(now_sec))
        .map_err(|e| e.to_string())
}

#[frb(sync)]
pub fn record_auto_update_failure_json(
    now_sec: i64,
    previous_json: Option<String>,
) -> Result<String, String> {
    let prev = previous_json
        .as_deref()
        .and_then(|s| serde_json::from_str::<fc_net::auto_update::AutoUpdateEntry>(s).ok());
    serde_json::to_string(&fc_net::auto_update::record_auto_update_failure(
        now_sec,
        prev.as_ref(),
    ))
    .map_err(|e| e.to_string())
}

#[frb(sync)]
pub fn normalize_ip_input_sync(raw_ip: String) -> String {
    fc_net::ip_info::normalize_ip_input(&raw_ip)
}

#[frb(sync)]
pub fn is_tun_ip_sync(ip: String) -> bool {
    fc_net::ip_info::is_tun_ip(&ip)
}

#[frb(sync)]
pub fn is_private_or_reserved_ip_sync(ip: String) -> bool {
    fc_net::ip_info::is_private_or_reserved_ip(&ip)
}

#[frb(sync)]
pub fn classify_ip_sync(ip: String) -> String {
    match fc_net::ip_info::classify_ip(&ip) {
        fc_net::ip_info::IpCategory::Public => "public".to_string(),
        fc_net::ip_info::IpCategory::Lan => "lan".to_string(),
        fc_net::ip_info::IpCategory::Tun => "tun".to_string(),
    }
}

#[frb(sync)]
pub fn normalize_public_ip_sync(raw: String) -> Option<String> {
    fc_net::ip_info::normalize_public_ip(&raw)
}

#[frb(sync)]
pub fn normalize_country_code_sync(
    country_code: String,
    country: Option<String>,
    province: Option<String>,
) -> String {
    fc_net::ip_info::normalize_country_code(&country_code, country.as_deref(), province.as_deref())
}

#[frb(sync)]
pub fn normalize_region_code_sync(raw: Option<String>) -> Option<String> {
    fc_net::ip_info::normalize_region_code(raw.as_deref())
}

#[frb(sync)]
pub fn merge_node_ips_sync(
    existing: Vec<String>,
    incoming: Vec<String>,
    max_ips: usize,
) -> Vec<String> {
    fc_net::ip_info::merge_node_ips(&existing, &incoming, max_ips)
}

#[frb(sync)]
pub fn download_target_json_sync(raw_url: String) -> Result<String, String> {
    let target = fc_net::http_hub::download_target(&raw_url).map_err(|e| e.message)?;
    serde_json::to_string(&serde_json::json!({
        "url": target.url,
        "headers": target.headers,
    }))
    .map_err(|e| e.to_string())
}

#[frb(sync)]
pub fn parse_content_disposition_filename_sync(disposition: String) -> Option<String> {
    fc_net::http_hub::parse_content_disposition_filename(&disposition)
}

#[frb(sync)]
pub fn is_self_tun_interface_sync(name: String, device: String) -> bool {
    fc_net::network_rules::is_self_tun_interface(&name, &device)
}

#[frb(sync)]
pub fn is_wifi_interface_name_sync(name: String) -> bool {
    fc_net::network_rules::is_wifi_interface_name(&name)
}

#[frb(sync)]
pub fn is_virtual_interface_sync(name: String) -> bool {
    fc_net::network_rules::is_virtual_interface(&name)
}

#[frb(sync)]
pub fn is_lan_interface_sync(name: String) -> bool {
    fc_net::network_rules::is_lan_interface(&name)
}

#[frb(sync)]
pub fn parse_linux_default_routes_json_sync(output: String) -> Result<String, String> {
    serde_json::to_string(&fc_net::network_rules::parse_linux_default_routes(&output))
        .map_err(|e| e.to_string())
}

#[frb(sync)]
pub fn parse_macos_default_routes_json_sync(output: String) -> Result<String, String> {
    serde_json::to_string(&fc_net::network_rules::parse_macos_default_routes(&output))
        .map_err(|e| e.to_string())
}

#[frb(opaque)]
pub struct HttpHubBridge {
    hub: std::sync::Arc<fc_net::http_hub::HttpClientHub>,
}

impl HttpHubBridge {
    #[frb(sync)]
    pub fn create(user_agent: Option<String>) -> Result<Self, String> {
        let hub =
            fc_net::http_hub::HttpClientHub::new(user_agent.as_deref()).map_err(|e| e.message)?;
        Ok(Self {
            hub: std::sync::Arc::new(hub),
        })
    }

    #[frb(sync)]
    pub fn update_proxy_json(&self, proxy_json: Option<String>) -> Result<(), String> {
        let cfg = match proxy_json {
            Some(raw) => Some(
                serde_json::from_str::<fc_net::http_hub::ProxyConfig>(&raw)
                    .map_err(|e| e.to_string())?,
            ),
            None => None,
        };
        self.hub.update_proxy(cfg).map_err(|e| e.message)
    }

    #[frb(sync)]
    pub fn set_user_agent(&self, user_agent: String) -> Result<(), String> {
        self.hub.set_user_agent(&user_agent).map_err(|e| e.message)
    }

    pub fn request_json(&self, spec_json: String) -> Result<String, String> {
        let spec: fc_net::http_hub::HttpRequestSpec =
            serde_json::from_str(&spec_json).map_err(|e| e.to_string())?;
        let rt = fc_net::http_hub::global_runtime().map_err(|e| e.message)?;
        let hub = std::sync::Arc::clone(&self.hub);
        let resp = rt
            .block_on(async move { hub.send(&spec).await })
            .map_err(|e| e.to_string())?;
        serde_json::to_string(&resp).map_err(|e| e.to_string())
    }

    pub fn download_bytes(
        &self,
        raw_url: String,
        routed: bool,
        insecure: bool,
        user_agent: Option<String>,
    ) -> Result<Vec<u8>, String> {
        let rt = fc_net::http_hub::global_runtime().map_err(|e| e.message)?;
        let hub = std::sync::Arc::clone(&self.hub);
        let resp = rt
            .block_on(async move {
                hub.download_bytes(&raw_url, routed, insecure, user_agent.as_deref())
                    .await
            })
            .map_err(|e| e.to_string())?;
        if resp.status >= 400 {
            return Err(format!("http_status_{}: HTTP {}", resp.status, resp.status));
        }
        Ok(resp.body)
    }

    pub fn fetch_latest_github_release_json(&self, repository: String) -> Result<String, String> {
        let rt = fc_net::http_hub::global_runtime().map_err(|e| e.message)?;
        let hub = std::sync::Arc::clone(&self.hub);
        let value = rt
            .block_on(async move { hub.fetch_latest_github_release(&repository).await })
            .map_err(|e| e.to_string())?;
        serde_json::to_string(&value).map_err(|e| e.to_string())
    }

    pub fn lookup_ip_quality_json(
        &self,
        ip: String,
        routed: bool,
        timeout_ms: u64,
        hedge_ms: u64,
    ) -> Result<String, String> {
        let rt = fc_net::http_hub::global_runtime().map_err(|e| e.message)?;
        let hub = std::sync::Arc::clone(&self.hub);
        let outcome = rt.block_on(async move {
            fc_net::ip_quality::lookup_ip_quality(
                hub,
                &ip,
                routed,
                std::time::Duration::from_millis(timeout_ms),
                std::time::Duration::from_millis(hedge_ms),
            )
            .await
        });
        serde_json::to_string(&outcome).map_err(|e| e.to_string())
    }

    pub fn webdav_request_bytes(
        &self,
        base_uri: String,
        user: String,
        password: String,
        routed: bool,
        insecure: bool,
        method: String,
        path: String,
        body: Option<Vec<u8>>,
    ) -> Result<Vec<u8>, String> {
        let rt = fc_net::http_hub::global_runtime().map_err(|e| e.message)?;
        let hub = std::sync::Arc::clone(&self.hub);
        rt.block_on(async move {
            let dav =
                fc_net::webdav::WebDavClient::new(&base_uri, user, password, routed, insecure)
                    .map_err(|e| e.to_string())?;
            match method.to_ascii_uppercase().as_str() {
                "OPTIONS" => {
                    dav.options(&hub, &path).await.map_err(|e| e.to_string())?;
                    Ok(Vec::new())
                }
                "MKCOL" => {
                    dav.mkcol(&hub, &path).await.map_err(|e| e.to_string())?;
                    Ok(Vec::new())
                }
                "PUT" => {
                    dav.put(&hub, &path, body.unwrap_or_default())
                        .await
                        .map_err(|e| e.to_string())?;
                    Ok(Vec::new())
                }
                "GET" => dav.get(&hub, &path).await.map_err(|e| e.to_string()),
                other => Err(format!("unsupported WebDAV method: {other}")),
            }
        })
    }
}
