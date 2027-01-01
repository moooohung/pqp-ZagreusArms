//! Thin binding to the Granny runtime that ships with the game, plus a walker
//! over its self-describing data trees. Granny structs are 4-byte packed.
use anyhow::{Result, bail, ensure};
use libloading::{Library, Symbol};
use serde_json::{Map, Value, json};
use std::ffi::{CStr, c_char, c_void};
use std::path::Path;

#[repr(C)]
#[derive(Clone, Copy)]
pub struct Variant {
    pub ty: *const u8,
    pub object: *const u8,
}

pub struct Granny {
    lib: Library,
}

pub struct File<'a> {
    granny: &'a Granny,
    raw: *mut c_void,
    _bytes: Vec<u8>,
}

/// Size of one packed `granny_data_type_definition` in a 64-bit process.
const DEF: usize = 44;

pub unsafe fn rd<T: Copy>(p: *const u8) -> T {
    unsafe { p.cast::<T>().read_unaligned() }
}

pub unsafe fn text(s: *const c_char) -> Option<String> {
    (!s.is_null()).then(|| unsafe { CStr::from_ptr(s) }.to_string_lossy().into_owned())
}

impl Granny {
    pub fn load(ship: &Path) -> Result<Self> {
        let lib = unsafe { Library::new(ship.join("granny2_x64.dll"))? };
        Ok(Self { lib })
    }

    pub fn sym<T>(&self, name: &str) -> Result<Symbol<'_, T>> {
        Ok(unsafe { self.lib.get(name.as_bytes())? })
    }

    pub fn version(&self) -> Result<String> {
        let f: Symbol<extern "C" fn() -> *const c_char> = self.sym("GrannyGetVersionString")?;
        Ok(unsafe { CStr::from_ptr(f()) }.to_string_lossy().into_owned())
    }

    pub fn open(&self, bytes: Vec<u8>, strings: Option<&File>) -> Result<File<'_>> {
        let read: Symbol<extern "C" fn(i64, *const u8) -> *mut c_void> =
            self.sym("GrannyReadEntireFileFromMemory")?;
        let raw = read(bytes.len() as i64, bytes.as_ptr());
        ensure!(!raw.is_null(), "Granny rejected the file");
        if let Some(db) = strings {
            let get: Symbol<extern "C" fn(*mut c_void) -> *mut c_void> =
                self.sym("GrannyGetStringDatabase")?;
            let db = get(db.raw);
            ensure!(!db.is_null(), "not a string database");
            let remap: Symbol<extern "C" fn(*mut c_void, *mut c_void) -> bool> =
                self.sym("GrannyRemapFileStrings")?;
            ensure!(remap(raw, db), "file and string database do not match");
        }
        Ok(File { granny: self, raw, _bytes: bytes })
    }
}

impl File<'_> {
    pub fn tree(&self) -> Result<Variant> {
        let f: Symbol<extern "C" fn(*mut c_void, *mut Variant)> =
            self.granny.sym("GrannyGetDataTreeFromFile")?;
        let mut v = Variant { ty: std::ptr::null(), object: std::ptr::null() };
        f(self.raw, &mut v);
        ensure!(!v.ty.is_null() && !v.object.is_null(), "no data tree");
        Ok(v)
    }
}

impl Drop for File<'_> {
    fn drop(&mut self) {
        if let Ok(f) = self.granny.sym::<extern "C" fn(*mut c_void)>("GrannyFreeFile") {
            f(self.raw)
        }
    }
}

struct Member {
    kind: u32,
    name: String,
    reference: *const u8,
    width: usize,
}

unsafe fn members(ty: *const u8) -> Result<Vec<Member>> {
    let mut out = Vec::new();
    if ty.is_null() {
        return Ok(out);
    }
    for i in 0.. {
        unsafe {
            let d = ty.add(i * DEF);
            let kind: u32 = rd(d);
            if kind == 0 {
                break;
            }
            ensure!(kind <= 22 && i < 4096, "corrupt type definition");
            let name: *const c_char = rd(d.add(4));
            out.push(Member {
                kind,
                name: text(name).unwrap_or_default(),
                reference: rd(d.add(12)),
                width: rd::<i32>(d.add(20)).max(1) as usize,
            });
        }
    }
    Ok(out)
}

