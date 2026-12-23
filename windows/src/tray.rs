use crate::config;
use windows::core::w;
use windows::Win32::Foundation::{HWND, RECT};
use windows::Win32::UI::HiDpi::GetDpiForSystem;
use windows::Win32::UI::Shell::*;
use windows::Win32::UI::WindowsAndMessaging::*;

pub const CALLBACK: u32 = WM_APP + 2;

const ICONS: [&[u8]; 4] = [
    include_bytes!("../assets/tray-idle-black.ico"),
    include_bytes!("../assets/tray-idle-white.ico"),
    include_bytes!("../assets/tray-active-black.ico"),
    include_bytes!("../assets/tray-active-white.ico"),
];

pub struct Tray {
    window: HWND,
    icon: HICON,
}

impl Tray {
    pub fn new(window: HWND) -> Tray {
        Tray { window, icon: HICON::default() }
    }

    pub fn add(&mut self, pinned: bool, tip: &str) {
        unsafe {
            let mut data = self.data();
            self.fill(&mut data, pinned, tip);
            let _ = Shell_NotifyIconW(NIM_ADD, &data);
            data.Anonymous.uVersion = NOTIFYICON_VERSION_4;
            let _ = Shell_NotifyIconW(NIM_SETVERSION, &data);
        }
    }

    pub fn update(&mut self, pinned: bool, tip: &str) {
        let mut data = self.data();
        self.fill(&mut data, pinned, tip);
        unsafe {
            let _ = Shell_NotifyIconW(NIM_MODIFY, &data);
        }
    }

    pub fn notify(&self, text: &str) {
        let mut data = self.data();
        data.uFlags = NIF_INFO | NIF_SHOWTIP;
        data.dwInfoFlags = NIIF_NONE | NIIF_RESPECT_QUIET_TIME;
        copy(&mut data.szInfoTitle, "FloatPeg");
        copy(&mut data.szInfo, text);
        unsafe {
            let _ = Shell_NotifyIconW(NIM_MODIFY, &data);
        }
    }

    pub fn remove(&self) {
        unsafe {
            let _ = Shell_NotifyIconW(NIM_DELETE, &self.data());
        }
    }

    pub fn area(&self) -> Option<RECT> {
        let identifier = NOTIFYICONIDENTIFIER {
            cbSize: size_of::<NOTIFYICONIDENTIFIER>() as u32,
            hWnd: self.window,
            uID: 1,
            ..Default::default()
        };
        unsafe { Shell_NotifyIconGetRect(&identifier).ok() }
    }

    fn data(&self) -> NOTIFYICONDATAW {
        NOTIFYICONDATAW { cbSize: size_of::<NOTIFYICONDATAW>() as u32, hWnd: self.window, uID: 1, ..Default::default() }
    }

    fn fill(&mut self, data: &mut NOTIFYICONDATAW, pinned: bool, tip: &str) {
        let icon = load(ICONS[pinned as usize * 2 + config::taskbar_is_dark() as usize]);
        let old = std::mem::replace(&mut self.icon, icon);
        if !old.is_invalid() {
            unsafe {
                let _ = DestroyIcon(old);
            }
        }
        data.uFlags = NIF_ICON | NIF_MESSAGE | NIF_TIP | NIF_SHOWTIP;
        data.uCallbackMessage = CALLBACK;
        data.hIcon = self.icon;
        copy(&mut data.szTip, tip);
    }
}

pub fn restarted_message() -> u32 {
    unsafe { RegisterWindowMessageW(w!("TaskbarCreated")) }
}

fn copy(buffer: &mut [u16], text: &str) {
    let mut length = 0;
    for symbol in text.chars() {
        let mut units = [0u16; 2];
        let units = symbol.encode_utf16(&mut units);
        if length + units.len() >= buffer.len() {
            break;
        }
        buffer[length..length + units.len()].copy_from_slice(units);
        length += units.len();
    }
    buffer[length] = 0;
}

pub fn best_entry(file: &[u8], wanted: u32) -> &[u8] {
    let count = u16::from_le_bytes([file[4], file[5]]) as usize;
    let number = |at: usize| u32::from_le_bytes(file[at..at + 4].try_into().unwrap()) as usize;
    let index = (0..count).find(|index| file[6 + index * 16] as u32 >= wanted).unwrap_or(count - 1);
    let entry = 6 + index * 16;
    &file[number(entry + 12)..number(entry + 12) + number(entry + 8)]
}

fn load(file: &[u8]) -> HICON {
    let side = 16 * unsafe { GetDpiForSystem() } / 96;
    let data = best_entry(file, side);
    unsafe { CreateIconFromResourceEx(data, true, 0x30000, side as i32, side as i32, LR_DEFAULTCOLOR).unwrap_or_default() }
}
