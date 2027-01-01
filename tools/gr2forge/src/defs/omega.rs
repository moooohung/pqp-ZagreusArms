//! The Omega moves, which no Hades I weapon has: their projectiles and weapons start as copies of an
//! arm's own or of a vanilla record, and what `omega.lua` needs to drive them goes into `arms.lua`.
//!
//! A name written `A|B` is the first of the two that exists, so a move shows an effect the arm already
//! has until its own is drawn.

use super::{EffectsFile, Index, load_effects};
use crate::Style;
use crate::sjson::{Value, parse};
use anyhow::{Context, Result, ensure};

struct Record {
    name: &'static str,
    base: &'static str,
    set: &'static str,
    drop: &'static [&'static str],
    /// Changes to the record's `Thing`.
    thing: &'static str,
}

struct Omega {
    arm: &'static str,
    projectiles: &'static [Record],
    weapon: Option<Record>,
    /// The moves as `omega.lua` reads them; `@name@` becomes the name in quotes, or `nil`.
    moves: &'static str,
}

/// A lasting area that hurts at every `Fuse` until `TotalFuse`, as Hestia's sprint leaves behind.
const AREA: &str = "HestiaSprintPuddle";
const AREA_DROP: &[&str] = &["ImmunityKey", "InflictedDamageSound", "InflictedDamageFx", "GroupName"];

/// The weapons the effects were drawn for, and ours that charges the move instead.
const CHARGED_BY: &[(&str, &str)] =
    &[("WeaponDagger5", "ZA_SwordOmega"), ("WeaponSuitCharged", "ZA_FistOmega"), ("WeaponLob", "ZA_GunOmega")];

