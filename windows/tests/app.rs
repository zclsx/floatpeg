#![cfg(windows)]
use std::io::{stderr, Write};
use std::process::{exit, Child, Command};
use std::thread::sleep;
use std::time::{Duration, Instant};
use windows::core::{w, PCWSTR};
use windows::Win32::Foundation::{HWND, LPARAM, WPARAM};
use windows::Win32::UI::Input::KeyboardAndMouse::*;
use windows::Win32::UI::WindowsAndMessaging::*;

const TRAY: u32 = WM_APP + 2;
const REOPEN: u32 = WM_APP + 3;
const SELECT: isize = WM_USER as isize;

struct App(Child);

impl Drop for App {
    fn drop(&mut self) {
        let _ = self.0.kill();
    }
}

fn pump() {
    let mut message = MSG::default();
    unsafe {
        while PeekMessageW(&mut message, None, 0, 0, PM_REMOVE).as_bool() {
            let _ = TranslateMessage(&message);
            DispatchMessageW(&message);
        }
    }
    sleep(Duration::from_millis(10));
}

fn wait(what: &str, ready: impl Fn() -> bool) {
    let started = Instant::now();
    let _ = writeln!(stderr(), "checking: {what}");
    while !ready() {
        assert!(started.elapsed() < Duration::from_secs(10), "{what}");
        pump();
    }
}

fn settle() {
    let started = Instant::now();
    while started.elapsed() < Duration::from_millis(400) {
        pump();
    }
}

fn find(class: PCWSTR) -> Option<HWND> {
    unsafe { FindWindowW(class, None) }.ok()
}

fn send(window: HWND, message: u32, wparam: usize, lparam: isize) {
    unsafe { PostMessageW(Some(window), message, WPARAM(wparam), LPARAM(lparam)) }.unwrap();
}

fn press(keys: &[VIRTUAL_KEY]) {
    let input = |key: &VIRTUAL_KEY, flags| INPUT {
        r#type: INPUT_KEYBOARD,
        Anonymous: INPUT_0 { ki: KEYBDINPUT { wVk: *key, dwFlags: flags, ..Default::default() } },
    };
    let down = keys.iter().map(|key| input(key, KEYBD_EVENT_FLAGS(0)));
    let up = keys.iter().rev().map(|key| input(key, KEYEVENTF_KEYUP));
    let inputs: Vec<INPUT> = down.chain(up).collect();
    assert_eq!(unsafe { SendInput(&inputs, size_of::<INPUT>() as i32) } as usize, inputs.len());
}

fn is_topmost(window: HWND) -> bool {
    unsafe { GetWindowLongPtrW(window, GWL_EXSTYLE) as u32 & WS_EX_TOPMOST.0 != 0 }
}

#[test]
fn the_running_app_pins_opens_its_panels_and_quits() {
    std::thread::spawn(|| {
        sleep(Duration::from_secs(60));
        let _ = writeln!(stderr(), "timed out");
        exit(1);
    });
    let mut app = App(Command::new(env!("CARGO_BIN_EXE_FloatPeg")).spawn().unwrap());
    wait("the app did not start", || find(w!("FloatPeg.Main")).is_some());
    let main = find(w!("FloatPeg.Main")).unwrap();
    let style = WS_POPUP | WS_VISIBLE;
    let sample = unsafe { CreateWindowExW(WINDOW_EX_STYLE(0), w!("STATIC"), w!("Sample"), style, 80, 80, 500, 400, None, None, None, None) }.unwrap();
    press(&[VK_F24]);
    let _ = unsafe { SetForegroundWindow(sample) };
    wait("the sample is not in front", || unsafe { GetForegroundWindow() } == sample);
    settle();

    let shortcut = [VK_CONTROL, VK_MENU, VK_T];
    press(&shortcut);
    wait("the shortcut did not pin", || is_topmost(sample));
    settle();
    unsafe { SetWindowPos(sample, Some(HWND_NOTOPMOST), 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE) }.unwrap();
    wait("the pin was not kept", || is_topmost(sample));
    press(&shortcut);
    wait("the shortcut did not unpin", || !is_topmost(sample));
    settle();
    assert!(!is_topmost(sample));

    press(&shortcut);
    wait("the shortcut did not pin again", || is_topmost(sample));
    let hide = [VK_CONTROL, VK_MENU, VK_H];
    press(&hide);
    wait("the pinned window did not hide", || unsafe { IsIconic(sample) }.as_bool());
    settle();
    press(&hide);
    wait("the pinned window did not come back", || !unsafe { IsIconic(sample) }.as_bool());
    settle();
    assert!(is_topmost(sample));
    press(&[VK_F24]);
    let _ = unsafe { SetForegroundWindow(sample) };
    wait("the sample is not in front again", || unsafe { GetForegroundWindow() } == sample);
    press(&shortcut);
    wait("the shortcut did not unpin again", || !is_topmost(sample));

    send(main, TRAY, 0, SELECT);
    wait("the menu did not open", || find(w!("FloatPeg.Surface")).is_some());
    settle();
    send(find(w!("FloatPeg.Surface")).unwrap(), WM_KEYDOWN, VK_ESCAPE.0 as usize, 0);
    wait("the menu did not close", || find(w!("FloatPeg.Surface")).is_none());

    send(main, REOPEN, 0, 0);
    wait("settings did not open", || find(w!("FloatPeg.Surface")).is_some());
    settle();
    send(find(w!("FloatPeg.Surface")).unwrap(), WM_CLOSE, 0, 0);
    wait("settings did not close", || find(w!("FloatPeg.Surface")).is_none());

    press(&[VK_CONTROL, VK_MENU, VK_P]);
    wait("picking did not start", || find(w!("FloatPeg.Shield")).is_some());
    settle();
    send(find(w!("FloatPeg.Shield")).unwrap(), WM_KEYDOWN, VK_ESCAPE.0 as usize, 0);
    wait("picking did not stop", || find(w!("FloatPeg.Shield")).is_none());

    assert!(app.0.try_wait().unwrap().is_none(), "the app crashed");
    send(main, WM_ENDSESSION, 1, 0);
    wait("the app did not quit", || find(w!("FloatPeg.Main")).is_none());
    let status = app.0.wait().unwrap();
    assert!(status.success(), "{status}");
}
