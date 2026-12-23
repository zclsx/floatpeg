#![cfg_attr(not(test), windows_subsystem = "windows")]

mod app;
mod canvas;
mod config;
mod log;
mod panels;
mod picker;
mod shortcut;
mod strings;
mod surface;
mod target;
#[cfg(test)]
mod tests;
mod tray;
mod view;

fn main() {
    app::run();
}

pub fn wide_to_string(buffer: &[u16]) -> String {
    let length = buffer.iter().position(|unit| *unit == 0).unwrap_or(buffer.len());
    String::from_utf16_lossy(&buffer[..length])
}
