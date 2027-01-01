//! Writes a rigid weapon model by replacing the geometry and names of an
//! existing one-bone model, so materials and layout stay what the engine expects.
use crate::build::{Strings, poke, write_tree};
use crate::granny::{File, Granny, Variant, elements, member_ptr, rd, text};
use anyhow::{Context, Result, ensure};
use std::collections::HashMap;
use std::ffi::{CString, c_char};
use std::path::Path;

#[repr(C)]
#[derive(Clone, Copy)]
struct Vertex {
    position: [f32; 3],
    weights: [u8; 4],
    bones: [u8; 4],
    normal: [f32; 3],
    uv: [f32; 2],
}

pub struct Geometry {
    vertices: Vec<Vertex>,
    indices: Vec<u16>,
}

fn unit(v: [f32; 3]) -> [f32; 3] {
    let n = v.iter().map(|x| x * x).sum::<f32>().sqrt().max(1e-12);
    v.map(|x| x / n)
}

/// Flattens the scene of a GLB into one mesh in world space.
pub fn load(path: &Path) -> Result<Geometry> {
    let (doc, buffers, _) = gltf::import(path).with_context(|| path.display().to_string())?;
    let mut g = Geometry { vertices: Vec::new(), indices: Vec::new() };
    let scene = doc.default_scene().or_else(|| doc.scenes().next()).context("no scene")?;
    let mut stack: Vec<_> = scene.nodes().map(|n| (n, glam::Mat4::IDENTITY)).collect();
    while let Some((node, parent)) = stack.pop() {
        let world = parent * glam::Mat4::from_cols_array_2d(&node.transform().matrix());
        stack.extend(node.children().map(|c| (c, world)));
        let normal = glam::Mat3::from_mat4(world).inverse().transpose();
        for prim in node.mesh().iter().flat_map(|m| m.primitives()) {
            ensure!(prim.mode() == gltf::mesh::Mode::Triangles, "only triangles are supported");
            let r = prim.reader(|b| buffers.get(b.index()).map(|d| &d.0[..]));
            let base = g.vertices.len();
            let normals = r.read_normals().context("mesh has no normals")?;
            let uvs = r.read_tex_coords(0).context("mesh has no texture coordinates")?.into_f32();
            for ((p, n), uv) in r.read_positions().context("mesh has no positions")?.zip(normals).zip(uvs) {
                g.vertices.push(Vertex {
                    position: world.transform_point3(p.into()).into(),
                    weights: [255, 0, 0, 0],
                    bones: [0; 4],
                    normal: unit((normal * glam::Vec3::from(n)).into()),
                    uv,
                });
            }
            let count = g.vertices.len() - base;
            let local: Vec<u32> = match r.read_indices() {
                Some(i) => i.into_u32().collect(),
                None => (0..count as u32).collect(),
            };
            ensure!(local.len() % 3 == 0 && local.iter().all(|&i| (i as usize) < count), "bad triangle indices");
            let mirrored = world.determinant() < 0.0;
            for t in local.chunks(3) {
                let t = if mirrored { [t[0], t[2], t[1]] } else { [t[0], t[1], t[2]] };
                for i in t {
                    g.indices.push(u16::try_from(base + i as usize).context("more than 65,535 vertices")?);
                }
            }
        }
    }
    ensure!(!g.indices.is_empty(), "empty mesh");
    Ok(g)
}

impl Geometry {
    /// Inverted hull, pushed out along normals averaged over coincident vertices.
    fn outline(&self, width: f32) -> Geometry {
        let key = |v: &Vertex| v.position.map(|x| (x * 1000.0).round() as i32);
        let mut sum: HashMap<[i32; 3], [f32; 3]> = HashMap::new();
        for v in &self.vertices {
            let s = sum.entry(key(v)).or_default();
            (0..3).for_each(|k| s[k] += v.normal[k]);
        }
        Geometry {
            vertices: self
                .vertices
                .iter()
                .map(|v| {
                    let s = sum[&key(v)];
                    let n = if s.iter().map(|x| x * x).sum::<f32>() < 1e-6 { v.normal } else { unit(s) };
                    Vertex {
                        position: std::array::from_fn(|k| v.position[k] + n[k] * width),
                        normal: v.normal.map(|x| -x),
                        ..*v
                    }
                })
                .collect(),
            indices: self.indices.chunks(3).flat_map(|t| [t[0], t[2], t[1]]).collect(),
        }
    }

