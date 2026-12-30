use super::App;
use crate::browser::{Answer, Ask, Video};
use crate::controls::Control;
use crate::flight::Flight;
use crate::float::{self, Event, Mouse};
use crate::hidden::Hidden;
use crate::keyboard::Key;
use crate::pinned::Pinned;
use crate::shape::{self, Area};
use crate::stage::{Scene, Sight, Stage};
use crate::strings::tr;
use crate::target::{self, Target};
use crate::{config, guard, log, picker};
use std::time::Instant;
use windows::Win32::Foundation::{HWND, LPARAM, POINT, WPARAM};
use windows::Win32::Graphics::Gdi::ScreenToClient;
use windows::Win32::UI::Controls::WM_MOUSELEAVE;
use windows::Win32::UI::HiDpi::GetDpiForWindow;
use windows::Win32::System::SystemServices::{MK_LBUTTON, MK_XBUTTON2, MODIFIERKEYS_FLAGS};
use windows::Win32::UI::WindowsAndMessaging::*;

const UNTRACKED: MODIFIERKEYS_FLAGS = MK_XBUTTON2;

pub struct VideoPin {
    pub target: Target,
    stage: Stage,
    float: HWND,
    hidden: Option<Hidden>,
    takeoff: Option<Area>,
    flight: Option<Flight>,
    pub(super) is_concealed: bool,
    held: Option<LPARAM>,
    keys: Vec<u32>,
}

impl App {
    pub(super) fn scan_videos(&self, on: bool) {
        let windows = if on { Target::all().iter().filter(|target| target.is_browser()).map(|target| target.window.0 as isize).collect() } else { Vec::new() };
        self.browser.ask(Ask::Scan(windows));
    }

    pub(super) fn follow(&mut self, video: Video) {
        self.unpin(None);
        self.message = None;
        let Some(target) = Target::at(HWND(video.window as *mut _)) else { return self.refuse() };
        self.pinned = Pinned::Awaiting(target);
        self.browser.ask(Ask::Follow(video.id, self.turn));
    }

    pub(super) fn hear_browser(&mut self) {
        while let Ok(answer) = self.browser.answers.try_recv() {
            match answer {
                Answer::Videos(videos) => picker::offer(videos),
                Answer::Sight(turn, ..) if turn != self.turn => {}
                Answer::Sight(_, sight, asked) => self.hear_sight(sight, asked),
            }
        }
    }

    fn hear_sight(&mut self, sight: Sight, asked: Instant) {
        if let Pinned::Awaiting(target) = &self.pinned {
            return match sight {
                Sight::Shown { video, window } => self.open_float(target.clone(), video, window, asked),
                Sight::Unsure => {}
                Sight::Elsewhere | Sight::Lost => self.refuse(),
            };
        }
        if let Some(pin) = self.pinned.video() {
            pin.stage.front(unsafe { GetForegroundWindow() } == pin.target.window, Instant::now());
            pin.stage.see(sight, asked);
            self.stage_video();
        }
    }

    fn refuse(&mut self) {
        self.release();
        self.fail(tr("error.cannotPin"));
    }

    fn open_float(&mut self, target: Target, video: Area, window: Area, asked: Instant) {
        let place = shape::crop(video, window).map(|crop| (crop, place(target.window, crop)));
        let opened = place.and_then(|(crop, area)| float::open(target.window, area, crop, self.instance).ok());
        let Some(float) = opened else { return self.refuse() };
        if unsafe { GetForegroundWindow() } == target.window {
            let next = Target::all().into_iter().find(|other| other.window != target.window).map(|other| other.window);
            unsafe {
                let _ = SetForegroundWindow(next.unwrap_or_else(|| GetShellWindow()));
            }
        }
        log::write("video");
        self.is_guarded = self.is_guarded || guard::start();
        self.pinned = Pinned::Video(VideoPin {
            target,
            stage: Stage::new(video, window, asked),
            float,
            hidden: None,
            takeoff: Some(video),
            flight: None,
            is_concealed: false,
            held: None,
            keys: Vec::new(),
        });
        unsafe {
            SetTimer(Some(self.main), super::HOLD_TIMER, 500, None);
        }
        self.front_changed();
        self.update_tray();
    }

