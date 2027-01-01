use flutter_rust_bridge::frb;

#[frb(sync)]
pub fn parse_yaml_to_json_sync(content: String) -> Result<String, String> {
    let val = fc_yaml::parse_yaml_to_json(&content).map_err(|e| e.message)?;
    serde_json::to_string(&val).map_err(|e| e.to_string())
}

#[frb(sync)]
pub fn parse_yaml_scalar_json_sync(text: String) -> Option<String> {
    let val = fc_yaml::parse_yaml_scalar(&text)?;
    serde_json::to_string(&val).ok()
}

#[frb(sync)]
pub fn write_yaml_from_json_sync(json_payload: String, sanitize: bool) -> Result<String, String> {
    let mut val: serde_json::Value =
        serde_json::from_str(&json_payload).map_err(|e| e.to_string())?;
    if sanitize {
        fc_yaml::sanitize_profile_config(&mut val);
    }
    Ok(fc_yaml::write_yaml(&val))
}

#[frb(sync)]
pub fn write_yaml_with_md5_json_sync(
    json_payload: String,
    sanitize: bool,
) -> Result<String, String> {
    let mut val: serde_json::Value =
        serde_json::from_str(&json_payload).map_err(|e| e.to_string())?;
    if sanitize {
        fc_yaml::sanitize_profile_config(&mut val);
    }
    let yaml = fc_yaml::write_yaml(&val);
    let md5 = fc_config::md5::md5_hex(yaml.as_bytes());
    serde_json::to_string(&serde_json::json!({ "yaml": yaml, "md5": md5 }))
        .map_err(|e| e.to_string())
}

const MAX_PROFILE_YAML_BYTES: u64 = 64 * 1024 * 1024;

pub fn parse_profile_yaml_file_json(path: String) -> Result<String, String> {
    let meta = std::fs::metadata(&path).map_err(|e| format!("{path}: {e}"))?;
    if meta.len() > MAX_PROFILE_YAML_BYTES {
        return Err(format!(
            "{path}: profile file exceeds {} bytes",
            MAX_PROFILE_YAML_BYTES
        ));
    }
    let bytes = std::fs::read(&path).map_err(|e| format!("{path}: {e}"))?;
    let content = std::str::from_utf8(bytes.strip_prefix(b"\xEF\xBB\xBF").unwrap_or(&bytes))
        .map_err(|e| format!("{path}: invalid UTF-8: {e}"))?;
    let val = fc_yaml::parse_profile_config_to_json(content).map_err(|e| e.message)?;
    serde_json::to_string(&val).map_err(|e| e.to_string())
}

#[frb(sync)]
pub fn clash_schema_json_sync() -> String {
    fc_yaml::CLASH_SCHEMA_JSON.to_owned()
}
