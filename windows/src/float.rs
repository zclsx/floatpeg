use crate::app::{self, Command};
use crate::controls::{Control, Controls, Look};
use crate::layer;
use crate::shape::{self, Area, Part};
use crate::surface::graphics;
use crate::target;
use crate::tip::Tips;
use std::cell::RefCell;
use windows::core::{w, Result, PCWSTR};
use windows::Win32::Foundation::{HINSTANCE, HWND, LPARAM, LRESULT, POINT, RECT, WPARAM};
use windows::Win32::Graphics::Dwm::*;
use windows::Win32::Graphics::Gdi::{GetMonitorInfoW, GetStockObject, MonitorFromWindow, BLACK_BRUSH, HBRUSH, MONITORINFO, MONITOR_DEFAULTTONEAREST};
use windows::Win32::UI::Accessibility::{HCF_HIGHCONTRASTON, HIGHCONTRASTW};
use windows::Win32::UI::Controls::WM_MOUSELEAVE;
use windows::Win32::UI::HiDpi::GetDpiForWindow;
use windows::Win32::UI::Input::KeyboardAndMouse::*;
use windows::Win32::UI::WindowsAndMessaging::*;

const FLOAT: PCWSTR = w!("FloatPeg.Float");
const CONTROLS: PCWSTR = w!("FloatPeg.Controls");
const FADE: usize = 1;
const STEP: i32 = 28;
const SLACK: i32 = 4;
const KEYS: [VIRTUAL_KEY; 7] = [VK_J, VK_K, VK_L, VK_M, VK_SPACE, VK_LEFT, VK_RIGHT];

#[derive(Clone, Copy, PartialEq, Debug)]
pub enum Mouse {
    Move,
    Drag,
    Down,
    Up,
    Leave,
}

#[derive(Clone, Copy, PartialEq, Debug)]
pub enum Event {
    Mouse(Mouse, i32, i32),
    Key(Key, bool),
    Control(Control),
    Placed,
}

#[derive(Clone, Copy, PartialEq, Debug)]
pub struct Key {
    pub code: u32,
    pub scan: u32,
    pub extended: bool,
}

#[derive(Clone, Copy, PartialEq)]
enum Grab {
    Control(Control),
    Resize,
    Picture { moved: bool },
    Player,
}

struct Press {
    grab: Grab,
    cursor: POINT,
    area: Area,
    last: (i32, i32),
}

struct State {
    float: HWND,
    overlay: HWND,
    thumbnail: isize,
    tips: Option<Tips>,
    crop: Option<Area>,
    shape: Area,
    hovered: Option<Control>,
    inside: bool,
    opacity: i32,
    is_shown: bool,
    press: Option<Press>,
    hook: Option<HHOOK>,
    typing_over: HWND,
    held: Vec<Key>,
}

thread_local! {
    static STATE: RefCell<Option<State>> = const { RefCell::new(None) };
}

pub fn register(instance: HINSTANCE) {
    unsafe {
        let float = WNDCLASSEXW {
            cbSize: size_of::<WNDCLASSEXW>() as u32,
            lpfnWndProc: Some(procedure),
            hInstance: instance,
            hCursor: LoadCursorW(None, IDC_ARROW).unwrap_or_default(),
            hbrBackground: HBRUSH(GetStockObject(BLACK_BRUSH).0),
            lpszClassName: FLOAT,
            ..Default::default()
        };
        RegisterClassExW(&float);
        RegisterClassExW(&WNDCLASSEXW { lpfnWndProc: Some(overlay_procedure), lpszClassName: CONTROLS, hbrBackground: HBRUSH::default(), ..float });
    }
}

