use std::{env, fs, path::Path};

fn main() {
    println!("cargo:rerun-if-changed=assets");
    println!("cargo:rerun-if-changed=build.rs");
    if env::var("CARGO_CFG_TARGET_OS").as_deref() != Ok("windows") {
        return;
    }
    let icon = fs::read("assets/app.ico").unwrap();
    let mut resources = Vec::new();
    push(&mut resources, 0, 0, &[]);
    let count = u16::from_le_bytes([icon[4], icon[5]]);
    let mut group = icon[..6].to_vec();
    for index in 0..count {
        let entry = &icon[6 + index as usize * 16..][..16];
        let size = u32::from_le_bytes(entry[8..12].try_into().unwrap()) as usize;
        let offset = u32::from_le_bytes(entry[12..16].try_into().unwrap()) as usize;
        push(&mut resources, 3, index + 1, &icon[offset..offset + size]);
        group.extend_from_slice(&entry[..12]);
        group.extend_from_slice(&(index + 1).to_le_bytes());
    }
    push(&mut resources, 14, 1, &group);
    push(&mut resources, 16, 1, &version());
    push(&mut resources, 24, 1, &fs::read("assets/app.manifest").unwrap());
    let path = Path::new(&env::var("OUT_DIR").unwrap()).join("app.res");
    fs::write(&path, resources).unwrap();
    println!("cargo:rustc-link-arg-bins={}", path.display());
}

fn push(out: &mut Vec<u8>, kind: u16, id: u16, data: &[u8]) {
    out.extend_from_slice(&(data.len() as u32).to_le_bytes());
    out.extend_from_slice(&32u32.to_le_bytes());
    for value in [0xFFFF_u16, kind, 0xFFFF, id, 0, 0, if kind == 0 { 0 } else { 0x1010 }, if kind == 0 { 0 } else { 0x0409 }, 0, 0, 0, 0] {
        out.extend_from_slice(&value.to_le_bytes());
    }
    out.extend_from_slice(data);
    align(out);
}

fn align(out: &mut Vec<u8>) {
    while !out.len().is_multiple_of(4) {
        out.push(0);
    }
}

fn block(key: &str, value: &[u8], value_length: u16, text: bool, children: &[Vec<u8>]) -> Vec<u8> {
    let mut out = vec![0, 0];
    out.extend_from_slice(&value_length.to_le_bytes());
    out.extend_from_slice(&(text as u16).to_le_bytes());
    out.extend(wide(key));
    align(&mut out);
    out.extend_from_slice(value);
    for child in children {
        align(&mut out);
        out.extend_from_slice(child);
    }
    let length = (out.len() as u16).to_le_bytes();
    out[..2].copy_from_slice(&length);
    out
}

fn wide(text: &str) -> Vec<u8> {
    text.encode_utf16().chain([0]).flat_map(u16::to_le_bytes).collect()
}

fn version() -> Vec<u8> {
    let text = env::var("CARGO_PKG_VERSION").unwrap();
    let parts: Vec<u32> = text.split('.').map(|part| part.parse().unwrap()).collect();
    let (high, low) = (parts[0] << 16 | parts[1], parts[2] << 16);
    let fixed: Vec<u8> = [0xFEEF04BD, 0x10000, high, low, high, low, 0x3F, 0, 0x40004, 1, 0, 0, 0]
        .iter()
        .flat_map(|value: &u32| value.to_le_bytes())
        .collect();
    let strings: Vec<Vec<u8>> = [
        ("FileDescription", "FloatPeg"),
        ("FileVersion", &text),
        ("InternalName", "FloatPeg"),
        ("LegalCopyright", "MIT License"),
        ("OriginalFilename", "FloatPeg.exe"),
        ("ProductName", "FloatPeg"),
        ("ProductVersion", &text),
    ]
    .iter()
    .map(|(key, value)| block(key, &wide(value), value.encode_utf16().count() as u16 + 1, true, &[]))
    .collect();
    let table = block("040904B0", &[], 0, true, &strings);
    let info = block("StringFileInfo", &[], 0, true, &[table]);
    let translation = block("Translation", &[0x09, 0x04, 0xB0, 0x04], 4, false, &[]);
    let vars = block("VarFileInfo", &[], 0, true, &[translation]);
    block("VS_VERSION_INFO", &fixed, fixed.len() as u16, false, &[info, vars])
}
