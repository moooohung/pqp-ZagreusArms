//! Checks the property names the mod's Lua hands to the engine, which ignores a wrong one silently.

use crate::sjson::{Value as Sjson, parse};
use anyhow::{Context, Result, bail};
use mlua::{Lua, Table, Value};
use regex::Regex;
use std::collections::{BTreeMap, BTreeSet};
use std::fs;
use std::path::Path;

#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord)]
enum Kind {
    Weapon,
    Projectile,
    Effect,
}

const KINDS: [(Kind, &str, &str); 3] = [
    (Kind::Weapon, "WeaponProperty", "WeaponProperties"),
    (Kind::Projectile, "ProjectileProperty", "ProjectileProperties"),
    (Kind::Effect, "EffectProperty", "EffectProperties"),
];

#[derive(Clone, Copy, Debug, PartialEq)]
enum How {
    Set,
    Add,
    Multiply,
}

/// Parts of a record that are not properties themselves.
const NOT_PROPERTIES: &[&str] = &["Name", "InheritFrom", "Effects", "Effect", "Thing"];

/// One property one owner (a hammer or an arm's slot) changes.
#[derive(Debug)]
struct Use {
    owner: String,
    weapons: Vec<String>,
    /// The projectile or effect the change names.
    target: Option<String>,
    kind: Kind,
    name: String,
    how: How,
}

/// What the game itself knows.
struct Known {
    /// The names of the executable in their order there, which groups them by what they belong to.
    strings: Vec<String>,
    used: BTreeSet<(Kind, String)>,
}

