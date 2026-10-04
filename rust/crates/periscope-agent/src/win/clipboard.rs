//! The computer's clipboard on Windows, text, pictures and files, kept in
//! step with the viewer's, as Linux's clipboard.rs does. A hidden window
//! hears of every copy (AddClipboardFormatListener) and sets the clipboard
//! for the viewer's.
//!
//! Pictures: what browsers and Office copy as "PNG" is passed as is; a
//! plain bitmap (what Paint and screenshots copy) is turned into PNG. One
//! from the viewer goes on as both. Files are the paths Explorer copies.

use std::sync::mpsc::{Receiver, Sender, TryRecvError, channel};

use anyhow::Result;
use windows::Win32::Foundation::{HANDLE, HGLOBAL, HWND, LPARAM, LRESULT, WPARAM};
use windows::Win32::System::DataExchange::{
    AddClipboardFormatListener, CloseClipboard, EmptyClipboard, GetClipboardData, GetClipboardSequenceNumber,
    IsClipboardFormatAvailable, OpenClipboard, RegisterClipboardFormatW, SetClipboardData,
};
use windows::Win32::System::LibraryLoader::GetModuleHandleW;
use windows::Win32::System::Memory::{GMEM_MOVEABLE, GlobalAlloc, GlobalLock, GlobalSize, GlobalUnlock};
use windows::Win32::UI::Shell::{DROPFILES, DragQueryFileW, HDROP};
use windows::Win32::UI::WindowsAndMessaging::*;
use windows::core::PCWSTR;

use super::wide;

/// The most text passed either way: a data channel message's worth.
#[allow(dead_code)]
pub const MOST: usize = 200_000;

/// The biggest picture passed either way.
pub const MOST_IMAGE: usize = 32 << 20;

/// What's copied: text, a picture as PNG, or files (their full paths).
#[derive(Clone, PartialEq, Debug)]
pub enum Clip {
    Text(String),
    Image(Vec<u8>),
    Files(Vec<String>),
}

/// The clipboard: set it with [Clipboard::set], and hear of every copy made
/// on the computer from [Clipboard::changes].
pub struct Clipboard {
    set: Sender<Clip>,
    pub changes: Receiver<Clip>,
    /// The clipboard thread's window, to wake it at once ([Clipboard::set_now]).
    hwnd: isize,
    /// Said by the clipboard thread each time it has set the clipboard.
    done: Receiver<()>,
}

impl Clipboard {
    #[allow(dead_code)]
    pub fn set(&self, clip: Clip) {
        let _ = self.set.send(clip);
    }

    /// Sets it and waits (a moment at most) until it's set: what's pasted
    /// next (the viewer's Ctrl+V right behind its text) gets the new text,
    /// not the old.
    pub fn set_now(&self, clip: Clip) {
        while self.done.try_recv().is_ok() {}
        let _ = self.set.send(clip);
        // SAFETY: a message to the clipboard thread's own window.
        unsafe {
            let _ = PostMessageW(Some(HWND(self.hwnd as *mut _)), WM_APP, WPARAM(0), LPARAM(0));
        }
        let _ = self.done.recv_timeout(std::time::Duration::from_millis(300));
    }

    pub fn setter(&self) -> Sender<Clip> {
        self.set.clone()
    }
}

const CF_UNICODETEXT: u32 = 13;
const CF_HDROP: u32 = 15;
const CF_DIB: u32 = 8;
const CF_DIBV5: u32 = 17;

pub fn start() -> Result<Clipboard> {
    let (set, to_set) = channel::<Clip>();
    let (changed, changes) = channel::<Clip>();
    let (ready, started) = channel::<Result<isize, String>>();
    let (set_done, done) = channel::<()>();
    std::thread::Builder::new().name("clipboard".into()).spawn(move || {
        if let Err(e) = run(to_set, changed, &ready, set_done) {
            let _ = ready.send(Err(e.to_string()));
        }
    })?;
    match started.recv() {
        Ok(Ok(hwnd)) => Ok(Clipboard { set, changes, hwnd, done }),
        Ok(Err(e)) => anyhow::bail!("no clipboard: {e}"),
        Err(_) => anyhow::bail!("no clipboard"),
    }
}

