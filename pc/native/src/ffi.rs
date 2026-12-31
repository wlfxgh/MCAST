//! C ABI exports for Flutter Windows Dart FFI, C++ TextureRegistrar and the uninstaller.

use std::ffi::{CStr, CString, c_char};

use crate::controller::{PcController, StateCallback};
use crate::identity::Identity;
use crate::render::FrameCallback;

#[unsafe(no_mangle)]
pub extern "C" fn mcast_pc_create() -> *mut PcController {
    Box::into_raw(Box::new(PcController::new()))
}

/// # Safety
/// `ptr` must be a valid pointer returned by `mcast_pc_create` or null.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn mcast_pc_destroy(ptr: *mut PcController) {
    if !ptr.is_null() {
        unsafe { drop(Box::from_raw(ptr)) };
    }
}

/// # Safety
/// `ptr` must be valid.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn mcast_pc_set_frame_callback(ptr: *mut PcController, cb: Option<FrameCallback>, user_data: usize) {
    if let Some(c) = unsafe { ptr.as_ref() } {
        c.set_frame_callback(cb, user_data);
    }
}

/// # Safety
/// `ptr` must be valid.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn mcast_pc_set_state_callback(ptr: *mut PcController, cb: Option<StateCallback>, user_data: usize) {
    if let Some(c) = unsafe { ptr.as_ref() } {
        c.set_state_callback(cb, user_data);
    }
}

/// # Safety
/// `ptr` must be valid.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn mcast_pc_start(ptr: *mut PcController) {
    if let Some(c) = unsafe { ptr.as_ref() } {
        c.start();
    }
}

/// # Safety
/// `ptr` must be valid. Returned string must be freed with `mcast_pc_free_string`.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn mcast_pc_snapshot_json(ptr: *mut PcController) -> *mut c_char {
    let Some(c) = (unsafe { ptr.as_ref() }) else { return std::ptr::null_mut() };
    CString::new(c.snapshot_json()).map(CString::into_raw).unwrap_or(std::ptr::null_mut())
}

/// # Safety
/// `s` must be a pointer returned by `mcast_pc_snapshot_json` or null.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn mcast_pc_free_string(s: *mut c_char) {
    if !s.is_null() {
        unsafe { drop(CString::from_raw(s)) };
    }
}

/// # Safety
/// `ptr` must be valid and `data` must point to at least `len` bytes.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn mcast_pc_send_control(ptr: *mut PcController, data: *const u8, len: usize) {
    if let Some(c) = unsafe { ptr.as_ref() } {
        if !data.is_null() && len > 0 {
            let slice = unsafe { std::slice::from_raw_parts(data, len) };
            c.send_control(slice);
        }
    }
}

/// # Safety
/// `ptr` must be valid and `data` must point to at least `len` bytes.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn mcast_pc_send_move(ptr: *mut PcController, data: *const u8, len: usize) {
    if let Some(c) = unsafe { ptr.as_ref() } {
        if !data.is_null() && len > 0 {
            let slice = unsafe { std::slice::from_raw_parts(data, len) };
            c.send_move(slice);
        }
    }
}

/// # Safety
/// `ptr` must be valid.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn mcast_pc_toggle_option(ptr: *mut PcController, bit: u32) {
    if let Some(c) = unsafe { ptr.as_ref() } {
        c.toggle_option(bit);
    }
}

/// # Safety
/// `ptr` must be valid.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn mcast_pc_set_options(ptr: *mut PcController, opts: u32) {
    if let Some(c) = unsafe { ptr.as_ref() } {
        c.set_options(opts);
    }
}

/// # Safety
/// `ptr` must be valid.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn mcast_pc_set_always_on_top(ptr: *mut PcController, on: bool) {
    if let Some(c) = unsafe { ptr.as_ref() } {
        c.set_always_on_top(on);
    }
}

/// # Safety
/// `ptr` must be valid.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn mcast_pc_set_swap_nav_keys(ptr: *mut PcController, on: bool) {
    if let Some(c) = unsafe { ptr.as_ref() } {
        c.set_swap_nav_keys(on);
    }
}

/// # Safety
/// `ptr` must be valid.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn mcast_pc_set_close_to_tray(ptr: *mut PcController, on: bool) {
    if let Some(c) = unsafe { ptr.as_ref() } {
        c.set_close_to_tray(on);
    }
}

/// # Safety
/// `ptr` must be valid.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn mcast_pc_set_remember_window_size(ptr: *mut PcController, on: bool) {
    if let Some(c) = unsafe { ptr.as_ref() } {
        c.set_remember_window_size(on);
    }
}

/// # Safety
/// `ptr` must be valid.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn mcast_pc_set_window_idle_size(ptr: *mut PcController, w: u16, h: u16) {
    if let Some(c) = unsafe { ptr.as_ref() } {
        c.set_window_idle_size(w, h);
    }
}

/// # Safety
/// `ptr` must be valid.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn mcast_pc_set_window_live_long(ptr: *mut PcController, long_edge: u16) {
    if let Some(c) = unsafe { ptr.as_ref() } {
        c.set_window_live_long(long_edge);
    }
}

