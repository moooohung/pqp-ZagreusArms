//! Reader and writer for Hades II `.pkg` and `.pkg_manifest` texture packages.
//!
//! Binary format ported from deppth2 ([https://github.com/SGG-Modding/deppth](https://github.com/SGG-Modding/deppth)):
//! MIT License
//!
//! Copyright (c) 2020 quaerus
//!
//! Permission is hereby granted, free of charge, to any person obtaining a copy
//! of this software and associated documentation files (the "Software"), to deal
//! in the Software without restriction, including without limitation the rights
//! to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
//! copies of the Software, and to permit persons to whom the Software is
//! furnished to do so, subject to the following conditions:
//!
//! The above copyright notice and this permission notice shall be included in all
//! copies or substantial portions of the Software.
//!
//! THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
//! IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
//! FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
//! AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
//! LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
//! OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
//! SOFTWARE.

use crate::Style;
use anyhow::{Context, Result, bail, ensure};
use image::{Rgba, RgbaImage, imageops};
use regex::Regex;
use std::collections::{BTreeMap, BTreeSet, HashMap};
use std::io::Write;
use std::path::Path;
use texture_compressor::{Effort, Format as TcFormat, ImageView, Settings, encode as tc_encode};

const CHUNK_SIZE: usize = 0x200_0000;
const PACKAGE_VERSION_HADES: u8 = 7;
const COMPRESSOR_UNCOMPRESSED: u8 = 0x00;
const COMPRESSOR_LZ4: u8 = 0x20;
const ENTRY_TEXTURE: u8 = 0xAD;
const ENTRY_INCLUDE: u8 = 0xCC;
const ENTRY_ATLAS: u8 = 0xDE;
const ENTRY_BINK_ATLAS: u8 = 0xEE;
const ENTRY_END_CHUNK: u8 = 0xBE;
const ENTRY_END_FILE: u8 = 0xFF;
const ATLAS_MAGIC: u32 = 0x7FB1_776B;
const SHEET_MAX: u32 = 2048;
const MODEL_MIPS: u32 = 6;

#[derive(Clone, Debug)]
pub struct Rect {
    pub x: i32,
    pub y: i32,
    pub width: i32,
    pub height: i32,
}

#[derive(Clone, Debug)]
pub struct Pt {
    pub x: i32,
    pub y: i32,
}

#[derive(Clone, Debug)]
pub struct ScaleRatio {
    pub x: f32,
    pub y: f32,
}

#[derive(Clone, Debug)]
pub struct SubAtlas {
    pub name: String,
    pub rect: Rect,
    pub top_left: Pt,
    pub original_size: Pt,
    pub scale_ratio: ScaleRatio,
    pub is_multi: bool,
    pub is_mip: bool,
    pub is_alpha8: bool,
    pub hull: Vec<Pt>,
}

#[derive(Clone, Debug)]
pub struct Atlas {
    pub version: i32,
    pub name: String,
    pub sub_atlases: Vec<SubAtlas>,
}

#[derive(Clone, Debug)]
pub struct Sprite {
    pub atlas_version: i32,
    pub sub: SubAtlas,
    pub image: RgbaImage,
}

struct Reader<'a> {
    data: &'a [u8],
    pos: usize,
}

impl<'a> Reader<'a> {
    fn new(data: &'a [u8]) -> Self {
        Self { data, pos: 0 }
    }

    fn is_eof(&self) -> bool {
        self.pos >= self.data.len()
    }

    fn take(&mut self, n: usize) -> Result<&'a [u8]> {
        let end = self.pos.checked_add(n).context("offset overflow")?;
        let slice = self.data.get(self.pos..end).context("truncated package data")?;
        self.pos = end;
        Ok(slice)
    }

    fn u8(&mut self) -> Result<u8> {
        Ok(self.take(1)?[0])
    }

    fn i32_be(&mut self) -> Result<i32> {
        Ok(i32::from_be_bytes(self.take(4)?.try_into()?))
    }

    fn u32_be(&mut self) -> Result<u32> {
        Ok(u32::from_be_bytes(self.take(4)?.try_into()?))
    }

    fn f32_be(&mut self) -> Result<f32> {
        Ok(f32::from_be_bytes(self.take(4)?.try_into()?))
    }

    fn string(&mut self) -> Result<String> {
        let len = self.u8()? as usize;
        Ok(String::from_utf8_lossy(self.take(len)?).into_owned())
    }

}

