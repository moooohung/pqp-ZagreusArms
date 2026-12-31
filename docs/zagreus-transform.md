# Resume the Zagreus transformation

This branch keeps the work that turns the hero into Zagreus. The main line now
gives the six Hades I weapons to Melinoë instead. Nothing here contains game
assets. You need your own Hades and Hades II installs.

## Two versions

- **2D puppet.** The Lua plugin in the repository root. It hides the hero and
  moves a Bink sprite on top of it. Its state is the same as commit `bbb68ec`.
- **3D model.** Proven in game on 2027-01-01, not built into the plugin yet.
  Hades II already contains Zagreus models, and the player unit can wear them.

## How the 3D version works in game

1. `LoadPackages({Name="BiomeIHouse"})` loads the textures.
2. `SetThingProperty({Property="GrannyModel",Value="ZagreusPast_Mesh",DestinationId=hero})`
   changes the model. `ZagreusPresent_Mesh` is the older Zagreus.
3. `SetThingProperty({Property="GrannyTexture",Value="GR2/ZagreusPast_Color",DestinationId=hero})`
   applies the colors. Without it the model is black.
4. `SetAnimation` plays an animation whose `GrannyAnimation` uses the
   `Zagreus_Rig` skeleton. `Animations/ZagreusProbe_Animation.sjson` shows the format.

Hell2Modding adds any `.gpk` below `plugins_data` to the game, and any `.sjson`
below `plugins_data/<mod>/Hell2Modding-SJSON/Animations`. No game file changes.

The game has Zagreus motions for the spear, run, idle, dash and ranged weapon.
It has no motions for the other weapons, the cast, tools, interaction or death.
Those are the remaining work.

## Tools

- `tools/gr2forge` reads and writes `.gpk` and `.gr2` files and decodes Bink 2
  movies. It uses the libraries in the Hades II `Ship` folder.
- `tools/motionfit` recovers 3D motion from the Hades I sprites. Hades II still
  contains the Hades I Zagreus model (`Zagreus_Mesh`), his sword and three source
  motions, so `validate.py` can compare a recovered run with the real one.
  The measured mean joint error is 0.67 units, or 2.9 cm on a 180 cm person.
- `tools/probe` is a local test plugin. It runs `cmd.lua` from its
  `plugins_data` folder, and only while save profile 4 is active.

## Set up

```powershell
$env:HADES2_SHIP = "<Hades II>\Ship"
$env:ZAGREUS_ARMS_ASSET_ROOT = "<ZagCoop build>"
$env:ZAG3D_WORK = "<empty work folder>"
cargo build --release --manifest-path tools/gr2forge/Cargo.toml
$env:GR2FORGE = (Resolve-Path tools/gr2forge/target/release/gr2forge.exe)
$gpk = "$env:HADES2_SHIP\..\Content\GR2\_Optimized\Zagreus.gpk"
& $env:GR2FORGE dump $gpk "$env:ZAG3D_WORK\dump"
foreach ($n in "Run", "Idle", "Walk") { & $env:GR2FORGE dump $gpk "$env:ZAG3D_WORK\sampled" --filter "Zagreus_${n}_00" --fps 60 }
node tools/motionfit/list_movies.mjs
cd tools/motionfit
uv run python run_fit.py Sword ZagreusSword_Bink
uv run python validate.py
```

`gr2forge build <template .gpk> <template animation> <out .gpk> <motion.json>...`
writes new animations. A `Zagreus_Spear_Idle_C_01` template gives the
`Zagreus_Rig` skeleton.