use crate::app::Command;
use crate::canvas::{Graphics, Rect};
use crate::config;
use crate::shortcut::Slot;
use crate::strings::{tr, tr_with, Language};
use crate::target::Target;
use crate::view::{glyph, Icon, Kind, Role, View};
use windows::Win32::Foundation::{POINT, RECT};
use windows::Win32::Graphics::Gdi::{GetMonitorInfoW, MonitorFromPoint, MONITORINFO, MONITOR_DEFAULTTONEAREST};
use windows::Win32::UI::HiDpi::{GetDpiForMonitor, MDT_EFFECTIVE_DPI};

const RECENT: usize = 5;
const PAGE: usize = 10;

pub struct MenuState<'a> {
    pub pinned: Option<&'a Target>,
    pub concealed: bool,
    pub windows: &'a [(Target, Icon)],
    pub message: Option<&'a str>,
    pub expanded: bool,
    pub offset: usize,
}

pub struct SettingsState {
    pub recording: Option<Slot>,
    pub warning: Option<String>,
}

pub fn menu(state: &MenuState) -> View {
    let mut rows: Vec<(Kind, Option<Command>)> = Vec::new();
    let row = |icon: Icon, title: String, trailing: String| Kind::Row { icon, title, trailing };
    let same = |target: &Target| state.pinned.is_some_and(|pinned| pinned.window == target.window);
    if let Some(pinned) = state.pinned {
        let current = state.windows.iter().find(|(target, _)| same(target));
        let title = current.map(|(target, _)| target.full_name()).unwrap_or_else(|| pinned.full_name());
        let icon = current.map(|(_, icon)| icon.clone()).unwrap_or(Icon::Glyph(glyph::WINDOW));
        let kind = Kind::Pinned { icon, title, detail: tr_with("menu.pinned", &pinned.app), trailing: tr("menu.unpin") };
        rows.push((kind, Some(Command::Unpin)));
        let (icon, key) = if state.concealed { (glyph::SHOW, "menu.show") } else { (glyph::HIDE, "menu.hide") };
        rows.push((row(Icon::Glyph(icon), tr(key), config::shortcut(Slot::Hide).label()), Some(Command::Conceal)));
        rows.push((Kind::Divider, None));
    }
    if let Some(message) = state.message {
        rows.push((Kind::Note(message.to_string()), None));
    }
    rows.push((row(Icon::Glyph(glyph::PIN), tr("menu.pinCurrent"), config::shortcut(Slot::Pin).label()), Some(Command::ToggleLast)));
    rows.push((row(Icon::Glyph(glyph::POINTER), tr("menu.pick"), config::shortcut(Slot::Pick).label()), Some(Command::Pick)));
    rows.push((Kind::Divider, None));
    rows.push((Kind::Header(tr(if state.expanded { "menu.all" } else { "menu.recent" })), None));
    let others: Vec<&(Target, Icon)> = state.windows.iter().filter(|(target, _)| !same(target)).collect();
    let (skip, count) = if state.expanded { (state.offset, PAGE) } else { (0, RECENT) };
    for (target, icon) in others.iter().skip(skip).take(count) {
        rows.push((row(icon.clone(), target.full_name(), String::new()), Some(Command::Select(target.window.0 as isize))));
    }
    if !state.expanded && others.len() > RECENT {
        let title = tr_with("menu.more", &(others.len() - RECENT).to_string());
        rows.push((row(Icon::Glyph(glyph::MORE), title, String::new()), Some(Command::Expand)));
    }
    rows.push((Kind::Divider, None));
    rows.push((row(Icon::Glyph(glyph::SETTINGS), tr("menu.settings"), String::new()), Some(Command::Settings)));
    rows.push((row(Icon::Glyph(glyph::POWER), tr("menu.quit"), String::new()), Some(Command::Quit)));
    View::stack(Role::Menu, 340.0, 8.0, rows)
}

pub fn last_offset(total: usize) -> usize {
    total.saturating_sub(PAGE)
}

