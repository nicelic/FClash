use serde::{Deserialize, Serialize};

pub const AUTO_UPDATE_MAX_WAKEUP_DELAY_SECS: i64 = 30 * 60;
pub const AUTO_UPDATE_CLOCK_SKEW_TOLERANCE_SECS: i64 = 5 * 60;
pub const AUTO_UPDATE_RETRY_BACKOFF_SECS: &[i64] = &[2 * 60, 10 * 60, 30 * 60, 60 * 60];

#[derive(Debug, Clone, Copy, PartialEq, Eq, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct AutoUpdateEntry {
    #[serde(skip_serializing_if = "Option::is_none")]
    pub last_checked_at_sec: Option<i64>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub next_retry_at_sec: Option<i64>,
    #[serde(default)]
    pub fail_count: i64,
}

impl AutoUpdateEntry {
    pub fn is_empty(&self) -> bool {
        self.last_checked_at_sec.is_none()
            && self.next_retry_at_sec.is_none()
            && self.fail_count <= 0
    }
}

pub fn compute_auto_update_retry_backoff_secs(fail_count: i64) -> i64 {
    if fail_count <= 0 {
        return AUTO_UPDATE_RETRY_BACKOFF_SECS[0];
    }
    let idx = (fail_count - 1) as usize;
    AUTO_UPDATE_RETRY_BACKOFF_SECS
        .get(idx)
        .copied()
        .unwrap_or(AUTO_UPDATE_RETRY_BACKOFF_SECS[AUTO_UPDATE_RETRY_BACKOFF_SECS.len() - 1])
}

pub fn compute_next_auto_update_delay_secs(
    now_sec: i64,
    last_success_sec: Option<i64>,
    interval_secs: i64,
    entry: Option<&AutoUpdateEntry>,
    require_success_timestamp: bool,
) -> i64 {
    if interval_secs <= 0 {
        return AUTO_UPDATE_MAX_WAKEUP_DELAY_SECS;
    }
    let last_checked = entry.and_then(|e| e.last_checked_at_sec);
    let retry_at = entry.and_then(|e| e.next_retry_at_sec);

    let base = if require_success_timestamp && last_success_sec.is_none() {
        None
    } else {
        match (last_success_sec, last_checked) {
            (Some(s), Some(c)) => Some(s.max(c)),
            (Some(s), None) => Some(s),
            (None, Some(c)) => Some(c),
            (None, None) => None,
        }
    };

    let due_at = match base {
        None => now_sec,
        Some(b) if b > now_sec.saturating_add(AUTO_UPDATE_CLOCK_SKEW_TOLERANCE_SECS) => {
            now_sec.saturating_add(interval_secs)
        }
        Some(b) => b.saturating_add(interval_secs),
    };

    let effective_due = match retry_at {
        Some(r) if r > due_at => r,
        _ => due_at,
    };
    effective_due.saturating_sub(now_sec).max(0)
}

pub fn clamp_auto_update_wakeup_secs(delay_secs: i64) -> i64 {
    if delay_secs <= 0 {
        0
    } else {
        delay_secs.min(AUTO_UPDATE_MAX_WAKEUP_DELAY_SECS)
    }
}

pub fn record_auto_update_success(now_sec: i64) -> AutoUpdateEntry {
    AutoUpdateEntry {
        last_checked_at_sec: Some(now_sec),
        next_retry_at_sec: None,
        fail_count: 0,
    }
}

pub fn record_auto_update_failure(
    now_sec: i64,
    previous: Option<&AutoUpdateEntry>,
) -> AutoUpdateEntry {
    let next_fail_count = previous
        .map_or(0, |p| p.fail_count.max(0))
        .saturating_add(1);
    let retry_at = now_sec.saturating_add(compute_auto_update_retry_backoff_secs(next_fail_count));
    AutoUpdateEntry {
        last_checked_at_sec: previous.and_then(|p| p.last_checked_at_sec),
        next_retry_at_sec: Some(retry_at),
        fail_count: next_fail_count,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn computes_backoff_delay_and_reanchors_future_clock() {
        assert_eq!(compute_auto_update_retry_backoff_secs(1), 120);
        assert_eq!(compute_auto_update_retry_backoff_secs(2), 600);
        assert_eq!(compute_auto_update_retry_backoff_secs(9), 3600);

        let now = 1_000_000;
        let fail = record_auto_update_failure(now, None);
        assert_eq!(fail.fail_count, 1);
        assert_eq!(fail.next_retry_at_sec, Some(now + 120));
        assert_eq!(
            compute_next_auto_update_delay_secs(now, Some(now - 3600), 1800, Some(&fail), false),
            120
        );
        // Clock jumped backwards past tolerance -> re-anchor to now + interval.
        assert_eq!(
            compute_next_auto_update_delay_secs(now, Some(now + 900), 1800, None, false),
            1800
        );
        assert_eq!(clamp_auto_update_wakeup_secs(99_999), 1800);
        let ok = record_auto_update_success(now);
        assert_eq!(ok.fail_count, 0);
        assert_eq!(ok.next_retry_at_sec, None);
    }
}