pub fn open(source: HWND, area: Area, crop: Area, instance: HINSTANCE) -> Result<HWND> {
    close();
    unsafe {
        let style = WS_EX_TOPMOST | WS_EX_TOOLWINDOW | WS_EX_NOACTIVATE;
        let float = CreateWindowExW(style, FLOAT, w!("FloatPeg"), WS_POPUP, area.x, area.y, area.w, area.h, None, None, Some(instance), None)?;
        let corner = DWMWCP_ROUND.0;
        let _ = DwmSetWindowAttribute(float, DWMWA_WINDOW_CORNER_PREFERENCE, (&raw const corner).cast(), 4);
        let opened = DwmRegisterThumbnail(float, source).and_then(|thumbnail| {
            let style = style | WS_EX_LAYERED | WS_EX_TRANSPARENT;
            let overlay = CreateWindowExW(style, CONTROLS, w!(""), WS_POPUP, area.x, area.y, area.w, area.h, Some(float), None, Some(instance), None)?;
            Ok((thumbnail, overlay))
        });
        let (thumbnail, overlay) = match opened {
            Ok(opened) => opened,
            Err(error) => {
                let _ = DestroyWindow(float);
                return Err(error);
            }
        };
        STATE.with(|state| {
            *state.borrow_mut() = Some(State {
                float,
                overlay,
                thumbnail,
                tips: Tips::new(float, instance),
                crop: None,
                shape: crop,
                hovered: None,
                inside: false,
                opacity: 0,
                is_shown: false,
                press: None,
                hook: None,
                typing_over: HWND::default(),
                held: Vec::new(),
            })
        });
        Ok(float)
    }
}

pub fn close() {
    let Some(state) = STATE.with(|state| state.borrow_mut().take()) else { return };
    unsafe {
        if let Some(hook) = state.hook {
            let _ = UnhookWindowsHookEx(hook);
        }
        let _ = DwmUnregisterThumbnail(state.thumbnail);
        let _ = DestroyWindow(state.overlay);
        let _ = DestroyWindow(state.float);
    }
}

pub fn show(crop: Option<Area>) {
    with(|state| {
        if state.is_shown && state.crop == crop {
            return;
        }
        state.crop = crop;
        if let Some(crop) = crop {
            if (crop.w, crop.h) != (state.shape.w, state.shape.h) {
                state.shape = crop;
                let area = target::frame(state.float);
                state.place(Area { h: shape::height_for(area.w, crop), ..area });
            }
        }
        state.is_shown = state.draw_picture();
        state.place_tips();
        unsafe {
            let _ = SetWindowPos(state.float, Some(HWND_TOPMOST), 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE | SWP_SHOWWINDOW);
        }
        state.draw_controls();
    });
}

pub fn fly(area: Area) -> bool {
    with(|state| {
        let is_taken = matches!(state.press, Some(Press { grab: Grab::Resize | Grab::Picture { moved: true }, .. }));
        if !is_taken {
            let area = Area { h: shape::height_for(area.w, state.shape), ..area };
            state.place(area);
            if let Some(press) = &mut state.press {
                (press.area, press.cursor) = (area, cursor());
            }
        }
        !is_taken
    })
    .unwrap_or(false)
}

pub fn hide() {
    with(|state| {
        state.leave();
        state.opacity = 0;
        state.is_shown = false;
        unsafe {
            let _ = ReleaseCapture();
            let _ = ShowWindow(state.overlay, SW_HIDE);
            let _ = ShowWindow(state.float, SW_HIDE);
        }
    });
}

pub fn listen_to_keys() {
    with(|state| {
        if state.hook.is_none() && state.inside {
            state.hook = unsafe { SetWindowsHookExW(WH_KEYBOARD_LL, Some(keyboard), None, 0) }.ok();
            state.typing_over = unsafe { GetForegroundWindow() };
        }
    });
}

pub fn front_changed() {
    let front = unsafe { GetForegroundWindow() };
    with(|state| {
        if !front.is_invalid() && front != state.typing_over {
            state.quiet().into_iter().for_each(send);
        }
    });
}

pub fn settle() -> Vec<Event> {
    with(State::release).unwrap_or_default()
}

