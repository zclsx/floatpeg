use crate::shape::Area;
use crate::shortcut::{Shortcut, Slot};
use crate::strings::Language;
use windows::core::{w, BOOL, HSTRING, PCWSTR};
use windows::Win32::System::Registry::{
    RegDeleteKeyValueW, RegGetValueW, RegSetKeyValueW, HKEY_CURRENT_USER, REG_DWORD, REG_SZ, RRF_RT_REG_DWORD, RRF_RT_REG_SZ,
};
use windows::Win32::UI::WindowsAndMessaging::{SystemParametersInfoW, SPI_GETCLIENTAREAANIMATION};

const ROOT: PCWSTR = w!("Software\\FloatPeg");
const RUN: PCWSTR = w!("Software\\Microsoft\\Windows\\CurrentVersion\\Run");
const PERSONALIZE: PCWSTR = w!("Software\\Microsoft\\Windows\\CurrentVersion\\Themes\\Personalize");
const DWM: PCWSTR = w!("Software\\Microsoft\\Windows\\DWM");

pub fn shortcut(slot: Slot) -> Shortcut {
    number(ROOT, slot.setting()).and_then(Shortcut::unpack).unwrap_or_else(|| slot.standard())
}

pub fn set_shortcuts(shortcuts: [Shortcut; 3]) {
    for (slot, shortcut) in Slot::ALL.into_iter().zip(shortcuts) {
        set_number(slot.setting(), shortcut.pack());
    }
}

pub fn language() -> Option<Language> {
    text(ROOT, w!("Language")).and_then(|code| Language::from_code(&code))
}

pub fn set_language(language: Option<Language>) {
    match language {
        Some(language) => {
            set_text(ROOT, w!("Language"), language.code());
        }
        None => unsafe {
            let _ = RegDeleteKeyValueW(HKEY_CURRENT_USER, ROOT, w!("Language"));
        },
    }
}

pub fn float_area() -> Option<Area> {
    let [x, y, w, h] = numbers(&text(ROOT, w!("FloatArea"))?)?;
    (w > 0 && h > 0).then(|| Area::new(x as i32, y as i32, w as i32, h as i32))
}

pub fn set_float_area(area: Area) {
    set_text(ROOT, w!("FloatArea"), &format!("{} {} {} {}", area.x, area.y, area.w, area.h));
}

pub fn hidden() -> Option<(isize, u32, bool, u32)> {
    let [window, process, was_topmost, added] = numbers(&text(ROOT, w!("HiddenWindow"))?)?;
    Some((window as isize, process as u32, was_topmost != 0, added as u32))
}

pub fn remember_hidden((window, process, was_topmost, added): (isize, u32, bool, u32)) -> bool {
    set_text(ROOT, w!("HiddenWindow"), &format!("{window} {process} {} {added}", was_topmost as u8))
}

pub fn forget_hidden() {
    unsafe {
        let _ = RegDeleteKeyValueW(HKEY_CURRENT_USER, ROOT, w!("HiddenWindow"));
    }
}

fn numbers<const COUNT: usize>(text: &str) -> Option<[i64; COUNT]> {
    let values: Vec<i64> = text.split(' ').map(|part| part.parse().ok()).collect::<Option<_>>()?;
    values.try_into().ok()
}

pub fn uses_transparency() -> bool {
    number(PERSONALIZE, w!("EnableTransparency")) != Some(0)
}

pub fn uses_animation() -> bool {
    let mut on = BOOL(1);
    unsafe {
        let _ = SystemParametersInfoW(SPI_GETCLIENTAREAANIMATION, 0, Some((&raw mut on).cast()), Default::default());
    }
    on.as_bool()
}

pub fn take_first_run() -> bool {
    let first = number(ROOT, w!("Welcomed")).is_none();
    set_number(w!("Welcomed"), 1);
    first
}

pub fn opens_at_login() -> bool {
    text(RUN, w!("FloatPeg")).is_some_and(|command| command == launch_command())
}

pub fn set_opens_at_login(enabled: bool) {
    if enabled {
        set_text(RUN, w!("FloatPeg"), &launch_command());
    } else {
        unsafe {
            let _ = RegDeleteKeyValueW(HKEY_CURRENT_USER, RUN, w!("FloatPeg"));
        }
    }
}

pub fn apps_use_dark() -> bool {
    number(PERSONALIZE, w!("AppsUseLightTheme")) == Some(0)
}

pub fn taskbar_is_dark() -> bool {
    number(PERSONALIZE, w!("SystemUsesLightTheme")).unwrap_or(0) == 0
}

pub fn accent() -> u32 {
    let value = number(DWM, w!("AccentColor")).unwrap_or(0xFFD47800);
    (value & 0xFF) << 16 | value & 0xFF00 | value >> 16 & 0xFF
}

fn launch_command() -> String {
    let path = std::env::current_exe().unwrap_or_default();
    format!("\"{}\"", path.display())
}

fn number(key: PCWSTR, name: PCWSTR) -> Option<u32> {
    let mut value = 0u32;
    let mut size = 4u32;
    unsafe {
        RegGetValueW(HKEY_CURRENT_USER, key, name, RRF_RT_REG_DWORD, None, Some((&raw mut value).cast()), Some(&mut size))
            .is_ok()
            .then_some(value)
    }
}

fn set_number(name: PCWSTR, value: u32) {
    unsafe {
        let _ = RegSetKeyValueW(HKEY_CURRENT_USER, ROOT, name, REG_DWORD.0, Some((&raw const value).cast()), 4);
    }
}

fn text(key: PCWSTR, name: PCWSTR) -> Option<String> {
    let mut buffer = [0u16; 1024];
    let mut size = size_of_val(&buffer) as u32;
    unsafe {
        RegGetValueW(HKEY_CURRENT_USER, key, name, RRF_RT_REG_SZ, None, Some(buffer.as_mut_ptr().cast()), Some(&mut size))
            .is_ok()
            .then(|| crate::wide_to_string(&buffer))
    }
}

fn set_text(key: PCWSTR, name: PCWSTR, value: &str) -> bool {
    let value = HSTRING::from(value);
    let size = (value.len() as u32 + 1) * 2;
    unsafe { RegSetKeyValueW(HKEY_CURRENT_USER, key, name, REG_SZ.0, Some(value.as_ptr().cast()), size) }.is_ok()
}
