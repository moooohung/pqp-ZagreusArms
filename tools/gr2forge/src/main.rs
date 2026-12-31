mod bink;
mod build;
mod gpk;
mod granny;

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
}

fn strings<'a>(granny: &'a granny::Granny, gpk: &std::path::Path) -> Result<Option<granny::File<'a>>> {
    match std::fs::read(gpk.with_extension("sdb")) {
        Ok(bytes) => Ok(Some(granny.open(bytes, None).context("string database")?)),
        Err(_) => Ok(None),
    }
}

fn main() -> Result<()> {
    let cli = Cli::parse();
    let granny = granny::Granny::load(&cli.ship)?;
    match cli.command {
        Command::List { gpk } => {
            let g = gpk::read(&gpk)?;
            println!("granny {} gpk version {} entries {}", granny.version()?, g.version, g.entries.len());
            for e in g.entries {
                println!("{}\t{}", e.name, e.data.len());
            }
        }
        Command::Movie { bik, npy } => bink::decode(&cli.ship, &bik, &npy)?,
        Command::Build { gpk, template, out, motions } => {
            let strings = strings(&granny, &gpk)?;
            let source = gpk::read(&gpk)?;
            let entry = source.entries.iter().find(|e| e.name == template).context("no such template")?;
            let mut entries = Vec::new();
            let temp = out.with_extension("gr2");
            for path in motions {
                let name = path.file_stem().context("motion name")?.to_string_lossy().into_owned();
                let motion = serde_json::from_slice(&std::fs::read(&path)?)?;
                let base = granny.open(entry.data.clone(), strings.as_ref())?;
                let n = build::animation(&granny, &base, &motion, &temp).with_context(|| name.clone())?;
                let data = std::fs::read(&temp)?;
                println!("{name}\t{n} tracks\t{} bytes", data.len());
                entries.push(gpk::Entry { name, data });
            }
            std::fs::remove_file(&temp)?;
            gpk::write(&out, &gpk::Gpk { version: source.version, entries })?;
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
