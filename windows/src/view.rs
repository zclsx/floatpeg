use crate::app::Command;
use crate::canvas::{Align, Color, Font, Graphics, Rect};
use crate::config;
use windows::Win32::Graphics::Direct2D::ID2D1Bitmap;

pub const BODY: Font = Font { size: 13.0, bold: false, symbol: false };
const SMALL: Font = Font { size: 11.0, bold: false, symbol: false };
const HEADER: Font = Font { size: 11.0, bold: true, symbol: false };
const STRONG: Font = Font { size: 13.0, bold: true, symbol: false };
const TITLE: Font = Font { size: 18.0, bold: true, symbol: false };
const GLYPH: Font = Font { size: 15.0, bold: false, symbol: true };
const SMALL_GLYPH: Font = Font { size: 10.0, bold: false, symbol: true };

pub mod glyph {
    pub const PIN: char = '\u{E718}';
    pub const POINTER: char = '\u{E7C9}';
    pub const MORE: char = '\u{E712}';
    pub const SETTINGS: char = '\u{E713}';
    pub const POWER: char = '\u{E7E8}';
    pub const CHECK: char = '\u{E73E}';
    pub const CHEVRON: char = '\u{E70D}';
    pub const CLOSE: char = '\u{E8BB}';
    pub const WINDOW: char = '\u{E737}';
    pub const SHOW: char = '\u{E890}';
    pub const HIDE: char = '\u{ED1A}';
}

#[derive(Clone, Copy, PartialEq, Debug)]
pub enum Role {
    Menu,
    Settings,
    Dropdown,
}

#[derive(Clone)]
pub enum Icon {
    None,
    Glyph(char),
    Image(ID2D1Bitmap),
}

#[derive(Clone)]
pub enum Kind {
    Row { icon: Icon, title: String, trailing: String },
    Pinned { icon: Icon, title: String, detail: String, trailing: String },
    Header(String),
    Note(String),
    Divider,
    Title(String),
    Label(String),
    Caption(String),
    Warning(String),
    Button { text: String, chevron: bool, active: bool },
    Toggle(bool),
    Close,
}

#[derive(Clone)]
pub struct Item {
    pub kind: Kind,
    pub rect: Rect,
    pub command: Option<Command>,
}

#[derive(Clone)]
pub struct View {
    pub role: Role,
    pub items: Vec<Item>,
    pub hover: Option<usize>,
    pub width: f32,
    pub height: f32,
}

#[derive(Clone, Copy)]
pub struct Theme {
    pub dark: bool,
    pub glass: bool,
    pub accent: u32,
}

impl Theme {
    pub fn current(glass: bool) -> Theme {
        Theme { dark: config::apps_use_dark(), glass, accent: config::accent() }
    }

    fn ink(self) -> u32 {
        if self.dark { 0xFFFFFF } else { 0x1B1B1B }
    }

    fn text(self) -> Color {
        Color(self.ink(), 0.95)
    }

    fn secondary(self) -> Color {
        Color(self.ink(), 0.62)
    }

    fn wash(self, amount: f32) -> Color {
        Color(self.ink(), amount)
    }

    fn background(self) -> Color {
        Color(if self.dark { 0x2B2B2B } else { 0xF7F7F7 }, 1.0)
    }

    fn warning(self) -> Color {
        Color(if self.dark { 0xFFB454 } else { 0xA84E00 }, 1.0)
    }
}

impl View {
    pub fn new(role: Role, width: f32) -> View {
        View { role, items: Vec::new(), hover: None, width, height: 0.0 }
    }

    pub fn stack(role: Role, width: f32, padding: f32, rows: Vec<(Kind, Option<Command>)>) -> View {
        let mut view = View::new(role, width);
        let mut y = padding;
        for (kind, command) in rows {
            let height = match kind {
                Kind::Pinned { .. } => 52.0,
                Kind::Header(_) | Kind::Note(_) => 26.0,
                Kind::Divider => 11.0,
                _ => 32.0,
            };
            view.items.push(Item { kind, rect: Rect::new(padding, y, width - padding * 2.0, height), command });
            y += height + 2.0;
        }
        view.height = y - 2.0 + padding;
        view
    }

    pub fn add(&mut self, kind: Kind, rect: Rect, command: Option<Command>) {
        self.items.push(Item { kind, rect, command });
    }

    pub fn hit(&self, x: f32, y: f32) -> Option<usize> {
        self.items.iter().position(|item| item.command.is_some() && item.rect.contains(x, y))
    }

    pub fn step(&mut self, forward: bool) {
        let choices: Vec<usize> = (0..self.items.len()).filter(|index| self.items[*index].command.is_some()).collect();
        if choices.is_empty() {
            return;
        }
        let current = self.hover.and_then(|hover| choices.iter().position(|index| *index == hover));
        let next = match (current, forward) {
            (Some(index), true) => (index + 1) % choices.len(),
            (Some(index), false) => (index + choices.len() - 1) % choices.len(),
            (None, true) => 0,
            (None, false) => choices.len() - 1,
        };
        self.hover = Some(choices[next]);
    }

    pub fn draw(&self, graphics: &Graphics, theme: Theme) {
        if !theme.glass {
            let all = Rect::new(0.0, 0.0, self.width, self.height);
            graphics.fill(all, 0.0, theme.background());
            graphics.stroke(all.inset(0.5, 0.5), 0.0, 1.0, theme.wash(0.16));
        }
        for (index, item) in self.items.iter().enumerate() {
            item.draw(graphics, theme, self.hover == Some(index), self.role);
        }
    }
}

