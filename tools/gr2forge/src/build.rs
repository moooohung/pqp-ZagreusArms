//! Writes a new animation by replacing the curves of an existing one, so the
//! skeleton, units and model binding stay exactly what the engine expects.
use crate::granny::{File, Granny, Variant, elements, member_ptr, rd, text};
use anyhow::{Context, Result, bail, ensure};
use libloading::Symbol;
use serde_json::Value;
use std::collections::HashMap;
use std::ffi::{CStr, CString, c_char, c_void};
use std::path::Path;

const TYPE_TAG: u32 = 0x8000_0039;
const FORMAT_DAK32F_C32F: u8 = 1;
const FORMAT_CONSTANT: u8 = 3;

/// Owns everything the rewritten tree points at until the file is written.
#[derive(Default)]
struct Arena {
    floats: Vec<Vec<f32>>,
    blobs: Vec<Vec<u8>>,
}

impl Arena {
    fn floats(&mut self, v: Vec<f32>) -> *const f32 {
        self.floats.push(v);
        self.floats.last().unwrap().as_ptr()
    }
    fn blob(&mut self, v: Vec<u8>) -> *const u8 {
        self.blobs.push(v);
        self.blobs.last().unwrap().as_ptr()
    }
}

fn rows(track: &Value, key: &str, dim: usize) -> Result<Option<Vec<f32>>> {
    let Some(list) = track.get(key).and_then(Value::as_array) else { return Ok(None) };
    let mut out = Vec::with_capacity(list.len() * dim);
    for row in list {
        let row = row.as_array().context("row")?;
        ensure!(row.len() == dim, "{key} needs {dim} values");
        out.extend(row.iter().map(|x| x.as_f64().unwrap_or(f64::NAN) as f32));
    }
    ensure!(!out.is_empty() && out.iter().all(|x| x.is_finite()), "bad {key}");
    if dim == 4 {
        // Interpolate along the short arc.
        for i in 4..out.len() {
            if i % 4 == 0 && (0..4).map(|k| out[i + k] * out[i - 4 + k]).sum::<f32>() < 0.0 {
                out[i..i + 4].iter_mut().for_each(|x| *x = -*x);
            }
        }
    }
    Ok(Some(out))
}

pub(crate) unsafe fn poke<T>(p: *const u8, v: T) {
    unsafe { (p as *mut u8).cast::<T>().write_unaligned(v) }
}

/// The strings of one container's entries. The engine wants them in a `.sdb` named like the `.gpk`.
pub struct Strings {
    crc: u32,
    /// Added to every index while writing, to tell string fields from everything else.
    mark: usize,
    list: Vec<CString>,
    index: HashMap<CString, usize>,
}

impl Strings {
    pub fn new(container: &Path) -> Self {
        let stem = container.file_stem().unwrap_or_default().as_encoded_bytes();
        // The engine only compares a file's value with its database's.
        let crc = stem.iter().fold(0x811c_9dc5, |h, &b| (h ^ u32::from(b)).wrapping_mul(0x0100_0193));
        Self { crc, mark: 0, list: Vec::new(), index: HashMap::new() }
    }

    // Granny stores the whole register as the string's index.
    extern "C" fn intern(data: *mut c_void, s: *const c_char) -> usize {
        // SAFETY: Granny passes back the pointer `write_tree` gave it and a C string.
        let (strings, s) = unsafe { (&mut *data.cast::<Self>(), CStr::from_ptr(s)) };
        // Index 0 of a database is the null string.
        let next = strings.list.len() + 1;
        let at = *strings.index.entry(s.to_owned()).or_insert(next);
        if at == next {
            strings.list.push(s.to_owned());
        }
        at + strings.mark
    }

