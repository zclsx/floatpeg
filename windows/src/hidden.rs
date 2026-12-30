use crate::{config, target};
use windows::Win32::Foundation::{COLORREF, HWND};
use windows::Win32::UI::WindowsAndMessaging::*;

pub struct Hidden {
    window: HWND,
    process: u32,
    was_topmost: bool,
    added: u32,
    is_settled: bool,
}

const VEIL: u32 = WS_EX_LAYERED.0 | WS_EX_TRANSPARENT.0;

impl Hidden {
    pub fn new(window: HWND) -> Option<Hidden> {
        let before = style(window);
        let hidden = Hidden { window, process: target::process_id(window), was_topmost: target::is_topmost(window), added: VEIL & !before, is_settled: false };
        if !config::remember_hidden((window.0 as isize, hidden.process, hidden.was_topmost, hidden.added)) {
            return None;
        }
        set_style(window, before | VEIL);
        if hidden.fade(255) {
            return Some(hidden);
        }
        hidden.restore();
        None
    }

    pub fn left_behind() -> Option<Hidden> {
        let (window, process, was_topmost, added) = config::hidden()?;
        Some(Hidden { window: HWND(window as *mut _), process, was_topmost, added, is_settled: true })
    }

    pub fn fade(&self, opacity: u8) -> bool {
        unsafe { SetLayeredWindowAttributes(self.window, COLORREF(0), opacity, LWA_ALPHA) }.is_ok()
    }

    pub fn settle(&mut self) {
        self.fade(1);
        self.is_settled = true;
        self.hold();
    }

    pub fn hold(&self) {
        if !self.is_settled {
            return;
        }
        unsafe {
            if IsIconic(self.window).as_bool() {
                let _ = ShowWindow(self.window, SW_SHOWNOACTIVATE);
            }
        }
        if !target::is_topmost(self.window) {
            let _ = target::set_topmost(self.window, true);
        }
    }

    pub fn restore(&self) -> bool {
        let is_gone = target::process_id(self.window) != self.process;
        let is_back = is_gone || self.unveil();
        if is_back {
            config::forget_hidden();
        }
        is_back
    }

    fn unveil(&self) -> bool {
        unsafe {
            if IsHungAppWindow(self.window).as_bool() {
                return false;
            }
            if style(self.window) & WS_EX_LAYERED.0 != 0 && !self.fade(255) {
                return false;
            }
            set_style(self.window, style(self.window) & !self.added);
            if !self.was_topmost && target::is_topmost(self.window) {
                let front = GetForegroundWindow();
                let behind = !front.is_invalid() && front != self.window && !target::is_topmost(front);
                if target::set_topmost(self.window, false).is_err() {
                    return false;
                }
                if behind {
                    let _ = SetWindowPos(self.window, Some(front), 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE);
                }
            }
        }
        style(self.window) & self.added == 0
    }
}

fn style(window: HWND) -> u32 {
    unsafe { GetWindowLongPtrW(window, GWL_EXSTYLE) as u32 }
}

fn set_style(window: HWND, style: u32) {
    unsafe { SetWindowLongPtrW(window, GWL_EXSTYLE, style as isize) };
}
