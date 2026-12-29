#[cfg(not(windows))]
fn main() {}

#[cfg(windows)]
fn main() {
    probe::run();
}

#[cfg(windows)]
mod probe {
    use std::collections::HashSet;
    use std::hash::{DefaultHasher, Hash, Hasher};
    use std::io::{Read, Write};
    use std::net::TcpListener;
    use std::path::PathBuf;
    use std::process::{Child, Command};
    use std::sync::{Arc, Mutex};
    use std::thread;
    use std::time::{Duration, Instant};
    use windows::core::{w, BOOL, BSTR, PCWSTR};
    use windows::Win32::Foundation::{COLORREF, HWND, LPARAM, LRESULT, POINT, RECT, WPARAM};
    use windows::Win32::Graphics::Dwm::*;
    use windows::Win32::Graphics::Gdi::*;
    use windows::Win32::System::Com::{CoCreateInstance, CoInitializeEx, CLSCTX_INPROC_SERVER, COINIT_MULTITHREADED};
    use windows::Win32::System::LibraryLoader::GetModuleHandleW;
    use windows::Win32::System::Variant::VARIANT;
    use windows::Win32::UI::Accessibility::*;
    use windows::Win32::UI::HiDpi::{SetProcessDpiAwarenessContext, DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2};
    use windows::Win32::UI::Input::KeyboardAndMouse::*;
    use windows::Win32::UI::WindowsAndMessaging::*;

    const PAGE: &str = include_str!("probe.html");
    const FLOAT: RECT = RECT { left: 30, top: 30, right: 510, bottom: 300 };

    #[derive(Clone, Copy, Default, Debug)]
    struct Beat {
        ready: i32,
        frames: i32,
        paints: i32,
        clicks: i32,
        keys: i32,
        visible: i32,
        focused: i32,
        left: i32,
        top: i32,
        width: i32,
        height: i32,
        moves: i32,
    }

    impl Beat {
        fn parse(text: &str) -> Option<Beat> {
            let v: Vec<i32> = text.split(',').map(|part| part.parse().ok()).collect::<Option<_>>()?;
            (v.len() == 12).then(|| Beat {
                ready: v[0], frames: v[1], paints: v[2], clicks: v[3], keys: v[4], visible: v[5], focused: v[6],
                left: v[7], top: v[8], width: v[9], height: v[10], moves: v[11],
            })
        }
    }

    #[derive(Clone, Copy, PartialEq, Debug)]
    enum Mode {
        Shown,
        Covered,
        Corner,
        Outside,
        Clear,
        ClearCovered,
        ClearOnTop,
    }

    impl Mode {
        fn is_clear(self) -> bool { matches!(self, Mode::Clear | Mode::ClearCovered | Mode::ClearOnTop) }
        fn is_covered(self) -> bool { matches!(self, Mode::Covered | Mode::ClearCovered | Mode::ClearOnTop) }
    }

    struct Report(String);

    impl Report {
        fn line(&mut self, text: String) {
            println!("{text}");
            self.0 += &text;
            self.0 += "\r\n";
        }
    }

    struct Browser(Child, PathBuf);

    impl Drop for Browser {
        fn drop(&mut self) {
            let _ = Command::new("taskkill").args(["/T", "/F", "/PID", &self.0.id().to_string()]).output();
            thread::sleep(Duration::from_millis(500));
            let _ = std::fs::remove_dir_all(&self.1);
        }
    }

    pub fn run() {
        unsafe {
            let _ = SetProcessDpiAwarenessContext(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2);
            let _ = CoInitializeEx(None, COINIT_MULTITHREADED);
        }
        let mut report = Report(String::new());
        report.line("FloatPeg video probe 3".into());
        for (name, path) in browsers() {
            for steady in [false] {
                report.line(format!("== {name} steady={steady}"));
                if let Err(problem) = check(&mut report, name, &path, steady) {
                    report.line(format!("stopped: {problem}"));
                }
            }
        }
        report.line("done".into());
        let _ = std::fs::write("probe-report.txt", &report.0);
    }

