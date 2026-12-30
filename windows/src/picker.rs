use crate::app::{self, Command};
use crate::browser::Video;
use crate::canvas::{Color, Rect};
use crate::config;
use crate::layer;
use crate::shape::Area;
use crate::surface::graphics;
use crate::target::Target;
use std::cell::RefCell;
use windows::core::{w, PCWSTR};
use windows::Win32::Foundation::{COLORREF, HINSTANCE, HWND, LPARAM, LRESULT, POINT, RECT, WPARAM};
use windows::Win32::Graphics::Gdi::*;
use windows::Win32::UI::Input::KeyboardAndMouse::{GetKeyState, SetFocus, VK_ESCAPE, VK_MENU};
use windows::Win32::UI::WindowsAndMessaging::*;

const SHIELD: PCWSTR = w!("FloatPeg.Shield");
const OUTLINE: PCWSTR = w!("FloatPeg.Outline");
const MARGIN: i32 = 4;

#[derive(Clone, Copy, PartialEq, Debug)]
pub enum Choice {
    Window(isize),
    Video(Video),
}

struct State {
    targets: Vec<Target>,
    hovered: Option<Choice>,
    videos: Vec<Video>,
    outline: HWND,
}

thread_local! {
    static STATE: RefCell<Option<State>> = const { RefCell::new(None) };
}

pub fn register(instance: HINSTANCE) {
    unsafe {
        let shield = WNDCLASSEXW {
            cbSize: size_of::<WNDCLASSEXW>() as u32,
            lpfnWndProc: Some(procedure),
            hInstance: instance,
            hCursor: LoadCursorW(None, IDC_CROSS).unwrap_or_default(),
            hbrBackground: HBRUSH(GetStockObject(BLACK_BRUSH).0),
            lpszClassName: SHIELD,
            ..Default::default()
        };
        RegisterClassExW(&shield);
        RegisterClassExW(&WNDCLASSEXW { lpfnWndProc: Some(outline_procedure), lpszClassName: OUTLINE, hbrBackground: HBRUSH::default(), ..shield });
    }
}

pub fn start(outline: HWND, instance: HINSTANCE) -> windows::core::Result<HWND> {
    let targets = Target::all();
    STATE.with(|state| *state.borrow_mut() = Some(State { targets, hovered: None, videos: Vec::new(), outline }));
    unsafe {
        let metric = |index| GetSystemMetrics(index);
        let window = CreateWindowExW(
            WS_EX_LAYERED | WS_EX_TOPMOST | WS_EX_TOOLWINDOW,
            SHIELD,
            w!("FloatPeg"),
            WS_POPUP,
            metric(SM_XVIRTUALSCREEN),
            metric(SM_YVIRTUALSCREEN),
            metric(SM_CXVIRTUALSCREEN),
            metric(SM_CYVIRTUALSCREEN),
            None,
            None,
            Some(instance),
            None,
        )?;
        SetLayeredWindowAttributes(window, COLORREF(0), 31, LWA_ALPHA)?;
        let _ = ShowWindow(window, SW_SHOW);
        let _ = SetForegroundWindow(window);
        let _ = SetFocus(Some(window));
        highlight();
        Ok(window)
    }
}

pub fn stop(window: HWND) {
    let state = STATE.with(|state| state.borrow_mut().take());
    if let Some(state) = state {
        hide(state.outline);
    }
    unsafe {
        let _ = DestroyWindow(window);
    }
}

pub fn create_outline(instance: HINSTANCE) -> windows::core::Result<HWND> {
    unsafe {
        CreateWindowExW(
            WS_EX_LAYERED | WS_EX_TOPMOST | WS_EX_TOOLWINDOW | WS_EX_TRANSPARENT | WS_EX_NOACTIVATE,
            OUTLINE,
            w!(""),
            WS_POPUP,
            0,
            0,
            0,
            0,
            None,
            None,
            Some(instance),
            None,
        )
    }
}

