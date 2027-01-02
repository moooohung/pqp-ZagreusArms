//! Turns the converted Hades I definitions into the files the plugin and the engine read directly.
//!
//! Every arm keeps the Hades II weapon slots, so boons and hammers still apply. A source weapon
//! without a slot becomes an extra weapon named `ZA_<source>`.

pub mod boons;
pub mod omega;

use crate::Style;
use crate::sjson::{Value, parse};
use anyhow::{Context, Result, ensure};
use serde::Deserialize;
use std::collections::{BTreeMap, BTreeSet, HashMap, HashSet, VecDeque};
use std::fmt::Write;
use std::path::Path;

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct EffectsFile {
    version: u32,
    #[serde(default)]
    packages: Vec<String>,
    replace: BTreeMap<String, Option<String>>,
    #[serde(default)]
    clones: BTreeMap<String, CloneSpec>,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct CloneSpec {
    inherit: String,
    #[serde(default)]
    clear_create: bool,
    #[serde(default)]
    create: Vec<String>,
    #[serde(default)]
    overrides: serde_json::Map<String, serde_json::Value>,
}

fn json_to_sjson(v: &serde_json::Value) -> Value {
    match v {
        serde_json::Value::Null => Value::Bare("null".into()),
        serde_json::Value::Bool(b) => Value::Bare(if *b { "true" } else { "false" }.into()),
        serde_json::Value::Number(n) => Value::Bare(n.to_string()),
        serde_json::Value::String(s) => Value::Text(s.clone()),
        serde_json::Value::Array(items) => Value::List(items.iter().map(json_to_sjson).collect()),
        serde_json::Value::Object(map) => {
            Value::Table(map.iter().map(|(k, v)| (k.clone(), json_to_sjson(v))).collect())
        }
    }
}

fn load_effects(path: &Path) -> Result<EffectsFile> {
    let bytes = std::fs::read(path).with_context(|| path.display().to_string())?;
    let ef: EffectsFile = serde_json::from_slice(&bytes).with_context(|| path.display().to_string())?;
    ensure!(ef.version == 1, "unsupported effects version {} in {}", ef.version, path.display());
    Ok(ef)
}

fn clone_entry(name: &str, spec: &CloneSpec) -> Value {
    let mut rows = vec![
        ("Name".to_owned(), Value::Text(name.to_owned())),
        ("InheritFrom".to_owned(), Value::Text(spec.inherit.clone())),
    ];
    if spec.clear_create {
        rows.push(("ClearCreateAnimations".to_owned(), Value::Bare("true".into())));
    }
    for (k, v) in &spec.overrides {
        rows.push((k.clone(), json_to_sjson(v)));
    }
    if !spec.create.is_empty() {
        rows.push((
            "CreateAnimations".to_owned(),
            Value::List(
                spec.create
                    .iter()
                    .map(|n| Value::Table(vec![("Name".to_owned(), Value::Text(n.clone()))]))
                    .collect(),
            ),
        ));
    }
    Value::Table(rows)
}

struct Arm {
    key: &'static str,
    slots: &'static [(&'static str, &'static str)],
    extra: &'static [&'static str],
}

/// Parent, scale and offsets that put the big weapon where the host's own stands in the aspect list.
fn upgrade_screen(key: &str) -> Option<(&'static str, f32, f32, f32)> {
    match key {
        "Spear" => Some(("WeaponStaffFloatingIdleVertical", 0.72, 0.0, 119.0)),
        "Bow" => Some(("WeaponTorchFloatingIdleVertical", 0.73, 0.0, 184.0)),
        "Fist" => Some(("WeaponSuitFloatingIdleVertical", 1.75, -20.0, 100.0)),
        "Gun" => Some(("WeaponLobFloatingIdleVertical", 1.03, -4.0, 185.0)),
        _ => None,
    }
}

const ARMS: &[Arm] = &[
    Arm {
        key: "Sword",
        slots: &[
            ("SwordWeapon", "WeaponDagger"),
            ("SwordWeapon2", "WeaponDagger2"),
            ("SwordWeapon3", "WeaponDaggerMultiStab"),
            ("SwordWeaponDash", "WeaponDaggerDash"),
            ("SwordParry", "WeaponDaggerThrow"),
        ],
        extra: &[],
    },
    Arm {
        key: "Spear",
        slots: &[
            ("SpearWeapon", "WeaponStaffSwing"),
            ("SpearWeapon2", "WeaponStaffSwing2"),
            ("SpearWeapon3", "WeaponStaffSwing3"),
            ("SpearWeaponDash", "WeaponStaffDash"),
            ("SpearWeaponSpin", "WeaponStaffSwing5"),
            ("SpearWeaponThrow", "WeaponStaffBall"),
        ],
        extra: &["SpearWeaponThrowReturn", "SpearRushWeapon"],
    },
    Arm {
        key: "Shield",
        slots: &[
            ("ShieldWeapon", "WeaponAxe"),
            ("ShieldWeaponDash", "WeaponAxeDash"),
            ("ShieldWeaponRush", "WeaponAxeSpin"),
            ("ShieldThrow", "WeaponAxeSpecial"),
        ],
        extra: &[],
    },
    Arm {
        key: "Bow",
        slots: &[("BowWeapon", "WeaponTorch"), ("BowSplitShot", "WeaponTorchSpecial")],
        extra: &["BowWeaponDash"],
    },
    Arm {
        key: "Fist",
        slots: &[
            ("FistWeapon", "WeaponSuit"),
            ("FistWeapon2", "WeaponSuit2"),
            ("FistWeapon3", "WeaponSuitDouble"),
            ("FistWeaponDash", "WeaponSuitDash"),
            ("FistWeaponSpecial", "WeaponSuitRanged"),
        ],
        extra: &["FistWeapon4", "FistWeapon5", "FistWeaponSpecialDash"],
    },
    Arm {
        key: "Gun",
        slots: &[("GunWeapon", "WeaponLob"), ("GunGrenadeToss", "WeaponLobSpecial")],
        extra: &["GunWeaponDash"],
    },
];

