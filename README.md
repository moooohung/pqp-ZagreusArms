# pqp-ZagreusArms

Work in progress: a pure Lua Hell2Modding plugin for bringing Zagreus aspects into Hades II. Six weapon mappings are present; exact Hades I gameplay and visual parity still require in-game verification.

## Local assets

No game assets are distributed. Supply your own converted ZagCoop build using the `ZAGREUS_ARMS_ASSET_ROOT` environment variable or the plugin's local `assetRoot` configuration. The plugin can also look in its own plugin-data directory. Hades I is located via `HADES_I_FOLDER`, Zagreus' Journey configuration, or Steam library discovery.

The optional Setup.ps1 accepts `-AssetRoot`, `-HadesIIContent`, and `-HadesGameFolder`. Close the game before using it. It verifies local files and refuses conflicting destinations. Restart the game after changing configuration. Test-profile grants are disabled by default.

## Verification

From the plugin directory, run `tests/switch.lua` with Lua 5.2. These are mock tests, not an in-game parity test. Check each aspect in the Crossroads training area and verify switching back to native aspects.
## Audio limitation

The current plugin uses the retail Hades II Zagreus voice bank as a fallback. It does not register the separate Hades I grunt bank. ZagCoop's original Hades I grunt bank requires registration before the engine starts; the pure Lua plugin cannot assume that bank is available. Do not copy or redistribute bank files with this repository.
