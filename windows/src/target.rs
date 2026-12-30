use crate::shape::Area;
use std::path::Path;
use windows::core::{BOOL, PWSTR};
use windows::Win32::Foundation::{CloseHandle, ERROR_ACCESS_DENIED, HWND, LPARAM, RECT, WPARAM};
use windows::Win32::Graphics::Dwm::{
    DwmGetWindowAttribute, DwmSetWindowAttribute, DWMWA_BORDER_COLOR, DWMWA_CLOAKED, DWMWA_COLOR_DEFAULT, DWMWA_EXTENDED_FRAME_BOUNDS,
};
use windows::Win32::Graphics::Gdi::{EnumDisplayMonitors, GetMonitorInfoW, HDC, HMONITOR, MONITORINFO};
use windows::Win32::Storage::FileSystem::FILE_FLAGS_AND_ATTRIBUTES;
use windows::Win32::System::Threading::{
    GetCurrentProcessId, OpenProcess, QueryFullProcessImageNameW, PROCESS_NAME_WIN32, PROCESS_QUERY_LIMITED_INFORMATION,
};
use windows::Win32::UI::Shell::{SHGetFileInfoW, SHFILEINFOW, SHGFI_ICON, SHGFI_LARGEICON};
use windows::Win32::UI::WindowsAndMessaging::*;

const BROWSERS: [&str; 6] = ["chrome", "msedge", "brave", "vivaldi", "opera", "chromium"];

#[derive(Clone)]
pub struct Target {
    pub window: HWND,
    pub title: String,
    pub app: String,
    pub bounds: RECT,
}

pub struct TargetIcon {
    pub handle: HICON,
    owned: bool,
}

impl Drop for TargetIcon {
    fn drop(&mut self) {
        if self.owned {
            unsafe {
                let _ = DestroyIcon(self.handle);
            }
        }
    }
}

impl Target {
    pub fn all() -> Vec<Target> {
        let mut windows: Vec<HWND> = Vec::new();
        unsafe {
            let _ = EnumWindows(Some(collect), LPARAM(&raw mut windows as isize));
        }
        windows.into_iter().filter(|window| is_listed(*window)).map(Target::describe).collect()
    }

    pub fn focused() -> Option<Target> {
        let window = unsafe { GetForegroundWindow() };
        Target::at(window)
    }

    pub fn at(window: HWND) -> Option<Target> {
        if window.is_invalid() {
            return None;
        }
        let root = unsafe { GetAncestor(window, GA_ROOT) };
        is_pinnable(root).then(|| Target::describe(root))
    }

    pub fn describe(window: HWND) -> Target {
        Target { window, title: title(window), app: app_name(window), bounds: bounds(window) }
    }

    pub fn is_browser(&self) -> bool {
        let app = self.app.to_lowercase();
        BROWSERS.contains(&app.as_str()) && class_name(self.window).starts_with("Chrome_WidgetWin")
    }

    pub fn full_name(&self) -> String {
        if self.title.is_empty() { self.app.clone() } else { self.title.clone() }
    }

    pub fn icon(&self) -> Option<TargetIcon> {
        let ask = |kind: u32| {
            let mut result = 0usize;
            unsafe {
                SendMessageTimeoutW(self.window, WM_GETICON, WPARAM(kind as usize), LPARAM(0), SMTO_ABORTIFHUNG, 60, Some(&mut result));
            }
            result
        };
        let shared = [ICON_BIG, ICON_SMALL2]
            .into_iter()
            .map(ask)
            .find(|value| *value != 0)
            .unwrap_or_else(|| unsafe { GetClassLongPtrW(self.window, GCLP_HICON) });
        if shared != 0 {
            return Some(TargetIcon { handle: HICON(shared as *mut _), owned: false });
        }
        let path = windows::core::HSTRING::from(process_path(self.window)?);
        let mut info = SHFILEINFOW::default();
        let found = unsafe {
            SHGetFileInfoW(&path, FILE_FLAGS_AND_ATTRIBUTES(0), Some(&mut info), size_of::<SHFILEINFOW>() as u32, SHGFI_ICON | SHGFI_LARGEICON)
        };
        (found != 0 && !info.hIcon.is_invalid()).then_some(TargetIcon { handle: info.hIcon, owned: true })
    }
}

pub struct Pin {
    pub target: Target,
    was_topmost: bool,
}

#[derive(Debug, PartialEq, Eq)]
pub enum PinError {
    Elevated,
    NotResponding,
    Refused,
}

impl PinError {
    pub fn key(&self) -> &'static str {
        match self {
            PinError::Elevated => "error.elevated",
            PinError::NotResponding => "error.notResponding",
            PinError::Refused => "error.cannotPin",
        }
    }
}

impl Pin {
    pub fn new(target: Target, accent: u32) -> Result<Pin, PinError> {
        let was_topmost = is_topmost(target.window);
        set_topmost(target.window, true)?;
        set_border(target.window, (accent & 0xFF) << 16 | accent & 0xFF00 | accent >> 16 & 0xFF);
        Ok(Pin { target, was_topmost })
    }

    pub fn is_alive(&self) -> bool {
        unsafe { IsWindow(Some(self.target.window)) }.as_bool()
    }

    pub fn hold(&self) {
        if !is_topmost(self.target.window) {
            let _ = set_topmost(self.target.window, true);
        }
    }

    pub fn release(self) {
        if !self.is_alive() {
            return;
        }
        set_border(self.target.window, DWMWA_COLOR_DEFAULT);
        if !self.was_topmost {
            let _ = set_topmost(self.target.window, false);
        }
    }
}

