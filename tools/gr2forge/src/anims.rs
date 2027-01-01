use crate::sjson::Value as Sjson;
use anyhow::{Context, Result};
use regex::Regex;
use serde::Deserialize;
use std::collections::{BTreeMap, BTreeSet};
use std::path::{Path, PathBuf};

const R: &str = "Melinoe_Rig:weaponHand_00_R_JNT";
const L: &str = "Melinoe_Rig:weaponHand_00_L_JNT";
const IDLE: &str = "MelinoeIdleWeaponless";
const SILENT: &[&str] = &[
    "/SFX/Player Sounds/ZagreusBowRapidFire",
    "/SFX/Player Sounds/HadesSpearStab",
    "/VO/ZagreusEmotes/EmoteCharging_Bow",
];

pub struct ArmSpec {
    pub key: &'static str,
    pub base: &'static str,
    pub parts: &'static [(&'static str, &'static str)],
}

pub const ARM_SPECS: &[ArmSpec] = &[
    ArmSpec { key: "Sword", base: "MelinoeBaseDaggerAnimations", parts: &[("Sword", R)] },
    ArmSpec { key: "Spear", base: "MelinoeBaseAnimation", parts: &[("Spear", L)] },
    ArmSpec { key: "Shield", base: "MelinoeBaseAnimation", parts: &[("Shield", L)] },
    ArmSpec { key: "Bow", base: "MelinoeBaseTorchAnimations", parts: &[("Bow", R)] },
    ArmSpec { key: "Fist", base: "MelinoeBaseSuitAnimations", parts: &[("FistR", R), ("FistL", L)] },
    ArmSpec { key: "Gun", base: "MelinoeBaseAnimation", parts: &[("Gun", R)] },
];

#[derive(Deserialize)]
pub struct ClipSpec {
    #[serde(default)]
    pub loop_: bool,
    #[serde(rename = "loop", default)]
    pub is_loop: bool,
    #[serde(default)]
    pub chain: Option<String>,
    #[serde(default)]
    pub cancel: bool,
    #[serde(rename = "noInteract", default)]
    pub no_interact: bool,
    #[serde(rename = "noRotate", default)]
    pub no_rotate: bool,
    #[serde(default)]
    pub restart: bool,
    #[serde(rename = "moveSpeed", default)]
    pub move_speed: Option<serde_json::Value>,
    #[serde(rename = "fixedTime", default)]
    pub fixed_time: bool,
    #[serde(default)]
    pub events: Vec<(f64, String, String)>,
}

impl ClipSpec {
    fn loops(&self) -> bool {
        self.is_loop || self.loop_
    }
}

pub type ClipTable = BTreeMap<String, BTreeMap<String, ClipSpec>>;

pub fn load_clips(path: &Path) -> Result<ClipTable> {
    let bytes = std::fs::read(path).with_context(|| path.display().to_string())?;
    serde_json::from_slice(&bytes).with_context(|| path.display().to_string())
}

pub fn anim_name(arm: &str, clip: &str) -> String {
    let c = clip.strip_prefix("Zagreus").unwrap_or(clip);
    let c = c.strip_prefix(arm).unwrap_or(c);
    format!("ZA_{arm}_{c}")
}

/// Resolved motion JSON path for a clip, preferring Melinoe style over fallback.
pub struct ResolvedMotion {
    pub clip: String,
    pub path: PathBuf,
    pub from_melinoe: bool,
}

pub fn resolve_motions(
    table: &ClipTable,
    arm: &str,
    orig_motions: &Path,
    melinoe_motions: Option<&Path>,
    omega_motions: Option<&Path>,
) -> Vec<ResolvedMotion> {
    let Some(clips) = table.get(arm) else { return Vec::new() };
    let mut out = Vec::new();
    let mut seen = BTreeSet::new();
    for clip in clips.keys() {
        let fname = format!("ZA_{clip}.json");
        if let Some(mdir) = melinoe_motions {
            let p = mdir.join(&fname);
            if p.exists() {
                seen.insert(clip.clone());
                out.push(ResolvedMotion { clip: clip.clone(), path: p, from_melinoe: true });
                continue;
            }
        }
        let p = orig_motions.join(&fname);
        if p.exists() {
            seen.insert(clip.clone());
            out.push(ResolvedMotion { clip: clip.clone(), path: p, from_melinoe: false });
        }
    }
    if let Some(dir) = omega_motions
        && let Ok(entries) = std::fs::read_dir(dir)
    {
        let mut extra: Vec<(String, PathBuf)> = entries
            .flatten()
            .map(|e| e.path())
            .filter(|p| p.extension().is_some_and(|e| e == "json"))
            .filter_map(|p| {
                let stem = p.file_stem()?.to_str()?;
                let clip = stem.strip_prefix("ZA_")?.to_owned();
                (!seen.contains(&clip)).then_some((clip, p))
            })
            .collect();
        extra.sort_by(|a, b| a.0.cmp(&b.0));
        for (clip, path) in extra {
            out.push(ResolvedMotion { clip, path, from_melinoe: true });
        }
    }
    out
}

