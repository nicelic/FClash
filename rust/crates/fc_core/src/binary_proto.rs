use fc_types::BackendError;

pub const BIN_FRAME_MAGIC: u8 = 0xF1;
pub const BIN_FRAME_VERSION: u8 = 1;
pub const BIN_FRAME_HEADER_SIZE: usize = 8;

pub const BIN_KIND_RESPONSE_JSON: u8 = 1;
pub const BIN_KIND_EVENT_BATCH_JSON: u8 = 2;
pub const BIN_KIND_TRAFFIC_PAIR: u8 = 3;
pub const BIN_KIND_CONN_DELTA: u8 = 4;
pub const BIN_KIND_CONTROL: u8 = 5;
pub const BIN_KIND_STATS_DELTA: u8 = 6;

pub const BIN_FLAG_STATE_EVENT: u8 = 1 << 0;
pub const BIN_FLAG_DELTA_FULL: u8 = 1 << 0;

pub const BIN_CTRL_SHM_ATTACH: u8 = 1;
pub const BIN_CTRL_SHM_READY: u8 = 2;
pub const BIN_CTRL_DOORBELL: u8 = 3;
pub const BIN_CTRL_ENABLE_BINARY: u8 = 4;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct BinaryFrameHeader {
    pub kind: u8,
    pub flags: u8,
    pub req_id: u32,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct TrafficPair {
    pub req_id: u32,
    pub up: i64,
    pub down: i64,
}

pub fn parse_binary_header(frame: &[u8]) -> Option<BinaryFrameHeader> {
    if frame.len() < BIN_FRAME_HEADER_SIZE {
        return None;
    }
    if frame.first() != Some(&BIN_FRAME_MAGIC) || frame.get(1) != Some(&BIN_FRAME_VERSION) {
        return None;
    }
    let req_bytes: [u8; 4] = frame.get(4..8)?.try_into().ok()?;
    Some(BinaryFrameHeader {
        kind: frame.get(2).copied()?,
        flags: frame.get(3).copied()?,
        req_id: u32::from_le_bytes(req_bytes),
    })
}

pub fn encode_binary_control_frame(flags: u8, req_id: u32, payload: &[u8]) -> Vec<u8> {
    let mut out = Vec::with_capacity(BIN_FRAME_HEADER_SIZE + payload.len());
    out.push(BIN_FRAME_MAGIC);
    out.push(BIN_FRAME_VERSION);
    out.push(BIN_KIND_CONTROL);
    out.push(flags);
    out.extend_from_slice(&req_id.to_le_bytes());
    out.extend_from_slice(payload);
    out
}

pub fn decode_binary_traffic_pair(frame: &[u8]) -> Result<TrafficPair, BackendError> {
    let Some(header) = parse_binary_header(frame) else {
        return Err(BackendError::invalid_argument(
            "Invalid binary frame header",
        ));
    };
    if header.kind != BIN_KIND_TRAFFIC_PAIR {
        return Err(BackendError::invalid_argument("Not a traffic pair frame"));
    }
    let (Some(up_bytes), Some(down_bytes)) = (frame.get(8..16), frame.get(16..24)) else {
        return Err(BackendError::invalid_argument(
            "Truncated binary traffic frame",
        ));
    };
    let up_arr: [u8; 8] = up_bytes
        .try_into()
        .map_err(|_| BackendError::invalid_argument("Invalid up bytes"))?;
    let down_arr: [u8; 8] = down_bytes
        .try_into()
        .map_err(|_| BackendError::invalid_argument("Invalid down bytes"))?;
    Ok(TrafficPair {
        req_id: header.req_id,
        up: i64::from_le_bytes(up_arr),
        down: i64::from_le_bytes(down_arr),
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn encodes_control_and_decodes_traffic_pair() {
        let ctrl = encode_binary_control_frame(BIN_CTRL_DOORBELL, 7, b"ok");
        let hdr = parse_binary_header(&ctrl).unwrap();
        assert_eq!(hdr.kind, BIN_KIND_CONTROL);
        assert_eq!(hdr.flags, BIN_CTRL_DOORBELL);
        assert_eq!(hdr.req_id, 7);

        let mut tf = Vec::with_capacity(24);
        tf.extend_from_slice(&[BIN_FRAME_MAGIC, BIN_FRAME_VERSION, BIN_KIND_TRAFFIC_PAIR, 0]);
        tf.extend_from_slice(&42u32.to_le_bytes());
        tf.extend_from_slice(&1234i64.to_le_bytes());
        tf.extend_from_slice(&5678i64.to_le_bytes());
        let pair = decode_binary_traffic_pair(&tf).unwrap();
        assert_eq!(
            pair,
            TrafficPair {
                req_id: 42,
                up: 1234,
                down: 5678
            }
        );
    }
}
