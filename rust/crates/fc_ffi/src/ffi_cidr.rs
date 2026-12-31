use crate::ffi_common::FfiSlice;
use std::net::{IpAddr, Ipv4Addr, Ipv6Addr};
use std::str::FromStr;

#[derive(Clone, Copy, PartialEq, Eq)]
struct Range {
    start: u128,
    end: u128,
}

fn is_decimal_prefix_part(part: &str) -> bool {
    let bytes = part.as_bytes();
    if bytes.is_empty() || bytes.len() > 3 {
        return false;
    }
    if bytes.len() == 1 {
        return bytes[0].is_ascii_digit();
    }
    bytes[0] != b'0' && bytes[0].is_ascii_digit() && bytes[1..].iter().all(u8::is_ascii_digit)
}

pub fn is_valid_cidr(value: &str) -> bool {
    let Some((address, prefix)) = value.rsplit_once('/') else {
        return false;
    };
    if !is_decimal_prefix_part(prefix) || address.contains('%') {
        return false;
    }
    let Ok(prefix_len) = prefix.parse::<u32>() else {
        return false;
    };
    let max_bits = if address.contains(':') {
        if address.trim() != address || Ipv6Addr::from_str(address).is_err() {
            return false;
        }
        128
    } else {
        let mut count = 0usize;
        for octet in address.split('.') {
            count += 1;
            if !is_decimal_prefix_part(octet) {
                return false;
            }
            if octet.parse::<u16>().map_or(true, |v| v > 255) {
                return false;
            }
        }
        if count != 4 {
            return false;
        }
        32
    };
    prefix_len <= max_bits
}

fn mask_for(bits: u32, prefix: u32) -> u128 {
    let host_bits = bits - prefix;
    if host_bits == 128 {
        0
    } else {
        u128::MAX << host_bits
    }
}

fn parse_cidr(cidr: &str) -> Option<(u32, Range)> {
    let (addr_raw, prefix_raw) = cidr.split_once('/')?;
    let addr = IpAddr::from_str(addr_raw.trim()).ok()?;
    let prefix = prefix_raw.trim().parse::<u32>().ok()?;
    let (bits, value) = match addr {
        IpAddr::V4(v4) => (32u32, u128::from(u32::from(v4))),
        IpAddr::V6(v6) => (128u32, u128::from(v6)),
    };
    if prefix > bits {
        return None;
    }
    let mask = mask_for(bits, prefix);
    let max_val = if bits == 32 {
        u128::from(u32::MAX)
    } else {
        u128::MAX
    };
    let start = value & mask;
    let end = start | (!mask & max_val);
    Some((bits, Range { start, end }))
}

fn merge_ranges(mut ranges: Vec<Range>) -> Vec<Range> {
    ranges.sort_unstable_by_key(|r| r.start);
    let mut merged: Vec<Range> = Vec::with_capacity(ranges.len());
    for range in ranges {
        if let Some(last) = merged.last_mut() {
            if last.end == u128::MAX || range.start <= last.end + 1 {
                if range.end > last.end {
                    last.end = range.end;
                }
                continue;
            }
        }
        merged.push(range);
    }
    merged
}

fn subtract_ranges(included: &[Range], excluded: &[Range]) -> Vec<Range> {
    let mut result = Vec::new();
    let mut next = 0usize;
    for range in included {
        while next < excluded.len() && excluded[next].end < range.start {
            next += 1;
        }
        let mut cursor = range.start;
        let mut exhausted = false;
        for cut in &excluded[next..] {
            if cut.start > range.end {
                break;
            }
            if cut.start > cursor {
                result.push(Range {
                    start: cursor,
                    end: cut.start - 1,
                });
            }
            if cut.end >= range.end {
                exhausted = true;
                break;
            }
            cursor = cut.end + 1;
        }
        if !exhausted && cursor <= range.end {
            result.push(Range {
                start: cursor,
                end: range.end,
            });
        }
    }
    result
}

fn push_cidrs(bits: u32, range: Range, out: &mut Vec<String>) {
    let mut start = range.start;
    loop {
        let aligned = if start == 0 {
            bits
        } else {
            start.trailing_zeros().min(bits)
        };
        let remaining = range.end - start;
        let fits = if remaining == u128::MAX {
            128
        } else {
            127 - (remaining + 1).leading_zeros()
        };
        let host = aligned.min(fits);
        let addr_str = if bits == 32 {
            Ipv4Addr::from(start as u32).to_string()
        } else {
            Ipv6Addr::from(start).to_string()
        };
        out.push(format!("{addr_str}/{}", bits - host));
        let block = if host == 128 {
            return;
        } else {
            1u128 << host
        };
        if range.end - start < block {
            break;
        }
        start += block;
    }
}