fn read_chunks(path: &Path) -> Result<(u8, Vec<u8>)> {
    let raw = std::fs::read(path).with_context(|| path.display().to_string())?;
    ensure!(raw.len() >= 4, "package too short: {}", path.display());
    let compressor = raw[0];
    let version = raw[3];
    let mut r = Reader::new(&raw[4..]);
    let mut stream = Vec::new();
    let mut first = true;
    while !r.is_eof() {
        let chunk_size = if first { CHUNK_SIZE - 4 } else { CHUNK_SIZE };
        first = false;
        match compressor {
            COMPRESSOR_UNCOMPRESSED => {
                let avail = r.data.len() - r.pos;
                let take = avail.min(chunk_size);
                stream.extend_from_slice(r.take(take)?);
            }
            COMPRESSOR_LZ4 => {
                let flag = r.u8()?;
                if flag != 0 {
                    let comp_len = r.i32_be()? as usize;
                    let comp = r.take(comp_len)?;
                    let mut dec = vec![0u8; chunk_size];
                    let n = lz4_flex::block::decompress_into(comp, &mut dec)
                        .with_context(|| format!("lz4 decompress {}", path.display()))?;
                    dec[n..].fill(0);
                    stream.extend_from_slice(&dec);
                } else {
                    let avail = r.data.len() - r.pos;
                    let take = avail.min(chunk_size);
                    stream.extend_from_slice(r.take(take)?);
                }
            }
            other => bail!("unsupported package compressor 0x{other:02x} in {}", path.display()),
        }
    }
    Ok((version, stream))
}

fn write_string(out: &mut Vec<u8>, s: &str) -> Result<()> {
    ensure!(s.len() <= 255, "string too long for package: {s}");
    out.push(s.len() as u8);
    out.extend_from_slice(s.as_bytes());
    Ok(())
}

fn read_atlas(r: &mut Reader<'_>, is_manifest: bool) -> Result<Atlas> {
    let _ignored_size = r.i32_be()?;
    let mut version = 0i32;
    let mut count = r.u32_be()?;
    if count == ATLAS_MAGIC {
        version = r.i32_be()?;
        count = r.u32_be()?;
    }
    let mut sub_atlases = Vec::with_capacity(count as usize);
    for _ in 0..count {
        let name = r.string()?;
        let rect = Rect { x: r.i32_be()?, y: r.i32_be()?, width: r.i32_be()?, height: r.i32_be()? };
        let top_left = Pt { x: r.i32_be()?, y: r.i32_be()? };
        let original_size = Pt { x: r.i32_be()?, y: r.i32_be()? };
        let scale_ratio = ScaleRatio { x: r.f32_be()?, y: r.f32_be()? };
        let mut is_multi = false;
        let mut is_mip = false;
        let mut is_alpha8 = false;
        if version > 0 {
            let flags = r.u8()?;
            if version > 1 {
                is_multi = (flags & 1) != 0;
                is_mip = (flags & 2) != 0;
                if version > 3 {
                    is_alpha8 = (flags & 4) != 0;
                }
            }
        }
        let mut hull = Vec::new();
        if version > 2 {
            let hull_count = r.i32_be()? as usize;
            hull.reserve(hull_count);
            for _ in 0..hull_count {
                hull.push(Pt { x: r.i32_be()?, y: r.i32_be()? });
            }
        }
        sub_atlases.push(SubAtlas {
            name,
            rect,
            top_left,
            original_size,
            scale_ratio,
            is_multi,
            is_mip,
            is_alpha8,
            hull,
        });
    }
    let marker = r.u8()?;
    let name = if marker == 221 || is_manifest {
        r.string()?
    } else {
        let tex_name = r.string()?;
        let size = r.i32_be()? as usize;
        let _ = r.take(size)?;
        tex_name
    };
    Ok(Atlas { version, name, sub_atlases })
}

