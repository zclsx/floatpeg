use crate::shape::{self, Area};
use std::time::{Duration, Instant};

const PATIENCE: Duration = Duration::from_millis(1500);

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Sight {
    Shown { video: Area, window: Area },
    Elsewhere,
    Lost,
    Unsure,
}

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Scene {
    Page,
    Float(Option<Area>),
}

#[derive(Clone, Copy, PartialEq, Debug)]
pub struct Stage {
    sight: Sight,
    seen: Instant,
    in_front: bool,
    floats: bool,
}

impl Stage {
    pub fn new(video: Area, window: Area, now: Instant) -> Stage {
        Stage { sight: Sight::Shown { video, window }, seen: now, in_front: false, floats: true }
    }

    pub fn see(&mut self, sight: Sight, asked: Instant) {
        if sight == Sight::Unsure || asked < self.seen {
            return;
        }
        self.sight = sight;
        self.seen = asked;
        self.settle();
    }

    pub fn front(&mut self, in_front: bool, now: Instant) {
        if self.in_front && !in_front {
            self.sight = Sight::Unsure;
            self.seen = now;
        }
        self.in_front = in_front;
        self.settle();
    }

    pub fn scene(&self, now: Instant) -> Scene {
        let is_fresh = now.duration_since(self.seen) < PATIENCE;
        if self.floats { Scene::Float(self.crop().filter(|_| is_fresh)) } else { Scene::Page }
    }

    pub fn accepts_input(&self, now: Instant) -> bool {
        matches!(self.scene(now), Scene::Float(Some(_)))
    }

    pub fn crop(&self) -> Option<Area> {
        match self.sight {
            Sight::Shown { video, window } => shape::crop(video, window),
            _ => None,
        }
    }

    fn settle(&mut self) {
        if self.in_front {
            self.floats = false;
        } else if self.crop().is_some() {
            self.floats = true;
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const VIDEO: Area = Area::new(120, 200, 640, 360);
    const WINDOW: Area = Area::new(80, 60, 1000, 640);
    const SHOWN: Sight = Sight::Shown { video: VIDEO, window: WINDOW };

    #[derive(Clone, Copy, Debug)]
    enum Step {
        Ask,
        Answer,
        Fail,
        Front(bool),
        Turn(Sight),
        Wait,
    }

    #[derive(Clone, Copy)]
    struct World {
        stage: Stage,
        now: Instant,
        real: Sight,
        front: bool,
        asked: Option<(Sight, Instant)>,
        noticed: bool,
    }

    impl World {
        fn after(mut self, step: Step) -> Option<World> {
            self.now += Duration::from_millis(1);
            match step {
                Step::Ask => self.asked = Some((self.real, self.now)),
                Step::Answer => {
                    let (sight, at) = self.asked.take()?;
                    self.stage.see(sight, at);
                    self.noticed |= sight == self.real;
                }
                Step::Fail => {
                    let (_, at) = self.asked.take()?;
                    self.stage.see(Sight::Unsure, at);
                }
                Step::Front(front) => {
                    self.front = front;
                    self.stage.front(front, self.now);
                }
                Step::Turn(real) => {
                    self.real = real;
                    self.noticed = self.front;
                }
                Step::Wait => self.now += PATIENCE,
            }
            Some(self)
        }

        fn check(&self, path: &[Step]) {
            if self.front {
                assert_eq!(self.stage.scene(self.now), Scene::Page, "{path:?}");
                assert!(!self.stage.accepts_input(self.now), "{path:?}");
            }
            if let (Scene::Float(Some(crop)), true) = (self.stage.scene(self.now), self.noticed) {
                assert_eq!(self.real, SHOWN, "another page is shown {path:?}");
                assert_eq!(crop, Area::new(40, 140, 640, 360));
            }
            let mut later = self.now;
            later += PATIENCE;
            assert!(!matches!(self.stage.scene(later), Scene::Float(Some(_))), "an unchecked page is shown {path:?}");
            assert!(!self.stage.accepts_input(later), "input is sent while the browser does not answer {path:?}");
            let mut back = *self;
            for step in [Step::Turn(SHOWN), Step::Front(false), Step::Ask, Step::Answer] {
                back = back.after(step).unwrap();
            }
            assert!(matches!(back.stage.scene(back.now), Scene::Float(Some(_))) && back.stage.accepts_input(back.now), "the float never comes back {path:?}");
        }

        fn walk(self, depth: usize, path: &mut Vec<Step>) {
            self.check(path);
            if depth == 0 {
                return;
            }
            let turns = [SHOWN, Sight::Elsewhere, Sight::Lost].map(Step::Turn);
            for step in turns.into_iter().chain([Step::Ask, Step::Answer, Step::Fail, Step::Front(true), Step::Front(false), Step::Wait]) {
                if let Some(next) = self.after(step) {
                    path.push(step);
                    next.walk(depth - 1, path);
                    path.pop();
                }
            }
        }
    }

    #[test]
    fn every_short_history_stays_private_and_recovers() {
        let now = Instant::now();
        World { stage: Stage::new(VIDEO, WINDOW, now), now, real: SHOWN, front: false, asked: None, noticed: true }.walk(6, &mut Vec::new());
    }

    #[test]
    fn a_browser_left_on_another_page_stays_visible() {
        let now = Instant::now();
        let mut stage = Stage::new(VIDEO, WINDOW, now);
        stage.front(true, now);
        stage.see(Sight::Elsewhere, now);
        stage.front(false, now);
        assert_eq!(stage.scene(now), Scene::Page);
    }

    #[test]
    fn a_page_that_changes_while_floating_turns_the_float_dark() {
        let now = Instant::now();
        let mut stage = Stage::new(VIDEO, WINDOW, now);
        stage.see(Sight::Elsewhere, now);
        assert_eq!(stage.scene(now), Scene::Float(None));
    }
}
