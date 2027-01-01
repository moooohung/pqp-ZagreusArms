//! Hades II `.gpk` container: `u32 version, u32 count`, then per entry
//! `u8 name_len, name, i32 packed_len, lz4 block`.
use anyhow::{Context, Result, ensure};
use std::path::Path;

/// The engine and Hell2Modding both decompress into a buffer of this size.
const MAX_ENTRY: usize = 0x120_0000;

pub struct Entry {
    pub name: String,
    pub data: Vec<u8>,
}

pub struct Gpk {
    pub version: u32,
    pub entries: Vec<Entry>,
}

pub fn read(path: &Path) -> Result<Gpk> {
    let raw = std::fs::read(path).with_context(|| path.display().to_string())?;
    let mut at = 0usize;
    let mut take = |n: usize| -> Result<&[u8]> {
        let part = raw.get(at..at + n).context("truncated gpk")?;
        at += n;
        Ok(part)
    };
    let version = u32::from_le_bytes(take(4)?.try_into()?);
    let count = u32::from_le_bytes(take(4)?.try_into()?);
    let mut entries = Vec::new();
    for _ in 0..count {
        let name_len = take(1)?[0] as usize;
        let name = String::from_utf8(take(name_len)?.to_vec())?;
        let size = u32::from_le_bytes(take(4)?.try_into()?) as usize;
        let mut data = vec![0u8; MAX_ENTRY];
        let n = lz4_flex::block::decompress_into(take(size)?, &mut data)
            .with_context(|| format!("lz4 {name}"))?;
        data.truncate(n);
        entries.push(Entry { name, data });
    }
    Ok(Gpk { version, entries })
}

pub fn write(path: &Path, gpk: &Gpk) -> Result<()> {
    let mut out = Vec::new();
    out.extend(gpk.version.to_le_bytes());
    out.extend((gpk.entries.len() as u32).to_le_bytes());
    for e in &gpk.entries {
        ensure!(e.data.len() <= MAX_ENTRY, "{} is larger than the engine buffer", e.name);
        out.push(u8::try_from(e.name.len()).context("entry name too long")?);
        out.extend(e.name.as_bytes());
        let packed = lz4_flex::block::compress(&e.data);
        out.extend((packed.len() as u32).to_le_bytes());
        out.extend(packed);
    }
    std::fs::write(path, out).with_context(|| path.display().to_string())
}