    fn browsers() -> Vec<(&'static str, PathBuf)> {
        let roots = ["ProgramFiles", "ProgramFiles(x86)", "LocalAppData"].map(|name| std::env::var(name).unwrap_or_default());
        [("Chrome", "Google\\Chrome\\Application\\chrome.exe"), ("Edge", "Microsoft\\Edge\\Application\\msedge.exe")]
            .into_iter()
            .filter_map(|(name, tail)| roots.iter().map(|root| PathBuf::from(root).join(tail)).find(|path| path.exists()).map(|path| (name, path)))
            .collect()
    }

    fn serve() -> std::io::Result<(u16, Arc<Mutex<Beat>>)> {
        let listener = TcpListener::bind("127.0.0.1:0")?;
        let port = listener.local_addr()?.port();
        let last = Arc::new(Mutex::new(Beat::default()));
        let shared = last.clone();
        thread::spawn(move || {
            for stream in listener.incoming().flatten() {
                let shared = shared.clone();
                thread::spawn(move || {
                    let mut stream = stream;
                    let mut buffer = [0u8; 4096];
                    let size = stream.read(&mut buffer).unwrap_or(0);
                    let request = String::from_utf8_lossy(&buffer[..size]);
                    let path = request.split_whitespace().nth(1).unwrap_or("/");
                    let body = match path.strip_prefix("/beat?") {
                        Some(values) => {
                            if let Some(beat) = Beat::parse(values) {
                                *shared.lock().unwrap() = beat;
                            }
                            ""
                        }
                        None if path == "/other" => "<title>Other page</title><h1>Other</h1>",
                        None => PAGE,
                    };
                    let head = format!("HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: {}\r\nConnection: close\r\n\r\n", body.len());
                    let _ = stream.write_all(head.as_bytes()).and_then(|_| stream.write_all(body.as_bytes()));
                });
            }
        });
        Ok((port, last))
    }