/// Weapon properties the engine accepts on an equipped weapon.
const PROPERTIES: &[&str] = &[
    "AcceptTriggerLockRequests", "AddControlOnChargeCancel", "AddControlOnFire", "AddOnFire", "AimLineAnimation",
    "AllowExternalForceRelease", "AllowMultiFireRequest", "AutoLock", "AutoLockArcDistance", "AutoLockRange",
    "BarrelLength", "BlockMoveInput", "CanCancelDisables", "CancelChargeOnControlRemoved", "CancelChargeOnRelease",
    "CancelMovement", "ChargeCancelGraphic", "ChargeCancelMovement", "ChargeDamageMultiplier", "ChargeFx",
    "ChargeRangeMultiplier", "ChargeSpeedMultiplier", "ChargeStartAnimation", "ChargeStartFx", "ChargeTime",
    "ChargeVelocityMultiplier", "ClearFireRequestOnSwap", "ClipSize", "ControlWindow", "Cooldown", "FireFx", "FireFx2",
    "FireGraphic", "FireOnRelease", "ForceReleaseOnFire", "ForceReleaseOnSwap", "FullyAutomatic", "IgnoreForceCooldown",
    "IgnoreOwnerAttackDisabled", "IgnoreTriggerLockDuringCooldown", "LockTrigger", "LockTriggerForCharge",
    "LockTriggerForMinCharge", "LockTriggerTransferFromOnSwap", "ManualAiming", "ManualAimingInitialOffset",
    "MinChargeStartFx", "MinChargeTime", "MinChargeToFire", "NumProjectiles", "PerfectChargeDamageMultiplier",
    "PerfectChargeRangeMultiplier", "PerfectChargeSpeedMultiplier", "PerfectChargeVelocityMultiplier",
    "PerfectChargeWindowDuration", "PriorityFireRequest", "Projectile",
    "ProjectileAngleOffset",
    "ProjectileAngleStartOffset", "ProjectileInterval", "ProjectileIntervalStart", "ProjectileOffsetStart",
    "ProjectileSpacing", "ReloadTime", "RemoveControlOnCharge", "RemoveControlOnFire", "RootOwnerWhileFiring",
    "Scatter", "ScatterCap", "ScatterSubside", "SelfVelocity", "SelfVelocityCap", "SetCompleteAngleOnCharge", "SetCompleteAngleOnFire", "SetTargetAngleOnRequest",
    "ShowFreeAimLine", "Spread", "SwapOnFire", "TargetReticleAnimation", "Type", "UseTargetAngle", "WeaponRange",
];

/// Angle-valued properties: definition files give degrees, a property change takes radians.
/// The scatter values stay degrees: given radians the gun's bullets fly in one line.
const ANGLES: &[&str] = &[
    "AutoLockArcDistance", "ProjectileAngleOffset", "ProjectileAngleStartOffset", "Spread",
];

/// What a slot must lose when the source weapon has no such value.
const CLEARED: &[(&str, &str)] = &[
    ("AddControlOnFire", "\"null\""),
    ("AddOnFire", "\"null\""),
    ("ChargeCancelGraphic", "\"null\""),
    ("ChargeFx", "\"null\""),
    ("ChargeStartAnimation", "\"null\""),
    ("ChargeStartFx", "\"null\""),
    ("FireEndGraphic", "\"null\""),
    ("FireFx", "\"null\""),
    ("FireFx2", "\"null\""),
    ("NumProjectiles", "1"),
    ("ProjectileAngleOffset", "0"),
    ("ProjectileAngleStartOffset", "0"),
    ("ProjectileInterval", "0"),
    ("ProjectileIntervalStart", "0"),
    ("RemoveControlOnFire", "\"null\""),
    ("SelfVelocity", "0"),
    ("SwapOnFire", "\"null\""),
    ("MinChargeStartFx", "\"null\""),
    // A Hades I weapon without a type is a GUN.
    ("Type", "\"GUN\""),
];

/// The vanilla Argent Skull special is a BLINK and stays one whatever `Type` says: these are
/// the values its Hel aspect uses to fire without moving her.
const STANDING_BLINK: &[(&str, &str)] = &[
    ("WeaponRange", "1"),
    ("BlinkMaxRange", "1"),
    ("BlinkDetonateOnInterval", "0"),
    ("BlinkDetonateAtOrigin", "true"),
    ("BlinkDisableBehavior", "true"),
    ("ChargeRangeMultiplier", "0"),
    ("ChargeSpeedMultiplier", "0"),
    ("UnblockedBlinkFx", "\"null\""),
    // The dash takes Attack away while it charges and gives it back when it fires.
    ("RemoveControlOnCharge", "\"null\""),
    ("AddControlOnChargeCancel", "\"null\""),
];

/// Vanilla movement and the source clips that replace it, best first.
const LOCOMOTION: &[(&str, &[&str])] = &[
    ("MelinoeIdle", &["Idle", "IdleLoop"]),
    ("MelinoeRun", &["Run"]),
    ("MelinoeStart", &["Run"]),
    ("MelinoeStop", &["RunStop", "Stop"]),
];

const GRAPHICS: &[&str] = &["ChargeStartAnimation", "FireGraphic", "ChargeCancelGraphic"];

/// Effects whose frames are in no package of either game.
const UNSHIPPED: &[&str] = &["ZC_SmallExplosionSparks"];

/// The controls the thrown spear hands over: a second press rushes to it, Attack calls it back.
/// Hades II recalls nothing by itself, so the plugin does what follows each press.
const SPEAR_THROW: &[(&str, &str)] = &[
    ("SwapOnFire", "ZA_SpearRush"),
    ("AddControlOnFire", "ZA_SpearWeaponThrowReturn"),
    ("RemoveControlOnFire", "WeaponStaffSwing"),
    ("RemoveControlOnFire2", "WeaponStaffSwing2"),
    ("RemoveControlOnFire3", "WeaponStaffSwing3"),
    ("RemoveControlOnFire4", "WeaponStaffDash"),
];

