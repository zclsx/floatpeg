use windows::core::{w, PCWSTR};
use windows::Win32::UI::Input::KeyboardAndMouse::*;

#[derive(Clone, Copy, PartialEq, Debug)]
pub enum Slot {
    Pin,
    Pick,
    Hide,
}

impl Slot {
    pub const ALL: [Slot; 3] = [Slot::Pin, Slot::Pick, Slot::Hide];

    pub fn standard(self) -> Shortcut {
        match self {
            Slot::Pin => Shortcut::PIN,
            Slot::Pick => Shortcut::PICK,
            Slot::Hide => Shortcut::HIDE,
        }
    }

    pub fn setting(self) -> PCWSTR {
        match self {
            Slot::Pin => w!("PinShortcut"),
            Slot::Pick => w!("PickShortcut"),
            Slot::Hide => w!("HideShortcut"),
        }
    }

    pub fn title(self) -> &'static str {
        match self {
            Slot::Pin => "settings.pin",
            Slot::Pick => "settings.pick",
            Slot::Hide => "settings.hide",
        }
    }
}

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub struct Shortcut {
    pub modifiers: u32,
    pub key: u32,
}

impl Shortcut {
    pub const PIN: Shortcut = Shortcut { modifiers: MOD_CONTROL.0 | MOD_ALT.0, key: b'T' as u32 };
    pub const PICK: Shortcut = Shortcut { modifiers: MOD_CONTROL.0 | MOD_ALT.0, key: b'P' as u32 };
    pub const HIDE: Shortcut = Shortcut { modifiers: MOD_CONTROL.0 | MOD_ALT.0, key: b'H' as u32 };

    pub fn pack(self) -> u32 {
        self.modifiers << 16 | self.key
    }

    pub fn unpack(value: u32) -> Option<Shortcut> {
        Self::new(value >> 16, value & 0xFFFF)
    }

    pub fn new(modifiers: u32, key: u32) -> Option<Shortcut> {
        let modifiers = modifiers & (MOD_CONTROL.0 | MOD_ALT.0 | MOD_SHIFT.0 | MOD_WIN.0);
        let strong = modifiers & (MOD_CONTROL.0 | MOD_ALT.0 | MOD_WIN.0) != 0;
        (strong && !Self::is_modifier(key) && key > 0x07 && key < 0xFF).then_some(Shortcut { modifiers, key })
    }

    pub fn is_modifier(key: u32) -> bool {
        matches!(key, 0x10..=0x12 | 0x5B | 0x5C | 0xA0..=0xA5)
    }

    pub fn held_modifiers() -> u32 {
        let down = |key: VIRTUAL_KEY| unsafe { GetKeyState(key.0 as i32) } < 0;
        let mut modifiers = 0;
        for (held, flag) in [
            (down(VK_CONTROL), MOD_CONTROL),
            (down(VK_MENU), MOD_ALT),
            (down(VK_SHIFT), MOD_SHIFT),
            (down(VK_LWIN) || down(VK_RWIN), MOD_WIN),
        ] {
            if held {
                modifiers |= flag.0;
            }
        }
        modifiers
    }

    pub fn label(self) -> String {
        let mut parts: Vec<String> = [(MOD_CONTROL, "Ctrl"), (MOD_WIN, "Win"), (MOD_ALT, "Alt"), (MOD_SHIFT, "Shift")]
            .into_iter()
            .filter(|(flag, _)| self.modifiers & flag.0 != 0)
            .map(|(_, name)| name.to_string())
            .collect();
        parts.push(self.key_name());
        parts.join("+")
    }

    fn key_name(self) -> String {
        if let 0x30..=0x39 | 0x41..=0x5A = self.key {
            return (self.key as u8 as char).to_string();
        }
        if let 0x70..=0x87 = self.key {
            return format!("F{}", self.key - 0x6F);
        }
        let mut buffer = [0u16; 32];
        let extended = matches!(self.key, 0x21..=0x28 | 0x2D | 0x2E | 0x6F);
        let length = unsafe {
            let code = MapVirtualKeyW(self.key, MAPVK_VK_TO_VSC);
            GetKeyNameTextW((code << 16 | (extended as u32) << 24) as i32, &mut buffer)
        };
        if length > 0 {
            crate::wide_to_string(&buffer)
        } else {
            format!("0x{:02X}", self.key)
        }
    }
}
