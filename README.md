# pqp-ZagreusArms

Work in progress: a pure Lua Hell2Modding plugin for bringing Zagreus aspects into Hades II. Six weapon mappings are present; exact Hades I gameplay and visual parity still require in-game verification.

## Local assets

No game assets are distributed. Supply your own converted ZagCoop build using the `ZAGREUS_ARMS_ASSET_ROOT` environment variable or the plugin's local `assetRoot` configuration. The plugin can also look in its own plugin-data directory. Hades I is located via `HADES_I_FOLDER`, Zagreus' Journey configuration, or Steam library discovery.

The optional Setup.ps1 accepts `-AssetRoot`, `-HadesIIContent`, and `-HadesGameFolder`. Close the game before using it. It verifies local files and refuses conflicting destinations. Restart the game after changing configuration. Test-profile grants are disabled by default.

## Verification

From the plugin directory, run `tests/switch.lua` with Lua 5.2. These are mock tests, not an in-game parity test. Check each aspect in the Crossroads training area and verify switching back to native aspects.
## Audio limitation

The current plugin uses the retail Hades II Zagreus voice bank as a fallback. It does not register the separate Hades I grunt bank. ZagCoop's original Hades I grunt bank requires registration before the engine starts; the pure Lua plugin cannot assume that bank is available. Do not copy or redistribute bank files with this repository.

## Runtime architecture

`combat_model.lua` compiles the local source weapons into a validated graph of
slot mappings, source properties, projectiles, combo targets, and lock phases.
`native_adapter.lua` translates the graph to per-hero native weapon overrides
and injects inactive named lock definitions. The aspect activates only its own
locks; native locks are restored when the aspect is removed. The renderer
consumes the same graph and advances presentation on confirmed fire events.

The native engine still owns collision, firing and boon processing. Presentation
and lock translation tests do not establish exact Hades I combat parity; verify
each weapon, interruption, and aspect transition in the game.


The optional in-game diagnostics are off by default. With `combatProbe` enabled,
only profile 4 in the Crossroads training rooms is tested. It temporarily equips
each aspect and restores the previous weapon and aspects afterward. With
`inputProbe` also enabled, each aspect waits 15 seconds for real input
and records charge/fire callbacks. Direct-fire checks alone do not validate
input timing, collision, visuals, or audio. Use a disposable test save.

## License

The code in this repository is available under the [GNU General Public License v3.0](LICENSE).
This covers every earlier version in this repository as well, including commits that
carried an MIT license file or no license file.
The license does not cover Hades or Hades II assets, which belong to Supergiant
Games and are not part of this repository.
