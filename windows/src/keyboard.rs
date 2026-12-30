use windows::Win32::Foundation::{HWND, LPARAM, WPARAM};
use windows::Win32::UI::Input::KeyboardAndMouse::*;
use windows::Win32::UI::WindowsAndMessaging::*;

const TAKEN: [VIRTUAL_KEY; 7] = [VK_J, VK_K, VK_L, VK_M, VK_SPACE, VK_LEFT, VK_RIGHT];
const MODIFIERS: [VIRTUAL_KEY; 5] = [VK_CONTROL, VK_MENU, VK_SHIFT, VK_LWIN, VK_RWIN];

#[derive(Clone, Copy, PartialEq, Debug)]
pub struct Key {
    pub code: u32,
    pub scan: u32,
    pub extended: bool,
}

#[derive(Clone, Copy)]
pub struct Stroke {
    pub key: Key,
    pub is_down: bool,
    pub has_modifier: bool,
}

#[derive(Default)]
pub struct Keyboard {
    hook: Option<HHOOK>,
    typing_over: HWND,
    held: Vec<Key>,
}

pub unsafe fn stroke(wparam: WPARAM, lparam: LPARAM) -> Option<Stroke> {
    let info = *(lparam.0 as *const KBDLLHOOKSTRUCT);
    TAKEN.iter().any(|key| key.0 as u32 == info.vkCode).then(|| Stroke {
        key: Key { code: info.vkCode, scan: info.scanCode, extended: info.flags.0 & LLKHF_EXTENDED.0 != 0 },
        is_down: matches!(wparam.0 as u32, WM_KEYDOWN | WM_SYSKEYDOWN),
        has_modifier: MODIFIERS.iter().any(|key| GetAsyncKeyState(key.0 as i32) < 0),
    })
}

impl Keyboard {
    pub fn listen(&mut self, procedure: HOOKPROC) {
        if self.hook.is_none() {
            self.hook = unsafe { SetWindowsHookExW(WH_KEYBOARD_LL, procedure, None, 0) }.ok();
            self.typing_over = unsafe { GetForegroundWindow() };
        }
    }

    pub fn is_elsewhere(&self) -> bool {
        let front = unsafe { GetForegroundWindow() };
        !front.is_invalid() && front != self.typing_over
    }

    #[must_use]
    pub fn stop(&mut self) -> Vec<Key> {
        if let Some(hook) = self.hook.take() {
            unsafe {
                let _ = UnhookWindowsHookEx(hook);
            }
        }
        std::mem::take(&mut self.held)
    }

    pub fn takes(&mut self, stroke: Stroke, is_ready: bool) -> bool {
        let place = self.held.iter().position(|held| held.code == stroke.key.code);
        match (stroke.is_down, place) {
            (true, Some(_)) => true,
            (true, None) => {
                let is_ours = is_ready && !stroke.has_modifier;
                if is_ours {
                    self.held.push(stroke.key);
                }
                is_ours
            }
            (false, Some(index)) => {
                self.held.remove(index);
                true
            }
            (false, None) => false,
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn walk(depth: usize, keyboard: &Keyboard, owners: [Option<bool>; 2]) {
        if depth == 0 {
            return;
        }
        for code in 0..2 {
            for (is_down, is_ready, has_modifier) in (0..8).map(|bits| (bits & 1 != 0, bits & 2 != 0, bits & 4 != 0)) {
                let mut keyboard = Keyboard { held: keyboard.held.clone(), ..Default::default() };
                let key = Key { code: code as u32, scan: 0, extended: false };
                let is_ours = keyboard.takes(Stroke { key, is_down, has_modifier }, is_ready);
                let mut owners = owners;
                match (is_down, owners[code]) {
                    (true, None) => {
                        assert_eq!(is_ours, is_ready && !has_modifier, "a key goes to the wrong program");
                        owners[code] = Some(is_ours);
                    }
                    (true, Some(true)) => assert!(is_ours, "a held key changes its owner"),
                    (true, Some(false)) => owners[code] = Some(is_ours),
                    (false, owner) => {
                        assert_eq!(is_ours, owner == Some(true), "a release goes to another program than its press");
                        owners[code] = None;
                    }
                }
                let held = keyboard.held.iter().filter(|held| held.code == code as u32).count();
                assert_eq!(held, (owners[code] == Some(true)) as usize);
                walk(depth - 1, &keyboard, owners);
            }
        }
    }

    #[test]
    fn a_release_always_follows_its_press() {
        walk(4, &Keyboard::default(), [None; 2]);
    }
}
