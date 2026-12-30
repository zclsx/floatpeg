use crate::hidden::Hidden;
use std::process::Command;
use std::thread::sleep;
use std::time::Duration;
use windows::core::w;
use windows::Win32::System::Threading::{OpenProcess, WaitForSingleObject, INFINITE, PROCESS_SYNCHRONIZE};
use windows::Win32::UI::WindowsAndMessaging::FindWindowW;

const FLAG: &str = "--guard";

pub fn start() -> bool {
    let Ok(path) = std::env::current_exe() else { return false };
    Command::new(path).args([FLAG, &std::process::id().to_string()]).spawn().is_ok()
}

pub fn asked() -> Option<u32> {
    let mut arguments = std::env::args().skip(1);
    arguments.next().filter(|flag| flag == FLAG)?;
    arguments.next()?.parse().ok()
}

pub fn watch(process: u32) {
    unsafe {
        if let Ok(app) = OpenProcess(PROCESS_SYNCHRONIZE, false, process) {
            WaitForSingleObject(app, INFINITE);
        }
    }
    while unsafe { FindWindowW(w!("FloatPeg.Main"), None) }.is_err() {
        if Hidden::left_behind().is_none_or(|hidden| hidden.restore()) {
            return;
        }
        sleep(Duration::from_millis(500));
    }
}
