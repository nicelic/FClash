pub mod api;
mod editor;
#[cfg(not(target_os = "android"))]
mod ffi_ipc;
mod frb_generated;
mod hotkey;
mod ipc;
mod script;
