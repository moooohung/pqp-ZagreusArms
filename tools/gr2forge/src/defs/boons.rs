//! God boon effects: merges each arm's `boons/effects_<arm>.json` variants into its plain effects
//! and generates `boons_data.lua` directly from `boons/boon_table.json`.

use super::{EffectsFile, load_effects};
use crate::Style;
use anyhow::{Context, Result, bail, ensure};
use serde::Deserialize;
use std::collections::{BTreeMap, BTreeSet};
use std::fmt::Write;
use std::path::Path;

#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord)]
pub enum Side {
    Attack,
    Special,
}

pub struct ArmWeapon {
    pub name: String,
    pub side: Side,
    pub props: BTreeMap<String, String>,
    pub projectiles: BTreeSet<String>,
}

pub struct ArmInfo {
    pub key: String,
    pub weapons: Vec<ArmWeapon>,
    pub projectiles: BTreeMap<String, BTreeMap<String, String>>,
}

#[derive(Deserialize)]
struct Row {
    arm: String,
    #[serde(rename = "trait")]
    trait_name: String,
    on: String,
    plain: String,
    effect: String,
    #[serde(default)]
    replaces: Vec<ReplaceRow>,
}

#[derive(Deserialize)]
struct ReplaceRow {
    weapon: String,
    #[serde(default)]
    projectile: Option<String>,
    property: String,
}

#[derive(Default)]
struct TraitInput {
    variants: BTreeMap<String, String>,
    spin: BTreeMap<String, String>,
    replaces: BTreeSet<(String, Option<String>, String)>,
}

#[derive(Default)]
struct TraitSpec {
    weapons: BTreeSet<(String, String, String, String)>,
    projectiles: BTreeSet<(String, String, String, String, String)>,
    spin: BTreeMap<String, String>,
    replaces: BTreeSet<(String, Option<String>, String)>,
}

fn arm_key(arm: &str) -> String {
    let mut chars = arm.chars();
    match chars.next() {
        Some(first) => first.to_uppercase().chain(chars).collect(),
        None => String::new(),
    }
}

fn trait_side(trait_name: &str) -> Result<Side> {
    if trait_name.ends_with("WeaponBoon") {
        Ok(Side::Attack)
    } else if trait_name.ends_with("SpecialBoon") {
        Ok(Side::Special)
    } else {
        bail!("cannot determine Attack/Special side for trait {trait_name}")
    }
}

/// Merges `boons/effects_<arm>.json` clones into the arm's plain `EffectsFile`.
pub fn merge(effects: &mut Option<EffectsFile>, style: &Style, arm: &str) -> Result<()> {
    let Some(path) = style.file(&format!("boons/effects_{}.json", arm.to_lowercase())) else {
        return Ok(());
    };
    let boon = load_effects(&path)?;
    ensure!(
        boon.packages.is_empty(),
        "{arm}: boon effects must not add packages ({})",
        path.display()
    );
    ensure!(
        boon.replace.is_empty(),
        "{arm}: boon effects must not add replace entries ({})",
        path.display()
    );
    let target = effects
        .as_mut()
        .with_context(|| format!("{arm}: boon effects {} require a plain effects file", path.display()))?;
    for (name, spec) in boon.clones {
        ensure!(
            !target.clones.contains_key(&name),
            "{arm}: boon clone {name} collides with an existing effect in {}",
            path.display()
        );
        target.clones.insert(name, spec);
    }
    Ok(())
}

/// Generates `boons_data.lua` and `boons_places.md` in `out` from `boons/boon_table.json` and derived `arms`.
pub fn write_data(style: &Style, out: &Path, arms: &[ArmInfo]) -> Result<()> {
    let Some(path) = style.file("boons/boon_table.json") else {
        return Ok(());
    };
    let bytes = std::fs::read(&path).with_context(|| path.display().to_string())?;
    let rows: Vec<Row> = serde_json::from_slice(&bytes).with_context(|| path.display().to_string())?;
    write_data_derived(&rows, arms, &out.join("boons_data.lua"), Some(&out.join("boons_places.md")))
}

