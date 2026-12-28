//! Windows clipboard read/write and decoupled message-only listener thread.

use std::sync::mpsc::Sender;
use std::thread::JoinHandle;

use windows::Win32::Foundation::*;
use windows::Win32::System::DataExchange::*;
use windows::Win32::System::LibraryLoader::GetModuleHandleW;
use windows::Win32::System::Memory::*;
use windows::Win32::System::Ole::CF_UNICODETEXT;
use windows::Win32::UI::WindowsAndMessaging::*;
use windows::core::*;

fn open(hwnd: Option<HWND>) -> bool {
    for _ in 0..5 {
        if unsafe { OpenClipboard(hwnd) }.is_ok() {
            return true;
        }
        std::thread::sleep(std::time::Duration::from_millis(10));
    }
    false
}

pub fn read(hwnd: Option<HWND>) -> Option<String> {
    unsafe {
        // Password managers mark secrets with this format; never sync them.
        let secret = RegisterClipboardFormatW(w!("ExcludeClipboardContentFromMonitorProcessing"));
        if secret != 0 && IsClipboardFormatAvailable(secret).is_ok() {
            return None;
        }
        IsClipboardFormatAvailable(CF_UNICODETEXT.0 as u32).ok()?;
        if !open(hwnd) {
            return None;
        }
        let mut out = None;
        if let Ok(h) = GetClipboardData(CF_UNICODETEXT.0 as u32) {
            let g = HGLOBAL(h.0);
            let p = GlobalLock(g) as *const u16;
            if !p.is_null() {
                let max = GlobalSize(g) / 2;
                let s = std::slice::from_raw_parts(p, max);
                let n = s.iter().position(|&c| c == 0).unwrap_or(max);
                out = Some(String::from_utf16_lossy(&s[..n]));
                let _ = GlobalUnlock(g);
            }
        }
        let _ = CloseClipboard();
        out
    }
}

pub fn write(s: &str) -> bool {
    unsafe {
        let w: Vec<u16> = s.encode_utf16().chain(Some(0)).collect();
        let Ok(g) = GlobalAlloc(GMEM_MOVEABLE, w.len() * 2) else { return false };
        let p = GlobalLock(g) as *mut u16;
        if p.is_null() {
            let _ = GlobalFree(Some(g));
            return false;
        }
        std::ptr::copy_nonoverlapping(w.as_ptr(), p, w.len());
        let _ = GlobalUnlock(g);
        if !open(None) {
            let _ = GlobalFree(Some(g));
            return false;
        }
        let _ = EmptyClipboard();
        let ok = SetClipboardData(CF_UNICODETEXT.0 as u32, Some(HANDLE(g.0))).is_ok();
        if !ok {
            let _ = GlobalFree(Some(g));
        }
        let _ = CloseClipboard();
        ok
    }
}

thread_local! {
    static CLIP_TX: std::cell::RefCell<Option<Sender<String>>> = const { std::cell::RefCell::new(None) };
}

unsafe extern "system" fn clip_wndproc(hwnd: HWND, msg: u32, wp: WPARAM, lp: LPARAM) -> LRESULT {
    if msg == WM_CLIPBOARDUPDATE {
        if let Some(text) = read(Some(hwnd)) {
            if !text.is_empty() {
                CLIP_TX.with(|c| {
                    if let Some(tx) = c.borrow().as_ref() {
                        let _ = tx.send(text);
                    }
                });
            }
        }
        return LRESULT(0);
    }
    if msg == WM_DESTROY {
        unsafe {
            let _ = RemoveClipboardFormatListener(hwnd);
            PostQuitMessage(0);
        }
        return LRESULT(0);
    }
    unsafe { DefWindowProcW(hwnd, msg, wp, lp) }
}

pub struct ClipMonitor {
    hwnd: usize,
    thread: Option<JoinHandle<()>>,
}

impl ClipMonitor {
    /// Spawns a background `HWND_MESSAGE` window that listens for local clipboard updates.
    pub fn start(tx: Sender<String>) -> Result<ClipMonitor> {
        let (htx, hrx) = std::sync::mpsc::channel::<isize>();
        let thread = std::thread::Builder::new()
            .name("mcast-clip".into())
            .spawn(move || unsafe {
                CLIP_TX.with(|c| *c.borrow_mut() = Some(tx));
                let Ok(inst) = GetModuleHandleW(None) else {
                    let _ = htx.send(0);
                    return;
                };
                let inst: HINSTANCE = inst.into();
                let cls = w!("mcast-clip-msg");
                RegisterClassExW(&WNDCLASSEXW {
                    cbSize: size_of::<WNDCLASSEXW>() as u32,
                    lpfnWndProc: Some(clip_wndproc),
                    hInstance: inst,
                    lpszClassName: cls,
                    ..Default::default()
                });
                let hwnd = CreateWindowExW(
                    WINDOW_EX_STYLE(0),
                    cls,
                    w!(""),
                    WINDOW_STYLE(0),
                    0,
                    0,
                    0,
                    0,
                    Some(HWND_MESSAGE),
                    None,
                    Some(inst),
                    None,
                );
                let Ok(hwnd) = hwnd else {
                    let _ = htx.send(0);
                    return;
                };
                let _ = AddClipboardFormatListener(hwnd);
                let _ = htx.send(hwnd.0 as isize);
                let mut msg = MSG::default();
                while GetMessageW(&mut msg, None, 0, 0).as_bool() {
                    let _ = TranslateMessage(&msg);
                    DispatchMessageW(&msg);
                }
                CLIP_TX.with(|c| *c.borrow_mut() = None);
            })
            .map_err(|_| Error::empty())?;
        let hwnd = hrx.recv().unwrap_or(0);
        if hwnd == 0 {
            let _ = thread.join();
            return Err(Error::empty());
        }
        Ok(ClipMonitor { hwnd: hwnd as usize, thread: Some(thread) })
    }
}

impl Drop for ClipMonitor {
    fn drop(&mut self) {
        unsafe {
            let _ = PostMessageW(Some(HWND(self.hwnd as _)), WM_CLOSE, WPARAM(0), LPARAM(0));
        }
        if let Some(t) = self.thread.take() {
            let _ = t.join();
        }
    }
}
