use crate::canvas::{Bitmap, Color, Rect};
use crate::panels::{self, MenuState, SettingsState};
use crate::shortcut::Shortcut;
use crate::strings::{self, Language};
use crate::surface::graphics;
use crate::target::{is_topmost, Pin, Target};
use crate::view::{glyph, Icon, Theme, View};
use crate::{shortcut::Slot, tray};
use std::{fs, path::Path};
use windows::core::w;
use windows::Win32::Foundation::{HWND, RECT};
use windows::Win32::System::Com::{CoInitializeEx, COINIT_APARTMENTTHREADED};
use windows::Win32::UI::WindowsAndMessaging::*;

fn sample_window() -> HWND {
    unsafe {
        CreateWindowExW(WINDOW_EX_STYLE(0), w!("STATIC"), w!("Sample"), WS_OVERLAPPEDWINDOW | WS_VISIBLE, 40, 40, 400, 300, None, None, None, None)
            .unwrap()
    }
}

#[test]
fn every_language_has_the_same_keys() {
    let mut expected: Vec<String> = strings::table(Language::En).into_keys().collect();
    expected.sort();
    assert!(expected.len() > 40);
    for language in Language::ALL {
        let mut keys: Vec<String> = strings::table(language).into_keys().collect();
        keys.sort();
        assert_eq!(keys, expected, "{language:?}");
    }
    assert_eq!(strings::table(Language::ZhHant)["settings.login"], "開機時自動啟動");
}

#[test]
fn system_language_is_detected() {
    assert_eq!(Language::from_system(0x0404), Language::ZhHant);
    assert_eq!(Language::from_system(0x0C04), Language::ZhHant);
    assert_eq!(Language::from_system(0x0804), Language::ZhHans);
    assert_eq!(Language::from_system(0x0409), Language::En);
    assert_eq!(Language::from_system(0x0411), Language::En);
}

#[test]
fn shortcuts_are_validated() {
    assert_eq!(Shortcut::PIN.label(), "Ctrl+Alt+T");
    assert_eq!(Shortcut::unpack(Shortcut::PICK.pack()), Some(Shortcut::PICK));
    assert_eq!(Shortcut::new(0x4, b'A' as u32), None);
    assert_eq!(Shortcut::new(0x2, 0x11), None);
    assert_eq!(Shortcut::new(0x2, 0x74).unwrap().label(), "Ctrl+F5");
}

#[test]
fn panels_stay_on_screen() {
    let work = RECT { left: 0, top: 0, right: 1920, bottom: 1040 };
    let tray = RECT { left: 1880, top: 1045, right: 1904, bottom: 1075 };
    assert_eq!(panels::beside(tray, (340, 400), work, 8), RECT { left: 1572, top: 632, right: 1912, bottom: 1032 });
    let button = RECT { left: 100, top: 100, right: 270, bottom: 130 };
    assert_eq!(panels::beside(button, (170, 140), work, 4), RECT { left: 100, top: 134, right: 270, bottom: 274 });
}

#[test]
fn tray_icon_matches_the_scale() {
    let file = include_bytes!("../assets/tray-idle-black.ico");
    let side = |wanted| u32::from_be_bytes(tray::best_entry(file, wanted)[16..20].try_into().unwrap());
    assert_eq!([side(16), side(24), side(28), side(200)], [16, 24, 32, 48]);
}

#[test]
fn pin_and_release_restore_the_window() {
    let window = sample_window();
    let pin = Pin::new(Target::describe(window), 0x0078D4).unwrap();
    assert!(is_topmost(window));
    unsafe { SetWindowPos(window, Some(HWND_NOTOPMOST), 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE).unwrap() };
    assert!(!is_topmost(window));
    pin.hold();
    assert!(is_topmost(window));
    pin.release();
    assert!(!is_topmost(window));

    unsafe { SetWindowPos(window, Some(HWND_TOPMOST), 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE).unwrap() };
    Pin::new(Target::describe(window), 0x0078D4).unwrap().release();
    assert!(is_topmost(window));
    let pin = Pin::new(Target::describe(window), 0x0078D4).unwrap();
    unsafe { DestroyWindow(window).unwrap() };
    assert!(!pin.is_alive());
}

#[test]
fn panels_render() {
    unsafe {
        let _ = CoInitializeEx(None, COINIT_APARTMENTTHREADED);
    }
    let graphics = graphics().unwrap();
    let folder = Path::new(env!("CARGO_MANIFEST_DIR")).join("target/snapshots");
    fs::create_dir_all(&folder).unwrap();
    let samples: Vec<(Target, Icon)> = ["Terminal", "Visual Studio Code", "A window with a very long title that does not fit", "Notes", "Browser", "Mail", "Music"]
        .iter()
        .enumerate()
        .map(|(index, title)| {
            let target = Target { window: HWND((index + 1) as *mut _), title: title.to_string(), app: "Sample".into(), bounds: RECT::default() };
            (target, Icon::Glyph(glyph::WINDOW))
        })
        .collect();
    for language in Language::ALL {
        strings::use_language(Some(language));
        for dark in [true, false] {
            let theme = Theme { dark, glass: false, accent: 0x0078D4 };
            let menu = |pinned: bool, expanded: bool| {
                panels::menu(&MenuState { pinned: pinned.then(|| &samples[0].0), windows: &samples, message: None, concealed: false, expanded, offset: 0 })
            };
            let recording = SettingsState { recording: Some(Slot::Pin), warning: Some(strings::tr("settings.duplicate")) };
            for (name, mut view) in [
                ("menu", menu(true, false)),
                ("menu-all", menu(false, true)),
                ("settings", panels::settings(&SettingsState { recording: None, warning: None }, &graphics)),
                ("settings-recording", panels::settings(&recording, &graphics)),
                ("languages", panels::languages(170.0)),
            ] {
                view.step(true);
                let shade = if dark { "dark" } else { "light" };
                snapshot(&view, theme, &folder.join(format!("{name}-{}-{shade}.bmp", language.code())));
            }
        }
    }
}

fn snapshot(view: &View, theme: Theme, path: &Path) {
    let graphics = graphics().unwrap();
    let size = ((view.width * 1.5) as i32, (view.height * 1.5) as i32);
    let bitmap: Bitmap = graphics
        .render(size.0, size.1, 144, |graphics| {
            graphics.fill(Rect::new(0.0, 0.0, view.width, view.height), 0.0, Color(0x808080, 1.0));
            view.draw(graphics, theme);
        })
        .unwrap();
    let bytes = size.0 as usize * size.1 as usize * 4;
    let pixels = unsafe { std::slice::from_raw_parts(bitmap.pixels.cast::<u8>(), bytes) };
    let mut file = b"BM".to_vec();
    for value in [54 + bytes as u32, 0, 54, 40, size.0 as u32, (-size.1) as u32, 1 | 32 << 16, 0, bytes as u32, 0, 0, 0, 0] {
        file.extend_from_slice(&value.to_le_bytes());
    }
    file.extend_from_slice(pixels);
    fs::write(path, file).unwrap();
}
