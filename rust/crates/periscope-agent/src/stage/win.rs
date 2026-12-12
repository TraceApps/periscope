//! The layer on Windows: a layered window over each monitor, see-through
//! where nothing's drawn, never activated, click-through everywhere
//! (WS_EX_TRANSPARENT), topmost, out of the task bar, and left out of every
//! screen capture (WDA_EXCLUDEFROMCAPTURE, Windows 10 2004 and later), so
//! the picture the viewer gets never has the strokes it draws itself.
//!
//! Made by the process on the session's desktop: under the service, its
//! worker (SYSTEM), whose windows can go on the sign-in screen's and UAC's
//! desktop. A thread with windows can't move to another desktop, so when
//! the input moves (a UAC prompt, the lock screen) the windows go, the
//! thread follows (win/desktop.rs) and makes them again there.
//!
//! The thread is per-monitor DPI aware, so each window's pixels are the
//! monitor's own, as the capture's (DXGI's desktop coordinates) are.

use anyhow::{Context as _, Result};
use windows::Win32::Foundation::{COLORREF, HWND, LPARAM, LRESULT, POINT, SIZE, WPARAM};
use windows::Win32::Graphics::Gdi::{
    AC_SRC_ALPHA, AC_SRC_OVER, BI_RGB, BITMAPINFO, BITMAPINFOHEADER, BLENDFUNCTION, CreateCompatibleDC, CreateDIBSection, DIB_RGB_COLORS, DeleteDC,
    DeleteObject, GetDC, HBITMAP, HDC, HGDIOBJ, ReleaseDC, SelectObject,
};
use windows::Win32::System::LibraryLoader::GetModuleHandleW;
use windows::Win32::UI::WindowsAndMessaging::{
    CreateWindowExW, DefWindowProcW, DestroyWindow, DispatchMessageW, HWND_TOPMOST, MSG, PM_REMOVE, PeekMessageW, RegisterClassW, SW_SHOWNOACTIVATE,
    SWP_NOACTIVATE, SWP_NOMOVE, SWP_NOSIZE, SetWindowDisplayAffinity, SetWindowPos, ShowWindow, TranslateMessage, ULW_ALPHA, UpdateLayeredWindow,
    WDA_EXCLUDEFROMCAPTURE, WNDCLASSW, WS_EX_LAYERED, WS_EX_NOACTIVATE, WS_EX_TOOLWINDOW, WS_EX_TOPMOST, WS_EX_TRANSPARENT, WS_POPUP,
};
use windows::core::PCWSTR;

use super::raster::{Pixels, Px};
use super::{Backend, Rect, Surface};

/// Whether Windows leaves the layer out of screen captures here (2004,
/// build 19041, and later).
pub fn excluded_from_capture() -> bool {
    use windows::Win32::System::Registry::HKEY_LOCAL_MACHINE;
    static BUILD: std::sync::OnceLock<u32> = std::sync::OnceLock::new();
    *BUILD.get_or_init(|| {
        crate::win::machine::registry(HKEY_LOCAL_MACHINE, r"SOFTWARE\Microsoft\Windows NT\CurrentVersion", "CurrentBuildNumber").and_then(|b| b.parse().ok()).unwrap_or(0)
    }) >= 19041
}

struct Win {
    hwnd: HWND,
    dc: HDC,
    bitmap: HBITMAP,
    old: HGDIOBJ,
    bits: *mut u8,
    at: (i32, i32),
    size: (usize, usize),
}

pub struct Layer {
    windows: Vec<Win>,
    /// The desktop its windows are on.
    desktop: String,
}

// SAFETY: made and used on the stage's thread only.
unsafe impl Send for Layer {}

unsafe extern "system" fn proc_(hwnd: HWND, msg: u32, wparam: WPARAM, lparam: LPARAM) -> LRESULT {
    // SAFETY: the default handling, for a window that does nothing.
    unsafe { DefWindowProcW(hwnd, msg, wparam, lparam) }
}

const CLASS: &str = "PeriscopeDrawLayer\0";

impl Layer {
    pub fn new() -> Result<Self> {
        // SAFETY: this thread's awareness only.
        unsafe {
            use windows::Win32::UI::HiDpi::{DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2, SetThreadDpiAwarenessContext};
            SetThreadDpiAwarenessContext(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2);
        }
        Ok(Self { windows: Vec::new(), desktop: String::new() })
    }

    fn close(&mut self) {
        for w in self.windows.drain(..) {
            // SAFETY: this thread's own window and GDI objects.
            unsafe {
                SelectObject(w.dc, w.old);
                let _ = DeleteObject(w.bitmap.into());
                let _ = DeleteDC(w.dc);
                let _ = DestroyWindow(w.hwnd);
            }
        }
    }
}