fn write_atlas_entry(out: &mut Vec<u8>, atlas: &Atlas) -> Result<()> {
    let mut body = Vec::new();
    body.extend_from_slice(&ATLAS_MAGIC.to_be_bytes());
    body.extend_from_slice(&atlas.version.to_be_bytes());
    body.extend_from_slice(&(atlas.sub_atlases.len() as i32).to_be_bytes());
    for s in &atlas.sub_atlases {
        write_string(&mut body, &s.name)?;
        body.extend_from_slice(&s.rect.x.to_be_bytes());
        body.extend_from_slice(&s.rect.y.to_be_bytes());
        body.extend_from_slice(&s.rect.width.to_be_bytes());
        body.extend_from_slice(&s.rect.height.to_be_bytes());
        body.extend_from_slice(&s.top_left.x.to_be_bytes());
        body.extend_from_slice(&s.top_left.y.to_be_bytes());
        body.extend_from_slice(&s.original_size.x.to_be_bytes());
        body.extend_from_slice(&s.original_size.y.to_be_bytes());
        body.extend_from_slice(&s.scale_ratio.x.to_be_bytes());
        body.extend_from_slice(&s.scale_ratio.y.to_be_bytes());
        if atlas.version > 0 {
            let mut flags = 0u8;
            if s.is_multi {
                flags |= 1;
            }
            if s.is_mip {
                flags |= 2;
            }
            if s.is_alpha8 {
                flags |= 4;
            }
            body.push(flags);
        }
        if atlas.version > 2 {
            body.extend_from_slice(&(s.hull.len() as i32).to_be_bytes());
            for p in &s.hull {
                body.extend_from_slice(&p.x.to_be_bytes());
                body.extend_from_slice(&p.y.to_be_bytes());
            }
        }
    }
    body.push(221);
    write_string(&mut body, &atlas.name)?;
    out.push(ENTRY_ATLAS);
    out.extend_from_slice(&((body.len() as i32) - 35).to_be_bytes());
    out.extend_from_slice(&body);
    Ok(())
}

fn read_manifest(path: &Path) -> Result<HashMap<String, Atlas>> {
    let mut map = HashMap::new();
    if !path.exists() {
        return Ok(map);
    }
    let (_, data) = read_chunks(path)?;
    let mut r = Reader::new(&data);
    while !r.is_eof() {
        let ty = r.u8()?;
        match ty {
            ENTRY_END_CHUNK | 0 => continue,
            ENTRY_END_FILE => break,
            ENTRY_ATLAS => {
                let atlas = read_atlas(&mut r, true)?;
                map.insert(atlas.name.clone(), atlas);
            }
            ENTRY_BINK_ATLAS => {
                let _size = r.i32_be()?;
                let version = r.i32_be()?;
                let _name = r.string()?;
                let _w = r.i32_be()?;
                let _h = r.i32_be()?;
                if version > 1 {
                    let _ox = r.i32_be()?;
                    let _oy = r.i32_be()?;
                    if version > 2 {
                        let _sc = r.f32_be()?;
                    }
                }
            }
            ENTRY_INCLUDE => {
                let _name = r.string()?;
            }
            other => bail!("unexpected manifest entry 0x{other:02x} in {}", path.display()),
        }
    }
    Ok(map)
}


