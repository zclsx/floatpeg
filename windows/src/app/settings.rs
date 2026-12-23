use super::{App, Command, Slot, DEBOUNCE};
use crate::canvas::Rect;
use crate::config;
use crate::panels::{self, SettingsState};
use crate::shortcut::Shortcut;
use crate::strings::{tr, tr_with};
use crate::surface::{self, graphics};
use crate::view::View;
use std::time::Instant;
use windows::core::HSTRING;
use windows::Win32::Foundation::POINT;
use windows::Win32::UI::Input::KeyboardAndMouse::{RegisterHotKey, UnregisterHotKey, HOT_KEY_MODIFIERS, MOD_NOREPEAT};
use windows::Win32::UI::WindowsAndMessaging::{GetCursorPos, GetForegroundWindow, SetForegroundWindow, SetWindowTextW};

impl App {
    pub(super) fn settings_view(&self) -> Option<View> {
        let state = SettingsState { recording: self.recording, warning: self.warning.clone() };
        graphics().ok().map(|graphics| panels::settings(&state, &graphics))
    }

    pub(super) fn open_settings(&mut self) {
        if let Some(window) = self.settings {
            unsafe {
                let _ = SetForegroundWindow(window);
            }
            return;
        }
        self.warning = None;
        let Some(view) = self.settings_view() else { return };
        let mut cursor = POINT::default();
        unsafe {
            let _ = GetCursorPos(&mut cursor);
        }
        let (work, scale) = panels::screen(cursor);
        let size = surface::scaled(Rect::new(0.0, 0.0, view.width, view.height), scale);
        self.settings = surface::open(view, &tr("settings.title"), panels::centered(size, work), self.instance).ok();
    }

    pub(super) fn layout_settings(&mut self) {
        if let (Some(window), Some(view)) = (self.settings, self.settings_view()) {
            unsafe {
                let _ = SetWindowTextW(window, &HSTRING::from(tr("settings.title")));
            }
            surface::replace(window, view);
        }
    }

    pub(super) fn close_settings(&mut self) {
        self.end_recording();
        self.close_dropdown();
        if let Some(window) = self.settings.take() {
            surface::close(window);
        }
    }

    pub(super) fn open_languages(&mut self) {
        if self.dropdown.is_some() {
            return self.close_dropdown();
        }
        if self.dropdown_closed.elapsed() < DEBOUNCE {
            return;
        }
        let Some(anchor) = self.settings.and_then(|window| surface::screen_rect(window, Command::OpenLanguages)) else { return };
        let (work, scale) = panels::screen(POINT { x: anchor.left, y: anchor.top });
        let view = panels::languages((anchor.right - anchor.left) as f32 / scale);
        let size = (anchor.right - anchor.left, (view.height * scale).round() as i32);
        let area = panels::beside(anchor, size, work, (4.0 * scale) as i32);
        self.dropdown = surface::open(view, "FloatPeg", area, self.instance).ok();
    }

    pub(super) fn close_dropdown(&mut self) {
        if let Some(window) = self.dropdown.take() {
            self.dropdown_closed = Instant::now();
            if let Some(settings) = self.settings {
                unsafe {
                    if GetForegroundWindow() == window {
                        let _ = SetForegroundWindow(settings);
                    }
                }
            }
            surface::close(window);
        }
    }

    pub(super) fn record(&mut self, key: u32, modifiers: u32) {
        let Some(slot) = self.recording else { return };
        if key == 0x1B && modifiers == 0 {
            self.end_recording();
            return self.layout_settings();
        }
        let Some(shortcut) = Shortcut::new(modifiers, key) else { return };
        self.end_recording();
        match slot {
            Slot::Pin => self.apply(shortcut, config::pick_shortcut()),
            Slot::Pick => self.apply(config::pin_shortcut(), shortcut),
        }
    }

    pub(super) fn end_recording(&mut self) {
        if self.recording.take().is_some() {
            self.register_hotkeys();
        }
    }

    pub(super) fn apply(&mut self, pin: Shortcut, pick: Shortcut) {
        self.warning = None;
        if pin == pick {
            self.warning = Some(tr("settings.duplicate"));
        } else {
            let old = (config::pin_shortcut(), config::pick_shortcut());
            config::set_shortcuts(pin, pick);
            if let Some(error) = self.register_hotkeys() {
                config::set_shortcuts(old.0, old.1);
                self.register_hotkeys();
                self.warning = Some(error);
            } else {
                self.message = None;
            }
        }
        self.layout_settings();
    }

    pub(super) fn register_hotkeys(&self) -> Option<String> {
        self.unregister_hotkeys();
        let mut error = None;
        for (id, shortcut) in [(1, config::pin_shortcut()), (2, config::pick_shortcut())] {
            let modifiers = HOT_KEY_MODIFIERS(shortcut.modifiers) | MOD_NOREPEAT;
            if unsafe { RegisterHotKey(Some(self.main), id, modifiers, shortcut.key) }.is_err() {
                error = Some(tr_with("error.hotkey", &shortcut.label()));
            }
        }
        error
    }

    pub(super) fn unregister_hotkeys(&self) {
        for id in [1, 2] {
            unsafe {
                let _ = UnregisterHotKey(Some(self.main), id);
            }
        }
    }
}