    pub(super) fn front_changed(&mut self) {
        if let Some(pin) = self.pinned.video() {
            pin.stage.front(unsafe { GetForegroundWindow() } == pin.target.window, Instant::now());
            self.stage_video();
        }
    }

    pub(super) fn hold_video(&mut self) {
        let Some(pin) = self.pinned.video() else { return };
        if !unsafe { IsWindow(Some(pin.target.window)) }.as_bool() {
            return self.unpin(Some(tr("error.windowClosed")));
        }
        if let Some(hidden) = &pin.hidden {
            hidden.hold();
        }
        if pin.hidden.is_some() && !target::is_topmost(pin.float) {
            let _ = target::set_topmost(pin.float, true);
        }
        self.stage_video();
    }

    pub(super) fn give_back(&mut self, hidden: Hidden) {
        if hidden.restore() {
            return;
        }
        log::write("the browser is not back yet");
        self.stranded = Some(hidden);
        unsafe {
            SetTimer(Some(self.main), super::RESCUE_TIMER, 500, None);
        }
    }

    pub(super) fn rescue(&mut self) {
        if self.stranded.as_ref().is_some_and(|hidden| !hidden.restore()) {
            return;
        }
        self.stranded = None;
        unsafe {
            let _ = KillTimer(Some(self.main), super::RESCUE_TIMER);
        }
    }

    fn stage_video(&mut self) {
        let Some(pin) = self.pinned.video() else { return };
        match pin.stage.scene(Instant::now()) {
            Scene::Float(crop) => {
                if pin.hidden.is_none() {
                    if self.stranded.is_some() {
                        return;
                    }
                    pin.hidden = Hidden::new(pin.target.window);
                    if pin.hidden.is_none() {
                        return self.unpin(Some(tr("error.elevated")));
                    }
                    pin.take_off(self.main);
                }
                if pin.is_concealed {
                    pin.land(self.main);
                    float::hide();
                } else {
                    float::show(crop);
                }
            }
            Scene::Page => {
                pin.stop_flight(self.main);
                float::hide();
                if let Some(hidden) = pin.hidden.take() {
                    self.give_back(hidden);
                }
            }
        }
    }

    pub(super) fn conceal_video(&mut self) {
        if let Some(pin) = self.pinned.video() {
            pin.is_concealed = !pin.is_concealed;
            self.stage_video();
        }
    }

    pub(super) fn fly(&mut self) {
        let Some(pin) = self.pinned.video() else { return };
        let Some(step) = pin.flight.map(|flight| flight.at(Instant::now())) else { return };
        if step.landed || !float::fly(step.area) {
            return pin.land(self.main);
        }
        if let Some(hidden) = &pin.hidden {
            hidden.fade(step.page);
        }
    }

    pub(super) fn release(&mut self) {
        self.turn += 1;
        self.browser.ask(Ask::Rest);
        for event in float::settle() {
            self.video_event(event);
        }
        match std::mem::take(&mut self.pinned) {
            Pinned::Nothing | Pinned::Awaiting(_) => {}
            Pinned::Window(pin) => pin.release(),
            Pinned::Video(mut pin) => {
                pin.stop_flight(self.main);
                float::close();
                if let Some(hidden) = pin.hidden {
                    self.give_back(hidden);
                }
            }
        }
    }

    pub(super) fn video_event(&mut self, event: Event) {
        let Some(pin) = self.pinned.video() else { return };
        match event {
            Event::Control(Control::Return) => unsafe {
                let _ = SetForegroundWindow(pin.target.window);
            },
            Event::Control(_) => self.unpin(None),
            Event::Placed => config::set_float_area(target::frame(pin.float)),
            Event::Mouse(kind, x, y) => {
                if pin.mouse(kind, x, y) && kind == Mouse::Up {
                    float::listen_to_keys();
                }
            }
            Event::Key(key, is_down) => pin.key(key, is_down),
        }
    }
}