/// # Safety
/// `ptr` must be valid.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn mcast_pc_reset_window_size(ptr: *mut PcController) {
    if let Some(c) = unsafe { ptr.as_ref() } {
        c.reset_window_size();
    }
}

/// # Safety
/// `ptr` must be valid.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn mcast_pc_set_theme_mode(ptr: *mut PcController, mode: u8) {
    if let Some(c) = unsafe { ptr.as_ref() } {
        c.set_theme_mode(mode);
    }
}

/// # Safety
/// `ptr` must be valid.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn mcast_pc_set_theme_style(ptr: *mut PcController, style: u8) {
    if let Some(c) = unsafe { ptr.as_ref() } {
        c.set_theme_style(style);
    }
}

/// # Safety
/// `ptr` must be valid.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn mcast_pc_set_language(ptr: *mut PcController, lang: u8) {
    if let Some(c) = unsafe { ptr.as_ref() } {
        c.set_language(lang);
    }
}

/// # Safety
/// `ptr` must be valid.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn mcast_pc_set_resolution(ptr: *mut PcController, max_short: u16) {
    if let Some(c) = unsafe { ptr.as_ref() } {
        c.set_resolution(max_short);
    }
}

/// # Safety
/// `ptr` must be valid.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn mcast_pc_set_transport_mode(ptr: *mut PcController, mode: u8) {
    if let Some(c) = unsafe { ptr.as_ref() } {
        c.set_transport_mode(mode);
    }
}

/// # Safety
/// `ptr` must be valid.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn mcast_pc_set_file_only(ptr: *mut PcController, on: bool) {
    if let Some(c) = unsafe { ptr.as_ref() } {
        c.set_file_only(on);
    }
}

/// # Safety
/// `ptr` must be valid.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn mcast_pc_request_start_cast(ptr: *mut PcController) {
    if let Some(c) = unsafe { ptr.as_ref() } {
        c.request_start_cast();
    }
}

/// # Safety
/// `ptr` must be valid.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn mcast_pc_set_hotspot(ptr: *mut PcController, on: bool) {
    if let Some(c) = unsafe { ptr.as_ref() } {
        c.set_hotspot(on);
    }
}

/// # Safety
/// `ptr` must be valid.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn mcast_pc_switch_channel(ptr: *mut PcController, mode: u8) {
    if let Some(c) = unsafe { ptr.as_ref() } {
        c.request_channel_switch(mode);
    }
}

/// # Safety
/// `ptr` must be valid.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn mcast_pc_dismiss_notice(ptr: *mut PcController) {
    if let Some(c) = unsafe { ptr.as_ref() } {
        c.dismiss_notice();
    }
}

/// # Safety
/// `ptr` must be valid.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn mcast_pc_pull_clipboard(ptr: *mut PcController) {
    if let Some(c) = unsafe { ptr.as_ref() } {
        c.pull_clipboard();
    }
}

/// # Safety
/// `ptr` must be valid.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn mcast_pc_sync_clipboard_out(ptr: *mut PcController) {
    if let Some(c) = unsafe { ptr.as_ref() } {
        c.sync_clipboard_out();
    }
}

/// # Safety
/// `ptr` must be valid and `path` must be a valid NUL-terminated UTF-8 string.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn mcast_pc_send_file(ptr: *mut PcController, path: *const c_char) {
    if let (Some(c), false) = (unsafe { ptr.as_ref() }, path.is_null()) {
        if let Ok(s) = unsafe { CStr::from_ptr(path) }.to_str() {
            c.send_file(s);
        }
    }
}

/// # Safety
/// `ptr` must be valid.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn mcast_pc_cancel_file(ptr: *mut PcController, id: u32) {
    if let Some(c) = unsafe { ptr.as_ref() } {
        c.cancel_file(id);
    }
}

/// # Safety
/// `ptr` must be valid.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn mcast_pc_disconnect(ptr: *mut PcController) {
    if let Some(c) = unsafe { ptr.as_ref() } {
        c.disconnect();
    }
}

/// # Safety
/// `ptr` must be valid and `id_hex` must be a valid NUL-terminated UTF-8 string.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn mcast_pc_unpair_peer(ptr: *mut PcController, id_hex: *const c_char) {
    if let (Some(c), false) = (unsafe { ptr.as_ref() }, id_hex.is_null()) {
        if let Ok(s) = unsafe { CStr::from_ptr(id_hex) }.to_str() {
            c.unpair_peer(s);
        }
    }
}

/// # Safety
/// `ptr` must be valid. Returned string must be freed with `mcast_pc_free_string`.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn mcast_pc_export_logs(ptr: *mut PcController) -> *mut c_char {
    let Some(c) = (unsafe { ptr.as_ref() }) else { return std::ptr::null_mut() };
    let msg = match c.export_logs() {
        Ok(path) => path,
        Err(err) => format!("ERROR:{err}"),
    };
    CString::new(msg).map(CString::into_raw).unwrap_or(std::ptr::null_mut())
}

/// Removes the Windows CNG identity key and peer store (for reset and uninstaller).
#[unsafe(no_mangle)]
pub extern "C" fn mcast_pc_delete_identity() -> bool {
    Identity::delete().is_ok()
}
