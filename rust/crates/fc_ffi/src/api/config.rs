use fc_config::{
    app_access_control::{
        build_app_access_control_rules, extract_process_basename, is_private_direct_rule,
        list_usable_proxy_fallback_candidates, normalize_process_key,
        process_key_for_rule_matching, resolve_proxy_fallback_group,
        select_matching_connection_ids, AppAccessBuildRequest, AppAccessCloseTarget,
        AppAccessControlConfig, AppAccessMatchType, ConnectionProcessRef,
    },
    common::{
        escape_regex_pattern, fnv1a_hex, is_reserved_or_derived_proxy_chain_name,
        merge_exclude_filter,
    },
    custom_import::{read_custom_profile_import, CustomImportAppState},
    direct_ip_version::{apply_direct_ip_version, IpVersion},
    md5::md5_hex,
    profile_pipeline::{make_real_profile, MakeRealProfileRequest},
    protocol_param_override::{
        apply_node_overrides_to_config, build_all_node_override_exprs,
        count_outbound_override_targets, count_proxies_by_protocol, fields_for_protocol,
        parse_protocol_param_field, validate_protocol_param_inputs, OutboundOverride,
        ProtocolParamOverride, ProtocolParamType,
    },
    proxy_chain::{
        apply_proxy_chains_with_metadata, can_set_proxy_chain_hop_counts,
        compute_proxy_chain_derived_names, estimate_proxy_chain_derived_proxy_count,
        find_proxy_chain_name_conflicts, format_proxy_chain_display_name,
        is_valid_proxy_chain_expected_status, is_valid_proxy_chain_test_url,
        normalize_config_names, reconcile_proxy_chains, validate_proxy_chain_fields, ProxyChain,
    },
    rule_fields::parse_raw_rule_fields,
};
use flutter_rust_bridge::frb;
use serde_json::{Map, Value};
use std::collections::{HashMap, HashSet};

fn parse_match_type(raw: &str) -> AppAccessMatchType {
    if raw == "processName" {
        AppAccessMatchType::ProcessName
    } else {
        AppAccessMatchType::ProcessPath
    }
}

#[frb(sync)]
pub fn md5_hex_sync(input: String) -> String {
    md5_hex(input.as_bytes())
}

#[frb(sync)]
pub fn fnv1a_hex_sync(input: String) -> String {
    fnv1a_hex(&input)
}

#[frb(sync)]
pub fn escape_regex_pattern_sync(input: String) -> String {
    escape_regex_pattern(&input)
}

#[frb(sync)]
pub fn merge_exclude_filter_sync(existing: Option<String>, addition: String) -> String {
    merge_exclude_filter(existing.as_deref(), &addition)
}

#[frb(sync)]
pub fn parse_raw_rule_fields_json_sync(raw: String) -> Option<String> {
    let parsed = parse_raw_rule_fields(&raw)?;
    serde_json::to_string(&parsed).ok()
}

#[frb(sync)]
pub fn is_reserved_or_derived_chain_name_sync(name: String) -> bool {
    is_reserved_or_derived_proxy_chain_name(&name)
}

#[frb(sync)]
pub fn is_valid_chain_test_url_sync(raw: String) -> bool {
    is_valid_proxy_chain_test_url(&raw)
}

#[frb(sync)]
pub fn is_valid_chain_expected_status_sync(raw: String) -> bool {
    is_valid_proxy_chain_expected_status(&raw)
}

#[frb(sync)]
pub fn can_set_chain_hop_counts_sync(stage_counts: Vec<usize>) -> bool {
    can_set_proxy_chain_hop_counts(&stage_counts)
}

#[frb(sync)]
pub fn estimate_chain_derived_count_sync(stage_counts: Vec<usize>) -> usize {
    estimate_proxy_chain_derived_proxy_count(&stage_counts)
}

#[frb(sync)]
pub fn format_chain_display_name_sync(raw_name: String) -> String {
    format_proxy_chain_display_name(&raw_name)
}

#[frb(sync)]
pub fn is_private_direct_rule_sync(raw_rule: String) -> bool {
    is_private_direct_rule(&raw_rule)
}

#[frb(sync)]
pub fn extract_process_basename_sync(path: String) -> String {
    extract_process_basename(&path).to_string()
}

#[frb(sync)]
pub fn normalize_process_key_sync(
    process: String,
    process_path: String,
    match_type: String,
    is_windows: bool,
) -> String {
    normalize_process_key(
        &process,
        &process_path,
        parse_match_type(&match_type),
        is_windows,
    )
}