fn omega_spec(clip: &str, ready: &BTreeSet<String>) -> ClipSpec {
    let chain = if let Some(prefix) = clip.strip_suffix("Start") {
        let hold = format!("{prefix}Hold");
        ready.contains(&hold).then_some(hold)
    } else if clip == "ZagreusFistOmegaSpecialPull" {
        Some("ZagreusFistAerialUpperCut_Fire".into())
    } else if clip == "ZagreusGunOmegaAttackFire" {
        Some("ZagreusGunIdleLoop".into())
    } else {
        None
    };
    ClipSpec {
        loop_: false,
        is_loop: clip.ends_with("Hold"),
        chain,
        cancel: false,
        no_interact: true,
        no_rotate: false,
        restart: false,
        move_speed: None,
        fixed_time: false,
        events: Vec::new(),
    }
}

fn json_num_to_sjson(v: &serde_json::Value) -> Option<Sjson> {
    match v {
        serde_json::Value::Number(n) => Some(Sjson::Bare(n.to_string())),
        serde_json::Value::Bool(b) => Some(Sjson::Bare(if *b { "true" } else { "false" }.into())),
        serde_json::Value::String(s) => Some(Sjson::Text(s.clone())),
        _ => None,
    }
}

fn frame_rows(events: &[(f64, String, String)]) -> Vec<Sjson> {
    let mut at: BTreeMap<i64, Vec<(String, String)>> = BTreeMap::new();
    for (t, kind, v) in events {
        // Frames of a model animation do not know `VisualFx` here.
        if SILENT.contains(&v.as_str()) || kind == "VisualFx" {
            continue;
        }
        let frame = t.round() as i64;
        let val = match v.strip_prefix("ZC_") {
            Some(rest) => format!("ZA_{rest}"),
            None => v.clone(),
        };
        let row = at.entry(frame).or_default();
        match row.iter_mut().find(|(k, _)| k == kind) {
            Some((_, existing)) => *existing = val,
            None => row.push((kind.clone(), val)),
        }
    }
    at.into_iter()
        .map(|(frame, mut fields)| {
            let has_r = fields.iter().any(|(k, _)| k == "FootstepFxR");
            let has_l = fields.iter().any(|(k, _)| k == "FootstepFxL");
            // Both feet share one slot in the engine, so the idle foot must be cleared.
            if has_r || has_l {
                if !has_r {
                    fields.push(("FootstepFxR".into(), String::new()));
                }
                if !has_l {
                    fields.push(("FootstepFxL".into(), String::new()));
                }
            }
            let mut table = Vec::with_capacity(fields.len() + 1);
            table.push(("Frame".into(), Sjson::Bare(frame.to_string())));
            for (k, v) in fields {
                table.push((k, Sjson::Text(v)));
            }
            Sjson::Table(table)
        })
        .collect()
}