const OMEGAS: &[Omega] = &[
    Omega {
        arm: "Sword",
        projectiles: &[
            Record {
                name: "ZA_SwordOmegaWave",
                base: "ProjectileSwing5",
                set: "Speed = 950 Range = 1050 Damage = 100 ImpactFx = \"null\" DissipateFx = \"ZM_SwordOmegaWaveEnd|null\"",
                drop: &["ImmunityDuration", "UseStartLocation", "DetonateFx"],
                thing: "Graphic = \"ZM_SwordOmegaWave|StaffChargedAttackFxEmitter\" OffsetZ = 70 \
                        Points = [ { X = 60 Y = 80 } { X = 60 Y = -80 } { X = -60 Y = -80 } { X = -60 Y = 80 } ]",
            },
            Record {
                name: "ZA_SwordOmegaNova",
                base: "ZA_SwordParry",
                set: "DetonateFx = \"ZM_SwordOmegaNova|ZM_RadialNovaSwordParry\"",
                drop: &[],
                thing: "",
            },
            Record {
                name: "ZA_SwordOmegaGround",
                base: AREA,
                set: "DamageRadius = 400 DamageRadiusScaleX = 1 DamageRadiusScaleY = 0.6 Damage = 10 TotalFuse = 5 \
                      Fuse = 0.5 GroupName = \"FX_Terrain\" DissipateFx = \"ZM_SwordOmegaGroundEnd|HestiaFlamePoolOut\" \
                      Effects = [ { Name = \"ZA_OmegaSlow\" IgnoreName = \"_PlayerUnit\" Type = \"SPEED\" \
                      ExtendDurationOnReapply = true Duration = 0.6 Modifier = 0.6 Active = true \
                      CanAffectInvulnerable = false } ]",
                drop: AREA_DROP,
                thing: "Graphic = \"ZM_SwordOmegaGround|HestiaFlamePoolRandom\" AttachedAnim = \"null\"",
            },
        ],
        weapon: Some(Record {
            name: "ZA_SwordOmega",
            base: "WeaponDagger5",
            set: "Projectile = \"ZA_SwordOmegaWave\" ChargeTime = 0.65 BarrelLength = 170 AutoLockRange = 1050 \
                  ChargeStartAnimation = \"ZA_Sword_OmegaAttackStart|ZA_Sword_Charge3\" \
                  FireGraphic = \"ZA_Sword_Attack3\" ChargeCancelGraphic = \"ZA_Sword_ReturnToIdle\" \
                  ChargeStartFx = \"ZM_SwordOmegaCharge|DaggerCharge\" FireFx = \"ZM_SwordOmegaThrust|ZM_SwordSwipeC\" \
                  AllowExternalForceReleaseIfAnyCharged = false",
            drop: &[],
            thing: "",
        }),
        moves: "{weapon=\"ZA_SwordOmega\",cost=10,hide=0.2,\
                from={\"WeaponDagger\",\"WeaponDagger2\",\"WeaponDaggerMultiStab\",\"WeaponDaggerDash\"},\
                shots={\"ZA_SwordOmegaWave\"},ready=@ZM_SwordOmegaReady@},\
                {slot=\"WeaponDaggerThrow\",cost=15,wait=0.75,hide=0.3,hold=true,\
                props={Projectile=\"ZA_SwordOmegaNova\"},shots={\"ZA_SwordOmegaNova\",\"ZA_SwordOmegaGround\"},\
                fx=@ZM_SwordOmegaChargeSpecial@,start=@ZA_Sword_OmegaSpecialStart@,ready=@ZM_SwordOmegaReady@}",
    },
    Omega {
        arm: "Spear",
        projectiles: &[
            // The travelling whirl starts around her and is the picture of both.
            Record { name: "ZA_SpearOmegaSpin", base: "ZA_SpearWeaponSpin3", set: "DetonateFx = \"null\"", drop: &[], thing: "" },
            Record {
                name: "ZA_SpearOmegaTravel",
                base: AREA,
                set: "Type = \"STRAIGHT\" Speed = 400 DamageRadius = 350 DamageRadiusScaleX = 1 \
                      DamageRadiusScaleY = 0.62 Damage = 20 TotalFuse = 1.25 Fuse = 0.25 CheckUnitImpact = false \
                      CheckObstacleImpact = false DetonateFx = \"ZM_SpearOmegaTravelTick|null\" \
                      DissipateFx = \"ZM_SpearOmegaTravelEnd|null\"",
                drop: AREA_DROP,
                thing: "Graphic = \"ZM_SpearOmegaTravel|ZM_SpearSpin\" AttachedAnim = \"null\" OffsetZ = 70",
            },
            // It plants where it first strikes, so that the whirl is around the foe.
            Record {
                name: "ZA_SpearOmegaThrow",
                base: "ZA_SpearWeaponThrow",
                set: "UnlimitedUnitPenetration = false NumPenetrations = 0",
                drop: &[],
                thing: "",
            },
            Record {
                name: "ZA_SpearOmegaWhirl",
                base: AREA,
                set: "DamageRadius = 210 DamageRadiusScaleX = 1 DamageRadiusScaleY = 0.62 Damage = 8 TotalFuse = 4.5 \
                      Fuse = 0.25 DissipateFx = \"null\"",
                drop: AREA_DROP,
                thing: "Graphic = \"null\" AttachedAnim = \"null\"",
            },
            Record {
                name: "ZA_SpearOmegaWhirlSlow",
                base: AREA,
                set: "DamageRadius = 210 DamageRadiusScaleX = 1 DamageRadiusScaleY = 0.62 Damage = 8 TotalFuse = 1.5 \
                      Fuse = 0.5 DissipateFx = \"null\"",
                drop: AREA_DROP,
                thing: "Graphic = \"null\" AttachedAnim = \"null\"",
            },
        ],
        weapon: None,
        moves: "{slot=\"WeaponStaffSwing5\",cost=20,wait=0.36,hide=0.84,props={Projectile=\"ZA_SpearOmegaSpin\"},\
                shots={\"ZA_SpearOmegaSpin\",\"ZA_SpearOmegaTravel\"},fx=@ZM_SpearOmegaCharge@,\
                ready=@ZM_SpearOmegaReady|ZM_SpearSpinStageMax@},\
                {slot=\"WeaponStaffBall\",cost=15,wait=0.65,hide=0.25,hold=true,\
                props={Projectile=\"ZA_SpearOmegaThrow\"},\
                shots={\"ZA_SpearOmegaThrow\",\"ZA_SpearOmegaWhirl\",\"ZA_SpearOmegaWhirlSlow\"},\
                fx=@ZM_SpearOmegaChargeSpecial@,start=@ZA_Spear_OmegaSpecialStart@,ready=@ZM_SpearOmegaReady@,\
                whirl=@ZM_SpearOmegaWhirl@,whirlEnd=@ZM_SpearOmegaWhirlEnd@,tick=@ZM_SpearSpin@}",
    },
    Omega {
        arm: "Shield",
        projectiles: &[
            Record { name: "ZA_ShieldOmegaRush", base: "ZA_ShieldWeaponRush", set: "", drop: &[], thing: "" },
            Record {
                name: "ZA_ShieldOmegaShock",
                base: "ZA_ShieldCatchBlast",
                set: "DamageRadius = 350 DamageRadiusScaleY = 0.6 Damage = 120 ImpactVelocity = 600 StartDelay = 0.05 \
                      SpawnAtVictimLocation = false DetonateAtVictimLocation = false \
                      DetonateFx = \"ZM_ShieldOmegaShock|ZM_ShieldCatch\"",
                drop: &[],
                thing: "",
            },
            Record { name: "ZA_ShieldOmegaThrow", base: "ZA_ShieldThrow", set: "", drop: &[], thing: "" },
            Record {
                name: "ZA_ShieldOmegaPhantom",
                base: "ZA_ShieldThrow",
                set: "Damage = 25 Range = 1200 Fuse = 2 FinalJumpToOwner = false SpawnOnDeath = \"null\" \
                      AffectsFriends = false UnlimitedObstaclePenetration = false \
                      DissipateFx = \"ZM_ShieldOmegaPhantomEnd|null\"",
                drop: &["ReturnToOwnerAfterInactiveSeconds", "AddControlOnDeath", "SpawnType", "SpawnCount"],
                thing: "Graphic = \"ZM_ShieldOmegaPhantom|ZA_ProjectileShield\"",
            },
        ],
        weapon: None,
        moves: "{slot=\"WeaponAxeSpin\",cost=20,wait=1.2,hide=0.8,props={Projectile=\"ZA_ShieldOmegaRush\"},\
                shots={\"ZA_ShieldOmegaRush\",\"ZA_ShieldOmegaShock\"},fx=@ZM_ShieldOmegaCharge@,\
                ready=@ZM_ShieldOmegaReady@,slam=@ZA_Shield_OmegaAttackSlam@},\
                {slot=\"WeaponAxeSpecial\",cost=20,wait=0.65,hide=0.2,hold=true,\
                props={Projectile=\"ZA_ShieldOmegaThrow\"},shots={\"ZA_ShieldOmegaThrow\",\"ZA_ShieldOmegaPhantom\"},\
                fx=@ZM_ShieldOmegaChargeSpecial@,start=@ZA_Shield_OmegaSpecialStart@,ready=@ZM_ShieldOmegaReady@,\
                flash=@ZM_ShieldOmegaThrowFlash@}",
    },
    Omega {
        arm: "Bow",
        projectiles: &[
            // Both arrows of the attack: the full draw multiplies the one that leaves by six.
            Record {
                name: "ZA_BowOmegaArrow",
                base: "ZA_BowWeapon",
                set: "Damage = 15 Range = 60",
                drop: &[],
                thing: "Graphic = \"ZM_BowOmegaArrow|ZM_BowArrow\" \
                        Points = [ { X = 48 Y = 72 } { X = 48 Y = -72 } { X = -48 Y = -72 } { X = -48 Y = 72 } ]",
            },
            Record {
                name: "ZA_BowOmegaReturn",
                base: "ZA_BowWeapon",
                set: "Damage = 60 Range = 1200 Speed = 3500 StartFx = \"ZM_BowOmegaArrowTurn|null\"",
                drop: &[],
                thing: "Graphic = \"ZM_BowOmegaArrow|ZM_BowArrow\" \
                        Points = [ { X = 48 Y = 72 } { X = 48 Y = -72 } { X = -48 Y = -72 } { X = -48 Y = 72 } ]",
            },
            Record {
                name: "ZA_BowOmegaSplitArrow",
                base: "ZA_BowSplitShot",
                set: "Damage = 20",
                drop: &[],
                thing: "Graphic = \"ZM_BowOmegaSplitArrow|ZM_BowSplitArrow\"",
            },
        ],
        weapon: None,
        moves: "{slot=\"WeaponTorch\",cost=10,wait=1,hide=0.6,props={Projectile=\"ZA_BowOmegaArrow\",NumProjectiles=1},\
                shots={\"ZA_BowOmegaArrow\",\"ZA_BowOmegaReturn\"},fx=@ZM_BowOmegaCharge@,ready=@ZM_BowOmegaReady@},\
                {slot=\"WeaponTorchSpecial\",cost=25,wait=0.7,hide=0.2,hold=true,\
                props={Projectile=\"ZA_BowOmegaSplitArrow\",NumProjectiles=0},shots={\"ZA_BowOmegaSplitArrow\"},\
                fx=@ZM_BowOmegaChargeSpecial@,ready=@ZM_BowOmegaReady@,\
                mark=@ZM_BowOmegaMark|DaggerMarkStatus@,markEnd=@ZM_BowOmegaMarkEnd@}",
    },
    Omega {
        arm: "Fist",
        projectiles: &[
            Record {
                name: "ZA_FistOmegaBlow",
                base: "ZA_FistWeapon",
                set: "Damage = 120 StartDelay = 0.05 ImpactVelocity = 900 StartFx = \"null\" ImpactFx = \"ZM_FistOmegaBlowHit|null\"",
                drop: &[],
                thing: "Graphic = \"null\" Points = [ { X = 0 Y = -60 } { X = 300 Y = -140 } { X = 300 Y = 140 } { X = 0 Y = 60 } ]",
            },
            Record { name: "ZA_FistOmegaUppercut", base: "ZA_FistWeaponSpecial", set: "Damage = 50", drop: &[], thing: "" },
        ],
        weapon: Some(Record {
            name: "ZA_FistOmega",
            base: "WeaponSuitCharged",
            set: "Projectile = \"ZA_FistOmegaBlow\" NumProjectiles = 1 ChargeTime = 0.6 AutoLockRange = 360 \
                  LockTriggerForCharge = true FireOnRelease = false CancelChargeOnRelease = true \
                  LoseControlOnRelease = false SwapOnFire = \"WeaponSuit\" AllowExternalForceRelease = false \
                  AllowExternalForceReleaseIfAnyCharged = false \
                  ChargeStartAnimation = \"ZA_Fist_OmegaAttackStart|ZA_Fist_DashHayMaker_Charge\" \
                  FireGraphic = \"ZA_Fist_OmegaAttackFire|ZA_Fist_DashHayMaker_Fire\" \
                  ChargeCancelGraphic = \"ZA_Fist_FlurryPunch_ReturnToIdle\" \
                  ChargeStartFx = \"ZM_FistOmegaCharge|DaggerCharge\" FireFx = \"ZM_FistOmegaBlow|ZM_FistUppercut\"",
            drop: &["AutoLockMouseRange", "AutoLockRangeBuffer"],
            thing: "",
        }),
        moves: "{weapon=\"ZA_FistOmega\",cost=15,hide=0.15,ender=\"WeaponSuit\",shots={\"ZA_FistOmegaBlow\"},\
                ready=@ZM_FistOmegaReady@},\
                {slot=\"WeaponSuitRanged\",cost=12,wait=0.5,hide=0.2,hold=true,\
                props={Projectile=\"ZA_FistOmegaUppercut\",ProjectileIntervalStart=0.25,FireFx=\"null\",\
                FireGraphic=@ZA_Fist_OmegaSpecialPull|ZA_Fist_AerialUpperCut_Fire@},shots={\"ZA_FistOmegaUppercut\"},\
                fx=@ZM_FistOmegaChargeSpecial@,start=@ZA_Fist_OmegaSpecialStart@,ready=@ZM_FistOmegaReady@,\
                pullFx=@ZM_FistOmegaPull@,pulledFx=@ZM_FistOmegaPulled@,strikeFx=@ZM_FistUppercut@,\
                strike=@ZA_Fist_AerialUpperCut_Fire@}",
    },
    Omega {
        arm: "Gun",
        projectiles: &[
            Record {
                name: "ZA_GunOmegaShot",
                base: "ZA_GunWeapon",
                set: "Damage = 150 Range = 1050 UnlimitedUnitPenetration = true NumPenetrations = 9999 \
                      ImpactFx = \"ZM_GunOmegaImpact|ZM_GunImpact\"",
                drop: &[],
                thing: "Graphic = \"ZM_GunOmegaBullet|ZM_GunBullet\" \
                        Points = [ { X = 40 Y = 40 } { X = 40 Y = -40 } { X = -40 Y = -40 } { X = -40 Y = 40 } ]",
            },
            Record {
                name: "ZA_GunOmegaGrenade",
                base: "ZA_GunGrenadeToss",
                set: "Damage = 20 DamageRadius = 225 SpawnOnDetonate = \"null\" DetonateFx = \"null\"",
                drop: &["SpawnType"],
                thing: "",
            },
            Record {
                name: "ZA_GunOmegaHover",
                base: AREA,
                set: "DamageRadius = 225 DamageRadiusScaleX = 1 DamageRadiusScaleY = 0.6 Damage = 20 TotalFuse = 5 \
                      Fuse = 1 DissipateFx = \"ZM_GunOmegaHoverEnd|null\"",
                drop: &["ImmunityKey", "GroupName"],
                thing: "Graphic = \"ZM_GunOmegaHover|ZM_GunGrenade\" AttachedAnim = \"null\" OffsetZ = 45",
            },
            Record {
                name: "ZA_GunOmegaBlast",
                base: "ProjectileAxeBlock2",
                set: "DamageRadius = 225 DamageRadiusScaleX = 1 DamageRadiusScaleY = 0.6 Damage = 60 DetonateFx = \"ZM_GunGrenadeExplosion\" \
                      DetonateSound = \"/SFX/PlayerHammerExplosions\"",
                drop: &[],
                thing: "",
            },
        ],
        weapon: Some(Record {
            name: "ZA_GunOmega",
            base: "ZA_GunWeaponDash",
            set: "Projectile = \"ZA_GunOmegaShot\" ChargeTime = 0.6 MinChargeToFire = 1 CancelChargeOnRelease = true \
                  AutoLockRange = 1050 FireFx = \"ZM_GunOmegaFire|ZM_GunFire\" \
                  ChargeStartFx = \"ZM_GunOmegaCharge|DaggerCharge\" \
                  ChargeStartAnimation = \"ZA_Gun_OmegaAttackStart|null\" \
                  ChargeCancelGraphic = \"ZA_Gun_IdleLoop\" FireGraphic = \"ZA_Gun_OmegaAttackFire|ZA_Gun_Fire\"",
            drop: &["ChargeTimeFrames"],
            thing: "",
        }),
        moves: "{weapon=\"ZA_GunOmega\",cost=20,hide=0.15,ender=\"WeaponLob\",shots={\"ZA_GunOmegaShot\"},\
                ready=@ZM_GunOmegaReady@},\
                {slot=\"WeaponLobSpecial\",cost=20,wait=0.8,hide=0.3,\
                props={Projectile=\"ZA_GunOmegaGrenade\",NumProjectiles=1},\
                shots={\"ZA_GunOmegaGrenade\",\"ZA_GunOmegaHover\",\"ZA_GunOmegaBlast\"},\
                fx=@ZM_GunOmegaChargeSpecial@,ready=@ZM_GunOmegaReady@}",
    },
];

