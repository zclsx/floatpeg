mod menu;
mod settings;
mod video;

use crate::browser::Browser;
use crate::float::{self, Event};
use crate::hidden::Hidden;
use crate::picker::Choice;
use crate::shortcut::Slot;
use crate::strings::{self, tr, tr_with, Language};
use crate::surface;
use crate::target::{self, Pin, Target};
use crate::tray::{self, Tray};
use crate::view::Role;
use crate::{config, log, picker};
use menu::Menu;
use video::VideoPin;
use std::cell::{Cell, RefCell};
use std::collections::VecDeque;
use std::time::{Duration, Instant};
use windows::core::w;
use windows::Win32::Foundation::{GetLastError, ERROR_ALREADY_EXISTS, HINSTANCE, HWND, LPARAM, LRESULT, WPARAM};
use windows::Win32::System::Com::{CoInitializeEx, COINIT_APARTMENTTHREADED};
use windows::Win32::System::LibraryLoader::GetModuleHandleW;
use windows::Win32::System::Threading::CreateMutexW;
use windows::Win32::UI::Accessibility::{SetWinEventHook, HWINEVENTHOOK};
use windows::Win32::UI::WindowsAndMessaging::*;

const WAKE: u32 = WM_APP + 1;
const REOPEN: u32 = WM_APP + 3;
const BROWSER: u32 = WM_APP + 4;
const HOLD_TIMER: usize = 1;
const FLASH_TIMER: usize = 2;
const FLIGHT_TIMER: usize = 3;
const RESCUE_TIMER: usize = 4;
const DEBOUNCE: Duration = Duration::from_millis(250);

#[derive(Clone, Copy, PartialEq, Debug)]
pub enum Command {
    Toggle,
    ToggleLast,
    Unpin,
    Select(isize),
    Pick,
    Conceal,
    Picked(Option<Choice>),
    Browser,
    Front,
    Video(Event),
    ToggleMenu,
    Expand,
    Scroll(bool),
    Settings,
    BeginRecord(Slot),
    Record(u32, u32),
    ResetShortcuts,
    ToggleLogin,
    OpenLanguages,
    SetLanguage(Option<Language>),
    Close(Role),
    Activated { window: isize, active: bool, within: bool },
    Hold,
    Fly,
    Rescue,
    EndFlash,
    Appearance,
    TaskbarRestarted,
    Quit,
}

struct App {
    main: HWND,
    instance: HINSTANCE,
    tray: Tray,
    outline: HWND,
    pin: Option<Pin>,
    browser: Browser,
    awaited: Option<Target>,
    video: Option<VideoPin>,
    turn: u32,
    stranded: Option<Hidden>,
    is_guarded: bool,
    message: Option<String>,
    menu: Option<Menu>,
    menu_closed: Instant,
    settings: Option<HWND>,
    recording: Option<Slot>,
    warning: Option<String>,
    dropdown: Option<HWND>,
    dropdown_closed: Instant,
    shield: Option<HWND>,
}

thread_local! {
    static QUEUE: RefCell<VecDeque<Command>> = const { RefCell::new(VecDeque::new()) };
    static MAIN: Cell<isize> = const { Cell::new(0) };
    static LAST: Cell<isize> = const { Cell::new(0) };
    static RESTARTED: Cell<u32> = const { Cell::new(0) };
    static APP: RefCell<Option<App>> = const { RefCell::new(None) };
}

pub fn post(command: Command) {
    QUEUE.with(|queue| queue.borrow_mut().push_back(command));
    let main = MAIN.with(Cell::get);
    if main != 0 {
        unsafe {
            let _ = PostMessageW(Some(HWND(main as *mut _)), WAKE, WPARAM(0), LPARAM(0));
        }
    }
}