fn encode_bc7_xnb(image: &RgbaImage, mip_count: u32) -> Result<Vec<u8>> {
    let width = image.width();
    let height = image.height();
    let settings = Settings::new(TcFormat::Bc7, Effort::Fast);
    let mut payload = Vec::new();
    let mut current = image.clone();
    for level in 0..mip_count {
        let w = current.width().max(1);
        let h = current.height().max(1);
        let view = ImageView::rgba8(current.as_raw(), w, h, w as usize * 4)
            .map_err(|e| anyhow::anyhow!("bc7 view level {level}: {e:?}"))?;
        let blocks = tc_encode(view, &settings)
            .map_err(|e| anyhow::anyhow!("bc7 encode level {level}: {e:?}"))?;
        payload.extend_from_slice(&blocks);
        if level + 1 < mip_count {
            let nw = (w / 2).max(1);
            let nh = (h / 2).max(1);
            current = imageops::resize(&current, nw, nh, imageops::FilterType::Triangle);
        }
    }
    let mut inner = Vec::with_capacity(16 + payload.len());
    inner.extend_from_slice(&28i32.to_le_bytes());
    inner.extend_from_slice(&width.to_le_bytes());
    inner.extend_from_slice(&height.to_le_bytes());
    inner.extend_from_slice(&mip_count.to_le_bytes());
    inner.extend_from_slice(&(payload.len() as u32).to_le_bytes());
    inner.extend_from_slice(&payload);
    let mut xnb = Vec::with_capacity(10 + inner.len());
    xnb.extend_from_slice(b"XNBw");
    xnb.push(6);
    xnb.push(0);
    xnb.extend_from_slice(&((inner.len() + 10) as u32).to_le_bytes());
    xnb.extend_from_slice(&inner);
    Ok(xnb)
}

fn write_texture_entry(out: &mut Vec<u8>, name: &str, xnb: &[u8]) -> Result<()> {
    out.push(ENTRY_TEXTURE);
    write_string(out, name)?;
    out.extend_from_slice(&(xnb.len() as i32).to_be_bytes());
    out.extend_from_slice(xnb);
    Ok(())
}

struct PackageWriter {
    file: std::fs::File,
    compressor: u8,
    chunk: Vec<u8>,
    first: bool,
}

impl PackageWriter {
    fn create(path: &Path, compressor: u8) -> Result<Self> {
        let mut file = std::fs::File::create(path).with_context(|| path.display().to_string())?;
        file.write_all(&[compressor, 0, 0, PACKAGE_VERSION_HADES])?;
        Ok(Self {
            file,
            compressor,
            chunk: Vec::with_capacity(CHUNK_SIZE),
            first: true,
        })
    }

    fn capacity(&self) -> usize {
        if self.first { CHUNK_SIZE - 4 } else { CHUNK_SIZE }
    }

    fn write_entry(&mut self, entry: &[u8]) -> Result<()> {
        ensure!(entry.len() <= CHUNK_SIZE, "entry too large ({} bytes)", entry.len());
        if entry.len() + 1 > self.capacity() - self.chunk.len() {
            self.flush_chunk(false)?;
        }
        self.chunk.extend_from_slice(entry);
        Ok(())
    }

    fn flush_chunk(&mut self, closing: bool) -> Result<()> {
        let cap = self.capacity();
        self.chunk.push(if closing { ENTRY_END_FILE } else { ENTRY_END_CHUNK });
        if self.compressor == COMPRESSOR_LZ4 {
            let mut padded = std::mem::take(&mut self.chunk);
            padded.resize(cap, 0);
            let comp = lz4_flex::block::compress(&padded);
            self.file.write_all(&[1])?;
            self.file.write_all(&(comp.len() as i32).to_be_bytes())?;
            self.file.write_all(&comp)?;
        } else {
            self.file.write_all(&self.chunk)?;
            self.chunk.clear();
        }
        self.first = false;
        Ok(())
    }

    fn finish(mut self) -> Result<()> {
        self.flush_chunk(true)?;
        self.file.flush()?;
        Ok(())
    }
}


fn frames_regex(paths: &[String]) -> Result<Regex> {
    let inner = paths.iter().map(|p| regex::escape(p)).collect::<Vec<_>>().join("|");
    Regex::new(&format!(r"^(?:{inner})(?:\d{{4}})?$")).context("frames regex")
}

struct Placement<'a> {
    x: u32,
    y: u32,
    sprite: &'a Sprite,
}