/// Whether `omega/timing.md` marks this arm's art as FINAL.
pub fn is_final(style: &Style, arm: &str) -> bool {
    let Some(path) = style.file("omega/timing.md") else { return false };
    let Ok(text) = std::fs::read_to_string(path) else { return false };
    let prefix = format!("| {arm} |");
    text.lines().any(|line| line.starts_with(&prefix) && line.contains("FINAL"))
}

/// Adds the drawn effects of an arm's Omega moves, if its art is FINAL, to its own.
pub fn effects(own: &mut Option<EffectsFile>, style: &Style, arm: &str) -> Result<()> {
    if !is_final(style, arm) {
        return Ok(());
    }
    let Some(path) = style.file(&format!("omega/effects_{}.json", arm.to_lowercase())) else { return Ok(()) };
    let drawn = load_effects(&path)?;
    let own = own.as_mut().with_context(|| format!("{arm}: Omega effects without effects of the arm"))?;
    for package in drawn.packages {
        if !own.packages.contains(&package) {
            own.packages.push(package);
        }
    }
    for (name, mut clone) in drawn.clones {
        if let Some(weapon) = clone.overrides.get_mut("DieWithoutWeaponCharge")
            && let Some((_, ours)) = CHARGED_BY.iter().find(|(drawn_for, _)| weapon.as_str() == Some(*drawn_for))
        {
            *weapon = (*ours).into();
        }
        ensure!(own.clones.insert(name.clone(), clone).is_none(), "{arm}: two effects named {name}");
    }
    Ok(())
}