pub fn translate() {
    with(|state| state.tips.as_ref().map(Tips::translate));
}

fn with<T>(action: impl FnOnce(&mut State) -> T) -> Option<T> {
    STATE.with(|state| state.try_borrow_mut().ok()?.as_mut().map(action))
}

fn send(event: Event) {
    app::post(Command::Video(event));
}

impl State {
    fn scale(&self) -> f32 {
        unsafe { GetDpiForWindow(self.float) }.max(96) as f32 / 96.0
    }

    fn controls(&self) -> Controls {
        let (area, scale) = (target::frame(self.float), self.scale());
        let mut contrast = HIGHCONTRASTW { cbSize: size_of::<HIGHCONTRASTW>() as u32, ..Default::default() };
        unsafe {
            let _ = SystemParametersInfoW(SPI_GETHIGHCONTRAST, contrast.cbSize, Some((&raw mut contrast).cast()), Default::default());
        }
        Controls {
            width: area.w as f32 / scale,
            height: area.h as f32 / scale,
            hovered: self.hovered,
            pressed: match &self.press {
                Some(Press { grab: Grab::Control(control), .. }) if self.hovered == Some(*control) => Some(*control),
                Some(Press { grab: Grab::Resize, .. }) => Some(Control::Resize),
                _ => None,
            },
            look: Look { solid: !crate::config::uses_transparency(), contrast: contrast.dwFlags.0 & HCF_HIGHCONTRASTON.0 != 0 },
        }
    }

    fn place(&mut self, area: Area) {
        unsafe {
            let _ = SetWindowPos(self.float, None, area.x, area.y, area.w, area.h, SWP_NOZORDER | SWP_NOACTIVATE);
        }
        self.draw_picture();
        self.draw_controls();
        self.place_tips();
    }

    fn place_tips(&self) {
        if let Some(tips) = &self.tips {
            tips.place(&self.controls(), self.scale());
        }
    }

    fn draw_picture(&self) -> bool {
        let area = target::frame(self.float);
        let crop = self.crop.unwrap_or_default();
        let properties = DWM_THUMBNAIL_PROPERTIES {
            dwFlags: DWM_TNP_RECTDESTINATION | DWM_TNP_RECTSOURCE | DWM_TNP_VISIBLE | DWM_TNP_OPACITY | DWM_TNP_SOURCECLIENTAREAONLY,
            rcDestination: RECT { left: 0, top: 0, right: area.w, bottom: area.h },
            rcSource: RECT { left: crop.x, top: crop.y, right: crop.x + crop.w, bottom: crop.y + crop.h },
            opacity: 255,
            fVisible: self.crop.is_some().into(),
            fSourceClientAreaOnly: false.into(),
        };
        unsafe { DwmUpdateThumbnailProperties(self.thumbnail, &properties) }.is_ok()
    }

    fn draw_controls(&self) {
        if self.opacity == 0 {
            unsafe {
                let _ = ShowWindow(self.overlay, SW_HIDE);
            }
            return;
        }
        let area = target::frame(self.float);
        let controls = self.controls();
        let dpi = unsafe { GetDpiForWindow(self.float) };
        let bitmap = graphics().and_then(|graphics| graphics.render(area.w, area.h, dpi, |graphics| controls.draw(graphics)));
        if let Ok(bitmap) = bitmap {
            layer::show(self.overlay, &bitmap, POINT { x: area.x, y: area.y }, self.opacity.clamp(0, 255) as u8);
        }
    }

    fn hover(&mut self, x: i32, y: i32) {
        let scale = self.scale();
        let hovered = self.controls().hit(x as f32 / scale, y as f32 / scale);
        if hovered != self.hovered {
            self.hovered = hovered;
            self.draw_controls();
        }
    }

    fn enter(&mut self) {
        if !self.inside {
            self.inside = true;
            self.fade();
        }
    }

