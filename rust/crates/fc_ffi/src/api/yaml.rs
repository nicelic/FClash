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

#[frb(sync)]
pub fn clash_schema_json_sync() -> String {
    fc_yaml::CLASH_SCHEMA_JSON.to_owned()
}
