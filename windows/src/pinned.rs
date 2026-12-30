use crate::app::VideoPin;
use crate::target::{Pin, Target};

#[derive(Default)]
pub enum Pinned {
    #[default]
    Nothing,
    Awaiting(Target),
    Window(Pin),
    Video(VideoPin),
}

impl Pinned {
    pub fn target(&self) -> Option<&Target> {
        match self {
            Pinned::Window(pin) => Some(&pin.target),
            Pinned::Video(pin) => Some(&pin.target),
            Pinned::Nothing | Pinned::Awaiting(_) => None,
        }
    }

    pub fn video(&mut self) -> Option<&mut VideoPin> {
        match self {
            Pinned::Video(pin) => Some(pin),
            _ => None,
        }
    }
}
