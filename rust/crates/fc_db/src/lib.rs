#![cfg_attr(
    not(test),
    deny(clippy::unwrap_used, clippy::expect_used, clippy::panic)
)]

pub mod schema;
pub mod store;

pub use schema::{read_sqlite_user_version, SCHEMA_VERSION};
pub use store::{AppDatabase, AutoUpdateRecord, IconCacheRecord};