impl Item {
    fn draw(&self, graphics: &Graphics, theme: Theme, hovered: bool, role: Role) {
        let rect = self.rect;
        let radius = if role == Role::Dropdown { 5.0 } else { 6.0 };
        let line = |x: f32, width: f32| Rect::new(rect.x + x, rect.y, width, rect.h);
        match &self.kind {
            Kind::Row { icon, title, trailing } => {
                if hovered {
                    graphics.fill(rect, radius, theme.wash(0.1));
                }
                icon.draw(graphics, Rect::new(rect.x + 10.0, rect.y + (rect.h - 20.0) / 2.0, 20.0, 20.0), theme);
                let end = Self::trailing(graphics, rect, trailing, theme);
                graphics.text(title, line(40.0, rect.w - 40.0 - end), BODY, Align::Leading, theme.text());
            }
            Kind::Pinned { icon, title, detail, trailing } => {
                graphics.fill(rect, radius, Color(theme.accent, if hovered { 0.42 } else { 0.28 }));
                icon.draw(graphics, Rect::new(rect.x + 10.0, rect.y + 10.0, 32.0, 32.0), theme);
                let end = Self::trailing(graphics, rect, trailing, theme);
                let text = |y: f32, height: f32| Rect::new(rect.x + 52.0, rect.y + y, rect.w - 52.0 - end, height);
                graphics.text(title, text(8.0, 19.0), STRONG, Align::Leading, theme.text());
                graphics.text(detail, text(27.0, 16.0), SMALL, Align::Leading, theme.secondary());
            }
            Kind::Header(text) => graphics.text(text, line(10.0, rect.w - 20.0), HEADER, Align::Leading, theme.secondary()),
            Kind::Note(text) => graphics.text(text, line(10.0, rect.w - 20.0), SMALL, Align::Leading, theme.warning()),
            Kind::Divider => graphics.fill(Rect::new(rect.x + 10.0, rect.y + rect.h / 2.0, rect.w - 20.0, 1.0), 0.0, theme.wash(0.12)),
            Kind::Title(text) => graphics.text(text, rect, TITLE, Align::Leading, theme.text()),
            Kind::Label(text) => graphics.text(text, rect, BODY, Align::Leading, theme.text()),
            Kind::Caption(text) => graphics.text(text, rect, SMALL, Align::Leading, theme.secondary()),
            Kind::Warning(text) => graphics.text(text, rect, SMALL, Align::Leading, theme.warning()),
            Kind::Button { text, chevron, active } => {
                graphics.fill(rect, radius, theme.wash(if hovered { 0.14 } else { 0.08 }));
                let border = if *active { Color(theme.accent, 1.0) } else { theme.wash(0.1) };
                graphics.stroke(rect.inset(0.5, 0.5), radius, 1.0, border);
                graphics.text(text, rect.inset(if *chevron { 26.0 } else { 8.0 }, 0.0), BODY, Align::Center, theme.text());
                if *chevron {
                    let mark = Rect::new(rect.x + rect.w - 26.0, rect.y, 20.0, rect.h);
                    graphics.text(&glyph::CHEVRON.to_string(), mark, SMALL_GLYPH, Align::Center, theme.secondary());
                }
            }
            Kind::Toggle(on) => {
                let radius = rect.h / 2.0;
                if *on {
                    graphics.fill(rect, radius, Color(theme.accent, if hovered { 0.9 } else { 1.0 }));
                } else {
                    graphics.fill(rect, radius, theme.wash(if hovered { 0.12 } else { 0.06 }));
                    graphics.stroke(rect.inset(0.5, 0.5), radius, 1.0, theme.wash(0.55));
                }
                let side = rect.h - 8.0;
                let x = if *on { rect.x + rect.w - side - 4.0 } else { rect.x + 4.0 };
                let knob = if *on { Color(0xFFFFFF, 1.0) } else { theme.wash(0.7) };
                graphics.fill(Rect::new(x, rect.y + 4.0, side, side), side / 2.0, knob);
            }
            Kind::Close => {
                if hovered {
                    graphics.fill(rect, 5.0, Color(0xC42B1C, 1.0));
                }
                let color = if hovered { Color(0xFFFFFF, 1.0) } else { theme.text() };
                graphics.text(&glyph::CLOSE.to_string(), rect, SMALL_GLYPH, Align::Center, color);
            }
        }
    }

    fn trailing(graphics: &Graphics, rect: Rect, text: &str, theme: Theme) -> f32 {
        if text.is_empty() {
            return 10.0;
        }
        let width = graphics.measure(text, BODY) + 2.0;
        let area = Rect::new(rect.x + rect.w - 10.0 - width, rect.y, width, rect.h);
        graphics.text(text, area, BODY, Align::Trailing, theme.secondary());
        width + 20.0
    }
}

impl Icon {
    fn draw(&self, graphics: &Graphics, rect: Rect, theme: Theme) {
        match self {
            Icon::None => {}
            Icon::Glyph(symbol) => graphics.text(&symbol.to_string(), rect, GLYPH, Align::Center, theme.text()),
            Icon::Image(image) => graphics.draw_image(image, rect),
        }
    }
}
