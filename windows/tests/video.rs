#![cfg(windows)]
use std::collections::HashSet;
use std::hash::{DefaultHasher, Hash, Hasher};
use std::io::{stderr, Read, Write};
use std::net::TcpListener;
use std::path::{Path, PathBuf};
use std::process::{exit, Child, Command};
use std::sync::{Arc, Mutex};
use std::thread::{self, sleep};
use std::time::{Duration, Instant};
use windows::core::{w, PCWSTR};
use windows::Win32::Foundation::{HWND, LPARAM, RECT, WPARAM};
use windows::Win32::Graphics::Gdi::*;
use windows::Win32::UI::HiDpi::{SetProcessDpiAwarenessContext, DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2};
use windows::Win32::UI::Input::KeyboardAndMouse::*;
use windows::Win32::UI::WindowsAndMessaging::*;

const PAGE: &str = include_str!("support/video.html");

#[derive(Clone, Copy, Default, Debug)]
struct Beat {
    ready: i32,
    frames: i32,
    clicks: i32,
    keys: i32,
    video: (i32, i32, i32, i32),
    moves: i32,
    leaves: i32,
    releases: i32,
}

impl Beat {
    fn parse(text: &str) -> Option<Beat> {
        let v: Vec<i32> = text.split(',').map(|part| part.parse().ok()).collect::<Option<_>>()?;
        (v.len() == 14).then(|| Beat { ready: v[0], frames: v[1], clicks: v[3], keys: v[4], video: (v[7], v[8], v[9], v[10]), moves: v[11], leaves: v[12], releases: v[13] })
    }
}

struct Process(Child);

impl Drop for Process {
    fn drop(&mut self) {
        let _ = Command::new("taskkill").args(["/T", "/F", "/PID", &self.0.id().to_string()]).output();
        let _ = self.0.wait();
    }
}

fn say(text: &str) {
    let _ = writeln!(stderr(), "{text}");
}

fn wait(what: &str, ready: impl Fn() -> bool) {
    let started = Instant::now();
    while !ready() {
        if started.elapsed() > Duration::from_secs(20) {
            save("failed");
            let front = unsafe { GetForegroundWindow() };
            let mut name = [0u16; 128];
            let size = unsafe { GetClassNameW(front, &mut name) } as usize;
            say(&format!("front={front:?} {}", String::from_utf16_lossy(&name[..size])));
            panic!("{what}");
        }
        pump(20);
    }
    say(&format!("{what}: {} ms", started.elapsed().as_millis()));
}

fn pump(milliseconds: u64) {
    let started = Instant::now();
    let mut message = MSG::default();
    loop {
        unsafe {
            while PeekMessageW(&mut message, None, 0, 0, PM_REMOVE).as_bool() {
                let _ = TranslateMessage(&message);
                DispatchMessageW(&message);
            }
        }
        if started.elapsed() >= Duration::from_millis(milliseconds) {
            return;
        }
        sleep(Duration::from_millis(5));
    }
}

fn serve() -> (u16, Arc<Mutex<Beat>>) {
    let listener = TcpListener::bind("127.0.0.1:0").unwrap();
    let port = listener.local_addr().unwrap().port();
    let last = Arc::new(Mutex::new(Beat::default()));
    let shared = last.clone();
    thread::spawn(move || {
        for mut stream in listener.incoming().flatten() {
            let shared = shared.clone();
            thread::spawn(move || {
                let mut buffer = [0u8; 4096];
                let size = stream.read(&mut buffer).unwrap_or(0);
                let request = String::from_utf8_lossy(&buffer[..size]);
                let path = request.split_whitespace().nth(1).unwrap_or("/");
                let body = if let Some(values) = path.strip_prefix("/beat?") {
                    if let Some(beat) = Beat::parse(values) {
                        *shared.lock().unwrap() = beat;
                    }
                    ""
                } else if path == "/other" {
                    "<title>Other page</title><body style='background:#d02020'><h1>Other</h1>"
                } else {
                    PAGE
                };
                let head = format!("HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: {}\r\nConnection: close\r\n\r\n", body.len());
                let _ = stream.write_all(head.as_bytes()).and_then(|_| stream.write_all(body.as_bytes()));
            });
        }
    });
    (port, last)
}