fn set(rows: &mut Vec<(String, Value)>, key: &str, value: &str) {
    rows.retain(|(k, _)| k != key);
    rows.push((key.to_owned(), Value::Text(value.to_owned())));
}

/// The source swaps these in by itself; here they sit beside the slots and answer their own buttons.
fn spear_rules(name: &str, rows: &mut Vec<(String, Value)>) {
    const CONTROLS: &[&str] = &["SwapOnFire", "AddControlOnFire", "AddControlOnFire2", "RemoveControlOnFire"];
    match name {
        "SpearRushWeapon" => {
            rows.retain(|(k, _)| !CONTROLS.contains(&k.as_str()) && k != "Control" && k != "Enabled");
            for (k, v) in rows.iter_mut() {
                if let ("Effects", Value::List(effects)) = (k.as_str(), v) {
                    effects.retain(|e| e.name() != Some("ZA_SpearRushBonus"));
                }
            }
        }
        "SpearWeaponThrowReturn" => {
            rows.retain(|(k, _)| !CONTROLS.contains(&k.as_str()) && !k.starts_with("RemoveControlOnFire"));
            // Both answer a button only while the spear is thrown; the plugin enables them then.
            rows.retain(|(k, _)| k != "Enabled");
            rows.push(("Enabled".to_owned(), Value::Bare("false".into())));
            for (key, value) in [
                ("Control", "Attack2"),
                ("Projectile", "null"),
                ("AddControlOnFire", "WeaponStaffSwing"),
                ("AddControlOnFire2", "WeaponStaffSwing5"),
                ("RemoveControlOnFire", "ZA_SpearWeaponThrowReturn"),
                ("RemoveControlOnFire2", "ZA_SpearRush"),
            ] {
                set(rows, key, value);
            }
        }
        _ => {}
    }
}

/// The press that rushes to the landed spear, then hands the button back to the throw.
fn spear_rush_trigger() -> Result<Value> {
    parse(
        "{ Name = \"ZA_SpearRush\" Control = \"Attack3\" Type = \"GUN\" Projectile = \"null\" ClipSize = 1 \
         ChargeTime = 0 FullyAutomatic = false FireOnRelease = false Cooldown = 0.05 Enabled = false \
         SwapOnFire = \"WeaponStaffBall\" AddControlOnFire = \"WeaponStaffSwing\" \
         AddControlOnFire2 = \"WeaponStaffSwing5\" RemoveControlOnFire = \"ZA_SpearWeaponThrowReturn\" }",
    )
}

/// What the plugin drives itself from the game's weapon events, with the source values. An effect is
/// named only when the arm's effects define it.
fn events(arm: &str, effects: Option<&EffectsFile>) -> String {
    let anim = |key: &str, name: &str| {
        if effects.is_some_and(|ef| ef.clones.contains_key(name)) { format!(",{key}={name:?}") } else { String::new() }
    };
    match arm {
        "Spear" => format!(
            ",spin={{slot=\"WeaponStaffSwing5\"{},stages={{{{wait=0.33,projectile=\"ZA_SpearWeaponSpin2\"{}}},\
             {{wait=0.66,projectile=\"ZA_SpearWeaponSpin3\"{}}}}}}}",
            anim("charge", "ZM_SpearSpinCharge"),
            anim("anim", "ZM_SpearSpinStage"),
            anim("anim", "ZM_SpearSpinStageMax"),
        ),
        // Hades I: GunWeapon MaxAmmo, ReloadDelay and ActiveReloadTime.
        "Gun" => format!(
            ",reload={{slot=\"WeaponLob\",rounds=12,delay=0.2,time=0.75{}{}{}}}",
            anim("start", "ZM_GunReload"),
            anim("done", "ZM_GunReloadDone"),
            anim("empty", "ZM_GunEmpty"),
        ),
        _ => String::new(),
    }
}

/// Source sounds without an event in Hades II.
const SILENT: &[&str] = &[
    "/SFX/Player Sounds/GunHomingProjectileLoop",
    "/SFX/Player Sounds/ZagreusBowRapidFire",
    "/SFX/Player Sounds/ZagreusGunGrenadeGasReleaseFly",
    "/SFX/Player Sounds/HadesSpearStab",
];

type Index = HashMap<String, Value>;

fn load(path: &Path, field: &str) -> Result<Vec<Value>> {
    let text = std::fs::read_to_string(path).with_context(|| path.display().to_string())?;
    let data = parse(&text).with_context(|| path.display().to_string())?;
    Ok(data.get(field).with_context(|| format!("{} has no {field}", path.display()))?.list().to_vec())
}

fn index(rows: Vec<Value>) -> Index {
    rows.into_iter().filter_map(|e| Some((e.name()?.to_owned(), e))).collect()
}

struct Converter<'a> {
    fx: Index,
    projectiles: Index,
    vanilla: HashSet<String>,
    motions: HashSet<String>,
    weapons: HashMap<&'a str, String>,
    arm: &'static str,
    effects: Option<EffectsFile>,
    queue: VecDeque<String>,
    seen: BTreeSet<String>,
    unknown: BTreeSet<String>,
}

