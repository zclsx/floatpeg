use crate::canvas::{Color, Graphics, Rect};
use windows::Win32::Graphics::Direct2D::Common::{
    D2D1_BEZIER_SEGMENT, D2D1_FIGURE_BEGIN_FILLED, D2D1_FIGURE_BEGIN_HOLLOW, D2D1_FIGURE_END_CLOSED, D2D1_FIGURE_END_OPEN,
};

#[derive(Clone, Copy, PartialEq, Debug)]
pub enum Control {
    Unpin,
    Return,
    Resize,
}

#[derive(Clone, Copy, PartialEq, Debug, Default)]
pub struct Look {
    pub solid: bool,
    pub contrast: bool,
}

#[derive(Clone, Copy, PartialEq, Debug)]
pub struct Controls {
    pub width: f32,
    pub height: f32,
    pub hovered: Option<Control>,
    pub pressed: Option<Control>,
    pub look: Look,
}

impl Control {
    pub const ALL: [Control; 3] = [Control::Unpin, Control::Return, Control::Resize];
}

const CAPSULE: Rect = Rect::new(10.0, 8.0, 76.0, 34.0);
const WHITE: Color = Color(0xFFFFFF, 1.0);

impl Controls {
    pub fn area(&self, control: Control) -> Rect {
        let half = CAPSULE.w / 2.0;
        match control {
            Control::Unpin => Rect::new(CAPSULE.x, CAPSULE.y, half, CAPSULE.h),
            Control::Return => Rect::new(CAPSULE.x + half, CAPSULE.y, half, CAPSULE.h),
            Control::Resize => Rect::new(self.width - 46.0, 4.0, 42.0, 42.0),
        }
    }

    pub fn hit(&self, x: f32, y: f32) -> Option<Control> {
        Control::ALL.into_iter().find(|control| self.area(*control).contains(x, y))
    }

    pub fn draw(&self, graphics: &Graphics) {
        self.look.plate(graphics, CAPSULE);
        self.look.plate(graphics, self.area(Control::Resize).inset(6.0, 6.0));
        if self.look.contrast {
            graphics.fill(Rect::new(47.0, 17.0, 2.0, 16.0), 0.0, WHITE);
        } else {
            graphics.fill(Rect::new(47.0, 18.0, 1.0, 14.0), 0.0, Color(0xFFFFFF, 0.36));
        }

        for control in Control::ALL {
            let area = self.area(control);
            let pressed = self.pressed == Some(control);
            if self.pressed.or(self.hovered) == Some(control) {
                let pad = match control {
                    Control::Resize => area.inset(8.5, 8.5),
                    _ => area.inset(2.0, 2.5),
                };
                let hover = if self.look.contrast { 0.14 } else { 0.075 };
                let alpha = hover + if pressed { 0.072 } else { 0.0 };
                graphics.fill(pad, pad.h / 2.0, Color(0xFFFFFF, alpha));
                graphics.stroke(pad, pad.h / 2.0, 0.8, Color(0xFFFFFF, 0.24));
            }
            let center = (area.x + area.w / 2.0, area.y + area.h / 2.0);
            let scale = if pressed { 0.875 } else { 1.0 };
            let (shape, width) = match control {
                Control::Unpin => {
                    mark(graphics, center, scale, PIN, None);
                    (SLASH, 1.62)
                }
                Control::Return => (BROWSER, 1.64),
                Control::Resize => (ARROWS, 1.9),
            };
            let width = if self.look.contrast { 2.2 } else { width };
            mark(graphics, center, scale, shape, Some(width * scale));
        }
    }
}