#[frb(sync)]
pub fn process_key_for_rule_matching_sync(
    process: String,
    process_path: String,
    match_type: String,
    is_windows: bool,
) -> String {
    process_key_for_rule_matching(
        &process,
        &process_path,
        parse_match_type(&match_type),
        is_windows,
    )
}

#[frb(sync)]
pub fn list_usable_proxy_fallback_candidates_json_sync(
    proxy_group_defs_json: String,
    proxy_names: Vec<String>,
) -> Result<Vec<String>, String> {
    let groups: Vec<Map<String, Value>> =
        serde_json::from_str(&proxy_group_defs_json).map_err(|e| e.to_string())?;
    Ok(list_usable_proxy_fallback_candidates(&groups, &proxy_names))
}

#[frb(sync)]
pub fn resolve_proxy_fallback_group_json_sync(
    proxy_group_defs_json: String,
    proxy_names: Vec<String>,
    rules: Vec<String>,
    manual_group: Option<String>,
    override_match_target: Option<String>,
) -> Result<String, String> {
    let groups: Vec<Map<String, Value>> =
        serde_json::from_str(&proxy_group_defs_json).map_err(|e| e.to_string())?;
    let res = resolve_proxy_fallback_group(
        &groups,
        &proxy_names,
        &rules,
        manual_group.as_deref(),
        override_match_target.as_deref(),
    );
    serde_json::to_string(&res).map_err(|e| e.to_string())
}

#[frb(sync)]
pub fn select_matching_connection_ids_json_sync(
    connections_json: String,
    targets_json: String,
) -> Result<Vec<String>, String> {
    let conns: Vec<ConnectionProcessRef> =
        serde_json::from_str(&connections_json).map_err(|e| e.to_string())?;
    let targets: Vec<AppAccessCloseTarget> =
        serde_json::from_str(&targets_json).map_err(|e| e.to_string())?;
    Ok(select_matching_connection_ids(&conns, &targets))
}

#[frb(sync)]
pub fn normalize_config_names_json_sync(config_json: String) -> Result<String, String> {
    let val: Value = serde_json::from_str(&config_json).map_err(|e| e.to_string())?;
    serde_json::to_string(&normalize_config_names(&val)).map_err(|e| e.to_string())
}

#[frb(sync)]
pub fn validate_proxy_chain_json_sync(
    chain_json: String,
    existing_chain_names: Vec<String>,
    raw_proxy_all_names: Vec<String>,
    raw_group_names: Vec<String>,
) -> Result<Option<String>, String> {
    let chain: ProxyChain = serde_json::from_str(&chain_json).map_err(|e| e.to_string())?;
    let existing: HashSet<String> = existing_chain_names.into_iter().collect();
    let proxies: HashSet<String> = raw_proxy_all_names.into_iter().collect();
    let groups: HashSet<String> = raw_group_names.into_iter().collect();
    match validate_proxy_chain_fields(&chain, &existing, &proxies, &groups) {
        Some(err) => serde_json::to_string(&err)
            .map(Some)
            .map_err(|e| e.to_string()),
        None => Ok(None),
    }
}

#[frb(sync)]
pub fn find_proxy_chain_conflicts_json_sync(
    chains_json: String,
    raw_config_json: String,
) -> Result<String, String> {
    let chains: Vec<ProxyChain> = serde_json::from_str(&chains_json).map_err(|e| e.to_string())?;
    let cfg: Value = serde_json::from_str(&raw_config_json).map_err(|e| e.to_string())?;
    serde_json::to_string(&find_proxy_chain_name_conflicts(&chains, &cfg))
        .map_err(|e| e.to_string())
}

#[frb(sync)]
pub fn apply_proxy_chains_json_sync(
    raw_config_json: String,
    chains_json: String,
) -> Result<String, String> {
    apply_proxy_chains_json(raw_config_json, chains_json)
}

#[frb]
pub fn apply_proxy_chains_json(
    raw_config_json: String,
    chains_json: String,
) -> Result<String, String> {
    let cfg: Value = serde_json::from_str(&raw_config_json).map_err(|e| e.to_string())?;
    let chains: Vec<ProxyChain> = serde_json::from_str(&chains_json).map_err(|e| e.to_string())?;
    serde_json::to_string(&apply_proxy_chains_with_metadata(&cfg, &chains))
        .map_err(|e| e.to_string())
}

