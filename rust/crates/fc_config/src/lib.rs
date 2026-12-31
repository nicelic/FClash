#![cfg_attr(
    not(test),
    deny(clippy::unwrap_used, clippy::expect_used, clippy::panic)
)]

pub mod cidr;
pub mod common;
pub mod compute;
pub mod direct_ip_version;
pub mod md5;
pub mod rule_fields;