pub fn subtract_cidrs(
    include: &[String],
    exclude: &[String],
    whole_when_empty: bool,
) -> Vec<String> {
    let mut inc4 = Vec::new();
    let mut inc6 = Vec::new();
    for cidr in include {
        if let Some((bits, range)) = parse_cidr(cidr) {
            if bits == 32 {
                inc4.push(range);
            } else {
                inc6.push(range);
            }
        }
    }
    let mut exc4 = Vec::new();
    let mut exc6 = Vec::new();
    for cidr in exclude {
        if let Some((bits, range)) = parse_cidr(cidr) {
            if bits == 32 {
                exc4.push(range);
            } else {
                exc6.push(range);
            }
        }
    }

    let mut out = Vec::new();
    for (bits, max_val, inc, exc) in [
        (32u32, u128::from(u32::MAX), inc4, exc4),
        (128u32, u128::MAX, inc6, exc6),
    ] {
        let base = if inc.is_empty() && whole_when_empty {
            vec![Range {
                start: 0,
                end: max_val,
            }]
        } else {
            inc
        };
        let merged_inc = merge_ranges(base);
        let merged_exc = merge_ranges(exc);
        for range in subtract_ranges(&merged_inc, &merged_exc) {
            push_cidrs(bits, range, &mut out);
        }
    }
    out
}

#[no_mangle]
pub unsafe extern "C" fn flclash_cidr_is_valid(ptr: *const u8, len: usize) -> i32 {
    crate::panic_guard::guard_i32(0, || {
        if ptr.is_null() || len == 0 {
            return 0;
        }
        let Ok(text) = std::str::from_utf8(std::slice::from_raw_parts(ptr, len)) else {
            return 0;
        };
        i32::from(is_valid_cidr(text))
    })
}

#[derive(serde::Deserialize)]
struct SubtractRequest {
    include: Vec<String>,
    exclude: Vec<String>,
    #[serde(default)]
    whole_when_empty: bool,
}

#[no_mangle]
pub unsafe extern "C" fn flclash_cidr_subtract(ptr: *const u8, len: usize) -> FfiSlice {
    crate::panic_guard::guard_slice(|| {
        if ptr.is_null() || len == 0 {
            return FfiSlice::empty();
        }
        let bytes = std::slice::from_raw_parts(ptr, len);
        let Ok(req) = serde_json::from_slice::<SubtractRequest>(bytes) else {
            return FfiSlice::empty();
        };
        let result = subtract_cidrs(&req.include, &req.exclude, req.whole_when_empty);
        match serde_json::to_vec(&result) {
            Ok(encoded) => FfiSlice::from_vec(encoded),
            Err(_) => FfiSlice::empty(),
        }
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn validates_strict_cidrs() {
        assert!(is_valid_cidr("10.0.0.0/8"));
        assert!(is_valid_cidr("2001:db8::/32"));
        assert!(!is_valid_cidr("010.0.0.0/8"));
        assert!(!is_valid_cidr("10.0.0.0/08"));
        assert!(!is_valid_cidr("10.0.0.0/33"));
        assert!(!is_valid_cidr("fe80::1%eth0/64"));
        assert!(!is_valid_cidr(" 2001:db8::/32"));
    }

    #[test]
    fn subtracts_ipv4_and_ipv6_ranges() {
        let include = vec!["10.0.0.0/8".into()];
        let exclude = vec!["10.0.0.0/9".into()];
        assert_eq!(
            subtract_cidrs(&include, &exclude, false),
            vec!["10.128.0.0/9"]
        );

        let full = subtract_cidrs(&[], &["10.0.0.0/8".into()], true);
        assert!(full.iter().any(|c| c == "::/0"));
        assert!(!full.iter().any(|c| c == "10.0.0.0/8"));
    }

    #[test]
    fn handles_full_ipv6_block_without_overflow() {
        assert_eq!(
            subtract_cidrs(&["::/0".into()], &[], false),
            vec!["::/0".to_string()]
        );
        assert_eq!(
            subtract_cidrs(&["::/0".into()], &["8000::/1".into()], false),
            vec!["::/1".to_string()]
        );
    }
}