fn write_data_derived(rows: &[Row], arms: &[ArmInfo], dest: &Path, places_dest: Option<&Path>) -> Result<()> {
    let mut inputs: BTreeMap<String, BTreeMap<String, TraitInput>> = BTreeMap::new();
    for row in rows {
        let key = arm_key(&row.arm);
        let input = inputs.entry(key.clone()).or_default().entry(row.trait_name.clone()).or_default();
        if row.on.starts_with("arms.lua spin.") {
            if let Some(prev) = input.spin.insert(row.plain.clone(), row.effect.clone()) {
                ensure!(
                    prev == row.effect,
                    "{key} {}: conflicting spin variant for {}: {prev} vs {}",
                    row.trait_name,
                    row.plain,
                    row.effect
                );
            }
        } else if let Some(prev) = input.variants.insert(row.plain.clone(), row.effect.clone()) {
            ensure!(
                prev == row.effect,
                "{key} {}: conflicting variant for {}: {prev} vs {}",
                row.trait_name,
                row.plain,
                row.effect
            );
        }
        for rep in &row.replaces {
            input.replaces.insert((rep.weapon.clone(), rep.projectile.clone(), rep.property.clone()));
        }
    }

    let arm_map: BTreeMap<&str, &ArmInfo> = arms.iter().map(|a| (a.key.as_str(), a)).collect();
    let mut by_arm: BTreeMap<String, BTreeMap<String, TraitSpec>> = BTreeMap::new();

    for (arm, traits) in &inputs {
        let info = arm_map.get(arm.as_str()).with_context(|| format!("no derived ArmInfo for {arm}"))?;
        for (trait_name, input) in traits {
            let side = trait_side(trait_name)?;
            let mut spec = TraitSpec {
                spin: input.spin.clone(),
                replaces: input.replaces.clone(),
                ..Default::default()
            };
            let mut used: BTreeSet<String> = input.spin.keys().cloned().collect();

            for w in &info.weapons {
                if w.side != side {
                    continue;
                }
                for (prop, val) in &w.props {
                    if let Some(eff) = input.variants.get(val) {
                        spec.weapons.insert((w.name.clone(), prop.clone(), val.clone(), eff.clone()));
                        used.insert(val.clone());
                    }
                }
                for proj in &w.projectiles {
                    if let Some(p_props) = info.projectiles.get(proj) {
                        for (prop, val) in p_props {
                            if let Some(eff) = input.variants.get(val) {
                                spec.projectiles.insert((
                                    w.name.clone(),
                                    proj.clone(),
                                    prop.clone(),
                                    val.clone(),
                                    eff.clone(),
                                ));
                                used.insert(val.clone());
                            }
                        }
                    }
                }
            }

            for (plain, eff) in &input.variants {
                ensure!(
                    used.contains(plain),
                    "{arm} {trait_name}: boon effect {plain} -> {eff} matched no weapon, projectile, or spin place"
                );
            }

            by_arm.entry(arm.clone()).or_default().insert(trait_name.clone(), spec);
        }
    }

    let mut lua = String::from("-- Generated from boons/boon_table.json and derived arm definitions by gr2forge. Do not edit by hand.\nreturn {\n");
    for (arm, traits) in &by_arm {
        writeln!(lua, " {arm}={{")?;
        for (trait_name, spec) in traits {
            writeln!(lua, "  {trait_name}={{")?;
            if !spec.weapons.is_empty() {
                lua.push_str("   weapons={\n");
                for (w, prop, plain, value) in &spec.weapons {
                    writeln!(lua, "    {{weapon={w:?},prop={prop:?},plain={plain:?},value={value:?}}},\n")?;
                }
                lua.push_str("   },\n");
            }
            if !spec.projectiles.is_empty() {
                lua.push_str("   projectiles={\n");
                for (w, p, prop, plain, value) in &spec.projectiles {
                    writeln!(lua, "    {{weapon={w:?},proj={p:?},prop={prop:?},plain={plain:?},value={value:?}}},\n")?;
                }
                lua.push_str("   },\n");
            }
            if !spec.spin.is_empty() {
                lua.push_str("   spin={\n");
                for (plain, value) in &spec.spin {
                    writeln!(lua, "    [{plain:?}]={value:?},\n")?;
                }
                lua.push_str("   },\n");
            }
            if !spec.replaces.is_empty() {
                lua.push_str("   replaces={\n");
                for (w, proj, prop) in &spec.replaces {
                    match proj {
                        Some(p) => writeln!(lua, "    {{weapon={w:?},proj={p:?},prop={prop:?}}},\n")?,
                        None => writeln!(lua, "    {{weapon={w:?},prop={prop:?}}},\n")?,
                    }
                }
                lua.push_str("   },\n");
            }
            lua.push_str("  },\n");
        }
        lua.push_str(" },\n");
    }
    lua.push_str("}\n");
    if let Some(parent) = dest.parent() {
        std::fs::create_dir_all(parent)?;
    }
    std::fs::write(dest, lua).with_context(|| dest.display().to_string())?;

    if let Some(pdest) = places_dest {
        let mut md = String::from("# Derived boon places per arm\n\n");
        for (arm, traits) in &by_arm {
            writeln!(md, "## {arm}\n")?;
            let mut attack_places: BTreeSet<String> = BTreeSet::new();
            let mut special_places: BTreeSet<String> = BTreeSet::new();
            for (trait_name, spec) in traits {
                let target = if trait_name.ends_with("WeaponBoon") {
                    &mut attack_places
                } else {
                    &mut special_places
                };
                for (w, prop, plain, _) in &spec.weapons {
                    target.insert(format!("weapon `{w}`.{prop} (`{plain}`)"));
                }
                for (w, p, prop, plain, _) in &spec.projectiles {
                    target.insert(format!("weapon `{w}` -> projectile `{p}`.{prop} (`{plain}`)"));
                }
                for plain in spec.spin.keys() {
                    target.insert(format!("spin `{plain}` (plugin-played)"));
                }
            }
            md.push_str("### Attack\n");
            for line in &attack_places {
                writeln!(md, "- {line}")?;
            }
            md.push_str("\n### Special\n");
            for line in &special_places {
                writeln!(md, "- {line}")?;
            }
            md.push('\n');
        }
        std::fs::write(pdest, md).with_context(|| pdest.display().to_string())?;
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn merges_variants_and_rejects_collisions_or_extra_metadata() {
        let plain_json = r#"{"version": 1, "packages": [], "replace": {}, "clones": {"ZM_A": {"inherit": "Base"}}}"#;
        let mut plain: Option<EffectsFile> = Some(serde_json::from_str(plain_json).unwrap());
        let dir = std::env::temp_dir().join(format!("gr2forge_boons_test_{}", std::process::id()));
        let boon_dir = dir.join("boons");
        std::fs::create_dir_all(&boon_dir).unwrap();
        let boon_json = r#"{"version": 1, "packages": [], "replace": {}, "clones": {"ZM_A_Zeus": {"inherit": "ZM_A"}}}"#;
        std::fs::write(boon_dir.join("effects_sword.json"), boon_json).unwrap();
        let style = Style { melinoe: dir.clone(), own: dir.join("nonexistent") };
        merge(&mut plain, &style, "Sword").unwrap();
        assert!(plain.as_ref().unwrap().clones.contains_key("ZM_A_Zeus"));
        assert!(merge(&mut plain, &style, "Sword").is_err());
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn derives_places_respects_side_and_fails_on_orphans() {
        let arms = vec![ArmInfo {
            key: "Bow".into(),
            weapons: vec![
                ArmWeapon {
                    name: "WeaponTorch".into(),
                    side: Side::Attack,
                    props: BTreeMap::from([("MinChargeStartFx".into(), "ZM_BowCharge".into())]),
                    projectiles: BTreeSet::new(),
                },
                ArmWeapon {
                    name: "WeaponTorchSpecial".into(),
                    side: Side::Special,
                    props: BTreeMap::from([("MinChargeStartFx".into(), "ZM_BowCharge".into())]),
                    projectiles: BTreeSet::new(),
                },
            ],
            projectiles: BTreeMap::new(),
        }];
        let rows = vec![Row {
            arm: "bow".into(),
            trait_name: "ZeusWeaponBoon".into(),
            on: "ignored".into(),
            plain: "ZM_BowCharge".into(),
            effect: "ZM_BowCharge_Zeus".into(),
            replaces: vec![],
        }];
        let dest = std::env::temp_dir().join(format!("gr2forge_boons_lua_{}.lua", std::process::id()));
        write_data_derived(&rows, &arms, &dest, None).unwrap();
        let out = std::fs::read_to_string(&dest).unwrap();
        let _ = std::fs::remove_file(&dest);
        assert!(out.contains("weapon=\"WeaponTorch\",prop=\"MinChargeStartFx\""));
        assert!(!out.contains("WeaponTorchSpecial"));

        let orphan = vec![Row {
            arm: "bow".into(),
            trait_name: "ZeusWeaponBoon".into(),
            on: "ignored".into(),
            plain: "ZM_DoesNotExist".into(),
            effect: "ZM_DoesNotExist_Zeus".into(),
            replaces: vec![],
        }];
        assert!(write_data_derived(&orphan, &arms, &dest, None).is_err());
    }
}