    fn bounds(&self) -> ([f32; 3], [f32; 3]) {
        let fold = |f: fn(f32, f32) -> f32, start: f32| {
            self.vertices.iter().fold([start; 3], |a, v| std::array::from_fn(|k| f(a[k], v.position[k])))
        };
        (fold(f32::min, f32::INFINITY), fold(f32::max, f32::NEG_INFINITY))
    }
}

#[derive(Default)]
struct Names(Vec<CString>);

impl Names {
    /// Renames a string member from the template's stem to the new one.
    unsafe fn rename(&mut self, v: Variant, field: &str, from: &str, to: &str) -> Result<()> {
        unsafe {
            let at = member_ptr(v, field)?;
            if let Some(old) = text(rd::<*const c_char>(at)) {
                self.0.push(CString::new(old.replace(from, to))?);
                poke(at, self.0.last().unwrap().as_ptr());
            }
        }
        Ok(())
    }
}

unsafe fn follow(v: Variant, field: &str) -> Result<Variant> {
    unsafe {
        let at = member_ptr(v, field)?;
        Ok(Variant { ty: crate::granny::reference(v, field)?, object: rd(at) })
    }
}

/// `template` must be a model whose meshes are bound to a single bone.
#[expect(clippy::too_many_arguments)]
pub fn write(granny: &Granny, template: &File, from: &str, to: &str, body: &Geometry, width: f32, texture: [i32; 2], strings: &mut Strings, out: &Path) -> Result<()> {
    let outline = body.outline(width);
    let tree = template.tree()?;
    let mut names = Names::default();
    unsafe {
        names.rename(tree, "FromFileName", from, to)?;
        for t in elements(tree, "Textures")? {
            names.rename(t, "FromFileName", from, to)?;
            poke(member_ptr(t, "Width")?, texture[0]);
            poke(member_ptr(t, "Height")?, texture[1]);
        }
        for m in elements(tree, "Materials")? {
            names.rename(m, "Name", from, to)?;
        }
        for s in elements(tree, "Skeletons")? {
            names.rename(s, "Name", from, to)?;
            for b in elements(s, "Bones")? {
                names.rename(b, "Name", from, to)?;
            }
        }
        for m in elements(tree, "Models")? {
            names.rename(m, "Name", from, to)?;
        }
        for mesh in elements(tree, "Meshes")? {
            let name = text(rd(member_ptr(mesh, "Name")?)).context("unnamed mesh")?;
            let g = if name.contains("Outline") { &outline } else { body };
            names.rename(mesh, "Name", from, to)?;
            let bindings = elements(mesh, "BoneBindings")?;
            ensure!(bindings.len() == 1, "template mesh {name} is bound to several bones");
            names.rename(bindings[0], "BoneName", from, to)?;
            let (low, high) = g.bounds();
            poke(member_ptr(bindings[0], "OBBMin")?, low);
            poke(member_ptr(bindings[0], "OBBMax")?, high);
            let data = follow(mesh, "PrimaryVertexData")?;
            let array = member_ptr(data, "Vertices")?;
            ensure!(crate::granny::size_of(rd(array))? == size_of::<Vertex>(), "template vertex layout differs");
            poke(array.add(8), g.vertices.len() as i32);
            poke(array.add(12), g.vertices.as_ptr());
            let topology = follow(mesh, "PrimaryTopology")?;
            let groups = elements(topology, "Groups")?;
            ensure!(groups.len() == 1, "template mesh {name} has several material groups");
            poke(member_ptr(groups[0], "TriCount")?, (g.indices.len() / 3) as i32);
            let indices = member_ptr(topology, "Indices16")?;
            poke(indices, g.indices.len() as i32);
            poke(indices.add(4), g.indices.as_ptr());
        }
    }
    write_tree(granny, tree, out, Some(strings))
}

impl Geometry {
    pub fn size(&self) -> (usize, usize) {
        (self.vertices.len(), self.indices.len() / 3)
    }
}
