use crate::controls::{Control, Controls};
use crate::strings::tr;
use std::mem::offset_of;
use windows::core::{HSTRING, PWSTR};
use windows::Win32::Foundation::{HINSTANCE, HWND, LPARAM, RECT, WPARAM};
use windows::Win32::UI::Controls::*;
use windows::Win32::UI::WindowsAndMessaging::*;

pub struct Tips {
    window: HWND,
    owner: HWND,
}

impl Tips {
    pub fn new(owner: HWND, instance: HINSTANCE) -> Option<Tips> {
        let classes = INITCOMMONCONTROLSEX { dwSize: size_of::<INITCOMMONCONTROLSEX>() as u32, dwICC: ICC_BAR_CLASSES };
        let style = WS_POPUP | WINDOW_STYLE(TTS_ALWAYSTIP | TTS_NOPREFIX);
        let window = unsafe {
            let _ = InitCommonControlsEx(&classes);
            CreateWindowExW(WS_EX_TOPMOST, TOOLTIPS_CLASSW, None, style, 0, 0, 0, 0, Some(owner), None, Some(instance), None).ok()?
        };
        let tips = Tips { window, owner };
        tips.write(TTM_ADDTOOLW);
        Some(tips)
    }

    pub fn translate(&self) {
        self.write(TTM_UPDATETIPTEXTW);
    }

    fn write(&self, message: u32) {
        for control in Control::ALL {
            let mut text = HSTRING::from(tr(label(control))).to_vec();
            text.push(0);
            self.send(message, control, RECT::default(), PWSTR(text.as_mut_ptr()));
        }
    }

    pub fn place(&self, controls: &Controls, scale: f32) {
        for control in Control::ALL {
            let area = controls.area(control);
            let pixel = |value: f32| (value * scale).round() as i32;
            let rect = RECT { left: pixel(area.x), top: pixel(area.y), right: pixel(area.x + area.w), bottom: pixel(area.y + area.h) };
            self.send(TTM_NEWTOOLRECTW, control, rect, PWSTR::null());
        }
    }

    fn send(&self, message: u32, control: Control, rect: RECT, text: PWSTR) {
        let info = TTTOOLINFOW {
            cbSize: offset_of!(TTTOOLINFOW, lpReserved) as u32,
            uFlags: TTF_SUBCLASS,
            hwnd: self.owner,
            uId: control as usize,
            rect,
            lpszText: text,
            ..Default::default()
        };
        unsafe {
            SendMessageW(self.window, message, Some(WPARAM(0)), Some(LPARAM(&raw const info as isize)));
        }
    }
}

fn label(control: Control) -> &'static str {
    match control {
        Control::Unpin => "mirror.unpin",
        Control::Return => "video.return",
        Control::Resize => "video.resize",
    }
}
