use crate::shape::{self, Area};
use crate::stage::Sight;
use crate::target;
use std::sync::mpsc::{channel, Receiver, RecvTimeoutError, Sender};
use std::thread;
use std::time::{Duration, Instant};
use windows::core::{Interface, Result, BSTR, HRESULT};
use windows::Win32::Foundation::{HWND, LPARAM, WPARAM};
use windows::Win32::System::Com::{CoCreateInstance, CoInitializeEx, CLSCTX_INPROC_SERVER, COINIT_MULTITHREADED};
use windows::Win32::System::Variant::VARIANT;
use windows::Win32::UI::Accessibility::*;
use windows::Win32::UI::WindowsAndMessaging::PostMessageW;

const PACE: Duration = Duration::from_millis(120);
const GONE: HRESULT = HRESULT(0x80040201u32 as i32);
const PAGE: &str = "RootWebArea";
const DEEPEST: usize = 200;
const KEPT: usize = 256;

#[derive(Clone, Copy, PartialEq, Debug)]
pub struct Video {
    pub id: usize,
    pub window: isize,
    pub video: Area,
    pub player: Area,
}

pub enum Ask {
    Scan(Vec<isize>),
    Follow(usize, u32),
    Rest,
}

pub enum Answer {
    Videos(Vec<Video>),
    Sight(u32, Sight, Instant),
}

pub struct Browser {
    asks: Sender<Ask>,
    pub answers: Receiver<Answer>,
}

impl Browser {
    pub fn start(main: HWND, message: u32) -> Browser {
        let (asks, inbox) = channel();
        let (outbox, answers) = channel();
        let main = main.0 as isize;
        thread::spawn(move || {
            unsafe {
                let _ = CoInitializeEx(None, COINIT_MULTITHREADED);
            }
            let Ok(reader) = Reader::new() else { return };
            let send = |answer| {
                if outbox.send(answer).is_ok() {
                    unsafe {
                        let _ = PostMessageW(Some(HWND(main as *mut _)), message, WPARAM(0), LPARAM(0));
                    }
                }
            };
            work(reader, inbox, send);
        });
        Browser { asks, answers }
    }

    pub fn ask(&self, ask: Ask) {
        let _ = self.asks.send(ask);
    }
}

fn work(reader: Reader, inbox: Receiver<Ask>, send: impl Fn(Answer)) {
    let mut windows: Vec<isize> = Vec::new();
    let mut found: Vec<Found> = Vec::new();
    let mut followed: Option<(u32, Followed)> = None;
    let mut count = 0;
    loop {
        let ask = if windows.is_empty() && followed.is_none() {
            inbox.recv().map_err(|_| RecvTimeoutError::Disconnected)
        } else {
            inbox.recv_timeout(PACE)
        };
        match ask {
            Ok(Ask::Scan(next)) => {
                windows = next;
                if windows.is_empty() {
                    found.clear();
                }
            }
            Ok(Ask::Follow(id, turn)) => {
                let chosen = found.iter().find(|found| found.id == id);
                followed = chosen.and_then(|found| Some((turn, reader.follow(found).ok()?)));
                if followed.is_none() {
                    send(Answer::Sight(turn, Sight::Lost, Instant::now()));
                }
            }
            Ok(Ask::Rest) => followed = None,
            Err(RecvTimeoutError::Timeout) => {}
            Err(RecvTimeoutError::Disconnected) => return,
        }
        if !windows.is_empty() {
            let mut videos = Vec::new();
            for window in &windows {
                for next in reader.scan(*window).unwrap_or_default() {
                    videos.push(Video { id: count, window: next.window, video: next.video, player: next.player });
                    found.push(Found { id: count, ..next });
                    count += 1;
                }
            }
            found.drain(..found.len().saturating_sub(KEPT.max(videos.len())));
            send(Answer::Videos(videos));
        }
        if let Some((turn, current)) = followed.as_mut() {
            let asked = Instant::now();
            send(Answer::Sight(*turn, reader.look(current), asked));
        }
    }
}

struct Found {
    id: usize,
    window: isize,
    element: IUIAutomationElement,
    video: Area,
    player: Area,
}

struct Followed {
    window: isize,
    element: IUIAutomationElement,
    page: IUIAutomationElement,
    address: String,
    player: Area,
}

struct Reader {
    automation: IUIAutomation,
    walker: IUIAutomationTreeWalker,
    names: IUIAutomationCondition,
    cache: IUIAutomationCacheRequest,
}