    fn check(report: &mut Report, _name: &str, path: &PathBuf, steady: bool) -> Result<(), String> {
        let (port, last) = serve().map_err(|error| error.to_string())?;
        let profile = std::env::temp_dir().join(format!("floatpeg-probe-{port}"));
        let mut command = Command::new(path);
        command
            .arg(format!("--user-data-dir={}", profile.display()))
            .args(["--no-first-run", "--no-default-browser-check", "--mute-audio", "--autoplay-policy=no-user-gesture-required"])
            .args(["--window-position=80,60", "--window-size=1000,640", "--new-window"]);
        if steady {
            command.args(["--disable-backgrounding-occluded-windows", "--disable-features=CalculateNativeWinOcclusion"]);
        }
        let child = command.arg(format!("http://127.0.0.1:{port}/")).spawn().map_err(|error| error.to_string())?;
        let browser = Browser(child, profile);
        let read = || *last.lock().unwrap();
        let started = Instant::now();
        while read().ready == 0 || read().frames < 5 {
            if started.elapsed() > Duration::from_secs(40) {
                return Err(format!("the page never played: {:?}", read()));
            }
            pump(100);
        }
        let window = find().ok_or("no browser window")?;
        let home = bounds(window);
        let float = open_window(w!("FloatPegProbe"), FLOAT, WS_EX_TOPMOST | WS_EX_NOACTIVATE | WS_EX_TOOLWINDOW)?;
        let beat = read();
        report.line(format!("window={home:?} page={beat:?} screen={}x{}", unsafe { GetSystemMetrics(SM_CXSCREEN) }, unsafe { GetSystemMetrics(SM_CYSCREEN) }));
        report.line(format!("elements: {}", elements(home, beat).unwrap_or_else(|error| error.to_string())));
        let source = RECT { left: beat.left, top: beat.top, right: beat.left + beat.width, bottom: beat.top + beat.height };
        let thumbnail = unsafe { DwmRegisterThumbnail(float, window) }.map_err(|error| format!("thumbnail: {error}"))?;
        let properties = DWM_THUMBNAIL_PROPERTIES {
            dwFlags: DWM_TNP_RECTDESTINATION | DWM_TNP_RECTSOURCE | DWM_TNP_VISIBLE | DWM_TNP_OPACITY,
            rcDestination: RECT { left: 0, top: 0, right: FLOAT.right - FLOAT.left, bottom: FLOAT.bottom - FLOAT.top },
            rcSource: source,
            opacity: 255,
            fVisible: true.into(),
            fSourceClientAreaOnly: false.into(),
        };
        unsafe { DwmUpdateThumbnailProperties(thumbnail, &properties) }.map_err(|error| format!("thumbnail: {error}"))?;
        for mode in [Mode::ClearOnTop] {
            let area = if mode.is_covered() {
                RECT { left: 0, top: 0, right: unsafe { GetSystemMetrics(SM_CXSCREEN) }, bottom: unsafe { GetSystemMetrics(SM_CYSCREEN) } }
            } else {
                RECT { left: 700, top: 560, right: 1000, bottom: 740 }
            };
            let other = open_window(w!("FloatPegOther"), area, WS_EX_APPWINDOW)?;
            focus(other);
            hide(window, mode)?;
            raise(float);
            pump(1500);
            let front = |label: &str| {
                let now = unsafe { GetForegroundWindow() };
                format!("{label}={}", if now == other { "other" } else if now == window { "browser" } else { "none" })
            };
            let mut lines = Vec::new();
            for round in 0..3 {
                focus(other);
                tap(&[VK_F24]);
                pump(300);
                let start = read();
                press(window);
                pump(600);
                let keyed = read();
                lines.push(format!("round {round} key without click: keys={} {}", keyed.keys - start.keys, front("front")));
                hover(window, source);
                pump(400);
                let hovered = read();
                lines.push(format!("  hover: moves={} {}", hovered.moves - keyed.moves, front("front")));
                click(window, source);
                pump(20);
                let soon = front("soon");
                pump(600);
                let clicked = read();
                lines.push(format!("  click: clicks={} focused={} {soon} {}", clicked.clicks - hovered.clicks, clicked.focused, front("later")));
                let given = unsafe { SetForegroundWindow(other) }.as_bool();
                pump(300);
                let returned = front("front");
                press(window);
                pump(600);
                let last = read();
                lines.push(format!("  give back: accepted={given} {returned} focused={} then key: keys={} {}", last.focused, last.keys - clicked.keys, front("front")));
            }
            for line in lines {
                report.line(line);
            }
            restore(window, home, mode);
            unsafe {
                let _ = DestroyWindow(other);
            }
            pump(800);
        }
        if let Err(error) = tabs(report, window, home, beat, path, &browser.1, port) {
            report.line(format!("tabs: {error}"));
        }
        unsafe {
            let _ = DwmUnregisterThumbnail(thumbnail);
            let _ = DestroyWindow(float);
        }
        Ok(())
    }

