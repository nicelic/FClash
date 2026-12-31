use serde::{Deserialize, Serialize};
use std::path::Path;

pub const CORE_MANIFEST_NAME: &str = "core_sha256.json";

#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct CoreManifestData {
    #[serde(default)]
    pub core_sha256: Option<String>,
    #[serde(default)]
    pub concord_sha256: Option<String>,
    #[serde(default)]
    pub concord_tsnet_sha256: Option<String>,
}

pub fn is_valid_sha256_hex(value: &str) -> bool {
    value.len() == 64
        && value
            .bytes()
            .all(|b| b.is_ascii_digit() || (b'a'..=b'f').contains(&b))
}

pub fn read_core_manifest(path: &Path) -> CoreManifestData {
    let Ok(raw) = std::fs::read_to_string(path) else {
        return CoreManifestData::default();
    };
    let Ok(parsed) = serde_json::from_str::<CoreManifestData>(&raw) else {
        return CoreManifestData::default();
    };
    CoreManifestData {
        core_sha256: parsed.core_sha256.filter(|s| is_valid_sha256_hex(s)),
        concord_sha256: parsed.concord_sha256.filter(|s| is_valid_sha256_hex(s)),
        concord_tsnet_sha256: parsed
            .concord_tsnet_sha256
            .filter(|s| is_valid_sha256_hex(s)),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn validates_lowercase_sha256_hex() {
        assert!(is_valid_sha256_hex(&"a".repeat(64)));
        assert!(!is_valid_sha256_hex(&"A".repeat(64)));
        assert!(!is_valid_sha256_hex("short"));
    }
}
