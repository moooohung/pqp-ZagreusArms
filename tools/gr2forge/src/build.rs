//! Writes a new animation by replacing the curves of an existing one, so the
//! skeleton, units and model binding stay exactly what the engine expects.
use crate::granny::{File, Granny, Variant, elements, member_ptr, rd, text};
use anyhow::{Context, Result, ensure};
use libloading::Symbol;
use serde_json::Value;
use std::collections::HashMap;
use std::ffi::{CString, c_char, c_void};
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

pub fn animation(granny: &Granny, template: &File, motion: &Value, out: &Path) -> Result<usize> {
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
    unsafe {
        let anim = *elements(tree, "Animations")?.first().context("template has no animation")?;
        poke(member_ptr(anim, "Duration")?, duration);
        poke(member_ptr(anim, "TimeStep")?, 1.0 / fps);
        for group in elements(anim, "TrackGroups")? {
            for t in elements(group, "TransformTracks")? {
                let name = text(rd(member_ptr(t, "Name")?)).unwrap_or_default();
                let Some(src) = tracks.get(name.as_str()) else { continue };
                replaced += 1;
                for (key, field, dim) in
                    [("orientation", "OrientationCurve", 4), ("position", "PositionCurve", 3), ("scale_shear", "ScaleShearCurve", 9)]
                {
                    let Some(mut v) = rows(src, key, dim)? else { continue };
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
    write_tree(granny, tree, out)?;
    Ok(replaced)
}

pub(crate) fn write_tree(granny: &Granny, tree: Variant, out: &Path) -> Result<()> {
    let begin: Symbol<extern "C" fn(*const u8, *const u8, i32, i32) -> *mut c_void> =
        granny.sym("GrannyBeginFileDataTreeWriting")?;
    let end: Symbol<extern "C" fn(*mut c_void)> = granny.sym("GrannyEndFileDataTreeWriting")?;
    let write: Symbol<extern "C" fn(*mut c_void, u32, *const u8, *const c_char, i32) -> bool> =
        granny.sym("GrannyWriteDataTreeToFile")?;
    let magic: Symbol<*const *const u8> = granny.sym("GrannyGRNFileMV_ThisPlatform")?;
    let path = CString::new(out.to_string_lossy().as_bytes())?;
    let w = begin(tree.ty, tree.object, 0, 0);
    ensure!(!w.is_null(), "tree writer");
    let ok = write(w, TYPE_TAG, unsafe { **magic }, path.as_ptr(), 1);
    end(w);
    ensure!(ok, "Granny could not write {}", out.display());
    Ok(())
}