impl VideoPin {
    fn take_off(&mut self, main: HWND) {
        let to = target::frame(self.float);
        let from = self.takeoff.take().filter(|_| !self.is_concealed).unwrap_or(to);
        self.flight = Some(Flight::new(from, to, Instant::now()));
        if !config::uses_animation() || unsafe { SetTimer(Some(main), super::FLIGHT_TIMER, 10, None) } == 0 {
            return self.land(main);
        }
        float::fly(from);
    }

    fn stop_flight(&mut self, main: HWND) -> bool {
        let Some(flight) = self.flight.take() else { return false };
        unsafe {
            let _ = KillTimer(Some(main), super::FLIGHT_TIMER);
        }
        float::fly(flight.to);
        true
    }

    fn land(&mut self, main: HWND) {
        if !self.stop_flight(main) {
            return;
        }
        if let Some(hidden) = &mut self.hidden {
            hidden.settle();
            let _ = target::set_topmost(self.float, true);
        }
    }

    fn mouse(&mut self, kind: Mouse, x: i32, y: i32) -> bool {
        let place = self.place_in_browser(x, y);
        let (message, buttons, place) = match kind {
            Mouse::Leave => (WM_MOUSELEAVE, MODIFIERKEYS_FLAGS(0), Some(LPARAM(0))),
            Mouse::Move => (WM_MOUSEMOVE, UNTRACKED, place),
            Mouse::Drag => (WM_MOUSEMOVE, MK_LBUTTON, self.held.and(place)),
            Mouse::Down => (WM_LBUTTONDOWN, MK_LBUTTON, place),
            Mouse::Up => (WM_LBUTTONUP, MODIFIERKEYS_FLAGS(0), self.held.map(|held| place.unwrap_or(held))),
        };
        let Some(place) = place else { return false };
        let is_sent = unsafe { PostMessageW(Some(self.target.window), message, WPARAM(buttons.0 as usize), place) }.is_ok();
        match kind {
            Mouse::Down | Mouse::Drag if is_sent => self.held = Some(place),
            Mouse::Up => self.held = None,
            _ => {}
        }
        is_sent
    }

    fn place_in_browser(&self, x: i32, y: i32) -> Option<LPARAM> {
        let crop = self.stage.crop().filter(|_| self.stage.accepts_input(Instant::now()))?;
        let (float, window) = (target::frame(self.float), target::frame(self.target.window));
        let (left, top) = shape::point_in(crop, (float.w, float.h), x, y);
        let mut place = POINT { x: window.x + left, y: window.y + top };
        unsafe { ScreenToClient(self.target.window, &mut place) }.as_bool().then_some(LPARAM((place.y as u16 as isize) << 16 | place.x as u16 as isize))
    }

    fn key(&mut self, key: Key, is_down: bool) {
        let place = self.keys.iter().position(|held| *held == key.code);
        match (is_down, place) {
            (true, _) if !self.stage.accepts_input(Instant::now()) => return,
            (true, None) => self.keys.push(key.code),
            (true, Some(_)) => {}
            (false, Some(place)) => {
                self.keys.remove(place);
            }
            (false, None) => return,
        }
        let detail = 1 | (key.scan & 0xFF) << 16 | (key.extended as u32) << 24 | if is_down { 0 } else { 0xC000_0000 };
        let message = if is_down { WM_KEYDOWN } else { WM_KEYUP };
        unsafe {
            let _ = PostMessageW(Some(self.target.window), message, WPARAM(key.code as usize), LPARAM(detail as i32 as isize));
        }
    }
}

fn place(window: HWND, crop: Area) -> Area {
    let work = float::work_area(window);
    let screens = target::screens();
    let scale = unsafe { GetDpiForWindow(window) }.max(96) as f32 / 96.0;
    let smallest = (shape::SMALLEST_WIDTH as f32 * scale) as i32;
    if let Some(area) = config::float_area().and_then(|saved| shape::restored(Area { w: saved.w.max(smallest), ..saved }, crop, &screens)) {
        return area;
    }
    let (width, margin) = ((480.0 * scale) as i32, (24.0 * scale) as i32);
    let height = shape::height_for(width, crop);
    let wanted = Area::new(work.x + work.w - width - margin, work.y + work.h - height - margin, width, height);
    shape::restored(wanted, crop, &[work]).unwrap_or(wanted)
}