pub fn settings(state: &SettingsState, graphics: &Graphics) -> View {
    const WIDTH: f32 = 420.0;
    const EDGE: f32 = 24.0;
    const CONTROL: f32 = 170.0;
    let mut view = View::new(Role::Settings, WIDTH);
    let control = |y: f32| Rect::new(WIDTH - EDGE - CONTROL, y, CONTROL, 30.0);
    let label = |y: f32| Rect::new(EDGE, y, WIDTH - EDGE * 2.0 - CONTROL - 12.0, 30.0);
    let button = |text: String, chevron: bool, active: bool| Kind::Button { text, chevron, active };
    let shortcut = |slot: Slot, label: String| {
        let active = state.recording == Some(slot);
        button(if active { tr("settings.record") } else { label }, false, active)
    };

    view.add(Kind::Close, Rect::new(WIDTH - 42.0, 8.0, 34.0, 28.0), Some(Command::Close(Role::Settings)));
    view.add(Kind::Title(tr("settings.title")), Rect::new(EDGE, 22.0, 300.0, 28.0), None);
    let mut y = 66.0;
    for slot in Slot::ALL {
        view.add(Kind::Label(tr(slot.title())), label(y), None);
        view.add(shortcut(slot, config::shortcut(slot).label()), control(y), Some(Command::BeginRecord(slot)));
        y += 40.0;
    }
    let reset = tr("settings.reset");
    let width = (graphics.measure(&reset, crate::view::BODY) + 28.0).max(CONTROL);
    if let Some(warning) = &state.warning {
        view.add(Kind::Warning(warning.clone()), Rect::new(EDGE, y, WIDTH - EDGE * 2.0 - width - 8.0, 30.0), None);
    }
    view.add(button(reset, false, false), Rect::new(WIDTH - EDGE - width, y, width, 30.0), Some(Command::ResetShortcuts));
    y += 42.0;
    view.add(Kind::Divider, Rect::new(EDGE - 10.0, y, WIDTH - EDGE * 2.0 + 20.0, 11.0), None);
    y += 23.0;
    view.add(Kind::Label(tr("settings.login")), label(y), None);
    view.add(Kind::Toggle(config::opens_at_login()), Rect::new(WIDTH - EDGE - 40.0, y + 5.0, 40.0, 20.0), Some(Command::ToggleLogin));
    y += 40.0;
    view.add(Kind::Label(tr("settings.language")), label(y), None);
    let language = config::language().map(|language| language.name().to_string()).unwrap_or_else(|| tr("settings.system"));
    view.add(button(language, true, false), control(y), Some(Command::OpenLanguages));
    y += 42.0;
    view.add(Kind::Caption(tr_with("settings.version", env!("CARGO_PKG_VERSION"))), Rect::new(EDGE, y, 200.0, 18.0), None);
    view.height = y + 18.0 + 20.0;
    view
}

pub fn languages(width: f32) -> View {
    let current = config::language();
    let choices = std::iter::once(None).chain(Language::ALL.map(Some));
    let rows = choices
        .map(|choice| {
            let icon = if choice == current { Icon::Glyph(glyph::CHECK) } else { Icon::None };
            let title = choice.map(|language| language.name().to_string()).unwrap_or_else(|| tr("settings.system"));
            (Kind::Row { icon, title, trailing: String::new() }, Some(Command::SetLanguage(choice)))
        })
        .collect();
    View::stack(Role::Dropdown, width, 4.0, rows)
}

pub fn screen(point: POINT) -> (RECT, f32) {
    let mut info = MONITORINFO { cbSize: size_of::<MONITORINFO>() as u32, ..Default::default() };
    let (mut dpi, mut other) = (96, 96);
    unsafe {
        let monitor = MonitorFromPoint(point, MONITOR_DEFAULTTONEAREST);
        let _ = GetMonitorInfoW(monitor, &mut info);
        let _ = GetDpiForMonitor(monitor, MDT_EFFECTIVE_DPI, &mut dpi, &mut other);
    }
    (info.rcWork, dpi as f32 / 96.0)
}

pub fn beside(anchor: RECT, size: (i32, i32), work: RECT, gap: i32) -> RECT {
    let (width, height) = size;
    let x = ((anchor.left + anchor.right - width) / 2).min(work.right - width - gap).max(work.left + gap);
    let below = anchor.bottom + gap;
    let y = if below + height <= work.bottom { below } else { anchor.top.min(work.bottom) - gap - height };
    let y = y.max(work.top + gap);
    RECT { left: x, top: y, right: x + width, bottom: y + height }
}

pub fn centered(size: (i32, i32), work: RECT) -> RECT {
    let x = (work.left + work.right - size.0) / 2;
    let y = (work.top + work.bottom - size.1) / 2;
    RECT { left: x, top: y, right: x + size.0, bottom: y + size.1 }
}
