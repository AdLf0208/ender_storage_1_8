# EnderStorage for Horizon

A native Horizon port of **EnderStorage 2.13.0** (`TheCBProject/EnderStorage`,
MIT) for Minecraft 26.3: ender chests and ender tanks linked by a three-colour
frequency.

Every chest with the same frequency (`left / middle / right` wool colours, 4096
combinations) shows the same slots (27 by default; `item_storage_size` in
`config/enderstorage.cfg` selects 9, 27 or 54 at startup) in any dimension, and
every tank with the
same frequency shares one 16-bucket tank. Dye sets the colours, a bucket fills or
drains the tank, the item carries the frequency when broken and placed, and the
stores persist in `<world>/enderstorage/frequencies.dat` and `tanks.dat`.

**Format: the SDK package (Horizon mod API 0.2).** One flat `enderstorage.hmod`
holds `horizon-mod.toml`, `Cargo.toml`, `src/lib.rs` (the one
`impl mod_api::Hooks`), `src/support.rs` (game glue), `src/runtime.rs` (the pure
store and merge rules, unit-tested), and
the content in `assets/` + `data/`. See
[notes.md § "Migration to the SDK format"](notes.md#migration-to-the-sdk-format-020-2026-11-18)
for the file map, the helper→hook table and the traps.

The pouch is ported (use it in hand to open its frequency's store;
sneak-use it on a chest to bind it). Personal (owned) frequencies are ported:
the configured personal item (`personalItem` in `config/enderstorage.cfg`,
a diamond by default) clicked on a chest or tank makes its frequency
personal to that player (one item consumed) with a store separate from
the public one on the same colours, and a sneaking click with it detaches
it again. The chest, tank and pouch are ported, with their own renderers (the chest's
frequency bands and swinging lid, the tank's wool rings, fluid level and the dial
that swings a quarter turn when inverted) and the tank's redstone control and
comparator output. The three
dye pads and grid crafting that carries colours are deferred; see
[notes.md](notes.md) for the upstream analysis, the hook table, the deviations
and the in-game evidence.

## Build and test

The campaign builds and tests a slice GitHub-hosted through
`ports/tools/gh-slice.sh` (prepare / dispatch / watch / mirror) on the author
repo's `test/github-actions-enderstorage` branch; the hosted workflow runs fmt,
unit tests, clippy, the package build twice (byte-identical), `check`, `fits`
and the full e2e with the inverted SELFTEST. Local builds are fallback only.

`tools/e2e.sh` is the in-game scenario. It needs a game the launcher built with
this package (`horizon-launcher native-build <port> --instance <i>
--trust-native-code`) and `horizon-ctl` at the same pin:

```sh
GAME=<launcher-built horizon-client> CTL=<horizon-ctl> tools/e2e.sh
```

The pinned revisions are `[native]` in `horizon-mod.toml` (SDK `7ec3f5b`,
mixins `e59da90`, game 26.3). Minecraft 26.3 assets come only from the campaign's
`26.3.zip` prepared root (`/home/adlf/Desktop/horizon/.local/horizon-client/26.3`).
