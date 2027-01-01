use serde::{Deserialize, Serialize};
use std::sync::OnceLock;

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct OutboundIpSnapshot {
    pub ip: String,
    pub country_code: String,
    pub country: Option<String>,
    pub province: Option<String>,
    pub city: Option<String>,
    pub asn: Option<String>,
    pub as_name: Option<String>,
    pub isp: Option<String>,
    pub source_url: Option<String>,
}

struct IpMemoryCipher {
    mask_key: [u8; 32],
    perm_seed: u32,
}

impl IpMemoryCipher {
    fn new() -> Self {
        let mut mask_key = [0u8; 32];
        let mut seed_bytes = [0u8; 4];
        let _ = getrandom::getrandom(&mut mask_key);
        let _ = getrandom::getrandom(&mut seed_bytes);
        let perm_seed = (u32::from_le_bytes(seed_bytes) & 0x7fff_ffff) ^ 0x5bd1_e995;
        Self {
            mask_key,
            perm_seed,
        }
    }

    fn mask_byte(&self, index: usize) -> u8 {
        let key = self
            .mask_key
            .get(index % self.mask_key.len())
            .copied()
            .unwrap_or(0);
        key ^ ((index.wrapping_mul(31).wrapping_add(17)) as u8)
    }

    fn build_permutation(&self, length: usize) -> Vec<usize> {
        let mut order: Vec<usize> = (0..length).collect();
        let mut state = self.perm_seed ^ ((length as u32).wrapping_mul(0x9e37_79b1));
        if state == 0 {
            state = 0x6d2b_79f5;
        }
        if length <= 1 {
            return order;
        }
        for i in (1..length).rev() {
            state ^= state << 13;
            state ^= state >> 17;
            state ^= state << 5;
            let j = ((state & 0x7fff_ffff) as usize) % (i + 1);
            order.swap(i, j);
        }
        order
    }

    fn seal(&self, plain: &mut [u8]) -> Vec<u8> {
        let len = plain.len();
        let mut transformed = vec![0u8; len];
        for (i, slot) in transformed.iter_mut().enumerate() {
            let b = plain.get(i).copied().unwrap_or(0);
            *slot = b ^ self.mask_byte(i);
        }
        plain.fill(0);
        let perm = self.build_permutation(len);
        let mut shuffled = vec![0u8; len];
        for (i, slot) in shuffled.iter_mut().enumerate() {
            if let Some(&src_idx) = perm.get(i) {
                *slot = transformed.get(src_idx).copied().unwrap_or(0);
            }
        }
        transformed.fill(0);
        shuffled
    }

    fn unseal(&self, sealed: &[u8]) -> Vec<u8> {
        let len = sealed.len();
        let perm = self.build_permutation(len);
        let mut transformed = vec![0u8; len];
        for (i, &dst_idx) in perm.iter().enumerate() {
            if let Some(slot) = transformed.get_mut(dst_idx) {
                *slot = sealed.get(i).copied().unwrap_or(0);
            }
        }
        let mut plain = vec![0u8; len];
        for (i, slot) in plain.iter_mut().enumerate() {
            *slot = transformed.get(i).copied().unwrap_or(0) ^ self.mask_byte(i);
        }
        transformed.fill(0);
        plain
    }
}

fn memory_cipher() -> &'static IpMemoryCipher {
    static CIPHER: OnceLock<IpMemoryCipher> = OnceLock::new();
    CIPHER.get_or_init(IpMemoryCipher::new)
}

fn fnv1a_32(bytes: &[u8], seed: u32) -> u32 {
    let mut hash = seed;
    for &byte in bytes {
        hash ^= u32::from(byte);
        hash = hash.wrapping_mul(0x0100_0193);
    }
    hash
}

fn digest_pair(bytes: &[u8]) -> (u32, u32) {
    (fnv1a_32(bytes, 0x811c_9dc5), fnv1a_32(bytes, 0x9e37_79b9))
}

pub fn ip_digest_of(ip: &str) -> (u32, u32) {
    digest_pair(ip.trim().to_ascii_lowercase().as_bytes())
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct SealedOutboundIp {
    sealed: Vec<u8>,
    snapshot_digest: (u32, u32),
    ip_digest: (u32, u32),
}

impl SealedOutboundIp {
    pub fn seal(snapshot: &OutboundIpSnapshot) -> Result<Self, fc_types::BackendError> {
        let mut plain = serde_json::to_vec(snapshot)
            .map_err(|err| fc_types::BackendError::internal(format!("seal encode: {err}")))?;
        let snapshot_digest = digest_pair(&plain);
        let ip_digest = ip_digest_of(&snapshot.ip);
        let sealed = memory_cipher().seal(&mut plain);
        Ok(Self {
            sealed,
            snapshot_digest,
            ip_digest,
        })
    }

    pub fn open(&self) -> Option<OutboundIpSnapshot> {
        let mut plain = memory_cipher().unseal(&self.sealed);
        let parsed = serde_json::from_slice(&plain).ok();
        plain.fill(0);
        parsed
    }

    pub fn ip_digest(&self) -> (u32, u32) {
        self.ip_digest
    }

    pub fn snapshot_digest(&self) -> (u32, u32) {
        self.snapshot_digest
    }

    pub fn same_snapshot(&self, other: &Self) -> bool {
        self.snapshot_digest == other.snapshot_digest
    }

    pub fn same_ip_as(&self, ip: &str) -> bool {
        self.ip_digest == ip_digest_of(ip)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn seals_and_opens_snapshot_with_case_insensitive_digest() {
        let snap = OutboundIpSnapshot {
            ip: "2001:DB8::1".to_string(),
            country_code: "US".to_string(),
            country: Some("United States".to_string()),
            province: None,
            city: Some("San Jose".to_string()),
            asn: Some("AS15169".to_string()),
            as_name: Some("Google".to_string()),
            isp: None,
            source_url: None,
        };
        let sealed = SealedOutboundIp::seal(&snap).unwrap();
        assert!(sealed.same_ip_as(" 2001:db8::1 "));
        assert_eq!(sealed.open(), Some(snap));
    }
}