pub fn write_motions_sjson(
    table: &ClipTable,
    orig_motions: &Path,
    melinoe_motions: Option<&Path>,
    omega_for: &dyn Fn(&str) -> Option<PathBuf>,
    only_arms: Option<&[String]>,
    out_path: &Path,
) -> Result<usize> {
    let held = Regex::new(r"Charge|Start$|_Start|Pull|Antic")?;
    let blend_re = Regex::new(r"(Run|RunStop|Stop|Idle|IdleLoop)$")?;
    let spear_blend_re = Regex::new(r"(Charge[123]|SpinStart|ThrowCharge)$")?;
    let bow_blend_re = Regex::new(r"(Start|StartCancel)$")?;
    // A fast press cuts these blows early; a longer blend would soften the rhythm.
    let fist_blend_re = Regex::new(r"FlurryPunch_(Charge[2-5]|ReturnToIdle1)$")?;
    let mut entries = Vec::new();
    for spec in ARM_SPECS {
        if let Some(filter) = only_arms
            && !filter.iter().any(|a| a.eq_ignore_ascii_case(spec.key))
        {
            continue;
        }
        let omega_dir = omega_for(spec.key);
        let resolved = resolve_motions(table, spec.key, orig_motions, melinoe_motions, omega_dir.as_deref());
        if resolved.is_empty() {
            continue;
        }
        let ready: BTreeSet<String> = resolved.iter().map(|r| r.clip.clone()).collect();
        let clips = &table[spec.key];
        for &(part, _) in spec.parts {
            entries.push(Sjson::Table(vec![
                ("Name".into(), Sjson::Text(format!("ZA_Weapon{part}"))),
                ("GrannyModel".into(), Sjson::Text(format!("ZA_Weapon{part}_Mesh"))),
                ("GrannyAnimation".into(), Sjson::Text("null".into())),
                ("Loop".into(), Sjson::Bare("true".into())),
                ("Enable3DShadow".into(), Sjson::Bare("true".into())),
            ]));
        }
        if spec.key == "Spear" && ready.contains("ZagreusSpearThrowFireReturn") {
            entries.push(Sjson::Table(vec![
                ("Name".into(), Sjson::Text("ZA_WeaponSpear_Return".into())),
                ("InheritFrom".into(), Sjson::Text("ZA_WeaponSpear".into())),
                ("Alpha".into(), Sjson::Bare("0".into())),
                (
                    "Frames".into(),
                    Sjson::List(vec![
                        Sjson::Table(vec![
                            ("Frame".into(), Sjson::Bare("0".into())),
                            ("Alpha".into(), Sjson::Bare("0".into())),
                        ]),
                        Sjson::Table(vec![
                            ("Frame".into(), Sjson::Bare("10".into())),
                            ("Alpha".into(), Sjson::Bare("1".into())),
                        ]),
                    ]),
                ),
            ]));
        }
        let attachments: Vec<Sjson> = spec
            .parts
            .iter()
            .map(|&(part, bone)| {
                Sjson::Table(vec![
                    ("Name".into(), Sjson::Text(format!("ZA_Weapon{part}"))),
                    ("ToBone".into(), Sjson::Text(bone.into())),
                ])
            })
            .collect();
        entries.push(Sjson::Table(vec![
            ("Name".into(), Sjson::Text(format!("ZA_{}_Base", spec.key))),
            ("InheritFrom".into(), Sjson::Text(spec.base.into())),
            ("GrannyAnimation".into(), Sjson::Text("Melinoe_NoWeapon_Base_Idle_00".into())),
            ("Attachments".into(), Sjson::List(attachments)),
        ]));
        for r in &resolved {
            let synth;
            let c = match clips.get(&r.clip) {
                Some(c) => c,
                None => {
                    synth = omega_spec(&r.clip, &ready);
                    &synth
                }
            };
            let spear_return = spec.key == "Spear" && r.clip == "ZagreusSpearThrowFireReturn";
            let parent = if (spec.key == "Shield" && r.clip == "ZagreusShieldThrow")
                || (spec.key == "Spear"
                    && matches!(
                        r.clip.as_str(),
                        "ZagreusSpearThrowFire" | "ZagreusSpearThrowFireReturnToIdle" | "ZagreusSpearThrowFireReturn"
                    ))
            {
                spec.base.to_owned()
            } else {
                format!("ZA_{}_Base", spec.key)
            };
            let mut row = vec![
                ("Name".into(), Sjson::Text(anim_name(spec.key, &r.clip))),
                ("InheritFrom".into(), Sjson::Text(parent)),
                ("GrannyAnimation".into(), Sjson::Text(format!("ZA_{}", r.clip))),
            ];
            if spear_return {
                row.push((
                    "Attachments".into(),
                    Sjson::List(vec![Sjson::Table(vec![
                        ("Name".into(), Sjson::Text("ZA_WeaponSpear_Return".into())),
                        ("ToBone".into(), Sjson::Text(L.into())),
                    ])]),
                ));
            }
            let chain = c
                .chain
                .as_deref()
                .filter(|s| !s.is_empty() && *s != "null")
                .map(|s| s.strip_prefix("ZC_").unwrap_or(s));
            if c.loops() {
                row.push(("Loop".into(), Sjson::Bare("true".into())));
            } else if let Some(ch) = chain {
                let target = if ready.contains(ch) { anim_name(spec.key, ch) } else { IDLE.into() };
                row.push(("ChainTo".into(), Sjson::Text(target)));
            } else if held.is_match(&r.clip) {
                row.push(("HoldLastFrame".into(), Sjson::Bare("true".into())));
            } else {
                row.push(("ChainTo".into(), Sjson::Text(IDLE.into())));
            }
            if c.cancel {
                row.push(("CancelOnOwnerMove".into(), Sjson::Bare("true".into())));
            }
            if c.no_interact {
                row.push(("DisableOwnerManualInteract".into(), Sjson::Bare("true".into())));
            }
            if c.no_rotate {
                row.push(("DisableOwnerRotation".into(), Sjson::Bare("true".into())));
            }
            if c.restart {
                row.push(("AllowRestart".into(), Sjson::Bare("true".into())));
            }
            if let Some(ms) = &c.move_speed
                && !ms.is_null()
                && let Some(v) = json_num_to_sjson(ms)
            {
                row.push(("NativeMoveSpeed".into(), v));
            }
            if c.fixed_time {
                row.push(("TimeModifierFraction".into(), Sjson::Bare("0".into())));
            }
            let frames = frame_rows(&c.events);
            if !frames.is_empty() {
                row.push(("Frames".into(), Sjson::List(frames)));
            }
            let blends: &[(&str, &str)] = if spec.key == "Fist" && fist_blend_re.is_match(&r.clip) {
                &[("BlendTransitionFromAll", "3")]
            } else if r.clip == "ZagreusGunFire" {
                // Only out of running: the shot restarts itself and must not blend with itself.
                &[("ZA_Gun_Run", "6"), ("ZA_Gun_Stop", "6")]
            } else if blend_re.is_match(&r.clip)
                || (spec.key == "Spear" && spear_blend_re.is_match(&r.clip))
                || (spec.key == "Bow" && bow_blend_re.is_match(&r.clip))
            {
                &[("BlendTransitionFromAll", "6")]
            } else {
                &[]
            };
            if !blends.is_empty() {
                let rows = blends.iter().map(|&(from, frames)| {
                    Sjson::Table(vec![
                        ("BlendTransitionFrom".into(), Sjson::Text(from.into())),
                        ("Duration".into(), Sjson::Bare(frames.into())),
                    ])
                });
                row.push(("Blends".into(), Sjson::List(rows.collect())));
            }
            entries.push(Sjson::Table(row));
        }
    }
    if let Some(parent) = out_path.parent() {
        std::fs::create_dir_all(parent)?;
    }
    let mut out = String::new();
    Sjson::Table(vec![("Animations".into(), Sjson::List(entries.clone()))]).write(&mut out, 0);
    out.push('\n');
    std::fs::write(out_path, out).with_context(|| out_path.display().to_string())?;
    Ok(entries.len())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn bow_attaches_to_right_hand() {
        let bow = ARM_SPECS.iter().find(|a| a.key == "Bow").expect("Bow spec");
        assert_eq!(bow.parts, &[("Bow", R)]);
    }

    #[test]
    fn spear_attaches_to_left_hand() {
        let spear = ARM_SPECS.iter().find(|a| a.key == "Spear").expect("Spear spec");
        assert_eq!(spear.parts, &[("Spear", L)]);
    }

    #[test]
    fn frame_rows_filters_silent_and_clears_footsteps() {
        let events = vec![
            (0.0, "Sound".into(), SILENT[0].into()),
            (1.0, "Sound".into(), "/SFX/SwordSwing".into()),
            (2.0, "FootstepFxR".into(), "ZC_Dust".into()),
        ];
        let rows = frame_rows(&events);
        assert_eq!(rows.len(), 2);
        let mut s = String::new();
        Sjson::List(rows).write(&mut s, 0);
        assert!(!s.contains(SILENT[0]));
        assert!(s.contains("\"/SFX/SwordSwing\""));
        assert!(s.contains("FootstepFxR = \"ZA_Dust\""));
        assert!(s.contains("FootstepFxL = \"\""));
    }
}
