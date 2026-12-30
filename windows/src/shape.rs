#[derive(Clone, Copy, PartialEq, Eq, Debug, Default)]
pub struct Area {
    pub x: i32,
    pub y: i32,
    pub w: i32,
    pub h: i32,
}

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Part {
    Picture,
    Player,
}

pub const SMALLEST_WIDTH: i32 = 200;
const SMALLEST_VIDEO: (i32, i32) = (240, 135);
const PLAYER_SHARE: f32 = 0.16;

impl Area {
    pub const fn new(x: i32, y: i32, w: i32, h: i32) -> Area {
        Area { x, y, w, h }
    }

    pub fn contains(self, x: i32, y: i32) -> bool {
        x >= self.x && y >= self.y && x < self.x + self.w && y < self.y + self.h
    }

    pub fn encloses(self, other: Area, slack: i32) -> bool {
        other.x >= self.x - slack
            && other.y >= self.y - slack
            && other.x + other.w <= self.x + self.w + slack
            && other.y + other.h <= self.y + self.h + slack
    }

    pub fn size(self) -> i64 {
        self.w as i64 * self.h as i64
    }

    fn shared(self, other: Area) -> (i32, i32) {
        let side = |a: i32, b: i32, c: i32, d: i32| (a + b).min(c + d) - a.max(c);
        (side(self.x, self.w, other.x, other.w), side(self.y, self.h, other.y, other.h))
    }
}

pub fn is_video(area: Area) -> bool {
    area.w >= SMALLEST_VIDEO.0 && area.h >= SMALLEST_VIDEO.1
}

pub fn is_player(outer: Area, video: Area) -> bool {
    let near = |a: i32, b: i32| (a - b).abs() < 4;
    near(outer.x * 2 + outer.w, video.x * 2 + video.w)
        && near(outer.y * 2 + outer.h, video.y * 2 + video.h)
        && (near(outer.w, video.w) || near(outer.h, video.h))
        && outer.size() <= video.size() * 2
}

pub fn crop(video: Area, window: Area) -> Option<Area> {
    window.encloses(video, 1).then(|| Area::new(video.x - window.x, video.y - window.y, video.w, video.h))
}

pub fn part(y: i32, height: i32) -> Part {
    if y as f32 >= height as f32 * (1.0 - PLAYER_SHARE) { Part::Player } else { Part::Picture }
}

pub fn point_in(crop: Area, float: (i32, i32), x: i32, y: i32) -> (i32, i32) {
    let along = |value: i32, size: i32, length: i32| {
        let value = value.clamp(0, (size - 1).max(0)) as i64;
        ((value * 2 + 1) * length as i64 / (size.max(1) as i64 * 2)) as i32
    };
    (crop.x + along(x, float.0, crop.w), crop.y + along(y, float.1, crop.h))
}

pub fn height_for(width: i32, crop: Area) -> i32 {
    (width as f64 * crop.h as f64 / crop.w.max(1) as f64).round() as i32
}

pub fn resized(float: Area, by: (i32, i32), crop: Area, smallest: i32, largest: i32) -> Area {
    let across = (by.1 as f64 * crop.w as f64 / crop.h.max(1) as f64).round() as i32;
    let grow = if by.0.abs() >= across.abs() { by.0 } else { across };
    let width = (float.w + grow).clamp(smallest, largest.max(smallest));
    Area { w: width, h: height_for(width, crop), ..float }
}

pub fn widest(crop: Area, screen: Area) -> i32 {
    let tallest = (screen.h as f64 * crop.w as f64 / crop.h.max(1) as f64).floor() as i32;
    screen.w.min(tallest)
}

pub fn restored(saved: Area, crop: Area, screens: &[Area]) -> Option<Area> {
    let screen = screens
        .iter()
        .filter(|screen| {
            let (across, down) = screen.shared(saved);
            across >= 60 && down >= 60
        })
        .max_by_key(|screen| {
            let (across, down) = screen.shared(saved);
            across as i64 * down as i64
        })?;
    let width = saved.w.min(widest(crop, *screen)).max(1);
    let height = height_for(width, crop).min(screen.h);
    let place = |value: i32, start: i32, length: i32, size: i32| value.clamp(start, (start + length - size).max(start));
    Some(Area::new(place(saved.x, screen.x, screen.w, width), place(saved.y, screen.y, screen.h, height), width, height))
}