    fn leave(&mut self) {
        self.release().into_iter().for_each(send);
        self.fade();
    }

    fn release(&mut self) -> Vec<Event> {
        let mut events = self.quiet();
        if let Some(Press { grab: Grab::Player, last: (x, y), .. }) = self.press.take() {
            events.push(Event::Mouse(Mouse::Up, x, y));
        }
        if self.inside {
            events.push(Event::Mouse(Mouse::Leave, 0, 0));
        }
        self.inside = false;
        self.hovered = None;
        events
    }

    fn quiet(&mut self) -> Vec<Event> {
        if let Some(hook) = self.hook.take() {
            unsafe {
                let _ = UnhookWindowsHookEx(hook);
            }
        }
        self.held.drain(..).map(|key| Event::Key(key, false)).collect()
    }

    fn take_key(&mut self, key: Key, is_down: bool, with_modifier: bool) -> bool {
        let place = self.held.iter().position(|held| held.code == key.code);
        match (is_down, place) {
            (true, Some(_)) => true,
            (true, None) if with_modifier || !self.is_shown || self.crop.is_none() => false,
            (true, None) => {
                self.held.push(key);
                true
            }
            (false, Some(index)) => {
                self.held.remove(index);
                true
            }
            (false, None) => false,
        }
    }

    fn fade(&self) {
        unsafe {
            SetTimer(Some(self.float), FADE, 15, None);
        }
    }

    fn step(&mut self) {
        let goal = if self.inside || self.press.is_some() { 255 } else { 0 };
        self.opacity = if goal > self.opacity { (self.opacity + STEP).min(goal) } else { (self.opacity - STEP).max(goal) };
        if self.opacity == goal {
            unsafe {
                let _ = KillTimer(Some(self.float), FADE);
            }
        }
        self.draw_controls();
    }

    fn down(&mut self, x: i32, y: i32) {
        let area = target::frame(self.float);
        self.hover(x, y);
        let grab = match self.hovered {
            Some(Control::Resize) => Grab::Resize,
            Some(control) => Grab::Control(control),
            None if shape::part(y, area.h) == Part::Player => Grab::Player,
            None => Grab::Picture { moved: false },
        };
        self.press = Some(Press { grab, cursor: cursor(), area, last: (x, y) });
        unsafe {
            SetCapture(self.float);
        }
        self.draw_controls();
        if grab == Grab::Player {
            send(Event::Mouse(Mouse::Down, x, y));
        }
    }

    fn drag(&mut self, x: i32, y: i32) {
        let now = cursor();
        let Some(press) = &mut self.press else { return };
        let by = (now.x - press.cursor.x, now.y - press.cursor.y);
        let area = press.area;
        match &mut press.grab {
            Grab::Player => {
                press.last = (x, y);
                send(Event::Mouse(Mouse::Drag, x, y));
            }
            Grab::Control(_) => self.hover(x, y),
            Grab::Resize => {
                let smallest = (shape::SMALLEST_WIDTH as f32 * self.scale()) as i32;
                let next = shape::resized(area, by, self.shape, smallest, shape::widest(self.shape, work_area(self.float)));
                self.place(next);
            }
            Grab::Picture { moved } => {
                if *moved || by.0.abs() > SLACK || by.1.abs() > SLACK {
                    *moved = true;
                    self.place(Area { x: area.x + by.0, y: area.y + by.1, ..area });
                }
            }
        }
    }

    fn up(&mut self, x: i32, y: i32) {
        let Some(press) = self.press.take() else { return };
        self.hover(x, y);
        match press.grab {
            Grab::Control(control) if self.hovered == Some(control) => send(Event::Control(control)),
            Grab::Control(_) => {}
            Grab::Player => send(Event::Mouse(Mouse::Up, x, y)),
            Grab::Resize | Grab::Picture { moved: true } => send(Event::Placed),
            Grab::Picture { moved: false } => {
                send(Event::Mouse(Mouse::Down, x, y));
                send(Event::Mouse(Mouse::Up, x, y));
            }
        }
        self.draw_controls();
        if !target::frame(self.float).contains(cursor().x, cursor().y) {
            self.leave();
        }
    }
}