impl Look {
    fn plate(self, graphics: &Graphics, rect: Rect) {
        let radius = rect.h / 2.0;
        if self.contrast || self.solid {
            let (base, edge, width) = if self.contrast {
                (0x0B0B0B, WHITE, 2.0)
            } else {
                (0x2E2E2E, Color(0xFFFFFF, 0.52), 1.0)
            };
            let inset = width / 2.0;
            graphics.fill(rect, radius, Color(base, 1.0));
            graphics.stroke(rect.inset(inset, inset), radius - inset, width, edge);
            return;
        }

        graphics.fill(rect, radius, Color(0, 0.10));
        graphics.fill(rect.inset(0.5, 0.5), radius - 0.5, Color(0x0B0D11, 0.68));
        let cx = rect.x + rect.w / 2.0;
        let _ = graphics.rounded_gradient(
            rect.inset(0.85, 0.85),
            radius - 0.85,
            None,
            (cx - 2.0, rect.y),
            (cx + 2.0, rect.y + rect.h),
            [(0.0, Color(0xFFFFFF, 0.135)), (0.27, Color(0xFFFFFF, 0.0)), (0.78, Color(0, 0.02)), (1.0, Color(0, 0.045))],
        );
        let _ = graphics.rounded_gradient(
            rect.inset(0.5, 0.5),
            radius - 0.5,
            Some(1.0),
            (cx - 4.0, rect.y),
            (cx + 4.0, rect.y + rect.h),
            [(0.0, Color(0xFFFFFF, 0.55)), (0.22, Color(0xFFFFFF, 0.24)), (0.60, Color(0xFFFFFF, 0.075)), (1.0, Color(0xFFFFFF, 0.33))],
        );
    }
}

enum Segment {
    Move(f32, f32),
    Line(f32, f32),
    Curve(f32, f32, f32, f32, f32, f32),
}

use Segment::{Curve, Line, Move};

fn mark(graphics: &Graphics, center: (f32, f32), scale: f32, shape: &[Segment], stroke: Option<f32>) {
    let point = |x: f32, y: f32| {
        let mut p = D2D1_BEZIER_SEGMENT::default().point1;
        p.X = center.0 + (x - 9.0) * scale;
        p.Y = center.1 + (y - 9.0) * scale;
        p
    };
    let (begin, end) = if stroke.is_some() {
        (D2D1_FIGURE_BEGIN_HOLLOW, D2D1_FIGURE_END_OPEN)
    } else {
        (D2D1_FIGURE_BEGIN_FILLED, D2D1_FIGURE_END_CLOSED)
    };
    let _ = graphics.path(WHITE, stroke, |sink| unsafe {
        for (i, step) in shape.iter().enumerate() {
            match *step {
                Move(x, y) => {
                    if i > 0 {
                        sink.EndFigure(end);
                    }
                    sink.BeginFigure(point(x, y), begin);
                }
                Line(x, y) => sink.AddLine(point(x, y)),
                Curve(a, b, c, d, x, y) => sink.AddBezier(&D2D1_BEZIER_SEGMENT {
                    point1: point(a, b),
                    point2: point(c, d),
                    point3: point(x, y),
                }),
            }
        }
        sink.EndFigure(end);
    });
}

const PIN: &[Segment] = &[
    Move(4.96, 1.98),
    Curve(5.1, 1.57, 5.52, 1.3, 6.1, 1.3),
    Line(12.45, 1.3),
    Curve(13.27, 1.3, 13.77, 1.78, 13.77, 2.47),
    Curve(13.77, 3.17, 13.28, 3.63, 12.45, 3.63),
    Line(12.12, 3.63),
    Line(12.12, 5.58),
    Curve(12.12, 7.47, 14.65, 7.74, 14.65, 10.55),
    Curve(14.65, 10.98, 14.48, 11.28, 14.27, 11.29),
    Line(4.96, 1.98),
    Move(5.34, 7.12),
    Curve(4.44, 8.11, 3.35, 8.69, 3.35, 10.62),
    Curve(3.35, 11.26, 3.71, 11.62, 4.43, 11.62),
    Line(8.08, 11.62),
    Line(8.08, 14.26),
    Curve(8.08, 14.85, 8.46, 15.91, 8.74, 16.42),
    Curve(8.88, 16.7, 9.12, 16.7, 9.26, 16.42),
    Curve(9.54, 15.91, 9.92, 14.85, 9.92, 14.26),
    Line(9.92, 11.7),
    Line(5.34, 7.12),
];