#[cfg(test)]
mod tests {
    use super::*;

    struct Dice(u64);

    impl Dice {
        fn number(&mut self, low: i32, high: i32) -> i32 {
            self.0 = self.0.wrapping_add(0x9E37_79B9_7F4A_7C15);
            let mut value = self.0;
            value = (value ^ value >> 30).wrapping_mul(0xBF58_476D_1CE4_E5B9);
            value = (value ^ value >> 27).wrapping_mul(0x94D0_49BB_1331_11EB);
            low + ((value ^ value >> 31) % (high - low + 1) as u64) as i32
        }

        fn crop(&mut self) -> Area {
            Area::new(self.number(0, 900), self.number(0, 900), self.number(240, 3000), self.number(135, 1800))
        }
    }

    #[test]
    fn a_click_lands_on_the_same_spot_of_the_video() {
        let mut dice = Dice(1);
        for _ in 0..20_000 {
            let crop = dice.crop();
            let width = dice.number(200, 2000);
            let size = (width, height_for(width, crop));
            let (x, y) = (dice.number(0, size.0 - 1), dice.number(0, size.1 - 1));
            let (left, top) = point_in(crop, size, x, y);
            assert!(crop.contains(left, top), "{crop:?} {size:?} {x},{y} -> {left},{top}");
            let back = ((left - crop.x) as f64 + 0.5) * size.0 as f64 / crop.w as f64;
            let error = 1.0 + size.0 as f64 / crop.w as f64;
            assert!((back - x as f64 - 0.5).abs() <= error, "{crop:?} {size:?} {x} -> {back}");
            let far = point_in(crop, size, size.0 + 500, -500);
            assert!(crop.contains(far.0, far.1));
        }
    }

    #[test]
    fn resizing_keeps_the_shape_the_corner_and_the_limits() {
        let mut dice = Dice(2);
        for _ in 0..20_000 {
            let crop = dice.crop();
            let width = dice.number(200, 1500);
            let float = Area::new(dice.number(-500, 500), dice.number(-500, 500), width, height_for(width, crop));
            let next = resized(float, (dice.number(-2000, 2000), dice.number(-2000, 2000)), crop, 200, 1900);
            assert_eq!((next.x, next.y), (float.x, float.y));
            assert!((200..=1900).contains(&next.w));
            assert_eq!(next.h, height_for(next.w, crop));
        }
    }

    #[test]
    fn a_remembered_float_comes_back_whole_and_on_screen() {
        let mut dice = Dice(3);
        let screens = [Area::new(0, 0, 1920, 1040), Area::new(-1280, 200, 1280, 984)];
        for _ in 0..20_000 {
            let crop = dice.crop();
            let saved = Area::new(dice.number(-3000, 3000), dice.number(-2000, 2000), dice.number(200, 3000), dice.number(100, 2000));
            match restored(saved, crop, &screens) {
                Some(place) => assert!(screens.iter().any(|screen| screen.encloses(place, 0)), "{saved:?} {crop:?} {place:?}"),
                None => assert!(screens.iter().all(|screen| {
                    let (across, down) = screen.shared(saved);
                    across < 60 || down < 60
                })),
            }
        }
    }

    #[test]
    fn the_whole_player_is_used_but_not_the_page_around_it() {
        let video = Area::new(100, 100, 640, 360);
        assert!(is_player(Area::new(50, 100, 740, 360), video));
        assert!(is_player(Area::new(100, 60, 640, 440), video));
        assert!(!is_player(Area::new(100, 100, 640, 800), video));
        assert!(!is_player(Area::new(0, 0, 840, 560), video));
        assert!(!is_player(Area::new(100, 100, 900, 360), video));
    }

    #[test]
    fn only_the_bottom_strip_belongs_to_the_player() {
        assert_eq!(part(0, 100), Part::Picture);
        assert_eq!(part(83, 100), Part::Picture);
        assert_eq!(part(84, 100), Part::Player);
    }

    #[test]
    fn a_video_outside_its_window_is_not_shown() {
        let window = Area::new(80, 60, 1000, 640);
        assert_eq!(crop(Area::new(120, 200, 640, 360), window), Some(Area::new(40, 140, 640, 360)));
        assert_eq!(crop(Area::new(120, 500, 640, 360), window), None);
    }
}
