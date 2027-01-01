# pqp-ZagreusArms

[한국어](https://github.com/moooohung/pqp-ZagreusArms/blob/main/README.ko.md)

Melinoë wields the six Infernal Arms of Hades as weapon aspects in Hades II, with 3D models, motions, effects, and altar icons made for this mod in her own style.

![The six arms, Hades and Melinoë](https://raw.githubusercontent.com/moooohung/pqp-ZagreusArms/main/media/arms.webp)

## The Six Arms

| Arm | Weapon Slot | Attack | Special | Charge / Reload |
| --- | --- | --- | --- | --- |
| **Stygius** (Blade of the Underworld) | Sister Blades | Three slashes | Circular Nova Smash | — |
| **Varatha** (Eternal Spear) | Witch's Staff | Three thrusts | Throw, then recall (Attack) or rush (Special) | Hold Attack for 2-stage Spin Attack |
| **Aegis** (Shield of Chaos) | Moonstone Axe | Shield bash | Bouncing shield throw | Hold Attack to block and Bull Rush |
| **Coronacht** (Heart-Seeking Bow) | Umbral Flames | Drawn arrow shot | Fan of arrows | Hold Attack to draw and charge |
| **Malphon** (Twin Fists) | Black Coat | Five swift blows | Rising uppercut | — |
| **Exagryph** (Adamant Rail) | Argent Skull | Rapid fire (12-round clip) | Lobbed grenade | Auto-reloads when empty |

## Motions

| Stygius | Varatha | Aegis |
| :---: | :---: | :---: |
| ![Stygius](https://raw.githubusercontent.com/moooohung/pqp-ZagreusArms/main/media/motion_sword.webp) | ![Varatha](https://raw.githubusercontent.com/moooohung/pqp-ZagreusArms/main/media/motion_spear.webp) | ![Aegis](https://raw.githubusercontent.com/moooohung/pqp-ZagreusArms/main/media/motion_shield.webp) |

| Coronacht | Malphon | Exagryph |
| :---: | :---: | :---: |
| ![Coronacht](https://raw.githubusercontent.com/moooohung/pqp-ZagreusArms/main/media/motion_bow.webp) | ![Malphon](https://raw.githubusercontent.com/moooohung/pqp-ZagreusArms/main/media/motion_fist.webp) | ![Exagryph](https://raw.githubusercontent.com/moooohung/pqp-ZagreusArms/main/media/motion_gun.webp) |

## Install

Install through **r2modman** or the **Thunderstore App** under the Hades II community. All required dependencies (`Hell2Modding`, `ENVY`, `Chalk`, `ModUtil`, and `AspectExtender`, listed in `manifest.json`) are installed automatically by the mod manager.

No copy of Hades I is required, and there is no conversion step.

## Unlock and Use

- **Unlocking:** Once the Weapon Aspects system is unlocked at the Silver Pool, each aspect unlocks for **1 Silver**.
- **Upgrading:** Ranks II–IV cost **1 Nightmare** each; Rank V costs **2 Nightmare**. Each rank adds **+5%** non-Omega Attack and Special damage (+5% / +10% / +15% / +20% / +25% across Ranks I–V).
- **Gameplay:** Base aspects remain unchanged, and Zagreus is not added as a character. Hit timings, reach, and combo lengths follow the first game's arms, adapted from its definitions.
- **Compatibility:** Works alongside `MelinoeCallsForAid` (your chosen aspect is restored after its training-room summons) and `NikkelM-Zagreus_Journey`.

## Known Limits

- Coronacht's bowstring does not bend.
- Voices are Hades II's own (Melinoë keeps her voice lines).
- Text is available in English and Korean.
- Moves follow Hades I and do not have Omega/Magick versions.

## Credits

- `tools/gr2forge` ports the `.pkg` and `.pkg_manifest` binary format from [deppth2](https://github.com/SGG-Modding/deppth) (MIT License, Copyright (c) 2020 quaerus; full notice in `tools/gr2forge/src/pkg.rs`).
- *Hades* and *Hades II* belong to Supergiant Games. This is an unofficial fan mod.

## Licence

Licensed under **GPL-3.0**, which also covers the earlier versions in this repository. This licence does not cover Supergiant Games' work.

## Building from Source

- **gr2forge:** A Rust (edition 2024) CLI in `tools/gr2forge`. Build with `cargo build --release` in that directory. It loads `granny2_x64.dll` from a Hades II `Ship` folder (`--ship` or `HADES2_SHIP`) to build `.gpk`/`.sdb` containers, `.pkg`/`.pkg_manifest` texture packages, and generated Lua/SJSON definitions (`gr2forge --ship <Ship> all ...`).
- **Packaging:** `tools/sync-arm.ps1` runs `gr2forge all`, assembles the `plugins/` and `plugins_data/` package directories, and optionally installs them into `ReturnOfModding` with `-Install`.
- **Art sources:** The 3D models (`.glb`), motion clips, sprites, effect configs, and converted Hades I definitions are not included in this repository.
- **Earlier experiment:** The `zagreus-transform` branch and the `zagreus-2d-puppet` tag hold the earlier attempt to turn Melinoë into Zagreus.