struct Formats {
    png: u32,
    drop_effect: u32,
}

fn run(to_set: Receiver<Clip>, changed: Sender<Clip>, ready: &Sender<Result<isize, String>>, set_done: Sender<()>) -> windows::core::Result<()> {
    // SAFETY: a message-only window of this thread's, and its loop.
    unsafe {
        let instance = GetModuleHandleW(None)?;
        let class = wide("PeriscopeAgentClipboard");
        let wc = WNDCLASSW {
            lpfnWndProc: Some(DefWindowProcW_),
            hInstance: instance.into(),
            lpszClassName: PCWSTR(class.as_ptr()),
            ..Default::default()
        };
        RegisterClassW(&wc);
        let hwnd = CreateWindowExW(
            WINDOW_EX_STYLE(0),
            PCWSTR(class.as_ptr()),
            PCWSTR(class.as_ptr()),
            WINDOW_STYLE(0),
            0,
            0,
            0,
            0,
            Some(HWND_MESSAGE),
            None,
            Some(instance.into()),
            None,
        )?;
        AddClipboardFormatListener(hwnd)?;
        let formats = Formats {
            png: RegisterClipboardFormatW(PCWSTR(wide("PNG").as_ptr())),
            drop_effect: RegisterClipboardFormatW(PCWSTR(wide("Preferred DropEffect").as_ptr())),
        };
        // What this set itself, so it isn't sent back as the computer's.
        let mut own = 0u32;
        let _ = ready.send(Ok(hwnd.0 as isize));
        SetTimer(Some(hwnd), 1, 50, None);
        let mut msg = MSG::default();
        while GetMessageW(&mut msg, None, 0, 0).as_bool() {
            match msg.message {
                WM_CLIPBOARDUPDATE => {
                    if GetClipboardSequenceNumber() == own {
                        continue;
                    }
                    if let Some(clip) = read(hwnd, &formats)
                        && changed.send(clip).is_err()
                    {
                        return Ok(());
                    }
                }
                // Woken at once (set_now), or each 50 ms.
                WM_TIMER | WM_APP => loop {
                    match to_set.try_recv() {
                        Ok(clip) => {
                            if write(hwnd, &formats, &clip) {
                                own = GetClipboardSequenceNumber();
                                if crate::diagnostics::on() {
                                    logln!("clipboard: set here");
                                }
                            } else {
                                logln!("clipboard: couldn't set it here (another program held it)");
                            }
                            let _ = set_done.send(());
                        }
                        Err(TryRecvError::Empty) => break,
                        Err(TryRecvError::Disconnected) => return Ok(()),
                    }
                },
                _ => {
                    let _ = TranslateMessage(&msg);
                    DispatchMessageW(&msg);
                }
            }
        }
    }
    Ok(())
}

#[allow(non_snake_case)]
unsafe extern "system" fn DefWindowProcW_(hwnd: HWND, msg: u32, wparam: WPARAM, lparam: LPARAM) -> LRESULT {
    // SAFETY: the default handling.
    unsafe { DefWindowProcW(hwnd, msg, wparam, lparam) }
}

/// The clipboard opened, a few tries (another program may be holding it
/// for a moment).
unsafe fn open(hwnd: HWND) -> bool {
    for _ in 0..10 {
        // SAFETY: the window is this thread's.
        if unsafe { OpenClipboard(Some(hwnd)) }.is_ok() {
            return true;
        }
        std::thread::sleep(std::time::Duration::from_millis(15));
    }
    false
}

/// A global memory block's bytes, copied.
unsafe fn bytes(handle: HANDLE) -> Option<Vec<u8>> {
    let global = HGLOBAL(handle.0);
    // SAFETY: the clipboard's own block, locked while it's copied.
    unsafe {
        let size = GlobalSize(global);
        let ptr = GlobalLock(global) as *const u8;
        if ptr.is_null() {
            return None;
        }
        let data = std::slice::from_raw_parts(ptr, size).to_vec();
        let _ = GlobalUnlock(global);
        Some(data)
    }
}

fn read(hwnd: HWND, formats: &Formats) -> Option<Clip> {
    // SAFETY: the clipboard is opened, read and closed here.
    unsafe {
        if !open(hwnd) {
            return None;
        }
        let clip = read_open(formats);
        let _ = CloseClipboard();
        clip
    }
}

