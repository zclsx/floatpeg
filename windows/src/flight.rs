use crate::shape::Area;
use std::time::{Duration, Instant};

const DURATION: Duration = Duration::from_millis(280);

#[derive(Clone, Copy, PartialEq, Debug)]
pub struct Flight {
    from: Area,
    pub to: Area,
    began: Instant,
}

#[derive(Clone, Copy, PartialEq, Debug)]
pub struct Step {
    pub area: Area,
    pub page: u8,
    pub landed: bool,
}

impl Flight {
    pub fn new(from: Area, to: Area, began: Instant) -> Flight {
        Flight { from, to, began }
    }

    pub fn at(&self, now: Instant) -> Step {
        let passed = (now.saturating_duration_since(self.began).as_secs_f64() / DURATION.as_secs_f64()).min(1.0);
        let eased = 1.0 - (1.0 - passed).powi(3);
        let between = |from: i32, to: i32| (from as f64 + (to - from) as f64 * eased).round() as i32;
        let (from, to) = (self.from, self.to);
        Step {
            area: Area::new(between(from.x, to.x), between(from.y, to.y), between(from.w, to.w), between(from.h, to.h)),
            page: between(255, 1) as u8,
            landed: passed >= 1.0,
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_flight_leaves_the_video_and_lands_on_the_float() {
        let (from, to, began) = (Area::new(68, 167, 640, 360), Area::new(520, 426, 480, 270), Instant::now());
        let flight = Flight::new(from, to, began);
        let step = |milliseconds| flight.at(began + Duration::from_millis(milliseconds));
        assert_eq!(step(0), Step { area: from, page: 255, landed: false });
        assert_eq!(step(280), Step { area: to, page: 1, landed: true });
        assert_eq!(step(9000), step(280));
        for time in 0..280 {
            let (earlier, later) = (step(time), step(time + 1));
            assert!(later.page <= earlier.page && later.area.x >= earlier.area.x && later.area.w <= earlier.area.w);
            assert!(!earlier.landed);
        }
    }
}