const SLASH: &[Segment] = &[
    Move(2.55, 1.95),
    Line(16.05, 15.45),
];

const BROWSER: &[Segment] = &[
    Move(5.75, 14.4),
    Line(5.4, 14.4),
    Curve(3.0, 14.4, 2.0, 13.38, 2.0, 11.05),
    Line(2.0, 6.0),
    Curve(2.0, 3.62, 3.02, 2.6, 5.4, 2.6),
    Line(12.6, 2.6),
    Curve(14.98, 2.6, 16.0, 3.62, 16.0, 6.0),
    Line(16.0, 8.2),
    Move(5.05, 6.0),
    Line(5.21, 6.0),
    Move(8.08, 6.0),
    Line(8.24, 6.0),
    Move(11.8, 7.9),
    Line(8.89, 10.81),
    Curve(8.44, 11.26, 8.44, 11.56, 8.89, 12.01),
    Line(11.8, 14.92),
    Move(9.05, 11.41),
    Line(12.26, 11.41),
    Curve(15.05, 11.41, 16.05, 12.52, 16.05, 15.55),
];

const ARROWS: &[Segment] = &[
    Move(2.9, 9.65),
    Line(2.9, 13.68),
    Curve(2.9, 14.73, 3.27, 15.1, 4.32, 15.1),
    Line(8.35, 15.1),
    Move(3.42, 14.58),
    Line(7.69, 10.31),
    Move(10.31, 7.69),
    Line(14.58, 3.42),
    Move(9.65, 2.9),
    Line(13.68, 2.9),
    Curve(14.73, 2.9, 15.1, 3.27, 15.1, 4.32),
    Line(15.1, 8.35),
];

#[cfg(test)]
mod tests {
    use super::*;
    use std::{fs, path::Path};
    use windows::Win32::System::Com::{CoInitializeEx, COINIT_APARTMENTTHREADED};

    fn sample(width: f32) -> Controls {
        Controls {
            width,
            height: (width * 9.0 / 16.0).round(),
            hovered: None,
            pressed: None,
            look: Look::default(),
        }
    }

    #[test]
    fn areas_fit_above_player() {
        for width in [200.0, 873.0] {
            let controls = sample(width);
            let areas = Control::ALL.map(|key| controls.area(key));
            assert_eq!(
                areas,
                [
                    Rect::new(10.0, 8.0, 38.0, 34.0),
                    Rect::new(48.0, 8.0, 38.0, 34.0),
                    Rect::new(width - 46.0, 4.0, 42.0, 42.0),
                ]
            );
            for rect in areas {
                assert!(rect.x >= 0.0 && rect.x + rect.w <= width);
                assert!(rect.y >= 0.0 && rect.y + rect.h <= controls.height * 0.84);
            }
            for pair in areas.windows(2) {
                assert!(pair[0].x + pair[0].w <= pair[1].x);
            }
        }
    }

    #[test]
    fn hit_edges_are_half_open() {
        for width in [200.0, 873.0] {
            let mut controls = sample(width);
            for key in Control::ALL {
                let area = controls.area(key);
                controls.pressed = Some(key);
                let (x, y) = (area.x, area.y);
                let (right, bottom) = (x + area.w, y + area.h);
                let before = (key == Control::Return).then_some(Control::Unpin);
                let after = (key == Control::Unpin).then_some(Control::Return);
                for row in [y, bottom - 0.01] {
                    assert_eq!(controls.hit(x - 0.01, row), before);
                    assert_eq!(controls.hit(x, row), Some(key));
                    assert_eq!(controls.hit(right - 0.01, row), Some(key));
                    assert_eq!(controls.hit(right, row), after);
                }
                for col in [x, right - 0.01] {
                    assert_eq!(controls.hit(col, y - 0.01), None);
                    assert_eq!(controls.hit(col, bottom), None);
                }
            }
        }
    }

