use std::{cell::RefCell, collections::HashMap};
use windows::Win32::Globalization::GetUserDefaultUILanguage;

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Language {
    ZhHant,
    ZhHans,
    En,
}

impl Language {
    pub const ALL: [Language; 3] = [Language::ZhHant, Language::ZhHans, Language::En];

    pub fn code(self) -> &'static str {
        match self {
            Language::ZhHant => "zh-Hant",
            Language::ZhHans => "zh-Hans",
            Language::En => "en",
        }
    }

    pub fn name(self) -> &'static str {
        match self {
            Language::ZhHant => "繁體中文",
            Language::ZhHans => "简体中文",
            Language::En => "English",
        }
    }

    pub fn from_code(code: &str) -> Option<Language> {
        Self::ALL.into_iter().find(|language| language.code() == code)
    }

    pub fn from_system(id: u16) -> Language {
        match (id & 0x3FF, id >> 10) {
            (0x04, 0x01 | 0x03 | 0x05 | 0x1F) => Language::ZhHant,
            (0x04, _) => Language::ZhHans,
            _ => Language::En,
        }
    }

    fn sources(self) -> [&'static str; 2] {
        match self {
            Language::ZhHant => [
                include_str!("../../mac/Resources/zh-Hant.lproj/Localizable.strings"),
                include_str!("../strings/zh-Hant.strings"),
            ],
            Language::ZhHans => [
                include_str!("../../mac/Resources/zh-Hans.lproj/Localizable.strings"),
                include_str!("../strings/zh-Hans.strings"),
            ],
            Language::En => [
                include_str!("../../mac/Resources/en.lproj/Localizable.strings"),
                include_str!("../strings/en.strings"),
            ],
        }
    }
}

thread_local! {
    static CURRENT: RefCell<(Language, HashMap<String, String>)> = RefCell::new((Language::En, table(Language::En)));
}

pub fn use_language(choice: Option<Language>) {
    let language = choice.unwrap_or_else(|| Language::from_system(unsafe { GetUserDefaultUILanguage() }));
    CURRENT.with(|current| *current.borrow_mut() = (language, table(language)));
}

pub fn current() -> Language {
    CURRENT.with(|current| current.borrow().0)
}

pub fn tr(key: &str) -> String {
    CURRENT.with(|current| current.borrow().1.get(key).cloned().unwrap_or_else(|| key.to_string()))
}

pub fn tr_with(key: &str, value: &str) -> String {
    tr(key).replace("%@", value).replace("%d", value)
}

pub fn table(language: Language) -> HashMap<String, String> {
    language.sources().into_iter().flat_map(str::lines).filter_map(parse).collect()
}

fn parse(line: &str) -> Option<(String, String)> {
    let (key, value) = line.trim().strip_suffix(';')?.split_once(" = ")?;
    let value = value.trim().strip_prefix('"')?.strip_suffix('"')?;
    Some((key.trim_matches('"').to_string(), value.replace("\\n", "\n").replace("\\\"", "\"")))
}