fn cursor() -> POINT {
    let mut point = POINT::default();
    unsafe {
        let _ = GetCursorPos(&mut point);
    }
    point
}

pub fn work_area(window: HWND) -> Area {
    let mut info = MONITORINFO { cbSize: size_of::<MONITORINFO>() as u32, ..Default::default() };
    unsafe {
        let _ = GetMonitorInfoW(MonitorFromWindow(window, MONITOR_DEFAULTTONEAREST), &mut info);
    }
    target::area(info.rcWork)
}

unsafe extern "system" fn keyboard(code: i32, wparam: WPARAM, lparam: LPARAM) -> LRESULT {
    if code != HC_ACTION as i32 {
        return CallNextHookEx(None, code, wparam, lparam);
    }
    let info = *(lparam.0 as *const KBDLLHOOKSTRUCT);
    let held = [VK_CONTROL, VK_MENU, VK_SHIFT, VK_LWIN, VK_RWIN].iter().any(|key| GetAsyncKeyState(key.0 as i32) < 0);
    if KEYS.iter().any(|key| key.0 as u32 == info.vkCode) {
        let key = Key { code: info.vkCode, scan: info.scanCode, extended: info.flags.0 & LLKHF_EXTENDED.0 != 0 };
        let is_down = matches!(wparam.0 as u32, WM_KEYDOWN | WM_SYSKEYDOWN);
        let is_ours = with(|state| state.take_key(key, is_down, held)).unwrap_or(false);
        if is_ours {
            send(Event::Key(key, is_down));
            return LRESULT(1);
        }
    }
    CallNextHookEx(None, code, wparam, lparam)
}

unsafe extern "system" fn procedure(window: HWND, message: u32, wparam: WPARAM, lparam: LPARAM) -> LRESULT {
    let (x, y) = (lparam.0 as i16 as i32, (lparam.0 >> 16) as i16 as i32);
    match message {
        WM_MOUSEACTIVATE => return LRESULT(MA_NOACTIVATE as isize),
        WM_MOUSEMOVE => {
            let mut track = TRACKMOUSEEVENT { cbSize: size_of::<TRACKMOUSEEVENT>() as u32, dwFlags: TME_LEAVE, hwndTrack: window, dwHoverTime: 0 };
            let _ = TrackMouseEvent(&mut track);
            with(|state| {
                state.enter();
                if state.press.is_some() {
                    return state.drag(x, y);
                }
                state.hover(x, y);
                if state.hovered.is_none() {
                    send(Event::Mouse(Mouse::Move, x, y));
                }
            });
        }
        WM_LBUTTONDOWN => {
            with(|state| state.down(x, y));
        }
        WM_LBUTTONUP => {
            with(|state| state.up(x, y));
            let _ = ReleaseCapture();
        }
        WM_CAPTURECHANGED => {
            with(|state| {
                if state.press.is_some() {
                    state.leave();
                }
            });
        }
        WM_MOUSELEAVE => {
            with(|state| {
                if state.press.is_none() {
                    state.leave();
                }
            });
        }
        WM_TIMER if wparam.0 == FADE => {
            with(State::step);
        }
        WM_DPICHANGED => {
            with(|state| state.draw_controls());
        }
        WM_CLOSE => send(Event::Control(Control::Unpin)),
        _ => return DefWindowProcW(window, message, wparam, lparam),
    }
    LRESULT(0)
}

unsafe extern "system" fn overlay_procedure(window: HWND, message: u32, wparam: WPARAM, lparam: LPARAM) -> LRESULT {
    DefWindowProcW(window, message, wparam, lparam)
}