impl Backend for Layer {
    fn open(&mut self, monitors: &[Rect]) -> Result<Vec<Surface>> {
        self.close();
        // To the desktop with the input (the service's worker reaches the
        // sign-in screen's and UAC's; a person's agent stays on its own).
        crate::win::desktop::follow_input();
        self.desktop = crate::win::desktop::input_name();
        let class: Vec<u16> = CLASS.encode_utf16().collect();
        let mut out = Vec::new();
        // SAFETY: a window class and windows of it on this thread, whose
        // loop (tick) pumps their messages; GDI objects of the right size.
        unsafe {
            let instance = GetModuleHandleW(None)?;
            let wc = WNDCLASSW { lpfnWndProc: Some(proc_), hInstance: instance.into(), lpszClassName: PCWSTR(class.as_ptr()), ..Default::default() };
            RegisterClassW(&wc);
            for m in monitors {
                let hwnd = CreateWindowExW(
                    WS_EX_LAYERED | WS_EX_TRANSPARENT | WS_EX_NOACTIVATE | WS_EX_TOOLWINDOW | WS_EX_TOPMOST,
                    PCWSTR(class.as_ptr()),
                    PCWSTR(class.as_ptr()),
                    WS_POPUP,
                    m.x,
                    m.y,
                    m.width as i32,
                    m.height as i32,
                    None,
                    None,
                    Some(instance.into()),
                    None,
                )
                .context("couldn't make the layer's window")?;
                if excluded_from_capture()
                    && let Err(e) = SetWindowDisplayAffinity(hwnd, WDA_EXCLUDEFROMCAPTURE)
                {
                    logln!("layer: not left out of the capture ({e}); the viewer sees the strokes in the picture too");
                }
                let dc = CreateCompatibleDC(None);
                let (w, h) = (m.width as usize, m.height as usize);
                let info = BITMAPINFO {
                    bmiHeader: BITMAPINFOHEADER {
                        biSize: std::mem::size_of::<BITMAPINFOHEADER>() as u32,
                        biWidth: w as i32,
                        biHeight: -(h as i32),
                        biPlanes: 1,
                        biBitCount: 32,
                        biCompression: BI_RGB.0,
                        ..Default::default()
                    },
                    ..Default::default()
                };
                let mut bits = std::ptr::null_mut();
                let bitmap = CreateDIBSection(Some(dc), &info, DIB_RGB_COLORS, &mut bits, None, 0)?;
                let old = SelectObject(dc, bitmap.into());
                std::ptr::write_bytes(bits.cast::<u8>(), 0, w * h * 4);
                let ui = windows::Win32::UI::HiDpi::GetDpiForWindow(hwnd) as f32 / 96.0;
                self.windows.push(Win { hwnd, dc, bitmap, old, bits: bits.cast(), at: (m.x, m.y), size: (w, h) });
                out.push(Surface { px_w: w, px_h: h, scale: 1.0, ui: if ui > 0.0 { ui } else { 1.0 } });
            }
        }
        logln!("layer: {} window(s) on {}{}", self.windows.len(), self.desktop, if excluded_from_capture() { ", left out of the capture" } else { "" });
        Ok(out)
    }

    fn present(&mut self, i: usize, px: &Pixels, dirty: Px) -> Result<()> {
        let w = &self.windows[i];
        let d = dirty.meet(px.all());
        // SAFETY: the DIB is w.size, the same as px; rows copied within both.
        unsafe {
            if !d.empty() && px.width == w.size.0 {
                let row = (d.r - d.l) as usize * 4;
                for y in d.t..d.b {
                    let at = (y as usize * px.width + d.l as usize) * 4;
                    std::ptr::copy_nonoverlapping(px.data.as_ptr().add(at), w.bits.add(at), row);
                }
            }
            let screen = GetDC(None);
            let blend = BLENDFUNCTION { BlendOp: AC_SRC_OVER as u8, BlendFlags: 0, SourceConstantAlpha: 255, AlphaFormat: AC_SRC_ALPHA as u8 };
            let done = UpdateLayeredWindow(
                w.hwnd,
                Some(screen),
                Some(&POINT { x: w.at.0, y: w.at.1 }),
                Some(&SIZE { cx: w.size.0 as i32, cy: w.size.1 as i32 }),
                Some(w.dc),
                Some(&POINT { x: 0, y: 0 }),
                COLORREF(0),
                Some(&blend),
                ULW_ALPHA,
            );
            ReleaseDC(None, screen);
            done.context("couldn't show the layer")?;
            let _ = ShowWindow(w.hwnd, SW_SHOWNOACTIVATE);
            // Above whatever came up since.
            let _ = SetWindowPos(w.hwnd, Some(HWND_TOPMOST), 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE);
        }
        Ok(())
    }

    fn tick(&mut self) -> bool {
        // SAFETY: this thread's messages.
        unsafe {
            let mut msg = MSG::default();
            while PeekMessageW(&mut msg, None, 0, 0, PM_REMOVE).as_bool() {
                let _ = TranslateMessage(&msg);
                DispatchMessageW(&msg);
            }
            // Above whatever came up since, while it's shown still too
            // (Privacy Mode's page; a window of the person's made topmost
            // after it). The shell's own bands (Start, notifications) sit
            // higher still, for a program without uiAccess (see BACKLOG).
            for w in &self.windows {
                let _ = SetWindowPos(w.hwnd, Some(HWND_TOPMOST), 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE);
            }
        }
        // Another desktop has the input (one this process can open): the
        // windows go there.
        let now = crate::win::desktop::input_name();
        now != "?" && now != self.desktop
    }
}

impl Drop for Layer {
    fn drop(&mut self) {
        self.close();
    }
}