fn find(class: PCWSTR) -> Option<HWND> {
    unsafe { FindWindowW(class, None) }.ok()
}

fn is_visible(class: PCWSTR) -> bool {
    find(class).is_some_and(|window| unsafe { IsWindowVisible(window) }.as_bool())
}

fn bounds(window: HWND) -> RECT {
    let mut area = RECT::default();
    unsafe { GetWindowRect(window, &mut area) }.unwrap();
    area
}

fn is_hidden(window: HWND) -> bool {
    unsafe { GetWindowLongPtrW(window, GWL_EXSTYLE) as u32 & WS_EX_TRANSPARENT.0 != 0 }
}

fn opacity(window: HWND) -> u8 {
    let mut alpha = 255;
    let _ = unsafe { GetLayeredWindowAttributes(window, None, Some(&mut alpha), None) };
    alpha
}

fn takeoff(float: HWND, browser: HWND) -> Vec<(RECT, u8)> {
    let started = Instant::now();
    let mut steps = Vec::new();
    while started.elapsed() < Duration::from_millis(600) {
        let step = (bounds(float), opacity(browser));
        if steps.last() != Some(&step) {
            steps.push(step);
        }
        pump(4);
    }
    steps
}

fn key(key: VIRTUAL_KEY, flags: KEYBD_EVENT_FLAGS) {
    let input = INPUT { r#type: INPUT_KEYBOARD, Anonymous: INPUT_0 { ki: KEYBDINPUT { wVk: key, dwFlags: flags, ..Default::default() } } };
    unsafe { SendInput(&[input], size_of::<INPUT>() as i32) };
}

fn keys(keys: &[VIRTUAL_KEY]) {
    keys.iter().for_each(|next| key(*next, KEYBD_EVENT_FLAGS(0)));
    keys.iter().rev().for_each(|next| key(*next, KEYEVENTF_KEYUP));
}

fn mouse(flags: MOUSE_EVENT_FLAGS) {
    let input = INPUT { r#type: INPUT_MOUSE, Anonymous: INPUT_0 { mi: MOUSEINPUT { dwFlags: flags, ..Default::default() } } };
    unsafe { SendInput(&[input], size_of::<INPUT>() as i32) };
    pump(60);
}

fn point(x: i32, y: i32) {
    unsafe { SetCursorPos(x, y) }.unwrap();
    mouse(MOUSEEVENTF_MOVE);
}

fn click(x: i32, y: i32) {
    point(x, y);
    mouse(MOUSEEVENTF_LEFTDOWN);
    mouse(MOUSEEVENTF_LEFTUP);
}

fn drag(from: (i32, i32), by: (i32, i32)) {
    point(from.0, from.1);
    mouse(MOUSEEVENTF_LEFTDOWN);
    for step in 1..=5 {
        point(from.0 + by.0 * step / 5, from.1 + by.1 * step / 5);
    }
    mouse(MOUSEEVENTF_LEFTUP);
}

fn focus(window: HWND) {
    keys(&[VK_F24]);
    let _ = unsafe { SetForegroundWindow(window) };
    wait("the window comes to the front", || unsafe { GetForegroundWindow() } == window);
}

fn pixels(area: RECT) -> Vec<u8> {
    let (width, height) = (area.right - area.left, area.bottom - area.top);
    let mut data = vec![0u8; (width * height * 4) as usize];
    let mut info = BITMAPINFO { bmiHeader: header(width, height), ..Default::default() };
    unsafe {
        let screen = GetDC(None);
        let memory = CreateCompatibleDC(Some(screen));
        let bitmap = CreateCompatibleBitmap(screen, width, height);
        let previous = SelectObject(memory, bitmap.into());
        let _ = BitBlt(memory, 0, 0, width, height, Some(screen), area.left, area.top, SRCCOPY | CAPTUREBLT);
        SelectObject(memory, previous);
        GetDIBits(memory, bitmap, 0, height as u32, Some(data.as_mut_ptr().cast()), &mut info, DIB_RGB_COLORS);
        let _ = DeleteObject(bitmap.into());
        let _ = DeleteDC(memory);
        ReleaseDC(None, screen);
    }
    data
}

fn header(width: i32, height: i32) -> BITMAPINFOHEADER {
    BITMAPINFOHEADER { biSize: size_of::<BITMAPINFOHEADER>() as u32, biWidth: width, biHeight: height, biPlanes: 1, biBitCount: 32, ..Default::default() }
}

fn save(name: &str) {
    let area = unsafe { RECT { left: 0, top: 0, right: GetSystemMetrics(SM_CXSCREEN), bottom: GetSystemMetrics(SM_CYSCREEN) } };
    let data = pixels(area);
    let info = header(area.right, area.bottom);
    let mut file = b"BM".to_vec();
    file.extend((54 + data.len() as u32).to_le_bytes());
    file.extend([0; 4]);
    file.extend(54u32.to_le_bytes());
    file.extend(unsafe { std::slice::from_raw_parts((&raw const info).cast::<u8>(), 40) });
    file.extend(data);
    let folder = Path::new(env!("CARGO_MANIFEST_DIR")).join("target/snapshots");
    let _ = std::fs::create_dir_all(&folder);
    let _ = std::fs::write(folder.join(format!("video-{name}.bmp")), file);
}

fn pictures(area: RECT) -> usize {
    let started = Instant::now();
    let mut seen = HashSet::new();
    while started.elapsed() < Duration::from_secs(2) {
        let mut hasher = DefaultHasher::new();
        pixels(area).hash(&mut hasher);
        seen.insert(hasher.finish());
        pump(10);
    }
    seen.len()
}

fn browser() -> PathBuf {
    let roots = ["ProgramFiles", "ProgramFiles(x86)"].map(|name| std::env::var(name).unwrap_or_default());
    let paths = ["Google\\Chrome\\Application\\chrome.exe", "Microsoft\\Edge\\Application\\msedge.exe"];
    paths.iter().flat_map(|path| roots.iter().map(move |root| Path::new(root).join(path))).find(|path| path.exists()).expect("no browser")
}

fn start() -> Process {
    let app = Process(Command::new(env!("CARGO_BIN_EXE_FloatPeg")).spawn().unwrap());
    wait("the app starts", || find(w!("FloatPeg.Main")).is_some());
    pump(800);
    app
}

#[test]
fn a_browser_video_floats_and_comes_back() {
    thread::spawn(|| {
        sleep(Duration::from_secs(150));
        say("timed out");
        exit(1);
    });
    let _ = unsafe { SetProcessDpiAwarenessContext(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2) };
    unsafe { SystemParametersInfoW(SPI_SETCLIENTAREAANIMATION, 0, Some(std::ptr::without_provenance_mut(1)), Default::default()) }.unwrap();
    let (port, last) = serve();
    let read = || *last.lock().unwrap();
    let profile = std::env::temp_dir().join(format!("floatpeg-video-{port}"));
    let path = browser();
    let open = |address: String| {
        let mut command = Command::new(&path);
        command
            .arg(format!("--user-data-dir={}", profile.display()))
            .args(["--no-first-run", "--no-default-browser-check", "--autoplay-policy=no-user-gesture-required"])
            .args(["--window-position=20,20", "--window-size=900,600"])
            .arg(address);
        command
    };
    let _browser = Process(open(format!("http://127.0.0.1:{port}/")).spawn().unwrap());
    wait("the video plays", || read().ready == 1 && read().frames > 5);
    let window = unsafe { FindWindowW(w!("Chrome_WidgetWin_1"), None) }.unwrap();
    let home = bounds(window);
    say(&format!("browser={window:?}"));
    let style = WS_POPUP | WS_VISIBLE;
    let other = unsafe { CreateWindowExW(WS_EX_APPWINDOW, w!("STATIC"), w!("Other"), style, 700, 20, 300, 200, None, None, None, None) }.unwrap();
    let second = unsafe { CreateWindowExW(WS_EX_APPWINDOW, w!("STATIC"), w!("Second"), style, 760, 240, 200, 100, None, None, None, None) }.unwrap();
    let mut app = start();
    focus(other);

    let video = read().video;
    let spot = (home.left + video.0 + video.2 / 2, home.top + video.1 + video.3 / 2);
    keys(&[VK_CONTROL, VK_MENU, VK_P]);
    wait("picking starts", || is_visible(w!("FloatPeg.Shield")));
    point(spot.0, spot.1);
    wait("the outline finds the video", || {
        find(w!("FloatPeg.Outline")).is_some_and(|outline| {
            let area = bounds(outline);
            (area.right - area.left - video.2 - 8).abs() < 4 && (area.bottom - area.top - video.3 - 8).abs() < 4
        })
    });
    save("pick");
    click(spot.0, spot.1);
    wait("the float opens", || is_visible(w!("FloatPeg.Float")));
    wait("the browser hides", || is_hidden(window));
    let float = find(w!("FloatPeg.Float")).unwrap();
    let steps = takeoff(float, window);
    say(&format!("takeoff steps={} first={:?} last={:?}", steps.len(), steps[0], steps[steps.len() - 1]));
    assert!(steps.len() > 8, "the video does not fly to its place");
    assert!(steps[0].0.right - steps[0].0.left > 500, "the video does not leave from the page");
    assert!(steps.windows(2).all(|pair| pair[1].1 <= pair[0].1), "the page flickers while it fades");
    assert_eq!(steps[steps.len() - 1].1, 1, "the page does not fade out");
    point(5, 700);
    pump(500);
    focus(other);
    save("float");
    let before = read();
    let area = bounds(float);
    let moving = pictures(area);
    say(&format!("float={area:?} pictures={moving} video={}", read().frames - before.frames));
    assert!(moving > 20, "the float does not move");

    let middle = |area: RECT| ((area.left + area.right) / 2, (area.top + area.bottom) / 2);
    let (x, y) = middle(area);
    let before = read();
    keys(&[VK_K]);
    pump(400);
    assert_eq!(read().keys, before.keys, "keys reach the video before it is used");
    click(x, y);
    wait("the click reaches the video", || read().clicks == before.clicks + 1);
    pump(400);
    save("controls");
    assert_eq!(unsafe { GetForegroundWindow() }, other, "the browser takes the front");
    keys(&[VK_K]);
    wait("the key reaches the video", || read().keys == before.keys + 1);
    wait("the key is released again", || read().releases == before.releases + 1);
    let before = read();
    for step in 0..10 {
        point(x + step * 4, y);
    }
    pump(400);
    let after = read();
    say(&format!("moves={} leaves={}", after.moves - before.moves, after.leaves - before.leaves));
    assert!(after.moves - before.moves >= 5, "the video does not see the mouse");
    assert_eq!(after.leaves, before.leaves, "the video thinks the mouse left");
    point(5, 700);
    wait("the video sees the mouse leave", || read().leaves > after.leaves);
    click(x, y);
    pump(400);
    let before = read();
    key(VK_K, KEYBD_EVENT_FLAGS(0));
    wait("the held key reaches the video", || read().keys > before.keys);
    point(5, 700);
    wait("a key held while leaving is released", || read().releases == before.releases + 1);
    key(VK_K, KEYEVENTF_KEYUP);
    let before = read();
    keys(&[VK_K]);
    pump(400);
    assert_eq!(read().keys, before.keys, "keys reach the video after the mouse left");
    click(x, y);
    pump(400);
    focus(second);
    pump(300);
    let before = read();
    keys(&[VK_K]);
    pump(400);
    assert_eq!(read().keys, before.keys, "keys are kept from the program in front");
    focus(other);
    point(5, 700);
    pump(300);
    let hide = [VK_CONTROL, VK_MENU, VK_H];
    keys(&hide);
    wait("the shortcut hides the float", || !is_visible(w!("FloatPeg.Float")));
    let before = read();
    pump(800);
    save("concealed");
    assert!(is_hidden(window) && opacity(window) == 1, "hiding the float shows the browser");
    assert!(read().frames > before.frames, "the video stops while the float is hidden");
    keys(&hide);
    wait("the shortcut shows the float", || is_visible(w!("FloatPeg.Float")));
    assert_eq!(bounds(float), area);

    point(area.left + 28, area.top + 25);
    let tip = || {
        let mut tip = HWND::default();
        while let Ok(next) = unsafe { FindWindowExW(None, Some(tip), w!("tooltips_class32"), None) } {
            tip = next;
            let mut process = 0;
            unsafe { GetWindowThreadProcessId(tip, Some(&mut process)) };
            if process == app.0.id() && unsafe { IsWindowVisible(tip) }.as_bool() {
                return true;
            }
        }
        false
    };
    wait("the button explains itself", tip);
    save("tip");
    let before = read();
    click(x, area.bottom - 12);
    wait("the player's own controls work", || read().clicks == before.clicks + 1);

    drag((x, y), (-60, -80));
    let moved = bounds(float);
    assert_eq!((moved.left, moved.top), (area.left - 60, area.top - 80), "the float does not follow the mouse");
    let before = read();
    drag((moved.right - 25, moved.top + 25), (-100, 0));
    let smaller = bounds(float);
    say(&format!("moved={moved:?} smaller={smaller:?}"));
    assert!((smaller.right - smaller.left - (moved.right - moved.left) + 100).abs() < 3, "the float does not resize");
    pump(300);
    assert_eq!(read().clicks, before.clicks, "resizing clicks the video");
    save("resized");

    open(format!("http://127.0.0.1:{port}/other")).spawn().unwrap().wait().unwrap();
    wait("another tab brings the browser back", || !is_hidden(window) && !is_visible(w!("FloatPeg.Float")));
    pump(500);
    focus(other);
    pump(700);
    save("other-tab");
    assert!(!is_visible(w!("FloatPeg.Float")), "another page floats");
    focus(window);
    keys(&[VK_CONTROL, VK_1]);
    pump(700);
    focus(other);
    wait("the video floats again", || is_visible(w!("FloatPeg.Float")) && is_hidden(window));
    save("again");

    let area = bounds(find(w!("FloatPeg.Float")).unwrap());
    click(area.left + 66, area.top + 25);
    wait("the button leads back to the browser", || !is_hidden(window) && !is_visible(w!("FloatPeg.Float")) && unsafe { GetForegroundWindow() } == window);
    focus(other);
    wait("the video floats after a visit", || is_visible(w!("FloatPeg.Float")) && is_hidden(window));
    wait("the page fades again", || opacity(window) == 1);
    let area = bounds(find(w!("FloatPeg.Float")).unwrap());
    click(area.left + 28, area.top + 25);
    wait("unpinning brings the browser back", || find(w!("FloatPeg.Float")).is_none() && !is_hidden(window));
    let after = bounds(window);
    assert_eq!((after.left, after.top, after.right, after.bottom), (home.left, home.top, home.right, home.bottom));
    save("unpinned");

    let pick_again = || {
        focus(window);
        keys(&[VK_CONTROL, VK_MENU, VK_P]);
        wait("picking starts again", || is_visible(w!("FloatPeg.Shield")));
        point(spot.0, spot.1);
        pump(1500);
        click(spot.0, spot.1);
        wait("the video floats once more", || is_visible(w!("FloatPeg.Float")) && is_hidden(window));
    };
    pick_again();
    let float = find(w!("FloatPeg.Float")).unwrap();
    let start_of_flight = bounds(float);
    click((start_of_flight.left + start_of_flight.right) / 2, (start_of_flight.top + start_of_flight.bottom) / 2);
    wait("a click does not stop the flight", || {
        let landed = bounds(float);
        opacity(window) == 1 && (landed.left, landed.top, landed.right, landed.bottom) == (area.left, area.top, area.right, area.bottom)
    });
    assert!(app.0.try_wait().unwrap().is_none(), "the app crashed");
    app.0.kill().unwrap();
    wait("a crash brings the browser back", || !is_hidden(window) && opacity(window) == 255);
    drop(app);
    let app = start();
    pick_again();
    drop(app);
    assert!(is_hidden(window));
    let app = start();
    wait("starting again brings the browser back", || !is_hidden(window));
    unsafe { PostMessageW(find(w!("FloatPeg.Main")), WM_ENDSESSION, WPARAM(1), LPARAM(0)) }.unwrap();
    wait("the app quits", || find(w!("FloatPeg.Main")).is_none());
    drop(app);
}