/// Elements of a named array member (`ReferenceToArray` or `ArrayOfReferences`).
pub unsafe fn elements(v: Variant, name: &str) -> Result<Vec<Variant>> {
    let mut p = v.object;
    for m in unsafe { members(v.ty)? } {
        if m.name == name {
            let (n, base): (i32, *const u8) = unsafe { (rd(p), rd(p.add(4))) };
            let stride = if m.kind == 4 { 8 } else { unsafe { size_of(m.reference)? } };
            return Ok((0..n as usize)
                .map(|i| unsafe {
                    let at = base.add(i * stride);
                    Variant { ty: m.reference, object: if m.kind == 4 { rd(at) } else { at } }
                })
                .collect());
        }
        let one = match m.kind {
            1 => unsafe { size_of(m.reference)? },
            k => scalar_size(k).unwrap_or(0),
        };
        p = unsafe { p.add(one * m.width) };
    }
    bail!("no member {name}")
}

pub unsafe fn member_ptr(v: Variant, name: &str) -> Result<*const u8> {
    let mut p = v.object;
    for m in unsafe { members(v.ty)? } {
        if m.name == name {
            return Ok(p);
        }
        let one = match m.kind {
            1 => unsafe { size_of(m.reference)? },
            k => scalar_size(k).unwrap_or(0),
        };
        p = unsafe { p.add(one * m.width) };
    }
    bail!("no member {name}")
}

/// Type of the object a named `Reference` member points at.
pub unsafe fn reference(v: Variant, name: &str) -> Result<*const u8> {
    match unsafe { members(v.ty)? }.into_iter().find(|m| m.name == name) {
        Some(m) => Ok(m.reference),
        None => bail!("no member {name}"),
    }
}

impl File<'_> {
    /// Evaluate every transform track of the first animation at `fps`.
    pub fn sample(&self, fps: f32) -> Result<Value> {
        type Eval = extern "C" fn(i32, bool, bool, *const u8, bool, f32, f32, *mut f32, *const f32);
        let eval: Symbol<Eval> = self.granny.sym("GrannyEvaluateCurveAtT")?;
        const IDENTITY: [f32; 9] = [1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0];
        unsafe {
            let anim = elements(self.tree()?, "Animations")?;
            ensure!(!anim.is_empty(), "no animation");
            let duration: f32 = rd(member_ptr(anim[0], "Duration")?);
            let frames = (duration * fps).round() as usize + 1;
            let mut tracks = Vec::new();
            for group in elements(anim[0], "TrackGroups")? {
                for track in elements(group, "TransformTracks")? {
                    let name = text(rd(member_ptr(track, "Name")?));
                    let curve = |field: &str, dim: usize, id: &[f32]| -> Result<Vec<Vec<f32>>> {
                        let c = member_ptr(track, field)?;
                        Ok((0..frames)
                            .map(|f| {
                                let t = (f as f32 / fps).min(duration);
                                let mut out = [0f32; 9];
                                eval(dim as i32, dim == 4, false, c, false, duration, t, out.as_mut_ptr(), id.as_ptr());
                                out[..dim].to_vec()
                            })
                            .collect())
                    };
                    tracks.push(json!({
                        "name": name,
                        "orientation": curve("OrientationCurve", 4, &[0.0, 0.0, 0.0, 1.0])?,
                        "position": curve("PositionCurve", 3, &[0.0, 0.0, 0.0])?,
                        "scale_shear": curve("ScaleShearCurve", 9, &IDENTITY)?,
                    }));
                }
            }
            Ok(json!({"duration": duration, "fps": fps, "frames": frames, "tracks": tracks}))
        }
    }
}

fn scalar_size(kind: u32) -> Option<usize> {
    Some(match kind {
        2 | 8 | 22 => 8,
        3 | 4 => 12,
        5 => 16,
        7 => 20,
        9 => 68,
        10 | 19 | 20 => 4,
        11..=14 => 1,
        15..=18 | 21 => 2,
        _ => return None,
    })
}

pub unsafe fn size_of(ty: *const u8) -> Result<usize> {
    let mut n = 0;
    for m in unsafe { members(ty)? } {
        let one = if m.kind == 1 {
            unsafe { size_of(m.reference)? }
        } else {
            match scalar_size(m.kind) {
                Some(s) => s,
                None => bail!("unsupported member type {}", m.kind),
            }
        };
        n += one * m.width;
    }
    Ok(n)
}