impl Reader {
    fn new() -> Result<Reader> {
        unsafe {
            let automation: IUIAutomation = CoCreateInstance(&CUIAutomation8, None, CLSCTX_INPROC_SERVER)?;
            if let Ok(limits) = automation.cast::<IUIAutomation2>() {
                let _ = limits.SetConnectionTimeout(500);
                let _ = limits.SetTransactionTimeout(500);
            }
            let flags = PropertyConditionFlags(PropertyConditionFlags_IgnoreCase.0 | PropertyConditionFlags_MatchSubstring.0);
            let mut names = Vec::new();
            for property in [UIA_AutomationIdPropertyId, UIA_ClassNamePropertyId] {
                for word in ["video", "player"] {
                    names.push(Some(automation.CreatePropertyConditionEx(property, &VARIANT::from(BSTR::from(word)), flags)?));
                }
            }
            let cache = automation.CreateCacheRequest()?;
            cache.AddProperty(UIA_BoundingRectanglePropertyId)?;
            Ok(Reader { walker: automation.ControlViewWalker()?, names: automation.CreateOrConditionFromNativeArray(&names)?, cache, automation })
        }
    }

    fn scan(&self, window: isize) -> Result<Vec<Found>> {
        unsafe {
            let root = self.automation.ElementFromHandle(HWND(window as *mut _))?;
            let named = root.FindAllBuildCache(TreeScope_Descendants, &self.names, &self.cache)?;
            let mut elements = Vec::new();
            for index in 0..named.Length()? {
                let element = named.GetElement(index)?;
                let area = target::area(element.CachedBoundingRectangle()?);
                if shape::is_video(area) {
                    elements.push((element, area));
                }
            }
            Ok(elements
                .iter()
                .filter_map(|(_, video)| {
                    let outer = elements.iter().filter(|(_, area)| shape::is_player(*area, *video)).max_by_key(|(_, area)| area.size())?;
                    Some(Found { id: 0, window, element: outer.0.clone(), video: *video, player: outer.1 })
                })
                .collect())
        }
    }

    fn follow(&self, found: &Found) -> Result<Followed> {
        let page = self.page(&found.element)?;
        let address = address(&page);
        Ok(Followed { window: found.window, element: found.element.clone(), page, address, player: found.player })
    }

    fn page(&self, element: &IUIAutomationElement) -> Result<IUIAutomationElement> {
        let mut page = None;
        let mut current = element.clone();
        for _ in 0..DEEPEST {
            if unsafe { current.CurrentAutomationId() }? == PAGE {
                page = Some(current.clone());
            }
            match unsafe { self.walker.GetParentElement(&current) } {
                Ok(parent) => current = parent,
                Err(_) => break,
            }
        }
        page.ok_or_else(|| GONE.into())
    }

    fn look(&self, followed: &mut Followed) -> Sight {
        let sight = self.sight(followed).unwrap_or_else(|error| if error.code() == GONE { Sight::Lost } else { Sight::Unsure });
        if sight != Sight::Lost {
            return sight;
        }
        match self.again(followed) {
            Some(next) => {
                *followed = next;
                self.sight(followed).unwrap_or(Sight::Unsure)
            }
            None => Sight::Lost,
        }
    }

    fn sight(&self, followed: &mut Followed) -> Result<Sight> {
        let window = target::frame(HWND(followed.window as *mut _));
        if !self.is_in(&followed.page, followed.window)? {
            return Ok(Sight::Elsewhere);
        }
        let player = target::area(unsafe { followed.element.CurrentBoundingRectangle() }?);
        let address = address(&followed.page);
        if !self.is_in(&followed.page, followed.window)? {
            return Ok(Sight::Elsewhere);
        }
        if target::frame(HWND(followed.window as *mut _)) != window {
            return Ok(Sight::Unsure);
        }
        if player.w < 40 || player.h < 40 {
            return Ok(Sight::Lost);
        }
        followed.player = player;
        if !address.is_empty() {
            followed.address = address;
        }
        Ok(Sight::Shown { video: player, window })
    }

    fn again(&self, followed: &Followed) -> Option<Followed> {
        let near = |a: i32, b: i32| (a - b).abs() < 4;
        self.scan(followed.window)
            .ok()?
            .iter()
            .filter(|found| near(found.player.w, followed.player.w) && near(found.player.h, followed.player.h))
            .filter_map(|found| self.follow(found).ok())
            .filter(|next| !next.address.is_empty() && next.address == followed.address)
            .min_by_key(|next| (next.player.x - followed.player.x).abs() + (next.player.y - followed.player.y).abs())
    }

    fn is_in(&self, page: &IUIAutomationElement, window: isize) -> Result<bool> {
        let mut current = page.clone();
        unsafe { page.CurrentControlType() }?;
        for _ in 0..DEEPEST {
            match unsafe { self.walker.GetParentElement(&current) } {
                Ok(parent) => current = parent,
                Err(error) if error.code().is_ok() => return Ok(false),
                Err(error) => return Err(error),
            }
            if unsafe { current.CurrentNativeWindowHandle() }?.0 as isize == window {
                return Ok(true);
            }
        }
        Ok(false)
    }
}

fn address(page: &IUIAutomationElement) -> String {
    unsafe {
        page.GetCurrentPatternAs::<IUIAutomationValuePattern>(UIA_ValuePatternId)
            .and_then(|pattern| pattern.CurrentValue())
            .map(|value| value.to_string())
            .unwrap_or_default()
    }
}
