#![cfg_attr(
    not(test),
    deny(clippy::unwrap_used, clippy::expect_used, clippy::panic)
)]

pub mod backup;
pub mod dao;
pub mod files;
pub mod schema;
pub mod store;
pub mod write_center;

pub use backup::{read_backup_zip, write_backup_zip, BackupArchiveEntry, BackupRestorePayload};
pub use dao::{
    ClashProviderRow, CustomProxyRow, DatabaseSnapshot, DisabledRuleRow, IconSetRow, ProfileRow,
    ProtocolParamOverrideRow, ProxyChainRow, ProxyDialerRow, ProxyGroupRow, RuleRow, ScriptRow,
    SeenProcessRow, SEEN_PROCESSES_MAX_ENTRIES,
};
pub use files::{shake_orphan_files, ShakeOrphanFilesRequest};
pub use schema::{read_sqlite_user_version, SCHEMA_VERSION};
pub use store::{AppDatabase, AutoUpdateRecord, IconCacheRecord};