pub unsafe fn to_json(v: Variant, depth: usize) -> Result<Value> {
    if v.ty.is_null() || v.object.is_null() {
        return Ok(Value::Null);
    }
    ensure!(depth < 64, "data tree too deep");
    let list = unsafe { members(v.ty)? };
    let mut map = Map::new();
    let mut p = v.object;
    let single = list.len() == 1 && list[0].width == 1 && scalar_size(list[0].kind).is_some_and(|s| s <= 4);
    for m in list {
        let mut values = Vec::with_capacity(m.width);
        for _ in 0..m.width {
            let (value, size) = unsafe { member_json(&m, p, depth)? };
            values.push(value);
            p = unsafe { p.add(size) };
        }
        let value = if m.width == 1 { values.pop().unwrap() } else { Value::Array(values) };
        if single {
            return Ok(value);
        }
        map.insert(m.name, value);
    }
    Ok(Value::Object(map))
}

unsafe fn array(ty: *const u8, n: i32, base: *const u8, by_ref: bool, depth: usize) -> Result<Value> {
    let mut out = Vec::new();
    if base.is_null() || n <= 0 || ty.is_null() {
        return Ok(Value::Array(out));
    }
    let stride = if by_ref { 8 } else { unsafe { size_of(ty)? } };
    for i in 0..n as usize {
        let at = unsafe { base.add(i * stride) };
        let object = if by_ref { unsafe { rd(at) } } else { at };
        out.push(unsafe { to_json(Variant { ty, object }, depth + 1)? });
    }
    Ok(Value::Array(out))
}

/// The game's optimizer stores every vertex in its 40-byte skinned layout, but
/// leaves the original 32-byte type definition on meshes without bone weights.
/// Their buffer keeps the 32-byte size, so the last fifth of the vertices is lost.
unsafe fn is_rigid_vertex(ty: *const u8) -> Result<bool> {
    let list = unsafe { members(ty)? };
    Ok(list.iter().map(|m| m.name.as_str()).eq(["Position", "Normal", "TextureCoordinates0"]))
}

unsafe fn rigid_vertices(n: i32, base: *const u8) -> Value {
    (0..n as usize * 32 / 40)
        .map(|i| {
            let f: [f32; 10] = unsafe { rd(base.add(i * 40)) };
            json!({"Position": f[0..3], "Normal": f[5..8], "TextureCoordinates0": f[8..10]})
        })
        .collect()
}

unsafe fn member_json(m: &Member, p: *const u8, depth: usize) -> Result<(Value, usize)> {
    let size = scalar_size(m.kind);
    let value = unsafe {
        match m.kind {
            1 => {
                let v = to_json(Variant { ty: m.reference, object: p }, depth + 1)?;
                return Ok((v, size_of(m.reference)?));
            }
            2 => to_json(Variant { ty: m.reference, object: rd(p) }, depth + 1)?,
            3 => array(m.reference, rd(p), rd(p.add(4)), false, depth)?,
            4 => array(m.reference, rd(p), rd(p.add(4)), true, depth)?,
            5 => to_json(Variant { ty: rd(p), object: rd(p.add(8)) }, depth + 1)?,
            7 if is_rigid_vertex(rd(p))? => rigid_vertices(rd(p.add(8)), rd(p.add(12))),
            7 => array(rd(p), rd(p.add(8)), rd(p.add(12)), false, depth)?,
            8 => json!(text(rd(p))),
            9 => {
                let f: [f32; 16] = rd(p.add(4));
                json!({"flags": rd::<u32>(p), "position": f[0..3], "orientation": f[3..7], "scale_shear": f[7..16]})
            }
            10 => json!(rd::<f32>(p)),
            11 | 13 => json!(rd::<i8>(p)),
            12 | 14 => json!(rd::<u8>(p)),
            15 | 17 => json!(rd::<i16>(p)),
            16 | 18 | 21 => json!(rd::<u16>(p)),
            19 => json!(rd::<i32>(p)),
            20 => json!(rd::<u32>(p)),
            _ => Value::Null,
        }
    };
    match size {
        Some(s) => Ok((value, s)),
        None => bail!("unsupported member type {}", m.kind),
    }
}