pub fn run() {
    unsafe {
        let _mutex = CreateMutexW(None, false, w!("Local\\FloatPeg.Instance"));
        if GetLastError() == ERROR_ALREADY_EXISTS {
            if let Ok(existing) = FindWindowW(w!("FloatPeg.Main"), None) {
                let _ = AllowSetForegroundWindow(target::process_id(existing));
                let _ = PostMessageW(Some(existing), REOPEN, WPARAM(0), LPARAM(0));
            }
            return;
        }
        let _ = CoInitializeEx(None, COINIT_APARTMENTTHREADED);
        strings::use_language(config::language());
        let instance: HINSTANCE = GetModuleHandleW(None).unwrap_or_default().into();
        surface::register(instance);
        picker::register(instance);
        float::register(instance);
        let class = WNDCLASSEXW {
            cbSize: size_of::<WNDCLASSEXW>() as u32,
            lpfnWndProc: Some(procedure),
            hInstance: instance,
            lpszClassName: w!("FloatPeg.Main"),
            ..Default::default()
        };
        RegisterClassExW(&class);
        RESTARTED.with(|message| message.set(tray::restarted_message()));
        let created = CreateWindowExW(WS_EX_TOOLWINDOW, class.lpszClassName, w!("FloatPeg"), WS_POPUP, 0, 0, 0, 0, None, None, Some(instance), None);
        let (Ok(main), Ok(outline)) = (created, picker::create_outline(instance)) else { return };
        MAIN.with(|handle| handle.set(main.0 as isize));
        remember(GetForegroundWindow());
        SetWinEventHook(EVENT_SYSTEM_FOREGROUND, EVENT_SYSTEM_FOREGROUND, None, Some(foreground_changed), 0, 0, WINEVENT_OUTOFCONTEXT);
        let mut app = App::new(main, outline, instance);
        app.start();
        APP.with(|slot| *slot.borrow_mut() = Some(app));

        let mut message = MSG::default();
        while GetMessageW(&mut message, None, 0, 0).as_bool() {
            let _ = TranslateMessage(&message);
            DispatchMessageW(&message);
        }
        APP.with(|app| app.borrow_mut().take());
        surface::release();
    }
}

fn last_target() -> Option<Target> {
    Target::at(HWND(LAST.with(Cell::get) as *mut _))
}

fn remember(window: HWND) {
    if let Some(target) = Target::at(window) {
        LAST.with(|last| last.set(target.window.0 as isize));
    }
}

unsafe extern "system" fn foreground_changed(_: HWINEVENTHOOK, _: u32, window: HWND, object: i32, _: i32, _: u32, _: u32) {
    if object == 0 {
        remember(window);
        post(Command::Front);
    }
}

unsafe extern "system" fn procedure(window: HWND, message: u32, wparam: WPARAM, lparam: LPARAM) -> LRESULT {
    match message {
        WAKE => {
            APP.with(|app| {
                let Ok(mut app) = app.try_borrow_mut() else { return };
                let Some(app) = app.as_mut() else { return };
                while let Some(command) = QUEUE.with(|queue| queue.borrow_mut().pop_front()) {
                    app.handle(command);
                }
            });
        }
        WM_HOTKEY => match Slot::ALL.get(wparam.0) {
            Some(Slot::Pin) => post(Command::Toggle),
            Some(Slot::Pick) => post(Command::Pick),
            Some(Slot::Hide) => post(Command::Conceal),
            None => {}
        },
        WM_TIMER if wparam.0 == HOLD_TIMER => post(Command::Hold),
        WM_TIMER if wparam.0 == FLIGHT_TIMER => post(Command::Fly),
        WM_TIMER if wparam.0 == RESCUE_TIMER => post(Command::Rescue),
        WM_TIMER if wparam.0 == FLASH_TIMER => post(Command::EndFlash),
        tray::CALLBACK => {
            if matches!(lparam.0 as u32 & 0xFFFF, NIN_SELECT | WM_CONTEXTMENU | NIN_KEYSELECT) {
                post(Command::ToggleMenu);
            }
        }
        REOPEN => post(Command::Settings),
        BROWSER => post(Command::Browser),
        WM_SETTINGCHANGE | WM_THEMECHANGED | WM_DWMCOLORIZATIONCOLORCHANGED => {
            post(Command::Appearance);
            return DefWindowProcW(window, message, wparam, lparam);
        }
        WM_ENDSESSION if wparam.0 != 0 => {
            post(Command::Quit);
            SendMessageW(window, WAKE, None, None);
        }
        WM_CLOSE => post(Command::Quit),
        WM_DESTROY => PostQuitMessage(0),
        _ if message == RESTARTED.with(Cell::get) => post(Command::TaskbarRestarted),
        _ => return DefWindowProcW(window, message, wparam, lparam),
    }
    LRESULT(0)
}

const NIN_SELECT: u32 = WM_USER;
const NIN_KEYSELECT: u32 = WM_USER + 1;