fn first(names: &str, exists: &dyn Fn(&str) -> bool) -> Option<String> {
    names.split('|').find(|name| exists(name)).map(str::to_owned)
}

fn resolve(value: &mut Value, exists: &dyn Fn(&str) -> bool) -> Result<()> {
    match value {
        Value::Text(text) if text.contains('|') => {
            *text = first(text, &|name| name == "null" || exists(name)).with_context(|| format!("none of {text} exists"))?;
        }
        Value::Table(rows) => rows.iter_mut().try_for_each(|(_, v)| resolve(v, exists))?,
        _ => {}
    }
    Ok(())
}

fn apply(rows: &mut Vec<(String, Value)>, changes: &str, exists: &dyn Fn(&str) -> bool) -> Result<()> {
    let mut changes = parse(&format!("{{ {changes} }}"))?;
    resolve(&mut changes, exists)?;
    let Value::Table(changes) = changes else { unreachable!() };
    for (key, value) in changes {
        rows.retain(|(k, _)| *k != key);
        rows.push((key, value));
    }
    Ok(())
}

fn copy(record: &Record, base: &Value, exists: &dyn Fn(&str) -> bool) -> Result<Value> {
    let Value::Table(mut rows) = base.clone() else { unreachable!() };
    rows.retain(|(key, _)| !record.drop.contains(&key.as_str()));
    rows[0].1 = Value::Text(record.name.to_owned());
    ensure!(rows[0].0 == "Name", "{} does not start with its name", record.base);
    apply(&mut rows, record.set, exists).with_context(|| record.name)?;
    if !record.thing.is_empty() {
        let (_, Value::Table(thing)) =
            rows.iter_mut().find(|(key, _)| key == "Thing").with_context(|| format!("{} has no Thing", record.base))?
        else {
            unreachable!()
        };
        apply(thing, record.thing, exists).with_context(|| record.name)?;
    }
    Ok(Value::Table(rows))
}

