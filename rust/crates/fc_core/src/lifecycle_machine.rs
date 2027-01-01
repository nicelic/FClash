use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum DesktopCorePhase {
    Stopped,
    Starting,
    Running,
    Restarting,
    Stopping,
    Failed,
    Closed,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum LifecycleTarget {
    Running,
    Restarted,
    Stopped,
    Closed,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum LifecycleDisposition {
    Applied,
    Coalesced,
    Superseded,
    Closed,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct LifecycleDecision {
    pub revision: u64,
    pub disposition: LifecycleDisposition,
    pub target: LifecycleTarget,
    pub supersedes_revision: Option<u64>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct LifecycleSnapshot {
    pub phase: DesktopCorePhase,
    pub latest_revision: u64,
    pub active_revision: Option<u64>,
    pub target: Option<LifecycleTarget>,
}

pub struct LifecycleArbitrator {
    phase: DesktopCorePhase,
    latest_revision: u64,
    active_revision: Option<u64>,
    active_target: Option<LifecycleTarget>,
}

impl Default for LifecycleArbitrator {
    fn default() -> Self {
        Self::new()
    }
}

impl LifecycleArbitrator {
    pub fn new() -> Self {
        Self {
            phase: DesktopCorePhase::Stopped,
            latest_revision: 0,
            active_revision: None,
            active_target: None,
        }
    }

    pub fn snapshot(&self) -> LifecycleSnapshot {
        LifecycleSnapshot {
            phase: self.phase,
            latest_revision: self.latest_revision,
            active_revision: self.active_revision,
            target: self.active_target,
        }
    }

    pub fn submit(&mut self, target: LifecycleTarget) -> LifecycleDecision {
        if self.phase == DesktopCorePhase::Closed {
            return LifecycleDecision {
                revision: self.latest_revision,
                disposition: LifecycleDisposition::Closed,
                target: LifecycleTarget::Closed,
                supersedes_revision: None,
            };
        }
        if target != LifecycleTarget::Restarted
            && self.active_target == Some(target)
            && self.active_revision.is_some()
        {
            return LifecycleDecision {
                revision: self.latest_revision,
                disposition: LifecycleDisposition::Coalesced,
                target,
                supersedes_revision: None,
            };
        }
        let prev = self.active_revision;
        self.latest_revision = self.latest_revision.saturating_add(1);
        let revision = self.latest_revision;
        self.active_revision = Some(revision);
        self.active_target = Some(target);
        self.phase = match target {
            LifecycleTarget::Running => DesktopCorePhase::Starting,
            LifecycleTarget::Restarted => DesktopCorePhase::Restarting,
            LifecycleTarget::Stopped | LifecycleTarget::Closed => DesktopCorePhase::Stopping,
        };
        let disposition = if prev.is_some() {
            LifecycleDisposition::Superseded
        } else {
            LifecycleDisposition::Applied
        };
        LifecycleDecision {
            revision,
            disposition,
            target,
            supersedes_revision: prev,
        }
    }

    pub fn complete(&mut self, revision: u64, succeeded: bool) -> LifecycleDisposition {
        if self.phase == DesktopCorePhase::Closed {
            return LifecycleDisposition::Closed;
        }
        if revision < self.latest_revision || self.active_revision != Some(revision) {
            return LifecycleDisposition::Superseded;
        }
        let target = self.active_target.take();
        self.active_revision = None;
        self.phase = match (target, succeeded) {
            (Some(LifecycleTarget::Closed), _) => DesktopCorePhase::Closed,
            (Some(LifecycleTarget::Running | LifecycleTarget::Restarted), true) => {
                DesktopCorePhase::Running
            }
            (Some(LifecycleTarget::Stopped), true) => DesktopCorePhase::Stopped,
            (_, false) => DesktopCorePhase::Failed,
            (None, true) => self.phase,
        };
        LifecycleDisposition::Applied
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn coalesces_duplicate_and_supersedes_conflicting_intents() {
        let mut arb = LifecycleArbitrator::new();
        let d1 = arb.submit(LifecycleTarget::Running);
        assert_eq!(d1.disposition, LifecycleDisposition::Applied);
        assert_eq!(d1.revision, 1);

        let d2 = arb.submit(LifecycleTarget::Running);
        assert_eq!(d2.disposition, LifecycleDisposition::Coalesced);
        assert_eq!(d2.revision, 1);

        let d3 = arb.submit(LifecycleTarget::Stopped);
        assert_eq!(d3.disposition, LifecycleDisposition::Superseded);
        assert_eq!(d3.supersedes_revision, Some(1));
        assert_eq!(d3.revision, 2);

        assert_eq!(arb.complete(1, true), LifecycleDisposition::Superseded);
        assert_eq!(arb.snapshot().phase, DesktopCorePhase::Stopping);

        assert_eq!(arb.complete(2, true), LifecycleDisposition::Applied);
        assert_eq!(arb.snapshot().phase, DesktopCorePhase::Stopped);
        assert_eq!(arb.complete(2, false), LifecycleDisposition::Superseded);
        assert_eq!(arb.snapshot().phase, DesktopCorePhase::Stopped);
    }

    #[test]
    fn closed_terminal_rejects_new_intents() {
        let mut arb = LifecycleArbitrator::new();
        let d1 = arb.submit(LifecycleTarget::Closed);
        assert_eq!(
            arb.complete(d1.revision, true),
            LifecycleDisposition::Applied
        );
        let d2 = arb.submit(LifecycleTarget::Running);
        assert_eq!(d2.disposition, LifecycleDisposition::Closed);
        assert_eq!(arb.snapshot().phase, DesktopCorePhase::Closed);
    }
}
