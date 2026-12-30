use super::App;
use crate::browser::{Answer, Ask, Video};
use crate::controls::Control;
use crate::flight::Flight;
use crate::float::{self, Event, Key, Mouse};
use crate::hidden::Hidden;
use crate::shape::{self, Area};
use crate::stage::{Scene, Sight, Stage};
use crate::strings::tr;
use crate::target::{self, Target};
use crate::{config, log, picker};
use std::time::Instant;
use windows::Win32::Foundation::{HWND, LPARAM, POINT, WPARAM};
use windows::Win32::Graphics::Gdi::ScreenToClient;
use windows::Win32::UI::Controls::WM_MOUSELEAVE;
use windows::Win32::UI::HiDpi::GetDpiForWindow;
use windows::Win32::System::SystemServices::{MK_LBUTTON, MK_XBUTTON2, MODIFIERKEYS_FLAGS};
use windows::Win32::UI::WindowsAndMessaging::*;

const UNTRACKED: MODIFIERKEYS_FLAGS = MK_XBUTTON2;

pub(super) struct VideoPin {
    pub(super) target: Target,
    stage: Stage,
    float: HWND,
    hidden: Option<Hidden>,
    takeoff: Option<Area>,
    flight: Option<Flight>,
    pub(super) is_concealed: bool,
}

impl App {
    pub(super) fn scan_videos(&self, on: bool) {
        let windows = if on { Target::all().iter().filter(|target| target.is_browser()).map(|target| target.window.0 as isize).collect() } else { Vec::new() };
        self.browser.ask(Ask::Scan(windows));
    }

    pub(super) fn follow(&mut self, video: Video) {
        self.unpin(None);
        self.message = None;
        self.awaited = Target::at(HWND(video.window as *mut _));
        self.browser.ask(Ask::Follow(video.id));
    }

    pub(super) fn hear_browser(&mut self) {
        while let Ok(answer) = self.browser.answers.try_recv() {
            match answer {
                Answer::Videos(videos) => picker::offer(videos),
                Answer::Sight(sight, asked) => match (self.awaited.take(), sight) {
                    (Some(target), Sight::Shown { video, window }) => self.open_float(target, video, window, asked),
                    (Some(target), Sight::Unsure) => self.awaited = Some(target),
                    (Some(_), _) => {
                        self.browser.ask(Ask::Rest);
                        self.fail(tr("error.cannotPin"));
                    }
                    (None, sight) => {
                        if let Some(pin) = &mut self.video {
                            pin.stage.front(unsafe { GetForegroundWindow() } == pin.target.window, Instant::now());
                            pin.stage.see(sight, asked);
                            self.stage_video();
                        }
                    }
                },
            }
        }
    }

    fn open_float(&mut self, target: Target, video: Area, window: Area, asked: Instant) {
        let place = shape::crop(video, window).map(|crop| (crop, place(target.window, crop)));
        let opened = place.and_then(|(crop, area)| float::open(target.window, area, crop, self.instance).ok());
        let Some(float) = opened else {
            self.browser.ask(Ask::Rest);
            return self.fail(tr("error.cannotPin"));
        };
        if unsafe { GetForegroundWindow() } == target.window {
            let next = Target::all().into_iter().find(|other| other.window != target.window).map(|other| other.window);
            unsafe {
                let _ = SetForegroundWindow(next.unwrap_or_else(|| GetShellWindow()));
            }
        }
        log::write("video");
        self.video = Some(VideoPin {
            target,
            stage: Stage::new(video, window, asked),
            float,
            hidden: None,
            takeoff: Some(video),
            flight: None,
            is_concealed: false,
        });
        unsafe {
            SetTimer(Some(self.main), super::HOLD_TIMER, 500, None);
        }
        self.front_changed();
        self.update_tray();
    }

    pub(super) fn front_changed(&mut self) {
        if let Some(pin) = &mut self.video {
            pin.stage.front(unsafe { GetForegroundWindow() } == pin.target.window, Instant::now());
            self.stage_video();
        }
    }