    pub fn write(&self, granny: &Granny, out: &Path) -> Result<()> {
        #[repr(C, packed)]
        struct Database {
            count: i32,
            strings: *const *const c_char,
            crc: u32,
            extended: [*const u8; 2],
        }
        let pointers: Vec<*const c_char> =
            std::iter::once(std::ptr::null()).chain(self.list.iter().map(|s| s.as_ptr())).collect();
        let database = Database {
            count: pointers.len() as i32,
            strings: pointers.as_ptr(),
            crc: self.crc,
            extended: [std::ptr::null(); 2],
        };
        let ty: Symbol<*const *const u8> = granny.sym("GrannyStringDatabaseType")?;
        let tree = Variant { ty: unsafe { **ty }, object: (&raw const database).cast() };
        write_tree(granny, tree, out, None)
    }
}

pub fn animation(granny: &Granny, template: &File, motion: &Value, strings: &mut Strings, out: &Path) -> Result<usize> {
    let fps = motion["fps"].as_f64().context("fps")? as f32;
    let frames = motion["frames"].as_u64().context("frames")? as usize;
    ensure!(frames >= 2, "an animation needs two frames");
    let duration = (frames - 1) as f32 / fps;
    let mut arena = Arena::default();
    let knots = arena.floats((0..frames).map(|i| i as f32 / fps).collect());
    let curve_type = |name: &str| -> Result<*const u8> {
        let p: Symbol<*const *const u8> = granny.sym(name)?;
        Ok(unsafe { **p })
    };
    let (keyed, constant) = (curve_type("GrannyCurveDataDaK32fC32fType")?, curve_type("GrannyCurveDataDaConstant32fType")?);
    let tracks: HashMap<&str, &Value> = motion["tracks"]
        .as_array()
        .context("tracks")?
        .iter()
        .filter_map(|t| Some((t["name"].as_str()?, t)))
        .collect();
    let mut replaced = 0;
    let tree = template.tree()?;
    // Nothing of the template's motion or pose may reach the output.
    const IDENTITY: [f32; 9] = [1., 0., 0., 0., 1., 0., 0., 0., 1.];
    unsafe {
        for skeleton in elements(tree, "Skeletons")? {
            for bone in elements(skeleton, "Bones")? {
                // Flags, position, orientation, scale_shear.
                let mut transform = [0f32; 17];
                transform[7] = 1.;
                transform[8..].copy_from_slice(&IDENTITY);
                poke(member_ptr(bone, "Transform")?, transform);
                let mut inverse = [0f32; 16];
                inverse.iter_mut().step_by(5).for_each(|x| *x = 1.);
                poke(member_ptr(bone, "InverseWorldTransform")?, inverse);
                poke(member_ptr(bone, "LODError")?, 0f32);
            }
        }
        let anim = *elements(tree, "Animations")?.first().context("template has no animation")?;
        poke(member_ptr(anim, "Duration")?, duration);
        poke(member_ptr(anim, "TimeStep")?, 1.0 / fps);
        for group in elements(anim, "TrackGroups")? {
            for t in elements(group, "TransformTracks")? {
                let name = text(rd(member_ptr(t, "Name")?)).unwrap_or_default();
                let src = tracks.get(name.as_str()).with_context(|| format!("the motion has no track {name}"))?;
                replaced += 1;
                for (key, field, dim) in
                    [("orientation", "OrientationCurve", 4), ("position", "PositionCurve", 3), ("scale_shear", "ScaleShearCurve", 9)]
                {
                    let mut v = match rows(src, key, dim)? {
                        Some(v) => v,
                        None if key == "scale_shear" => IDENTITY.to_vec(),
                        None => anyhow::bail!("{name} has no {key}"),
                    };
                    ensure!(v.len() == dim || v.len() == dim * frames, "{name} {key} has a wrong frame count");
                    if v.chunks(dim).all(|c| c.iter().zip(&v[..dim]).all(|(a, b)| (a - b).abs() < 1e-6)) {
                        v.truncate(dim);
                    }
                    let mut b = Vec::new();
                    let ty = if v.len() == dim {
                        b.extend([FORMAT_CONSTANT, 0, 0, 0]);
                        constant
                    } else {
                        b.extend([FORMAT_DAK32F_C32F, 1, 0, 0]);
                        b.extend((frames as i32).to_le_bytes());
                        b.extend((knots as u64).to_le_bytes());
                        keyed
                    };
                    b.extend((v.len() as i32).to_le_bytes());
                    b.extend((arena.floats(v) as u64).to_le_bytes());
                    let object = arena.blob(b);
                    poke(member_ptr(t, field)?, Variant { ty, object });
                }
            }
        }
    }
    write_tree(granny, tree, out, Some(strings))?;
    Ok(replaced)
}