impl Known {
    fn read(ship: &Path) -> Result<Self> {
        let content = ship.join("../Content");
        let mut known = Self { strings: strings(&fs::read(ship.join("Hades2.exe")).context("Hades2.exe")?), used: BTreeSet::new() };
        for (folder, list, kind) in [("Weapons", "Weapons", Kind::Weapon), ("Projectiles", "Projectiles", Kind::Projectile)] {
            for path in files(&content.join("Game").join(folder), "sjson")? {
                let file = parse(&fs::read_to_string(&path)?).with_context(|| path.display().to_string())?;
                for record in file.get(list).map(Sjson::list).unwrap_or_default() {
                    known.record(record, kind);
                }
            }
        }
        let single = Regex::new(r#"\b(Weapon|Projectile|Effect)Property\s*=\s*"(\w+)""#)?;
        let call = Regex::new(r#"\bSet(Weapon|Projectile|Effect)Property\(\{[^}]*?\bProperty\s*=\s*"(\w+)""#)?;
        for path in files(&content.join("Scripts"), "lua")? {
            let text = String::from_utf8_lossy(&fs::read(&path)?).into_owned();
            for found in single.captures_iter(&text).chain(call.captures_iter(&text)) {
                let kind = match &found[1] {
                    "Weapon" => Kind::Weapon,
                    "Projectile" => Kind::Projectile,
                    _ => Kind::Effect,
                };
                known.used.insert((kind, found[2].to_owned()));
            }
        }
        Ok(known)
    }

    fn record(&mut self, record: &Sjson, kind: Kind) {
        let Sjson::Table(rows) = record else { return };
        for (key, value) in rows {
            match (key.as_str(), value) {
                ("Effects", Sjson::List(effects)) => effects.iter().for_each(|e| self.record(e, Kind::Effect)),
                ("Effect", Sjson::Table(_)) => self.record(value, Kind::Effect),
                ("Thing", Sjson::Table(_)) => self.record(value, kind),
                _ => {
                    self.used.insert((kind, key.clone()));
                    if let Some(seconds) = key.strip_suffix("Frames") {
                        self.used.insert((kind, seconds.to_owned()));
                    }
                }
            }
        }
    }

    fn is(&self, kind: Kind, name: &str) -> bool {
        self.used.contains(&(kind, name.to_owned()))
    }

    fn fault(&self, kind: Kind, name: &str) -> Option<String> {
        let places: Vec<_> = (0..self.strings.len()).filter(|&i| self.strings[i] == name).collect();
        if places.is_empty() {
            return Some("the engine has no such name".into());
        }
        if self.is(kind, name) {
            return None;
        }
        // The game's data may never use a property the engine reads; the names beside it then tell its kind.
        let beside = |kind| {
            let near = |i: usize| i.saturating_sub(8)..(i + 9).min(self.strings.len());
            places.iter().map(|&i| near(i).filter(|&n| self.is(kind, &self.strings[n])).count()).max().unwrap_or(0)
        };
        let ours = beside(kind);
        let other = KINDS.iter().filter(|k| k.0 != kind).map(|k| (beside(k.0), k.1)).max().unwrap_or((0, ""));
        (ours < 3 || ours < other.0).then(|| format!("not a {kind:?} property: {ours} such names beside it in the engine, {} of {}", other.0, other.1))
    }
}

/// Every NUL-terminated run of printable text.
fn strings(bytes: &[u8]) -> Vec<String> {
    let mut found = Vec::new();
    let mut start = 0;
    for (at, &byte) in bytes.iter().enumerate() {
        if !(b' '..=b'~').contains(&byte) {
            if byte == 0 && at > start {
                found.push(String::from_utf8_lossy(&bytes[start..at]).into_owned());
            }
            start = at + 1;
        }
    }
    found
}

fn files(folder: &Path, extension: &str) -> Result<Vec<std::path::PathBuf>> {
    let mut found = Vec::new();
    for entry in fs::read_dir(folder).with_context(|| folder.display().to_string())? {
        let path = entry?.path();
        if path.extension().is_some_and(|e| e == extension) {
            found.push(path);
        }
    }
    Ok(found)
}

fn names(change: &Table) -> Result<Vec<String>> {
    let mut all: Vec<String> = change.get::<Option<Vec<String>>>("WeaponNames")?.unwrap_or_default();
    all.extend(change.get::<Option<String>>("WeaponName")?);
    Ok(all)
}

fn hammers(lua: &Lua, source: &str) -> Result<Vec<Use>> {
    let module: Table = lua.load(source).set_name("hammers.lua").eval()?;
    let mut uses = Vec::new();
    for arm in module.get::<Table>("HAMMERS")?.pairs::<String, Table>() {
        for hammer in arm?.1.sequence_values::<Table>() {
            let hammer = hammer?;
            let owner: String = hammer.get("id")?;
            for change in hammer.get::<Option<Vec<Table>>>("PropertyChanges")?.unwrap_or_default() {
                let weapons = names(&change)?;
                if weapons.is_empty() {
                    bail!("{owner}: a property change without a weapon");
                }
                for (kind, one, many) in KINDS {
                    let target = change.get::<Option<String>>(if kind == Kind::Effect { "EffectName" } else { "ProjectileName" })?;
                    let mut add = |name: String, how| {
                        uses.push(Use { owner: owner.clone(), weapons: weapons.clone(), target: target.clone(), kind, name, how });
                    };
                    if let Some(name) = change.get::<Option<String>>(one)? {
                        add(
                            name,
                            match change.get::<String>("ChangeType")?.as_str() {
                                "Absolute" => How::Set,
                                "Add" => How::Add,
                                "Multiply" => How::Multiply,
                                other => bail!("{owner}: unknown ChangeType {other}"),
                            },
                        );
                    }
                    for row in change.get::<Option<Table>>(many)?.iter().flat_map(|t| t.pairs::<String, Value>()) {
                        let name = row?.0;
                        if name != "ReportValues" {
                            add(name, How::Set);
                        }
                    }
                }
            }
        }
    }
    Ok(uses)
}

/// What the arms put in place before any hammer: values of the slots, and the mod's own records.
#[derive(Default)]
struct Base {
    slots: BTreeMap<String, BTreeMap<String, Option<f64>>>,
    effects: BTreeMap<String, BTreeSet<String>>,
    projectiles: BTreeMap<String, BTreeSet<String>>,
    records: BTreeMap<(Kind, String), Sjson>,
    /// Effects of the mod by weapon and name.
    fx: BTreeMap<(String, String), Sjson>,
}

impl Base {
    fn read(lua: &Lua, data: &Path, content: &Path) -> Result<(Self, Vec<Use>, Vec<String>)> {
        let (mut base, mut uses, mut missing) = (Self::default(), Vec::new(), Vec::new());
        let guid = data.file_name().context("plugin data folder")?.to_string_lossy();
        for (folder, kind, host) in [("Weapons", Kind::Weapon, "PlayerWeapons"), ("Projectiles", Kind::Projectile, "PlayerProjectiles")] {
            let ours = data.join(format!("Hell2Modding-SJSON/{folder}/ZA_{folder}.{guid}.sjson"));
            for path in [content.join(format!("Game/{folder}/{host}.sjson")), ours] {
                let file = parse(&fs::read_to_string(&path).with_context(|| path.display().to_string())?)?;
                for record in file.get(folder).map(Sjson::list).unwrap_or_default() {
                    let name = record.name().context("record without a name")?;
                    if kind == Kind::Weapon {
                        base.effects_of(name, record.get("Effects").map(Sjson::list).unwrap_or_default());
                    }
                    if let (true, Sjson::Table(rows)) = (name.contains("Omega") && name.starts_with("ZA_"), record) {
                        for property in rows.iter().map(|r| &r.0).filter(|p| !NOT_PROPERTIES.contains(&p.as_str())) {
                            uses.push(Use { owner: name.to_owned(), weapons: Vec::new(), target: None, kind, name: property.clone(), how: How::Set });
                        }
                    }
                    base.records.insert((kind, name.to_owned()), record.clone());
                }
            }
        }
        let root: Table = lua.load(fs::read_to_string(data.join("arms.lua"))?).set_name("arms.lua").eval()?;
        for slot in root.get::<Table>("inject")?.pairs::<String, String>() {
            let (weapon, text) = slot?;
            let file = parse(&format!("{{ Effects = [{text}] }}")).with_context(|| weapon.clone())?;
            base.effects_of(&weapon, file.get("Effects").map(Sjson::list).unwrap_or_default());
        }
        for arm in root.get::<Table>("arms")?.pairs::<String, Table>() {
            let (key, arm) = arm?;
            for slot in arm.get::<Vec<Table>>("slots")? {
                let name: String = slot.get("slot")?;
                let mut props = BTreeMap::new();
                for row in slot.get::<Table>("props")?.pairs::<String, Value>() {
                    let (property, value) = row?;
                    uses.push(Use { owner: format!("arms.lua {key}"), weapons: vec![name.clone()], target: None, kind: Kind::Weapon,
                        name: property.clone(), how: How::Set });
                    if let ("Projectile", Value::String(projectile)) = (property.as_str(), &value) {
                        base.projectiles.entry(name.clone()).or_default().insert(projectile.to_str()?.to_owned());
                    }
                    props.insert(property, value.as_number().or(value.as_integer().map(|i| i as f64)));
                }
                base.effects.entry(name.clone()).or_default().extend(slot.get::<Vec<String>>("on")?);
                base.slots.insert(name, props);
            }
            if let Some(spin) = arm.get::<Option<Table>>("spin")? {
                let stages = base.projectiles.entry(spin.get("slot")?).or_default();
                for stage in spin.get::<Vec<Table>>("stages")? {
                    stages.insert(stage.get("projectile")?);
                }
            }
            for omega in arm.get::<Option<Vec<Table>>>("omega")?.unwrap_or_default() {
                let weapon = omega.get::<Option<String>>("weapon")?;
                let lists = [(Kind::Weapon, weapon.iter().cloned().collect()), (Kind::Projectile, omega.get::<Vec<String>>("shots")?)];
                for (kind, list) in lists {
                    let lost = list.into_iter().filter(|name| !base.records.contains_key(&(kind, name.clone())));
                    missing.extend(lost.map(|name| format!("arms.lua {key} omega: no {kind:?} {name}")));
                }
                let Some(slot) = omega.get::<Option<String>>("slot")? else { continue };
                for row in omega.get::<Table>("props")?.pairs::<String, Value>() {
                    let (name, value) = row?;
                    if let ("Projectile", Value::String(projectile)) = (name.as_str(), &value) {
                        base.projectiles.entry(slot.clone()).or_default().insert(projectile.to_str()?.to_owned());
                    }
                    uses.push(Use { owner: format!("arms.lua {key} omega"), weapons: vec![slot.clone()], target: None, kind: Kind::Weapon, name, how: How::Set });
                }
            }
        }
        Ok((base, uses, missing))
    }

    fn effects_of(&mut self, weapon: &str, effects: &[Sjson]) {
        for effect in effects {
            if let Some(name) = effect.name() {
                self.fx.insert((weapon.to_owned(), name.to_owned()), effect.clone());
            }
        }
    }

    fn number(&self, kind: Kind, record: &Sjson, property: &str) -> Option<f64> {
        for (key, scale) in [(property.to_owned(), 1.0), (format!("{property}Frames"), 1.0 / 60.0)] {
            if let Some(Sjson::Bare(text)) = record.get(&key).or_else(|| record.get("Thing")?.get(&key)) {
                return text.parse::<f64>().ok().map(|n| n * scale);
            }
        }
        self.number(kind, self.records.get(&(kind, record.get("InheritFrom")?.text()?.to_owned()))?, property)
    }

    /// Why a change would do nothing on this weapon, though the engine knows its property.
    fn fault(&self, change: &Use, weapon: &str) -> Option<String> {
        let record = self.records.get(&(Kind::Weapon, weapon.to_owned()));
        let scaled = |value: Option<f64>, on: &str| match (change.how, value) {
            (How::Multiply, Some(0.0)) => Some(format!("multiplies 0 on {on}")),
            (How::Multiply | How::Add, None) => Some(format!("changes a value {on} does not set")),
            _ => None,
        };
        match change.kind {
            Kind::Weapon => scaled(
                match self.slots.get(weapon).and_then(|s| s.get(&change.name)) {
                    Some(value) => *value,
                    None => record.and_then(|r| self.number(Kind::Weapon, r, &change.name)),
                },
                weapon,
            ),
            Kind::Projectile => {
                let mut fired = self.projectiles.get(weapon).cloned().unwrap_or_default();
                if fired.is_empty() {
                    fired.extend(record.and_then(|r| r.get("Projectile")?.text()).filter(|p| *p != "null").map(str::to_owned));
                }
                if let Some(one) = &change.target {
                    fired = BTreeSet::from([one.clone()]);
                }
                if fired.is_empty() {
                    return Some(format!("{weapon} fires no projectile"));
                }
                fired.iter().find_map(|p| match self.records.get(&(Kind::Projectile, p.clone())) {
                    Some(record) => scaled(self.number(Kind::Projectile, record, &change.name), p),
                    None => Some(format!("no projectile {p}")),
                })
            }
            Kind::Effect => {
                let name = change.target.as_deref().unwrap_or_default();
                // A slot's own effects are off until the arm turns them on.
                let off = self.effects.get(weapon).is_some_and(|on| !on.contains(name));
                match self.fx.get(&(weapon.to_owned(), name.to_owned())) {
                    Some(effect) if !off => scaled(self.number(Kind::Effect, effect, &change.name), name),
                    _ => Some(format!("{weapon} has no active effect {name}")),
                }
            }
        }
    }
}

/// The properties `omega.lua` itself gives to held weapons and to their last stage.
fn omegas(lua: &Lua, source: &str) -> Result<Vec<Use>> {
    lua.globals().set("game", lua.create_table()?)?;
    let module: Table = lua.load(source).set_name("omega.lua").eval()?;
    let mut uses = Vec::new();
    for part in ["HOLD", "STAGE"] {
        for row in module.get::<Table>(part)?.pairs::<String, Value>() {
            uses.push(Use { owner: format!("omega.lua {part}"), weapons: Vec::new(), target: None, kind: Kind::Weapon, name: row?.0, how: How::Set });
        }
    }
    Ok(uses)
}

pub fn run(ship: &Path, source: &Path, data: &Path) -> Result<()> {
    let lua = Lua::new();
    let known = Known::read(ship)?;
    let (base, mut uses, missing) = Base::read(&lua, data, &ship.join("../Content"))?;
    let read = |path: &Path| fs::read_to_string(path).with_context(|| path.display().to_string());
    uses.extend(hammers(&lua, &read(source)?)?);
    uses.extend(omegas(&lua, &read(&source.with_file_name("omega.lua"))?)?);
    let mut faults = BTreeSet::from_iter(missing);
    for change in &uses {
        let at = format!("{}: {:?} {}", change.owner, change.kind, change.name);
        faults.extend(known.fault(change.kind, &change.name).map(|why| format!("{at}: {why}")));
        faults.extend(change.weapons.iter().filter_map(|w| base.fault(change, w)).map(|why| format!("{at}: {why}")));
    }
    for fault in &faults {
        println!("{fault}");
    }
    let unique: BTreeSet<_> = uses.iter().map(|u| (u.kind, &u.name)).collect();
    println!("{} uses of {} properties, {} faults", uses.len(), unique.len(), faults.len());
    if !faults.is_empty() {
        bail!("{} property changes would do nothing", faults.len());
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    fn known() -> Known {
        Known {
            strings: strings(b"\x01Damage\0NumJumps\0Speed\0Range\0DamageLowX\0"),
            used: ["Damage", "Speed", "Range"].map(|n| (Kind::Projectile, n.to_owned())).into(),
        }
    }

    #[test]
    fn a_name_the_engine_lacks_is_a_fault() {
        assert!(known().fault(Kind::Projectile, "Damage").is_none());
        assert!(known().fault(Kind::Projectile, "DamageLow").unwrap().contains("no such name"));
        assert!(known().fault(Kind::Projectile, "NumJumps").is_none());
        assert!(known().fault(Kind::Weapon, "NumJumps").unwrap().contains("ProjectileProperty"));
    }

    #[test]
    fn reads_single_and_plural_changes() {
        let source = r#"return {HAMMERS={Sword={{id="H",PropertyChanges={
            {WeaponNames={"A"},WeaponProperty="ChargeTime",ChangeValue=2,ChangeType="Multiply"},
            {WeaponNames={"A","B"},ProjectileProperties={Damage=1,ReportValues={X="Damage"}}}}}}}}"#;
        let uses = hammers(&Lua::new(), source).unwrap();
        assert_eq!(uses.len(), 2);
        assert!(uses[0].how == How::Multiply && uses[0].kind == Kind::Weapon);
        assert!(uses[1].how == How::Set && uses[1].name == "Damage" && uses[1].weapons.len() == 2);
    }
}