impl App {
    fn new(main: HWND, outline: HWND, instance: HINSTANCE) -> App {
        let past = Instant::now().checked_sub(DEBOUNCE).unwrap_or_else(Instant::now);
        App {
            main,
            instance,
            tray: Tray::new(main),
            outline,
            pin: None,
            browser: Browser::start(main, BROWSER),
            awaited: None,
            video: None,
            turn: 0,
            stranded: None,
            is_guarded: false,
            message: None,
            menu: None,
            menu_closed: past,
            settings: None,
            recording: None,
            warning: None,
            dropdown: None,
            dropdown_closed: past,
            shield: None,
        }
    }

    fn start(&mut self) {
        if let Some(hidden) = Hidden::left_behind() {
            self.give_back(hidden);
        }
        self.tray.add(false, "FloatPeg");
        self.message = self.register_hotkeys();
        log::write(&format!("launched {} hotkeys={}", env!("CARGO_PKG_VERSION"), self.message.is_none()));
        if let Some(message) = &self.message {
            self.tray.notify(message);
        } else if config::take_first_run() {
            self.tray.notify(&tr_with("tray.welcome", &config::shortcut(Slot::Pin).label()));
        }
    }

    fn handle(&mut self, command: Command) {
        match command {
            Command::Toggle => {
                let own = target::is_own(unsafe { GetForegroundWindow() });
                self.toggle(if own { last_target() } else { Target::focused() });
            }
            Command::ToggleLast => {
                self.close_menu();
                self.toggle(last_target());
            }
            Command::Unpin => {
                self.close_menu();
                self.unpin(None);
            }
            Command::Select(window) => {
                self.close_menu();
                self.select(window);
            }
            Command::Pick => self.pick(),
            Command::Conceal => {
                self.close_menu();
                self.conceal();
            }
            Command::Picked(choice) => {
                let Some(shield) = self.shield.take() else { return };
                picker::stop(shield);
                match choice {
                    Some(Choice::Video(video)) => self.follow(video),
                    Some(Choice::Window(window)) => self.select(window),
                    None => {}
                }
                self.scan_videos(false);
            }
            Command::Browser => self.hear_browser(),
            Command::Front => {
                float::front_changed();
                self.front_changed();
            }
            Command::Video(event) => self.video_event(event),
            Command::ToggleMenu => self.toggle_menu(),
            Command::Expand => self.expand(),
            Command::Scroll(down) => self.scroll(down),
            Command::Settings => {
                self.close_menu();
                self.open_settings();
            }
            Command::BeginRecord(slot) => {
                let same = self.recording == Some(slot);
                self.end_recording();
                if !same {
                    self.recording = Some(slot);
                    self.warning = None;
                    self.unregister_hotkeys();
                }
                self.layout_settings();
            }
            Command::Record(key, modifiers) => self.record(key, modifiers),
            Command::ResetShortcuts => {
                self.end_recording();
                self.apply(Slot::ALL.map(Slot::standard));
            }
            Command::ToggleLogin => {
                config::set_opens_at_login(!config::opens_at_login());
                self.layout_settings();
            }
            Command::OpenLanguages => self.open_languages(),
            Command::SetLanguage(language) => {
                self.close_dropdown();
                config::set_language(language);
                strings::use_language(language);
                float::translate();
                self.message = None;
                self.warning = None;
                self.update_tray();
                self.layout_settings();
            }
            Command::Close(role) => match role {
                Role::Menu => self.close_menu(),
                Role::Dropdown => self.close_dropdown(),
                Role::Settings => self.close_settings(),
            },
            Command::Activated { window, active, within } => self.activated(HWND(window as *mut _), active, within),
            Command::Hold => match &self.pin {
                Some(pin) if pin.is_alive() => pin.hold(),
                Some(_) => self.unpin(Some(tr("error.windowClosed"))),
                None => self.hold_video(),
            },
            Command::Fly => self.fly(),
            Command::Rescue => self.rescue(),
            Command::EndFlash => unsafe {
                let _ = KillTimer(Some(self.main), FLASH_TIMER);
                if self.shield.is_none() {
                    picker::hide(self.outline);
                }
            },
            Command::Appearance => {
                surface::restyle();
                self.update_tray();
            }
            Command::TaskbarRestarted => {
                let tip = self.tip();
                self.tray.add(self.pinned().is_some(), &tip);
            }
            Command::Quit => {
                self.close_menu();
                self.close_settings();
                self.unpin(None);
                self.unregister_hotkeys();
                self.tray.remove();
                log::write("quit");
                unsafe {
                    let _ = DestroyWindow(self.main);
                }
            }
        }
    }