pub fn is_topmost(window: HWND) -> bool {
    unsafe { GetWindowLongPtrW(window, GWL_EXSTYLE) as u32 & WS_EX_TOPMOST.0 != 0 }
}

fn lets_clicks_through(window: HWND) -> bool {
    let through = WS_EX_LAYERED.0 | WS_EX_TRANSPARENT.0;
    unsafe { GetWindowLongPtrW(window, GWL_EXSTYLE) as u32 & through == through }
}

pub fn set_topmost(window: HWND, on: bool) -> Result<(), PinError> {
    unsafe {
        if IsHungAppWindow(window).as_bool() {
            return Err(PinError::NotResponding);
        }
        let order = if on { HWND_TOPMOST } else { HWND_NOTOPMOST };
        let result = SetWindowPos(window, Some(order), 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE);
        match result {
            Err(error) if error.code() == ERROR_ACCESS_DENIED.to_hresult() => Err(PinError::Elevated),
            Err(_) => Err(PinError::Refused),
            Ok(()) if is_topmost(window) != on => Err(PinError::Refused),
            Ok(()) => Ok(()),
        }
    }
}

pub fn bounds(window: HWND) -> RECT {
    let mut rect = RECT::default();
    unsafe {
        let size = size_of::<RECT>() as u32;
        if DwmGetWindowAttribute(window, DWMWA_EXTENDED_FRAME_BOUNDS, (&raw mut rect).cast(), size).is_err() {
            let _ = GetWindowRect(window, &mut rect);
        }
    }
    rect
}

pub fn area(rect: RECT) -> Area {
    Area::new(rect.left, rect.top, rect.right - rect.left, rect.bottom - rect.top)
}

pub fn frame(window: HWND) -> Area {
    let mut rect = RECT::default();
    unsafe {
        let _ = GetWindowRect(window, &mut rect);
    }
    area(rect)
}

pub fn screens() -> Vec<Area> {
    unsafe extern "system" fn add(monitor: HMONITOR, _: HDC, _: *mut RECT, list: LPARAM) -> BOOL {
        let mut info = MONITORINFO { cbSize: size_of::<MONITORINFO>() as u32, ..Default::default() };
        if GetMonitorInfoW(monitor, &mut info).as_bool() {
            (*(list.0 as *mut Vec<Area>)).push(area(info.rcWork));
        }
        true.into()
    }
    let mut screens: Vec<Area> = Vec::new();
    unsafe {
        let _ = EnumDisplayMonitors(None, None, Some(add), LPARAM(&raw mut screens as isize));
    }
    screens
}

pub fn process_id(window: HWND) -> u32 {
    let mut id = 0;
    unsafe { GetWindowThreadProcessId(window, Some(&mut id)) };
    id
}

pub fn is_own(window: HWND) -> bool {
    process_id(window) == unsafe { GetCurrentProcessId() }
}

fn set_border(window: HWND, color: u32) {
    unsafe {
        let _ = DwmSetWindowAttribute(window, DWMWA_BORDER_COLOR, (&raw const color).cast(), 4);
    }
}

unsafe extern "system" fn collect(window: HWND, list: LPARAM) -> BOOL {
    (*(list.0 as *mut Vec<HWND>)).push(window);
    true.into()
}

fn is_pinnable(window: HWND) -> bool {
    !window.is_invalid()
        && unsafe { IsWindowVisible(window) }.as_bool()
        && !is_own(window)
        && !lets_clicks_through(window)
        && !is_cloaked(window)
        && !matches!(
            class_name(window).as_str(),
            "Progman" | "WorkerW" | "Shell_TrayWnd" | "Shell_SecondaryTrayWnd" | "NotifyIconOverflowWindow" | "XamlExplorerHostIslandWindow"
                | "TopLevelWindowForOverflowXamlIsland" | "Windows.UI.Core.CoreWindow"
        )
}

fn is_listed(window: HWND) -> bool {
    unsafe {
        let style = GetWindowLongPtrW(window, GWL_EXSTYLE) as u32;
        let owned = GetWindow(window, GW_OWNER).is_ok_and(|owner| !owner.is_invalid());
        let taskbar = style & WS_EX_APPWINDOW.0 != 0 || (!owned && style & WS_EX_TOOLWINDOW.0 == 0);
        taskbar && !IsIconic(window).as_bool() && GetWindowTextLengthW(window) > 0 && is_pinnable(window)
    }
}

fn is_cloaked(window: HWND) -> bool {
    let mut cloaked = 0u32;
    unsafe { DwmGetWindowAttribute(window, DWMWA_CLOAKED, (&raw mut cloaked).cast(), 4).is_ok() && cloaked != 0 }
}

fn title(window: HWND) -> String {
    let mut buffer = [0u16; 512];
    unsafe { GetWindowTextW(window, &mut buffer) };
    crate::wide_to_string(&buffer)
}

fn class_name(window: HWND) -> String {
    let mut buffer = [0u16; 128];
    unsafe { GetClassNameW(window, &mut buffer) };
    crate::wide_to_string(&buffer)
}

fn process_path(window: HWND) -> Option<String> {
    let mut buffer = [0u16; 1024];
    let mut length = buffer.len() as u32;
    unsafe {
        let process = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, false, process_id(window)).ok()?;
        let result = QueryFullProcessImageNameW(process, PROCESS_NAME_WIN32, PWSTR(buffer.as_mut_ptr()), &mut length);
        let _ = CloseHandle(process);
        result.ok()?;
    }
    Some(crate::wide_to_string(&buffer))
}

fn app_name(window: HWND) -> String {
    process_path(window)
        .and_then(|path| Path::new(&path).file_stem().map(|name| name.to_string_lossy().into_owned()))
        .unwrap_or_else(|| "App".into())
}
