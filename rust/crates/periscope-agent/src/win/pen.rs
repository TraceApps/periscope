//! The viewer's pen as a pen on Windows (see crate::pen): a synthetic pen
//! device (Windows 10 version 1809 and later), injected by the input
//! thread on the desktop that has the input, as its mouse is. Programs see
//! WM_POINTER pen messages with pressure (0 to 1024), tilt and rotation,
//! the barrel button and the eraser, as from a real pen; Windows makes the
//! mouse messages for programs that only take those.

use periscope_stream::wire::pen::{BARREL, CONTACT, ERASER, IN_RANGE};
use windows::Win32::Foundation::POINT;
use windows::Win32::UI::Controls::{
    CreateSyntheticPointerDevice, DestroySyntheticPointerDevice, HSYNTHETICPOINTERDEVICE, POINTER_FEEDBACK_DEFAULT, POINTER_TYPE_INFO,
    POINTER_TYPE_INFO_0,
};
use windows::Win32::UI::Input::Pointer::{
    InjectSyntheticPointerInput, POINTER_FLAGS, POINTER_FLAG_DOWN, POINTER_FLAG_INCONTACT, POINTER_FLAG_INRANGE, POINTER_FLAG_PRIMARY,
    POINTER_FLAG_UP, POINTER_FLAG_UPDATE, POINTER_INFO, POINTER_PEN_INFO,
};
use windows::Win32::UI::WindowsAndMessaging::{
    PEN_FLAG_BARREL, PEN_FLAG_ERASER, PEN_FLAG_INVERTED, PEN_MASK_PRESSURE, PEN_MASK_ROTATION, PEN_MASK_TILT_X, PEN_MASK_TILT_Y, PT_PEN,
};

/// The pointer flags for a sample with [now] after [was] (the pen's flags).
pub fn pointer_flags(was: u8, now: u8) -> POINTER_FLAGS {
    let (was_touching, touching) = (was & CONTACT != 0, now & CONTACT != 0);
    let mut f = POINTER_FLAG_PRIMARY;
    if now & IN_RANGE != 0 {
        f |= POINTER_FLAG_INRANGE;
    }
    if touching {
        f |= POINTER_FLAG_INCONTACT;
    }
    f |= match (was_touching, touching) {
        (false, true) => POINTER_FLAG_DOWN,
        (true, false) => POINTER_FLAG_UP,
        _ => POINTER_FLAG_UPDATE,
    };
    f
}

/// The pen's own flags: the barrel button, the eraser end near (inverted)
/// or touching (eraser).
pub fn pen_flags(now: u8) -> u32 {
    let mut f = 0;
    if now & BARREL != 0 {
        f |= PEN_FLAG_BARREL;
    }
    if now & ERASER != 0 {
        f |= PEN_FLAG_INVERTED;
        if now & CONTACT != 0 {
            f |= PEN_FLAG_ERASER;
        }
    }
    f
}

pub struct Pen {
    device: HSYNTHETICPOINTERDEVICE,
    was: u8,
    at: POINT,
}

impl Pen {
    pub fn make() -> windows::core::Result<Pen> {
        // SAFETY: a plain call; the device is destroyed on drop.
        let device = unsafe { CreateSyntheticPointerDevice(PT_PEN, 1, POINTER_FEEDBACK_DEFAULT)? };
        Ok(Pen { device, was: 0, at: POINT::default() })
    }

    pub fn was(&self) -> u8 {
        self.was
    }

    /// A sample at [x], [y] (the desktop's pixels; where it was last, out
    /// of range).
    pub fn sample(&mut self, x: i32, y: i32, pressure: u16, tilt_x: i8, tilt_y: i8, twist: u16, flags: u8) -> windows::core::Result<()> {
        if self.was == 0 && flags == 0 {
            return Ok(());
        }
        // A touch that was never let go goes up first (the eraser turned
        // over mid-stroke, say): Windows wants each change in its turn.
        if self.was & CONTACT != 0 && flags & CONTACT != 0 && (self.was & ERASER) != (flags & ERASER) {
            let (cx, cy) = (self.at.x, self.at.y);
            self.sample(cx, cy, 0, tilt_x, tilt_y, twist, self.was & !CONTACT)?;
        }
        if flags != 0 {
            self.at = POINT { x, y };
        }
        let touching = flags & CONTACT != 0;
        let info = POINTER_PEN_INFO {
            pointerInfo: POINTER_INFO {
                pointerType: PT_PEN,
                pointerFlags: pointer_flags(self.was, flags),
                ptPixelLocation: self.at,
                ..Default::default()
            },
            penFlags: pen_flags(flags),
            penMask: PEN_MASK_PRESSURE | PEN_MASK_ROTATION | PEN_MASK_TILT_X | PEN_MASK_TILT_Y,
            pressure: if touching { u32::from(pressure.max(1)) } else { 0 },
            rotation: u32::from(twist),
            tiltX: i32::from(tilt_x),
            tiltY: i32::from(tilt_y),
        };
        let input = POINTER_TYPE_INFO { r#type: PT_PEN, Anonymous: POINTER_TYPE_INFO_0 { penInfo: info } };
        // SAFETY: one pointer, as the device was made for.
        unsafe { InjectSyntheticPointerInput(self.device, &[input])? };
        self.was = flags;
        Ok(())
    }
}

impl Drop for Pen {
    fn drop(&mut self) {
        // Out of range first, so nothing stays down.
        if self.was != 0 {
            let (x, y) = (self.at.x, self.at.y);
            let _ = self.sample(x, y, 0, 0, 0, 0, 0);
        }
        // SAFETY: made by make, destroyed once.
        unsafe { DestroySyntheticPointerDevice(self.device) };
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_stroke_s_flags() {
        let hover = pointer_flags(0, IN_RANGE);
        assert_eq!(hover, POINTER_FLAG_PRIMARY | POINTER_FLAG_INRANGE | POINTER_FLAG_UPDATE);
        let down = pointer_flags(IN_RANGE, IN_RANGE | CONTACT);
        assert_eq!(down, POINTER_FLAG_PRIMARY | POINTER_FLAG_INRANGE | POINTER_FLAG_INCONTACT | POINTER_FLAG_DOWN);
        let drawn = pointer_flags(IN_RANGE | CONTACT, IN_RANGE | CONTACT);
        assert_eq!(drawn, POINTER_FLAG_PRIMARY | POINTER_FLAG_INRANGE | POINTER_FLAG_INCONTACT | POINTER_FLAG_UPDATE);
        let up = pointer_flags(IN_RANGE | CONTACT, IN_RANGE);
        assert_eq!(up, POINTER_FLAG_PRIMARY | POINTER_FLAG_INRANGE | POINTER_FLAG_UP);
        let gone = pointer_flags(IN_RANGE, 0);
        assert_eq!(gone, POINTER_FLAG_PRIMARY | POINTER_FLAG_UPDATE);
        assert_eq!(pen_flags(IN_RANGE | ERASER), PEN_FLAG_INVERTED);
        assert_eq!(pen_flags(IN_RANGE | CONTACT | ERASER | BARREL), PEN_FLAG_INVERTED | PEN_FLAG_ERASER | PEN_FLAG_BARREL);
    }
}