impl Converter<'_> {
    fn lookup_effect(&self, name: &str) -> Option<Option<&str>> {
        let ef = self.effects.as_ref()?;
        if let Some(v) = ef.replace.get(name) {
            return Some(v.as_deref());
        }
        if let Some(rest) = name.strip_prefix("ZC_") {
            let za = format!("ZA_{rest}");
            if let Some(v) = ef.replace.get(&za) {
                return Some(v.as_deref());
            }
            if let Some(v) = ef.replace.get(rest) {
                return Some(v.as_deref());
            }
        } else if let Some(rest) = name.strip_prefix("ZA_") {
            let zc = format!("ZC_{rest}");
            if let Some(v) = ef.replace.get(&zc) {
                return Some(v.as_deref());
            }
            if let Some(v) = ef.replace.get(rest) {
                return Some(v.as_deref());
            }
        }
        None
    }

    fn motion(&self, clip: &str) -> Option<String> {
        let clip = clip.strip_prefix("Zagreus")?;
        let name = format!("ZA_{}_{}", self.arm, clip.strip_prefix(self.arm).unwrap_or(clip));
        self.motions.contains(&name).then_some(name)
    }

    /// The new name of a referenced thing, or `None` when it does not exist here.
    fn rename(&mut self, name: &str) -> Option<String> {
        if UNSHIPPED.contains(&name) {
            self.unknown.insert(format!("{name}, its frames are in no package"));
            return None;
        }
        let Some(source) = name.strip_prefix("ZC_") else {
            return (!SILENT.contains(&name)).then(|| name.to_owned());
        };
        if source.starts_with("Zagreus") {
            return self.motion(source);
        }
        if self.fx.contains_key(name) || self.projectiles.contains_key(name) {
            if self.seen.insert(name.to_owned()) {
                self.queue.push_back(name.to_owned());
            }
            return Some(format!("ZA_{source}"));
        }
        None
    }

    fn convert(&mut self, value: &Value, key: &str) -> Option<Value> {
        match value {
            Value::Text(s) if key == "FilePath" => Some(Value::Text(s.clone())),
            Value::Text(s) => {
                if key != "Projectile"
                    && let Some(mapped) = self.lookup_effect(s)
                {
                    return match mapped {
                        Some(target) => Some(Value::Text(target.to_owned())),
                        None if key == "Name" => None,
                        None => Some(Value::Text("null".into())),
                    };
                }
                if (key.ends_with("Fx") || key.contains("Animation") || key == "Graphic")
                    && !s.is_empty()
                    && s != "null"
                    && !s.starts_with("ZC_")
                    && !self.vanilla.contains(s)
                {
                    self.unknown.insert(format!("{key} {s}"));
                    return Some(Value::Text("null".into()));
                }
                self.rename(s).map(Value::Text)
            }
            Value::Bare(_) => Some(value.clone()),
            Value::List(rows) => Some(Value::List(
                rows.iter().filter(|e| !e.is("Active", "false")).filter_map(|e| self.convert(e, key)).collect(),
            )),
            Value::Table(rows) => {
                let inner: Vec<_> =
                    rows.iter().filter_map(|(k, v)| Some((k.clone(), self.convert(v, k)?))).collect();
                // A list row that lost its reference is meaningless.
                let named = value.name().is_none() || inner.iter().any(|(k, _)| k == "Name");
                named.then_some(Value::Table(inner))
            }
        }
    }

    /// A weapon reference, or a plain property.
    fn property(&mut self, key: &str, value: &Value) -> Option<Value> {
        if let Value::Text(s) = value
            && let Some(source) = s.strip_prefix("ZC_")
            && (key == "SwapOnFire" || key == "AddOnFire" || key.contains("Control") || key.contains("Weapon"))
        {
            return self.weapons.get(source).cloned().map(Value::Text);
        }
        self.convert(value, key)
    }

    /// The active effects of a weapon, renamed so that they cannot meet a vanilla one.
    fn effects(&mut self, weapon: &Value) -> Vec<Value> {
        let mut out: Vec<Value> = Vec::new();
        for e in weapon.get("Effects").map(Value::list).unwrap_or_default() {
            if e.is("Active", "false") || matches!(e.get("Type").and_then(Value::text), Some("WEAPON_FIRE")) {
                continue;
            }
            let Some(Value::Table(mut rows)) = self.convert(e, "Effects") else { continue };
            rows.retain(|(k, _)| k != "Active");
            for (k, v) in &mut rows {
                if let (true, Value::Text(name)) = (k == "Name", v) {
                    *name = format!("ZA_{name}");
                }
            }
            let row = Value::Table(rows);
            if !out.iter().any(|o| o.name() == row.name()) {
                out.push(row);
            }
        }
        out
    }
}

fn lua(value: &Value, out: &mut String) {
    match value {
        Value::Text(s) => write!(out, "{s:?}").unwrap(),
        Value::Bare(s) => out.push_str(s),
        _ => unreachable!("only plain properties reach Lua"),
    }
}

fn names(list: &[String]) -> String {
    list.iter().map(|n| format!("{n:?}")).collect::<Vec<_>>().join(",")
}

fn write_table(path: &Path, field: &str, rows: &[Value]) -> Result<()> {
    let mut out = String::new();
    Value::Table(vec![(field.to_owned(), Value::List(rows.to_vec()))]).write(&mut out, 0);
    std::fs::create_dir_all(path.parent().context("output folder")?)?;
    std::fs::write(path, out + "\n").with_context(|| path.display().to_string())
}

