use crate::editor::{self, Buffer};
use flutter_rust_bridge::frb;

#[derive(Clone, Debug)]
pub struct RustFoldRange {
    pub start_line: i32,
    pub end_line: i32,
}

#[derive(Clone, Debug)]
pub struct GuideBlock {
    pub start_line: i32,
    pub end_line: i32,
    pub indent_level: i32,
    pub leading_spaces: i32,
}

#[frb(opaque)]
pub struct RopeBridge {
    buffer: Buffer,
}

impl RopeBridge {
    #[frb(sync)]
    pub fn create(initial_text: String) -> Self {
        Self {
            buffer: Buffer::new(&initial_text),
        }
    }

    #[frb(sync)]
    pub fn len_chars(&self) -> usize {
        self.buffer.len_chars()
    }

    #[frb(sync)]
    pub fn get_text(&self) -> String {
        self.buffer.text()
    }

    #[frb(sync)]
    pub fn insert(&self, char_idx: usize, text: String) {
        self.buffer.insert(char_idx, &text)
    }

    #[frb(sync)]
    pub fn remove(&self, start: usize, end: usize) {
        self.buffer.remove(start, end)
    }

    #[frb(sync)]
    pub fn slice(&self, start: usize, end: usize) -> String {
        self.buffer.slice(start, end)
    }

    #[frb(sync)]
    pub fn char_to_line(&self, char_idx: usize) -> usize {
        self.buffer.char_to_line(char_idx)
    }

    #[frb(sync)]
    pub fn line_to_char(&self, line_idx: usize) -> usize {
        self.buffer.line_to_char(line_idx)
    }

    #[frb(sync)]
    pub fn line(&self, line_idx: usize) -> String {
        self.buffer.line(line_idx)
    }

    #[frb(sync)]
    pub fn len_lines(&self) -> usize {
        self.buffer.len_lines()
    }

    #[frb(sync)]
    pub fn cached_lines_range(&self, start_line: usize, end_line: usize) -> Vec<String> {
        self.buffer.lines(start_line, end_line)
    }
}

pub fn folds_compute_all(rope: &RopeBridge, tab_size: usize) -> Vec<RustFoldRange> {
    editor::compute_folds(&rope.buffer.snapshot(), tab_size)
}

#[frb(sync)]
pub fn folds_find_matching_bracket(rope: &RopeBridge, target_offset: usize) -> Option<usize> {
    editor::find_matching_bracket(&rope.buffer.rope(), target_offset)
}

#[frb(sync)]
pub fn guides_compute_viewport(
    rope: &RopeBridge,
    first_visible: usize,
    last_visible: usize,
    tab_size: usize,
) -> Vec<GuideBlock> {
    editor::compute_guides(&rope.buffer.rope(), first_visible, last_visible, tab_size)
}

pub fn words_extract(rope: &RopeBridge) -> Vec<String> {
    editor::extract_words(&rope.buffer.snapshot())
}

pub fn clipboard_encode_set_data(text: String) -> Result<Vec<u8>, String> {
    let payload = serde_json::json!({
        "method": "Clipboard.setData",
        "args": { "text": text },
    });
    serde_json::to_vec(&payload).map_err(|e| e.to_string())
}

#[derive(Clone, Debug)]
pub struct ClipboardDecodeResult {
    pub text: Option<String>,
    pub error_kind: Option<String>,
    pub error_code: Option<String>,
    pub error_message: Option<String>,
    pub error_details_json: Option<String>,
}

pub fn clipboard_decode_text_reply(bytes: Vec<u8>) -> ClipboardDecodeResult {
    let format_err = |msg: String| ClipboardDecodeResult {
        text: None,
        error_kind: Some("format".to_string()),
        error_code: None,
        error_message: Some(msg),
        error_details_json: None,
    };
    let value: serde_json::Value = match serde_json::from_slice(&bytes) {
        Ok(value) => value,
        Err(err) => return format_err(err.to_string()),
    };
    let Some(arr) = value.as_array() else {
        return format_err("Invalid envelope".to_string());
    };
    if arr.len() == 1 {
        let text = arr[0]
            .as_object()
            .and_then(|m| m.get("text"))
            .and_then(|v| v.as_str())
            .map(ToString::to_string);
        return ClipboardDecodeResult {
            text,
            error_kind: None,
            error_code: None,
            error_message: None,
            error_details_json: None,
        };
    }
    if arr.len() == 3 && arr[0].is_string() && (arr[1].is_null() || arr[1].is_string()) {
        let details_json = if arr[2].is_null() {
            None
        } else {
            serde_json::to_string(&arr[2]).ok()
        };
        return ClipboardDecodeResult {
            text: None,
            error_kind: Some("platform".to_string()),
            error_code: arr[0].as_str().map(ToString::to_string),
            error_message: arr[1].as_str().map(ToString::to_string),
            error_details_json: details_json,
        };
    }
    format_err("Invalid envelope".to_string())
}
