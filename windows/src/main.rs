#![cfg_attr(not(test), windows_subsystem = "windows")]

mod app;
mod browser;
mod canvas;
mod config;
mod controls;
mod flight;
mod float;
mod guard;
mod hidden;
mod keyboard;
mod layer;
mod log;
mod panels;
mod picker;
mod pinned;
mod shape;
mod shortcut;
mod stage;
mod strings;
mod surface;
mod target;
mod tip;
#[cfg(test)]
mod tests;
mod tray;
mod view;

fn main() {
    match guard::asked() {
        Some(process) => guard::watch(process),
        None => app::run(),
    }
}

pub fn wide_to_string(buffer: &[u16]) -> String {
    let length = buffer.iter().position(|unit| *unit == 0).unwrap_or(buffer.len());
    String::from_utf16_lossy(&buffer[..length])
}