unsafe fn read_open(formats: &Formats) -> Option<Clip> {
    // SAFETY: called with the clipboard open; each block is copied out.
    unsafe {
        if IsClipboardFormatAvailable(CF_HDROP).is_ok()
            && let Ok(h) = GetClipboardData(CF_HDROP)
        {
            let drop = HDROP(h.0);
            let count = DragQueryFileW(drop, u32::MAX, None);
            let paths: Vec<String> = (0..count)
                .filter_map(|i| {
                    let len = DragQueryFileW(drop, i, None) as usize;
                    let mut buf = vec![0u16; len + 1];
                    DragQueryFileW(drop, i, Some(&mut buf));
                    Some(super::from_wide(&buf)).filter(|p| !p.is_empty())
                })
                .collect();
            if !paths.is_empty() {
                return Some(Clip::Files(paths));
            }
        }
        if IsClipboardFormatAvailable(formats.png).is_ok()
            && let Ok(h) = GetClipboardData(formats.png)
            && let Some(png) = bytes(h)
            && png.len() <= MOST_IMAGE
        {
            return Some(Clip::Image(png));
        }
        for format in [CF_DIBV5, CF_DIB] {
            if IsClipboardFormatAvailable(format).is_ok()
                && let Ok(h) = GetClipboardData(format)
                && let Some(dib) = bytes(h)
                && let Some(png) = dib_to_png(&dib)
                && png.len() <= MOST_IMAGE
            {
                return Some(Clip::Image(png));
            }
        }
        if IsClipboardFormatAvailable(CF_UNICODETEXT).is_ok()
            && let Ok(h) = GetClipboardData(CF_UNICODETEXT)
            && let Some(data) = bytes(h)
        {
            let wide: Vec<u16> = data.chunks_exact(2).map(|b| u16::from_le_bytes([b[0], b[1]])).collect();
            let text = super::from_wide(&wide);
            if !text.is_empty() {
                return Some(Clip::Text(text));
            }
        }
        None
    }
}

/// A global block holding [data], for the clipboard to own.
unsafe fn global(data: &[u8]) -> Option<HANDLE> {
    // SAFETY: a new block, filled while locked.
    unsafe {
        let g = GlobalAlloc(GMEM_MOVEABLE, data.len().max(1)).ok()?;
        let ptr = GlobalLock(g) as *mut u8;
        if ptr.is_null() {
            return None;
        }
        std::ptr::copy_nonoverlapping(data.as_ptr(), ptr, data.len());
        let _ = GlobalUnlock(g);
        Some(HANDLE(g.0))
    }
}

fn write(hwnd: HWND, formats: &Formats, clip: &Clip) -> bool {
    // SAFETY: the clipboard is opened, emptied, filled and closed here;
    // each block put on it becomes the clipboard's.
    unsafe {
        if !open(hwnd) {
            return false;
        }
        let _ = EmptyClipboard();
        let put = |format: u32, data: &[u8]| {
            if let Some(h) = global(data) {
                let _ = SetClipboardData(format, Some(h));
            }
        };
        match clip {
            Clip::Text(text) => {
                // Windows' programs want their lines ended \r\n.
                let text = text.replace("\r\n", "\n").replace('\n', "\r\n");
                let w: Vec<u8> = text.encode_utf16().chain(std::iter::once(0)).flat_map(u16::to_le_bytes).collect();
                put(CF_UNICODETEXT, &w);
            }
            Clip::Image(png) => {
                put(formats.png, png);
                if let Some(dib) = png_to_dib(png) {
                    put(CF_DIB, &dib);
                }
            }
            Clip::Files(paths) => {
                let mut data = vec![0u8; std::mem::size_of::<DROPFILES>()];
                let header = DROPFILES { pFiles: data.len() as u32, fWide: true.into(), ..Default::default() };
                std::ptr::copy_nonoverlapping(
                    (&header as *const DROPFILES).cast::<u8>(),
                    data.as_mut_ptr(),
                    std::mem::size_of::<DROPFILES>(),
                );
                for p in paths {
                    data.extend(p.replace('/', "\\").encode_utf16().chain(std::iter::once(0)).flat_map(u16::to_le_bytes));
                }
                data.extend([0, 0]);
                put(CF_HDROP, &data);
                // Copied, not cut.
                put(formats.drop_effect, &1u32.to_le_bytes());
            }
        }
        let _ = CloseClipboard();
        true
    }
}