/// Granny stores an index in the low half of an 8-byte string field and leaves the
/// old pointer above it, which the engine reads as part of the index. The fields
/// are the words that differ between two writes with different indices.
pub(crate) fn write_tree(granny: &Granny, tree: Variant, out: &Path, strings: Option<&mut Strings>) -> Result<()> {
    // The magic block and the header; the header's checksum covers what follows.
    const BODY: usize = 32 + 0x48;
    const CHECKSUM: usize = 32 + 8;
    let Some(strings) = strings else { return write_file(granny, tree, out, None) };
    strings.mark = 0x4000_0000;
    write_file(granny, tree, out, Some(strings))?;
    let marked = std::fs::read(out)?;
    strings.mark = 0;
    write_file(granny, tree, out, Some(strings))?;
    let mut file = std::fs::read(out)?;
    ensure!(file.len() == marked.len() && file.len() > BODY, "the two writes differ in size");
    let fields: Vec<usize> =
        (BODY..file.len() - 7).step_by(4).filter(|&at| file[at..at + 4] != marked[at..at + 4]).collect();
    for at in fields {
        file[at + 4..at + 8].fill(0);
    }
    let checksum = crc32fast::hash(&file[BODY..]);
    file[CHECKSUM..CHECKSUM + 4].copy_from_slice(&checksum.to_le_bytes());
    std::fs::write(out, file)?;
    Ok(())
}
fn write_file(granny: &Granny, tree: Variant, out: &Path, strings: Option<&mut Strings>) -> Result<()> {
    type Intern = extern "C" fn(*mut c_void, *const c_char) -> usize;
    let begin: Symbol<extern "C" fn(*const u8, *const u8, i32, i32) -> *mut c_void> =
        granny.sym("GrannyBeginFileDataTreeWriting")?;
    let end: Symbol<extern "C" fn(*mut c_void)> = granny.sym("GrannyEndFileDataTreeWriting")?;
    let callback: Symbol<extern "C" fn(*mut c_void, Intern, *mut c_void)> =
        granny.sym("GrannySetFileWriterStringCallback")?;
    let begin_file: Symbol<extern "C" fn(i32, u32, *const u8) -> *mut c_void> = granny.sym("GrannyBeginFile")?;
    let write: Symbol<extern "C" fn(*mut c_void, *mut c_void) -> bool> =
        granny.sym("GrannyWriteDataTreeToFileBuilder")?;
    let crc: Symbol<extern "C" fn(*mut c_void, u32)> = granny.sym("GrannySetFileStringDatabaseCRC")?;
    let end_file: Symbol<extern "C" fn(*mut c_void, *const c_char) -> bool> = granny.sym("GrannyEndFile")?;
    let abort: Symbol<extern "C" fn(*mut c_void)> = granny.sym("GrannyAbortFile")?;
    let magic: Symbol<*const *const u8> = granny.sym("GrannyGRNFileMV_ThisPlatform")?;
    let path = CString::new(out.to_string_lossy().as_bytes())?;
    // The engine frees sections of a loaded entry by number; its own files have 8.
    let file = begin_file(8, TYPE_TAG, unsafe { **magic });
    ensure!(!file.is_null(), "file builder");
    let w = begin(tree.ty, tree.object, 0, 0);
    if w.is_null() {
        abort(file);
        bail!("tree writer");
    }
    let database = strings.map(|strings| {
        callback(w, Strings::intern, std::ptr::from_mut(strings).cast());
        strings.crc
    });
    let ok = write(w, file);
    end(w);
    if !ok {
        abort(file);
        bail!("Granny could not write {}", out.display());
    }
    if let Some(database) = database {
        crc(file, database);
    }
    ensure!(end_file(file, path.as_ptr()), "Granny could not write {}", out.display());
    Ok(())
}