fn shelf_pack(sprites: &BTreeMap<String, Sprite>) -> Vec<Vec<Placement<'_>>> {
    let mut sorted: Vec<(&String, &Sprite)> = sprites.iter().collect();
    sorted.sort_by(|a, b| b.1.image.height().cmp(&a.1.image.height()).then_with(|| a.0.cmp(b.0)));
    let mut pages = Vec::new();
    let mut page = Vec::new();
    let (mut x, mut y, mut row) = (0u32, 0u32, 0u32);
    for (_, sprite) in sorted {
        let (w, h) = (sprite.image.width(), sprite.image.height());
        if x + w > SHEET_MAX {
            x = 0;
            y += row + 2;
            row = 0;
        }
        if y + h > SHEET_MAX {
            pages.push(page);
            page = Vec::new();
            x = 0;
            y = 0;
            row = 0;
        }
        page.push(Placement { x, y, sprite });
        x += w + 2;
        row = row.max(h);
    }
    if !page.is_empty() {
        pages.push(page);
    }
    pages
}

fn align4(n: u32) -> u32 {
    n.div_ceil(4) * 4
}

fn write_package(
    out: &Path,
    guid: &str,
    name: &str,
    sprites: &BTreeMap<String, Sprite>,
    plain: &[(String, RgbaImage)],
) -> Result<()> {
    let target = out.join(format!("{guid}-{name}.pkg"));
    let manifest_target = out.join(format!("{guid}-{name}.pkg_manifest"));
    let mut pkg_writer = PackageWriter::create(&target, COMPRESSOR_LZ4)?;
    let mut manifest_writer = PackageWriter::create(&manifest_target, COMPRESSOR_UNCOMPRESSED)?;
    let pages = shelf_pack(sprites);
    for (i, page) in pages.iter().enumerate() {
        let max_w = page.iter().map(|p| p.x + p.sprite.image.width()).max().unwrap_or(0);
        let max_h = page.iter().map(|p| p.y + p.sprite.image.height()).max().unwrap_or(0);
        let sheet_w = align4(max_w);
        let sheet_h = align4(max_h);
        let mut sheet = RgbaImage::from_pixel(sheet_w, sheet_h, Rgba([0, 0, 0, 0]));
        let mut sub_atlases = Vec::with_capacity(page.len());
        for p in page {
            imageops::overlay(&mut sheet, &p.sprite.image, p.x as i64, p.y as i64);
            let mut sub = p.sprite.sub.clone();
            sub.rect = Rect {
                x: p.x as i32,
                y: p.y as i32,
                width: p.sprite.image.width() as i32,
                height: p.sprite.image.height() as i32,
            };
            sub_atlases.push(sub);
        }
        let entry_name = format!("{guid}-{name}\\Sheet{i:02}");
        let xnb = encode_bc7_xnb(&sheet, 1)?;
        let mut tex_entry = Vec::new();
        write_texture_entry(&mut tex_entry, &entry_name, &xnb)?;
        pkg_writer.write_entry(&tex_entry)?;
        let atlas = Atlas {
            version: page[0].sprite.atlas_version,
            name: entry_name,
            sub_atlases,
        };
        let mut atlas_entry = Vec::new();
        write_atlas_entry(&mut atlas_entry, &atlas)?;
        manifest_writer.write_entry(&atlas_entry)?;
    }
    for (tex_name, img) in plain {
        let xnb = encode_bc7_xnb(img, MODEL_MIPS)?;
        let mut tex_entry = Vec::new();
        write_texture_entry(&mut tex_entry, tex_name, &xnb)?;
        pkg_writer.write_entry(&tex_entry)?;
    }
    pkg_writer.finish()?;
    manifest_writer.finish()?;
    // Hell2Modding stops the game on a manifest without the owner's guid, an empty one included.
    let atlases = read_manifest(&manifest_target)?;
    let stem = format!("{guid}-{name}");
    ensure!(!atlases.is_empty(), "{stem}.pkg_manifest has no entries");
    for entry in atlases.keys() {
        ensure!(entry.contains(&stem), "{stem}.pkg_manifest entry {entry} misses {stem}");
    }
    let mb = std::fs::metadata(&target)?.len() as f64 / 1e6;
    println!("{guid}-{name}.pkg: {} sprites, {} model textures, {mb:.1} MB", sprites.len(), plain.len());
    Ok(())
}

