mod anims;
mod bink;
mod build;
mod defs;
mod gpk;
mod granny;
mod model;
mod pkg;
mod sjson;

use anyhow::{Context, Result};
use clap::{Parser, Subcommand};
use std::path::PathBuf;

#[derive(Parser)]
struct Cli {
    /// Hades II `Ship` folder, which holds the Granny runtime.
    #[arg(long, env = "HADES2_SHIP")]
    ship: PathBuf,
    #[command(subcommand)]
    command: Command,
}

#[derive(Subcommand)]
enum Command {
    /// List the entries of a container.
    List { gpk: PathBuf },
    /// Dump the data trees of matching entries as JSON files.
    Dump {
        gpk: PathBuf,
        out: PathBuf,
        /// Keep entries whose name contains this text.
        #[arg(long, default_value = "")]
        filter: String,
        /// Write sampled bone transforms at this rate instead of the raw tree.
        #[arg(long)]
        fps: Option<f32>,
    },
    /// Build a container from motion JSON files; the file stem names the entry.
    Build {
        /// Container that holds the template animation.
        gpk: PathBuf,
        /// Animation whose skeleton the new motions use.
        template: String,
        out: PathBuf,
        #[arg(required = true)]
        motions: Vec<PathBuf>,
    },
    /// Decode a Bink 2 movie to an RGBA `.npy` array.
    Movie { bik: PathBuf, npy: PathBuf },
    /// Convert the Hades I weapons, projectiles and effects to the files of the plugin.
    Defs {
        /// Converted Game folder of Hades I definitions.
        source: PathBuf,
        /// Animation file of the recovered motions.
        animations: PathBuf,
        /// Plugin data folder; its name is the plugin GUID.
        out: PathBuf,
        /// Optional Melinoe-style folder (`effects_<arm>.json`).
        #[arg(long)]
        melinoe: Option<PathBuf>,
    },
    /// Pack sprites and weapon textures into Hades II `.pkg` and `.pkg_manifest` files.
    Pack {
        /// 1080p folder of the converted Hades I packages.
        source_packages: PathBuf,
        /// Folder with fallback `<Part>_Color.png` textures.
        models: PathBuf,
        /// Plugin data folder with `textures.json`; its name is the plugin GUID.
        out: PathBuf,
        /// Optional Melinoe-style folder with `<Part>_Color.png` overrides.
        #[arg(long)]
        melinoe: Option<PathBuf>,
    },
    /// Build every generated file of the mod (motions SJSON, GPKs, defs, PKGs) in one command.
    /// Uses Melinoe-style data where present and falls back to original inputs per arm.
    ///
    /// Effects file format (`<melinoe>/effects_<arm>.json`, schema v1):
    ///   { "version": 1, "packages": [...], "replace": { "<orig>": "<target>"|null }, "clones": { "<name>": { "inherit": "<vanilla>", "clear_create": bool, "create": [...], "overrides": {...} } } }
    All {
        /// Path to `clips.json`.
        #[arg(long)]
        clips: PathBuf,
        /// Folder containing fallback `ZA_<clip>.json` motions.
        #[arg(long)]
        motions: PathBuf,
        /// Folder containing fallback `<Part>.glb` and `<Part>_Color.png` models.
        #[arg(long)]
        models: PathBuf,
        /// Converted Game folder of Hades I definitions.
        #[arg(long)]
        source_game: PathBuf,
        /// 1080p folder of the converted Hades I packages.
        #[arg(long)]
        source_packages: PathBuf,
        /// Optional Melinoe-style folder (`<Part>.glb`, `<Part>_Color.png`, `motions/`, `effects_<arm>.json`).
        #[arg(long)]
        melinoe: Option<PathBuf>,
        /// Plugin data output folder; its name is the plugin GUID.
        #[arg(long)]
        out: PathBuf,
        /// Comma-separated subset of arms to build (default: all arms with motions).
        #[arg(long, value_delimiter = ',')]
        arms: Option<Vec<String>>,
    },
    /// Build a container of rigid models; `<stem>.glb` becomes `<stem>_Mesh` with the texture `<stem>_Color`.
    Model {
        /// Container with a one-bone model to use as the template, such as `ToolTablet.gpk`.
        gpk: PathBuf,
        /// Entry name of the template model.
        template: String,
        out: PathBuf,
        /// Outline width in model units.
        #[arg(long, default_value_t = 0.5)]
        outline: f32,
        /// Texture width and height recorded in the model.
        #[arg(long, default_value_t = 1024)]
        texture: i32,
        #[arg(required = true)]
        glbs: Vec<PathBuf>,
    },
}

