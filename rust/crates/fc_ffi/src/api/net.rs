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
