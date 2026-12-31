use crate::editor::{completion, lexer, search, yaml_lines};
use crate::ffi_common::FfiSlice;
use crate::panic_guard::guard_slice;
use serde::Deserialize;

const FLAG_REGEX: u32 = 1;
const FLAG_CASE_SENSITIVE: u32 = 2;
const FLAG_WHOLE_WORD: u32 = 4;

#[derive(Deserialize)]
struct RankRequest {
    typed: String,
    candidates: Vec<String>,
    #[serde(default)]
    has_snippet: Vec<bool>,
}

/// Returns packed little-endian `[u32 start, u32 end, u32 kind]` triples.
#[no_mangle]
pub unsafe extern "C" fn flclash_editor_highlight_line(
    lang_ptr: *const u8,
    lang_len: usize,
    line_ptr: *const u8,
    line_len: usize,
) -> FfiSlice {
    guard_slice(|| {
        if line_ptr.is_null() || line_len == 0 {
            return FfiSlice::empty();
        }
        let lang = if lang_ptr.is_null() || lang_len == 0 {
            "yaml"
        } else {
            std::str::from_utf8(std::slice::from_raw_parts(lang_ptr, lang_len)).unwrap_or("yaml")
        };
        let Ok(line) = std::str::from_utf8(std::slice::from_raw_parts(line_ptr, line_len)) else {
            return FfiSlice::empty();
        };
        let spans = lexer::highlight_line(lang, line);
        if spans.is_empty() {
            return FfiSlice::empty();
        }
        let mut out = Vec::with_capacity(spans.len() * 12);
        for span in spans {
            out.extend_from_slice(&span.start.to_le_bytes());
            out.extend_from_slice(&span.end.to_le_bytes());
            out.extend_from_slice(&(span.kind as u32).to_le_bytes());
        }
        FfiSlice::from_vec(out)
    })
}

/// Returns packed little-endian `[u32 start, u32 end]` pairs.
/// Writes `0` to `out_err` on success, `-1` on invalid UTF-8 or regex.
#[no_mangle]
pub unsafe extern "C" fn flclash_editor_find(
    text_ptr: *const u8,
    text_len: usize,
    query_ptr: *const u8,
    query_len: usize,
    flags: u32,
    max_matches: u32,
    out_err: *mut i32,
) -> FfiSlice {
    guard_slice(|| {
        if !out_err.is_null() {
            *out_err = 0;
        }
        if text_ptr.is_null()
            || text_len == 0
            || query_ptr.is_null()
            || query_len == 0
            || max_matches == 0
        {
            return FfiSlice::empty();
        }
        let Ok(text) = std::str::from_utf8(std::slice::from_raw_parts(text_ptr, text_len)) else {
            if !out_err.is_null() {
                *out_err = -1;
            }
            return FfiSlice::empty();
        };
        let Ok(query) = std::str::from_utf8(std::slice::from_raw_parts(query_ptr, query_len))
        else {
            if !out_err.is_null() {
                *out_err = -1;
            }
            return FfiSlice::empty();
        };
        let hits = search::find_in_str(
            text,
            query,
            flags & FLAG_REGEX != 0,
            flags & FLAG_CASE_SENSITIVE != 0,
            flags & FLAG_WHOLE_WORD != 0,
            max_matches as usize,
        );
        match hits {
            Ok(ranges) if !ranges.is_empty() => {
                let mut out = Vec::with_capacity(ranges.len() * 8);
                for range in ranges {
                    out.extend_from_slice(&range.start.to_le_bytes());
                    out.extend_from_slice(&range.end.to_le_bytes());
                }
                FfiSlice::from_vec(out)
            }
            Ok(_) => FfiSlice::empty(),
            Err(_) => {
                if !out_err.is_null() {
                    *out_err = -1;
                }
                FfiSlice::empty()
            }
        }
    })
}

/// Returns packed little-endian `u32` candidate indices in ranked order.
#[no_mangle]
pub unsafe extern "C" fn flclash_editor_rank_completions(ptr: *const u8, len: usize) -> FfiSlice {
    guard_slice(|| {
        if ptr.is_null() || len == 0 {
            return FfiSlice::empty();
        }
        let Ok(req) = serde_json::from_slice::<RankRequest>(std::slice::from_raw_parts(ptr, len))
        else {
            return FfiSlice::empty();
        };
        let indices =
            completion::rank_indices_with_flags(&req.typed, &req.candidates, &req.has_snippet);
        if indices.is_empty() {
            return FfiSlice::empty();
        }
        let mut out = Vec::with_capacity(indices.len() * 4);
        for idx in indices {
            out.extend_from_slice(&(idx as u32).to_le_bytes());
        }
        FfiSlice::from_vec(out)
    })
}

