use std::io::Write;
use std::{env, fs, path::PathBuf};
use windows::Win32::System::SystemInformation::GetLocalTime;

pub fn write(text: &str) {
    let Some(folder) = env::var_os("LOCALAPPDATA").map(|path| PathBuf::from(path).join("FloatPeg")) else { return };
    let path = folder.join("FloatPeg.log");
    let _ = fs::create_dir_all(&folder);
    if fs::metadata(&path).is_ok_and(|info| info.len() > 1_000_000) {
        let _ = fs::rename(&path, folder.join("FloatPeg.old.log"));
    }
    let now = unsafe { GetLocalTime() };
    if let Ok(mut file) = fs::OpenOptions::new().create(true).append(true).open(path) {
        let _ = writeln!(
            file,
            "{:04}-{:02}-{:02} {:02}:{:02}:{:02}.{:03} {text}",
            now.wYear, now.wMonth, now.wDay, now.wHour, now.wMinute, now.wSecond, now.wMilliseconds
        );
    }
}