pub fn surround(outline: HWND, area: RECT, filled: bool) {
    let (width, height) = (area.right - area.left + MARGIN * 2, area.bottom - area.top + MARGIN * 2);
    let accent = config::accent();
    let bitmap = graphics().and_then(|graphics| {
        graphics.render(width, height, 96, |graphics| {
            let frame = Rect::new(0.0, 0.0, width as f32, height as f32).inset(2.0, 2.0);
            if filled {
                graphics.fill(frame, 10.0, Color(accent, 0.18));
            }
            graphics.stroke(frame, 10.0, 4.0, Color(accent, 1.0));
        })
    });
    if let Ok(bitmap) = bitmap {
        layer::show(outline, &bitmap, POINT { x: area.left - MARGIN, y: area.top - MARGIN }, 255);
    }
}

pub fn hide(outline: HWND) {
    unsafe {
        let _ = ShowWindow(outline, SW_HIDE);
    }
}

fn highlight() {
    let mut cursor = POINT::default();
    unsafe {
        let _ = GetCursorPos(&mut cursor);
    }
    let whole = unsafe { GetKeyState(VK_MENU.0 as i32) } < 0;
    let change = STATE.with(|state| {
        let mut state = state.borrow_mut();
        let state = state.as_mut()?;
        let target = state.targets.iter().find(|target| contains(target.bounds, cursor));
        let hovered = target.map(|target| {
            let window = target.window.0 as isize;
            let video = state.videos.iter().filter(|video| !whole && video.window == window && video.player.contains(cursor.x, cursor.y));
            video.min_by_key(|video| video.video.size()).map_or(Choice::Window(window), |video| Choice::Video(*video))
        });
        let area = match hovered {
            Some(Choice::Video(video)) => Some(rect(video.player)),
            _ => target.map(|target| target.bounds),
        };
        let shown = |choice: Option<Choice>| match choice {
            Some(Choice::Video(video)) => (video.window, Some(video.player)),
            Some(Choice::Window(window)) => (window, None),
            None => (0, None),
        };
        let same = shown(hovered) == shown(state.hovered);
        state.hovered = hovered;
        (!same).then_some((state.outline, area))
    });
    match change {
        Some((outline, Some(area))) => surround(outline, area, true),
        Some((outline, None)) => hide(outline),
        None => {}
    }
}

pub fn offer(videos: Vec<Video>) {
    let active = STATE.with(|state| state.borrow_mut().as_mut().map(|state| state.videos = videos).is_some());
    if active {
        highlight();
    }
}

fn rect(area: Area) -> RECT {
    RECT { left: area.x, top: area.y, right: area.x + area.w, bottom: area.y + area.h }
}

pub fn contains(area: RECT, point: POINT) -> bool {
    point.x >= area.left && point.x < area.right && point.y >= area.top && point.y < area.bottom
}

fn choice() -> Option<Choice> {
    STATE.with(|state| state.borrow().as_ref()?.hovered)
}

unsafe extern "system" fn procedure(window: HWND, message: u32, wparam: WPARAM, lparam: LPARAM) -> LRESULT {
    match message {
        WM_MOUSEMOVE => highlight(),
        WM_SYSKEYDOWN | WM_SYSKEYUP if wparam.0 == VK_MENU.0 as usize => highlight(),
        WM_LBUTTONUP => {
            highlight();
            app::post(Command::Picked(choice()));
        }
        WM_RBUTTONUP => app::post(Command::Picked(None)),
        WM_KEYDOWN if wparam.0 == VK_ESCAPE.0 as usize => app::post(Command::Picked(None)),
        WM_ACTIVATE if wparam.0 & 0xFFFF == 0 => app::post(Command::Picked(None)),
        WM_CLOSE => app::post(Command::Picked(None)),
        _ => return DefWindowProcW(window, message, wparam, lparam),
    }
    LRESULT(0)
}

unsafe extern "system" fn outline_procedure(window: HWND, message: u32, wparam: WPARAM, lparam: LPARAM) -> LRESULT {
    DefWindowProcW(window, message, wparam, lparam)
}