fn strings<'a>(granny: &'a granny::Granny, gpk: &std::path::Path) -> Result<Option<granny::File<'a>>> {
    match std::fs::read(gpk.with_extension("sdb")) {
        Ok(bytes) => Ok(Some(granny.open(bytes, None).context("string database")?)),
        Err(_) => Ok(None),
    }
}

fn build_motion_gpk(
    granny: &granny::Granny,
    gpk_path: &std::path::Path,
    template: &str,
    out: &std::path::Path,
    motions: &[(String, PathBuf)],
    quiet: bool,
) -> Result<()> {
    let strings = strings(granny, gpk_path)?;
    let source = gpk::read(gpk_path)?;
    let entry = source.entries.iter().find(|e| e.name == template).context("no such template")?;
    let mut entries = Vec::new();
    let temp = out.with_extension("gr2");
    for (name, path) in motions {
        let motion = serde_json::from_slice(&std::fs::read(path)?)?;
        let base = granny.open(entry.data.clone(), strings.as_ref())?;
        let n = build::animation(granny, &base, &motion, &temp).with_context(|| name.clone())?;
        let data = std::fs::read(&temp)?;
        if !quiet {
            println!("{name}\t{n} tracks\t{} bytes", data.len());
        }
        entries.push(gpk::Entry { name: name.clone(), data });
    }
    if temp.exists() {
        std::fs::remove_file(&temp)?;
    }
    gpk::write(out, &gpk::Gpk { version: source.version, entries })
}

#[allow(clippy::too_many_arguments)]
fn build_model_gpk(
    granny: &granny::Granny,
    gpk_path: &std::path::Path,
    template: &str,
    out: &std::path::Path,
    outline: f32,
    texture: i32,
    glbs: &[(String, PathBuf)],
    quiet: bool,
) -> Result<()> {
    let strings = strings(granny, gpk_path)?;
    let source = gpk::read(gpk_path)?;
    let entry = source.entries.iter().find(|e| e.name == template).context("no such template")?;
    let from = template.strip_suffix("_Mesh").context("template must end in _Mesh")?;
    let mut entries = Vec::new();
    let temp = out.with_extension("gr2");
    for (stem, path) in glbs {
        let geometry = model::load(path)?;
        let base = granny.open(entry.data.clone(), strings.as_ref())?;
        model::write(granny, &base, from, stem, &geometry, outline, [texture; 2], &temp)
            .with_context(|| stem.clone())?;
        let data = std::fs::read(&temp)?;
        if !quiet {
            let (vertices, triangles) = geometry.size();
            println!("{stem}_Mesh\t{vertices} vertices\t{triangles} triangles\t{} bytes", data.len());
        }
        entries.push(gpk::Entry { name: format!("{stem}_Mesh"), data });
    }
    if temp.exists() {
        std::fs::remove_file(&temp)?;
    }
    gpk::write(out, &gpk::Gpk { version: source.version, entries })
}

