use fc_net::{
    concord_handshake::{
        compute_concord_proof, constant_time_equals, generate_concord_token,
        is_valid_concord_token, ConcordHandshakeResponder,
    },
    outbound_ip_seal::{ip_digest_of, OutboundIpSnapshot, SealedOutboundIp},
};
use flutter_rust_bridge::frb;
use std::sync::Mutex;

#[frb(sync)]
pub fn is_valid_concord_token_sync(token: String) -> bool {
    is_valid_concord_token(&token)
}

#[frb(sync)]
pub fn generate_concord_token_sync() -> Result<String, String> {
    generate_concord_token().map_err(|e| e.message)
}

#[frb(sync)]
pub fn compute_concord_proof_sync(
    token: String,
    role: u8,
    initiator_nonce: Vec<u8>,
    responder_nonce: Vec<u8>,
) -> Result<Vec<u8>, String> {
    compute_concord_proof(&token, role, &initiator_nonce, &responder_nonce)
        .map(|arr| arr.to_vec())
        .map_err(|e| e.message)
}

#[frb(sync)]
pub fn constant_time_equals_sync(a: Vec<u8>, b: Vec<u8>) -> bool {
    constant_time_equals(&a, &b)
}

#[frb(opaque)]
pub struct ConcordResponderBridge {
    inner: Mutex<ConcordHandshakeResponder>,
}

impl ConcordResponderBridge {
    #[frb(sync)]
    pub fn create(token: String, responder_nonce: Option<Vec<u8>>) -> Result<Self, String> {
        let nonce_arr = match responder_nonce {
            Some(bytes) => {
                let arr: [u8; 16] = bytes
                    .try_into()
                    .map_err(|_| "responder_nonce must be 16 bytes".to_string())?;
                Some(arr)
            }
            None => None,
        };
        let responder = ConcordHandshakeResponder::new(token, nonce_arr).map_err(|e| e.message)?;
        Ok(Self {
            inner: Mutex::new(responder),
        })
    }

    #[frb(sync)]
    pub fn is_complete(&self) -> bool {
        self.inner.lock().map(|g| g.is_complete()).unwrap_or(false)
    }

    #[frb(sync)]
    pub fn handle_frame(&self, frame: Vec<u8>) -> Result<Option<Vec<u8>>, String> {
        let mut guard = self
            .inner
            .lock()
            .map_err(|_| "handshake lock poisoned".to_string())?;
        guard.handle_frame(&frame).map_err(|e| e.message)
    }
}

#[frb(opaque)]
pub struct SealedIpBridge {
    inner: SealedOutboundIp,
}

impl SealedIpBridge {
    #[frb(sync)]
    pub fn seal_json(snapshot_json: String) -> Result<Self, String> {
        let snap: OutboundIpSnapshot =
            serde_json::from_str(&snapshot_json).map_err(|e| e.to_string())?;
        let inner = SealedOutboundIp::seal(&snap).map_err(|e| e.message)?;
        Ok(Self { inner })
    }

    #[frb(sync)]
    pub fn open_json(&self) -> Option<String> {
        let snap = self.inner.open()?;
        serde_json::to_string(&snap).ok()
    }

    #[frb(sync)]
    pub fn same_snapshot(&self, other: &SealedIpBridge) -> bool {
        self.inner.same_snapshot(&other.inner)
    }

    #[frb(sync)]
    pub fn same_ip_as(&self, ip: String) -> bool {
        self.inner.same_ip_as(&ip)
    }

    #[frb(sync)]
    pub fn ip_digest(&self) -> Vec<u32> {
        let (a, b) = self.inner.ip_digest();
        vec![a, b]
    }
}

#[frb(sync)]
pub fn ip_digest_of_sync(ip: String) -> Vec<u32> {
    let (a, b) = ip_digest_of(&ip);
    vec![a, b]
}
