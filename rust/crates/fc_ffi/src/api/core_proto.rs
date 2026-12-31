use flutter_rust_bridge::frb;

#[frb(sync)]
pub fn looks_like_rpc_response_sync(frame: Vec<u8>) -> bool {
    fc_core::process_models::looks_like_rpc_response(&frame)
}

#[frb(sync)]
pub fn peek_rpc_response_id_sync(frame: Vec<u8>) -> Option<String> {
    fc_core::process_models::peek_rpc_response_id(&frame)
}

#[frb(sync)]
pub fn encode_binary_control_frame_sync(flags: u8, req_id: u32, payload: Vec<u8>) -> Vec<u8> {
    fc_core::binary_proto::encode_binary_control_frame(flags, req_id, &payload)
}

#[frb(sync)]
pub fn decode_binary_traffic_pair_json_sync(frame: Vec<u8>) -> Result<String, String> {
    let pair = fc_core::binary_proto::decode_binary_traffic_pair(&frame).map_err(|e| e.message)?;
    serde_json::to_string(&serde_json::json!({
        "id": pair.req_id.to_string(),
        "result": { "up": pair.up, "down": pair.down }
    }))
    .map_err(|e| e.to_string())
}
