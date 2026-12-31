#![cfg_attr(
    not(test),
    deny(clippy::unwrap_used, clippy::expect_used, clippy::panic)
)]

pub mod binary_proto;
pub mod core_manifest;
pub mod process_models;