/// Own frames of the Melinoe style: `<dir>/<path>.png` is the frame `ZC\<path>`.
fn own_sprites(dir: &Path) -> Result<BTreeMap<String, Sprite>> {
    let mut found = BTreeMap::new();
    if !dir.is_dir() {
        return Ok(found);
    }
    let mut folders = vec![dir.to_path_buf()];
    while let Some(folder) = folders.pop() {
        for entry in std::fs::read_dir(&folder)? {
            let path = entry?.path();
            if path.is_dir() {
                folders.push(path);
            } else if path.extension().is_some_and(|e| e.eq_ignore_ascii_case("png")) {
                let relative = path.strip_prefix(dir)?.with_extension("");
                let parts: Vec<_> = relative.iter().map(|p| p.to_string_lossy()).collect();
                let name = format!("ZC\\{}", parts.join("\\"));
                let canvas = image::open(&path).with_context(|| path.display().to_string())?.to_rgba8();
                found.insert(name.clone(), trimmed(name, &canvas));
            }
        }
    }
    Ok(found)
}

/// A package sprite of a full canvas, cut to its visible pixels.
fn trimmed(name: String, canvas: &RgbaImage) -> Sprite {
    let (width, height) = canvas.dimensions();
    let (mut x0, mut y0, mut x1, mut y1) = (width, height, 0, 0);
    for (x, y, p) in canvas.enumerate_pixels() {
        if p.0[3] > 0 {
            (x0, y0, x1, y1) = (x0.min(x), y0.min(y), x1.max(x + 1), y1.max(y + 1));
        }
    }
    if x1 == 0 {
        (x0, y0, x1, y1) = (0, 0, 1, 1);
    }
    let (w, h) = (x1 - x0, y1 - y0);
    let (left, top) = (-(w as i32 / 2), -(h as i32 / 2));
    let (right, bottom) = (left + w as i32, top + h as i32);
    let sub = SubAtlas {
        name,
        rect: Rect { x: 0, y: 0, width: w as i32, height: h as i32 },
        top_left: Pt { x: x0 as i32, y: y0 as i32 },
        original_size: Pt { x: width as i32, y: height as i32 },
        scale_ratio: ScaleRatio { x: 1.0, y: 1.0 },
        is_multi: false,
        is_mip: false,
        is_alpha8: false,
        hull: [(right, top), (right, bottom), (left, bottom), (left, top)].map(|(x, y)| Pt { x, y }).to_vec(),
    };
    Sprite { atlas_version: 4, sub, image: imageops::crop_imm(canvas, x0, y0, w, h).to_image() }
}

fn remove_package(out: &Path, guid: &str, name: &str) -> Result<()> {
    for extension in ["pkg", "pkg_manifest"] {
        let path = out.join(format!("{guid}-{name}.{extension}"));
        if path.exists() {
            std::fs::remove_file(&path).with_context(|| path.display().to_string())?;
            println!("removed stale {guid}-{name}.{extension}");
        }
    }
    Ok(())
}