    #[test]
    fn control_snapshots() {
        unsafe {
            let _ = CoInitializeEx(None, COINIT_APARTMENTTHREADED);
        }
        let graphics = Graphics::new().unwrap();
        let folder = Path::new(env!("CARGO_MANIFEST_DIR")).join("target/snapshots");
        fs::create_dir_all(&folder).unwrap();
        for width in [200.0, 873.0] {
            for dpi in [96, 120, 144, 192] {
                for (name, solid, contrast) in [("glass", false, false), ("solid", true, false), ("contrast", false, true)] {
                    let controls = Controls { look: Look { solid, contrast }, ..sample(width) };
                    let path = folder.join(format!("controls-{width}-{dpi}-{name}.bmp"));
                    snapshot(&graphics, controls, dpi, &path);
                }
            }
        }
    }

    fn snapshot(graphics: &Graphics, mut controls: Controls, dpi: u32, path: &Path) {
        let scale = dpi as f32 / 96.0;
        let width = (controls.width * scale).ceil() as i32;
        let height = (controls.height * scale).ceil() as i32;
        let strip = (50.0 * scale).ceil() as usize * width as usize;
        let active = Control::ALL.into_iter().flat_map(|key| [(Some(key), None), (Some(key), Some(key))]);
        let states = std::iter::once((None, None)).chain(active);
        let mut pixels = Vec::with_capacity(strip * 4 * 2 * (1 + 2 * Control::ALL.len()));
        let circle = controls.area(Control::Resize).inset(6.0, 6.0);
        for (hovered, pressed) in states {
            controls.hovered = hovered;
            controls.pressed = pressed;
            let bitmap = graphics.render(width, height, dpi, |g| controls.draw(g)).unwrap();
            let data = unsafe { std::slice::from_raw_parts(bitmap.pixels, (width * height) as usize) };
            assert!(data[strip..].iter().all(|&pixel| pixel == 0));
            for x in [18.0, 56.0, controls.width - 35.0] {
                let index = (25.0 * scale) as usize * width as usize + (x * scale) as usize;
                let alpha = data[index] >> 24;
                assert!(alpha > 0);
                assert_eq!(alpha == 255, controls.look.solid || controls.look.contrast);
            }
            let mut ink = [false; 3];
            for (index, &pixel) in data[..strip].iter().enumerate() {
                if pixel == 0 {
                    continue;
                }
                let x = (index % width as usize) as f32 / scale;
                let y = (index / width as usize) as f32 / scale;
                let touches = |r: Rect| x + 1.0 / scale > r.x && x < r.x + r.w && y + 1.0 / scale > r.y && y < r.y + r.h;
                assert!(touches(CAPSULE) || touches(circle), "{controls:?} at {dpi} DPI, pixel ({x}, {y})");
                for (i, cx) in [29.0, 67.0, controls.width - 25.0].into_iter().enumerate() {
                    if (x - cx).abs() < 9.0 && (y - 25.0).abs() < 9.0 && pixel & 0xFF > 224 {
                        ink[i] = true;
                    }
                }
            }
            assert_eq!(ink, [true; 3], "{controls:?} at {dpi} DPI");
            for white in [true, false] {
                for &pixel in &data[..strip] {
                    let [b, g, r, a] = pixel.to_le_bytes();
                    let base = if white { 255 - a } else { 0 };
                    pixels.extend([b.saturating_add(base), g.saturating_add(base), r.saturating_add(base), 255]);
                }
            }
        }
        let bytes = pixels.len() as u32;
        let rows = bytes / 4 / width as u32;
        let mut file = b"BM".to_vec();
        for value in [54 + bytes, 0, 54, 40, width as u32, (-(rows as i32)) as u32, 1 | 32 << 16, 0, bytes, 0, 0, 0, 0] {
            file.extend_from_slice(&value.to_le_bytes());
        }
        file.extend_from_slice(&pixels);
        fs::write(path, file).unwrap();
    }
}