#[frb(sync)]
pub fn reconcile_proxy_chains_json_sync(
    chains_json: String,
    available_proxy_names: Vec<String>,
    available_group_names: Vec<String>,
    raw_config_json: Option<String>,
    allow_tiny_replace: bool,
) -> Result<String, String> {
    reconcile_proxy_chains_json(
        chains_json,
        available_proxy_names,
        available_group_names,
        raw_config_json,
        allow_tiny_replace,
    )
}

#[frb]
pub fn reconcile_proxy_chains_json(
    chains_json: String,
    available_proxy_names: Vec<String>,
    available_group_names: Vec<String>,
    raw_config_json: Option<String>,
    allow_tiny_replace: bool,
) -> Result<String, String> {
    let chains: Vec<ProxyChain> = serde_json::from_str(&chains_json).map_err(|e| e.to_string())?;
    let avail_proxies: HashSet<String> = available_proxy_names.into_iter().collect();
    let avail_groups: HashSet<String> = available_group_names.into_iter().collect();
    let raw_cfg: Option<Value> = match raw_config_json.as_deref() {
        Some(s) => Some(serde_json::from_str(s).map_err(|e| e.to_string())?),
        None => None,
    };
    serde_json::to_string(&reconcile_proxy_chains(
        &chains,
        &avail_proxies,
        &avail_groups,
        raw_cfg.as_ref(),
        allow_tiny_replace,
    ))
    .map_err(|e| e.to_string())
}

#[frb(sync)]
pub fn parse_protocol_param_field_json_sync(
    protocol: String,
    field_key: String,
    raw: String,
) -> Result<String, String> {
    let proto = ProtocolParamType::from_yaml(&protocol)
        .ok_or_else(|| format!("unknown protocol: {protocol}"))?;
    let spec = fields_for_protocol(proto)
        .iter()
        .find(|s| s.key == field_key)
        .ok_or_else(|| format!("unknown field: {field_key}"))?;
    serde_json::to_string(&parse_protocol_param_field(spec, &raw)).map_err(|e| e.to_string())
}

#[frb(sync)]
pub fn validate_protocol_param_inputs_json_sync(
    protocol: String,
    raw_inputs_json: String,
) -> Result<String, String> {
    let proto = ProtocolParamType::from_yaml(&protocol)
        .ok_or_else(|| format!("unknown protocol: {protocol}"))?;
    let inputs: HashMap<String, String> =
        serde_json::from_str(&raw_inputs_json).map_err(|e| e.to_string())?;
    serde_json::to_string(&validate_protocol_param_inputs(proto, &inputs))
        .map_err(|e| e.to_string())
}

#[frb(sync)]
pub fn build_all_node_override_exprs_json_sync(
    protocol_overrides_json: String,
    outbound_override_json: String,
) -> Result<Vec<String>, String> {
    let protos: Vec<ProtocolParamOverride> =
        serde_json::from_str(&protocol_overrides_json).map_err(|e| e.to_string())?;
    let outbound: OutboundOverride =
        serde_json::from_str(&outbound_override_json).map_err(|e| e.to_string())?;
    Ok(build_all_node_override_exprs(&protos, &outbound))
}

#[frb(sync)]
pub fn apply_node_overrides_json_sync(
    raw_config_json: String,
    protocol_overrides_json: String,
    outbound_override_json: String,
) -> Result<String, String> {
    apply_node_overrides_json(
        raw_config_json,
        protocol_overrides_json,
        outbound_override_json,
    )
}

#[frb]
pub fn apply_node_overrides_json(
    raw_config_json: String,
    protocol_overrides_json: String,
    outbound_override_json: String,
) -> Result<String, String> {
    let cfg: Value = serde_json::from_str(&raw_config_json).map_err(|e| e.to_string())?;
    let protos: Vec<ProtocolParamOverride> =
        serde_json::from_str(&protocol_overrides_json).map_err(|e| e.to_string())?;
    let outbound: OutboundOverride =
        serde_json::from_str(&outbound_override_json).map_err(|e| e.to_string())?;
    serde_json::to_string(&apply_node_overrides_to_config(&cfg, &protos, &outbound))
        .map_err(|e| e.to_string())
}

#[frb(sync)]
pub fn count_outbound_override_targets_json_sync(
    raw_config_json: String,
) -> Result<String, String> {
    let cfg: Value = serde_json::from_str(&raw_config_json).map_err(|e| e.to_string())?;
    serde_json::to_string(&count_outbound_override_targets(&cfg)).map_err(|e| e.to_string())
}

