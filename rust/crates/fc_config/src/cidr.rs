use std::net::{IpAddr, Ipv4Addr, Ipv6Addr};
use std::str::FromStr;

#[derive(Clone, Copy, PartialEq, Eq)]
struct Range {
    start: u128,
    end: u128,
}

fn is_decimal_prefix_part(part: &str) -> bool {
    let bytes = part.as_bytes();
    let Some(&first) = bytes.first() else {
        return false;
    };
    if bytes.len() > 3 {
        return false;
    }
    if bytes.len() == 1 {
        return first.is_ascii_digit();
    }
    first != b'0' && first.is_ascii_digit() && bytes.iter().skip(1).all(u8::is_ascii_digit)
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
            if !octet.parse::<u16>().is_ok_and(|v| v <= 255) {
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
    let host_bits = bits.saturating_sub(prefix);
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

pub fn ip_in_cidr(ip: IpAddr, cidr: &str) -> bool {
    let Some((bits, range)) = parse_cidr(cidr) else {
        return false;
    };
    let (ip_bits, value) = match ip {
        IpAddr::V4(v4) => (32u32, u128::from(u32::from(v4))),
        IpAddr::V6(v6) => (128u32, u128::from(v6)),
    };
    ip_bits == bits && value >= range.start && value <= range.end
}

fn merge_ranges(mut ranges: Vec<Range>) -> Vec<Range> {
    ranges.sort_unstable_by_key(|r| r.start);
    let mut merged: Vec<Range> = Vec::with_capacity(ranges.len());
    for range in ranges {
        if let Some(last) = merged.last_mut() {
            if last.end == u128::MAX || range.start <= last.end.saturating_add(1) {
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
        while let Some(cut) = excluded.get(next) {
            if cut.end < range.start {
                next += 1;
            } else {
                break;
            }
        }
        let mut cursor = range.start;
        let mut exhausted = false;
        if let Some(slice) = excluded.get(next..) {
            for cut in slice {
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
                cursor = cut.end.saturating_add(1);
            }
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
        let remaining = range.end.saturating_sub(start);
        let fits = if remaining == u128::MAX {
            128
        } else {
            127u32.saturating_sub((remaining + 1).leading_zeros())
        };
        let host = aligned.min(fits);
        let addr_str = if bits == 32 {
            Ipv4Addr::from(start as u32).to_string()
        } else {
            Ipv6Addr::from(start).to_string()
        };
        out.push(format!("{addr_str}/{}", bits.saturating_sub(host)));
        let block = if host == 128 {
            return;
        } else {
            1u128 << host
        };
        if range.end.saturating_sub(start) < block {
            break;
        }
        start = start.saturating_add(block);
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

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn validates_strict_cidrs_and_membership() {
        assert!(is_valid_cidr("10.0.0.0/8"));
        assert!(is_valid_cidr("2001:db8::/32"));
        assert!(!is_valid_cidr("010.0.0.0/8"));
        assert!(!is_valid_cidr("10.0.0.0/33"));
        assert!(ip_in_cidr(
            IpAddr::V4(Ipv4Addr::new(10, 1, 2, 3)),
            "10.0.0.0/8"
        ));
        assert!(!ip_in_cidr(
            IpAddr::V4(Ipv4Addr::new(11, 0, 0, 1)),
            "10.0.0.0/8"
        ));
    }

    #[test]
    fn subtracts_ipv4_and_ipv6_ranges() {
        let include = vec!["10.0.0.0/8".into()];
        let exclude = vec!["10.0.0.0/9".into()];
        assert_eq!(
            subtract_cidrs(&include, &exclude, false),
            vec!["10.128.0.0/9"]
        );
        assert_eq!(
            subtract_cidrs(&["::/0".into()], &["8000::/1".into()], false),
            vec!["::/1".to_string()]
        );
    }
}