#[no_mangle]
pub unsafe extern "C" fn flclash_editor_parse_yaml_line(ptr: *const u8, len: usize) -> FfiSlice {
    guard_slice(|| {
        if ptr.is_null() || len == 0 {
            return FfiSlice::empty();
        }
        let Ok(line) = std::str::from_utf8(std::slice::from_raw_parts(ptr, len)) else {
            return FfiSlice::empty();
        };
        let Some(parsed) = yaml_lines::parse_yaml_line(line) else {
            return FfiSlice::empty();
        };
        match serde_json::to_vec(&parsed) {
            Ok(encoded) => FfiSlice::from_vec(encoded),
            Err(_) => FfiSlice::empty(),
        }
    })
}

/// Replaces all matches literally (without `$1` expansion).
/// Writes `0` to `out_err` on success, `-1` on invalid UTF-8 or regex.
#[no_mangle]
pub unsafe extern "C" fn flclash_editor_replace_all(
    text_ptr: *const u8,
    text_len: usize,
    query_ptr: *const u8,
    query_len: usize,
    repl_ptr: *const u8,
    repl_len: usize,
    flags: u32,
    out_err: *mut i32,
) -> FfiSlice {
    guard_slice(|| {
        if !out_err.is_null() {
            *out_err = 0;
        }
        if text_ptr.is_null() || text_len == 0 {
            return FfiSlice::empty();
        }
        let Ok(text) = std::str::from_utf8(std::slice::from_raw_parts(text_ptr, text_len)) else {
            if !out_err.is_null() {
                *out_err = -1;
            }
            return FfiSlice::empty();
        };
        if query_ptr.is_null() || query_len == 0 {
            return FfiSlice::from_vec(text.as_bytes().to_vec());
        }
        let Ok(query) = std::str::from_utf8(std::slice::from_raw_parts(query_ptr, query_len))
        else {
            if !out_err.is_null() {
                *out_err = -1;
            }
            return FfiSlice::empty();
        };
        let replacement = if repl_ptr.is_null() || repl_len == 0 {
            ""
        } else {
            let Ok(r) = std::str::from_utf8(std::slice::from_raw_parts(repl_ptr, repl_len)) else {
                if !out_err.is_null() {
                    *out_err = -1;
                }
                return FfiSlice::empty();
            };
            r
        };
        match search::replace_all_in_str(
            text,
            query,
            replacement,
            flags & FLAG_REGEX != 0,
            flags & FLAG_CASE_SENSITIVE != 0,
            flags & FLAG_WHOLE_WORD != 0,
        ) {
            Ok(out) => FfiSlice::from_vec(out.into_bytes()),
            Err(_) => {
                if !out_err.is_null() {
                    *out_err = -1;
                }
                FfiSlice::empty()
            }
        }
    })
}

#[no_mangle]
pub unsafe extern "C" fn flclash_editor_unquote_yaml(ptr: *const u8, len: usize) -> FfiSlice {
    guard_slice(|| {
        if ptr.is_null() || len == 0 {
            return FfiSlice::empty();
        }
        let Ok(text) = std::str::from_utf8(std::slice::from_raw_parts(ptr, len)) else {
            return FfiSlice::empty();
        };
        FfiSlice::from_vec(yaml_lines::unquote_yaml(text).into_bytes())
    })
}

#[no_mangle]
pub unsafe extern "C" fn flclash_editor_relax_yaml_scalar(ptr: *const u8, len: usize) -> FfiSlice {
    guard_slice(|| {
        if ptr.is_null() || len == 0 {
            return FfiSlice::empty();
        }
        let Ok(text) = std::str::from_utf8(std::slice::from_raw_parts(ptr, len)) else {
            return FfiSlice::empty();
        };
        FfiSlice::from_vec(yaml_lines::relax_yaml_scalar(text).into_bytes())
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::ffi_common::flclash_buf_free;

    #[test]
    fn ffi_find_reports_regex_error_and_hits() {
        let text = b"alpha beta alpha";
        let query = b"alpha";
        let mut err = 0i32;
        let slice = unsafe {
            flclash_editor_find(
                text.as_ptr(),
                text.len(),
                query.as_ptr(),
                query.len(),
                FLAG_CASE_SENSITIVE | FLAG_WHOLE_WORD,
                16,
                &mut err,
            )
        };
        assert_eq!(err, 0);
        assert_eq!(slice.len, 16);
        unsafe { flclash_buf_free(slice.ptr, slice.len, slice.cap) };

        let bad = b"[unclosed";
        let slice2 = unsafe {
            flclash_editor_find(
                text.as_ptr(),
                text.len(),
                bad.as_ptr(),
                bad.len(),
                FLAG_REGEX,
                16,
                &mut err,
            )
        };
        assert_eq!(err, -1);
        assert!(slice2.ptr.is_null());
    }
}