    fn toggle(&mut self, target: Option<Target>) {
        self.message = None;
        match (self.pinned(), target) {
            (Some(pinned), Some(target)) if pinned.window == target.window => self.unpin(None),
            (Some(_), None) => self.unpin(None),
            (None, None) => self.fail(tr("error.noWindow")),
            (_, Some(target)) => self.pin(target),
        }
    }

    fn select(&mut self, window: isize) {
        self.message = None;
        match Target::at(HWND(window as *mut _)) {
            Some(target) => self.toggle(Some(target)),
            None => self.fail(tr("error.cannotPin")),
        }
    }

    fn pin(&mut self, target: Target) {
        unsafe {
            if IsIconic(target.window).as_bool() {
                let _ = ShowWindowAsync(target.window, SW_RESTORE);
            }
        }
        self.close_video();
        match Pin::new(target, config::accent()) {
            Ok(pin) => {
                if let Some(old) = self.pin.replace(pin) {
                    old.release();
                }
                log::write("pin");
                unsafe {
                    SetTimer(Some(self.main), HOLD_TIMER, 500, None);
                    SetTimer(Some(self.main), FLASH_TIMER, 600, None);
                }
                if let Some(pin) = &self.pin {
                    picker::surround(self.outline, target::bounds(pin.target.window), false);
                }
                self.update_tray();
            }
            Err(error) => {
                log::write(&format!("pin failed {error:?}"));
                self.fail(tr(error.key()));
                if self.pinned().is_none() {
                    unsafe {
                        let _ = KillTimer(Some(self.main), HOLD_TIMER);
                    }
                }
                self.update_tray();
            }
        }
    }

    fn unpin(&mut self, message: Option<String>) {
        if self.pinned().is_none() {
            return self.close_video();
        }
        self.close_video();
        if let Some(pin) = self.pin.take() {
            pin.release();
        }
        log::write(if message.is_some() { "unpin closed" } else { "unpin" });
        self.message = message;
        unsafe {
            let _ = KillTimer(Some(self.main), HOLD_TIMER);
        }
        self.update_tray();
    }

    fn fail(&mut self, message: String) {
        self.tray.notify(&message);
        self.message = Some(message);
    }

    fn pick(&mut self) {
        self.close_menu();
        if let Some(shield) = self.shield.take() {
            self.scan_videos(false);
            return picker::stop(shield);
        }
        self.shield = picker::start(self.outline, self.instance).ok();
        self.scan_videos(self.shield.is_some());
    }

    fn conceal(&mut self) {
        let Some(pin) = &self.pin else { return self.conceal_video() };
        let window = pin.target.window;
        unsafe {
            let order = if IsIconic(window).as_bool() {
                SW_SHOWNOACTIVATE
            } else if GetForegroundWindow() == window {
                SW_MINIMIZE
            } else {
                SW_SHOWMINNOACTIVE
            };
            let _ = ShowWindowAsync(window, order);
        }
    }

    fn is_concealed(&self) -> bool {
        match &self.pin {
            Some(pin) => unsafe { IsIconic(pin.target.window) }.as_bool(),
            None => self.video.as_ref().is_some_and(|video| video.is_concealed),
        }
    }

    fn pinned(&self) -> Option<&Target> {
        self.pin.as_ref().map(|pin| &pin.target).or(self.video.as_ref().map(|video| &video.target))
    }

    fn tip(&self) -> String {
        if self.pinned().is_some() { tr("tray.pinned") } else { "FloatPeg".into() }
    }

    fn update_tray(&mut self) {
        let tip = self.tip();
        self.tray.update(self.pinned().is_some(), &tip);
    }

    fn activated(&mut self, window: HWND, active: bool, within: bool) {
        if self.settings == Some(window) {
            if active || !within {
                let _ = target::set_topmost(window, active);
            }
            if !active && self.recording.is_some() {
                self.end_recording();
                self.layout_settings();
            }
        } else if !active && self.menu.as_ref().is_some_and(|menu| menu.window == window) {
            self.close_menu();
        } else if !active && self.dropdown == Some(window) {
            self.close_dropdown();
            if let Some(settings) = self.settings.filter(|_| !within) {
                let _ = target::set_topmost(settings, false);
            }
        }
    }
}
