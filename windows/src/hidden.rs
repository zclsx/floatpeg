use crate::{config, target};
use windows::Win32::Foundation::{COLORREF, HWND};
use windows::Win32::UI::WindowsAndMessaging::*;

pub struct Hidden {
    window: HWND,
    was_topmost: bool,
    is_settled: bool,
}

const VEIL: u32 = WS_EX_LAYERED.0 | WS_EX_TRANSPARENT.0;

impl Hidden {
    pub fn new(window: HWND) -> Option<Hidden> {
        let hidden = Hidden { window, was_topmost: target::is_topmost(window), is_settled: false };
        config::remember_hidden(Some((window.0 as isize, target::process_id(window), hidden.was_topmost)));
        unsafe {
            SetWindowLongPtrW(window, GWL_EXSTYLE, GetWindowLongPtrW(window, GWL_EXSTYLE) | VEIL as isize);
        }
        if hidden.fade(255) {
            return Some(hidden);
        }
        hidden.restore();
        None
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

    pub fn restore(self) {
        unsafe {
            if IsWindow(Some(self.window)).as_bool() {
                let _ = SetLayeredWindowAttributes(self.window, COLORREF(0), 255, LWA_ALPHA);
                SetWindowLongPtrW(self.window, GWL_EXSTYLE, GetWindowLongPtrW(self.window, GWL_EXSTYLE) & !(VEIL as isize));
                if !self.was_topmost {
                    let front = GetForegroundWindow();
                    let behind = !front.is_invalid() && front != self.window && !target::is_topmost(front);
                    let _ = target::set_topmost(self.window, false);
                    if behind {
                        let _ = SetWindowPos(self.window, Some(front), 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE);
                    }
                }
            }
        }
        config::remember_hidden(None);
    }

    pub fn recover() {
        let Some((window, process, was_topmost)) = config::hidden() else { return };
        let window = HWND(window as *mut _);
        if target::process_id(window) == process {
            Hidden { window, was_topmost, is_settled: true }.restore();
        } else {
            config::remember_hidden(None);
        }
    }
}
