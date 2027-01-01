pub const POLICY_BLOCKED_OS_ERRORS: &[i32] = &[225, 577, 1260];

pub fn is_policy_blocked_os_error(code: i32) -> bool {
    POLICY_BLOCKED_OS_ERRORS.contains(&code)
}

pub fn extract_os_error_from_message(message: &str) -> Option<i32> {
    let needle = "os error ";
    let idx = message.find(needle)?;
    let rest = &message[idx + needle.len()..];
    let digits: String = rest.chars().take_while(|ch| ch.is_ascii_digit()).collect();
    if digits.is_empty() {
        return None;
    }
    digits.parse::<i32>().ok()
}

pub fn resolve_launch_os_error(
    helper_code: Option<&str>,
    message: &str,
    details_os_error: Option<i32>,
    process_exit_code: Option<i32>,
) -> Option<i32> {
    if let Some(code) = process_exit_code {
        return (code != 0).then_some(code);
    }
    if helper_code == Some("processLaunchFailed") {
        return details_os_error.or_else(|| extract_os_error_from_message(message));
    }
    None
}

pub fn is_policy_blocked_launch(
    helper_code: Option<&str>,
    message: &str,
    details_os_error: Option<i32>,
    process_exit_code: Option<i32>,
) -> bool {
    resolve_launch_os_error(helper_code, message, details_os_error, process_exit_code)
        .is_some_and(is_policy_blocked_os_error)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn detects_policy_blocked_codes() {
        assert!(is_policy_blocked_launch(
            Some("processLaunchFailed"),
            "spawn failed",
            Some(577),
            None,
        ));
        assert!(is_policy_blocked_launch(
            Some("processLaunchFailed"),
            "spawn failed (os error 1260)",
            None,
            None,
        ));
        assert!(is_policy_blocked_launch(None, "", None, Some(225)));
        assert!(!is_policy_blocked_launch(None, "", None, Some(0)));
        assert!(!is_policy_blocked_launch(
            Some("coreVerificationFailed"),
            "hash mismatch (os error 577)",
            Some(577),
            None,
        ));
    }

    #[test]
    fn parses_os_error_without_regex() {
        assert_eq!(
            extract_os_error_from_message("boom (os error 577)"),
            Some(577)
        );
        assert_eq!(extract_os_error_from_message("os error "), None);
        assert_eq!(extract_os_error_from_message("no code"), None);
    }
}
