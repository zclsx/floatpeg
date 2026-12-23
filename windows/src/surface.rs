use crate::app::{self, Command};
use crate::canvas::{self, Graphics, Rect};
use crate::target;
use crate::view::{Kind, Role, Theme, View};
use std::cell::RefCell;
use std::collections::HashMap;
use std::rc::Rc;
use windows::core::{w, Result, HSTRING, PCWSTR};
use windows::Win32::Foundation::{HINSTANCE, HWND, LPARAM, LRESULT, POINT, RECT, WPARAM};
use windows::Win32::Graphics::Dwm::*;
use windows::Win32::Graphics::Gdi::{InvalidateRect, ScreenToClient, ValidateRect};
use windows::Win32::UI::Controls::{MARGINS, WM_MOUSELEAVE};
use windows::Win32::UI::HiDpi::GetDpiForWindow;
use windows::Win32::UI::Input::KeyboardAndMouse::*;
use windows::Win32::UI::WindowsAndMessaging::*;

const CLASS: PCWSTR = w!("FloatPeg.Surface");

struct State {
    view: View,
    glass: bool,
}

thread_local! {
    static SURFACES: RefCell<HashMap<isize, State>> = RefCell::new(HashMap::new());
    static GRAPHICS: RefCell<Option<Rc<Graphics>>> = const { RefCell::new(None) };
}

pub fn graphics() -> Result<Rc<Graphics>> {
    if let Some(graphics) = GRAPHICS.with(|graphics| graphics.borrow().clone()) {
        return Ok(graphics);
    }
    let created = Rc::new(Graphics::new()?);
    GRAPHICS.with(|graphics| *graphics.borrow_mut() = Some(created.clone()));
    Ok(created)
}

pub fn release() {
    SURFACES.with(|surfaces| surfaces.borrow_mut().clear());
    GRAPHICS.with(|graphics| graphics.borrow_mut().take());
}

pub fn register(instance: HINSTANCE) {
    unsafe {
        let class = WNDCLASSEXW {
            cbSize: size_of::<WNDCLASSEXW>() as u32,
            lpfnWndProc: Some(procedure),
            hInstance: instance,
            hCursor: LoadCursorW(None, IDC_ARROW).unwrap_or_default(),
            hIcon: LoadIconW(Some(instance), PCWSTR(std::ptr::without_provenance(1))).unwrap_or_default(),
            lpszClassName: CLASS,
            ..Default::default()
        };
        RegisterClassExW(&class);
    }
}

pub fn open(view: View, title: &str, area: RECT, instance: HINSTANCE) -> Result<HWND> {
    let role = view.role;
    let extended = if role == Role::Settings { WS_EX_APPWINDOW } else { WS_EX_TOOLWINDOW };
    unsafe {
        let window = CreateWindowExW(
            extended | WS_EX_TOPMOST,
            CLASS,
            &HSTRING::from(title),
            WS_POPUP | WS_CAPTION,
            area.left,
            area.top,
            area.right - area.left,
            area.bottom - area.top,
            None,
            None,
            Some(instance),
            None,
        )?;
        let glass = style(window);
        SURFACES.with(|surfaces| surfaces.borrow_mut().insert(window.0 as isize, State { view, glass }));
        let flags = SWP_NOMOVE | SWP_NOSIZE | SWP_NOZORDER | SWP_NOACTIVATE | SWP_FRAMECHANGED;
        let _ = SetWindowPos(window, None, 0, 0, 0, 0, flags);
        let _ = ShowWindow(window, SW_SHOW);
        let _ = SetForegroundWindow(window);
        let _ = SetFocus(Some(window));
        Ok(window)
    }
}

pub fn close(window: HWND) {
    unsafe {
        let _ = DestroyWindow(window);
    }
}

pub fn replace(window: HWND, mut view: View) {
    SURFACES.with(|surfaces| {
        if let Some(state) = surfaces.borrow_mut().get_mut(&(window.0 as isize)) {
            view.hover = state.view.hover.filter(|index| view.items.get(*index).is_some_and(|item| item.command.is_some()));
            state.view = view;
        }
    });
    refresh(window);
}

