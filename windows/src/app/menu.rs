use super::{App, DEBOUNCE};
use crate::canvas::Rect;
use crate::panels::{self, MenuState};
use crate::surface::{self, graphics};
use crate::target::Target;
use crate::view::{glyph, Icon};
use std::time::Instant;
use windows::Win32::Foundation::{HWND, POINT, RECT};
use windows::Win32::UI::WindowsAndMessaging::{GetCursorPos, SetWindowPos, SWP_NOACTIVATE, SWP_NOZORDER};

pub(super) struct Menu {
    pub(super) window: HWND,
    windows: Vec<(Target, Icon)>,
    expanded: bool,
    offset: usize,
    anchor: RECT,
}

impl App {
    pub(super) fn toggle_menu(&mut self) {
        if self.menu.is_some() {
            return self.close_menu();
        }
        if self.menu_closed.elapsed() < DEBOUNCE {
            return;
        }
        let mut cursor = POINT::default();
        unsafe {
            let _ = GetCursorPos(&mut cursor);
        }
        let fallback = RECT { left: cursor.x, top: cursor.y, right: cursor.x, bottom: cursor.y };
        let anchor = self.tray.area().unwrap_or(fallback);
        let windows = Target::all()
            .into_iter()
            .map(|target| {
                let image = target.icon().and_then(|icon| graphics().ok()?.image(icon.handle));
                (target, image.map_or(Icon::Glyph(glyph::WINDOW), Icon::Image))
            })
            .collect();
        self.menu = Some(Menu { window: HWND::default(), windows, expanded: false, offset: 0, anchor });
        self.layout_menu();
    }

    pub(super) fn layout_menu(&mut self) {
        let concealed = self.is_concealed();
        let Some(menu) = &mut self.menu else { return };
        let view = panels::menu(&MenuState {
            pinned: self.pin.as_ref().map(|pin| &pin.target).or(self.video.as_ref().map(|video| &video.target)),
            concealed,
            windows: &menu.windows,
            message: self.message.as_deref(),
            expanded: menu.expanded,
            offset: menu.offset,
        });
        let (work, scale) = panels::screen(POINT { x: menu.anchor.left, y: menu.anchor.top });
        let size = surface::scaled(Rect::new(0.0, 0.0, view.width, view.height), scale);
        let area = panels::beside(menu.anchor, size, work, (8.0 * scale) as i32);
        if menu.window.is_invalid() {
            match surface::open(view, "FloatPeg", area, self.instance) {
                Ok(window) => menu.window = window,
                Err(_) => self.menu = None,
            }
        } else {
            place(menu.window, area);
            surface::replace(menu.window, view);
        }
    }

    pub(super) fn expand(&mut self) {
        if let Some(menu) = &mut self.menu {
            menu.expanded = true;
        }
        self.layout_menu();
    }

    pub(super) fn scroll(&mut self, down: bool) {
        let Some(menu) = &mut self.menu else { return };
        if !menu.expanded {
            return;
        }
        let pinned = self.pin.as_ref().map(|pin| pin.target.window);
        let total = menu.windows.iter().filter(|(target, _)| Some(target.window) != pinned).count();
        let offset = if down { menu.offset + 1 } else { menu.offset.saturating_sub(1) };
        menu.offset = offset.min(panels::last_offset(total));
        self.layout_menu();
    }

    pub(super) fn close_menu(&mut self) {
        if let Some(menu) = self.menu.take() {
            self.menu_closed = Instant::now();
            surface::close(menu.window);
        }
    }
}

fn place(window: HWND, area: RECT) {
    let (width, height) = (area.right - area.left, area.bottom - area.top);
    unsafe {
        let _ = SetWindowPos(window, None, area.left, area.top, width, height, SWP_NOZORDER | SWP_NOACTIVATE);
    }
}