    pub(super) fn hold_video(&mut self) {
        let Some(pin) = &self.video else { return };
        if !unsafe { IsWindow(Some(pin.target.window)) }.as_bool() {
            return self.unpin(Some(tr("error.windowClosed")));
        }
        if let Some(hidden) = &pin.hidden {
            hidden.hold();
        }
        if pin.hidden.is_some() && !target::is_topmost(pin.float) {
            let _ = target::set_topmost(pin.float, true);
        }
    }

    fn stage_video(&mut self) {
        let Some(pin) = &mut self.video else { return };
        match pin.stage.scene() {
            Scene::Float(crop) => {
                if pin.hidden.is_none() {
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
                    hidden.restore();
                }
            }
        }
    }

    pub(super) fn conceal_video(&mut self) {
        if let Some(pin) = &mut self.video {
            pin.is_concealed = !pin.is_concealed;
            self.stage_video();
        }
    }

    pub(super) fn fly(&mut self) {
        let Some(pin) = &mut self.video else { return };
        let Some(step) = pin.flight.map(|flight| flight.at(Instant::now())) else { return };
        if step.landed || !float::fly(step.area) {
            return pin.land(self.main);
        }
        if let Some(hidden) = &pin.hidden {
            hidden.fade(step.page);
        }
    }

    pub(super) fn close_video(&mut self) {
        self.awaited = None;
        let Some(mut pin) = self.video.take() else { return };
        pin.stop_flight(self.main);
        self.browser.ask(Ask::Rest);
        float::close();
        if let Some(hidden) = pin.hidden {
            hidden.restore();
        }
    }

    pub(super) fn video_event(&mut self, event: Event) {
        let Some(pin) = &self.video else { return };
        match event {
            Event::Control(Control::Return) => {
                let window = pin.target.window;
                self.unpin(None);
                unsafe {
                    let _ = SetForegroundWindow(window);
                }
            }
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
        if !config::uses_animation() {
            return self.land(main);
        }
        float::fly(from);
        unsafe {
            SetTimer(Some(main), super::FLIGHT_TIMER, 10, None);
        }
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

    fn mouse(&self, kind: Mouse, x: i32, y: i32) -> bool {
        if kind == Mouse::Leave {
            return unsafe { PostMessageW(Some(self.target.window), WM_MOUSELEAVE, WPARAM(0), LPARAM(0)) }.is_ok();
        }
        let Some(crop) = self.stage.crop().filter(|_| kind == Mouse::Up || self.stage.accepts_input(Instant::now())) else { return false };
        let (float, window) = (target::frame(self.float), target::frame(self.target.window));
        let (left, top) = shape::point_in(crop, (float.w, float.h), x, y);
        let mut place = POINT { x: window.x + left, y: window.y + top };
        let (message, buttons) = match kind {
            Mouse::Move | Mouse::Leave => (WM_MOUSEMOVE, UNTRACKED),
            Mouse::Drag => (WM_MOUSEMOVE, MK_LBUTTON),
            Mouse::Down => (WM_LBUTTONDOWN, MK_LBUTTON),
            Mouse::Up => (WM_LBUTTONUP, MODIFIERKEYS_FLAGS(0)),
        };
        unsafe {
            let _ = ScreenToClient(self.target.window, &mut place);
            let at = (place.y as u16 as isize) << 16 | place.x as u16 as isize;
            PostMessageW(Some(self.target.window), message, WPARAM(buttons.0 as usize), LPARAM(at)).is_ok()
        }
    }

    fn key(&self, key: Key, is_down: bool) {
        if is_down && !self.stage.accepts_input(Instant::now()) {
            return;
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
    if let Some(area) = config::float_area().and_then(|saved| shape::restored(saved, crop, &screens)) {
        return area;
    }
    let scale = unsafe { GetDpiForWindow(window) }.max(96) as f32 / 96.0;
    let (width, margin) = ((480.0 * scale) as i32, (24.0 * scale) as i32);
    let height = shape::height_for(width, crop);
    let wanted = Area::new(work.x + work.w - width - margin, work.y + work.h - height - margin, width, height);
    shape::restored(wanted, crop, &[work]).unwrap_or(wanted)
}