fn lua(text: &str, exists: &dyn Fn(&str) -> bool) -> String {
    text.split('@')
        .enumerate()
        .map(|(i, part)| match i % 2 {
            0 => part.to_owned(),
            _ => first(part, exists).map_or("nil".to_owned(), |name| format!("{name:?}")),
        })
        .collect()
}

pub struct MoveInfo {
    pub weapon: Option<&'static str>,
    pub slot: Option<&'static str>,
    pub shots: &'static [&'static str],
}

/// Returns the owning weapon/slot and spawned projectile names for each Omega move of `arm`.
pub fn moves(arm: &str) -> Vec<MoveInfo> {
    match arm {
        "Sword" => vec![
            MoveInfo { weapon: Some("ZA_SwordOmega"), slot: None, shots: &["ZA_SwordOmegaWave"] },
            MoveInfo { weapon: None, slot: Some("WeaponDaggerThrow"), shots: &["ZA_SwordOmegaNova", "ZA_SwordOmegaGround"] },
        ],
        "Spear" => vec![
            MoveInfo { weapon: None, slot: Some("WeaponStaffSwing5"), shots: &["ZA_SpearOmegaSpin", "ZA_SpearOmegaTravel"] },
            MoveInfo { weapon: None, slot: Some("WeaponStaffBall"), shots: &["ZA_SpearOmegaThrow", "ZA_SpearOmegaWhirl", "ZA_SpearOmegaWhirlSlow"] },
        ],
        "Shield" => vec![
            MoveInfo { weapon: None, slot: Some("WeaponAxeSpin"), shots: &["ZA_ShieldOmegaRush", "ZA_ShieldOmegaShock"] },
            MoveInfo { weapon: None, slot: Some("WeaponAxeSpecial"), shots: &["ZA_ShieldOmegaThrow", "ZA_ShieldOmegaPhantom"] },
        ],
        "Bow" => vec![
            MoveInfo { weapon: None, slot: Some("WeaponTorch"), shots: &["ZA_BowOmegaArrow", "ZA_BowOmegaReturn"] },
            MoveInfo { weapon: None, slot: Some("WeaponTorchSpecial"), shots: &["ZA_BowOmegaSplitArrow"] },
        ],
        "Fist" => vec![
            MoveInfo { weapon: Some("ZA_FistOmega"), slot: None, shots: &["ZA_FistOmegaBlow"] },
            MoveInfo { weapon: None, slot: Some("WeaponSuitRanged"), shots: &["ZA_FistOmegaUppercut"] },
        ],
        "Gun" => vec![
            MoveInfo { weapon: Some("ZA_GunOmega"), slot: None, shots: &["ZA_GunOmegaShot"] },
            MoveInfo { weapon: None, slot: Some("WeaponLobSpecial"), shots: &["ZA_GunOmegaGrenade", "ZA_GunOmegaHover", "ZA_GunOmegaBlast"] },
        ],
        _ => vec![],
    }
}