    fn tabs(report: &mut Report, window: HWND, home: RECT, beat: Beat, path: &PathBuf, profile: &PathBuf, port: u16) -> windows::core::Result<()> {
        let automation: IUIAutomation = unsafe { CoCreateInstance(&CUIAutomation, None, CLSCTX_INPROC_SERVER) }?;
        let walker = unsafe { automation.ControlViewWalker() }?;
        raise(window);
        focus(window);
        pump(500);
        let point = POINT { x: home.left + beat.left + beat.width - 60, y: home.top + beat.top + beat.height - 60 };
        let video = unsafe { automation.ElementFromPoint(point) }?;
        let mut page = video.clone();
        while unsafe { page.CurrentAutomationId() }?.to_string() != "RootWebArea" {
            page = unsafe { walker.GetParentElement(&page) }?;
        }
        let root = unsafe { automation.ElementFromHandle(window) }?;
        let same = unsafe { automation.CreatePropertyCondition(UIA_AutomationIdPropertyId, &VARIANT::from(BSTR::from("RootWebArea"))) }?;
        let mut look = |label: &str| {
            let started = Instant::now();
            let state = unsafe {
                let area = |element: &IUIAutomationElement| match element.CurrentBoundingRectangle() {
                    Ok(area) => format!("{},{} {}x{}", area.left - home.left, area.top - home.top, area.right - area.left, area.bottom - area.top),
                    Err(error) => format!("{:?}", error.code()),
                };
                let hidden = |element: &IUIAutomationElement| match element.CurrentIsOffscreen() {
                    Ok(value) => value.as_bool().to_string(),
                    Err(error) => format!("{:?}", error.code()),
                };
                let mut top = page.clone();
                let mut steps = 0;
                while let Ok(next) = walker.GetParentElement(&top) {
                    if automation.CompareElements(&next, &root).unwrap_or_default().as_bool() {
                        steps += 100;
                        break;
                    }
                    top = next;
                    steps += 1;
                    if steps > 60 { break; }
                }
                let first = root.FindFirst(TreeScope_Descendants, &same);
                let shown = match &first {
                    Ok(found) => format!("{} {}", automation.CompareElements(found, &page).unwrap_or_default().as_bool(), found.CurrentName().unwrap_or_default()),
                    Err(error) => format!("{:?}", error.code()),
                };
                let address = page.GetCurrentPropertyValue(UIA_ValueValuePropertyId).map(|value| value.Anonymous.Anonymous.Anonymous.bstrVal.to_string()).unwrap_or_default();
                format!("video[{} hidden={}] page[{} hidden={} name={} value={address}] chain={steps} first_is_page={shown}",
                    area(&video), hidden(&video), area(&page), hidden(&page), page.CurrentName().unwrap_or_default())
            };
            report.line(format!("tab {label}: {state} took={}ms", started.elapsed().as_millis()));
        };
        look("shown");
        let _ = Command::new(path).arg(format!("--user-data-dir={}", profile.display())).arg(format!("http://127.0.0.1:{port}/other")).status();
        for time in 0..6 {
            pump(300);
            look(&format!("other {time}"));
        }
        focus(window);
        tap(&[VK_CONTROL, VK_1]);
        for time in 0..4 {
            pump(300);
            look(&format!("back {time}"));
        }
        let transparent = hide(window, Mode::ClearOnTop);
        pump(700);
        look(&format!("transparent {transparent:?}"));
        restore(window, home, Mode::ClearOnTop);
        Ok(())
    }