pub fn build(
    source: &Path,
    content: &Path,
    animations: &Path,
    style: &Style,
    guid: &str,
    out: &Path,
) -> Result<()> {
    let weapons = index(load(&source.join("Weapons/ZagCoop_Weapons.sjson"), "Weapons")?);
    let native = index(load(&content.join("Game/Weapons/PlayerWeapons.sjson"), "Weapons")?);
    let native_projectiles = index(load(&content.join("Game/Projectiles/PlayerProjectiles.sjson"), "Projectiles")?);
    let mut vanilla = HashSet::new();
    let mut folders = vec![content.join("Game/Animations")];
    while let Some(folder) = folders.pop() {
        for entry in std::fs::read_dir(&folder)? {
            let path = entry?.path();
            if path.is_dir() {
                folders.push(path);
            } else if path.extension().is_some_and(|e| e == "sjson") {
                vanilla.extend(load(&path, "Animations")?.iter().filter_map(|e| Some(e.name()?.to_owned())));
            }
        }
    }
    let ours = load(animations, "Animations")?;
    let mut c = Converter {
        fx: index(load(&source.join("Animations/ZagCoop_Fx.sjson"), "Animations")?),
        projectiles: index(load(&source.join("Projectiles/ZagCoop_Projectiles.sjson"), "Projectiles")?),
        vanilla,
        motions: ours.iter().filter_map(|e| Some(e.name()?.to_owned())).collect(),
        weapons: HashMap::new(),
        arm: "",
        effects: None,
        queue: VecDeque::new(),
        seen: BTreeSet::new(),
        unknown: BTreeSet::new(),
    };
    let mut inject = BTreeMap::new();
    let mut extras = Vec::new();
    let mut done = BTreeSet::new();
    let (mut animation_rows, mut projectile_rows) = (Vec::new(), Vec::new());
    let mut textures = serde_json::Map::new();
    let mut obstacle_rows = Vec::new();
    let mut data = String::from("arms={\n");
    let mut arm_infos: Vec<boons::ArmInfo> = Vec::new();
    for arm in ARMS {
        let base = format!("ZA_{}_Base", arm.key);
        if !c.motions.contains(&base) {
            println!("{}: no motions, skipped", arm.key);
            continue;
        }
        c.arm = arm.key;
        let mut boon_weapons: Vec<boons::ArmWeapon> = Vec::new();
        c.seen.clear();
        c.effects = style
            .file(&format!("effects_{}.json", arm.key.to_lowercase()))
            .map(|p| load_effects(&p))
            .transpose()?;
        omega::effects(&mut c.effects, style, arm.key)?;
        boons::merge(&mut c.effects, style, arm.key)?;
        if let Some(ef) = &c.effects {
            for (orig, target) in &ef.replace {
                if let Some(t) = target {
                    ensure!(
                        c.vanilla.contains(t) || ef.clones.contains_key(t),
                        "{}: effects replace {orig} -> unknown animation {t}",
                        arm.key
                    );
                }
            }
            for (cname, spec) in &ef.clones {
                ensure!(
                    cname.starts_with("ZM_") || cname.starts_with("ZA_"),
                    "{}: clone {cname} must start with ZM_ or ZA_",
                    arm.key
                );
                ensure!(
                    c.vanilla.contains(&spec.inherit) || ef.clones.contains_key(&spec.inherit),
                    "{}: clone {cname} inherits unknown animation {}",
                    arm.key,
                    spec.inherit
                );
            }
        }
        // The landed spear and the spear in flight have frames only in the Melinoe style's own sprites.
        if let Some(ef) = &mut c.effects
            && ef.clones.contains_key("ZM_SpearThrowModel")
        {
            ef.replace.insert("ZC_SpearThrowProjectile".into(), Some("ZM_SpearThrowModel".into()));
            println!("{}: ZC_SpearThrowProjectile shows ZM_SpearThrowModel", arm.key);
        }
        c.weapons = arm.slots.iter().map(|&(s, slot)| (s, slot.to_owned())).collect();
        c.weapons.extend(arm.extra.iter().map(|&s| (s, format!("ZA_{s}"))));
        for e in ours.iter().filter(|e| e.name().is_some_and(|n| n.starts_with(&format!("ZA_{}_", arm.key)))) {
            for f in e.get("Frames").map(Value::list).unwrap_or_default() {
                if let Some(fx) = f.get("VisualFx").and_then(Value::text).and_then(|n| n.strip_prefix("ZA_"))
                    && c.lookup_effect(&format!("ZA_{fx}")).is_none()
                {
                    c.rename(&format!("ZC_{fx}"));
                }
            }
        }
        writeln!(data, " {}={{slots={{", arm.key)?;
        for &(name, slot) in arm.slots {
            let w = weapons.get(&format!("ZC_{name}")).with_context(|| format!("no source weapon {name}"))?;
            let target = native.get(slot).with_context(|| format!("no weapon slot {slot}"))?;
            let own = target.get("Effects").with_context(|| format!("{slot} inherits its effects"))?.list();
            let mut props: BTreeMap<&str, Value> =
                CLEARED.iter().map(|&(k, v)| (k, parse(&format!("{{ V = {v} }}")).unwrap().get("V").unwrap().clone())).collect();
            if let Some(Value::Bare(frames)) = w.get("ChargeTimeFrames") {
                props.insert("ChargeTime", Value::Bare(format!("{}", frames.parse::<f64>()? / 60.)));
            }
            for &key in PROPERTIES {
                let Some(value) = w.get(key) else { continue };
                match c.property(key, value) {
                    Some(v) if !matches!(v, Value::List(_) | Value::Table(_)) => drop(props.insert(key, v)),
                    // The slot keeps its own motion until this one is recovered.
                    None if GRAPHICS.contains(&key) => drop(props.remove(key)),
                    _ => {}
                }
            }
            // Hades II quick attacks use at least 0.04s so the unit turns to the cursor before firing.
            if let Some(Value::Bare(ct)) = props.get("ChargeTime") {
                if ct.parse::<f64>().is_ok_and(|s| s == 0.0) {
                    props.insert("ChargeTime", Value::Bare("0.04".into()));
                }
            }
            if slot == "WeaponStaffBall" {
                props.extend(SPEAR_THROW.iter().map(|&(k, v)| (k, Value::Text(v.into()))));
            }
            // Her spin fires itself at full charge, which would cut its stages short; a dash drops them.
            // Its straight beam aim line does not fit a round spin.
            if slot == "WeaponStaffSwing5" {
                for key in ["ForceMaxChargeRelease", "AllowExternalForceReleaseIfAnyCharged", "ShowFreeAimLine"] {
                    props.insert(key, Value::Bare("false".into()));
                }
                props.insert("AimLineAnimation", Value::Text("null".into()));
            }
            if slot == "WeaponLobSpecial" {
                for &(k, v) in STANDING_BLINK {
                    props.insert(k, parse(&format!("{{ V = {v} }}"))?.get("V").context("value")?.clone());
                }
                // At 0 even the charge a dash has just emptied still throws, and throws the Omega for free.
                props.insert("MinChargeToFire", Value::Bare("1".into()));
                props.insert("LockTriggerForMinCharge", Value::Bare("true".into()));
            }
            for k in ANGLES {
                if let Some(Value::Bare(v)) = props.get_mut(k) {
                    let deg: f64 = v.parse().with_context(|| format!("{slot}.{k} angle {v:?}"))?;
                    *v = format!("{}", deg.to_radians());
                }
            }
            let effects = c.effects(w);
            let on: Vec<_> = effects.iter().filter_map(|e| Some(e.name()?.to_owned())).collect();
            let off: Vec<_> = own
                .iter()
                .filter(|e| !e.is("Active", "false"))
                .filter_map(|e| Some(e.name()?.to_owned()))
                .collect();
            let mut text = String::new();
            for e in effects {
                let Value::Table(mut rows) = e else { unreachable!() };
                rows.push(("Active".into(), Value::Bare("false".into())));
                Value::Table(rows).write(&mut text, 4);
                text.push('\n');
            }
            ensure!(inject.insert(slot, text).is_none(), "{slot} is used twice");
            write!(data, "  {{slot={slot:?},on={{{}}},off={{{}}},props={{", names(&on), names(&off))?;
            for (k, v) in &props {
                write!(data, "{k}=")?;
                lua(v, &mut data);
                data.push(',');
            }
            data.push_str("}},\n");
            let side = if matches!(
                slot,
                "WeaponDaggerThrow"
                    | "WeaponStaffBall"
                    | "WeaponAxeSpecial"
                    | "WeaponTorchSpecial"
                    | "WeaponSuitRanged"
                    | "WeaponLobSpecial"
            ) {
                boons::Side::Special
            } else {
                boons::Side::Attack
            };
            let mut wprops = BTreeMap::new();
            let mut wprojs = BTreeSet::new();
            for (k, v) in &props {
                if let Some(s) = v.text() {
                    wprops.insert((*k).to_owned(), s.to_owned());
                    if *k == "Projectile" {
                        wprojs.insert(s.to_owned());
                    }
                }
            }
            if slot == "WeaponStaffSwing5" {
                wprojs.insert("ZA_SpearWeaponSpin2".into());
                wprojs.insert("ZA_SpearWeaponSpin3".into());
            }
            boon_weapons.push(boons::ArmWeapon {
                name: slot.to_owned(),
                side,
                props: wprops,
                projectiles: wprojs,
            });
        }
        for &name in arm.extra {
            let w = weapons.get(&format!("ZC_{name}")).with_context(|| format!("no source weapon {name}"))?;
            let Value::Table(rows) = w else { unreachable!() };
            let mut entry = vec![("Name".to_owned(), Value::Text(format!("ZA_{name}")))];
            for (k, v) in rows.iter().filter(|(k, _)| k != "Name" && k != "Effects") {
                if let Some(v) = c.property(k, v) {
                    entry.push((k.clone(), v));
                }
            }
            entry.push(("Effects".into(), Value::List(c.effects(w))));
            spear_rules(name, &mut entry);
            let wname = format!("ZA_{name}");
            let side = if matches!(
                wname.as_str(),
                "ZA_SpearWeaponThrowReturn" | "ZA_SpearRushWeapon" | "ZA_SpearRush" | "ZA_FistWeaponSpecialDash"
            ) {
                boons::Side::Special
            } else {
                boons::Side::Attack
            };
            let mut wprops = BTreeMap::new();
            let mut wprojs = BTreeSet::new();
            for (k, v) in &entry {
                if let Some(s) = v.text() {
                    wprops.insert(k.clone(), s.to_owned());
                    if k == "Projectile" {
                        wprojs.insert(s.to_owned());
                    }
                }
            }
            if wname == "ZA_SpearWeaponThrowReturn" {
                wprojs.insert("ZA_SpearWeaponThrowReturn".into());
            }
            boon_weapons.push(boons::ArmWeapon {
                name: wname,
                side,
                props: wprops,
                projectiles: wprojs,
            });
            extras.push(Value::Table(entry));
        }
        if arm.key == "Spear" {
            // The charge stages have no slot, so only their projectiles are carried over.
            c.rename("ZC_SpearWeaponSpin2");
            c.rename("ZC_SpearWeaponSpin3");
        }
        // A name of our own lets the plugin find the landed spear among vanilla obstacles.
        if arm.key == "Spear" {
            let graphic = if c.effects.as_ref().is_some_and(|ef| ef.clones.contains_key("ZM_SpearReturnPoint")) {
                " Thing = { Graphic = \"ZM_SpearReturnPoint\" }"
            } else {
                ""
            };
            obstacle_rows.push(parse(&format!(
                "{{ Name = \"ZA_SpearReturnPoint\" InheritFrom = \"SpearReturnPoint\"{graphic} }}"
            ))?);
        }
        let mut files = BTreeSet::new();
        while let Some(name) = c.queue.pop_front() {
            let new = format!("ZA_{}", &name[3..]);
            for projectile in [false, true] {
                let pool = if projectile { &c.projectiles } else { &c.fx };
                let Some(Value::Table(rows)) = pool.get(&name).cloned() else { continue };
                let mut entry = vec![("Name".to_owned(), Value::Text(new.clone()))];
                for (k, v) in rows.iter().filter(|(k, _)| k != "Name") {
                    if k == "FilePath"
                        && let Some(f) = v.text()
                    {
                        files.insert(f.to_owned());
                    }
                    if k == "SpawnOnDeath" && v.text() == Some("SpearReturnPoint") {
                        entry.push((k.clone(), Value::Text("ZA_SpearReturnPoint".into())));
                    } else if let Some(mut v) = c.property(k, v) {
                        // The source's height leaves the arrow at Melinoë's hip; 120 is her bow.
                        if k == "Thing"
                            && ["ZC_BowWeapon", "ZC_BowWeaponDash", "ZC_BowSplitShot"].contains(&name.as_str())
                            && let Value::Table(thing) = &mut v
                        {
                            for (key, value) in thing {
                                if key == "OffsetZ" {
                                    *value = Value::Bare("120".into());
                                }
                            }
                        }
                        if projectile
                            && new == "ZA_FistWeapon"
                            && k == "Thing"
                            && c.effects.as_ref().is_some_and(|ef| ef.clones.contains_key("ZM_FistPunch"))
                            && let Value::Table(thing) = &mut v
                        {
                            for (key, value) in thing {
                                if key == "Graphic" {
                                    *value = Value::Text("null".into());
                                }
                            }
                        }
                        entry.push((k.clone(), v));
                    }
                }
                if projectile
                    && c.effects.as_ref().is_some_and(|ef| ef.clones.contains_key("ZM_FistImpact"))
                {
                    let set = |entry: &mut Vec<(String, Value)>, key: &str, val: &str| {
                        if let Some((_, existing)) = entry.iter_mut().find(|(k, _)| k == key) {
                            *existing = Value::Text(val.into());
                        } else {
                            entry.push((key.to_owned(), Value::Text(val.into())));
                        }
                    };
                    if new == "ZA_FistWeapon" {
                        set(&mut entry, "StartFx", "ZM_FistPunch");
                        set(&mut entry, "ImpactFx", "ZM_FistImpact");
                    } else if matches!(
                        new.as_str(),
                        "ZA_FistWeaponDash" | "ZA_FistWeaponSpecial" | "ZA_FistWeaponSpecialDash"
                    ) {
                        set(&mut entry, "ImpactFx", "ZM_FistImpact");
                    }
                }
                if done.insert((projectile, new.clone())) {
                    if projectile { &mut projectile_rows } else { &mut animation_rows }.push(Value::Table(entry));
                }
            }
        }
        if let Some(ef) = &c.effects {
            for cname in ordered_clones(&ef.clones)? {
                let spec = &ef.clones[cname];
                // A clone may show frames no source definition refers to.
                if let Some(f) = spec.overrides.get("FilePath").and_then(|v| v.as_str())
                    && f.starts_with("ZC\\")
                {
                    files.insert(f.to_owned());
                }
                if done.insert((false, cname.to_owned())) {
                    animation_rows.push(clone_entry(cname, spec));
                }
            }
        }
        let exists = |name: &str| {
            c.vanilla.contains(name)
                || c.motions.contains(name)
                || c.effects.as_ref().is_some_and(|ef| ef.clones.contains_key(name))
                || animation_rows.iter().any(|row| row.name() == Some(name))
        };
        let omega = omega::add(arm.key, &exists, [&native_projectiles, &native], &mut projectile_rows, &mut extras)?;
        for mv in omega::moves(arm.key) {
            if let Some(wname) = mv.weapon {
                let mut wprops = BTreeMap::new();
                if let Some(Value::Table(rows)) = extras.iter().find(|r| r.name() == Some(wname)) {
                    for (k, v) in rows {
                        if let Some(s) = v.text() {
                            wprops.insert(k.clone(), s.to_owned());
                        }
                    }
                }
                boon_weapons.push(boons::ArmWeapon {
                    name: wname.to_owned(),
                    side: boons::Side::Attack,
                    props: wprops,
                    projectiles: mv.shots.iter().map(|&s| s.to_owned()).collect(),
                });
            } else if let Some(slot_name) = mv.slot {
                if let Some(bw) = boon_weapons.iter_mut().find(|w| w.name == slot_name) {
                    bw.projectiles.extend(mv.shots.iter().map(|&s| s.to_owned()));
                }
            }
        }
        let mut boon_projs: BTreeMap<String, BTreeMap<String, String>> = BTreeMap::new();
        for p in &projectile_rows {
            let (Some(pname), Value::Table(rows)) = (p.name(), p) else { continue };
            let entry = boon_projs.entry(pname.to_owned()).or_default();
            for (k, v) in rows {
                if k == "Name" || k == "InheritFrom" {
                    continue;
                }
                if k == "Thing" {
                    if let Value::Table(thing) = v {
                        for (tk, tv) in thing {
                            if let Some(s) = tv.text() {
                                entry.insert(tk.clone(), s.to_owned());
                            }
                        }
                    }
                } else if let Some(s) = v.text() {
                    entry.insert(k.clone(), s.to_owned());
                }
            }
        }
        for bw in &mut boon_weapons {
            let mut queue: Vec<String> = bw.projectiles.iter().cloned().collect();
            while let Some(pname) = queue.pop() {
                if let Some(p_props) = boon_projs.get(&pname)
                    && p_props.get("SpawnType").map(String::as_str) == Some("PROJECTILE")
                    && let Some(child) = p_props.get("SpawnOnDeath")
                    && boon_projs.contains_key(child)
                    && bw.projectiles.insert(child.clone())
                {
                    queue.push(child.clone());
                }
            }
        }
        arm_infos.push(boons::ArmInfo {
            key: arm.key.to_owned(),
            weapons: boon_weapons,
            projectiles: boon_projs,
        });
        let mut extra: Vec<_> = arm.extra.iter().map(|n| format!("ZA_{n}")).collect();
        if arm.key == "Spear" {
            extras.push(spear_rush_trigger()?);
            extra.push("ZA_SpearRush".to_owned());
        }
        write!(data, " }},extra={{{}}},swap={{", names(&extra))?;
        for (from, clips) in LOCOMOTION {
            // Arms the source stows while idle have no idle of their own.
            if let Some(name) = clips.iter().map(|n| format!("ZA_{}_{n}", arm.key)).find(|n| c.motions.contains(n))
                && !(*from == "MelinoeIdle" && !["Shield", "Fist", "Gun"].contains(&arm.key))
            {
                write!(data, "{from}={name:?},")?;
            }
        }
        data.push('}');
        if let Some(ef) = &c.effects
            && !ef.packages.is_empty()
        {
            write!(data, ",packages={{{}}}", names(&ef.packages))?;
        }
        // Only an arm with frames of its own gets a package; the loader stops on an empty one.
        if !files.is_empty() {
            data.push_str(",pkg=true");
        }
        data.push_str(&events(arm.key, c.effects.as_ref()));
        data.push_str(&omega);
        data.push_str("},\n");
        animation_rows.push(parse(&format!(
            "{{ Name = \"ZA_Icon_{}\" InheritFrom = \"BoonIcon\" FilePath = \"ZC\\GUI\\Screens\\WeaponEnchantmentIcons\\{}_base_icon\" }}",
            arm.key,
            arm.key.to_lowercase()
        ))?);
        if let Some((parent, scale, offset_x, offset_z)) = upgrade_screen(arm.key) {
            animation_rows.push(parse(&format!(
                "{{ Name = \"ZA_{}UpgradeScreen\" InheritFrom = \"{parent}\" Scale = {scale} OffsetX = {offset_x} OffsetZ = {offset_z} }}",
                arm.key
            ))?);
        }
        println!("{}: {} definitions, {} textures", arm.key, c.seen.len(), files.len());
        textures.insert(arm.key.to_owned(), files.into_iter().collect());
    }
    data.push_str("},\ninject={\n");
    for (slot, text) in &inject {
        writeln!(data, " {slot}=[==[\n{text}]==],")?;
    }
    data.push('}');
    let engine = out.join("Hell2Modding-SJSON");
    write_table(&engine.join(format!("Animations/ZA_Fx.{guid}.sjson")), "Animations", &animation_rows)?;
    write_table(&engine.join(format!("Projectiles/ZA_Projectiles.{guid}.sjson")), "Projectiles", &projectile_rows)?;
    write_table(&engine.join(format!("Weapons/ZA_Weapons.{guid}.sjson")), "Weapons", &extras)?;
    let obstacles = engine.join(format!("Obstacles/ZA_Obstacles.{guid}.sjson"));
    if obstacle_rows.is_empty() {
        if obstacles.exists() {
            std::fs::remove_file(&obstacles)?;
        }
    } else {
        write_table(&obstacles, "Obstacles", &obstacle_rows)?;
    }
    std::fs::write(out.join("arms.lua"), format!("return {{{data}}}\n"))?;
    boons::write_data(style, out, &arm_infos)?;
    std::fs::write(out.join("textures.json"), serde_json::to_vec_pretty(&textures)?)?;
    for name in &c.unknown {
        println!("not in Hades II, removed: {name}");
    }
    Ok(())
}