/// A bitmap as Windows copies it (a BITMAPINFOHEADER or V5 header, then
/// the pixels, rows from the bottom up unless the height is negative) as
/// PNG.
fn dib_to_png(dib: &[u8]) -> Option<Vec<u8>> {
    let u32_at = |i: usize| Some(u32::from_le_bytes(dib.get(i..i + 4)?.try_into().ok()?));
    let header = u32_at(0)? as usize;
    let width = u32_at(4)? as i32;
    let height = u32_at(8)? as i32;
    let bits = u16::from_le_bytes(dib.get(14..16)?.try_into().ok()?);
    let compression = u32_at(16)?;
    let colors = u32_at(32)? as usize;
    if width <= 0 || height == 0 || !(bits == 24 || bits == 32) {
        return None;
    }
    // BI_RGB (0) or BI_BITFIELDS (3) with the usual masks after a plain
    // header; a V5 header holds its masks inside.
    let masks = if compression == 3 && header == 40 { 12 } else { 0 };
    let start = header + masks + colors * 4;
    let (w, h) = (width as usize, height.unsigned_abs() as usize);
    let stride = (w * usize::from(bits) / 8).div_ceil(4) * 4;
    let pixels = dib.get(start..start + stride * h)?;
    // A 32-bit bitmap whose alpha is all zero is opaque (most programs
    // leave it unset).
    let alpha_used = bits == 32 && pixels.chunks_exact(4).any(|p| p[3] != 0);
    let mut rgba = Vec::with_capacity(w * h * 4);
    for row in 0..h {
        let src = if height > 0 { h - 1 - row } else { row };
        let line = &pixels[src * stride..src * stride + stride];
        for x in 0..w {
            let p = &line[x * usize::from(bits) / 8..];
            let a = if alpha_used { p[3] } else { 255 };
            rgba.extend_from_slice(&[p[2], p[1], p[0], a]);
        }
    }
    let mut out = Vec::new();
    let mut encoder = png::Encoder::new(&mut out, w as u32, h as u32);
    encoder.set_color(png::ColorType::Rgba);
    encoder.set_depth(png::BitDepth::Eight);
    encoder.write_header().ok()?.write_image_data(&rgba).ok()?;
    Some(out)
}

/// PNG as a 32-bit bitmap with a plain header, rows from the bottom up.
fn png_to_dib(png_bytes: &[u8]) -> Option<Vec<u8>> {
    let mut decoder = png::Decoder::new(std::io::Cursor::new(png_bytes));
    decoder.set_transformations(png::Transformations::EXPAND | png::Transformations::STRIP_16);
    let mut reader = decoder.read_info().ok()?;
    let mut buf = vec![0; reader.output_buffer_size()?];
    let info = reader.next_frame(&mut buf).ok()?;
    let (w, h) = (info.width as usize, info.height as usize);
    let per = match info.color_type {
        png::ColorType::Rgba => 4,
        png::ColorType::Rgb => 3,
        png::ColorType::GrayscaleAlpha => 2,
        png::ColorType::Grayscale => 1,
        png::ColorType::Indexed => return None,
    };
    let mut dib = Vec::with_capacity(40 + w * h * 4);
    let header: [u32; 10] = [40, w as u32, h as u32, 1 | (32 << 16), 0, (w * h * 4) as u32, 0, 0, 0, 0];
    for v in header {
        dib.extend_from_slice(&v.to_le_bytes());
    }
    for row in (0..h).rev() {
        let line = &buf[row * info.line_size..row * info.line_size + w * per];
        for p in line.chunks_exact(per) {
            let (r, g, b, a) = match per {
                4 => (p[0], p[1], p[2], p[3]),
                3 => (p[0], p[1], p[2], 255),
                2 => (p[0], p[0], p[0], p[1]),
                _ => (p[0], p[0], p[0], 255),
            };
            dib.extend_from_slice(&[b, g, r, a]);
        }
    }
    Some(dib)
}