pub fn restyle() {
    let windows: Vec<isize> = SURFACES.with(|surfaces| surfaces.borrow().keys().copied().collect());
    for key in windows {
        let window = HWND(key as *mut _);
        let glass = style(window);
        SURFACES.with(|surfaces| {
            if let Some(state) = surfaces.borrow_mut().get_mut(&key) {
                state.glass = glass;
            }
        });
        refresh(window);
    }
}

pub fn screen_rect(window: HWND, command: Command) -> Option<RECT> {
    let rect = with(window, |state| state.view.items.iter().find(|item| item.command == Some(command)).map(|item| item.rect))??;
    let scale = unsafe { GetDpiForWindow(window) } as f32 / 96.0;
    let mut frame = RECT::default();
    unsafe { GetWindowRect(window, &mut frame).ok()? };
    let place = |value: f32| (value * scale).round() as i32;
    Some(RECT {
        left: frame.left + place(rect.x),
        top: frame.top + place(rect.y),
        right: frame.left + place(rect.x + rect.w),
        bottom: frame.top + place(rect.y + rect.h),
    })
}

fn style(window: HWND) -> bool {
    let set = |attribute: DWMWINDOWATTRIBUTE, value: i32| unsafe {
        DwmSetWindowAttribute(window, attribute, (&raw const value).cast(), 4).is_ok()
    };
    set(DWMWA_USE_IMMERSIVE_DARK_MODE, crate::config::apps_use_dark() as i32);
    set(DWMWA_WINDOW_CORNER_PREFERENCE, DWMWCP_ROUND.0);
    let margins = MARGINS { cxLeftWidth: -1, cxRightWidth: -1, cyTopHeight: -1, cyBottomHeight: -1 };
    let glass = set(DWMWA_SYSTEMBACKDROP_TYPE, DWMSBT_TRANSIENTWINDOW.0);
    if glass {
        unsafe {
            let _ = DwmExtendFrameIntoClientArea(window, &margins);
        }
    }
    glass
}

fn refresh(window: HWND) {
    unsafe {
        let _ = InvalidateRect(Some(window), None, false);
    }
}

fn with<T>(window: HWND, action: impl FnOnce(&mut State) -> T) -> Option<T> {
    SURFACES.with(|surfaces| surfaces.borrow_mut().get_mut(&(window.0 as isize)).map(action))
}

fn point(window: HWND, x: i32, y: i32) -> (f32, f32) {
    let scale = unsafe { GetDpiForWindow(window) }.max(96) as f32 / 96.0;
    (x as f32 / scale, y as f32 / scale)
}

fn unpack(value: LPARAM) -> (i32, i32) {
    (value.0 as i16 as i32, (value.0 >> 16) as i16 as i32)
}

fn draw(window: HWND) {
    let mut client = RECT::default();
    unsafe {
        let _ = GetClientRect(window, &mut client);
    }
    let Some((view, glass)) = with(window, |state| (state.view.clone(), state.glass)) else {
        unsafe {
            let _ = ValidateRect(Some(window), None);
        }
        return;
    };
    let dpi = unsafe { GetDpiForWindow(window) };
    let bitmap = graphics()
        .and_then(|graphics| graphics.render(client.right, client.bottom, dpi, |graphics| view.draw(graphics, Theme::current(glass))));
    canvas::paint(window, bitmap);
}

fn set_hover(window: HWND, hover: Option<usize>) {
    let changed = with(window, |state| std::mem::replace(&mut state.view.hover, hover) != hover);
    if changed == Some(true) {
        refresh(window);
    }
}

fn activate_item(window: HWND, index: Option<usize>) {
    let command = with(window, |state| index.and_then(|index| state.view.items[index].command)).flatten();
    if let Some(command) = command {
        app::post(command);
    }
}