/// Pack the frames listed in `textures.json`, the aspect icons and the weapon colour textures.
/// Every picture comes from our own files: one without stops the build.
pub fn pack(style: &Style, out: &Path, guid: &str, only_arms: Option<&[String]>) -> Result<()> {
    let textures_path = out.join("textures.json");
    let textures: BTreeMap<String, Vec<String>> = serde_json::from_slice(
        &std::fs::read(&textures_path).with_context(|| textures_path.display().to_string())?,
    )?;
    let own = own_sprites(&style.own.join("sprites"))?;
    let mut used = BTreeSet::new();
    for arm in ["Sword", "Spear", "Shield", "Bow", "Fist", "Gun"] {
        if textures.get(arm).is_none_or(Vec::is_empty) {
            remove_package(out, guid, arm)?;
        }
    }
    for (arm, paths) in &textures {
        if let Some(filter) = only_arms
            && !filter.iter().any(|a| a.eq_ignore_ascii_case(arm))
        {
            continue;
        }
        if paths.is_empty() {
            continue;
        }
        let wanted = frames_regex(paths)?;
        let sprites: BTreeMap<String, Sprite> =
            own.iter().filter(|(name, _)| wanted.is_match(name)).map(|(n, s)| (n.clone(), s.clone())).collect();
        let mut missing = Vec::new();
        for path in paths {
            let single = frames_regex(std::slice::from_ref(path))?;
            if !sprites.keys().any(|n| single.is_match(n)) {
                missing.push(path);
            }
        }
        ensure!(missing.is_empty(), "{arm}: no own frames for {missing:?}");
        used.extend(sprites.keys().cloned());
        write_package(out, guid, arm, &sprites, &[])?;
    }
    let mut icons = BTreeMap::new();
    for arm in textures.keys() {
        let name = format!("ZC\\GUI\\Screens\\WeaponEnchantmentIcons\\{}_base_icon", arm.to_lowercase());
        let sprite = own.get(&name).with_context(|| format!("{arm}: no own icon {name}"))?;
        used.insert(name.clone());
        icons.insert(name, sprite.clone());
    }
    for name in own.keys().filter(|name| !used.contains(*name)) {
        println!("own sprite used by no arm: {name}");
    }
    let mut plain = Vec::new();
    for part in ["Bow", "FistL", "FistR", "Gun", "Shield", "Spear", "Sword"] {
        let name = format!("{part}_Color.png");
        let path = style.file(&name).with_context(|| format!("no own texture {name}"))?;
        let img = image::open(&path).with_context(|| path.display().to_string())?.to_rgba8();
        let resized = imageops::resize(&img, 1024, 1024, imageops::FilterType::Lanczos3);
        plain.push((format!("GR2\\ZA_Weapon{part}_Color"), resized));
    }
    write_package(out, guid, "Common", &icons, &plain)?;
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    use texture_compressor::decode as tc_decode;

    #[test]
    fn bc7_xnb_keeps_dimensions_and_solid_color() {
        let img = RgbaImage::from_pixel(8, 8, Rgba([200, 100, 50, 255]));
        let xnb = encode_bc7_xnb(&img, 1).expect("encode");
        // Magic, version, flags, length, then format, width, height, mips and payload length.
        assert_eq!(&xnb[..4], b"XNBw");
        let word = |at: usize| u32::from_le_bytes(xnb[at..at + 4].try_into().unwrap());
        assert_eq!((word(10), word(14), word(18)), (28, 8, 8));
        let dec = tc_decode(&xnb[30..], TcFormat::Bc7, 8, 8).expect("decode");
        for (got, want) in dec[..4].iter().zip([200i32, 100, 50, 255]) {
            assert!((i32::from(*got) - want).abs() <= 4);
        }
    }

    #[test]
    fn package_without_manifest_entries_is_refused() {
        let dir = std::env::temp_dir().join(format!("gr2forge-empty-pkg-{}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        let error = write_package(&dir, "a-b", "Sword", &BTreeMap::new(), &[]).unwrap_err();
        assert!(error.to_string().contains("no entries"), "{error}");
        let mut canvas = RgbaImage::new(8, 6);
        canvas.put_pixel(2, 1, Rgba([255, 0, 0, 255]));
        canvas.put_pixel(4, 3, Rgba([255, 0, 0, 255]));
        let sprite = trimmed("ZC\\Fx\\A".into(), &canvas);
        assert_eq!((sprite.sub.top_left.x, sprite.sub.top_left.y), (2, 1));
        assert_eq!(sprite.image.dimensions(), (3, 3));
        write_package(&dir, "a-b", "Sword", &BTreeMap::from([("ZC\\Fx\\A".into(), sprite)]), &[]).unwrap();
        std::fs::remove_dir_all(&dir).unwrap();
    }

    #[test]
    fn a_picture_without_own_file_stops_the_build() {
        let dir = std::env::temp_dir().join(format!("gr2forge-own-art-{}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        std::fs::write(dir.join("textures.json"), r#"{"Shield":["ZC\\Fx\\LootShadow\\LootShadow"]}"#).unwrap();
        let style = Style { melinoe: dir.clone(), own: dir.clone() };
        let error = pack(&style, &dir, "a-b", None).unwrap_err();
        assert!(error.to_string().contains("no own frames"), "{error}");
        std::fs::remove_dir_all(&dir).unwrap();
    }
}