/// Emits clone parents before their children so AnimationData's single-pass InheritFrom resolves.
fn ordered_clones(clones: &BTreeMap<String, CloneSpec>) -> Result<Vec<&str>> {
    let mut out = Vec::with_capacity(clones.len());
    let mut state: HashMap<&str, u8> = HashMap::with_capacity(clones.len());
    fn visit<'a>(
        name: &'a str,
        clones: &'a BTreeMap<String, CloneSpec>,
        state: &mut HashMap<&'a str, u8>,
        out: &mut Vec<&'a str>,
    ) -> Result<()> {
        match state.get(name).copied() {
            Some(2) => return Ok(()),
            Some(1) => anyhow::bail!("clone inheritance cycle involving {name}"),
            _ => {}
        }
        state.insert(name, 1);
        if let Some((parent, _)) = clones.get_key_value(clones[name].inherit.as_str()) {
            visit(parent.as_str(), clones, state, out)?;
        }
        state.insert(name, 2);
        out.push(name);
        Ok(())
    }
    for name in clones.keys() {
        visit(name.as_str(), clones, &mut state, &mut out)?;
    }
    Ok(out)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn effects_v1_rejects_wrong_version_and_builds_clone() {
        let bad = r#"{"version": 2, "packages": [], "replace": {}, "clones": {}}"#;
        let spec: EffectsFile = serde_json::from_str(bad).unwrap();
        assert_ne!(spec.version, 1);

        let good = r#"{
            "version": 1,
            "packages": ["WeaponAxe"],
            "replace": {"ZA_Hit": "ZM_Hit", "ZA_Drop": null},
            "clones": {
                "ZM_Hit": {
                    "inherit": "AxeNova",
                    "overrides": {"Scale": 1.5, "Hue": -0.2},
                    "clear_create": true,
                    "create": ["SparkA"]
                }
            }
        }"#;
        let spec: EffectsFile = serde_json::from_str(good).unwrap();
        assert_eq!(spec.version, 1);
        let entry = clone_entry("ZM_Hit", &spec.clones["ZM_Hit"]);
        let mut out = String::new();
        entry.write(&mut out, 0);
        assert!(out.contains("Name = \"ZM_Hit\""));
        assert!(out.contains("InheritFrom = \"AxeNova\""));
        assert!(out.contains("ClearCreateAnimations = true"));
        assert!(out.contains("CreateAnimations = ["));
        assert!(out.contains("Scale = 1.5"));
        assert!(out.contains("Name = \"SparkA\""));
    }

    #[test]
    fn ordered_clones_emits_parents_before_children() {
        let json = r#"{
            "version": 1, "packages": [], "replace": {},
            "clones": {
                "ZM_BowSplitTrail_Zeus": {"inherit": "ZM_BowTrail_Zeus"},
                "ZM_BowTrail_Zeus": {"inherit": "VanillaBase"},
                "ZM_SpearSpinGodB_Zeus": {"inherit": "ZM_SpearSpinGod_Zeus"},
                "ZM_SpearSpinGod_Zeus": {"inherit": "VanillaBase"}
            }
        }"#;
        let ef: EffectsFile = serde_json::from_str(json).unwrap();
        let order = ordered_clones(&ef.clones).unwrap();
        let pos = |n: &str| order.iter().position(|&x| x == n).unwrap();
        assert!(pos("ZM_BowTrail_Zeus") < pos("ZM_BowSplitTrail_Zeus"));
        assert!(pos("ZM_SpearSpinGod_Zeus") < pos("ZM_SpearSpinGodB_Zeus"));
    }
}
