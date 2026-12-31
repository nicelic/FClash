use fc_types::BackendError;
use hmac::{Hmac, Mac};
use sha2::Sha256;
use subtle::ConstantTimeEq;

type HmacSha256 = Hmac<Sha256>;

pub const CONCORD_TOKEN_LEN: usize = 32;
pub const CONCORD_NONCE_LEN: usize = 16;
pub const CONCORD_PROOF_LEN: usize = 32;
const HANDSHAKE_LABEL: &[u8] = b"concord-ipc/1";
const ROLE_INITIATOR: u8 = 1;
const ROLE_RESPONDER: u8 = 2;

pub fn is_valid_concord_token(token: &str) -> bool {
    token.len() == CONCORD_TOKEN_LEN
        && token
            .bytes()
            .all(|b| b.is_ascii_digit() || (b'a'..=b'f').contains(&b))
}

pub fn generate_concord_token() -> Result<String, BackendError> {
    const HEX: &[u8; 16] = b"0123456789abcdef";
    let mut bytes = [0u8; 16];
    getrandom::getrandom(&mut bytes)
        .map_err(|err| BackendError::internal(format!("rng failed: {err}")))?;
    let mut out = String::with_capacity(CONCORD_TOKEN_LEN);
    for b in bytes {
        if let Some(&hi) = HEX.get((b >> 4) as usize) {
            out.push(hi as char);
        }
        if let Some(&lo) = HEX.get((b & 0x0f) as usize) {
            out.push(lo as char);
        }
    }
    Ok(out)
}

pub fn compute_concord_proof(
    token: &str,
    role: u8,
    initiator_nonce: &[u8],
    responder_nonce: &[u8],
) -> Result<[u8; CONCORD_PROOF_LEN], BackendError> {
    if !is_valid_concord_token(token) {
        return Err(BackendError::invalid_argument(
            "token must be 32 lowercase hex digits",
        ));
    }
    let mut mac = HmacSha256::new_from_slice(token.as_bytes())
        .map_err(|err| BackendError::internal(format!("hmac init failed: {err}")))?;
    mac.update(HANDSHAKE_LABEL);
    mac.update(&[role]);
    mac.update(initiator_nonce);
    mac.update(responder_nonce);
    let result = mac.finalize().into_bytes();
    let mut out = [0u8; CONCORD_PROOF_LEN];
    out.copy_from_slice(&result);
    Ok(out)
}

pub fn constant_time_equals(a: &[u8], b: &[u8]) -> bool {
    a.len() == b.len() && bool::from(a.ct_eq(b))
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ConcordHandshakeState {
    AwaitingInitiatorNonce,
    AwaitingInitiatorProof,
    Done,
}

/// Host-side responder state machine matching `concord_ipc::respond`.
pub struct ConcordHandshakeResponder {
    token: String,
    responder_nonce: [u8; CONCORD_NONCE_LEN],
    initiator_nonce: Option<[u8; CONCORD_NONCE_LEN]>,
    state: ConcordHandshakeState,
}

impl ConcordHandshakeResponder {
    pub fn new(
        token: impl Into<String>,
        responder_nonce: Option<[u8; CONCORD_NONCE_LEN]>,
    ) -> Result<Self, BackendError> {
        let token = token.into();
        if !is_valid_concord_token(&token) {
            return Err(BackendError::invalid_argument(
                "token must be 32 lowercase hex digits",
            ));
        }
        let nonce = match responder_nonce {
            Some(n) => n,
            None => {
                let mut buf = [0u8; CONCORD_NONCE_LEN];
                getrandom::getrandom(&mut buf)
                    .map_err(|err| BackendError::internal(format!("rng failed: {err}")))?;
                buf
            }
        };
        Ok(Self {
            token,
            responder_nonce: nonce,
            initiator_nonce: None,
            state: ConcordHandshakeState::AwaitingInitiatorNonce,
        })
    }

    pub fn is_complete(&self) -> bool {
        self.state == ConcordHandshakeState::Done
    }

    pub fn handle_frame(&mut self, frame: &[u8]) -> Result<Option<Vec<u8>>, BackendError> {
        match self.state {
            ConcordHandshakeState::AwaitingInitiatorNonce => {
                if frame.len() != CONCORD_NONCE_LEN {
                    return Err(BackendError::invalid_argument(
                        "Concord handshake malformed initiator nonce",
                    ));
                }
                let mut init = [0u8; CONCORD_NONCE_LEN];
                init.copy_from_slice(frame);
                self.initiator_nonce = Some(init);
                let proof = compute_concord_proof(
                    &self.token,
                    ROLE_RESPONDER,
                    &init,
                    &self.responder_nonce,
                )?;
                let mut reply = Vec::with_capacity(CONCORD_NONCE_LEN + CONCORD_PROOF_LEN);
                reply.extend_from_slice(&self.responder_nonce);
                reply.extend_from_slice(&proof);
                self.state = ConcordHandshakeState::AwaitingInitiatorProof;
                Ok(Some(reply))
            }
            ConcordHandshakeState::AwaitingInitiatorProof => {
                if frame.len() != CONCORD_PROOF_LEN {
                    return Err(BackendError::invalid_argument(
                        "Concord handshake malformed initiator proof",
                    ));
                }
                let Some(init) = self.initiator_nonce else {
                    return Err(BackendError::internal("Missing initiator nonce"));
                };
                let expected = compute_concord_proof(
                    &self.token,
                    ROLE_INITIATOR,
                    &init,
                    &self.responder_nonce,
                )?;
                if !constant_time_equals(frame, &expected) {
                    return Err(BackendError::new(
                        "auth_failed",
                        "Concord handshake token proof rejected",
                    ));
                }
                self.state = ConcordHandshakeState::Done;
                Ok(None)
            }
            ConcordHandshakeState::Done => Err(BackendError::invalid_argument(
                "Concord handshake already completed",
            )),
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn handshake_roundtrip_accepts_valid_and_rejects_bad_proof() {
        let token = generate_concord_token().unwrap();
        assert!(is_valid_concord_token(&token));
        let init_nonce = [0x11u8; CONCORD_NONCE_LEN];
        let resp_nonce = [0x22u8; CONCORD_NONCE_LEN];
        let mut responder = ConcordHandshakeResponder::new(&token, Some(resp_nonce)).unwrap();
        let reply = responder.handle_frame(&init_nonce).unwrap().unwrap();
        assert_eq!(&reply[..CONCORD_NONCE_LEN], &resp_nonce);
        let expected_resp_proof =
            compute_concord_proof(&token, ROLE_RESPONDER, &init_nonce, &resp_nonce).unwrap();
        assert_eq!(&reply[CONCORD_NONCE_LEN..], &expected_resp_proof);

        let init_proof =
            compute_concord_proof(&token, ROLE_INITIATOR, &init_nonce, &resp_nonce).unwrap();
        assert!(responder.handle_frame(&init_proof).unwrap().is_none());
        assert!(responder.is_complete());

        let mut bad = ConcordHandshakeResponder::new(&token, Some(resp_nonce)).unwrap();
        let _ = bad.handle_frame(&init_nonce).unwrap();
        assert!(bad.handle_frame(&[0x00u8; CONCORD_PROOF_LEN]).is_err());
    }
}