/// Writes an arm's Omega records and returns its moves for the plugin.
pub fn add(
    arm: &str,
    exists: &dyn Fn(&str) -> bool,
    vanilla: [&Index; 2],
    projectiles: &mut Vec<Value>,
    weapons: &mut Vec<Value>,
) -> Result<String> {
    let omega = OMEGAS.iter().find(|o| o.arm == arm).with_context(|| format!("no Omega moves for {arm}"))?;
    let add = |records: &[Record], own: &mut Vec<Value>, vanilla: &Index, borrowed: &[Value]| -> Result<()> {
        for record in records {
            let base = own.iter().chain(borrowed).find(|r| r.name() == Some(record.base)).or_else(|| vanilla.get(record.base));
            let made = copy(record, base.with_context(|| format!("no record {}", record.base))?, exists)?;
            own.push(made);
        }
        Ok(())
    };
    add(omega.projectiles, projectiles, vanilla[0], &[])?;
    add(omega.weapon.as_slice(), weapons, vanilla[1], &[])?;
    Ok(format!(",omega={{{}}}", lua(omega.moves, exists)))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_missing_picture_falls_back_and_a_copy_keeps_the_rest() {
        let record = Record {
            name: "ZA_New",
            base: "Old",
            set: "Damage = 5 DetonateFx = \"ZM_Drawn|ZM_Old\"",
            drop: &["Fuse"],
            thing: "Graphic = \"ZM_None|null\"",
        };
        let base = parse("{ Name = \"Old\" Damage = 1 Fuse = 2 Speed = 3 Thing = { Graphic = \"A\" OffsetZ = 7 } }").unwrap();
        let made = copy(&record, &base, &|name| name == "ZM_Old").unwrap();
        let want = "{ Name = \"ZA_New\" Speed = 3 Thing = { OffsetZ = 7 Graphic = \"null\" } Damage = 5 DetonateFx = \"ZM_Old\" }";
        assert_eq!(made, parse(want).unwrap());
        assert_eq!(lua("{a=@X|Y@,b=@Z@}", &|name| name == "Y"), "{a=\"Y\",b=nil}");
    }
}
