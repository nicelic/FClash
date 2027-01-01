use fc_types::helper_rpc::{CoreKernel, StartParams, StartResponse, StopParams, StopResponse};
use fc_types::BackendError;

pub const PRE_SPAWN_HELPER_ERRORS: &[&str] = &["coreVerificationFailed", "processLaunchFailed"];

pub fn is_valid_hex_128(value: &str) -> bool {
    value.len() == 32
        && value
            .bytes()
            .all(|byte| byte.is_ascii_digit() || (b'a'..=b'f').contains(&byte))
}

pub fn is_pre_spawn_helper_error(code: &str) -> bool {
    PRE_SPAWN_HELPER_ERRORS.contains(&code)
}

pub fn build_start_payload(
    address: &str,
    session_id: &str,
    kernel: CoreKernel,
    token: Option<&str>,
) -> Result<StartParams, BackendError> {
    if !is_valid_hex_128(session_id) {
        return Err(BackendError::new(
            "invalidSessionId",
            "Core session ID must be 128-bit lowercase hexadecimal",
        ));
    }
    if kernel == CoreKernel::Concord && !token.is_some_and(is_valid_hex_128) {
        return Err(BackendError::new(
            "invalidToken",
            "Concord session token must be 128-bit lowercase hexadecimal",
        ));
    }
    Ok(StartParams {
        address: address.to_string(),
        session_id: session_id.to_string(),
        kernel,
        token: token.map(ToString::to_string),
    })
}

pub fn build_stop_payload(session_id: &str) -> Result<StopParams, BackendError> {
    if !is_valid_hex_128(session_id) {
        return Err(BackendError::new(
            "invalidSessionId",
            "Core session ID must be 128-bit lowercase hexadecimal",
        ));
    }
    Ok(StopParams {
        session_id: session_id.to_string(),
    })
}

pub fn validate_start_response(
    expected_session_id: &str,
    body_json: &str,
) -> Result<StartResponse, BackendError> {
    let parsed: StartResponse = serde_json::from_str(body_json).map_err(|_| {
        BackendError::new(
            "invalidResponse",
            "Helper returned an invalid start response",
        )
    })?;
    if parsed.session_id != expected_session_id || parsed.pid == 0 {
        return Err(BackendError::new(
            "invalidResponse",
            "Helper returned an invalid start response",
        ));
    }
    Ok(parsed)
}

pub fn validate_stop_response(
    expected_session_id: &str,
    body_json: &str,
) -> Result<StopResponse, BackendError> {
    let parsed: StopResponse = serde_json::from_str(body_json).map_err(|_| {
        BackendError::new(
            "invalidResponse",
            "Helper returned an invalid stop response",
        )
    })?;
    let valid_reason = if parsed.stopped {
        parsed.reason.is_none()
    } else {
        parsed.reason.as_deref() == Some("notRunning")
    };
    if parsed.session_id != expected_session_id || !valid_reason {
        return Err(BackendError::new(
            "invalidResponse",
            "Helper returned an invalid stop response",
        ));
    }
    Ok(parsed)
}

#[cfg(test)]
mod tests {
    use super::*;

    const SID: &str = "0123456789abcdef0123456789abcdef";

    #[test]
    fn validates_session_and_concord_token() {
        assert!(build_start_payload("pipe", "BAD", CoreKernel::Mihomo, None).is_err());
        assert!(build_start_payload("pipe", SID, CoreKernel::Concord, None).is_err());
        let ok = build_start_payload("pipe", SID, CoreKernel::Concord, Some(SID)).unwrap();
        assert_eq!(ok.kernel, CoreKernel::Concord);
        assert_eq!(ok.token.as_deref(), Some(SID));
    }

    #[test]
    fn validates_start_and_stop_responses() {
        let start = validate_start_response(SID, &format!(r#"{{"sessionId":"{SID}","pid":42}}"#));
        assert_eq!(start.unwrap().pid, 42);
        assert!(
            validate_start_response(SID, &format!(r#"{{"sessionId":"{SID}","pid":0}}"#)).is_err()
        );

        let stopped = validate_stop_response(
            SID,
            &format!(r#"{{"sessionId":"{SID}","stopped":false,"reason":"notRunning"}}"#),
        );
        assert!(!stopped.unwrap().stopped);
        assert!(validate_stop_response(
            SID,
            &format!(r#"{{"sessionId":"{SID}","stopped":true,"reason":"notRunning"}}"#)
        )
        .is_err());
    }
}
