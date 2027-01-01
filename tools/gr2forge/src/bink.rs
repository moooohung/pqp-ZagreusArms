//! Decodes a Bink 2 movie to an `.npy` array (frames, height, width, RGBA)
//! through the runtime that ships with the game.
use anyhow::{Result, ensure};
use libloading::{Library, Symbol};
use std::ffi::{CString, c_char, c_void};
use std::io::Write;
use std::path::Path;

const OPEN_ALPHA: u32 = 0x0010_0000;
const OPEN_NO_SOUND: u32 = 0x0000_4000;
const SURFACE_RGBA: u32 = 6;
const COPY_ALL: u32 = 0x8000_0000;

type Handle = *mut c_void;

pub fn decode(ship: &Path, movie: &Path, out: &Path) -> Result<()> {
    unsafe {
        let lib = Library::new(ship.join("bink2w64.dll"))?;
        let open: Symbol<extern "C" fn(*const c_char, u32) -> Handle> = lib.get(b"BinkOpen")?;
        let do_frame: Symbol<extern "C" fn(Handle) -> i32> = lib.get(b"BinkDoFrame")?;
        let next: Symbol<extern "C" fn(Handle)> = lib.get(b"BinkNextFrame")?;
        let copy: Symbol<extern "C" fn(Handle, *mut u8, i32, u32, u32, u32, u32) -> i32> =
            lib.get(b"BinkCopyToBuffer")?;
        let close: Symbol<extern "C" fn(Handle)> = lib.get(b"BinkClose")?;
        let name = CString::new(movie.to_string_lossy().as_bytes())?;
        let h = open(name.as_ptr(), OPEN_ALPHA | OPEN_NO_SOUND);
        ensure!(!h.is_null(), "cannot open {}", movie.display());
        let head = std::slice::from_raw_parts(h as *const u32, 3);
        let (w, height, frames) = (head[0] as usize, head[1] as usize, head[2] as usize);
        let mut file = std::io::BufWriter::new(std::fs::File::create(out)?);
        let mut meta = format!(
            "{{'descr': '|u1', 'fortran_order': False, 'shape': ({frames}, {height}, {w}, 4), }}"
        );
        while (meta.len() + 11) % 64 != 0 {
            meta.push(' ');
        }
        meta.push('\n');
        file.write_all(b"\x93NUMPY\x01\x00")?;
        file.write_all(&(meta.len() as u16).to_le_bytes())?;
        file.write_all(meta.as_bytes())?;
        let mut pixels = vec![0u8; w * height * 4];
        for _ in 0..frames {
            do_frame(h);
            copy(h, pixels.as_mut_ptr(), (w * 4) as i32, height as u32, 0, 0, SURFACE_RGBA | COPY_ALL);
            file.write_all(&pixels)?;
            next(h);
        }
        close(h);
        println!("{} {w}x{height} {frames} frames", out.display());
    }
    Ok(())
}