    fn tap(keys: &[VIRTUAL_KEY]) {
        let key = |key: &VIRTUAL_KEY, flags| INPUT { r#type: INPUT_KEYBOARD, Anonymous: INPUT_0 { ki: KEYBDINPUT { wVk: *key, dwFlags: flags, ..Default::default() } } };
        let mut inputs: Vec<INPUT> = keys.iter().map(|code| key(code, KEYBD_EVENT_FLAGS(0))).collect();
        inputs.extend(keys.iter().rev().map(|code| key(code, KEYEVENTF_KEYUP)));
        unsafe { SendInput(&inputs, size_of::<INPUT>() as i32) };
    }

    fn hover(window: HWND, source: RECT) {
        let frame = bounds(window);
        for step in 0..3 {
            let mut place = POINT { x: frame.left + source.left + 80 + step * 20, y: frame.top + source.top + 80 };
            unsafe {
                let _ = ScreenToClient(window, &mut place);
                let _ = PostMessageW(Some(window), WM_MOUSEMOVE, WPARAM(0), LPARAM(((place.y as u16 as isize) << 16) | place.x as u16 as isize));
            }
            pump(40);
        }
    }

    fn hide(window: HWND, mode: Mode) -> Result<(), String> {
        let (width, height) = unsafe { (GetSystemMetrics(SM_CXSCREEN), GetSystemMetrics(SM_CYSCREEN)) };
        let place = |x: i32, y: i32| unsafe {
            let _ = SetWindowPos(window, None, x, y, 0, 0, SWP_NOSIZE | SWP_NOZORDER | SWP_NOACTIVATE);
        };
        match mode {
            Mode::Corner => place(width - 9, height - 1),
            Mode::Outside => place(width + 4000, height + 4000),
            _ => {}
        }
        if mode.is_clear() {
            unsafe {
                let style = GetWindowLongPtrW(window, GWL_EXSTYLE);
                SetWindowLongPtrW(window, GWL_EXSTYLE, style | (WS_EX_LAYERED.0 | WS_EX_TRANSPARENT.0) as isize);
                SetLayeredWindowAttributes(window, COLORREF(0), 1, LWA_ALPHA).map_err(|error| format!("clear: {error}"))?;
            }
        }
        if mode == Mode::ClearOnTop {
            raise(window);
        }
        Ok(())
    }

    fn restore(window: HWND, home: RECT, mode: Mode) {
        unsafe {
            if mode.is_clear() {
                let _ = SetLayeredWindowAttributes(window, COLORREF(0), 255, LWA_ALPHA);
                let style = GetWindowLongPtrW(window, GWL_EXSTYLE);
                SetWindowLongPtrW(window, GWL_EXSTYLE, style & !((WS_EX_LAYERED.0 | WS_EX_TRANSPARENT.0) as isize));
            }
            let _ = SetWindowPos(window, Some(HWND_NOTOPMOST), home.left, home.top, 0, 0, SWP_NOSIZE | SWP_NOACTIVATE);
        }
    }

    fn focus(window: HWND) {
        unsafe { let _ = SetForegroundWindow(window); }
        let key = |flags| INPUT { r#type: INPUT_KEYBOARD, Anonymous: INPUT_0 { ki: KEYBDINPUT { wVk: VK_F24, dwFlags: flags, ..Default::default() } } };
        unsafe {
            SendInput(&[key(KEYBD_EVENT_FLAGS(0)), key(KEYEVENTF_KEYUP)], size_of::<INPUT>() as i32);
            pump(50);
            let _ = SetForegroundWindow(window);
        }
        pump(200);
    }

    fn click(window: HWND, source: RECT) {
        let point = POINT { x: (source.left + source.right) / 2, y: (source.top + source.bottom) / 2 };
        let frame = bounds(window);
        let mut place = POINT { x: frame.left + point.x, y: frame.top + point.y };
        unsafe {
            let _ = ScreenToClient(window, &mut place);
            let at = LPARAM(((place.y as u16 as isize) << 16) | place.x as u16 as isize);
            for (message, buttons) in [(WM_MOUSEMOVE, 0), (WM_LBUTTONDOWN, 1), (WM_LBUTTONUP, 0)] {
                let _ = PostMessageW(Some(window), message, WPARAM(buttons), at);
                thread::sleep(Duration::from_millis(40));
            }
        }
    }

    fn press(window: HWND) {
        unsafe {
            let _ = PostMessageW(Some(window), WM_KEYDOWN, WPARAM(VK_RIGHT.0 as usize), LPARAM(0x014D0001));
            thread::sleep(Duration::from_millis(40));
            let _ = PostMessageW(Some(window), WM_KEYUP, WPARAM(VK_RIGHT.0 as usize), LPARAM(0xC14D0001u32 as i32 as isize));
        }
    }

    fn watch(time: Duration) -> usize {
        let started = Instant::now();
        let mut seen = HashSet::new();
        while started.elapsed() < time {
            let mut hasher = DefaultHasher::new();
            pixels(FLOAT).hash(&mut hasher);
            seen.insert(hasher.finish());
            pump(10);
        }
        seen.len()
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
        let area = RECT { left: 0, top: 0, right: unsafe { GetSystemMetrics(SM_CXSCREEN) }, bottom: unsafe { GetSystemMetrics(SM_CYSCREEN) } };
        let data = pixels(area);
        let info = header(area.right, area.bottom);
        let mut file = b"BM".to_vec();
        file.extend((54 + data.len() as u32).to_le_bytes());
        file.extend([0; 4]);
        file.extend(54u32.to_le_bytes());
        file.extend(unsafe { std::slice::from_raw_parts((&raw const info).cast::<u8>(), 40) });
        file.extend(data);
        let _ = std::fs::write(name, file);
    }

    fn elements(home: RECT, beat: Beat) -> windows::core::Result<String> {
        let point = POINT { x: home.left + beat.left + beat.width / 2, y: home.top + beat.top + beat.height / 2 };
        let automation: IUIAutomation = unsafe { CoCreateInstance(&CUIAutomation, None, CLSCTX_INPROC_SERVER) }?;
        let walker = unsafe { automation.ControlViewWalker() }?;
        let mut found = Vec::new();
        for attempt in 0..4 {
            found.clear();
            let mut next = unsafe { automation.ElementFromPoint(point) }.ok();
            while let (Some(element), true) = (next.take(), found.len() < 14) {
                unsafe {
                    let area = element.CurrentBoundingRectangle().unwrap_or_default();
                    found.push(format!(
                        "[{} id={} class={} aria={} {},{} {}x{}]",
                        element.CurrentControlType().map(|kind| kind.0).unwrap_or(0),
                        element.CurrentAutomationId().unwrap_or_default(),
                        element.CurrentClassName().unwrap_or_default(),
                        element.CurrentAriaRole().unwrap_or_default(),
                        area.left - home.left, area.top - home.top, area.right - area.left, area.bottom - area.top
                    ));
                    next = walker.GetParentElement(&element).ok();
                }
            }
            if attempt < 3 {
                pump(500);
            }
        }
        Ok(found.join(" < "))
    }

    fn open_window(class: PCWSTR, area: RECT, style: WINDOW_EX_STYLE) -> Result<HWND, String> {
        unsafe {
            let instance = GetModuleHandleW(None).map_err(|error| error.to_string())?.into();
            let kind = WNDCLASSW { lpfnWndProc: Some(handle), hInstance: instance, lpszClassName: class, hbrBackground: HBRUSH(GetStockObject(BLACK_BRUSH).0), ..Default::default() };
            RegisterClassW(&kind);
            let window = CreateWindowExW(style, class, w!("FloatPeg probe float"), WS_POPUP, area.left, area.top, area.right - area.left, area.bottom - area.top, None, None, Some(instance), None)
                .map_err(|error| error.to_string())?;
            let _ = ShowWindow(window, SW_SHOWNOACTIVATE);
            Ok(window)
        }
    }

    extern "system" fn handle(window: HWND, message: u32, wparam: WPARAM, lparam: LPARAM) -> LRESULT {
        unsafe { DefWindowProcW(window, message, wparam, lparam) }
    }

    fn raise(window: HWND) {
        unsafe {
            let _ = SetWindowPos(window, Some(HWND_TOPMOST), 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE);
        }
    }

    fn bounds(window: HWND) -> RECT {
        let mut area = RECT::default();
        unsafe {
            let _ = GetWindowRect(window, &mut area);
        }
        area
    }

    fn find() -> Option<HWND> {
        extern "system" fn visit(window: HWND, found: LPARAM) -> BOOL {
            let mut title = [0u16; 200];
            let mut class = [0u16; 100];
            unsafe {
                let title_size = GetWindowTextW(window, &mut title) as usize;
                let class_size = GetClassNameW(window, &mut class) as usize;
                let title = String::from_utf16_lossy(&title[..title_size]);
                let class = String::from_utf16_lossy(&class[..class_size]);
                if class.starts_with("Chrome_WidgetWin") && title.starts_with("FloatPeg probe") && IsWindowVisible(window).as_bool() {
                    *(found.0 as *mut HWND) = window;
                    return false.into();
                }
            }
            true.into()
        }
        let mut found = HWND::default();
        unsafe {
            let _ = EnumWindows(Some(visit), LPARAM(&raw mut found as isize));
        }
        (!found.is_invalid()).then_some(found)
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
            thread::sleep(Duration::from_millis(5));
        }
    }
}