fn main() -> Result<()> {
    let cli = Cli::parse();
    match &cli.command {
        Command::Defs { source, animations, out, melinoe } => {
            let guid = out.file_name().context("plugin data folder")?.to_string_lossy();
            return defs::build(source, &cli.ship.join("../Content"), animations, melinoe.as_deref(), &guid, out);
        }
        Command::Pack { source_packages, models, out, melinoe } => {
            let guid = out.file_name().context("plugin data folder")?.to_string_lossy();
            return pkg::pack(source_packages, models, melinoe.as_deref(), out, &guid, None);
        }
        _ => {}
    }
    let granny = granny::Granny::load(&cli.ship)?;
    match cli.command {
        Command::List { gpk } => {
            let g = gpk::read(&gpk)?;
            println!("granny {} gpk version {} entries {}", granny.version()?, g.version, g.entries.len());
            for e in g.entries {
                println!("{}\t{}", e.name, e.data.len());
            }
        }
        Command::Defs { .. } | Command::Pack { .. } => unreachable!(),
        Command::Movie { bik, npy } => bink::decode(&cli.ship, &bik, &npy)?,
        Command::Model { gpk, template, out, outline, texture, glbs } => {
            let pairs: Vec<(String, PathBuf)> = glbs
                .into_iter()
                .map(|p| {
                    let stem = p.file_stem().context("model name")?.to_string_lossy().into_owned();
                    Ok((stem, p))
                })
                .collect::<Result<_>>()?;
            build_model_gpk(&granny, &gpk, &template, &out, outline, texture, &pairs, false)?;
        }
        Command::Build { gpk, template, out, motions } => {
            let pairs: Vec<(String, PathBuf)> = motions
                .into_iter()
                .map(|p| {
                    let name = p.file_stem().context("motion name")?.to_string_lossy().into_owned();
                    Ok((name, p))
                })
                .collect::<Result<_>>()?;
            build_motion_gpk(&granny, &gpk, &template, &out, &pairs, false)?;
        }
        Command::All { clips, motions, models, source_game, source_packages, melinoe, out, arms } => {
            let guid = out.file_name().context("plugin data folder")?.to_string_lossy().into_owned();
            let content = cli.ship.join("../Content");
            let gr2 = content.join("GR2/_Optimized");
            let table = anims::load_clips(&clips)?;
            let mel_motions = melinoe.as_ref().map(|d| d.join("motions"));
            let motions_sjson = out.join(format!("Hell2Modding-SJSON/Animations/ZA_Motions.{guid}.sjson"));
            let n_anims = anims::write_motions_sjson(
                &table,
                &motions,
                mel_motions.as_deref(),
                arms.as_deref(),
                &motions_sjson,
            )?;
            println!("ZA_Motions: {n_anims} entries");
            std::fs::create_dir_all(&out)?;
            for spec in anims::ARM_SPECS {
                if let Some(filter) = &arms
                    && !filter.iter().any(|a| a.eq_ignore_ascii_case(spec.key))
                {
                    continue;
                }
                let resolved = anims::resolve_motions(&table, spec.key, &motions, mel_motions.as_deref());
                if resolved.is_empty() {
                    continue;
                }
                let mut fallbacks = Vec::new();
                let motion_pairs: Vec<(String, PathBuf)> = resolved
                    .iter()
                    .map(|r| (format!("ZA_{}", r.clip), r.path.clone()))
                    .collect();
                let fb_clips: Vec<&str> = resolved.iter().filter(|r| !r.from_melinoe).map(|r| r.clip.as_str()).collect();
                if !fb_clips.is_empty() {
                    fallbacks.push(format!("motions({}/{}: {})", fb_clips.len(), resolved.len(), fb_clips.join(",")));
                }
                let mut glb_pairs = Vec::new();
                for &(part, _) in spec.parts {
                    let mel_glb = melinoe.as_ref().map(|d| d.join(format!("{part}.glb")));
                    let glb = match mel_glb {
                        Some(ref p) if p.exists() => p.clone(),
                        _ => {
                            fallbacks.push(format!("model({part}.glb)"));
                            models.join(format!("{part}.glb"))
                        }
                    };
                    let mel_tex = melinoe.as_ref().map(|d| d.join(format!("{part}_Color.png")));
                    if !mel_tex.is_some_and(|p| p.exists()) {
                        fallbacks.push(format!("texture({part}_Color.png)"));
                    }
                    glb_pairs.push((format!("ZA_Weapon{part}"), glb));
                }
                let mel_fx = melinoe.as_ref().map(|d| d.join(format!("effects_{}.json", spec.key.to_lowercase())));
                if !mel_fx.is_some_and(|p| p.exists()) {
                    fallbacks.push("effects".into());
                }
                build_motion_gpk(
                    &granny,
                    &gr2.join("Melinoe.gpk"),
                    "Melinoe_Dagger_Base_Idle_00",
                    &out.join(format!("{guid}-{}Motion.gpk", spec.key)),
                    &motion_pairs,
                    true,
                )?;
                build_model_gpk(
                    &granny,
                    &gr2.join("ToolTablet.gpk"),
                    "ToolTablet_Mesh",
                    &out.join(format!("{guid}-{}Model.gpk", spec.key)),
                    0.5,
                    1024,
                    &glb_pairs,
                    true,
                )?;
                if fallbacks.is_empty() {
                    println!("{}: {} clips, full Melinoe style (no fallbacks)", spec.key, resolved.len());
                } else {
                    println!("{}: {} clips, fallback: {}", spec.key, resolved.len(), fallbacks.join("; "));
                }
            }
            defs::build(&source_game, &content, &motions_sjson, melinoe.as_deref(), &guid, &out)?;
            pkg::pack(&source_packages, &models, melinoe.as_deref(), &out, &guid, arms.as_deref())?;
        }
        Command::Dump { gpk, out, filter, fps } => {
            let strings = strings(&granny, &gpk)?;
            std::fs::create_dir_all(&out)?;
            for e in gpk::read(&gpk)?.entries.into_iter().filter(|e| e.name.contains(&filter)) {
                let file = granny.open(e.data, strings.as_ref()).with_context(|| e.name.clone())?;
                let tree = match fps {
                    Some(fps) => file.sample(fps).with_context(|| e.name.clone())?,
                    None => unsafe { granny::to_json(file.tree()?, 0)? },
                };
                std::fs::write(out.join(format!("{}.json", e.name)), serde_json::to_vec(&tree)?)?;
                println!("{}", e.name);
            }
        }
    }
    Ok(())
}