fn key(window: HWND, key: u32) {
    let role = with(window, |state| state.view.role).unwrap_or(Role::Menu);
    match VIRTUAL_KEY(key as u16) {
        VK_ESCAPE => app::post(Command::Close(role)),
        VK_DOWN | VK_UP | VK_TAB => {
            let forward = key == VK_DOWN.0 as u32 || (key == VK_TAB.0 as u32 && unsafe { GetKeyState(VK_SHIFT.0 as i32) } >= 0);
            with(window, |state| state.view.step(forward));
            refresh(window);
        }
        VK_RETURN | VK_SPACE => {
            let hover = with(window, |state| state.view.hover).flatten();
            activate_item(window, hover);
        }
        _ => {}
    }
}

unsafe extern "system" fn procedure(window: HWND, message: u32, wparam: WPARAM, lparam: LPARAM) -> LRESULT {
    let default = || DefWindowProcW(window, message, wparam, lparam);
    match message {
        WM_NCCALCSIZE if wparam.0 != 0 => return LRESULT(0),
        WM_NCACTIVATE => return DefWindowProcW(window, message, wparam, LPARAM(-1)),
        WM_ERASEBKGND => return LRESULT(1),
        WM_PAINT => draw(window),
        WM_NCHITTEST => {
            let (x, y) = unpack(lparam);
            let mut position = POINT { x, y };
            let _ = ScreenToClient(window, &mut position);
            let (x, y) = point(window, position.x, position.y);
            let draggable = with(window, |state| state.view.role == Role::Settings && state.view.hit(x, y).is_none());
            return LRESULT(if draggable == Some(true) { HTCAPTION } else { HTCLIENT } as isize);
        }
        WM_NCMOUSEMOVE => {
            set_hover(window, None);
            return default();
        }
        WM_NCLBUTTONDBLCLK => {}
        WM_MOUSEMOVE => {
            let mut track = TRACKMOUSEEVENT {
                cbSize: size_of::<TRACKMOUSEEVENT>() as u32,
                dwFlags: TME_LEAVE,
                hwndTrack: window,
                dwHoverTime: 0,
            };
            let _ = TrackMouseEvent(&mut track);
            let (x, y) = unpack(lparam);
            let (x, y) = point(window, x, y);
            let hover = with(window, |state| state.view.hit(x, y)).flatten();
            set_hover(window, hover);
        }
        WM_MOUSELEAVE => set_hover(window, None),
        WM_LBUTTONUP => {
            let (x, y) = unpack(lparam);
            let (x, y) = point(window, x, y);
            let hit = with(window, |state| state.view.hit(x, y)).flatten();
            activate_item(window, hit);
        }
        WM_MOUSEWHEEL => app::post(Command::Scroll(((wparam.0 >> 16) as i16) < 0)),
        WM_KEYDOWN | WM_SYSKEYDOWN => {
            let recording = with(window, |state| {
                state.view.items.iter().any(|item| matches!(item.kind, Kind::Button { active: true, .. }))
            });
            if recording == Some(true) {
                app::post(Command::Record(wparam.0 as u32, crate::shortcut::Shortcut::held_modifiers()));
            } else if message == WM_SYSKEYDOWN {
                return default();
            } else {
                key(window, wparam.0 as u32);
            }
        }
        WM_SYSCHAR => {}
        WM_ACTIVATE => {
            let active = wparam.0 & 0xFFFF != 0;
            let other = HWND(lparam.0 as *mut _);
            let within = !active && !other.is_invalid() && target::is_own(other);
            app::post(Command::Activated { window: window.0 as isize, active, within });
        }
        WM_DPICHANGED => {
            let area = *(lparam.0 as *const RECT);
            let (width, height) = (area.right - area.left, area.bottom - area.top);
            let _ = SetWindowPos(window, None, area.left, area.top, width, height, SWP_NOZORDER | SWP_NOACTIVATE);
            refresh(window);
        }
        WM_CLOSE => {
            let role = with(window, |state| state.view.role).unwrap_or(Role::Menu);
            app::post(Command::Close(role));
        }
        WM_NCDESTROY => {
            SURFACES.with(|surfaces| surfaces.borrow_mut().remove(&(window.0 as isize)));
            return default();
        }
        _ => return default(),
    }
    LRESULT(0)
}

pub fn scaled(size: Rect, scale: f32) -> (i32, i32) {
    ((size.w * scale).round() as i32, (size.h * scale).round() as i32)
}