#[frb(sync)]
pub fn count_proxies_by_protocol_json_sync(raw_config_json: String) -> Result<String, String> {
    let cfg: Value = serde_json::from_str(&raw_config_json).map_err(|e| e.to_string())?;
    let counts = count_proxies_by_protocol(&cfg);
    let keyed: HashMap<&str, usize> = counts
        .into_iter()
        .map(|(k, v)| (k.yaml_value(), v))
        .collect();
    serde_json::to_string(&keyed).map_err(|e| e.to_string())
}

#[frb(sync)]
pub fn apply_direct_ip_version_json_sync(
    raw_config_json: String,
    version_json: Option<String>,
) -> Result<String, String> {
    let cfg: Value = serde_json::from_str(&raw_config_json).map_err(|e| e.to_string())?;
    let version: Option<IpVersion> = match version_json.as_deref() {
        Some(s) => serde_json::from_str(s).map_err(|e| e.to_string())?,
        None => None,
    };
    serde_json::to_string(&apply_direct_ip_version(cfg, version)).map_err(|e| e.to_string())
}

#[frb(sync)]
#[allow(clippy::too_many_arguments)]
pub fn build_app_access_rules_json_sync(
    config_json: String,
    platform_key: String,
    effective_rules: Vec<String>,
    existing_sub_rules_json: String,
    proxy_group_defs_json: String,
    proxy_names: Vec<String>,
    manual_group: Option<String>,
    override_match_target: Option<String>,
) -> Result<String, String> {
    build_app_access_rules_json(
        config_json,
        platform_key,
        effective_rules,
        existing_sub_rules_json,
        proxy_group_defs_json,
        proxy_names,
        manual_group,
        override_match_target,
    )
}

#[frb]
#[allow(clippy::too_many_arguments)]
pub fn build_app_access_rules_json(
    config_json: String,
    platform_key: String,
    effective_rules: Vec<String>,
    existing_sub_rules_json: String,
    proxy_group_defs_json: String,
    proxy_names: Vec<String>,
    manual_group: Option<String>,
    override_match_target: Option<String>,
) -> Result<String, String> {
    let cfg: AppAccessControlConfig =
        serde_json::from_str(&config_json).map_err(|e| e.to_string())?;
    let sub_rules: HashMap<String, Vec<String>> =
        serde_json::from_str(&existing_sub_rules_json).map_err(|e| e.to_string())?;
    let groups: Vec<Map<String, Value>> =
        serde_json::from_str(&proxy_group_defs_json).map_err(|e| e.to_string())?;
    let built = build_app_access_control_rules(&AppAccessBuildRequest {
        config: &cfg,
        platform_key: &platform_key,
        effective_rules: &effective_rules,
        existing_sub_rules: &sub_rules,
        proxy_group_defs: &groups,
        proxy_names: &proxy_names,
        manual_group: manual_group.as_deref(),
        override_match_target: override_match_target.as_deref(),
    });
    serde_json::to_string(&built).map_err(|e| e.to_string())
}

#[frb]
pub fn make_real_profile_json(request_json: String) -> Result<String, String> {
    let req: MakeRealProfileRequest =
        serde_json::from_str(&request_json).map_err(|e| e.to_string())?;
    serde_json::to_string(&make_real_profile(&req)).map_err(|e| e.to_string())
}

#[frb(sync)]
pub fn read_custom_profile_import_json_sync(
    yaml_bytes: Vec<u8>,
    app_state_json: String,
) -> Result<String, String> {
    read_custom_profile_import_json(yaml_bytes, app_state_json)
}

#[frb]
pub fn read_custom_profile_import_json(
    yaml_bytes: Vec<u8>,
    app_state_json: String,
) -> Result<String, String> {
    let app: CustomImportAppState =
        serde_json::from_str(&app_state_json).map_err(|e| e.to_string())?;
    let res = read_custom_profile_import(&yaml_bytes, &app)
        .map_err(|err| serde_json::to_string(&err).unwrap_or_else(|_| err.detail))?;
    serde_json::to_string(&res).map_err(|e| e.to_string())
}

#[frb(sync)]
pub fn compute_proxy_chain_derived_names_json_sync(
    chain_json: String,
    raw_config_json: String,
) -> Result<Vec<String>, String> {
    let chain: ProxyChain = serde_json::from_str(&chain_json).map_err(|e| e.to_string())?;
    let raw_cfg: Value = serde_json::from_str(&raw_config_json).map_err(|e| e.to_string())?;
    Ok(compute_proxy_chain_derived_names(&chain, &raw_cfg)
        .into_iter()
        .collect())
}
