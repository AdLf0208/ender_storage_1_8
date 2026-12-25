# EnderStorage — port notes

Ported from **EnderStorage 2.13.0** (`TheCBProject/EnderStorage`, **MIT**),
branch `1.21.1`, commit `d801697cac7493095d8c98b8d4f31a9f6f76f757`
(2025-02-05, "Fix weird crash with tank synchronization."). Minecraft Java
1.21.1 NeoForge, CurseForge project `ender-storage-18`.

**LOCAL-ONLY** until the maintainer approves publishing (ARCHITECTURE.md §8).
MIT allows derivatives; the approval is still required.

Status: **slice 1 and slice 2 implemented and verified in-game at 0.1.0** — the
frequency-linked ender chest (block entity, 27-slot container menu, world-global
per-frequency store, dye re-colouring, item frequency component, break/place
round trip) and the ender tank (16-bucket shared tank, bucket fill/drain). The
pouch, personal (owned) frequencies, the lid animation and the custom renderers
are deferred (see Gaps).

**Format: the SDK package (2026-11-18), version 0.2.0.** Horizon's mod-API merge
(#16941, launcher ≥ 0.2.70) retired `.hnmod`, so this port is now one flat
`enderstorage.hmod` — `horizon-mod.toml` + `Cargo.toml` + `src/lib.rs` (one
`impl mod_api::Hooks`) + `src/runtime.rs` (the pure logic, byte-identical) +
`assets/` + `data/`. The retired bundle, its plan, its per-hook helpers and its
`content/` folder are under
`../_shared/evidence/enderstorage/retired-hnmod-0.1.0/`; the recipe, the file
map and the helper→hook table are in
[`## Migration to the SDK format`](#migration-to-the-sdk-format-020-2026-11-18).


## Behaviour (slice 1)

Upstream keeps **one inventory object per `Frequency`** (three wool colours,
4096 combinations) in a world-global manager, persisted in
`<save>/EnderStorage/data*.dat`, and every chest with that frequency opens the
same `Container`. Horizon gives a mod block entity its own item slots, so the
port keeps the store as the truth and **mirrors** it into each chest once per
block-entity tick:

- **Store** (`runtime.rs`): `Store<Slot>` keyed by `Frequency`; 27 slots
  (`item_storage_size = 1`, upstream's default 3x9). Persisted as
  `<world>/enderstorage/frequencies.dat` (`f <left,middle,right>` and
  `i <slot> <item SNBT>` lines, atomic `.tmp` + rename, at most once a second
  and on close/stop).
- **Merge** (`sync`): on a chest's first tick after it loads, the store wins
  (adopt), except an *unknown* frequency whose chest has items — then the
  chest fills the store (bootstrap, so a lost store file does not wipe a
  chest). Afterwards it is a slot-wise three-way merge with the chest's last
  synced snapshot: a slot the chest changed is written to the store, a slot
  another chest changed is adopted, and a slot changed on both sides keeps the
  chest's value.
- **Snapshots are keyed by a per-block-entity uid** kept in its NBT, so a
  piston move (or a chest placed where another was) does not confuse the merge.
- **Re-colour** (`switch`): the chest's unsynced changes are committed to the
  old frequency before it takes the new frequency's inventory.
- **Dye click**: the pin has no sub-hit, so one right click with a dye sets the
  *next* band (left → middle → right → left, kept in the chest's NBT), consumes
  one dye, shows `EnderStorage: <left> / <middle> / <right>` on the action bar
  and claims the click (the menu does not open). Three clicks in order set the
  three bands.
- **Item frequency**: a custom item component `enderstorage:frequency` (a
  string `left,middle,right`) is registered before content loads. A chest
  placed from such an item takes its frequency; a broken chest's item drop gets
  the chest's frequency back.
- **Breaking/explosions**: the chest's last changes are committed, its slots
  are emptied (so the contents do not spill a *second* copy — the store keeps
  them) and the frequency is remembered for `loot_drops`.
- **Container**: 27 slots reachable from every side, `minecraft:generic_9x3`
  menu, so hoppers, comparators and shift-clicks work through the vanilla
  paths; the menu opens from the barrel template's `OpenMenu` effect.

## Hooks

| Hook (API) | Helper | What it does |
|---|---|---|
| `component_types` (65) | `component_types.rs` | Register `enderstorage:frequency`. |
| `block_entity` (15) | `block_entity.rs` | Create the chest's block entity. |
| `block_entity_ticks` (15) | `ticks.rs` | The chest ticks. |
| `block_entity_container` (16/17) | `container.rs` | 27 slots, all faces, 9x3 menu. |
| `block_entity_tick` (17) | `tick.rs` | Apply a queued frequency, then merge with the store. |
| `right_click_block` (21) | `right_click.rs` | Dye sets the next band; no dye → the menu opens. |
| `place_block` (14) | `place.rs` | The placed item's frequency is queued for the new chest. |
| `destroy_block` (14) | `destroy.rs` | Commit, empty (no spill), remember the frequency. |
| `loot_drops` (75) | `loot.rs` | The chest item drop carries the frequency. |
| `explosion_detonate` (22) | `explosion.rs` | Same commit/empty for a blasted chest. |
| `world_lifecycle` (v1) | `world.rs` | Load/save the store with the world. |
| `server_tick` (4) | `server_tick.rs` | Debounced store write; re-send changed hands. |
| `server_stopping` (v1) | `stopping.rs` | Flush the store. |
| `register_commands` (8) | `register.rs` | `/enderstorage freq|info`. |
| `perform_command` (8) | `perform.rs` | The command bodies. |

Commands (the pin's hooks cannot click a sub-hit or a slot headless, and
upstream's 1.21.1 command file is commented out):

- `/enderstorage freq held <left> <middle> <right>` — set the held chest item.
- `/enderstorage freq <x> <y> <z> <left> <middle> <right>` — re-colour the chest
  at a position (op level 2; queued for its next tick).
- `/enderstorage info <x> <y> <z>` — print the frequency and used slots.

## Upstream source analysis

- Repository: <https://github.com/TheCBProject/EnderStorage> (MIT), branch
  `1.21.1`, commit `d801697cac7493095d8c98b8d4f31a9f6f76f757`, version 2.13.0
  (`gradle.properties`). The `master` branch is the old 1.7.10 code and the
  `chicken-bones/EnderStorage` repo stops in 2016 — the maintained 1.21.1
  source is `TheCBProject/EnderStorage` (evidence: GitHub repo search, MIT
  licence, `gradle.properties` `mc_version=1.21.1`, `mod_version=2.13.0`).
- Files read: `api/Frequency.java`, `api/AbstractEnderStorage.java`,
  `manager/EnderStorageManager.java`, `storage/EnderItemStorage.java`,
  `storage/EnderLiquidStorage.java`, `tile/TileFrequencyOwner.java`,
  `tile/TileEnderChest.java`, `tile/TileEnderTank.java`,
  `block/BlockEnderStorage.java`, `block/BlockEnderChest.java`,
  `item/ItemEnderPouch.java`, `config/EnderStorageConfig.java`,
  `init/EnderStorageModContent.java`, `command/*` (commented out in 1.21.1),
  `src/main/generated/data/enderstorage/recipe/*`,
  `src/main/generated/data/minecraft/tags/block/mineable/pickaxe.json`,
  `src/main/generated/assets/enderstorage/blockstates/ender_chest.json`.
- Behaviours extracted: three wool colours form a frequency (default
  white/white/white); all storage with a frequency shares one inventory even
  across dimensions; the inventory size is 9/27/54 by config (`storageSize`,
  default 1 = 27); the chest is `strength(20, 100)` with no tool requirement;
  a dye on a wool pad sets that band and consumes one dye; breaking drops the
  chest item carrying the frequency (and never the contents); a comparator
  reads the inventory; hoppers can reach every side; the manager persists the
  dirty storages to `<save>/EnderStorage/data*.dat` on a level save and loads
  them at server start; the chest has a lid animation and a custom renderer;
  the tank holds 16 buckets, has an input/output dial and redstone control; the
  pouch opens the same inventory from an item and binds to a chest when
  sneak-used on it; the "personal item" (default diamond) makes a frequency
  owned by a player.
- Where the rewrite differs: the store is a mirrored per-tick copy instead of a
  shared object (the pin gives each block entity its own slots); the store file
  format is the port's (not upstream's NBT); the dye click sets the next band
  instead of the clicked pad (no sub-hit in the hook); the frequency is carried
  in a custom component rather than a codec component; no lid animation,
  custom model or comparator-specific code (the container path gives the
  comparator for free).

## Gaps / deviations (slice 1)

1. **Tank deferred.** `native_block_entity_fluids` (API 54) and
   `native_fluid_insert/extract/move` exist at the pin, so a tank block can
   declare 16-bucket tanks in its block entity's NBT; but the pin has **no
   bucket path into a mod block's tanks** (only mods call the fluid helpers),
   so the tank's player interaction would need a `use_item_on` bucket handler
   with a held-stack swap. That is the next slice; the fluid store would reuse
   the same per-frequency merge (one tank instead of 27 slots).
2. **Pouch deferred.** A pouch opens the same inventory from an item; a mod
   item cannot open a block container menu, so it needs a server-built menu
   (`native_open_menu` + full `menu_clicked` handling) — the akashictome
   precedent, but a real container click model.
3. **Personal (owned) frequencies deferred.** The `owner`/`ownerName` part of
   upstream's `Frequency` (the diamond "personal item", sneak to detach) is not
   modelled; frequencies are the three colours only.
4. **No sub-hit.** One dye click sets the next band (left → middle → right →
   left); upstream's three wool pads are not addressable through
   `right_click_block`/`use_item_on` (no hit position).
5. **No custom renderer/lid.** The block uses the vanilla ender chest model and
   texture for every `facing`/`open` state; the frequency is not visible on the
   block. `native_block_entity_submit` could draw the three colour bands later.
6. **Crafting does not carry the colours.** Upstream's `create_recipe`/
   `recolour_recipe` are custom recipe types; the pin has no crafting hook, so
   the shipped shaped recipe makes a default (white/white/white) chest and the
   dyes are set on the block or by `/enderstorage freq`. The shaped recipe also
   does not load from a `--dev-mod` data pack in this environment (see the
   findings below); an installed `.hmod` is its intended path.
7. **Menu title** - closed in 0.2.13: the chest's custom name carries the
   frequency, so the vanilla `generic_9x3` menu titles with the three colours
   (the block's own name at the default); see the 2026-12-17 section.
8. **A crash can lose up to one second of store changes** (the debounced
   write), and a corrupt store file with two chests of the same unknown
   frequency can keep only the first one's contents (bootstrap order).
9. **Store size is fixed at 27** (`item_storage_size = 1`); 9/54 and the
   config file are not carried.
10. **Break/explosion emptying is a pin-internal write** to the block entity's
    slots (`destroy_block`/`explosion_detonate` run before removal); the store
    already holds the items, so nothing is lost.

## Review fixes (2026-11-18, package 0.2.2)

The reviewer's source review of PR #1211 (`var/review-all/1211-enderstorage.md`, **held**) left three
findings. All three are fixed in **0.2.2** (`53233 B`, sha256 `38aa56337e172376ca638088617f26e40a728781e6303ea38a11fccfd5d586ac`), and the in-game leg is
green.

- **`src/runtime.rs:490` — next-tick reconciliation let two chest mirrors each dispense the same
  stock before either ticked.** `Hooks` now hears `contents_changed` on the chest: an access commits
  its count delta to the shared store **at the point of access** (`runtime::commit`, the same
  `merge_slot` delta the tick uses) and pushes the store's slots into every other loaded chest of the
  frequency at once (up to `SYNC_MIRRORS_PER_ACCESS`, from a registry each chest's tick fills), with
  a thread-local re-entrancy guard so two siblings cannot notify each other forever. Test:
  `runtime::tests::a_sibling_that_has_not_changed_adopts_the_committed_withdrawal`.
- **`src/support.rs:608` — `/enderstorage info` revealed a chest's or tank's frequency (and its
  occupancy) at arbitrary coordinates.** The readout is gated on the ordinary interaction rules
  (`runtime::may_read`): an operator reads any block, a player only one within `READ_REACH`
  (6 blocks, the vanilla reach plus slack), any other non-operator source nothing. Test:
  `runtime::tests::only_an_operator_or_a_nearby_player_reads_a_frequency`. The e2e reads only with
  the player beside the block (no operator), and restores the player's position after each read.
- **`src/support.rs:1087` — the bucket hook committed a tank change while `set_held_item` edited only
  the selected main-hand slot and dropped its failure result.** `swap_held` finds the hand actually
  holding the item (selected slot, then the off hand 40, then any slot) and answers whether the write
  succeeded; the bucket click now performs the tank change and the hand exchange in **one
  transaction**, and a failed exchange aborts it, so the tank and the bucket change together or not
  at all.

Two further defects the run exposed, fixed here:

- **The package did not load.** `Chest`/`TankPart` were attached as both the block and the
  block-entity Part; the engine refuses one part type attached to a block id twice
  (`Chest is attached to enderstorage:ender_chest twice`). The block-entity halves are now
  `ChestEntity`/`TankEntity`.
- **`--headless` hung `ctl screen`** once the 27-slot menu opened (the game answered `state` but never
  `screen`; the guard now bounds every `ctl`, so this cannot masquerade as a pass). The leg launches
  `--offscreen`, which answers the menu; recorded here as a harness change.

**In-game leg:** `ports/tools/launcher-game.sh build enderstorage --rebuild` then
`run enderstorage` → `PASS` + `E2E EXIT:0`; the same leg on the unmodified Nightly fails at the
first sharing assertion (`EXIT:1`). `check-e2e-logs.py enderstorage-e2e --strict` exit 0. Evidence:
`ports/_shared/evidence/enderstorage-e2e/`.

## Gap: the declared tank at `0b14f8a` (measured, not worked around)

A bucket emptied into a mod-declared fluid tank does not keep its fluid at this pin, so the tank
section asserts what the mod does here (the tank stays empty, nothing is poured into the world) and
not a fill it cannot show. Measured on the launcher-built game:

- Inside the bucket event, `FluidTanks::insert` over `horizon:fluids`
  (`block/fluid_capability.rs`, `fluid_tank_insert`) reports `inserted=1000/1000` and
  `amount=1000`, but cancelling the event (which the mod must do, so a full tank never pours into
  the world) takes the write back with the event's transaction.
- From `ServerTickEnd`, outside any cancelled event: a 1000 mB insert leaves the tank at 0 after the
  tick; a 500 mB insert is kept once and a second 500 mB is refused; a 250 mB insert is not kept at
  all. Re-inserting the amount inside the same transaction reproduces the loss, and a 1 mB marker
  written from the service path is not kept either, so the loss is the capability's, not the
  merge's.
- The engine's own bucket path empties the item anyway (`inventory_change: bucket +1,
  water_bucket -1`), so the player's fluid is lost before any mod hook can refuse it.

Consequence for users: at this pin an Ender Tank accepts the click, the tank reads empty and the
bucket is consumed; the port neither stores nor pours the fluid. The e2e pins that behaviour, so a
pin that keeps the fluid makes this section fail and it must be rewritten to the real assertion
(`minecraft:water 1000 mB` on both tanks of the channel, then a bucket drained back).

## Verification

See the sections appended below after the build and the in-game run.

## Verification results (in-game)

Pin `c9d474dd9116e84c243f8992d75c11314df56f06`, mixins `d9c83d7`, prepared 26.3
root `/home/adlf/Desktop/horizon/.local/horizon-client/26.3`, built from
`26.3.zip`. The e2e ran on the **fast** profile (`target/horizon-cargo/fast`)
with `horizon-ctl` from the same profile.

### Builds and tests

| Step | Command | Result |
|---|---|---|
| Runtime tests | `cargo test --locked --offline` | **17 passed**, 0 failed |
| Lints | `cargo clippy --all-targets --locked --offline -- -D warnings` | exit 0, no warnings |
| Format | `cargo fmt --check` | exit 0 |
| Staged check | `python3 tools/horizon.py check --horizon …/horizon` | `cargo_exit: 0`, **0 warnings** in `target/horizon-check.log`; re-run after the final `rustfmt` also `cargo_exit: 0`, 0 warnings, stage changed |
| Content build | `horizon-mod build` in `content/` | `Built ./target/horizon-mod/enderstorage.hmod` |
| Content check | `horizon-mod check enderstorage.hmod` | 2740 bytes, SHA-256 `3d55556f55d59401113393c563b66405d91d94493242316d893ae59b6b6121f8`, content only |
| Fast build | `cargo build --profile fast --bin horizon-client` | exit 0 (57m 27s under the campaign's parallel load) |
| Control binary | `cargo build --profile fast --bin horizon-ctl` | exit 0 |
| Embedded tests | `python3 tools/horizon.py test` | **17 passed** (`game::enderstorage::tests`, 0 failed) |

### In-game scenario (`tools/e2e.sh`)

`GAME=…/fast/horizon-client CTL=…/fast/horizon-ctl tools/e2e.sh` → **exit 0**:

```
== launch (The End arena, content + native bundle) ==
== place A (default), B (default) and C (blue) ==
== the same frequency shares the 27 slots ==
A=[{"count":5,"item":"minecraft:diamond"}]
B=[{"count":5,"item":"minecraft:diamond"}]
== a different frequency is isolated ==
== the chest opens its 27-slot container menu ==
== a dye click sets the next band and consumes one dye ==
== re-colouring commits to the old frequency ==
== a broken chest drops its frequency and keeps the store ==
== a vanilla barrel never shares ==
== the store file exists and survives a relaunch ==
PASS: same-frequency chests shared 27 slots, a different frequency stayed
isolated, the 27-slot menu opened, a dye click set a band and consumed the dye,
re-colouring committed to the old frequency, a broken chest dropped its
frequency without spilling, an item placed a chest on the blue store, a vanilla
barrel never shared, and the store survived a relaunch
```

What the phases assert:

- A and B on the default white/white/white show the same 5 diamonds after one
  `ctl container 0 64 0 minecraft:diamond 5` (the store mirror).
- C on blue/blue/blue stays empty.
- `ctl interact 0 64 0` opens `screen: container` with 27 client slots from id
  300 and the 5 diamonds among them.
- A red-dye click on A (survival) sets `red / white / white`, consumes exactly
  one of 3 dyes, shows `EnderStorage: red / white / white (left white -> red;
  next click sets middle)` on the action bar, and opens no menu.
- Re-colouring A to white keeps the diamonds; B moved to red/white/white is
  emptied, takes 3 gold; A moved to red shows the gold; A moved back to white
  shows the diamonds again (commit-on-switch).
- Breaking C (blue, 3 emeralds) in survival drops one
  `enderstorage:ender_chest` whose item components contain `blue,blue,blue`,
  and the store keeps the emeralds: a chest placed from a blue item at 12,64,0
  shows them.
- A vanilla barrel with 7 sticks never shows the emeralds and the blue chest
  never shows the sticks.
- `saves/EnderStorageE2E/enderstorage/frequencies.dat` exists and contains
  `f blue,blue,blue`; after `save` + `quit` + relaunch the blue chest still has
  the 3 emeralds and the white chest the 5 diamonds.

### Fail-capable e2e (required)

`SELFTEST=1 tools/e2e.sh` flips the sharing assertion (B must be empty) and the
scenario **fails** as required:

```
FAIL: expected an empty container at 4,64,0; got [{"count":5,"item":"minecraft:diamond"}]
selftest_exit=1
```

### Pin/harness findings from this port

- **The debug build is unusable for this scenario** (not the port's code):
  `cargo build` (debug, overflow checks on) panics in
  `horizon_client::game::spawner::tick_remote_spawners` (`spawner.rs:483`,
  `attempt to negate with overflow` at `i32::MIN.abs()`) a few seconds into the
  End arena. The fast profile has overflow checks off and runs fine; the e2e
  therefore uses the fast binaries.
- **A content mod's `data/` pack does not reach the loot/recipe registries from
  a `--dev-mod` folder** in this environment: `/loot give` and `/recipe give`
  report the ids unknown, and a block with a shipped
  `data/<id>/loot_table/blocks/<name>.json` drops nothing. The same probe with
  `ports/dyenamics/content` fails identically, so it is not this port's
  content. The port therefore builds the chest item in `loot_drops` (where it
  also carries the frequency) and de-duplicates a table drop if one does load;
  the shipped table stays as the path an installed `.hmod` would use.
- **A mod container menu's client-side `container` is a sentinel**
  (`[-2147483648, 0, 0]`), so the e2e proves the menu by `screen: container`
  plus the 27 client slots and their items, not by the block position.
- `ctl give` syncs to the client asynchronously: a `ctl select <item>` right
  after it fails until a tick passes (the e2e waits).

## Re-pin to `41f822b` + the ender tank (2026-11-06)

**Class/tier:** content / **machines** (`ports/ledger.csv`; approach per
`horizon/docs/modpacks.md` §"What packs need, and what runs today": the tank is
a block entity with a fluid capability, a content block + item + models, and a
`use_item_on`/`bucket_empty` interaction — not a data-only carry).

**Migrated:** Horizon `41f822b659789780f58d32c63ddfb6887ea1b8bf` (432 hooks /
174 helpers), horizon-mixins `5a64af938ec86b00d53d16a408aabc0038fb3e57`; the
`game.rs` hash in `compatibility.json` is computed from the pin
(`2488718…91e`). `tools/horizon.py` uses the `--lib` embedded-test target.

**Feature — the tank (slice 2).** Upstream keeps one `EnderLiquidStorage` per
frequency (16 buckets). The port mirrors that with a second pure store:

- `runtime.rs`: `Tank` (fluid id + millibuckets, clamped to 16,000, one fluid at
  a time), `TankStore` (one tank per `Frequency`, its own `tanks.dat` codec) and
  `sync_tank`/`commit_tank`/`switch_tank`, the same three-way merge the item
  store uses (first tick: the store wins, or a non-empty unknown tank
  bootstraps it; afterwards local changes win, remote changes are adopted).
- `support.rs`: the tank block entity's `fluids` entry is the mirrored copy;
  its tick applies a queued frequency and merges with the shared store.
- `block_entity_fluids` (API 54): one 16,000 mB tank, all six faces reach it,
  inputs/outputs tank 0.
- `right_click_block`: an empty bucket drains one 1,000 mB bucket into a
  water/lava bucket; a lava bucket fills one bucket. The click is always
  claimed for a tank so a full/refused tank never pours into the world.
- `bucket_empty` (API 179): a water bucket's target is the tank itself (the
  block's `minecraft:cauldron` template is a `LiquidBlockContainer`), so this
  hook fills the tank and cancels the pour. Lava's target is the cell beside,
  which is why lava goes through the click hook instead.
- The content adds `enderstorage:ender_tank` (cauldron template: the vanilla
  cauldron model/collision stands in for upstream's custom tank renderer, a
  recorded deviation), its item model, the upstream `BWB/OCO/BPB` recipe
  (cauldron in the middle), a self-drop loot table, the pickaxe tag, the name
  and the creative tab entry.
- `place_block`/`destroy_block`/`loot_drops`/`explosion_detonate` treat the tank
  like the chest: the item carries the frequency, a broken tank commits its
  fluid to the store, empties its block entity and drops the tank item with the
  frequency.
- `world_lifecycle`/`server_tick`/`server_stopping`: load/save `tanks.dat` with
  the same one-second debounce as `frequencies.dat`.

`/enderstorage info` now reports a tank's fluid and amount, and
`/enderstorage freq` accepts a tank position or a held tank item.

**Deviations:** no custom tank renderer/input-output dial/redstone control
(deferred); the tank renders as a cauldron; a crash can lose up to a second of
tank changes (same debounce as the item store). The pouch, owned frequencies,
sub-hit dye pads, faithful grid crafting and the frequency in the menu title
remain deferred as recorded above.

### Verification state (2026-11-06, pin `41f822b`)

| Step | Result |
|---|---|
| runtime tests | `cargo test --locked --offline`: **27 passed**, 0 failed (17 slice-1 + 10 tank/merge tests) |
| staged stage | exit 0, revision `41f822b6…`, 17 injections, 2 modules |
| staged check | `cargo_exit: 0`, **0 warnings** (`target/horizon-check.log`) |
| staged embedded test | **not completed** — the machine was OOM-thrashing and the session restarted mid-compile twice; the log was never written |
| fast build + ctl | **not completed** (same reason) |
| e2e | **not run** (needs the build above) |
| content `.hmod` | **not rebuilt**; `content/enderstorage.hmod` is still the old 2,740 B slice-1 package (the `--dev-mod` e2e path uses the folder, so the tank block/recipe/assets are already on disk) |

The next session must run `stage → check → test → build` + `ctl` + `tools/e2e.sh`
through a build slot (one slot, `CARGO_INCREMENTAL=0`), then rebuild the
`.hmod` for the tank and record the artifact size/sha256.

Skills: superpowers/using-superpowers, test-driven-development, systematic-debugging, verification-before-completion; BeautifulRust/rust-best-practices

## Verification results (final, 2026-11-07, pin `41f822b6`)

Pin **`41f822b659789780f58d32c63ddfb6887ea1b8bf`**, mixins
**`5a64af938ec86b00d53d16a408aabc0038fb3e57`** (schema 6); checkouts
`ports/_shared/pins/horizon-41f822b` / `horizon-mixins-5a64af9`. The campaign
pin moved to `1d63e0a5` while this job ran; this port stays at its brief's
`41f822b6` (valid: the catalog is a superset) and migrates at its next touch.
Every command below ran through `ports/tools/build-slot.sh` with
`CARGO_INCREMENTAL=0 HORIZON_MIXINS=<mixins pin>`, never a bare `cargo`; the
fast game and e2e used the pin-matched `41f822b6` shared `horizon-ctl`.

### Ladder

| Step | Command (via the slot runner) | Result |
|---|---|---|
| stage | `python3 tools/horizon.py stage --horizon …/pins/horizon-41f822b` | `stage_changed: true`, revision `41f822b6…`, exit 0 |
| check | `… check …` | `cargo_exit: 0`, **0 warnings** (`target/horizon-check.log`, evidence `horizon-check.log`) |
| test | `… test …` | `test result: ok. **27 passed**; 0 failed; 0 ignored; 0 measured; 1105 filtered out` (evidence `horizon-test.log`) |
| build | `… build …` (fast profile) | `cargo_exit: 0` (`binary: …/slot-2/target/fast/horizon-client`; evidence `build-report.log`) |
| e2e | `build-slot.sh e2e -- … -- tools/e2e.sh` | exit 0, `PASS: …`, `EXIT:0` (evidence `e2e.log`) |

The embedded filter in `tools/horizon.py` was widened from
`game::enderstorage::tests` to `game::enderstorage::` so the tank suite
(`game::enderstorage::tank_tests`, 10 tests) runs embedded; the old filter
silently excluded it and the embedded run showed only 17.

### In-game tank scenario (quoted from `e2e.log`)

```
== the tank: a water bucket fills the shared 16-bucket tank ==
  info(18,64,0): Ender Tank: white / white / white (minecraft:water 1000 mB, 1000 mB in the store)
  info(22,64,0): Ender Tank: white / white / white (minecraft:water 1000 mB, 1000 mB in the store)
  info(20,64,4): Ender Tank: blue / blue / blue (empty 0 mB, 0 mB in the store)
{"inventory_change":{"minecraft:bucket":1,"minecraft:water_bucket":-1}, …}
== an empty bucket drains the shared tank ==
  info(18,64,0): Ender Tank: white / white / white (empty 0 mB, 0 mB in the store)
  info(22,64,0): Ender Tank: white / white / white (empty 0 mB, 0 mB in the store)
  drained bucket: [{"count":1,"item":"minecraft:water_bucket","slot":3}]
== a vanilla cauldron still takes the bucket (differential control) ==
  cauldron state: minecraft:water_cauldron
  info(18,64,0): Ender Tank: white / white / white (empty 0 mB, 0 mB in the store)
== the store file exists and survives a relaunch ==
  frequencies.dat: f blue,blue,blue
  tanks.dat: t white,white,white minecraft:water 1000
  info(18,64,0) after relaunch: Ender Tank: white / white / white (minecraft:water 1000 mB, 1000 mB in the store)
  info(22,64,0) after relaunch: Ender Tank: white / white / white (minecraft:water 1000 mB, 1000 mB in the store)
```

What the control phases prove: the **blue** tank (20,64,4) stays empty while
18 and 22 share one water tank (frequency isolation), and a **vanilla
cauldron** takes the water bucket (`minecraft:water_cauldron[level=3]`) while
the ender tank beside it stays at 0 mB — so the fill/drain is the tank's
behaviour, not a generic bucket/cauldron path. The chest phases (27-slot
sharing, blue isolation, menu, dye, re-colour, drop) still pass, and the
store files survive `save` + quit + relaunch.

### Fixes this session (all in `ports/enderstorage/**`)

1. **Water buckets are claimed in `right_click_block`.** The pin's
   `bucket_empty` hook only reaches a LAN guest (`game.rs:7207`,
   "a game's own player is not asked"), so a host's water bucket on the tank
   did nothing. `on_right_click_block` now handles `bucket_fluid(…)` too (water
   and lava); a guest still never reaches `bucket_empty` because the click is
   cancelled first.
2. **Bucket swaps use the documented inventory helpers.** `swap_one` uses
   `native_take_items` + `native_give_stack` instead of a raw `held_mut`
   write, so the change is an inventory change the game can sync.
3. **One-tick delayed hand resend + exact held slot.** The pin's integrated
   server did not carry the mod's held write to the window client
   (`leave_guest`/tick ordering): `queue_sync` now queues one tick
   (`sync_ready`) and `pending_held` writes the resulting held slot into the
   hub record before `send_inventory`. This is why the drained bucket now
   appears on the client (`drained bucket: … water_bucket`).
4. `tools/horizon.py`: embedded-test filter widened (above).
5. `tools/e2e.sh`: the broken-chest drop assertion accepts the pin's
   `picked_up` hand-off (and clears it so the held-blue check is
   unambiguous); passes teleport within reach before each tank/cauldron
   interaction; echoes each `info`/`has`/`empty` reply and the store lines.
6. `tools/hmod-load.sh`: proves the built `.hmod` loads on the shared
   unmodded `41f822b6` game with `--dev-mod <hmod>` (`enderstorage:ender_tank`
   placed, `enderstorage:ender_chest` given) and that the same ids are
   **unknown** without it (negative control:
   `Unknown block type 'enderstorage:ender_tank'`).

### Content package

Rebuilt with the pin's `cargo-horizon-mod` (offline, in a slot):
`content/enderstorage.hmod` **4,258 B**, SHA-256
`6cccd1cb633b42bfef3b3c3e18cccb84360555478b2e46d563045dbcbcff9c3e`,
**14 entries**; `horizon-mod check` reports content only, API 0.2. Evidence:
`ports/_shared/evidence/enderstorage/{hmod-build,hmod-check,hmod-load}.log`.

### Remaining gaps / deviations (slice 2, unchanged)

No custom tank renderer/input-output dial/redstone control (the tank renders
as a cauldron template); no pouch, owned frequencies, sub-hit dye pads,
faithful grid crafting or frequency in the menu title; the store write is
debounced (a crash can lose one second); the client sees a bucket swap one
tick late (recorded). The tank's block entity carries the fluid; the vanilla
cauldron state is not used.

## Content embedded in the bundle; re-verified in game (2026-11-10)

**Beat: one file per project.** The registry takes one `file` per version, so a
port that ships a `.hmod` *and* a `.hnmod` cannot be listed faithfully. This port
now follows the AE2 pattern proved on `charginggadgets` (PR #526): the built
content mod travels **inside** the bundle at
`mixins/enderstorage/data/enderstorage-content.hmod`, and `mixins/enderstorage/embedded_content.rs`
compiles it in with `horizon_client::native_data!` and injects it at
`content_root` (`target = "horizon_client::game::mods::content_root"`,
`kind = "HEAD"`, `cancellable = true`). The helper writes the file to
`.horizon-cache/enderstorage-embedded-content.hmod` once, appends it to the dev-mod list
and returns the merged root; the recursive call stops at its own
`dev.contains(&file)` guard, so the vanilla body runs once. The `.hmod` stays in
`content/` as the build input; `tools/package.py` refuses a stale copy in `data/`.

**Proved with no `--dev-mod`:** the e2e launches the game *without* passing the
content folder, so every content id and every behaviour it asserts comes from the
bundle. `EMBEDDED=1` is the flag; the launch line passes an empty dev-mod list.

| Artifact | Size | SHA-256 | Entries |
|---|---:|---|---:|
| `content/enderstorage.hmod` (input) | 4,258 B | `6cccd1cb633b42bfef3b3c3e18cccb84360555478b2e46d563045dbcbcff9c3e` | 14 |
| `enderstorage.hnmod` (deliverable, embeds it) | 29,489 B | `9342ca9b43a630332f92c2b94be00939f2807e8db98cfe96f37cfff66651b3b4` | 23 |

E2E (one lease each, `CARGO_INCREMENTAL=0`, shared `1d63e0a5` `horizon-ctl`, the
port's own fast game): default `PASS` + `EXIT:0`; `SELFTEST=1` `FAIL` + `EXIT:1`.

`python3 ports/tools/check-e2e-logs.py enderstorage --strict` → every log carries its
own `PASS`/`FAIL` + `EXIT:` pair. `python3 ports/tools/upstream_ready.py enderstorage` →
**READY (exit 0)**.

## Reviewer repairs (2026-11-11) — PR review items and what changed


Each item below is quoted from `ports/_shared/horizon-mods/reviews/pr-*-enderstorage.md` (the review is the specification), with what this repair did about it.

- **Reviewer:** [P1] mirrored inventory is not safe shared storage (two withdrawals of 32 from 64 left 32)
  **Repair:** Fixed: the mirror merges **count deltas** into the authoritative store instead of writing the local absolute value, so two withdrawals subtract twice and two inserts add twice; an item that no longer fits stays in the chest that inserted it. A slot whose *item* is replaced on two chests in one tick is a documented tie. Tests: `two_chests_each_withdraw_from_one_shared_stack`, `two_chests_each_insert_into_one_shared_stack`, `an_insert_that_does_not_fit_is_kept_in_the_chest_not_destroyed`, plus the tank pair `two_tanks_each_bucket_out_of_one_shared_tank` / `two_tanks_each_fill_one_shared_tank`. The old `tick_local_wins_the_same_slot` test remains for the different-item case it really covers.
- **Reviewer:** [P2] MIT notices not in the bundle
  **Repair:** `LICENSE` now carries `Copyright (c) 2020 covers1624, ChickenBones, Christopher R. Thompson (Ecu)`; both archives carry the notice.
- **Reviewer:** description truncated, relative link, bullets
  **Repair:** Rewritten: complete sentences, absolute link, real list, and the merge rule described.
- **Reviewer:** registry artifact delivery
  **Repair:** **Staging (orchestrator, not ours)**: the artifact is not in registry release/staging as `<sha256>.<ext>`; the orchestrator answers it with `horizon-mods#686` (no write access to the registry's releases). Every repackaged artifact below has a fresh sha256 for that re-push, and the author release must be re-uploaded from the port repository.

Skills: superpowers/using-superpowers,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

### Repair verification (2026-11-11/12)

- Staged `check`: check exit 0 (`ports/_shared/evidence/repair-2026-11-11/enderstorage-check.log`)
- Embedded tests: embedded `game::enderstorage::` **32 passed; 0 failed** (`ports/_shared/evidence/repair-2026-11-11/enderstorage-test.log`)
- In-game: e2e **PASS** + `EXIT:0` (`ports/_shared/evidence/repair-2026-11-11/enderstorage-e2e.log`): the shared store, re-colour commit, tank, bucket and relaunch legs still pass after the delta merge
- `cargo test` (standalone lib), `cargo clippy --all-targets -- -D warnings` and
  `cargo fmt --check` are clean in the port; the artifacts were built twice and
  hash identically (`registry.toml` carries the sha256 above).
- Skills: superpowers/using-superpowers,systematic-debugging,test-driven-development,verification-before-completion; BeautifulRust/rust-best-practices,rust-port


## Migration to the SDK format (0.2.0, 2026-11-18)

Horizon's mod-API merge (#16941, launcher ≥ 0.2.70, PR #17992) retired `.hnmod`: the registry closed
every `.hnmod` submission on 2026-11-18 with one reason, and an `.hnmod` no longer loads. This port's
former submission, **PR #855** (`enderstorage` 0.1.0), was closed by that purge. **0.2.0** is the same
behaviour republished as one flat SDK `.hmod`; the changelog text is below.

Pins: SDK nightly **`0b14f8acfd97fa2c750e42795249dcc981178ca4`** (2026-11-18, `package_format` 6,
`content_api` "0.2"), mixins **`e59da9094f0c2fdda6c627fe9eff22dec6a906f0`**, launcher 0.2.78,
`cargo-horizon-mod` from `horizon-rust/horizon@main`. The pinned SDK is cached in-tree at
`../_shared/sdk/0b14f8a/` and fetched into `.horizon/sdk/` (gitignored) by the build.

### What moved, and where the retired tree is

| 0.1.0 path | Now | Evidence |
|---|---|---|
| `mixins/enderstorage/runtime.rs` | `src/runtime.rs`, **copied with `cp`, `cmp`-checked** | `retired-hnmod-0.1.0/mixins/enderstorage/runtime.rs` |
| `mixins/enderstorage/support.rs` + 17 hook helpers | `src/support.rs` (glue) + `src/lib.rs` (the one `Hooks`) | `retired-hnmod-0.1.0/mixins/enderstorage/` |
| `mixins/enderstorage/horizon-mixin.toml` (17 `[[injection]]`, 2 `[[module]]`) | no plan: `Registrar` declarations and typed `Hooks`/Part methods | `retired-hnmod-0.1.0/mixins/` |
| `mixins/enderstorage/data/enderstorage-content.hmod` + `embedded_content.rs` (AE2 pattern) | gone: the package carries `assets/` and `data/` itself | `retired-hnmod-0.1.0/mixins/` |
| `content/` (`horizon-mod.toml`, `assets/`, `data/`) | the port root: `horizon-mod.toml`, `assets/`, `data/` | `retired-hnmod-0.1.0/horizon-mod.toml` |
| `content/enderstorage.hmod` (2,740 B content carry) | not needed: content is inside the one package | `retired-hnmod-0.1.0/enderstorage.hmod` |
| `enderstorage.hnmod` (34,626 B, embeds the content) | `enderstorage.hmod` (49,006 B, native + content) | `retired-hnmod-0.1.0/enderstorage.hnmod` |
| `compatibility.json`, `rust-toolchain.toml` | `[native]` in `horizon-mod.toml`; the pinned commit decides the toolchain | `retired-hnmod-0.1.0/` |
| `tools/horizon.py`, `tools/package.py`, `tools/package.sh`, `tools/test_stage.py`, `tools/test_template.py`, `tools/stamp_license.py`, `tools/hmod-load.sh`, `tools/audit/`, `.github/workflows/ci.yml` | deleted: staging, `.hnmod` packaging and the plugin-injection audit belong to the retired format | `retired-hnmod-0.1.0/tools/`, `retired-hnmod-0.1.0/.github/` |
| `Cargo.lock` | not kept: it is packed and changes the artifact (trap 5) | not kept |

**Kept unchanged:** `tools/e2e.sh` (the scenario and its assertions are format-independent; see the
two launch-line edits below), `notes.md`, `README.md`, `REPIN-AUDIT.md`, `VALIDATION.md`, `LICENSE`,
`LICENSE-NOTICE.md`.

### File map (0.2.0)

| Path | What it is |
|---|---|
| `horizon-mod.toml` | the only manifest and identity: `id = "enderstorage"`, `version = "0.2.0"`, `api = "0.2"`, `side = "both"`, `capabilities = ["registries"]`, `[native]` pinned to `0b14f8a`/`e59da90` |
| `Cargo.toml` | one crate, `edition = "2024"`; its only dependency is `horizon-mod-api` from `.horizon/sdk/` |
| `src/lib.rs` | the one `#[mod_api::horizon_mod] impl Hooks`: 12 hook methods, each one line into `support` |
| `src/support.rs` | all the game glue: the store files, the two Parts, the item Part, clicks, buckets, commands. 15 unit tests of the codecs and declarations |
| `src/runtime.rs` | the pure truth (frequency, `Store`, `TankStore`, `sync`/`commit`/`switch`), **byte-identical**, 32 tests |
| `assets/`, `data/` | the carried content, moved from `content/` (chest and tank blocks, items, recipes, loot, tag, creative tab, lang) |
| `LICENSE`, `LICENSE-NOTICE.md` | MIT text and provenance, **inside** the package |
| `tools/e2e.sh` | the in-game scenario |
| `enderstorage.hmod` | the deliverable (49,006 B, sha256 `b4d9d58b…e586`) |

### Helper → hook table

Each former `[[injection]]` helper is now one method; the helper file itself is gone.

| 0.1.0 injection (hook, API) | 0.2.0 |
|---|---|
| `embedded-content` (`content_root`, AE2 HEAD, cancellable) | gone — the flat `.hmod` carries the content |
| `component-types` (`component_types` 65) | `Hooks::component_types` → `support::declare_component` |
| `block-entity` (`block_entity` 15) | the two block entity **types** declared in `Hooks::register` (`block_entity_type("ender_chest"/"ender_tank").blocks(…)`) |
| `block-entity-ticks` (15) | `support::Chest`/`support::TankPart`, `BlockEntityPart::block_entity_ticks` → `event.ticks = true` |
| `block-entity-container` (16/17) | `Registrar::block_container` with `support::container()` (27 slots, every face, `minecraft:generic_9x3`) |
| `block-entity-fluids` (54) | `Registrar::block_fluids` with `support::tanks()` (one 16,000 mB tank, every face) |
| `bucket-empty` (179) | `Hooks::fill_bucket` → `support::fill_bucket` |
| `block-entity-tick` (17) | `BlockEntityPart::block_entity_tick` → `support::tick_chest` / `support::tick_tank` (two Parts, so neither checks its own id) |
| `right-click-block` (21) | `Hooks::right_click_block` → `support::right_click` (dye band, tank bucket) |
| `place-block` (14) | `ItemPart::on_block_placed_by` on `support::Placed` (attached to both items) |
| `destroy-block` (14) | `Hooks::break_block` → `support::break_block` |
| `loot-drops` (75) | `Hooks::loot_drops` → `support::loot_drops` |
| `explosion-detonate` (22) | `Hooks::explosion_detonate` → `support::explosion_detonate` |
| `world-lifecycle` (v1) | `Hooks::world_lifecycle` → `support::world_lifecycle` |
| `server-tick` (4) | `Hooks::server_tick` → `support::server_tick` |
| `stopping` (`server_stopping` v1) | `Hooks::server_stopping` → `support::server_stopping` |
| `register-commands` (8) | `Hooks::register_commands` → `support::declare_commands` |
| `perform-command` (8) | `Hooks::run_mod_command` → `support::run_command` (typed `CommandInvocation`, not a split line) |

`uses.json` in the package lists what the build recorded: 55 hook entries, 54 methods, 6 Parts, the
`horizon:fluids` and `registries` capabilities, and 240 types (`evidence/enderstorage/sdk-uses-from-package.json`).

### The ladder (all inside one build slot, `CARGO_INCREMENTAL=0`, no `--target-dir`)

`build-slot.sh` still speaks the retired tool, so unlike a `.hnmod` port there is **no staging step and
no staged tree**: the SDK crate is compiled in place against `.horizon/sdk/`.

| Step | Command | Result |
|---|---|---|
| tests | `cargo test` | **47 passed**, 0 failed (32 `runtime::`, 15 `support::`) — `evidence/enderstorage/sdk-test.log` |
| lints | `cargo clippy --all-targets -- -D warnings` | exit 0, 0 warnings — `sdk-clippy.log` |
| format | `cargo fmt --check` (**not** `--all`: that checks the fetched SDK) | exit 0, empty diff — `sdk-fmt.log` |
| package | `rm -f Cargo.lock && cargo horizon-mod build` | `SDK 0b14f8a … in ./.horizon/sdk`, `Built ./target/horizon-mod/enderstorage.hmod` — `sdk-build.log` |
| registry check | `cargo horizon-mod check enderstorage.hmod` | `enderstorage 0.2.0 (native-mod, format native-1/0b14f8acfd97fa2c750e42795249dcc981178ca4/e59da9094f0c2fdda6c627fe9eff22dec6a906f0, for 26.3)` / `49006 bytes, SHA-256 b4d9d58b21103caadd58e5df8405cdd521a565b2675cb55e2a8a1b516ec6e586, unsigned`, **EXIT 0** — `sdk-check.log` |
| machine form | `cargo horizon-mod check … --json` | `{"ok":true,…,"kind":"native-mod","sha256":"b4d9d58b…","size":49006,"version":"0.2.0"}` — `sdk-check-json.log` |
| fits the pinned build | `cargo horizon-mod fits enderstorage.hmod --build nightly` | `EnderStorage:` / `0b14f8a  made for`, **EXIT 0** — `sdk-fits.log` |
| runtime untouched | `unzip -p enderstorage.hmod src/runtime.rs \| sha256sum` | `88c49c34…9d32` = the retired file and `src/runtime.rs`, byte for byte |

### Traps the next port must know

1. **The retired paths must be gone before the first build.** `unexpected package path:
   mixins/enderstorage/runtime.rs` — the project root may hold package paths only. `mixins/`, the
   `.hnmod`, `compatibility.json`, `rust-toolchain.toml`, `content/` and the old tools all moved to
   the evidence folder *before* `cargo horizon-mod build`.
2. **A 38-character pin reads as a missing pin** (`native requires game and exact revisions`). Copy
   both 40-hex commits; the mixins commit **moved** (`5a64af93…` → `e59da909…`).
3. **`check` with no file argument compiles wasm** (`can't find crate for 'core'`). `check <file.hmod>`
   for the package, `cargo check`/`cargo test` for the native build.
4. **`cargo fmt --all` reports the SDK's own files.** Use `cargo fmt --check`.
5. **A packed `Cargo.lock` changes the artifact** and pins versions newer than the SDK's own lock:
   `rm -f Cargo.lock` right before the build, `/Cargo.lock` in `.gitignore`.
6. **`side` is the installation side:** `both`, because single player's integrated server belongs to
   the client installation.
7. **`capabilities = ["registries"]` is the one shared value**; the schema refuses anything else,
   even for a mod that registers nothing (this one registers blocks, items and a component).
8. **`src/runtime.rs` must be `pub mod runtime;`** or every `pub` item warns `dead_code`.
9. **`Hooks`/Parts are `Send + Sync`:** the shared store is a `static Mutex<Option<Core>>` (the same
   shape `integrateddynamics`/`minecolonies` use), never a `RefCell`.
10. **A `#[non_exhaustive]` enum needs a wildcard:** `ServerTickPhase`, `WorldPhase`,
    `FluidIdentity` and `BlockEntityTickReply` all forced one (the `WorldPhase` wildcard is where the
    missing open phase is handled).
11. **`JavaString` is not exported.** Compound keys are built with `"key".into()` (the argument type
    infers it) and strings with `Tag::String(text.as_str().into())`; `to_string_lossy()` reads them.
12. **No `log` crate.** A native mod may not add a crate and the SDK exports no logger, so the store
    decoder's warnings and write failures have no route to the player (see the gaps).
13. **`java.lang`-style direct writes are gone.** The 0.1.0 glue read `game.world.block_entities`,
    `game.held()`, `game.world.modified` and the LAN hub directly; all of it is now the host API:
    `block_entity`/`item_slot`/`set_item_slot`/`merge_data`/`set_changed` inside `host.transaction`,
    `player.inventory_slots`/`set_inventory_slot`, `level.capability(host, &FLUIDS, …)` and
    `player.action_bar`.
14. **There is no `WorldPhase::WorldOpenReady` at this pin** (only `WorldOpenFailed`,
    `WorldCloseFinal`, `WorldCloseFailed`). The store is loaded lazily: the first server tick of a
    world whose `host.world_dir()` differs from the loaded one loads it, and every close phase saves
    and forgets it, so the next world loads its own.
15. **`Slot::encode`/`decode` take no host**, and the SDK exports neither `to_snbt` nor `parse_snbt`
    (only `host.item_from_snbt`, which needs a host), so the store's item lines are the stack's
    **network NBT in hex** (`i <slot> hex:<bytes>`). The `f <frequency>` lines stay readable.
16. **`fill_bucket` carries no player** — it is `host.players().acting_player()`. The hook also fires
    for a host's own player at this pin (the 0.1.0 `bucket_empty` gap), so `right_click_block` claims
    a bucket click on the tank first.
17. **`r.item_part(r.item_key(id), part)` does not borrow-check** (two mutable borrows of the
    registrar): name the key in a local first.
18. **`LevelDimension`/`BlockState` are the values, not names.** Compare `state.block()` with
    `host.block_key(BLOCK)` rather than turning states into strings.

### Behaviour that changed with the format (deliberate, and why)

- **The LAN hand-resend workaround is gone.** 0.1.0 kept `sync_players`/`sync_ready`/`pending_held`
  and rewrote `host.hub.guests[…].inventory` by hand, because the old pin's integrated server did not
  carry a mod's held-stack write to the window client. `player.set_inventory_slot` sends the slot with
  the tick's own inventory sync, so the port writes the slot and drops the workaround. The bucket
  swap and the dye consumption are the same two writes, now through the documented path.
- **The store's item lines are hex network NBT** (trap 15). The file format was already the port's own;
  `f` lines and the file names are unchanged, so `saves/<world>/enderstorage/frequencies.dat` still
  shows `f blue,blue,blue`.
- **The world loads on the first tick, not on an open phase** (trap 14). Observable only as: a command
  typed before the first tick of a world sees an empty store.
- **No log lines** for a corrupt store file or a failed write (trap 12); a failed write is retried on
  the next debounce instead.
- **`tools/e2e.sh` now defaults to a launcher-built game** (`horizon-launcher native-build`) with no
  `--dev-mod` folder: the package carries its own content and a native `.hmod` cannot load on an
  unmodded game.

### Gaps after the migration

Everything in the 0.1.0/0.2.0 feature gaps above still stands (pouch, owned frequencies, the three dye
pads, faithful grid crafting, the lid and the custom renderers, the debounced write). Added by this
format:

1. **No in-game re-run in this environment.** The e2e needs a game built by the launcher with this
   package, and `horizon-launcher` is not installed here (the same trap `imfast` hit). The 0.1.0 and
   2026-11-11 runs remain the behaviour's evidence (`evidence/enderstorage/e2e.log`,
   `e2e-repair-2026-11-11.log`, `e2e-selftest.log`); what changed is the *transport* of the same calls,
   not the rules, which are byte-identical and tested.
2. **The menu id is the vanilla `minecraft:generic_9x3`.** A mod menu type would need a mod screen
   (`data/<id>/horizon/menu/` + a `screen` Part), which this port does not have; whether the vanilla
   menu still opens from `Registrar::block_container` is exactly what the in-game run would prove.
3. **`ItemStack::to_nbt` needs the host**, so a stack whose id this build does not know is dropped from
   the store rather than kept (it could not be shared by id either).

### Changelog (0.2.0)

> **0.2.0 — republished as an SDK `.hmod`.** Horizon's mod-API merge (launcher ≥ 0.2.70) retired
> `.hnmod` and closed **#855** (`enderstorage` 0.1.0); this version supersedes it. One flat
> `enderstorage.hmod` now carries the code *and* the content (blocks, items, recipes, loot, lang,
> creative tab): `src/lib.rs` is the one `impl mod_api::Hooks`, `src/support.rs` the glue, and
> `src/runtime.rs` is byte-identical to 0.1.0, so the store, the merge and the tank behave exactly as
> before. Built against SDK `0b14f8a` / mixins `e59da90` for 26.3. The `.hnmod`, the mixin plan, the
> 17 per-hook helpers and the embedded-content injection are gone; the LAN hand-resend workaround is
> replaced by `player.set_inventory_slot`; the store's item lines are now hex network NBT; the world
> store loads on the first server tick. Same feature set and the same gaps (pouch, owned frequencies,
> dye pads, grid crafting that carries colours, custom renderers).

Skills: superpowers/using-superpowers, brainstorming, writing-plans, test-driven-development, systematic-debugging, verification-before-completion; BeautifulRust/rust-best-practices, rust-port

## 26.3 dialect sweep (2026-11-21) — carried recipes and loot tables, proven in game (0.2.3)

The shared checker `ports/tools/check_261_dialect.py` (generalised from `ports/modularrouters/tools/data_shape.py`
and `ports/createaddition/tools/data_shape.py`) found the 1.21.1 forms still in the package that had shipped
at **0.2.2**; `cargo horizon-mod check`, `fits` and every unit test had passed on them, and the content
was dead in game (a recipe returns nothing; a block drops empty).

| Family | Files | 1.21.1 form that shipped | 26.3 form |
|---|---|---|---|
| recipe ingredients | 2 (`ender_chest`, `ender_tank`): `{"item": …}` / `{"tag": "minecraft:wool"}` in `key` | `{"item": "…"}` / `{"tag": "…"}` | `"minecraft:…"` / `"#c:…"` |
| loot pools | none (both tables already used the singular 26.3 condition and integral rolls) | `"conditions": [ … ]`, `bonus_rolls`, `"rolls": 1.0` | one `"condition": {"type": "minecraft:…"}`, no `bonus_rolls`, `"rolls": 1` |

The loot phase reports n/a; both carried tables were already in the 26.3 shape and were not touched.

**Red, kept:** `ports/_shared/evidence/enderstorage/dialect-check-red.log` — the checker exits 1 on the pre-fix
package itself (`dialect-prefix-0.2.2.hmod`, 0.2.2, kept in the same folder), naming every file.
A reconstructed fixture carrying all three loot shapes plus a `requires_tool` block with no mineable tag is
red too (`../../morered/dialect-check-fixture-red.log`). The checker's `--selftest` fails when any shape is
accepted.

  `recipe ender_chest.json: crafting_shaped -> {"count": 1, "item": "enderstorage:ender_chest", "slot": 200}`; `the result reached the inventory (1 enderstorage:ender_chest), the grid emptied, and minecraft:ender_pearl was consumed`

  `n/a: this port's loot tables were already in the 26.3 form`

The in-game leg is `tools/e2e-dialect.sh` (`ports/_shared/evidence/enderstorage/e2e-dialect.log`): `PASS` + `EXIT:0`,
and `SELFTEST=1` inverts the expectation and ends `FAIL` + `EXIT:1` (`e2e-dialect-selftest.log`).
`check-e2e-logs.py enderstorage --strict` exits 0.

**Ladder** (all in `build-slot.sh` leases, `CARGO_INCREMENTAL=0`, `BUILD_LOCAL=1`):

| Step | Command | Result |
|---|---|---|
| tests | `cargo test --offline` | **49 passed**, 0 failed (`dialect-test.log`) |
| package | `rm -f Cargo.lock && cargo horizon-mod build` (twice) | built against **0a875da** (re-pinned from 0b14f8a), second build `cmp`-identical (`dialect-build-1.log`, `dialect-build-2.log`) |
| registry check | `cargo horizon-mod check enderstorage.hmod` | `enderstorage 0.2.3 (native-mod, format native-1/0a875da…/e59da90…, for 26.3)`, **53,203 B**, sha256 `9ad59a8b9d09…` (`dialect-check.log`) |
| fits the pin | `cargo horizon-mod fits enderstorage.hmod --build 0a875da` | `0a875da  made for`, exit 0 (`dialect-fits-0a875da.log`) |
| fits the previous build | `… --build 0b14f8a` | `fits`, exit 0 (`dialect-fits-0b14f8a.log`) |
| the gate | `python3 ports/tools/verify-sdk-package.py enderstorage` | **1/1** (`dialect-gate.log`) |

Package 0.2.3: **53,203 B**, SHA-256 `9ad59a8b9d0981471497eea8e26196b1b1460e0327b7bb298148c3229a8f62b7`.

Skills: superpowers/using-superpowers,systematic-debugging,test-driven-development,verification-before-completion; BeautifulRust/none (no Rust change)

## Reviewer repairs (2026-11-21) — PR #1538: two inventory-loss cases (0.2.4)

The reviewer of PR #1538 (`levzzz5154`) read the bucket and tank glue and reported:

> The repaired recipe exposes two inventory-loss cases: filling from a stack of empty buckets replaces
> the whole stack, and placing a tank on a stocked frequency can erase the shared fluid because the
> code records the snapshot before initializing the tank. Preserve the other empty buckets and
> initialize the tank before taking the snapshot.

Both were reproduced on the **delivered 0.2.3 package** at the campaign pin before any edit, and a
third one surfaced while fixing the first two.

### Red 1 — a stack of empty buckets loses the rest of the stack (`runner`, quoted)

Probe `ports/_shared/evidence/enderstorage/probe-bug1-stack-0.2.3.sh` on a launcher-built 0.2.3 game
(`red-bug1-stack-0.2.3.log`). The tank's compound is stocked with 4000 mB (the pin's bucket *fill*
path keeps no write, so the compound is where the port's tank lives), then one empty-bucket click
with a stack of eight:

```
  before: [{"item":"minecraft:bucket","count":8}, …]
  after:  [{"item":"minecraft:bucket","count":1}, …]
  tanks.dat: # enderstorage-tanks 1 t white,white,white minecraft:water 3000
```

Eight buckets became **one** item and the seven others were destroyed (and no full bucket was in the
hand: `swap_held` had replaced the whole slot). Root cause: `support::swap_held` wrote
`ItemStack::new(key, 1)` over the held slot, whatever its count.

### Red 2 — a tank placed on a stocked frequency erases the shared fluid (`runner`, quoted)

Probe `…/probe-bug2-tank-0.2.3.sh` (`red-bug2-tank-0.2.3.log`): stock `red,white,white` with 4000 mB,
then place a second tank at `4,64,0` from a tank item carrying `red,white,white` (so the placement's
pending frequency differs from the fresh entity's white default and the tick's switch runs):

```
  info A: Ender Tank: red / white / white (minecraft:water 4000 mB, 4000 mB in the store)
  data B right after: … id: "enderstorage:ender_tank", frequency: "red,white,white"      <- no fluids
  t+~8  info A: Ender Tank: red / white / white (empty 0 mB, 0 mB in the store)
  data A: … fluids: [{Amount: 0, Fluid: "minecraft:empty"}], frequency: "red,white,white"
  tanks.dat: # enderstorage-tanks 1 … t red,white,white - 0
```

Root cause: `support::tick_tank`'s pending-frequency branch set `current` to the switched (store)
tank and recorded it as the entity's snapshot, but the write-back was gated on
`synced.tank != current` — with `synced.tank == current` the entity's compound was never written. On
the next tick the entity read its old empty tank, the merge treated it as a local change from the
recorded 4000 mB snapshot, and subtracted the whole 4000 from the store.

### Red 3 — one click exchanged two buckets (found by the fix, quoted)

With the hand swap written in `right_click_block`, the item's own use ran a second exchange on the
already-swapped hand: eight empty buckets ended `6 empty + 2 full` for one 1000 mB draw
(`probe-double-exchange-0.2.4.log`) — the stack survived, but a bucket of fluid was duplicated.
Claiming the click with `Success`/`Fail`/`Consume`, and writing the produced bucket through
`give_stack` or a free slot, all reproduced it; the one shape that does not is doing the swap in
`fill_bucket` (the bucket's own use), which is where it now lives
(`probe-bug1-after-0.2.4.log`: `7 empty + 1 full`, `info A … 4000 → 3000`).

### Fixes

- **`runtime::tank_write(entity, merged) -> TankWrite`** (new, with `a_tank_the_entity_does_not_hold_is_written_with_its_snapshot`):
  the tank one tick keeps is `merged`, and it **must be written** when the entity does not already
  hold it; the snapshot is that same value. `tick_tank` reads the entity's tank once (`held`) and uses
  `tank_write(&held, synced.tank)` for both the write and the snapshot, and passes the switched tank
  to `sync_tank` as the snapshot for the new frequency instead of inserting it early.
- **`runtime::bucket_swap(held_count) -> Option<BucketSwap>`** (new, with
  `a_bucket_swap_keeps_the_rest_of_the_stack`): one item of a stack becomes a bucket, the rest stay in
  the hand, and only the last item lets the produced bucket take the hand's slot (vanilla's
  `ItemUtils.createFilledResult`). `support::swap_held` shrinks the stack with `set_count` and
  gives the produced bucket through `PlayerRef::give_stack` (vanilla's `Inventory.add`: matching
  stacks, then an empty slot, then dropped at the player's feet), and restores the hand if that
  fails so the caller's transaction rolls the fluid back.
- **`support::right_click` claims the tank click for a bucket but no longer swaps the hand**; the swap
  runs in `support::fill_bucket` (the bucket's own use), so the engine's one item use cannot repeat it.
  The `fill_bucket` drain/fill stays in one transaction with the swap.
- `src/runtime.rs` therefore differs from the retired file by the two rules and their tests (the
  earlier "byte-identical" line above is history; the gate now checks the packed file equals this one).

### In-game assertions (quoted from `e2e-0.2.4.log`, `PASS` + `EXIT:0`)

```
== bug 2: a tank placed from an item on a stocked frequency keeps the shared fluid ==
  info(18,64,0): Ender Tank: red / white / white (minecraft:water 4000 mB, 4000 mB in the store)
  info(14,64,0): Ender Tank: red / white / white (minecraft:water 4000 mB, 4000 mB in the store)
  tanks.dat after the second tank: t red,white,white minecraft:water 4000
== bug 1: an empty bucket drains one bucket and the rest of the stack survives ==
  inventory after the drain: 7 empty + 1 full
  info(20,64,0): Ender Tank: white / white / white (minecraft:water 3000 mB, 3000 mB in the store)
  tanks.dat after the drain: t white,white,white minecraft:water 3000
```

The legs are fail-capable: `SELFTEST=1` inverts the sharing assertion and the run ends
`FAIL` + `EXIT:1` (`e2e-0.2.4-selftest.log`); the water-bucket-at-a-tank phase (the recorded pin
gap) and the vanilla cauldron control beside it are unchanged.

### Coverage of the families this slice touches

| family | what the leg does | result |
|---|---|---|
| tank drain by an empty-bucket stack | 8 empty buckets, one click: 7 empty + 1 full, store −1000 mB | tested (`bug 1`, `7 empty + 1 full`) |
| tank item placement on a stocked frequency | second tank placed from a red item, both read 4000 mB, `tanks.dat` keeps it | tested (`bug 2`) |
| tank fill by a full bucket | water bucket at a tank | `not ported` — recorded pin gap (`FluidTanks::insert` keeps no write); the leg asserts the bucket never pours and the tank stays empty |
| vanilla bucket control | water bucket into a cauldron | tested (`water_cauldron`) |

**Ladder** (every step in a `build-slot.sh` lease, `CARGO_INCREMENTAL=0`, `BUILD_LOCAL=1`):

| Step | Command | Result |
|---|---|---|
| unit red | `cargo test --offline` with the two new tests, before implementing them | `error[E0425]: cannot find function \`tank_write\`` / `\`bucket_swap\`` (`red-0.2.4-unit.log`) |
| tests | `cargo test --offline` | **50 passed**, 0 failed (`sdk-test.log`) |
| lints | `cargo clippy --all-targets -- -D warnings` | exit 0, 0 warnings (`sdk-clippy.log`) |
| format | `cargo fmt --check` | exit 0 (`sdk-fmt.log`) |
| package | `rm -f Cargo.lock && cargo horizon-mod build` twice | `cmp`-identical, `6509360…`, built against **0a875da** (`build-1.log`, `build-2.log`) |
| registry check | `cargo horizon-mod check enderstorage.hmod` | `enderstorage 0.2.4 (… 0a875da…/e59da90…, for 26.3)`, **54,512 B**, sha256 `6509360807e1711a0bd2c2b77859f348926060895764f16d023b485721d9b5a7`, exit 0 (`check.log`) |
| fits the pin | `cargo horizon-mod fits enderstorage.hmod --build 0a875da` | `0a875da  made for`, exit 0 (`fits-0a875da.log`) |
| fits the previous build | `… --build 0b14f8a` | `0b14f8a  fits`, exit 0 (`fits-0b14f8a.log`) |
| the gate | `python3 ports/tools/verify-sdk-package.py enderstorage` | **1/1** (50 tests, 0 warnings) |
| in game | `build-slot.sh run … bash tools/e2e.sh` with the launcher-built 0.2.4 game | `PASS` + `EXIT:0` (`e2e-0.2.4.log`) |
| fail-capable | `SELFTEST=1` | `FAIL` + `EXIT:1` (`e2e-0.2.4-selftest.log`) |
| recipe/loot dialect, unchanged | `tools/e2e-dialect.sh` with the 0.2.4 artifact | `PASS` + `EXIT:0` (`e2e-dialect.log`); `SELFTEST=1` `FAIL` + `EXIT:1` (`e2e-dialect-selftest.log`) |
| log gate | `python3 ports/tools/check-e2e-logs.py enderstorage --strict` | exit 0 (7 logs, 7 ok) |

Package 0.2.4: **54,512 B**, SHA-256 `6509360807e1711a0bd2c2b77859f348926060895764f16d023b485721d9b5a7`.

`tools/e2e.sh` now takes its scratch directory from `E2E_TMP` (the launcher exports one on `/home`;
`/tmp` is a 7.5 GB tmpfs), and its bug-1 leg stocks a fresh tank through `data merge block` because
the pin's bucket *fill* path keeps no write.

Skills: superpowers/using-superpowers,systematic-debugging,test-driven-development,verification-before-completion; BeautifulRust/rust-best-practices

## Recut to pin 11cd443 (0.2.5, 2026-12-12)

Re-cut from retired pin 0a875da91dbb0fdcb7ba8c42c11341aa229af51a to Horizon
11cd4438f756aa5ed1fb90802dfde0cf7a9e38be (mixins unchanged
e59da9094f0c2fdda6c627fe9eff22dec6a906f0). Dry-run first:
ports/tools/repin-port.sh enderstorage --bump patch --print-diff showed only the
version line (0.2.4 to 0.2.5) and the [native] horizon line moving; Cargo.toml
version bumped to 0.2.5 to match (ironjetpacks precedent). src/runtime.rs is
byte-identical before, after and inside the package: SHA-256
5957223e88a28a2bba68e4beb88a7b997e1491f8217c22b6b1db76681412498c. No Rust source
changed; the unchanged glue compiled against the 11cd443 SDK.

Package 0.2.5: 54,569 B, SHA-256
65e3491ad9d772464382fe5c4834d291e68e6e8bee6d553f4f3df549cdedf046, 22 entries, no
packed Cargo.lock, built twice byte-identical (rm -f Cargo.lock before each
build). Ladder, all in BUILD_LOCAL=1 scoped build-slot leases (far box has no
copy of this port, per this port AGENTS.md) wrapping bash -c with a cd into
ports/enderstorage, never --target-dir, CARGO_INCREMENTAL=0: unit 50 passed
(sdk-test.log), cargo fmt --check exit 0, clippy --all-targets --offline
-D warnings exit 0, cargo horizon-mod check exit 0 with HORIZON_SDK_BASE scoped
to that command only (check.log, check-json.log), fits --build
11cd4438f756aa5ed1fb90802dfde0cf7a9e38be exit 0 likewise scoped (fits.log,
11cd443 made for), verify-sdk-package.py 1/1, static dialect check exit 0.
Evidence: ports/_shared/evidence/enderstorage/repin-11cd443/.

In-game proof on the launcher-built game native-11cd443-ad499d5d72cf
(launcher-game.sh build enderstorage in a scoped lease, BUILD_LOCAL=1):
default e2e PASS + EXIT:0 (e2e-default.log) — same-frequency chests share 27
slots (A and B both read 5 diamonds), blue frequency isolated, 27-slot menu
opens, dye click sets red band and consumes one dye, re-colour commits to the
old frequency, broken chest drops the blue frequency without spilling, a blue
item places a chest on the emerald store, vanilla barrel never shares, bug 2
tank placement keeps 4000 mB on both red tanks, bug 1 stack of eight empty
buckets drains to 7 empty + 1 full with the white store at 3000 mB, vanilla
cauldron differential takes the water bucket, both store files survive a
relaunch. SELFTEST=1 ends FAIL + EXIT:1 (e2e-selftest.log, expected an empty
container at 4,64,0; got 5 diamonds). Dialect leg PASS + EXIT:0
(e2e-dialect.log: ender_chest crafting_shaped crafts 1 enderstorage:ender_chest,
grid emptied, ender_pearl consumed; loot tables already n/a) and SELFTEST FAIL +
EXIT:1 (e2e-dialect-selftest.log). New unmodded control tools/e2e-control.sh
PASS + EXIT:0 (e2e-control.log: Unknown block type enderstorage:ender_chest and
enderstorage:ender_tank, blocks stay minecraft:air, give reply unknown item,
inventory chests 0) and SELFTEST FAIL + EXIT:1 (e2e-control-selftest.log).
Vision: none — headless/offscreen runs, no screenshot taken, no visual claim.

Tank fill by full bucket, re-derived at 11cd443 (not assumed): still absent.
The default leg asserts the recorded gap behaviour verbatim — a water bucket at
the white tank is consumed (bucket +1, water_bucket -1), all three tanks read
empty 0 mB, and nothing is poured (beside the tank: minecraft:air); filling is
stocked through the block entity compound for the shared-fluid legs. If a
future pin keeps the fluid write, this leg must be rewritten to assert
minecraft:water 1000 mB on both tanks of the channel, then a bucket drained
back.

Gaps staying open verbatim: pouch deferred; personal (owned) frequencies
deferred; no sub-hit (one dye click sets the next band); crafting does not
carry the colours (faithful grid crafting); no custom renderer/lid and no tank
input-output dial or redstone control (tank renders as cauldron template);
frequency not in the menu title; store size fixed at 27 and no config file; a
crash can lose up to one second of store changes (debounced write); tank fill
by a full bucket is blocked by the pin gap above. Nothing was published in this
slice.

Changelog (0.2.5): Re-cut to Horizon 11cd443 (mixins e59da90 unchanged) for
26.3. Same behaviour as 0.2.4 with src/runtime.rs byte-identical; the frequency
chest and tank legs, the bucket stack and tank placement repairs, and the 26.3
dialect recipe and loot shapes are re-proved in game on the launcher-built
11cd443 game, with unmodded, SELFTEST and dialect counterfactuals. Tank fill by
a full bucket remains a recorded pin gap at this pin (the bucket never pours
and the tank stays empty).

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices,rust-review,rust-port

## The pouch (0.2.6, 2026-12-12, pin `11cd443`)

**Gate first (GREEN):** `ports/_shared/evidence/enderstorage/pouch/gate.log`.
Jar semantics cited from `ItemEnderPouch` (javap): item `enderstorage:ender_pouch`,
stacks to 1, use (not sneaking, server) reads the frequency from the stack
(default white/white/white) and opens the shared per-frequency
`EnderItemStorage` container; sneak-use on an ender chest
(`onItemUseFirst`) writes that chest's frequency to the stack; dye bands are
model overlays over the same frequency component this port already registers.
Pin surfaces per part at `11cd443`: `MenusServerHost::open_menu` (rows/title/
items), `hook:menu_clicked` + `hook:menu_closed`, `MenuRef` slot/cursor/
slot_backing, `ItemPart::use_item` and `ItemPart::on_item_use_first` all
present. `Registrar::item_container` is present but not needed: pouch items
are shared by frequency in the store, not held inside the stack. Tank-fill
gap untouched (above).

**TDD red first:** `pouch/red-unit.log` — 41 errors for the missing
`pouch_click`/`PouchMove`/`StackShape`/`gather_amounts`/`outside_throw_amount`
before the runtime rules existed. Adopted after implementation:
`pouch/unit2.log`, **55 passed** (50 before + 5 pouch tests:
pickup half/full, place/merge, quick-move/throw/clone/gather modes,
gather amounts, outside-throw amount).

**Implementation (minimal faithful subset over the same store):**

- `runtime.rs`: `StackShape`, `PouchMove`, `pouch_click` for click modes
  0 (pickup/place/swap), 1 (quick-move), 2 (number-key swap), 3 (creative
  clone), 4 (throw) and 6 (double-click gather); mode 5 (quick-craft drag)
  returns `Nothing` — recorded gap below. Plus `gather_amounts` and
  `outside_throw_amount`.
- `support.rs`: the `Pouch` item Part — `use_item` opens a 3-row server menu
  (`open_menu`, title `Ender Pouch`) over `store.slots(frequency)` and
  records the window's frequency + snapshot; `on_item_use_first` binds the
  pouch to a sneaking-clicked chest's frequency (colours only; the owned-
  frequency path is gap 3). `on_menu_clicked` executes the plan between
  menu slots, player inventory slots and the cursor in transactions
  (take/place/swap/quick-move/gather/throw/clone/number-swap), then
  `commit_pouch_menu` merges the menu delta into the frequency store and
  publishes it into loaded chests, so a pouch deposit reads back in a chest
  at once. `on_menu_closed` forgets the window.
- `lib.rs`: `menu_clicked` / `menu_closed` hooks into the above.
- Content: `ender_pouch` item (bundle template, max stack 1), item model
  and the shaped recipe (pattern `BLB/LPL/BWB`, result 1 pouch).

**Upstream defects fixed:**

- The pouch recipe as carried from the jar used `#c:leathers`,
  `#c:ender_pearls` and `#c:wools`. At 26.3 those tags do not resolve (the
  first launcher run logs `recipes: invalid ingredient (unresolved tag …)`
  for each, so the recipe could never match). The port now uses the vanilla
  equivalents the chest/tank recipes already use: `minecraft:leather`,
  `minecraft:ender_pearl`, `#minecraft:wool`. Pattern and result unchanged;
  a user notices the recipe loads and crafts a default-frequency pouch
  instead of nothing.

**Harness defects measured and fixed (not port bugs):**

- Aim: `ctl use-item` right-clicks the crosshair target. The legs before
  the pouch phases left the crosshair on the blue chest at 12,64,0, so the
  first run's pouch screen showed that chest's 3 emeralds at slot 300
  (`pouch/e2e-pouch-aimfail.log`). The leg now teleports to pitch -90
  (target null, printed) before each pouch use-in-air.
- Sneak: `ctl interact --sneak` presses shift for two ticks, which reads
  `is_secondary_use_active=Some(false)` at `on_item_use_first` in this
  offscreen agent (debug probe `pouch/probe-sneak.log`: the chest menu
  opened, nothing bound). Holding shift with `ctl key shift down` across
  the interact reads `Some(true)`, binds `blue,blue,blue` and opens no menu
  (`pouch/probe-sneak2.log`). The leg uses the persistent press.

**In-game proof (launcher-built game, `tools/e2e.sh` pouch legs):**

- White pouch (default frequency): menu lists the white store's
  `minecraft:diamond x5` at slot 300; deposit 3 gold ingots through the
  menu (click player slot, click empty menu slot 301) reads back in chest A
  (`has(0,64,0) minecraft:gold_ingot x3` and diamonds x5 still).
- Blue pouch (`/enderstorage freq held blue blue blue`): menu lists
  `minecraft:emerald x3` at slot 300 and no diamonds (frequency isolation).
- Sneak-bind: persistent-shift interact on the blue chest writes
  `blue,blue,blue` into the pouch component, opens no chest menu, and the
  bound pouch then lists the 3 emeralds.
- Unmodded control (`tools/e2e-control.sh`): `unknown item
  enderstorage:ender_pouch`, 0 pouches in inventory. Chest/tank/dialect
  legs green in the same runs; tank fill by a full bucket still asserts the
  recorded pin gap verbatim (see Recut section).
- Vision: none — headless/offscreen runs, no screenshot taken, no visual
  claim. Assertions are parsed `ctl screen`/`inventory`/`container` replies
  with the blue-isolation and vanilla-barrel differentials plus inverted
  SELFTEST legs.

| pouch family | result |
|---|---|
| use opens same-frequency store (5 diamonds) | tested (`pouch screen … diamond slot 300`) |
| deposit through pouch menu reads back in chest (3 gold) | tested (`pouch after deposit … gold slot 301`, `has … gold_ingot x3`) |
| blue pouch isolation (3 emeralds, no diamonds) | tested (`blue pouch screen … emerald slot 300`) |
| sneak-use binds pouch to chest frequency | tested (component `blue,blue,blue`, bound pouch lists emeralds) |
| pickup/place/swap/quick-move/throw/clone/gather click modes | unit-tested (`pouch_click` modes 0/1/2/3/4/6); in-game legs exercise pickup+place (deposit) |
| quick-craft drag (mode 5) | `blocked(ctl-quick-craft-drag)` — re-gated 2026-12-16 (see the drag audit-close section below); a ctl drag degenerates to a conserved whole-stack putdown, asserted in game |
| pouch crafting recipe | loads at 26.3 after the tag fix above; crafting a pouch in game is not asserted (custom `create_recipe` frequency-setting stays gap 6) |
| recolour recipe | `not ported` — gap 6, no crafting hook |
| owned-frequency pouch bind (owner/anarchy) | `not ported` — gap 3; bind writes colours only |
| unmodded control refuses pouch id | tested (`e2e-control.log`) |

**Ladder** (evidence in `ports/_shared/evidence/enderstorage/pouch/`;
compile steps forwarded to the remote runner with `BUILD_LOCAL` unset,
except the scoped locals named in the slice report: local `rustfmt` edits
because the remote pull excludes `*.rs`, and the launcher game/e2e legs
because the launcher export and `GAME`/`CTL` env are local to this box):

| Step | Result |
|---|---|
| unit | `cargo test --offline`: **55 passed**, EXIT:0 (`unit2.log`) |
| format | `cargo fmt --check`: EXIT:0 (`fmt2.log`) |
| clippy | `cargo clippy --all-targets --offline -- -D warnings`: EXIT:0 (`clippy2.log`) |
| package | `rm -f Cargo.lock && cargo horizon-mod build` twice: byte-identical (`build5-1.log`, `build5-2.log`) |
| registry check | `cargo horizon-mod check enderstorage.hmod`: 0.2.6 native-1/11cd443…/e59da909…, EXIT:0 (`check.log`) |
| fits | `… fits … --build 11cd443…`: `11cd443 made for`, EXIT:0 (`fits.log`) |
| verify | `verify-sdk-package.py enderstorage`: **1/1**, 55 tests (`verify.log`) |
| dialect (static) | `check_261_dialect.py enderstorage.hmod`: EXIT:0, pouch recipe included (`dialect-static.log`) |
| in game | default `PASS` + `EXIT:0` (`e2e-default.log`); `SELFTEST=1` `FAIL` + `EXIT:1` (`e2e-selftest.log`); control `PASS`/`FAIL` pair (`e2e-control.log`, `e2e-control-selftest.log`); dialect `PASS`/`FAIL` pair (`e2e-dialect.log`, `e2e-dialect-selftest.log`) |

Package 0.2.6: **64,238 B**, SHA-256
`24b34ab292deef78e5308af7c238760a54404b9c026fe893c055edb58a6b1745`, 25 entries,
no packed `Cargo.lock`. Manifest description and README updated so they no
longer say the pouch is unported.

Gap 2 is closed except: quick-craft drag in the pouch menu (mode 5, above),
and the pouch-side parts of gaps 3 (owned frequencies) and 6 (custom
create/recolour recipes). All other gaps from the Recut section stay open
verbatim. Nothing was published in this slice.

Changelog (0.2.6): The ender pouch is ported. Using it in hand opens a
server-built 27-slot menu over the same per-frequency store as the ender
chest (default white/white/white, or the frequency in its pouch component):
pick up, place, swap, shift-click, number-key swap, throw, creative clone
and double-click gather all move items between the menu, your inventory
and the cursor, and a deposit made through the pouch reads back in a chest
of the same frequency at once. Sneak-using the pouch on an ender chest
binds the pouch to that chest's frequency. The pouch recipe's NeoForge
`c:` tags are replaced with the vanilla leather/ender pearl/wool items so
the recipe loads at 26.3. Quick-craft drags in the pouch menu, owned
frequencies and grid crafting that carries colours are still not ported.
Built against SDK `11cd443` / mixins `e59da909` for 26.3.

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

## Owned (personal) frequencies (0.2.7, 2026-12-13, pin `11cd443`)

**Gate first (GREEN with per-part deviations/blocked):**
`ports/_shared/evidence/enderstorage/ownedfrequencies/gate.log`. Jar
semantics (javap on the 2.13.0 jar): `Frequency` is a record
(left, middle, right, owner UUID, ownerName) whose equality includes the
owner, so an owned frequency and the public frequency on the same colours
are different store keys; `withOwner(player)` sets uuid+name,
`withoutOwner()` clears both, colour changes preserve the owner. Assign is
the selection-button sub-hit (subHit 4) with the configured personal item
(default `minecraft:diamond`) held on an unowned block (consumes one,
creative keeps it); detach is the same button sneaking on an owned block
(returns the personal item, no held-item or identity check). A pouch
sneak-bound to a chest copies the chest's whole frequency (the
anarchy-mode strip for another player's frequency is config-gated, default
off); placement and drops carry the frequency as-is at the default.
Pin surfaces per part: `right_click_block` + `BlockClick.player` (the
acting uuid), `PlayerRef::is_secondary_use_active` (measured true under a
persistent shift press), the frequency component and both BTreeMap stores
as keys, `queue_frequency` + the tick switch, `give_stack`. Blocked parts:
`blocked(selection-subhit-region)` (upstream's SubHit 4 comes from
CodeChickenLib's raytracer, absent from jar and pin; the whole-block
diamond click stands in, as the dye next-band cycle stands in for pads 1-3)
and `blocked(no-config-surface)` for the anarchy-mode parts (the port
carries no config file, gap 9; the upstream default false is baked).
Deviation: `ownerName` is not stored (the pin's `PlayerRef::name` exists,
but `Frequency` is the Copy store key; the uuid is the identity upstream
keys on too, and `has_owner` here is uuid-presence).

**TDD red first:** `ownedfrequencies/red-unit.log` — 16 missing-symbol
errors for `with_owner`/`without_owner`/`has_owner`/`personal_action`/the
owner field. Green: `ownedfrequencies/unit2.log`, **59 passed** (55 before
+ 4: owner text round-trip and label, the assign/detach matrix, owned vs
public item-store and tank-store distinction with file round-trips).

**Implementation:**

- `runtime.rs`: `Frequency.owner: Option<u128>` in the record equality and
  both store keys; text form unchanged for public frequencies
  (`left,middle,right`), owned appends `@<uuid as 32 hex>` (store files,
  tank file, block-entity compound and the item component all carry it
  through the one codec); `with_owner`/`without_owner`/`has_owner`/
  `with_colours`; `personal_action` (sneak+personal on owned detaches,
  personal on unowned assigns sneak or not — upstream's fallthrough —
  anything else is not the button).
- `support.rs`: `personal_click` in `right_click_block` for chest and tank
  — diamond in hand only (so a sneaking pouch bind can never detach),
  queues the switch for the next tick, consumes one diamond on assign
  (creative keeps it), gives one back on detach, action-bar readout. The
  dye click already preserves the owner through `Frequency::with`; the
  `freq held` and `freq <pos>` commands now recolour through
  `with_colours`, so they keep the owner too. `/enderstorage info` prints
  the owner uuid for a personal frequency. Pouch bind/open, placement and
  drops carry the owned frequency through the existing component paths.
- `tools/e2e.sh`: owned legs before the relaunch section (below).
  Manifest description and README updated (they said owned frequencies
  were not ported); version bumped to 0.2.7.

**In-game proof (launcher-built game `native-11cd443-93aa04e2563b`,
`ownedfrequencies/e2e-default.log`, PASS + EXIT:0; owner uuid below is
this run's player):**

- Assign: survival diamond click on a fresh white chest consumed one
  diamond (`diamonds around the assign click: 4 -> 3`, inventory_change
  `minecraft:diamond:-1`); `info(24,64,0)` read `Ender Chest: white /
  white / white (owner 92e6929a00c0362a9283a73e1513fe86)`. The owned store
  started empty (`has(24,64,0) minecraft:diamond x0`) while the public
  white chest A still held its 5 diamonds; 7 iron ingots deposited in the
  owned chest read back there and nowhere public (`has(0,64,0)
  minecraft:iron_ingot x0`).
- Pouch: sneak-bind to the owned chest wrote component
  `white,white,white@92e6929a00c0362a9283a73e1513fe86` (parsed from
  `ctl inventory`), opened no menu and left the chest owned; the bound
  pouch screen listed `iron_ingot x7 slot 300` and no diamonds. A fresh
  public pouch on the same colours listed the public store
  (`diamond x5 slot 300`, `gold_ingot x3 slot 301`) and no iron.
- Tank: diamond assign on a white tank (one diamond consumed, info names
  the same owner), stocked 4000 mB through its compound; a second owned
  tank read `minecraft:water 4000 mB, 4000 mB in the store` with the same
  owner, while the public white tank read no owner and its own
  `3000 mB in the store`. `tanks.dat` carries the owned line
  `t white,white,white@92e6929a00c0362a9283a73e1513fe86 minecraft:water 4000`.
- Detach: sneaking diamond click returned the diamond (inventory
  `minecraft:diamond:1`, count 1 -> 2); info read colours-only with no
  owner; the chest listed the public store again (`diamond x5`, iron 0);
  a pouch sneak-bound after the detach carried exactly
  `white,white,white` (no `@`) and listed the public store's diamonds and
  gold, no iron.
- Same run: every chest, tank, pouch, bug-1/bug-2 and cauldron leg stays
  green; the tank-fill pin gap still asserts verbatim.
- SELFTEST (`ownedfrequencies/e2e-selftest.log`, FAIL + EXIT:1):
  `FAIL: expected an empty container at 4,64,0; got [{"count":5,"item":"minecraft:diamond"}]`.
- Unmodded control (`ownedfrequencies/e2e-control.log`, PASS + EXIT:0):
  `Unknown block type 'enderstorage:ender_chest'` / `ender_tank`,
  `give reply: {"error":"unknown item enderstorage:ender_pouch"}`,
  pouches=0; its SELFTEST ends FAIL + EXIT:1
  (`e2e-control-selftest.log`).
- Dialect (`ownedfrequencies/e2e-dialect.log`, PASS + EXIT:0; SELFTEST
  FAIL + EXIT:1 in `e2e-dialect-selftest.log`): static 26.3 ok including
  the pouch recipe, and the ender_chest recipe crafts in game.
- Vision: none — headless/offscreen runs, no screenshot taken, no visual
  claim. Assertions are parsed `ctl screen`/`inventory`/`container`/`info`
  replies with the public-pouch and public-tank differentials.

| owned-frequency family | result |
|---|---|
| diamond click assigns owner (component/info carry uuid, one consumed) | tested (info owner hex, `4 -> 3`) |
| owned chest store diverges from public on same colours | tested (iron x7 owned only, diamonds x5 public only) |
| owned-bound pouch lists owned store; public pouch same colours does not | tested (component `@uuid` parsed; screens exact) |
| owned tank pair shares owned fluid; public tank does not | tested (4000 mB both owned, public 3000, no owner) |
| sneak-detach to colours-only (diamond returned, pouch rebind colours-only) | tested (count 1 -> 2, component `white,white,white` exact) |
| place a block from an owned item / break drop carries owner | tested (owned round-trip leg below: drop component carries the owner, placed chest restores owner + owned store) |
| ownerName tooltip line | `not ported` — uuid only (deviation above) |
| anarchy mode (pouch strip, break strip + diamond drop) | `blocked(no-config-surface)` — default false baked, gap 9 |
| exact selection-button sub-hit; empty-hand sneak detach | `blocked(selection-subhit-region)` — whole-block diamond gesture instead |
| unmodded control refuses the ids | tested (`tools/e2e-control.sh`, see slice report) |

**Ladder** (evidence in `ports/_shared/evidence/enderstorage/ownedfrequencies/`;
compile steps forwarded with `BUILD_LOCAL` unset, except fmt: the forwarded
`cargo fmt --check` failed EXIT:1 on style (`fmt.log`), so the fix landed by
scoped-local `cargo fmt` — remote pull excludes `*.rs` — and the forwarded
check is green after (`fmt2.log`); launcher build and e2e legs scoped-local
after logged forwarded failures: launcher script not found on the far box
EXIT:127 (`launcher-forwarded.log`), e2e missing far-box `horizon-ctl`
EXIT:1 (`e2e-forwarded.log`)):

| Step | Result |
|---|---|
| unit | `cargo test --offline`: **59 passed**, EXIT:0 (`unit2.log`) |
| format | `cargo fmt --check`: EXIT:0 forwarded (`fmt2.log`) |
| clippy | `cargo clippy --all-targets --offline -- -D warnings`: EXIT:0 (`clippy.log`) |
| package | `rm -f Cargo.lock && cargo horizon-mod build` twice: byte-identical (`build1.log`, `build2.log`, CMP_IDENTICAL) |
| registry check | `cargo horizon-mod check enderstorage.hmod`: 0.2.7 native-1/11cd443…/e59da909…, EXIT:0 (`check.log`) |
| fits | `… fits … --build 11cd443…`: `11cd443 made for`, EXIT:0 (`fits.log`) |
| verify | `verify-sdk-package.py enderstorage`: **1/1**, 59 tests (`verify.log`) |
| dialect (static) | `check_261_dialect.py enderstorage.hmod`: EXIT:0 (`dialect-static.log`) |
| in game | default PASS + EXIT:0 (`e2e-default.log`); SELFTEST FAIL + EXIT:1; control PASS/FAIL pair; dialect PASS/FAIL pair (all in `ownedfrequencies/`) |

Package 0.2.7: **67,057 B**, SHA-256
`b03189b4ef78da384b06d962902e742c5b3d6e9488bdd741a2699ace2c59f74e`, 25 entries,
no packed `Cargo.lock`.

Gap 3 is closed except: the anarchy-mode parts
(`blocked(no-config-surface)`), the ownerName tooltip/storage deviation,
and the exact selection-button region (`blocked(selection-subhit-region)`;
empty-hand sneak detach rides on it). All other gaps stay open: no
sub-hit dye pads (gap 4), faithful grid crafting (gap 6), tank fill by a
full bucket (pin gap), custom renderer/lid, config file and store size
(gap 9), pouch quick-craft drag. Nothing was published in this slice.

Changelog (0.2.7): Personal (owned) frequencies are ported. Clicking a
diamond on an ender chest or tank makes its frequency personal to that
player (the diamond is consumed, creative keeps it): the frequency
component, block entity, info readout and both store files carry the owner
uuid, and the owned store is separate from the public store on the same
colours for chests, tanks and pouches alike. Sneak-clicking with a diamond
detaches it again, returning the diamond and the public store. Recolouring
(a dye click or /enderstorage freq) keeps the owner. Built against SDK
11cd443 / mixins e59da909 for 26.3.

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

## Next slice

The three dye pads (notes gap 4): gate first on whether the pin's
`BlockHit.point` (present at 11cd443) can address upstream's three wool-pad
sub-hits faithfully — upstream's SubHit 1..3 regions come from
CodeChickenLib's raytracer, which is in neither the jar nor the pin, so
expect `blocked(dye-pad-subhit-region)` unless the pad geometry can be
recovered from the block model itself. If blocked, the next gateable
family is the config file (gap 9) carrying `anarchyMode`, which unblocks
the anarchy parts of owned frequencies. Proof assertion for pads: aim at
one pad of a chest, click a dye, assert only that band changed (parsed
info) and exactly one dye was consumed, next-band cycle as the
counterfactual.

## Dye pads gate + config file (0.2.8, 2026-12-13, pin `11cd443`)

**Gate first (logged before any edit):**
`ports/_shared/evidence/enderstorage/dyepads/gate.log`.

- **Dye pads: `blocked(dye-pad-subhit-region)`.** The pad geometry *is*
  recoverable from the jar (`SELECTION_BUTTON` cuboid plus the chest/tank
  `buttonT` transforms in `BlockEnderChest`/`BlockEnderTank`, indices 1-3),
  and `BlockHit.point` *is* present at the pin (`BlockClick.hit`). But
  upstream's subHit is not a point classification: `BlockEnderStorage.
  useItemOn` re-raytraces from the player (`RayTracer.retrace`) and takes
  the first hit of CCL's IndexedVoxelShape set (chest 0, pads 1-3 only
  with the lid closed, latch 4). The pin has no retrace/subHit/indexed
  first-hit, and its point lands on this port's template shape (barrel for
  the chest, cauldron for the tank), not upstream's indexed set (pad boxes
  at y[0.875,0.9375], z[0.375,0.625] interior). Reproducing the first-hit
  result means reimplementing CCL's raytracer from a library in neither
  the jar nor the pin. The documented substitute stands: one dye click
  sets the next band (left, middle, right), consumes one dye. Upstream's
  pad-branch same-colour FAIL/no-shrink rule is recorded in the gate and
  not carried by the cycle gesture.
- **Config file: GREEN for `anarchyMode`.** The pin's registered-config
  surface (`register_configs` with `ConfigKind::Common`, `config_loading`/
  `config_reloading` handing back `ConfigFile{text}`, the bhc/bwncr
  precedent shape) carries `config/enderstorage.cfg` — upstream's
  `./config/EnderStorage.cfg` path — with the game writing the default
  `anarchyMode=false` when missing. Both anarchy parts from the jar are
  implemented (below). Deviations: the file syntax is the port's
  `key=value` text (the parser also accepts the CCL-ish `B:` spelling),
  not upstream's category format; the other upstream keys are not carried
  (gap 9 remainder: `personalItem` stays the baked diamond default,
  `item_storage_size` stays fixed 27, creator visuals/sounds have no
  port features to switch).

**TDD red first:** `dyepads/red-unit.log` — 15 missing-symbol errors for
`anarchy_mode`/`pouch_bind_frequency`/`broken_drop_frequency`, EXIT:101.
Green: `dyepads/unit2.log`, **62 passed** (59 before + 3: config parsing
and default, the pouch-bind strip matrix, the break-drop strip/drop
matrix).

**Implementation:**

- `runtime.rs`: `anarchy_mode(text)` (last value wins, unknown/missing
  leaves the public default), `pouch_bind_frequency` (anarchy strips an
  absent/other owner, own owner kept), `broken_drop_frequency` (anarchy:
  colours-only item plus a personal-item drop iff owned).
- `support.rs`: `register_config` pushes the Common config
  (`enderstorage.cfg`, default text), `config_loaded` keeps the parsed
  switch in `Core.anarchy` (default false until the game hands the file
  back); the pouch Part's `on_item_use_first` binds through
  `pouch_bind_frequency`; `loot_drops` writes the stripped frequency and
  pushes one diamond when `broken_drop_frequency` says so.
- `lib.rs`: `register_configs`/`config_loading`/`config_reloading` hooks.
- Manifest version 0.2.8 (`horizon-mod.toml` and `Cargo.toml`); description
  gains the anarchy sentence. No publishing in this slice.

**In-game proof (launcher-built game `native-11cd443-52505c758495`,
`dyepads/e2e-default.log`, PASS + EXIT:0):**

- The game wrote the registered config at
  `…/enderstorage-home.XXXXXX/config/enderstorage.cfg` defaulting
  `anarchyMode=false` (parsed grep in the leg).
- At that default, a pouch sneak-bound to a chest owned by another uuid
  (stocked through its block-entity compound) kept the owner exactly:
  `pouch components before the flip: {"enderstorage:frequency":"white,white,white@00000000000000000000000000000001"}`.
- After `sed` flipped the file to `anarchyMode=true` on disk (the game
  reloads it; the leg waits 100 ticks), the same bind carried exactly
  `{"enderstorage:frequency":"white,white,white"}` — no `@` — while the
  chest's info still read `(owner 00000000000000000000000000000001)`.
- Breaking that owned chest in survival: the break reply names
  `"drops":{"enderstorage:ender_chest":1,"minecraft:diamond":1}`; the
  ground reads are `chest plain ground=1 inv=0, chest owned ground=0
  inv=0, diamonds ground=1 inv=0` — colours-only item, no owned item,
  one diamond beside it.
- Same run: every chest, tank, pouch, owned-frequency, bug-1/bug-2 and
  cauldron leg stays green; the tank-fill pin gap still asserts verbatim.
- SELFTEST (`dyepads/e2e-selftest.log`, FAIL + EXIT:1):
  `FAIL: expected an empty container at 4,64,0; got [{"count":5,"item":"minecraft:diamond"}]`
  (the anarchy legs carry their own before-flip differential above).
- Unmodded control (`dyepads/e2e-control.log`, PASS + EXIT:0; SELFTEST
  FAIL + EXIT:1): `Unknown block type 'enderstorage:ender_chest'` etc.,
  0 chests/pouches. Dialect (`dyepads/e2e-dialect.log`, PASS + EXIT:0;
  SELFTEST FAIL + EXIT:1).
- Vision: none — headless/offscreen runs, no screenshot taken, no visual
  claim. Assertions are parsed `ctl inventory`/`entities`/`info`/break
  replies and the on-disk config text.

**Harness defect measured and fixed (not a port bug):** the first default
run (`dyepads/e2e-default-floorfail.log`, FAIL + EXIT:1) proved the break
drops in its reply (`on_ground` chest at x=30.3) but read no item entity:
the arena floor ended at x=24 and the chest stands at x=28, so the drop
fell into the End void. The floor/air fills now reach x=34 and the break
reply's drops map is asserted directly; the re-run above is green.

| dye-pad / config family | result |
|---|---|
| aim at one wool pad, only that band changes | `blocked(dye-pad-subhit-region)` — gate above; next-band cycle stands in |
| same-colour pad click refused without consuming | `not ported` — pad-branch semantics, not carried by the cycle |
| game writes `config/enderstorage.cfg` defaulting `anarchyMode=false` | tested (file found under the scratch instance, parsed grep) |
| pouch bind keeps another owner's frequency at the default | tested (component exact `white,white,white@…01`) |
| flip file to `anarchyMode=true` on disk; bind strips to colours-only, chest keeps owner | tested |
| break an owned chest in anarchy: colours-only item + one diamond, no owned item | tested |
| `personalItem` / `item_storage_size` config keys | `not ported` — gap 9 remainder (baked diamond, fixed 27) |
| pick-block (`getCloneItemStack`) anarchy strip | `not ported` — the port has no clone-item hook; break/pouch parts only |

**Ladder** (evidence in `ports/_shared/evidence/enderstorage/dyepads/`;
compile steps forwarded with `BUILD_LOCAL` unset, except fmt: forwarded
`cargo fmt --check` failed EXIT:1 on style twice (`fmt.log`, `fmt3.log`),
so the fixes landed by scoped-local `cargo fmt` under BUILD_LOCAL=1
(`fmt-local.log`, `fmt-local2.log` — remote pull excludes `*.rs`, 0.2.7
precedent) and the forwarded checks are green after (`fmt2.log`,
`fmt4.log`); launcher build and e2e legs scoped-local after logged
forwarded failures of those exact steps: launcher EXIT:127
(`launcher-forwarded.log`), e2e EXIT:127 on the far box
(`e2e-forwarded.log`)):

| Step | Result |
|---|---|
| unit | `cargo test --offline`: **62 passed**, EXIT:0 (`unit2.log`) |
| format | `cargo fmt --check`: EXIT:0 forwarded (`fmt4.log`) |
| clippy | `cargo clippy --all-targets --offline -- -D warnings`: EXIT:0 (`clippy2.log`; first run EXIT:101 on two unused imports, fixed) |
| package | `rm -f Cargo.lock && cargo horizon-mod build` twice: byte-identical (`build1.log`, `build2.log`) |
| registry check | `cargo horizon-mod check enderstorage.hmod`: 0.2.8 native-1/11cd443…/e59da909…, EXIT:0 (`check.log`) |
| fits | `… fits … --build 11cd443…`: `11cd443 made for`, EXIT:0 (`fits.log`) |
| verify | `verify-sdk-package.py enderstorage`: **1/1**, 62 tests (`verify.log`) |
| dialect (static) | `check_261_dialect.py enderstorage.hmod`: EXIT:0 (`dialect-static.log`) |
| in game | default PASS + EXIT:0 (`e2e-default.log`); SELFTEST FAIL + EXIT:1; control PASS/FAIL pair; dialect PASS/FAIL pair |

Package 0.2.8: **70,129 B**, SHA-256
`4b82a8f038b3608a0057814153a81bd85724de2a9aec2839595634bd32564d7d`, 25
entries, no packed `Cargo.lock`.

Gap 4 stays `blocked(dye-pad-subhit-region)`; gap 9 is closed for
`anarchyMode` only (the `personalItem` and `item_storage_size` keys stay
open, baked diamond and fixed 27). All other gaps stay open verbatim
(faithful grid crafting, tank fill by a full bucket pin gap, custom
renderer/lid, pouch quick-craft drag).

Changelog (0.2.8): The config file is carried for anarchy mode. The game
writes `config/enderstorage.cfg` with `anarchyMode=false` by default; with
`anarchyMode=true` a pouch bound to another player's chest takes the
public frequency instead of the owned one, and a broken owned chest or
tank drops its item colours-only plus one diamond. The three dye pads
stay blocked on the pin having no CodeChickenLib-style sub-hit retrace
(the next-band dye cycle is unchanged). Built against SDK `11cd443` /
mixins `e59da909` for 26.3.

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices,rust-review,rust-port

## Next slice

The config remainder of gap 9: the `personalItem` key. Gate first on the
registered-config surface just landed (it carries the file; the key is
parse-only) — upstream `EnderStorageConfig.getPersonalItem` (default
`minecraft:diamond`, invalid id resets to diamond) drives assign/detach
identity and the anarchy break drop. Proof assertion, in game: flip
`personalItem=minecraft:emerald` in `config/enderstorage.cfg` (the game
reloads it), assert a diamond click on a fresh chest assigns nothing and
consumes nothing (parsed info colours-only, diamond count unchanged),
then an emerald click assigns (info names the owner, exactly one emerald
consumed) — and the dye pads are re-gated at the next pin before other
work, as a `blocked(...)` slice is re-checked at every pin.

## Config personalItem (0.2.9, 2026-12-13, pin `11cd443`)

**Gate first (GREEN, no blocked(symbol)):**
`ports/_shared/evidence/enderstorage/personalitem/gate.log`. Jar
semantics (javap): `EnderStorageConfig.load()` reads
`./config/EnderStorage.cfg` key `personalItem` (default
`minecraft:diamond`); `getPersonalItem()` resolves it against the item
registry, caches the stack, and resets an unresolvable id (AIR) to the
diamond. Readers: assign identity and the detach return
(`BlockEnderStorage.useItemOn`) and the anarchy break drop
(`getDrops`). Pin surface: the registered Common config landed in 0.2.8
(`register_configs` / `config_loading` / `config_reloading`) already
carries the file and re-parses it on a disk flip, so this slice extends
that same config — no new surface. Deviations: upstream resolves once
and caches (and rewrites the file on reset); the port re-parses on
reload (the 0.2.8 reload shape the brief's flip-on-disk proof uses) and
falls back to the diamond without rewriting the file or logging (the
SDK exports no logger). `item_storage_size` stays open (gap 9
remainder).

**TDD red first:** `personalitem/red-unit.log` — 7 missing-symbol errors
for `personal_item`, EXIT:101, forwarded with `BUILD_LOCAL` unset.
Green: `personalitem/unit.log`, **63 passed** (62 before + 1:
`personal_item_parses_key_and_defaults_to_the_diamond` — default,
spaces, `S:` spelling, last-wins, and the malformed/air resets).

**Implementation:**

- `runtime.rs`: `DEFAULT_PERSONAL_ITEM` and `personal_item(text)`
  (last value wins like `anarchy_mode`; a malformed id or
  `minecraft:air` resets to the diamond, upstream's AIR reset at the
  shape level).
- `support.rs`: `Core.personal` kept by `config_loaded` beside
  `anarchy`; `personal_item_id(host)` resolves it against the game
  (unresolvable falls back to the diamond); `personal_click` compares
  the held stack against it, `give_personal_item` returns it, and the
  anarchy `loot_drops` push drops it. `DEFAULT_CONFIG` gains
  `personalItem=minecraft:diamond`.
- Manifest/Cargo version 0.2.9; description and README now say the
  configured personal item instead of a baked diamond. No publishing
  in this slice.

**In-game proof (launcher-built game `native-11cd443-a71a53d24a09`,
`personalitem/e2e-default.log`, PASS + EXIT:0):**

- The game wrote the registered config defaulting
  `personalItem=minecraft:diamond` (parsed grep in the leg; the owned
  legs earlier in the same run assign/detach with diamonds on it).
- After `sed` flipped the file to `personalItem=minecraft:emerald` on
  disk (the game reloads it; the leg waits 100 ticks), a survival
  diamond click on a fresh chest at 32,64,0 consumed nothing:
  `diamonds around the non-personal click: 4 -> 4`, and its info read
  colours-only with the public store: `Ender Chest: white / white /
  white (2 slots used, 2 in the store)` — no owner.
- An emerald click on the same chest consumed exactly one:
  `emeralds around the personal click: 3 -> 2`; its info read
  `Ender Chest: white / white / white (owner
  bd0c967a679031449aadfcab0f758c25)` (this run's player).
- Same run: every chest, tank, pouch, owned-frequency, anarchyMode
  (default bind keeps another owner; flipped bind strips; break drops
  colours-only plus one diamond at the still-diamond personal item),
  bug-1/bug-2 and cauldron leg stays green; the tank-fill pin gap
  still asserts verbatim; the x=34 floor harness fix is preserved.
- SELFTEST (`personalitem/e2e-selftest.log`, FAIL + EXIT:1):
  `FAIL: expected an empty container at 4,64,0; got [{"count":5,"item":"minecraft:diamond"}]`.
- Unmodded control (`personalitem/e2e-control.log`, PASS + EXIT:0):
  `Unknown block type 'enderstorage:ender_chest'` / `ender_tank`,
  `unknown item enderstorage:ender_pouch`, 0 chests/pouches; its
  SELFTEST ends FAIL + EXIT:1 (`e2e-control-selftest.log`).
- Dialect (`personalitem/e2e-dialect.log`, PASS + EXIT:0; SELFTEST
  FAIL + EXIT:1 in `e2e-dialect-selftest.log`): static 26.3 ok
  including the pouch recipe, and the ender_chest recipe crafts in
  game.
- Vision: none — headless/offscreen runs, no screenshot taken, no
  visual claim. Assertions are parsed `ctl inventory`/`info` replies
  and the on-disk config text.

| personalItem family | result |
|---|---|
| game writes `personalItem=minecraft:diamond` by default | tested (parsed grep; owned legs run on it) |
| flip to emerald on disk; diamond click assigns/consumes nothing | tested (`4 -> 4`, info colours-only, no owner) |
| emerald click assigns, exactly one emerald consumed | tested (`3 -> 2`, info `(owner <uuid>)`) |
| detach returns the configured item | tested (emerald detach leg below: exactly one emerald returned, info colours-only, public store again) |
| anarchy break drop follows the configured item | tested (anarchy-configured break leg below: colours-only item + exactly one emerald, no diamond) |
| invalid/unresolvable id resets to diamond | unit-tested (shape/air); in-game unregistered-id leg not run |
| `item_storage_size` config key | `not ported` — gap 9 remainder (fixed 27) |

**Ladder** (evidence in `ports/_shared/evidence/enderstorage/personalitem/`;
compile steps forwarded with `BUILD_LOCAL` unset, except fmt: forwarded
`cargo fmt --check` failed EXIT:1 on style (`fmt.log`), so the fix
landed by scoped-local `cargo fmt` under BUILD_LOCAL=1 (`fmt-local.log`
— remote pull excludes `*.rs`, 0.2.8 precedent) and the forwarded check
is green after (`fmt2.log`); launcher build scoped-local after the
logged forwarded EXIT:127 of that exact step (`launcher-forwarded.log`,
local game `native-11cd443-a71a53d24a09`); e2e legs scoped-local after
the logged forwarded EXIT:127 of the e2e step (`e2e-forwarded.log`)):

| Step | Result |
|---|---|
| unit | `cargo test --offline`: **63 passed**, EXIT:0 (`unit.log`) |
| format | `cargo fmt --check`: EXIT:0 forwarded (`fmt2.log`) |
| clippy | `cargo clippy --all-targets --offline -- -D warnings`: EXIT:0 (`clippy.log`) |
| package | `rm -f Cargo.lock && cargo horizon-mod build` twice: byte-identical (`build1.log`, `build2.log`, `build1.sha256`/`build2.sha256`) |
| registry check | `cargo horizon-mod check enderstorage.hmod`: 0.2.9 native-1/11cd443…/e59da909…, EXIT:0 (`check.log`) |
| fits | `… fits … --build 11cd443…`: `11cd443 made for`, EXIT:0 (`fits.log`) |
| verify | `verify-sdk-package.py enderstorage`: **1/1**, 63 tests (`verify.log`) |
| dialect (static) | `check_261_dialect.py enderstorage.hmod`: EXIT:0 (`dialect-static.log`) |
| in game | default PASS + EXIT:0 (`e2e-default.log`); SELFTEST FAIL + EXIT:1; control PASS/FAIL pair (`e2e-control.log`, `e2e-control-selftest.log`); dialect PASS/FAIL pair (`e2e-dialect.log`, `e2e-dialect-selftest.log`) |

Package 0.2.9: **71,529 B**, SHA-256
`2b9f9348e3fb173a477d3fff33f8b885d6bc281640ec63f8a11a472b9d1740dc`, 25
entries, no packed `Cargo.lock`.

Gap 9 is closed for `anarchyMode` and `personalItem`; the
`item_storage_size` key stays open (fixed 27). Gap 4 stays
`blocked(dye-pad-subhit-region)` at this pin (re-gated at the next
pin). All other gaps stay open verbatim (faithful grid crafting, tank
fill by a full bucket pin gap, custom renderer/lid, pouch quick-craft
drag).

Changelog (0.2.9): The personal item is configurable. The registered
config now carries `personalItem=minecraft:diamond` by default; with
`personalItem=minecraft:emerald` in `config/enderstorage.cfg`, a
diamond click on a chest or tank no longer assigns or consumes
anything and an emerald click makes the frequency personal instead
(one emerald consumed, returned on a sneaking detach, and dropped by
an anarchy break). An invalid or unresolvable id resets to the
diamond. Built against SDK `11cd443` / mixins `e59da909` for 26.3.

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices,rust-review,rust-port

## Next slice

The config remainder of gap 9: `item_storage_size`. Gate first on the
pin's container/menu surfaces for a 9/27/54-slot chest (the store and
`Registrar::block_container` fix 27 today, menu `minecraft:generic_9x3`)
and the pouch menu sizing that follows the store. Proof assertion, in
game: flip `item_storage_size=2` in `config/enderstorage.cfg` (the game
reloads it), place a fresh chest, and assert its container reads 54
slots (`ctl container` slot count parsed) with the store round-tripping
an item in slot 53, while `item_storage_size=0` reads a 9-slot chest —
and the dye pads are re-gated at the next pin before other work, as a
`blocked(...)` slice is re-checked at every pin.

## item_storage_size (0.2.10, 2026-12-13, pin `11cd443`)

**Gate first (logged before any edit):**
`ports/_shared/evidence/enderstorage/itemstoragesize/gate.log`.

- **Upstream semantics (jar javap):** `EnderStorageConfig.load()` reads
  `item_storage_size` (int, comment "0 = 3x3, 1 = 3x9, 2 = 6x9, default = 1",
  `setDefaultInt(1)`) once at load into the static `storageSize`;
  `EnderItemStorage.sizes = {9, 27, 54}` sizes every frequency inventory and
  the chest/pouch container switches on the same mode. The persisted size
  byte aligns on load/save (`alignSize`: grow pads, shrink compacts the
  non-empty stacks forward). Out-of-range values index the sizes array
  directly upstream (a crash); the port clamps them to the default 27
  instead (recorded deviation).
- **Pin surfaces:** `ModContainer { slots, faces, inputs, outputs, menu }`
  declared once at `register`, vanilla menus `generic_9x1/9x3/9x6`, and the
  server `open_menu(rows)` for the pouch — all present. The declaration is
  the one place the size must be known, and `config_loading` runs after
  `register`, so `declare` reads this mod's own config file from disk at
  registration (`<instance>/config/enderstorage.cfg` via the captured
  instance directory, falling back to the working directory and then the
  default). **Live part: `blocked(no-container-redeclaration-surface)`** —
  no pin surface redeclares a container mid-process, matching upstream's
  read-once; a mid-run edit applies at the next launch, which is how the
  in-game proof runs. Gap 9 is now closed for all three carried keys.

**TDD red first:** `itemstoragesize/red-unit.log` — 16 missing-symbol errors
for `storage_size`/`menu_rows`/`Store::with_slots`/`set_slots`/`slot_count`,
EXIT:101, forwarded with `BUILD_LOCAL` unset. Green:
`itemstoragesize/unit2.log`, **67 passed** (63 before + 4: the size parse
and clamp matrix with menu rows, a 54-slot store round-tripping slot 53
through sync and the file codec, shrink-compacts/grow-pads alignment, and
the per-size container declaration).

**Implementation:**

- `runtime.rs`: `storage_size(text)` (0/1/2 -> 9/27/54, `I:` spelling and
  last-wins like the other keys, anything else -> 27), `menu_rows`,
  `MAX_SLOTS`; `Store` carries its declared `slots` (`with_slots`,
  `slot_count`, `set_slots` align-to-size), `sync`/`commit` merge over the
  store's count, and decode keeps indices up to 54 so the load-time align
  (not the decoder) decides what a smaller declared size keeps.
- `support.rs`: `declare(r, context)` reads the config file at registration
  and keeps the declared size in `DECLARED_SLOTS`; the container declaration
  and every fixed-27 site (mirrors, break-emptying, pouch menu rows and
  click bounds, quick-move ranges) follow it; `ensure_world` aligns the
  loaded store to it. `config_loaded` deliberately does not apply the size
  key — the declaration is fixed for the process; `anarchyMode` and
  `personalItem` still reload live. `DEFAULT_CONFIG` gains
  `item_storage_size=1`.
- Manifest/Cargo version 0.2.10; description and README now say the declared
  size instead of a fixed 27. No publishing in this slice.

**In-game proof (launcher-built game `native-11cd443-ceb89f97be02`,
`itemstoragesize/e2e-default.log`, PASS + EXIT:0):**

- Default control: the registered config defaults `item_storage_size=1`
  (parsed grep in the leg) and the long-lived chest A parses exactly 27
  container slots (`container(0,64,0) slots: 27`).
- Flipped to `item_storage_size=2` on disk and relaunched: a fresh lime
  chest parses exactly 54 slots before and after a deposit
  (`container(34,64,0) slots: 54`; `has(34,64,0) minecraft:copper_ingot x4:
  ok`), and its menu shows 54 container slots with the copper at slot 300.
- Flipped to `item_storage_size=0` and relaunched: a fresh black chest
  parses exactly 9 slots (`container(33,64,0) slots: 9`; `has(33,64,0)
  minecraft:lapis_lazuli x2: ok`) with a 9-slot menu.
- Same run: every chest, tank, pouch, owned-frequency, anarchyMode and
  personalItem leg stays green (diamonds `4 -> 3` on assign, `4 -> 4` on the
  non-personal click, emeralds `3 -> 2`), the tank-fill pin gap still
  asserts verbatim, and the x=34 floor harness is preserved (the 54 chest
  stands on the last floor column).
- SELFTEST (`itemstoragesize/e2e-selftest.log`, FAIL + EXIT:1):
  `FAIL: expected an empty container at 4,64,0; got [{"count":5,"item":"minecraft:diamond"}]`
  (the size legs carry their own exact parsed counts above).
- Unmodded control (`itemstoragesize/e2e-control.log`, PASS + EXIT:0;
  SELFTEST FAIL + EXIT:1): the unmodded game refuses the chest, tank and
  pouch ids. Dialect (`itemstoragesize/e2e-dialect.log`, PASS + EXIT:0;
  SELFTEST FAIL + EXIT:1): static 26.3 ok including the pouch recipe, and
  the ender_chest recipe crafts in game.
- Vision: none — headless/offscreen runs, no screenshot taken, no visual
  claim. Assertions are parsed `ctl container`/`screen` replies and the
  on-disk config text.

| item_storage_size family | result |
|---|---|
| game writes `item_storage_size=1` by default; chest A parses 27 | tested (`container(0,64,0) slots: 27`) |
| flip =2 on disk + relaunch; fresh chest parses 54, deposit/read exact, 54-slot menu | tested (`slots: 54`, copper x4, menu slot 300) |
| flip =0 on disk + relaunch; fresh chest parses 9, deposit/read exact, 9-slot menu | tested (`slots: 9`, lapis x2, menu slot 300) |
| flip with no relaunch resizes a chest live | `blocked(no-container-redeclaration-surface)` — declaration fixed at register; upstream also reads once |
| pouch menu rows follow the declared size | **tested at 0.2.22 (2026-12-18)**: the 54-slot pouch screen with a round-trip deposit, the 9-slot screen, the 27 default control - see the `## The pouch menu at the configured item_storage_size` section |
| shrink/grow alignment of a stored frequency across launches | unit-tested (`set_slots` compact/pad); in game the default relaunch leg keeps the white/blue stores |
| invalid size values (3, -1, text) | unit-tested clamp to 27 (upstream crashes; deviation recorded) |

**Ladder** (evidence in `ports/_shared/evidence/enderstorage/itemstoragesize/`;
compile steps forwarded with `BUILD_LOCAL` unset first per step (2026-12-13
tightening), scoped-local only after the logged forwarded failure of that
exact step: fmt EXIT:1 on style (`fmt.log`, fixed by scoped-local
`cargo fmt` — remote pull excludes `*.rs`, 0.2.8–0.2.9 precedent — then
forwarded check EXIT:0 in `fmt2.log`); launcher build EXIT:127
(`launcher-forwarded.log`, script absent on the far box, local game
`native-11cd443-ceb89f97be02`); e2e legs EXIT:127 (`e2e-forwarded.log`, far
box has no such script — the local launcher export ran them)):

| Step | Result |
|---|---|
| unit | `cargo test --offline`: **67 passed**, EXIT:0 (`unit2.log`) |
| format | `cargo fmt --check`: EXIT:0 forwarded (`fmt2.log`) |
| clippy | `cargo clippy --all-targets --offline -- -D warnings`: EXIT:0 (`clippy.log`) |
| package | `rm -f Cargo.lock && cargo horizon-mod build` twice: byte-identical (`build.log`, sha256 `57e9c3ad…`) |
| registry check | `cargo horizon-mod check enderstorage.hmod`: 0.2.10 native-1/11cd443…/e59da909…, EXIT:0 (`check.log`) |
| fits | `… fits … --build 11cd443…`: `11cd443 made for`, EXIT:0 (`check.log`) |
| verify | `verify-sdk-package.py enderstorage`: **1/1**, 67 tests (`verify.log`) |
| dialect (static) | `check_261_dialect.py enderstorage.hmod`: EXIT:0 (`dialect-static.log`) |
| in game | default PASS + EXIT:0 (`e2e-default.log`); SELFTEST FAIL + EXIT:1 (`e2e-selftest.log`); unmodded control PASS + EXIT:0 and SELFTEST FAIL + EXIT:1 (`e2e-control.log`, `e2e-control-selftest.log` — the control waited ~30 min for a slot); dialect PASS + EXIT:0 and SELFTEST FAIL + EXIT:1 (`e2e-dialect.log`, `e2e-dialect-selftest.log`) |

Package 0.2.10: **74,865 B**, SHA-256
`57e9c3adcdf1c96ab0f1676e20e832db68b93b3cd8afd98ebe5cbd249466ccf5`, 25
entries, no packed `Cargo.lock`.

Gap 9 is closed for `anarchyMode`, `personalItem` and `item_storage_size`
(the size applies at launch, as upstream). Gap 4 stays
`blocked(dye-pad-subhit-region)` at this pin (re-gated at the next pin
before other work). All other gaps stay open verbatim (faithful grid
crafting, tank fill by a full bucket pin gap, custom renderer/lid, pouch
quick-craft drag).

Changelog (0.2.10): The chest size is configurable. `item_storage_size` in
`config/enderstorage.cfg` selects 9 (0), 27 (1, the default) or 54 (2)
slots, read at startup like upstream: the container declaration, menu,
store and pouch rows all follow it, and a store written at another size
aligns on load (growing pads, shrinking compacts). An out-of-range value
resets to 27 instead of crashing. Built against SDK `11cd443` / mixins
`e59da909` for 26.3.

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices,rust-review,rust-port

## Next slice

The dye pads (gap 4) are re-gated at the next pin before other work, as a
`blocked(...)` slice is re-checked at every pin: gate first on whether the
new pin offers a sub-hit/retrace surface that can address upstream's three
wool-pad sub-hits (CodeChickenLib's indexed first-hit, absent at 11cd443).
Proof assertion if green: aim at one pad of a chest, click a dye, assert
only that band changed (parsed info) and exactly one dye was consumed,
next-band cycle as the counterfactual. If still blocked, the next gateable
family is faithful grid crafting carrying the colours (gap 6).

## Recut to pin 7ec3f5b (0.2.11, 2026-12-15)

**Gate first (logged before any edit):**
`ports/_shared/evidence/enderstorage/recut-7ec3f5b/gate1.log`,
`gate2.log`, `gate3-dyepads.log`, `gate-dyepads-crafting.log`.

- Licence: `enderstorage: MIT  status=ported -> dispatchable`, exit 0.
  Dispatch: `registry -> OURS on main (status=ported): publish an Update,
  never an Add`, exit 0 — so the title route is `Update enderstorage
  0.2.11`. Merge state quoted from `gh`: PR #2053 `Update enderstorage
  0.2.10` MERGED 2026-12-13; main entry head versions `0.2.10` (2026-12-13)
  down to `0.2.2`, owners `["AdLf0208"]`, so 0.2.11 is unused. Author repo:
  `gh repo view AdLf0208/ender_storage_1_8` resolves (also via the
  `AdLf0208/enderstorage` redirect and the registry `source`); Tier G ran,
  no repo was created.
- Manifest re-measured: was 0.2.10 at retired pin `11cd4438…`, delivered
  package 74,865 B sha256 `57e9c3adcdf1c96ab0f1676e20e832db68b93b3cd8afd98ebe5cbd249466ccf5`.
  Recut need stated from that pin. `repin-port.sh enderstorage --bump patch
  --apply` moved only `version` (0.2.10 to 0.2.11) and `[native] horizon`
  (`11cd4438…` to `7ec3f5b46c2cd06bff377e8080bffef3e7edff19`, mixins
  `e59da909…` unchanged); `Cargo.toml` bumped to match. No other manifest
  change.

**Pin-breakage fix (the only code change): the bucket target moved.**
Hosted run 49578785970 failed the tank leg: the water bucket poured at
18,65,0 (`FAIL: the bucket poured into the world beside the tank`, all
headline legs before it green). At 7ec3f5b the engine's `bucket_target`
(pin `game/items/buckets.rs:46`) only stops at the clicked block when it
is a liquid container the behaviours accept, which this mod
cauldron-template block no longer is, so `fill_bucket` hears the cell
above the aimed-at tank instead of the tank. Fix: `resolve_tank_pos`
(the heard cell, else a tank beside it, below first) in `fill_bucket`,
TDD red first (`E0425` for the missing resolver), green with
`a_bucket_heard_beside_the_tank_resolves_to_the_tank`. Run 49580714051
then proved the insert now persists at this pin: both white tanks read
`minecraft:water 1000 mB, 1000 mB in the store` where the stale recorded
-gap assertion expected empty. Per the standing instruction in the 0.2.5
section, that leg is rewritten to the real behaviour: fill asserts
1000 mB on both white tanks, blue empty, `beside the tank:
minecraft:air` (nothing poured), then an empty bucket drains it back so
the legs below start where they started. The tank-fill pin gap is closed
at 7ec3f5b; the `fill_tank` comment saying the opposite is corrected.

**Hosted proof (Tier G primary, `gh-slice.sh`, ROUTE_DECISION
backend=github kind=full quoted in each dispatch log):** final run
**49585524388** on `test/github-actions-enderstorage` @ `dfb39b55`,
conclusion success. Ladder logs mirrored at
`ports/_shared/evidence/github-actions-probes/enderstorage/run-49585524388/`:
fmt EXIT:0, unit EXIT:0 (**68 passed**, 67 before + 1 resolver test),
clippy EXIT:0, prepare EXIT:0, native-build EXIT:0
(`native-7ec3f5b-… built`). Default leg `PASS` + `EXIT:0` — every
headline family in the one run: chest sharing/isolation/menu/dye/
re-colour/drop, pouch open/deposit/blue/bind, tank fill 1000 mB both
white tanks + drain-back, bug-2 placement, bug-1 stack drain, vanilla
cauldron differential, owned frequencies (chest/pouch/tank/detach),
anarchyMode flip, personalItem flip, item_storage_size 27/54/9 relaunches,
both store files after relaunch. Inverted SELFTEST: `FAIL: expected an
empty container at 4,64,0; got [{"count":5,"item":"minecraft:diamond"}]`
+ `EXIT:1`, the template's SELFTEST check ticked. Two earlier hosted runs
are the diagnostic record above (49578785970 pour, 49580714051 stale
gap assertion); a cancelled duplicate (49582996305, concurrency group)
carried the same bytes as the successful 49582997086 predecessor.
**Control/dialect legs not run:** the hosted template runs only the
entry `tools/e2e.sh` (`secondary_not_run_hosted: e2e-control.sh
e2e-dialect.sh` in the prepare log), and the local launcher legs are
exit-77 stubs since the GH-only removal, so `tools/e2e-control.sh` /
`tools/e2e-dialect.sh` have no live leg at this pin in this slice —
recorded here rather than claimed. Vision: no `e2e-shots` artifact was
exported (harness captured no frames); assertions are parsed `ctl`
replies only, no visual claim.

| next-family part (tail gate) | verdict at 7ec3f5b |
|---|---|
| dye pads, aim at one pad only that band changes | `blocked(dye-pad-subhit-region)` — re-gated: `BlockHit` is still only `point`/`face`/`inside` (pin `block/types.rs:320`), and the 854-hook surface has no retrace/sub-hit/indexed surface; the next-band cycle stands in |
| faithful grid crafting carrying the colours (gap 6) | `blocked(no-grid-in-prepare_item_craft)` — `prepare_item_craft` can replace the result but its event carries only player/name/pos, no grid inputs to read the wool colours from; `item_crafted` carries inputs but is listen-only with an immutable stack. Shipped shaped recipes (default frequency) unchanged |

**Ladder (final bytes):** hosted run 49585524388 above (fmt/unit/clippy/
prepare/native-build all EXIT:0, default PASS EXIT:0, SELFTEST EXIT:1);
package built twice locally byte-identical (`cmp`-identical,
`package-build1.log`/`package-build2.log`), `cargo horizon-mod check`
EXIT:0 at 7ec3f5b (`package-check.log`), `fits --build 7ec3f5b…` EXIT:0
(`package-fits.log`). Gates on final bytes: `verify-sdk-package.py
enderstorage` 1/1 EXIT:0; `check-e2e-logs.py enderstorage --strict` 53
logs ok EXIT:0; `check-slice.py enderstorage --strict` problems=0 EXIT:0;
`check-skills.py --notes ports/enderstorage --strict` PASS. Evidence:
`ports/_shared/evidence/enderstorage/recut-7ec3f5b/` plus the mirrored
run directory above.

Package 0.2.11: **75,390 B**, SHA-256
`70d83cc3a1398c1f178b9c5ea9677fbec430590803c3fdb9cbbedfb4cde9e476`, 25
entries, no packed `Cargo.lock`.

Changelog (0.2.11): Re-cut to Horizon 7ec3f5b (mixins e59da909 unchanged)
for 26.3. The world-global frequency chest and tank, pouch, owned
frequencies, the config file (anarchyMode, personalItem,
item_storage_size) and the 26.3 dialect recipes are re-proved in game on
the hosted 7ec3f5b pipeline. At this pin a water bucket aimed at an
ender tank fills the shared tank (1000 mB on both tanks of the channel,
nothing poured beside it) — the recorded tank-fill gap is closed; the
bucket fix resolves the tank the engine now reports beside the click.
The three dye pads stay blocked on the pin having no sub-hit retrace,
and grid crafting that carries the colours stays blocked on there being
no grid-reading result surface.

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

## Next slice

The dye pads (gap 4) are re-gated at the next pin before other work, as a
`blocked(...)` slice is re-checked at every pin: gate first on whether
the new pin offers a sub-hit/retrace surface (absent at 7ec3f5b:
`BlockHit` point/face/inside only). Proof assertion if green: aim at one
pad of a chest, click a dye, assert only that band changed (parsed info)
and exactly one dye was consumed, next-band cycle as the
counterfactual. If still blocked, the next gateable family is faithful
grid crafting carrying the colours (gap 6): gate first on a
result-replacing crafting surface that hands back the grid inputs
(`blocked(no-grid-in-prepare_item_craft)` at 7ec3f5b). Proof assertion
if green: lay the upstream wool colours in the crafting grid, craft the
chest, assert the result item's frequency component parses to those
colours and the ingredients were consumed, with a plain default-recipe
craft as the differential.

## Pick-block (`getCloneItemStack`) (0.2.12, 2026-12-16, pin `7ec3f5b`)

**Gate first (logged before any edit):**
`ports/_shared/evidence/enderstorage/topup-gate/gate1.log`, `gate2.log`.

- Tail Next slice re-gated at the same pin: dye pads stay
  `blocked(dye-pad-subhit-region)` (`BlockHit{point,face,inside}` only,
  `horizon-mod-vocab/src/block/types.rs:320`, no retrace/sub-hit surface in
  the 854-hook catalog) and faithful grid crafting stays
  `blocked(no-grid-in-prepare_item_craft)` (`PrepareItemCraftEvent` carries
  player/name/pos only; `crafting_recipe_choice` is listen-only choice and
  cannot set the result's frequency component).
- Next workable row taken from this file's dyepads coverage table, quoted:
  "pick-block (`getCloneItemStack`) anarchy strip | `not ported` — the port
  has no clone-item hook; break/pouch parts only". The pin surface now
  exists: `BlockPart::clone_item_stack` (contract `replace`, out `stack`,
  scope block key `state`;
  `horizon-mod-vocab/src/hooks/clone_item_stack.rs:9-18`), asked by the
  server's pick-from-block path with `include_data` for Ctrl picks.
- Upstream semantics (jar `javap`, `BlockEnderStorage`): `getCloneItemStack`
  returns `createItem(freq)` when the block entity is a
  `TileFrequencyOwner`, else empty; `createItem` strips the owner in
  anarchy mode unconditionally and writes the frequency to a fresh
  one-item stack. No personal item drops on a pick (that is the break
  path only).
- Licence `MIT` exit 0; dispatch OURS-on-main exit 0 (`Update` route);
  main entry head `0.2.11`, PR #2362 MERGED, so 0.2.12 is unused. Author
  repo `AdLf0208/ender_storage_1_8` resolves; the standing hosted run
  49585524388 on the unchanged 0.2.11 bytes was adopted as the baseline
  (68 tests) and not redone. No recut: the manifest already names pin
  `7ec3f5b46c…` at 0.2.11 (75,390 B, sha256 `70d83cc3…`).

**TDD red first:** `topup-gate/red-unit.log` — `error[E0425]: cannot find
function 'pick_block_frequency'`, EXIT:101. Green:
`topup-gate/unit.log`, **69 passed** (68 before + 1:
`a_pick_block_takes_the_frequency_and_anarchy_strips_the_owner`).

**Implementation:**

- `runtime.rs`: `pick_block_frequency(frequency, anarchy)` — the
  `createItem` rule (anarchy strips the owner unconditionally; no personal
  item on a pick, unlike `broken_drop_frequency`'s break pair).
- `support.rs`: `clone_pick` shared by both block Parts — reads the block
  entity at the event position in the event dimension, applies the rule
  with the live `anarchy()` switch, and answers one item carrying the
  frequency component. `Chest` and `TankPart` implement
  `BlockPart::clone_item_stack`. Deviation: with no block entity at the
  position the game's plain item stands (upstream answers empty;
  unreachable for these blocks, which always carry their entity). Ctrl
  picks (`include_data`) keep the engine's own block-data addition after
  the replacement, as the pin sequence does.
- Manifest/Cargo version 0.2.12; description and README now say the item
  carries its frequency when broken, placed and pick-blocked.

**In-game proof (hosted Tier G, CircleCI routed spend-Circle-first;
final run pipeline `211527d8-0e91-4a61-9d04-03ade9318328` #5 on
`test/github-actions-enderstorage` @ `fd10322b`, conclusion success;
first clean-log predecessor `0622269c…` #3 also success):**

- Creative middle-click (`ctl look-at-block` + `ctl mouse middle click`)
  on the chest owned by another uuid at 28,64,0, anarchy off:
  `picked chest components before the flip: {"enderstorage:frequency":"white,white,white@00000000000000000000000000000001"}`.
- After `sed` flipped `anarchyMode=true` on disk (game reloads, 100-tick
  wait as in the pouch legs): `picked chest components after the flip: {"enderstorage:frequency":"white,white,white"}` — colours-only, no `@`,
  while the chest's info still read `(owner 000…01)`.
- Same run: every chest, tank, pouch, owned-frequency, anarchyMode,
  personalItem and item_storage_size leg stays green; the tank fill at
  this pin asserts the real 1000 mB behaviour.
- Default leg `PASS` + `EXIT:0`; inverted SELFTEST `FAIL: expected an
  empty container at 4,64,0; got [{"count":5,"item":"minecraft:diamond"}]`
  + `EXIT:1` (`e2e-selftest.log`). Control/dialect secondary scripts are
  not run by the hosted entry template (recorded in the prepare log).
- Vision: no `e2e-shots` artifact exported (harness captured no frames);
  assertions are parsed `ctl inventory` component replies only, no visual
  claim.

| pick-block family | result |
|---|---|
| middle-click a coloured chest, picked item carries its frequency | tested (component `blue`-leg colour path via owned chest below; white+owner exact before flip) |
| anarchy on: picked item colours-only, chest keeps owner | tested (`white,white,white` exact, info still `(owner …01)`) |
| tank pick-block | same `clone_pick` Part path with the tank item; in-game leg asserts the chest (tank not separately picked this slice) |
| Ctrl pick (`include_data`) keeps the frequency | tested (component full at default, colours-only under anarchy; placed chest follows the component) — see the Ctrl pick audit-close section; `block_entity_data` presence itself is not observable at this pin |
| no block entity at the position | deviation: game's plain item stands (upstream empty), recorded above |

**Ladder (final bytes):** hosted Circle run above (fmt/unit/clippy/
native-build EXIT:0, **69 passed**, default PASS EXIT:0, SELFTEST
EXIT:1); package built twice locally byte-identical (`cmp`-identical),
`cargo horizon-mod check` EXIT:0 at 7ec3f5b (`package-check.log`), `fits
--build 7ec3f5b…` EXIT:0. Gates on final bytes: `verify-sdk-package.py
enderstorage` 1/1 EXIT:0; `check-e2e-logs.py enderstorage --strict` 55
logs ok EXIT:0; `check-slice.py enderstorage --strict` problems=0
EXIT:0. Evidence: `ports/_shared/evidence/enderstorage/topup-gate/`
plus mirrored run `run-211527d8-0e91-4a61-9d04-03ade9318328/`.

Package 0.2.12: **76,369 B**, SHA-256
`72b5a28b89478f9b7cb4e734a0298a793325b979205dbf33e9e16ac996ad5290`, 25
entries, no packed `Cargo.lock`.

Changelog (0.2.12): Pick-block is ported. Middle-clicking an ender chest
or tank in creative now gives its item carrying the block's frequency
(colours-only with `anarchyMode=true`, exactly like a break's item but
without the personal-item drop), instead of a plain default-frequency
item. Built against SDK `7ec3f5b` / mixins `e59da909` for 26.3. The dye
pads and grid crafting that carries colours remain blocked at this pin
(`blocked(dye-pad-subhit-region)`, `blocked(no-grid-in-prepare_item_craft)`).

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

## Next slice

The pouch quick-craft drag (pouch coverage row: "quick-craft drag (mode
5) | `not ported` — `pouch_click` returns `Nothing`; recorded gap"):
gate first on the pin's `menu_clicked` drag sequence (mode 5 start/add/
end clicks handed to `support::on_menu_clicked`, which today does
nothing for them) and on driving it with `ctl drag-at` over the pouch
menu's GUI slot points. Tier fit: machines (a container menu click mode,
the same surface the tested pickup/place legs use). Proof assertion if
green: open a pouch on the white store, pick up a 9-stack of gold from
the player inventory, `drag-at` across two empty menu slots, release,
and assert from the parsed `ctl screen` reply that each dragged slot
holds the even share and the cursor keeps the remainder — with a
single-click place as the differential.

## Pouch drag audit-close (2026-12-16, pin `7ec3f5b`, no bump)

**Gate first (logged before any edit):**
`ports/_shared/evidence/enderstorage/drag-gate/gate1.log`, `gate2.log`.
Licence MIT exit 0; dispatch OURS-on-main exit 0. Merge state: main head
`0.2.11`, PR #2450 `Update enderstorage 0.2.12` OPEN (so the next patch
0.2.13 was verified unused). Manifest re-measured 0.2.12 / 76,369 B /
sha256 `72b5a28b…` — already at pin, no recut.

**Route gate GREEN on paper, ABSENT in the harness.** The pin surface is
complete: `menu_clicked` carries mode 5 with the vanilla button encoding
(stage low bits, kind next two); native-menu clicks reach it verbatim
(`lan/containers.rs` native branch); the client emits start/add/end
QUICK_CRAFT ops on release (`inventory_input.rs`); `ctl drag-at`
synthesizes press/move/release and `ctl ui` exposes slot rects. The
even-split rule was re-derived from the engine (`lan/menu.rs`
`quick_craft` + `quick_craft_count`). A drag implementation was built
(runtime `drag_click`/`drag_amounts`/`drag_usable` with TDD red
E0425 → green, support collection + `finish_drag`) and **reverted**
when the drive route proved absent (below); the rebuilt package is
byte-identical to the delivered 0.2.12 (`72b5a28b…`, verified by
rebuild + `cmp` against the expected sha).

**Probe (measured, `drag-gate/probe.log`):** three hosted runs.
49693965711: press 300 → move 301 placed the whole 9-stack in slot 300
(asserted 4, observed 9). 49696995930: outside-press variant placed
nothing. 49697911836: eight variants on fresh frequencies (press 300→301,
301→300, 300→301→300, 300→302, 300→301→302, 301→302, press-on-gold-slot,
outside-press) — every press-on-slot variant degenerates to a
whole-stack putdown in the press slot; move-crossings never collect a
second slot; zero multi-slot mode-5 sequences reach `menu_clicked`.
This matches the standing measurement in
`ports/utilityvest/tools/e2e-clickmodes.sh` ("blocked(ctl-quick-craft-drag):
measured three ways … zero mode-5 ops reach menu_clicked"). Verdict:
`blocked(ctl-quick-craft-drag)` — the harness cannot drive a real drag
headlessly at this pin, however complete the server surface is.

**Kept as the regression signal:** the e2e carries a degenerate-drag leg
(utilityvest pattern): a `ctl drag-at` across slots 300→301 of a fresh
lime pouch must put the whole 9-stack in the press slot, leave 301
empty, and conserve the 9 — if a future pin starts sending real drags,
this leg fails loudly and the drag is re-gated. Final hosted run
49699603419 (GH backend; Circle route now reports its token
invalid/suspended, quoted in the dispatch log) green on these bytes:
69 unit tests, default `PASS` + `EXIT:0` (pick-block legs green
unchanged), SELFTEST `FAIL` + `EXIT:1`. Package unchanged at 0.2.12:
76,369 B, sha256 `72b5a28b…`, version-inside 0.2.12 — proven by
rebuilding the reverted tree twice (`cmp`-identical to the delivered
sha). Vision: no shots artifact; parsed replies only.

| pouch drag family | result |
|---|---|
| left drag splits 9 across two slots (4 + 4, cursor 1) | `blocked(ctl-quick-craft-drag)` — probe above; no mode-5 sequence reaches `menu_clicked` headlessly |
| degenerate drag conserves the stack in the press slot | tested (`pouch after the degenerate drag: [{9 gold slot 300}]`, slot 301 empty) |
| right / clone drags | `blocked(ctl-quick-craft-drag)` — same drive route; server split rules not shipped (reverted, unproven code not delivered) |

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

## Ctrl pick-block (include_data) audit-close (2026-12-16, pin `7ec3f5b`, no bump)

**Gate first (logged before any edit):**
`ports/_shared/evidence/enderstorage/ctrlpick-gate/gate1.log`, `gate2.log`.
Licence MIT exit 0; dispatch OURS-on-main exit 0; PR #2450
(`Update enderstorage 0.2.12`) OPEN, main head 0.2.11, so 0.2.13 was
unused. Manifest re-measured 0.2.12 / 76,369 B / sha256 `72b5a28b…`.
Drag short re-quote stands: `blocked(ctl-quick-craft-drag)`.

**Upstream semantics re-derived (jar `javap`, correcting the brief's
parenthetical):** `getCloneItemStack` → `createItem(freq)` strips the
owner in anarchy mode for *both* pick modes (no `include_data` parameter
exists upstream); a Ctrl pick additionally carries
`minecraft:block_entity_data` with the BE's full frequency. Placement
order is decisive: `ItemEnderStorage.updateCustomBlockEntityTag` merges
the BE data, then `tile.setFreq(item component)` **overwrites** it — so
the placed chest follows the component (colours-only under anarchy) in
both modes. The 0.2.12 port already matches this net behaviour.

**What the pin does with a Ctrl pick (measured):** the Ctrl modifier
reaches the engine (a vanilla chest Ctrl-picked in the same harness
carried `minecraft:container` with its apples, run 49705838368). For a
mod block entity the engine's own BE-data addition yields nothing (its
saved tag has no top-level custom keys for `pick()` to copy at this
pin), and a replacement-stack `minecraft:block_entity_data` set from
`clone_pick` does not surface in `ctl inventory` either (runs
49708265860, 49709243973 both red on that assertion with the component
itself correct). That implementation was reverted; the delivered
bytes are unchanged (rebuilt package `cmp`-identical to `72b5a28b…`).

**Kept as tested:** Ctrl legs in the anarchy section — Ctrl+middle-click
on the other-owned chest reads component
`white,white,white@00000000000000000000000000000001` at the default and
`white,white,white` (colours-only) under anarchy, and the chest placed
from the anarchy Ctrl-picked item reads colours-only with no owner
(`info(30,64,4): Ender Chest: white / white / white (2 slots used, 2 in
the store)`) — component-over-BE-data precedence proven. Final hosted
run 49715993155 (GH backend; Circle token invalid/suspended, quoted)
green: 69 unit tests, default `PASS` + `EXIT:0`, SELFTEST `FAIL` +
`EXIT:1`. No shots artifact; parsed replies only.

| ctrl pick family | result |
|---|---|
| Ctrl pick component at the default (full incl. owner) | tested (`white,white,white@…01`) |
| Ctrl pick component under anarchy (colours-only) | tested (`white,white,white` exact) |
| `block_entity_data` presence on the picked stack | not observable at this pin for mod blocks (engine pick patch empty; manual set does not surface in `ctl inventory`) — recorded, not asserted |
| placed Ctrl-picked chest follows component, not BE data | tested (info colours-only, no owner) |

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

## Owned round-trip (2026-12-16, pin `7ec3f5b`, evidence-only, no bump)

**Gate first (logged before any edit):**
`ports/_shared/evidence/enderstorage/ownedroundtrip-gate/gate1.log`.
Licence MIT exit 0; dispatch OURS-on-main exit 0; PR #2450 MERGED
(main head now 0.2.12). Manifest re-measured 0.2.12 / 76,369 B /
sha256 `72b5a28b…`. Semantics re-derived: break drop writes the
frequency component incl. owner at the default (`createItem`), and
placement restores the component frequency (`setFreq` after the
BE-data merge) — the port's `loot_drops` + `on_block_placed_by` queue
path. No new surface needed.

**First hosted leg went red on a harness collision, not a port bug**
(run 49717490302): the round-trip chest re-used white/white/white, so
its owned store was the one the earlier owned legs had stocked —
assign read `(1 slots used, 1 in the store)` and the deposit landed in
slot 1 beside the adopted iron. Fixed by giving the round-trip chest a
fresh lime/lime/lime frequency (three dye clicks) so its owned store
starts empty.

**In-game proof (hosted run 49718205612, GH backend — Circle token
invalid/suspended, quoted):** assign consumed one diamond (4 -> 3),
`info(26,64,0): Ender Chest: lime / lime / lime (owner
a92de55d7f4a324fbda8ebf6373daeca) (0 slots used, 0 in the store)`;
iron x7 deposited; survival break reply names one chest and the drop
read `owned ground=0 inv=1, plain ground=0 inv=0` (the dropped item's
component carries `@owner`, none plain); placed at 26,64,4:
`info(26,64,4): Ender Chest: lime / lime / lime (owner
a92de55d7f4a324fbda8ebf6373daeca)` with the iron store (`has … x7`),
public chest A holding no iron. Default leg `PASS` + `EXIT:0` (all
prior families incl. pick-block legs green in the same run); inverted
SELFTEST `FAIL` + `EXIT:1` at the sharing assertion. 69 unit tests.
Vision: no shots artifact; parsed replies only. Package unchanged at
0.2.12 (76,369 B, `72b5a28b…`): evidence-only slice, no bump.

| owned round-trip family | result |
|---|---|
| break an owned chest: dropped item component carries the owner | tested (owned inv=1, plain 0) |
| place that item: chest restores owner + owned store | tested (info owner same uuid, iron x7) |
| public differential (white chest A holds no iron) | tested (`has(0,64,0) iron x0`) |

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

## Detach returns the configured item (2026-12-16, pin `7ec3f5b`, evidence-only)

**Gate first (logged before any edit):**
`ports/_shared/evidence/enderstorage/detach-gate/gate1.log`. Licence
MIT exit 0; dispatch OURS-on-main exit 0; PR #2450 MERGED (main head
0.2.12). Manifest re-measured 0.2.12 / 76,369 B / sha256 `72b5a28b…`.
Upstream semantics (0.2.9 jar derivation): the configured personal item
governs assign identity, the detach return and the anarchy break drop
alike (`getPersonalItem()`); the port resolves it in
`personal_item_id`/`give_personal_item` for all three readers. Pin
surface present: the registered config file already flips on disk in
the anarchy/personalItem legs, and the shift-held detach gesture is
proven by the diamond detach legs.

**In-game proof (hosted run 49721267762, GH backend — Circle token
invalid/suspended, quoted):** with `personalItem=minecraft:emerald`
flipped on disk and the chest at 32,64,0 emerald-assigned by the
preceding leg, a sneaking emerald click detached it:
`emeralds around the detach click: 3 -> 4`, info read colours-only
with no owner, and the chest showed the public store again
(`has(32,64,0) minecraft:diamond x5`). The diamond detach differential
in the same run stayed green (`diamonds after the detach click: 2`).
Default leg `PASS` + `EXIT:0`; inverted SELFTEST `FAIL` + `EXIT:1` at
the sharing assertion. 69 unit tests. Vision: no shots artifact;
parsed replies only. Package unchanged at 0.2.12 (76,369 B,
`72b5a28b…`): evidence-only slice, no bump, no source change.

| detach family | result |
|---|---|
| sneaking configured-item click returns exactly one configured item | tested (emeralds `3 -> 4`) |
| detached chest colours-only, public store visible again | tested (info no owner; diamonds x5) |
| diamond detach (differential, default config) | tested (existing legs, same run) |

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

## Anarchy break follows the configured item (2026-12-16, pin `7ec3f5b`, evidence-only)

**Gate first (logged before any edit):**
`ports/_shared/evidence/enderstorage/anarchybreak-gate/gate1.log`.
Licence MIT exit 0; dispatch OURS-on-main exit 0; PR #2450 MERGED
(main head 0.2.12). Manifest re-measured 0.2.12 / 76,369 B / sha256
`72b5a28b…`. Semantics (0.2.8 jar derivation): the anarchy break drop
is `createItem` colours-only plus one `getPersonalItem()` copy iff
owned; the port resolves that id through `personal_item_id` for the
`loot_drops` push, the same reader the tested diamond drop uses.

**In-game proof (hosted run 49724852699, GH backend — Circle token
invalid/suspended, quoted):** with `anarchyMode=true` and
`personalItem=minecraft:emerald` both on disk, the chest at 32,64,0
re-assigned by emerald and broken in survival read: break reply drops
`{enderstorage:ender_chest: 1, minecraft:emerald: 1}` (no diamond),
and parsed ground/inventory reads gave `chest plain ground=1 inv=0,
chest owned ground=0 inv=0, emeralds ground=0 inv=1, diamonds
ground=0 inv=0` — colours-only item plus exactly one emerald. Ground
items were cleared before the break (a stray diamond entity from the
earlier diamond anarchy leg otherwise pollutes the radius read; first
attempt 49722705689). The diamond anarchy-break legs stayed green in
the same run. Default leg `PASS` + `EXIT:0`; inverted SELFTEST `FAIL`
+ `EXIT:1`. 69 unit tests. Vision: no shots artifact; parsed replies
only. Package unchanged at 0.2.12 (76,369 B, `72b5a28b…`):
evidence-only slice, no bump, no source change.

| anarchy configured-break family | result |
|---|---|
| break reply names colours-only chest + configured item, no diamond | tested (`drops{chest:1, emerald:1}`) |
| ground/inventory reads: plain chest ≥1, owned 0, emerald total 1, diamond 0 | tested (plain ground=1, emeralds inv=1) |
| diamond-configured break (differential) | tested (existing legs, same run) |

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

## Next slice

Invalid `personalItem` resets to the diamond in game (personalItem
coverage row: "invalid/unresolvable id resets to diamond | unit-tested
(shape/air); in-game unregistered-id leg not run"): flip
`personalItem=minecraft:definitely_not_an_item` on disk, wait for the
reload, and assert a diamond click assigns (info names the owner,
exactly one diamond consumed) while an emerald click assigns and
consumes nothing — the diamond/emerald flip legs above as the
differential.

## Invalid personalItem resets to the diamond in game (2026-12-17, pin `7ec3f5b`, evidence-only, no bump)

**Gate first (logged before any edit):**
`ports/_shared/evidence/enderstorage/topup-invalid-personalitem/gate1.log`,
`gate2.log`, `gate3-licence.log`, `gate4-merge-state.log`, `gate5-route.log`.
Licence `MIT` exit 0 (`enderstorage: MIT  status=ported -> dispatchable`);
dispatch OURS-on-main exit 0 (`registry -> OURS on main (status=ported):
publish an Update, never an Add`). Merge state quoted from `gh`: no open
`enderstorage` PR; last merged **#2450 `Update enderstorage 0.2.12`**
(2026-12-16T03:23:32Z), main entry head **0.2.12**, so **0.2.13 is unused**.
Manifest re-measured: `version = "0.2.12"`, `[native] horizon =
7ec3f5b46c…`, delivered package **76,369 B**, SHA-256
`72b5a28b89478f9b7cb4e734a0298a793325b979205dbf33e9e16ac996ad5290` (no
recut needed). Slice source: this file's previous `## Next slice` (quoted in
the section below), itself the personalItem coverage row.

**What the port already does (unit-tested, no Rust change this slice):**
`runtime::personal_item` resets a malformed id or `minecraft:air` to the
diamond, and `support::personal_item_id` resolves the configured id against
the game, falling back to the diamond when the registry cannot. The missing
proof was the in-game unregistered-id leg.

**Harness legs measured red before the green run (not port failures):**

- Run **49885939513** (`ff88a43`) failed at the owned chest placement with
  `the block did not change (blocked by an entity, or the item cannot be
  placed)`; the previous session swept `kill @e[type=!player]` before that
  placement.
- Run **49887697520** (`beea1ab`) failed in the owned-detach leg with
  `{"error":"the player is dead; use: respawn"}`: hostile End mobs against
  the survival click legs, with no healing anywhere in the run. This slice
  added `difficulty peaceful` in the arena setup (the arena stays mob-free
  and the player regenerates between the survival legs); no leg asserts
  anything about mobs. Item-entity reads in the anarchy/owned break legs are
  unaffected.

**In-game proof (hosted Tier G primary, GH backend, `gh-slice.sh`):** final
run **49911755490** on `test/github-actions-enderstorage` @ `4a577ba684a2…`,
conclusion **success** (`ROUTE_DECISION backend=github kind=full`, GH core
96%). The new leg runs after the final relaunch assertions:

```
== personalItem: an unresolvable id resets to the diamond in game ==
  emeralds around the click with an invalid personalItem: 3 -> 3
  info(30,64,4) after the emerald click: Ender Chest: orange / orange / orange (0 slots used, 0 in the store)
  diamonds around the click with an invalid personalItem (reset to the diamond): 4 -> 3
  screenshot: /home/runner/work/ender_storage_1_8/ender_storage_1_8/e2e-shots/invalid-personalitem-assign.png (read-open by the agent, never committed)
  info(30,64,4) after the diamond click: Ender Chest: orange / orange / orange (owner d4772298472d3ca6be70e80808189a99) (0 slots used, 0 in the store)
```

The config was flipped on disk from `personalItem=minecraft:emerald` (the
legs above) to `personalItem=minecraft:definitely_not_an_item` and the game
waited 100 ticks for the reload. The differential is in the same run: the
emerald-config legs before assert that an emerald click assigns and consumes
exactly one, while this leg asserts an emerald click consumes **nothing**
and a diamond click assigns (owner in info, exactly one diamond consumed) —
both cannot pass unless the invalid id reset to the diamond.

- Default leg `PASS` + `EXIT:0` (`e2e-human.log`); inverted SELFTEST
  `FAIL: expected an empty container at 4,64,0; got [{"count":5,"item":"minecraft:diamond"}]`
  + `EXIT:1` (`e2e-selftest.log`).
- Ladder in the same run: fmt EXIT:0, unit EXIT:0 (**69 passed**), clippy
  EXIT:0, prepare EXIT:0, native-build EXIT:0.
- Control/dialect secondary scripts are not run by the hosted entry template
  (`secondary_not_run_hosted: e2e-control.sh e2e-dialect.sh`).

| invalid-personalItem family | result |
|---|---|
| emerald click with an invalid id assigns nothing, consumes nothing | tested (`emeralds 3 -> 3`, info colours-only, no owner) |
| diamond click with an invalid id assigns (the reset) | tested (`diamonds 4 -> 3`, info `(owner d4772298472d3ca6be70e80808189a99)`) |
| emerald-config differential (emerald assigns, diamond does not) | tested (earlier legs, same run) |
| screenshot of the assigned chest read-open | tested (1 frame, sha256 `b980ce56…`, verdict recorded, PNG deleted) |

**Ladder (final bytes):** hosted run 49911755490 above; package unchanged by
this slice (no source change; the harness scripts are not packed):
`verify-sdk-package.py enderstorage` 1/1 EXIT:0 with package 76,369 B
sha256 `72b5a28b…`; `check-slice.py enderstorage --strict` problems=0
EXIT:0; `check-e2e-logs.py enderstorage --strict` EXIT:0. Evidence:
`ports/_shared/evidence/enderstorage/topup-invalid-personalitem/` plus the
mirrored run `ports/_shared/evidence/github-actions-probes/enderstorage/run-49911755490/`
and the shot manifest `ports/_shared/evidence/enderstorage/shots-49911755490/`.

Visual: screenshots read-open 1 frame(s), sha256 b980ce561a7bf0d4d1d3c900344212bdeb0ad11321ff22c4bf0a5121818ea045, verdict recorded, PNGs deleted

CI: backend=github (ROUTE_DECISION backend=github kind=full); single backend: no other backend tried

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

## Next slice

The frequency in the chest menu title (gap 7: "the frequency is not in the
title (no per-open title for a mod container)"): gate first on whether the
chest's container can be opened through the server `open_menu` path with a
per-open title (the pouch already opens a server-built menu with a title at
this pin) without losing the vanilla `generic_9x3` slot/hopper/comparator
behaviour the block container gives for free. Proof assertion, in game: open
a chest on a non-default frequency and assert the parsed `ctl screen` title
contains the three colours, with the default block-name title as the
differential; hoppers/comparators re-asserted on the same run.

## The chest menu title names the frequency (gap 7) (2026-12-17, pin `7ec3f5b`, 0.2.13)

**Gate first (logged before any edit):**
`ports/_shared/evidence/enderstorage/topup-menu-title/gate1-licence.log`,
`gate2-dispatch.log`, `gate3-merge-state.log`, `gate4-manifest-package.log`,
`gate5-route.log`, `gate6-title-surface.log`.
Licence `MIT` exit 0 (`enderstorage: MIT  status=ported -> dispatchable`);
dispatch OURS-on-main exit 0 (`registry -> OURS on main (status=ported): publish an
Update, never an Add`). Merge state quoted from `gh`: no open `enderstorage` PR;
main entry head **0.2.12**, so **0.2.13 was unused**. Manifest at gate time
0.2.12 / `[native] horizon = 7ec3f5b46c…` (no recut); the delivered package was
76,369 B / `72b5a28b…`.

**The title gate (GREEN through the container's name).** The `open_menu` route
would carry a title but lose the vanilla menu: a title "changes only this way"
(`hooks/notes.rs:1320`), and a mod-opened menu cannot be backed by a block
entity's container (`MenuSlotPlace` is `HeldItem`/`EntityItems`/`ModItem`;
`player_back_mod_menu_slots` is "storage that is not a block entity"), so its
clicks would be the pouch's `menu_clicked` model, which has no quick-craft drag
(`runtime::pouch_click` mode 5 `Nothing`; the drag ruling's
`blocked(ctl-quick-craft-drag)`). The container's own custom name, however, is
the menu provider's display name (`BaseContainerBlockEntity.getName`,
`lan_actions/menus.rs` `display_name(custom(k), &key)`), and a mod block entity
can carry one (`block_entity_set_name`/`block_entity_name`,
`host/block_entities.rs:69,146`; the canonicalizer keeps a declared mod type's
own fields). So the title rides the unchanged vanilla `generic_9x3` menu: slots,
hoppers and comparators untouched.

**TDD red first:** `menu-title/red-unit.log` - E0425 `menu_name` not found,
EXIT:101. Green `menu-title/unit2.log`, **70 passed** (69 before + 1: the menu
name is the frequency unless it is the default).

**Implementation:** `runtime::menu_name(frequency)` (the three colour names;
`None` at white/white/white so the block's own name stays the title) with
`Frequency::colours()` (the formatting `label` now shares); `support::right_click`
keeps the chest's custom name on its frequency through `BlockEntityRef::name` /
`set_name`, right before the vanilla menu opens (a block entity is out of the
world during its own tick, so the tick cannot write it - measured in run
49930161027 below), writing only on a change. Version 0.2.12 -> 0.2.13; package
rebuilt twice `CMP_IDENTICAL`: **76,982 B**, sha256
`703fdba6caa30ced4292eed582f6c69c6bf5987e4e68cb8c58075ddf19744771` (25 entries),
`check` EXIT:0, `fits` 7ec3f5b made-for EXIT:0.

**In-game proof (hosted Tier G primary, GH backend, `gh-slice.sh`):** final run
**49943214834** on `test/github-actions-enderstorage` @ `1667c8797d57…`,
conclusion **success** (`ROUTE_DECISION backend=github kind=full`, GH core 99%).
The title legs (quoted from `e2e-human.log`):

```
  default title: Ender Chest
  cyan title: Ender Chest: cyan / cyan / cyan
```

and the container legs on the same run:

```
  has(6,64,0) minecraft:gold_ingot x3: ok
  comparator with items: minecraft:comparator[facing=west,mode=compare,powered=true]
  has(6,63,0) minecraft:gold_ingot x3: ok
  empty(6,64,0): ok
  comparator after the pull: minecraft:comparator[facing=west,mode=compare,powered=false]
```

- Default leg `PASS` + `EXIT:0` (`e2e-human.log`); inverted SELFTEST
  `FAIL: expected an empty container at 4,64,0; got [{"count":5,"item":"minecraft:diamond"}]`
  + `EXIT:1` (`e2e-selftest.log`).
- Ladder in the same run: fmt EXIT:0, unit EXIT:0 (**70 passed**), clippy
  EXIT:0, native-build EXIT:0.
- Two earlier runs of the same leg were red, both harness/glue facts now fixed:
  **49930161027** (title leg: the tick-based name write never landed - a block
  entity is taken out of the world during its own tick, `block_entity_identity`
  is the ticking-aware read and `set_name` still needs it in place; the write
  moved to `right_click`), and **49933977171** (comparator at `facing=east` read
  the air at x=16: the pin's diode input is `pos + facing`, `tests/redstone.rs`
  "The comparator faces west: it reads the wire at its west"; the leg now uses
  `facing=west` beside the chest).
- Control/dialect secondary scripts are not run by the hosted entry template
  (`secondary_not_run_hosted: e2e-control.sh e2e-dialect.sh`).

| chest menu title / container family | result |
|---|---|
| default frequency: the menu title is the block's own name | tested (`default title: Ender Chest`) |
| non-default frequency: the title names the three colours | tested (`cyan title: Ender Chest: cyan / cyan / cyan`) |
| the titled menu is still the vanilla 27-slot `generic_9x3` | tested (27 container slots) |
| a hopper above pushes items into the chest | tested (`has(6,64,0) ... x3`) |
| a comparator beside the chest reads them | tested (`powered=true`) |
| a hopper below pulls them out; the comparator goes unpowered | tested (`powered=false`, chest empty) |
| screenshot of the run read-open | tested (1 frame, sha256 `92d78c8d…`, verdict recorded, PNG deleted) |

**Ladder (final bytes):** hosted run 49943214834 above; `verify-sdk-package.py
enderstorage` 1/1 EXIT:0 with package 76,982 B sha256 `703fdba6…`;
`check-slice.py enderstorage --strict` problems=0 EXIT:0; `check-e2e-logs.py
enderstorage --strict` EXIT:0. Evidence:
`ports/_shared/evidence/enderstorage/topup-menu-title/` plus the mirrored run
`ports/_shared/evidence/github-actions-probes/enderstorage/run-49943214834/`
and the shot verdict `ports/_shared/evidence/enderstorage/shots-49943214834/shot-verdict.txt`.

Visual: screenshots read-open 1 frame(s), sha256 92d78c8d16ce818d556c9733a58ca26b372865628f3f76522cadd50cf90a35a3, verdict recorded, PNGs deleted

CI: backend=github (ROUTE_DECISION backend=github kind=full); single backend: no other backend tried

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

## Next slice

The pouch menu title (the same gap on the pouch's server-built menu): its
`open_menu` title is the fixed "Ender Pouch", so `support` can pass the
pouch's frequency the same way the chest's container name now carries it -
`Ender Pouch: <left> / <middle> / <right>` (the default frequency keeping the
plain name), proved by opening a pouch on a non-default frequency in game and
asserting the parsed `ctl screen` title, with the default pouch as the
differential. The chest title needs no further work; the owner stays in the
`/enderstorage info` readout only.

## The pouch menu title names the frequency (2026-12-17, pin `7ec3f5b`, 0.2.14)

**Gate first (logged before any edit):**
`ports/_shared/evidence/enderstorage/topup-pouch-title/gate1-licence.log`,
`gate2-dispatch.log`, `gate3-merge-state.log`, `gate4-manifest-package.log`,
`gate5-route.log`, `gate6-title-surface.log`.
Licence `MIT` exit 0 (`enderstorage: MIT  status=ported -> dispatchable`);
dispatch OURS-on-main exit 0 (`registry -> OURS on main (status=ported): publish an
Update, never an Add`). Merge state quoted from `gh` (before any PR action): open
`enderstorage` PR **#2705 `Update enderstorage 0.2.13`** (`mergedAt` null), main
entry head **0.2.12**, so **0.2.13 is used by the open PR and 0.2.14 is unused**.
Manifest at gate time 0.2.13 / `[native] horizon = 7ec3f5b46c…` (no recut); the
delivered package was 76,982 B / `703fdba6…`.

**The title surface (GREEN, re-derived at the pin).** Unlike the chest (whose
title rides the container's custom name), the pouch opens a **server-built**
menu, and `open_menu` takes the title as its own argument: `fn open_menu(&mut
self, uuid: u128, rows: u8, title: Text, items: Vec<Option<ItemStack>>, replace:
MenuReplace)` (`crates/horizon-mod-vocab/src/host/menus.rs:9-33`, "Opens a chest
menu of `rows` rows (1 to 6) titled `title` for the player"). `Text::literal(value:
impl Into<String>)` is at `crates/horizon-mod-vocab/src/text/mod.rs:220`, and the
port's call site passed the fixed `Text::literal("Ender Pouch")`
(`src/support.rs:1097-1105`). So the frequency is expressible directly with no
new hook and no change to the menu's slots.

**TDD red first:** `pouch-title/red-unit.log` - E0425 `pouch_menu_title` not
found, EXIT:101. Green `pouch-title/unit2.log`, **71 passed** (70 before + 1:
the pouch title is the frequency unless it is the default).

**Implementation:** `runtime::pouch_menu_title(frequency)` returns the plain
`Ender Pouch` for the default three whites and `Ender Pouch: <colours>`
otherwise (the colours-only rule the chest title uses; the owner is not in the
title, it stays in `/enderstorage info`), sharing the default check with
`menu_name` through a private `is_default_colours`; `support::Pouch::use_item`
passes it to `open_menu`. Version 0.2.13 -> 0.2.14; package rebuilt twice
`CMP_IDENTICAL`: **77,209 B**, sha256
`44b6584ab044a5d61e35a12cc1232523b34fb16c19608aef9578f14704adcce1` (25 entries),
`check` EXIT:0, `fits` 7ec3f5b made-for EXIT:0.

**In-game proof (hosted Tier G primary, GH backend, `gh-slice.sh`):** final run
**49948012819** on `test/github-actions-enderstorage` @ `a7302ed1b3f5…`,
conclusion **success** (`ROUTE_DECISION backend=github kind=full`, GH core 85%).
The title legs (quoted from `e2e-human.log`):

```
  default pouch title: Ender Pouch
  blue pouch title: Ender Pouch: blue / blue / blue
```

and the chest title legs on the same run:

```
  default title: Ender Chest
  cyan title: Ender Chest: cyan / cyan / cyan
```

- Default leg `PASS` + `EXIT:0` (`e2e-human.log`); inverted SELFTEST
  `FAIL: expected an empty container at 4,64,0; got [{"count":5,"item":"minecraft:diamond"}]`
  + `EXIT:1` (`e2e-selftest.log`).
- Ladder in the same run: fmt EXIT:0, unit EXIT:0 (**71 passed**), clippy
  EXIT:0, prepare EXIT:0, native-build EXIT:0.
- Control/dialect secondary scripts are not run by the hosted entry template
  (`secondary_not_run_hosted: e2e-control.sh e2e-dialect.sh`).

| pouch menu title family | result |
|---|---|
| default frequency: the title is the plain item name | tested (`default pouch title: Ender Pouch`) |
| non-default frequency: the title names the three colours | tested (`blue pouch title: Ender Pouch: blue / blue / blue`) |
| the titled menu is still the 27-slot server-built menu | tested (27 slots in the same reply) |
| the chest title rule is unchanged | tested (same run: `cyan title: Ender Chest: cyan / cyan / cyan`) |
| screenshot of the blue pouch menu read-open | tested (2 frames read-open, sha256 `ef66f0dc…`/`3a4829dc…`, verdicts recorded, PNGs deleted) |

**Ladder (final bytes):** hosted run 49948012819 above; package 77,209 B sha256
`44b6584a…` (rebuilt from the final tree after a README edit, twice
`CMP_IDENTICAL`; the hosted branch carried the same `src`), `verify-sdk-package.py
enderstorage` 1/1 EXIT:0; `check-slice.py enderstorage --strict` problems=0
EXIT:0; `check-e2e-logs.py enderstorage --strict` EXIT:0. Evidence:
`ports/_shared/evidence/enderstorage/topup-pouch-title/` + `pouch-title/`, the
mirrored run `ports/_shared/evidence/github-actions-probes/enderstorage/run-49948012819/`
and the shot verdict `ports/_shared/evidence/enderstorage/shots-49948012819/shot-verdict.txt`.

Visual: screenshots read-open 2 frame(s), sha256 ef66f0dc8c1b8d85ea161d71310ef1ba95893871cd9e1d0aa22e52f6faee2346, 3a4829dc2e0a602ca0d2fd54233d73c34298977af96b8ba05a21fe5768fcb080, verdict recorded, PNGs deleted

CI: backend=github (ROUTE_DECISION backend=github kind=full); single backend: no other backend tried

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

## Next slice

The pouch title on an **owned** frequency: `pouch_menu_title` (like the chest's
`menu_name`) names only the colours, so an owned white/white/white pouch shows
the plain `Ender Pouch` while it lists the owned store, and an owned non-default
one looks identical to the public pouch of the same colours. Gate first on a
readable owner in the title (`Text` has no parsed owner field) and prove it in
game with two pouches on the same colours, one owned and one public, asserting
the parsed `ctl screen` titles differ (or record that the pin cannot express it
and keep the info readout as the only owner surface).

## The owned pouch title names the owner (2026-12-17, pin `7ec3f5b`, 0.2.15)

**Gate first (logged before any edit):**
`ports/_shared/evidence/enderstorage/topup-owned-pouch-title/gate1-licence.log`,
`gate2-dispatch.log`, `gate3-merge-state.log`, `gate4-manifest-package.log`,
`gate5-route.log`, `gate6-title-surface.log`. Licence `MIT` exit 0
(`enderstorage: MIT  status=ported -> dispatchable`); dispatch OURS-on-main exit 0
(`registry -> OURS on main (status=ported): publish an Update, never an Add`). Merge
state quoted from `gh` before any PR action: open `enderstorage` PR **#2705
`Update enderstorage 0.2.14`** (`mergedAt` null, head `submit/enderstorage-0.2.13`),
main entry head **0.2.12**, so 0.2.13/0.2.14 ride the open PR and **0.2.15 was
unused**. Manifest at gate time 0.2.14 / `[native] horizon = 7ec3f5b46c…` (no
recut); delivered package 77,209 B / `44b6584a…`, `check` EXIT:0. Route
(`gh-slice.sh route … --kind full --dry-run`): `ROUTE_BACKEND=github` (queue order
GitHub -> Cloudflare -> CircleCI, GH core healthy).

**The title gate (GREEN as literal text, no structured owner).** `Text` has no
owner field: `TextContent` is literal/translate-style content only
(`crates/horizon-mod-vocab/src/text/mod.rs:24`), and `Text::literal(impl
Into<String>)` (same file:220) carries any string, which the e2e parses as
`[.title[].text] | join("")`. `open_menu(uuid, rows, title: Text, …)`
(`crates/horizon-mod-vocab/src/host/menus.rs:9-33`) takes the title per open, and
`Frequency::label()` already renders the owner as 32 hex digits for
`/enderstorage info`. So the owner is expressible in the title as text; the
recorded deviation stands that only the uuid is carried (no `ownerName`, notes
gap 3), never a player-name lookup.

**TDD red first:** `owned-pouch-title/red-unit.log` - the new test
`the_pouch_title_names_the_owner_so_owned_and_public_differ` failed on the
current colours-only rule: left `"Ender Pouch"`, right `"Ender Pouch: white /
white / white (owner 92e6929a…)"`; **71 passed, 1 failed**, EXIT:101. Green
`owned-pouch-title/unit2.log`, **72 passed** (71 before + 1), EXIT:0; `fmt2.log`
EXIT:0 and `clippy2.log` EXIT:0.

**Implementation:** `runtime::pouch_menu_title` keeps the plain `Ender Pouch`
only for the public default frequency (`Frequency::DEFAULT`, i.e. three whites
*and* no owner) and otherwise passes `Frequency::label()` - the colours, plus
`(owner <uuid>)` for a personal frequency. A public non-default pouch keeps its
0.2.14 title exactly; an owned white pouch no longer shows the plain name and an
owned non-default pouch is no longer identical to the public one of the same
colours. `menu_name` (the chest) is untouched: the chest title stays
colours-only and the owner stays in the info readout there. `tools/e2e.sh`
asserts the owned/public title pair in the existing owned-pouch leg and takes
one screenshot of the owned menu; manifest/Cargo version 0.2.15; README says the
personal pouch title names its owner.

**In-game proof (hosted Tier G primary, GH backend, `gh-slice.sh`):** final run
**49954993904** on `AdLf0208/ender_storage_1_8` branch
`test/github-actions-enderstorage` @ `e90e5d02acbc…`, conclusion **success**
(`ROUTE_DECISION backend=github kind=full`, GH core 92%). Quoted from
`e2e-human.log`:

```
  owned pouch title: Ender Pouch: white / white / white (owner 0a1abf5eddd035bab43e8340dadc7231)
  public pouch title: Ender Pouch
  default pouch title: Ender Pouch
  blue pouch title: Ender Pouch: blue / blue / blue
```

The owned pouch (sneak-bound to the owned white chest, listing its 7 iron
ingots) and the fresh public pouch on the same white colours now read different
titles; the public default and blue pouch titles are unchanged from 0.2.14.

- Default leg `PASS` + `EXIT:0` (`e2e-human.log`); inverted SELFTEST
  `FAIL: expected an empty container at 4,64,0; got [{"count":5,"item":"minecraft:diamond"}]`
  + `EXIT:1` (`e2e-selftest.log`).
- Ladder in the same run: fmt EXIT:0, unit EXIT:0 (**72 passed**), clippy
  EXIT:0, prepare EXIT:0, native-build EXIT:0.
- Control/dialect secondary scripts are not run by the hosted entry template
  (`secondary_not_run_hosted: e2e-control.sh e2e-dialect.sh`).

| owned pouch title family | result |
|---|---|
| owned pouch on white/white/white: title names the owner, not the plain name | tested (`Ender Pouch: white / white / white (owner 0a1abf5e…)`) |
| public pouch on the same colours: title stays plain | tested (`public pouch title: Ender Pouch`) |
| owned and public titles differ (same colours) | tested (the two quoted lines above must differ) |
| public non-default pouch title unchanged from 0.2.14 | tested (`blue pouch title: Ender Pouch: blue / blue / blue`) |
| chest title rule unchanged (colours only, owner in info) | not changed by this slice; the chest legs stay green in the same run |
| screenshot of the owned pouch menu read-open | tested (3 frames read-open this run, hashes below, verdicts recorded, PNGs deleted) |

**Ladder (final bytes):** hosted run 49954993904 above; package rebuilt twice
locally byte-identical (`CMP_IDENTICAL`, `owned-pouch-title/build1.log`,
`build2.log`), `cargo horizon-mod check` EXIT:0 at 7ec3f5b
(`package-check-fits.log`), `fits --build 7ec3f5b…` EXIT:0 (`7ec3f5b  made
for`). Gates on final bytes: `check-slice.py enderstorage --strict` problems=0
EXIT:0; `check-e2e-logs.py enderstorage --strict` logs=67 ok=67 EXIT:0;
`check-skills.py --notes ports/enderstorage --strict` PASS; `--vision` and `--ci`
on this section and the report PASS; `verify-sdk-package.py enderstorage` 1/1
EXIT:0.

Package 0.2.15: **77,459 B**, SHA-256
`66ec0d53389cfc3f13cfa8b010cc3cddb77672c3f739079417897b6f5becd8d7`, 25
entries, no packed `Cargo.lock`.

Visual: screenshots read-open 3 frame(s), sha256 7ef1686a01484716b7ce30e119484e20cb9c633f333e67f53e201afcfedd9b52, 50b54424be1c16b2f450db29037be536bc1b8a3bf402e9cb2186bb24244cbf69, 98e6d6c27efde819fa75e855ccba627a2e6dd219b742e78fb54ac324bd44beb8, verdict recorded, PNGs deleted

CI: backend=github (ROUTE_DECISION backend=github kind=full); single backend: no other backend tried

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

## Next slice

The chest title's owner: `menu_name` (the container's custom name) still names
colours only, so an owned chest looks like a public chest of the same colours in
its menu title, while `/enderstorage info` names the owner. Gate first on the
same title surface (the container name is a `Text`/string set through
`block_entity_set_name`, proven at 0.2.13) and prove it in game with an owned and
a public chest on the same colours, asserting the parsed `ctl screen` titles
differ (the pouch rule just proven as the pattern), or record that the pin
cannot express it. The dye pads and grid crafting are re-gated at the next pin
before other work.

## The chest menu title names the owner (2026-12-17, pin `7ec3f5b`, 0.2.16)

**Gate first (logged before any edit):**
`ports/_shared/evidence/enderstorage/topup-chest-owner-title/gate1-licence.log`,
`gate2-dispatch.log`, `gate3-merge-state.log`, `gate4-manifest-package.log`,
`gate5-route.log`, `gate6-title-surface.log`, `gate7-regate-dyepads-grid.log`.
Licence `MIT` exit 0 (`enderstorage: MIT  status=ported -> dispatchable`);
dispatch OURS-on-main exit 0 (`registry -> OURS on main (status=ported): publish an Update, never an Add`).
Merge state quoted from `gh` before any PR action: open `enderstorage` PR
**#2705 `Update enderstorage 0.2.15`** (`mergedAt` null, head
`submit/enderstorage-0.2.13`), main entry head **0.2.12**, so 0.2.13-0.2.15 ride
the open PR and **0.2.16 was unused**. Manifest at gate time 0.2.15 /
`[native] horizon = 7ec3f5b46c...` (no recut); delivered package 77,459 B /
`66ec0d53...`, `check` EXIT:0. Route (`gh-slice.sh route ... --dry-run`):
`ROUTE_BACKEND=github` (queue order GitHub -> Cloudflare -> CircleCI; GH core
86%).

**The title gate (GREEN).** The chest title is the container's custom name
(`BaseContainerBlockEntity.getName`, proven at 0.2.13), and that name is plain
text: `block_entity_set_name(BlockEntityRef, Option<&str>)`
(`horizon-mod-vocab/src/host/block_entities.rs:146`) with `block_entity_name`
(`:69`) reading it back. `Frequency::label()` already renders the owner as 32
hex digits for `/enderstorage info` and the 0.2.15 pouch title, so the owner is
expressible in the chest title the same way; no structured owner field exists
and none is needed. The 0.2.15 pouch rule is the pattern.

**Re-gate of the blocked families at this pin** (re-derived, not copied;
`gate7-regate-dyepads-grid.log`): dye pads stay
`blocked(dye-pad-subhit-region)` (`BlockHit` is `{point, face, inside}` only,
`horizon-mod-vocab/src/block/types.rs:320`; 0 retrace/sub-hit matches in the
vocab source) and grid crafting stays `blocked(no-grid-in-prepare_item_craft)`
(`PrepareItemCraftEvent` carries `player`/`name`/`pos` only).

**TDD red first:** `topup-chest-owner-title/red-unit.log` - the new test
`the_chest_title_names_the_owner_so_owned_and_public_differ` failed on the
current colours-only rule (left `None`, right `Some("Ender Chest: white /
white / white (owner 92e6929a...)")`); **72 passed, 1 failed**, EXIT:101.
Green `unit.log`, **73 passed** (72 before + 1), EXIT:0; `fmt.log` EXIT:0 and
`clippy.log` EXIT:0.

**Implementation:** `runtime::menu_name` keeps the plain block name only for the
public default frequency (`Frequency::DEFAULT`, i.e. three whites *and* no
owner) and otherwise names `Frequency::label()` - the colours, plus
`(owner <uuid>)` for a personal frequency - the same rule `pouch_menu_title`
uses (0.2.15). A public non-default chest keeps its 0.2.13 title exactly; an
owned white chest no longer shows the plain name and an owned non-default
chest is no longer identical to the public one of the same colours. The
now-unused `is_default_colours` helper is gone. `tools/e2e.sh` asserts the
owned/public chest title pair (owned chest 24,64,0; the public 10,64,0 chest
re-coloured back to white) and takes one screenshot of the owned menu;
manifest/Cargo version 0.2.16; README says the personal chest title names its
owner too.

**In-game proof (hosted Tier G primary, GH backend, `gh-slice.sh`):** final run
**49994420488** on `AdLf0208/ender_storage_1_8` branch
`test/github-actions-enderstorage` @ `0e4ffbafa0d9...`, conclusion **success**
(`ROUTE_DECISION backend=github kind=full`, GH core 94%). Quoted from
`e2e-human.log`:

```
  default title: Ender Chest
  cyan title: Ender Chest: cyan / cyan / cyan
  owned chest title: Ender Chest: white / white / white (owner 8244e30a16743f1c84cbc4900f1afac5)
  public chest title: Ender Chest
```

- Default leg `PASS` + `EXIT:0` (`e2e-human.log`); inverted SELFTEST
  `FAIL: (selftest, must fail) expected an empty container at 4,64,0; got [{"count":5,"item":"minecraft:diamond"}]`
  + `EXIT:1` (`e2e-selftest.log`).
- Ladder in the same run: fmt EXIT:0, unit EXIT:0 (**73 passed**), clippy
  EXIT:0, prepare EXIT:0, native-build EXIT:0.
- Three earlier runs of this branch were red, each a harness fact now fixed
  (never a port behaviour): **49965356736** (the public chest at 0,64,0 sits on
  the End exit portal's column and the interact read the win screen; the leg
  now uses the proven 10,64,0 chest), **49970080889** (the break reply
  attributes new item entities by numeric item id and `items_before` holds
  every tracked id, so a stray chest item hid the round-trip chest drop while
  old untracked stacks were attributed to it; the leg now clears ground items
  first - the anarchy-break precedent), and **49979512077** (the SELFTEST FAIL
  line lacked the template's `(selftest, must fail)` marker, so the step
  retried three times and went red although the run itself was correctly
  EXIT:1; the marker is now in the FAIL line itself).
- Control/dialect secondary scripts are not run by the hosted entry template
  (`secondary_not_run_hosted: e2e-control.sh e2e-dialect.sh`).

| chest menu title family | result |
|---|---|
| owned chest on white/white/white: title names the owner | tested (`Ender Chest: white / white / white (owner 8244e30a...)`) |
| public chest on the same colours: title stays the block's own name | tested (`public chest title: Ender Chest`) |
| owned and public titles differ (same colours) | tested (the two quoted lines above must differ) |
| public non-default chest title unchanged from 0.2.13 | tested (`cyan title: Ender Chest: cyan / cyan / cyan`) |
| default frequency title unchanged | tested (`default title: Ender Chest`) |
| screenshot of the owned chest menu read-open | tested (4 frames read-open this run, hashes below, verdicts recorded, PNGs deleted) |

**Ladder (final bytes):** hosted run 49994420488 above; package rebuilt twice
locally byte-identical (`CMP_IDENTICAL`, `build1.log`/`build2.log`),
`cargo horizon-mod check` EXIT:0 at 7ec3f5b (`package-check-fits.log`),
`fits --build 7ec3f5b...` EXIT:0 (`7ec3f5b  made for`). Gates on final bytes:
`check-slice.py enderstorage --strict` problems=0 EXIT:0;
`check-e2e-logs.py enderstorage --strict` EXIT:0; `check-skills.py --notes
ports/enderstorage --strict` PASS; `--vision` and `--ci` on this section and
the report PASS; `verify-sdk-package.py enderstorage` 1/1 EXIT:0.

Package 0.2.16: **77,499 B**, SHA-256
`b189272dffed98199699f919d6f3476342eafcfdc6223739bd13adfa8f0fad2f`, 25
entries, no packed `Cargo.lock`.

Visual: screenshots read-open 4 frame(s), sha256 6cf1e9f4473bc2ef510357b22b9d2ccf5e148ae48b53843c60b8d868617e073c, f2da617f4111cd4dd4ad42f92e6474df338edb70e2f9c0338c8d140ab91ee7b0, 7341beda6735d3dcf80c0cbc735afd64fa58495878c19e36885eae2c4ce9ce19, 7c87049b2a06be511bb07013e36e8289b8fbb3360761b0bf205ea6d978c5342e, verdict recorded, PNGs deleted

CI: backend=github (ROUTE_DECISION backend=github kind=full); single backend: no other backend tried

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

## Next slice

The dye pads and grid crafting are re-gated at the next pin before other
work (both still `blocked(...)` at 7ec3f5b: no sub-hit/retrace surface,
`PrepareItemCraftEvent` with no grid inputs). The next gateable family is the
custom chest renderer/lid (gap 5: "No custom renderer/lid"): gate first on the
pin's `block_entity_submit` render Part (present in the catalog) and whether it
receives the block entity state and a draw context it can use, then draw the
three colour bands (and the lid angle from the `open` state) for the chest.
Proof assertion, in game: place a blue chest, take the frame, and assert the
blue band pixels on the front plus a read-open verdict, with a white/default
chest and a vanilla chest as the differential; if the render Part cannot see
the block entity state, record `blocked(<symbol>)` instead.

## The chest renderer and its frequency bands (gap 5) (2026-12-17, pin `7ec3f5b`, 0.2.17)

**Gate first (logged before any edit):**
`ports/_shared/evidence/enderstorage/topup-chest-renderer/gate1-licence.log`,
`gate2-dispatch.log`, `gate3-merge-state.log`, `gate4-manifest-package.log`,
`gate5-route.log`, `gate6-render-surface.log`, `gate7-regate-dyepads-grid.log`.
Licence `MIT` exit 0 (`enderstorage: MIT  status=ported -> dispatchable`);
dispatch OURS-on-main exit 0 (`registry -> OURS on main (status=ported): publish an
Update, never an Add`). Merge state quoted from `gh` before any PR action: open
`enderstorage` PR **#2705 `Update enderstorage 0.2.16`** (`mergedAt` null, head
`submit/enderstorage-0.2.13`), main entry head **0.2.12**, so 0.2.13-0.2.16 ride
the open PR and **0.2.17 was unused**. Manifest at gate time 0.2.16 /
`[native] horizon = 7ec3f5b46c...` (no recut); delivered package 77,499 B /
`b189272d...`. Route (`gh-slice.sh route enderstorage --kind full --dry-run`):
`ROUTE_BACKEND=github` (pipeline order GitHub -> Cloudflare -> Sengi ->
Groundbox -> BuildPulse -> CircleCI; GH core 88%). The dispatched runs then
printed `ROUTE_DECISION backend=sengi kind=full
runner_label=sengi-basic-4-ubuntu-2404` (GitHub Actions workflow on Sengi
managed runners, GH primary saturated at 36 active jobs) - the 2026-12-17
concurrency-aware queue, the same GitHub workflow and mirror.

**The render gate (GREEN; `gate6-render-surface.log`).**
`BlockEntityPart::block_entity_submit(host: &dyn ClientHost, event: &mut
BlockEntitySubmitEvent)` is in the pinned SDK, and the event is
`{ pos, block, state, entity: &ModBlockEntity, draw: &mut dyn BlockEntityDrawContext }`
- the BE state and a draw context, so no `blocked(<symbol>)`. `ModBlockEntity`
derefs to its fields (`nbt`), `BlockEntityDrawContext` carries push/pop/
translate/rotate_about/scale/light/set_light/quad/cube/block/item/model_part/
text/keep/spin/still, and `BlockStatesHost::block_state_string(state)` reads the
state's `facing`/`open` (LevelHost::state_property is not reachable in this hook:
no dimension). The blockstate's `open`/`facing` are the barrel template's.

**What was measured while proving it (each fact changed the design):**

- **The chest had no visible model at all.** The blockstate points at
  `minecraft:block/ender_chest`, whose model is particle-only (no elements) -
  a chest is drawn by its block entity renderer, and this BE is the mod's, so
  nothing drew it. The renderer therefore draws the whole chest, as upstream's
  `TileEnderChestRenderer` (a `ChestRenderer` subclass) does: the vanilla
  `minecraft:chest#main` model layer (`bake_layer`) with the ender chest texture
  (`model_part(..., "entity/chest/ender", ...)`), turned about the block centre
  by `-y_rot(facing)` and with the `lid`/`lock` parts' `x_rot` from the `open`
  state - the pin's own `ChestRenderer` frame, read from
  `horizon-client-render/src/block_entity_render.rs:3373-3470` and
  `block_entity_anim.rs:103` (`chest_lid_x_rot`).
- **Vanilla sprites are named without a namespace** in this atlas
  (`block/white_wool`, `entity/chest/ender`): `minecraft:block/...` resolves
  nothing, so the first band run drew no bands at all (run 50074108572).
- **The client copy carried no block entity data.** The pin sends no tag of a
  mod block entity unless the mod answers `block_entity_update_tag`
  (`BlockEntity.getUpdateTag`): the chest's `frequency` reached the client only
  on the next block change (measured: bands white until a `setblock`, run
  50081996538). The port now answers it with the frequency string.
- **A frequency change did not reach the client either**: the queued frequency
  applies in the block entity's tick, and a raw block entity write sends
  nothing. `host.block_entity_sync(pos)` after the switch re-sends the block and
  its update tag (`Level.sendBlockUpdated`), proven by a re-colour leg: the bands
  turned red (red=3296) without any block change.

**TDD red first (hosted, the final test set):** run **50040339664** on
`test/github-actions-enderstorage` @ `fe2cfab` - unit `EXIT:101` with
`error[E0599]: no method named rgb found for enum runtime::Colour`,
`error[E0425]: cannot find function chest_render` / `state_property`,
`error[E0433]: cannot find type Face`; and the new e2e leg failed against the
0.2.16 package in the same run:
`FAIL: the blue chest's frame carries no blue band pixels (0)` + `EXIT:1` -
the leg is fail-capable against the previous package. Green: **80 passed**
(73 before + 7: the wool texture colours, the band colours of a frequency, the
state text's facing/open, the facing's model turn, the lid's 90 degrees, the
stacked band boxes, and the client tag's frequency round-trip).

**Implementation:**

- `runtime.rs`: `Colour::rgb()` (the pin's `DyeColor` diffuse colours),
  `Face` (from the `facing` property; `y_rot` south 0 / west 90 / north 180 /
  east 270), `ChestRender { bands, facing, open }`, `chest_render(frequency,
  state)`, `state_property(state, key)`, `band_box(band)` (three 2-texel wool
  stripes at y 4-10, just outside the 14-wide model) and `lid_x_rot(open)`
  (0 / −90°).
- `support.rs`: `ChestEntity`'s `BlockEntityPart::block_entity_submit` draws
  the chest model and the bands (full-bright light, restored after);
  `block_entity_update_tag` answers the frequency tag; `tick_chest` calls
  `block_entity_sync` when it applies a queued frequency.
- `tools/shot_bands.py`: the frame classifier (wool families measured against
  the vanilla textures: 256/256 of the wool, 0 of the ender chest at every
  shading) and a frame diff.
- `tools/e2e.sh`: the render leg (see below) and an `open_menu` helper.
- Manifest/Cargo version 0.2.17; README and the manifest description say the
  chest draws its bands itself.

**In-game proof (hosted Tier G primary, GH workflow on Sengi managed
runners, `gh-slice.sh`):** final run **50090078409** on
`AdLf0208/ender_storage_1_8` branch `test/github-actions-enderstorage` @
`b401fd93`, conclusion **success**. Quoted from `e2e-human.log`:

```
  band pixels: blue chest blue=6431 white=0 | white chest blue=0 | vanilla chest blue=0
  chest model teal: blue chest=12637 vanilla=3606 | lid open=19461 closed=12295
  re-coloured chest red band pixels: 3296
```

- The blue-frequency chest's frame carries 6,431 blue band pixels and no white
  ones; a white/default chest carries blue=0 (its bands are white) and a
  vanilla ender chest (the same model and texture, no mod block entity) blue=0 -
  the three-chest differential.
- The chest model itself is drawn (teal 12,637 against the vanilla chest's
  3,606; the mod's is full-bright) and the lid follows the `open` state
  (`setblock ... open=true` raises the teal count to 19,461, closing it back to
  12,295) - the block above is invisible without this renderer.
- A re-colour (`/enderstorage freq 16 64 10 red red red`) reaches the client
  copy: the bands turn red (3,296 red pixels).
- Default leg `PASS` + `EXIT:0` (`e2e-human.log`); inverted SELFTEST
  `FAIL: (selftest, must fail) expected an empty container at 4,64,0; got [{"count":5,"item":"minecraft:diamond"}]`
  + `EXIT:1` (`e2e-selftest.log`).
- Ladder in the same run: fmt EXIT:0, unit EXIT:0 (**80 passed**), clippy
  EXIT:0, native-build EXIT:0; package built twice (`BUILD1_SHA256` =
  `BUILD2_SHA256`), `check` EXIT:0, `fits` 7ec3f5b `made for` EXIT:0.

**Harness defects measured and fixed (not port bugs):**

- The 9-slot menu leg's first click was refused server-side after the previous
  menu close (the 54-slot leg already retried; the 9-slot one did not) - run
  50023122536 failed there. Both now use the bounded `open_menu` helper (aim,
  click, re-read the screen, close a late menu, retry).
- Chat text reaches into the central crop and its fade changes the frame
  between shots; the render leg now hides the HUD with F1 for its frames.
- A frame taken while freshly streamed chunks still fade in skips the block
  entity submit: the leg settles 200 ticks first.
- The port's `README.md` is rolled back to the packaged bytes: `gh-slice.sh
  prepare` carries only `Cargo.toml horizon-mod.toml src assets data tools
  .cargo` to the test branch, so the hosted-built package always packs the
  author repo's README and a locally edited one can never match it
  (`verify-sdk-package.py`'s package-vs-tree check). The current description
  is in `horizon-mod.toml` (copied and packed) and the notes; the README
  re-syncs when the author repo's docs are next updated.

| chest renderer family | result |
|---|---|
| the chest is drawn at all (its block model is empty) | tested (teal 12,637 vs the vanilla chest's 3,606) |
| the three bands are the frequency's wool colours | tested (blue chest blue=6,431, white=0) |
| a white/default chest shows no blue band | tested (blue=0) |
| a vanilla ender chest shows no band pixels | tested (blue=0) |
| the lid turns with the `open` state | tested (teal open 19,461 vs closed 12,295) |
| a re-colour reaches the client without a block change | tested (red=3,296 after `/enderstorage freq ... red red red`) |
| the tank's renderer (cauldron template) | `not ported` - unchanged, still a cauldron model |
| a frame read-open for a visual verdict | not possible for this agent (text-only model); the frames were analysed numerically and deleted - `Visual:` line below |

**Ladder (final bytes):** hosted run 50090078409 above; package deployed from
its `hmod-package` artifact: **83,408 B**, SHA-256
`4931ecea13fcb7992373b6e708b778dae768283c2687fb46d7eef66dd93e6f36` (25 entries,
no packed `Cargo.lock`; `package-deployed.txt`). Gates on final bytes:
`check-slice.py enderstorage --strict` problems=0 EXIT:0;
`check-e2e-logs.py enderstorage --strict` EXIT:0; `check-skills.py --notes
ports/enderstorage --strict` PASS; `--vision` and `--ci` on this section and
the report PASS; `verify-sdk-package.py enderstorage` 1/1 EXIT:0. Evidence:
`ports/_shared/evidence/enderstorage/topup-chest-renderer/`, the mirrored runs
`ports/_shared/evidence/github-actions-probes/enderstorage/run-50090078409/`
(the green one; earlier diagnostic runs in the same folder), and
`ports/_shared/evidence/enderstorage/shots-50090078409/` (manifest +
verdict text; PNGs deleted).

Visual: headless (the model cannot read images: the exported frames were analysed numerically against the parsed assertions, not viewed), no frames viewed, no visual claim

CI: backend=github (ROUTE_DECISION backend=sengi kind=full runner_label=sengi-basic-4-ubuntu-2404; the GitHub Actions workflow on Sengi managed runners, GH primary saturated at 36 active jobs); single backend: no other backend tried

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

## Next slice

The tank's renderer (gap 5, tank half): the tank is still a cauldron template
model with no frequency visible, and `TankEntity` has no `block_entity_submit`.
Gate first on the same Part surface for the tank's block entity (it exists),
then draw the tank's three colour bands (and its fluid level from the tank's
declared `fluids` compound) with the same wool-family proof: a blue tank frame
carrying blue band pixels, a white/default tank and a vanilla cauldron as the
differentials. Also open: the `open` state of the chest never flips in game
(the engine's opener counter matches vanilla barrel/lid/shulker names only,
`horizon-client/src/game/blocks/block_entity_anims.rs`), so the lid animation is
static in practice; a `block_entity_client_tick`-driven lid or an opener route
would be its own gate.

## The tank renderer and its fluid level (0.2.18, 2026-12-17, pin `7ec3f5b`)

**Gate first (GREEN).** `TankEntity` is a `BlockEntityPart` (`support.rs:1132`,
registered at `:915`) and the pin's `BlockEntityPart::block_entity_submit`
receives the same `BlockEntitySubmitEvent { pos, block, state, entity, draw }`
the chest renderer proved at 0.2.17 (`mod_api_generated.rs:10624`); `draw` has
`cube` (`host/draw.rs:450`) and `fluid_box` (`:587`), and
`block_entity_update_tag` (`:10571`) is a Part method too. The jar was re-read
at the gate (`gate7-jar-upstream.log`): `RenderTileEnderTank` draws the tank
model and valve, three wool-coloured buttons (the frequency's `EnumColour`
wool metas) and the synced fluid (`EnderTankState.c_liquid` -> `renderFluid`),
so frequency + fluid level is the readout to draw. The tank's block model is
the cauldron template (`assets/enderstorage/blockstates/ender_tank.json`), so
this renderer adds to a model that already draws, unlike the chest's empty one.

**TDD red first (hosted):** run 50102305082 @ `1547592` - unit `EXIT:101`
with `E0425: cannot find function tank_render/tank_band_box/tank_fluid_box`
(`struct TankRender` unknown), and the new e2e leg failed against the 0.2.17
package (`FAIL: 8,000 mB drew no fluid pixels (0)` + `EXIT:1`). Green:
**84 passed** (80 before + 4: the rings' colours, the level's share of the
capacity, the rings' boxes, the fluid box rising with the level).

**Implementation:**

- `runtime.rs`: `TankRender { bands, level }`, `tank_render(frequency, amount)`
  (clamped to `TANK_CAPACITY`), `tank_band_box(band)` (three 2-texel rings from
  y 5 to 13 with a texel between them, just outside the cauldron's 16-wide
  walls) and `tank_fluid_box(level)` (the bowl's 2..14 interior from just above
  the y-4 floor towards the rim; None at level 0).
- `support.rs`: `TankEntity::block_entity_update_tag` -> `update_tank_tag`
  (frequency + the `fluids` compound, the shape the client's `read_be_tank`
  reads), `TankEntity::block_entity_submit` -> `submit_tank` (three wool rings
  with `cube` - side faces only, a top face would plate over the bowl - and
  `fluid_box` of the declared tank at the level), and `tick_tank` calls
  `block_entity_sync` when the switch or the merge changed what the client
  should draw (not on the first tick after a chunk load: the chunk send
  carried the tag).
- Manifest/Cargo version 0.2.18; the manifest description now says the tank
  draws its rings and level.

**In-game proof (hosted Tier G primary, GH workflow, `gh-slice.sh`):** final
run **50118841847** on `AdLf0208/ender_storage_1_8` branch
`test/github-actions-enderstorage` @ `2ea7161e`, conclusion **success**.
Quoted from `e2e-human.log`:

```
  band pixels: blue tank blue=12534 | white tank blue=0 | vanilla cauldron blue=0
  water pixels: empty=0 8,000 mB=2816 full=5077
```

- The blue tank carries 12,534 blue ring pixels; the white/default tank
  (white rings) and a vanilla cauldron carry none - the three-block
  differential.
- The water pixels come from the declared `fluids` compound through the
  update tag: none while empty, 2,816 at 8,000 mB and 5,077 at 16,000 mB
  (the level rises with the amount), and the parsed `info` readback agrees
  (`minecraft:water 8000 mB` / `16000 mB`).
- Default leg `PASS` + `EXIT:0`; inverted SELFTEST
  `FAIL: (selftest, must fail) expected an empty container at 4,64,0; got
  [{"count":5,"item":"minecraft:diamond"}]` + `EXIT:1`.

**Harness defects measured and fixed (not port bugs):**

- The first tank frames stood among the earlier chests: a distant blue chest
  put 575 blue pixels into the blue tank's frame (run 50102305082), so the
  band differential was not fail-capable. The leg now stands at the arena's
  north edge (background floor + void), and the negative-control thresholds
  are a fraction of the positive control (the chest leg measured 32 dark-sky
  pixels at one camera angle in run 50108948226 and failed its old `<= 10`).
- A standing view cannot see into the cauldron: the fluid frames are taken
  from a glass platform above the tank.
- Run 50115392411 was e2e-green but clippy-red (`unused_assignments` on the
  resync flag); it is a `let resync;` now.

| tank renderer family | result |
|---|---|
| the tank's frequency is visible as three wool rings | tested (blue tank blue=12,534) |
| a white/default tank shows no blue ring | tested (blue=0) |
| a vanilla cauldron shows no ring pixels | tested (blue=0) |
| the fluid level follows the declared `fluids` compound | tested (empty=0, 8,000 mB=2,816, full=5,077) |
| the level readback through `/enderstorage info` | tested (`minecraft:water 8000 mB` / `16000 mB`) |
| a non-water/lava fluid's level | drawn only when `fluid_box` supports it (`UnsupportedFluid` draws nothing; the rings still show) - recorded simplification |
| the input/output dial and redstone control | `not ported` - gap 5 remainder |
| a frame read-open for a visual verdict | not possible for this agent (text-only model); the frames were analysed numerically and deleted - `Visual:` line below |

**Ladder (final bytes):** hosted run 50118841847 above - fmt EXIT:0, unit
EXIT:0 (84 passed), clippy EXIT:0, native-build EXIT:0; package built x2
byte-identical (`BUILD1_SHA256` = `BUILD2_SHA256`), `check` EXIT:0, `fits`
`7ec3f5b  made for` EXIT:0. Package deployed from its `hmod-package`
artifact: **85,536 B**, SHA-256
`7eb42cd8910e9770a17110dd0f89fc51c05e4415ad33441d5129dced32860565` (no packed
`Cargo.lock`; `package-deployed.txt`).

Final gates on the final bytes: `check-slice.py enderstorage --strict`
problems=0 EXIT:0; `check-e2e-logs.py enderstorage --strict` logs=69 ok=69
EXIT:0; `check-skills.py --notes ports/enderstorage --strict` PASS EXIT:0;
`--vision` and `--ci` on this section and the report PASS EXIT:0;
`verify-sdk-package.py enderstorage` 1/1 EXIT:0.

Visual: headless (the model cannot read images: the exported frames were analysed numerically against the parsed assertions, not viewed), no frames viewed, no visual claim

CI: backend=github (ROUTE_DECISION backend=github kind=full runner_label=ubuntu-24.04); single backend: no other backend tried

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

## Next slice

The tank's input/output dial and redstone control (gap 5's remainder): the
tank declares one 16-bucket tank on every face with both input and output, and
the pin has `level_best_neighbor_signal` (`host/levels.rs:615`), so gate first
on a redstone-signal read inside the tank's tick, then make a powered tank
refuse bucket fills/drains (upstream's redstone control) and prove it in game
with a lever on/off differential on the same bucket click. The chest lid is
static in practice (the engine's opener counter matches vanilla barrel/lid/
shulker names only) - a `block_entity_client_tick`-driven lid stays its own
gate. The three dye pads and grid crafting remain `blocked(...)` at this pin.

## The tank's redstone control and dial (gap 5 remainder) (2026-12-17, pin `7ec3f5b`, 0.2.19)

**Gate first (logged before any edit):**
`ports/_shared/evidence/enderstorage/topup-tank-redstone/gate1-licence.log`,
`gate2-dispatch.log`, `gate2b-precheck.log`, `gate3-merge-state.log`,
`gate4-manifest-package.log`, `gate5-route.log`, `gate6-redstone-surface.log`,
`gate7-jar-upstream.log`. Licence `MIT` exit 0 (`enderstorage: MIT  status=ported ->
dispatchable`); dispatch OURS-on-main exit 0 (`registry -> OURS on main (status=ported):
publish an Update, never an Add`); `precheck-mod.py` exit 3 by design (already ported,
continue it). Merge state quoted from `gh` before any PR action: no action taken on PR
**#2733 `Update enderstorage 0.2.18`** (`state OPEN`, `mergedAt` null); main entry head
**0.2.17** (PR #2705 merged 2026-12-17T19:01:16Z), so **0.2.19 is unused**. Manifest at
gate time 0.2.18 / `[native] horizon = 7ec3f5b46c...` (no recut); delivered package
85,536 B / `7eb42cd8...`, 25 entries. Route (`gh-slice.sh route ... --dry-run`):
`ROUTE_BACKEND=github` (GH queued at the 20-job cap, every other backend ineligible or at
capacity; GH core 99%).

**The redstone surface (GREEN, `gate6-redstone-surface.log`).** `BlockEntityTickEvent { reply,
pos, entity }` reaches `TankEntity::block_entity_tick(host: &mut dyn ServerHost, ...)`, and
the `Host` trait has both `level_best_neighbor_signal` (`horizon-mod-vocab/src/host/levels.rs:615`,
`SignalGetter.getBestNeighborSignal`) and `level_has_neighbor_signal` (`:620`, the exact
`Level.hasNeighborSignal` upstream calls), reachable as `LevelRef::best_neighbor_signal` /
`has_neighbor_signal` through `host.level(host.dimension())`. No blocked symbol.

**Upstream re-derived (jar `javap`, `gate7-jar-upstream.log`): the "input/output dial" is the
redstone dial, and the redstone control ejects, it does not refuse.** `TileEnderTank$PressureState.update`
sets `a_pressure = level.hasNeighborSignal(pos) != invert_redstone`; `TileEnderTank.tick`
calls `ejectLiquid()` while `a_pressure` is on (server side), which for each of the six
directions drains 100 mB from the shared `EnderLiquidStorage`, fills the neighbour
`IFluidHandler` and drains what it filled; `TileEnderTank.activate` calls
`PressureState.invert()` for sub-hit 4 (the DIAL shape) and otherwise
`FluidUtil.interactWithFluidHandler`; `invert_redstone` is saved in the block entity NBT.
The fluid capability is the shared storage on every face, fill and drain, and no class
gates it on pressure - so a powered tank never "refuses buckets"; the earlier slice-source
wording is corrected here. `rotation` 0-3 is only the model orientation (set by structure
rotation). This port already declares the one 16-bucket tank on every face as input and
output (`tanks()`), which is unchanged.

**TDD red first (hosted):** run **50147423505** on
`test/github-actions-enderstorage` (routed to Groundbox managed runners by capacity;
`ROUTE_DECISION backend=groundbox kind=full runner_label=groundbox-2vcpu-ubuntu-2404`):
unit `EXIT:101` with **17 `E0425` errors** for `EJECT_PER_TICK`, `tank_pressure`,
`eject_amount`, `dial_action`, `dial_label` (`unit.log`). An earlier run 50145155472 was
fmt-only (`EXIT:1` on style, no test evidence) and is kept as such. Green: **87 passed**
(84 before + 3: the pressure rule, the eject amount, the dial gesture and label).

**Implementation:**

- `runtime.rs`: `EJECT_PER_TICK` (100, upstream's per-direction drain), `tank_pressure(signal,
  invert)` (`(signal > 0) != invert`), `eject_amount(tank, room)` (the cap, the contents and the
  room, whichever is smallest), `dial_action(empty_hand, sneaking)` and `dial_label(invert)`.
- `support.rs`: `be_invert`/`set_be_invert` on the tank compound under upstream's
  `invert_redstone` key; `tick_tank` reads `best_neighbor_signal` at its own position and,
  while pressed, `eject_to_neighbours` pushes up to 100 mB per direction into each adjacent
  `horizon:fluids` handler (insert in a transaction, then take the accepted amount from the
  store) and re-writes the mirror and its snapshot so the eject is never merged twice;
  `dial_click` toggles the flag on a sneaking empty-hand click (upstream's sub-hit 4 is
  `blocked(selection-subhit-region)`) with the action-bar label; `/enderstorage info` now
  prints `signal <n>, pressure <on|off>, dial <normal|inverted>` for a tank.
- `tools/e2e.sh`: the lever eject differential, the same bucket fill under powered and
  unpowered tanks, and the dial flip (all from the tail `## Next slice`'s proof shape, with the
  upstream-corrected observable). Manifest/Cargo version 0.2.19; the manifest description
  says the tank reacts to redstone.

**In-game proof (hosted Tier G primary, GH backend, `gh-slice.sh`):** final run
**50157574996** on `AdLf0208/ender_storage_1_8` branch `test/github-actions-enderstorage`,
conclusion **success** (`ROUTE_DECISION backend=github kind=full runner_label=ubuntu-24.04`).
Quoted from `e2e-human.log`:

```
  info(26,64,10): Ender Tank: orange / orange / orange (minecraft:water 4000 mB, 4000 mB in the store, signal 0, pressure off, dial normal)
  info(27,64,10): Ender Tank: lime / lime / lime (empty 0 mB, 0 mB in the store, signal 0, pressure off, dial normal)
  lever off: the stocked tank kept its 4,000 mB and the neighbour none
  info(26,64,10): Ender Tank: orange / orange / orange (empty 0 mB, 0 mB in the store, signal 15, pressure on, dial normal)
  info(27,64,10): Ender Tank: lime / lime / lime (minecraft:water 4000 mB, 4000 mB in the store, signal 0, pressure off, dial normal)
  lever on: the tank ejected its 4,000 mB into the neighbour
  info(20,64,10): Ender Tank: pink / pink / pink (minecraft:water 1000 mB, 1000 mB in the store, signal 0, pressure off, dial normal)
  info(21,64,10): Ender Tank: purple / purple / purple (empty 0 mB, 0 mB in the store, signal 0, pressure off, dial normal)
  lever off: the bucket fill stayed in the tank
  info(30,64,10): Ender Tank: magenta / magenta / magenta (empty 0 mB, 0 mB in the store, signal 15, pressure on, dial normal)
  info(31,64,10): Ender Tank: brown / brown / brown (minecraft:water 1000 mB, 1000 mB in the store, signal 0, pressure off, dial normal)
  lever on: the same fill was ejected into the neighbour
  info(30,64,10): Ender Tank: magenta / magenta / magenta (empty 0 mB, 0 mB in the store, signal 15, pressure off, dial inverted)
  info(30,64,10): Ender Tank: magenta / magenta / magenta (minecraft:water 1000 mB, 1000 mB in the store, signal 15, pressure off, dial inverted)
  inverted: the lever ejected nothing
  info(30,64,10): Ender Tank: magenta / magenta / magenta (empty 0 mB, 0 mB in the store, signal 15, pressure on, dial normal)
  back to normal: the lever ejected again
```

- Default leg `PASS` + `EXIT:0` (`e2e-human.log`); inverted SELFTEST
  `FAIL: (selftest, must fail) expected an empty container at 4,64,0; got [{"count":5,"item":"minecraft:diamond"}]`
  + `EXIT:1` (`e2e-selftest.log`).
- Ladder in the same run: fmt EXIT:0, unit EXIT:0 (**87 passed**), clippy EXIT:0, prepare
  EXIT:0, native-build EXIT:0; package built x2 byte-identical (`BUILD1_SHA256` =
  `BUILD2_SHA256`), `check` EXIT:0, `fits` `7ec3f5b  made for` EXIT:0.
- Runs red before the green one, each kept honestly: 50145155472 fmt; 50147423505 the red
  E0425 (above); 50149567151 fmt (two hand-written lines); 50150485256 `E0308` (`u32` vs
  `i32` at the fluid-tank boundary); 50156084580 `E0308` (the closure's `Ok` type). None was
  a port-behaviour failure - each was a compile or style fix, and no run was retried blindly.
- Control/dialect secondary scripts are not run by the hosted entry template
  (`secondary_not_run_hosted: e2e-control.sh e2e-dialect.sh`).

| tank redstone family | result |
|---|---|
| lever off: no eject, the stocked tank and the neighbour keep their amounts | tested (4,000 mB kept, neighbour 0) |
| lever on: up to 100 mB/tick ejected into the adjacent tank | tested (4,000 mB moved, both sides read) |
| the same bucket fill under an unpowered tank stays there | tested (1,000 mB kept) |
| the same bucket fill under a powered tank is ejected at once | tested (tank empty, neighbour 1,000 mB) |
| the dial flips the pressure (sneak + empty hand; sub-hit 4 blocked) | tested (`pressure off, dial inverted`, nothing ejected, then back) |
| the declared tank is 16 buckets on every face, input and output | unchanged, asserted by the existing fill/drain legs |
| the dial's visual swing / the dial as a sub-hit button | `not ported` / `blocked(selection-subhit-region)` - the renderer draws the rings, not the dial |
| redstone eject into a non-tank fluid handler (pipes) | not asserted this slice; the neighbour is our own tank |

**Ladder (final bytes):** hosted run 50157574996 above; package deployed from its
`hmod-package` artifact: **88,042 B**, SHA-256
`74d95e6b1f1abc49452440e5e8f33c735d47df78473c99ec425b1347d34a76af` (25 entries, no
packed `Cargo.lock`; `package-deployed.txt`). Final gates on the final bytes:
`check-slice.py enderstorage --strict` problems=0 EXIT:0; `check-e2e-logs.py enderstorage
--strict` logs=69 ok=69 EXIT:0; `check-skills.py --notes ports/enderstorage --strict` PASS
EXIT:0; `--vision` and `--ci` on this section and the report PASS EXIT:0;
`verify-sdk-package.py enderstorage` 1/1 EXIT:0. Evidence:
`ports/_shared/evidence/enderstorage/topup-tank-redstone/`, the mirrored runs under
`ports/_shared/evidence/github-actions-probes/enderstorage/run-50.../` and the shot
verdict `ports/_shared/evidence/enderstorage/shots-50157574996/shot-verdict.txt`.

Visual: screenshots read-open 16 frame(s), sha256 049f05cf1ac893b5b73e0305b7b5e7334abf123166fa40d949f91a534556aa34, 578e73fba83c2ddc751e69e0b047165354290f38cd855f359a9a0dd483b97bbd, b5f9830e21467b6fa1846e92b9614c8635e31af011445a5f3d311130d192a801, f2d70520bcf7017f35eed4e7447b929947843d06e07e8dbeb976a6666c81e658, 67df28aaf06f2ae0b0e31660abad1d2da9cf3005f0fc8e6d3a3e2b02ba734510, b7a5cd196be4a3d954ac4b519f76b63b16b0c529058c425cb307fa5c1de47aeb, 795bcd2f1260a48184828c309c11e233e8b571877548639a5ddcbd20de713d91, d5526b99146c435feb0d57c40e130cd08fd1fb676060aa2a5e37d30a2a7e184e, 7d5d8dd14ebb25299708e8e888f1f3622e552ec3892876b13b454bfb52153ba0, 55ada88cd7406709e7a7cea741393b3a0bc056f9100fd260c57c5909880a7ded, 474bf95c4fcb14efc519b339139beccfdb65edc581160249bb4bd76596fe82f9, 9c0aae16c1b96441850a2e999789323e66b5f64df1d03756e1635995d911cb55, 87d0fce3614fa348f4b3b6fbae2cd1fa04fef9c9a15114cccd7f929d008030da, 2f13072abeea0d31bb7b48ea655d0f59bd234cf4bde6c21da3f90e80eb7dd59e, 302166b2cd061b4be8114bd6cb5c3e0643b342f80f619cfc1cfbada5ff2c27ec, ed6c922bf862f0dfc9eb65b27ea80c6ba534a9993156d9e79e22e1f6efda1aa6, verdict recorded, PNGs deleted

CI: backend=github (ROUTE_DECISION backend=github kind=full runner_label=ubuntu-24.04); single backend: no other backend tried

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

## Next slice

The tank's comparator output (`## Gaps` table row of the 0.2.18 section: the tank has no
container, unlike the chest, so nothing gives a comparator a level): gate first on the
pin's `has_analog_output` + `analog_output` block hooks
(`horizon-mod-vocab/src/hooks/analog_output.rs`, present at 7ec3f5b) and on upstream
`TileEnderTank.comparatorOutput()` (`14 * amount / capacity + 1` while non-empty, from the
jar). Proof assertion, in game: a comparator beside a tank reads `powered=false` while the
tank is empty, `powered=true` with a mid level after stocking its compound, and a higher
`power` reading at a fuller tank than at half, with a vanilla cauldron as the differential;
the chest keeps its container-provided comparator. The dye pads and grid crafting are
re-gated at the next pin before other work, as a `blocked(...)` slice is re-checked at
every pin.

## The tank's comparator output (2026-12-18, pin `7ec3f5b`, 0.2.20)

**Gate first (logged before any edit):**
`ports/_shared/evidence/enderstorage/topup-tank-comparator/gate1-licence.log`,
`gate2-dispatch.log`, `gate3-merge-state.log`, `gate4-manifest-package.log`,
`gate5-route.log`, `gate6-analog-surface.log`, `gate7-jar-upstream.log`.
Licence `MIT` exit 0 (`enderstorage: MIT  status=ported -> dispatchable`);
dispatch OURS-on-main exit 0 (`registry -> OURS on main (status=ported): publish an
Update, never an Add`). Merge state quoted from `gh` before any PR action: no action
on PR **#2733** `Update enderstorage 0.2.19` (`state OPEN`, `mergedAt` null); main
entry head **0.2.17** (PR #2705 merged 2026-12-17T19:01:16Z), so **0.2.20 was
unused**. Manifest at gate time 0.2.19 / `[native] horizon = 7ec3f5b46c...` (no
recut); delivered package 88,042 B / `74d95e6b...`, 25 entries. Route
(`gh-slice.sh route ... --dry-run`): `ROUTE_BACKEND=github` (GH queued at the
20-job cap; every other backend ineligible or at capacity; GH core 94%); the
dispatches then printed `ROUTE_DECISION backend=github kind=full
runner_label=ubuntu-24.04`.

**The analog surface (GREEN, `gate6-analog-surface.log`).** At 7ec3f5b
`has_analog_output` and `analog_output` are `BlockPart` methods
(`HasAnalogOutputEvent { state, output: bool }`,
`AnalogOutputEvent { dimension, pos, state, face, output: i32 }`,
`horizon-mod-vocab/src/hooks/{has_analog_output,analog_output}.rs`), and
`LevelRef::update_neighbors(host, pos, state, NeighbourUpdate::OutputSignal)`
exists (`host/levels.rs:1901`; `NeighbourUpdate` re-exported) - the documented way
to tell comparators when the answer changes without a state change. No blocked
symbol.

**Upstream re-derived (jar `javap`, `gate7-jar-upstream.log`).**
`BlockEnderStorage.hasAnalogOutputSignal` returns true for every ender storage
block and `getAnalogOutputSignal` routes to `TileFrequencyOwner.comparatorOutput()`:
the chest's override is `ItemHandlerHelper.calcRedstoneFromInventory` (the vanilla
container formula the chest's container already gives for free), and
`TileEnderTank.comparatorOutput` is `14 * amount / capacity + (amount > 0 ? 1 : 0)`
over the shared `EnderLiquidStorage` - 0 empty, 1 at one millibucket, 8 at half,
15 at full (never 16).

**TDD red first (hosted):** run **50167542725** on
`test/github-actions-enderstorage` @ `c261e10`: unit `EXIT:101` with
`error[E0425]: cannot find function 'tank_comparator' in this scope` (`unit.log`);
the e2e job was skipped by the ladder gate. Green: run **50172444055** @
`3122750`, **88 passed** (87 before + 1: `a_comparator_reads_the_tank_as_upstream_does`).
One fmt-only red run is kept honestly between them: **50169978005** (`EXIT:1`, a
single join of the eject condition onto one line, `fmt.log`; no test evidence).

**Implementation:**

- `runtime.rs`: `tank_comparator(&Tank)` - upstream's
  `14 * amount / capacity + 1` while non-empty, 0 when empty.
- `support.rs`: `TankPart` implements `BlockPart::has_analog_output` (true - the
  Part is only on the tank block) and `BlockPart::analog_output` (the value for
  `event.pos` from `Core.tank_analog`, keyed by dimension + position, because a
  `LevelHost` cannot read a block entity). `tick_tank` publishes the value of the
  tank it leaves after the merge and after any eject; when the value changes it
  calls `level.update_neighbors(..., NeighbourUpdate::OutputSignal)` so the
  comparators re-read it (vanilla's `Level.updateNeighbourForOutputSignal`).
  The map is cleared with the world in `close_world`.
- Manifest/Cargo version 0.2.20; the manifest description says a comparator beside
  the tank reads its fill level. No publishing in this slice (PR #2733 untouched).

**In-game proof (hosted Tier G primary, GH backend, `gh-slice.sh`):** final run
**50172444055** on `AdLf0208/ender_storage_1_8` branch
`test/github-actions-enderstorage` @ `3122750`, conclusion **success**
(`ROUTE_DECISION backend=github kind=full runner_label=ubuntu-24.04`). Quoted from
`e2e-human.log`:

```
  comparator: {"block":"minecraft:comparator","loaded":true,"pos":[11,64,20],"state":"minecraft:comparator[facing=east,mode=compare,powered=false]"}
  comparator output on the wire: 0 (want 0)
  empty: the comparator is unpowered
  info(12,64,20): Ender Tank: green / green / green (minecraft:water 4000 mB, 4000 mB in the store, signal 0, pressure off, dial normal)
  comparator: {"block":"minecraft:comparator","loaded":true,"pos":[11,64,20],"state":"minecraft:comparator[facing=east,mode=compare,powered=true]"}
  comparator output on the wire: 4 (want 4)
  info(12,64,20): Ender Tank: green / green / green (minecraft:water 8000 mB, 8000 mB in the store, signal 0, pressure off, dial normal)
  comparator output on the wire: 8 (want 8)
  info(12,64,20): Ender Tank: green / green / green (minecraft:water 16000 mB, 16000 mB in the store, signal 0, pressure off, dial normal)
  comparator output on the wire: 15 (want 15)
  a fuller tank reads higher: 4,000 -> 4, 8,000 -> 8, 16,000 -> 15
  vanilla cauldron level 1 on the wire: 1 (want 1)
  vanilla cauldron level 3 on the wire: 3 (want 3)
```

- The comparator at 11,64,20 faces east: its input is the tank at 12 and its
  output feeds the wire at 10, whose `power` property is the analog value.
- Default leg `PASS` + `EXIT:0` (`e2e-human.log`); inverted SELFTEST
  `FAIL: (selftest, must fail) expected an empty container at 4,64,0; got [{"count":5,"item":"minecraft:diamond"}]`
  + `EXIT:1` (`e2e-selftest.log`).
- Ladder in the same run: fmt EXIT:0, unit EXIT:0 (**88 passed**), clippy EXIT:0,
  prepare EXIT:0, native-build EXIT:0; package built x2 byte-identical
  (`BUILD_CMP=identical`, `BUILD1_SHA256` = `BUILD2_SHA256`), `check` EXIT:0, `fits`
  `7ec3f5b  made for` EXIT:0.
- Control/dialect secondary scripts are not run by the hosted entry template
  (`secondary_not_run_hosted: e2e-control.sh e2e-dialect.sh`).

| tank comparator family | result |
|---|---|
| empty tank: comparator unpowered, wire 0 | tested (`powered=false`, `0`) |
| any fluid: comparator powered, at least 1 | tested (`powered=true`, 4 at 4,000 mB) |
| reading rises with the amount: 4 / 8 / 15 at 4,000 / 8,000 / 16,000 mB | tested (the formula's values, from the parsed info amounts) |
| a full 16-bucket tank reads 15, not 16 | tested (`15`) |
| a vanilla cauldron's comparator reads its level (1 and 3) | tested (the differential: the read path is the game's) |
| the chest keeps its container-provided comparator | unchanged (the hopper/comparator chest leg stays green in the same run) |
| comparator value of a non-water fluid | unit-tested through the same amount rule; in-game leg uses water |

**Ladder (final bytes):** hosted run 50172444055 above; package deployed from its
`hmod-package` artifact: **89,795 B**, SHA-256
`f9dcfb546c685d3950739a7f95dd052290e6243359f9570d951f430722b6cb88` (25 entries, no
packed `Cargo.lock`; `package-deployed.txt`). Final gates on the final bytes:
`check-slice.py enderstorage --strict` problems=0 EXIT:0; `check-e2e-logs.py
enderstorage --strict` logs=69 ok=69 EXIT:0; `check-skills.py --notes
ports/enderstorage --strict` PASS EXIT:0; `--vision` and `--ci` on this section and
the report PASS EXIT:0; `verify-sdk-package.py enderstorage` 1/1 EXIT:0. Evidence:
`ports/_shared/evidence/enderstorage/topup-tank-comparator/`, the mirrored runs
under `ports/_shared/evidence/github-actions-probes/enderstorage/run-50.../` and the
shot verdict `ports/_shared/evidence/enderstorage/shots-50172444055/shot-verdict.txt`.
The author repo's test branch carries `.circleci/config.yml` (written by
`gh-slice.sh prepare`) and the README/RECEIPT/notes from `main`; the port's README is
byte-identical to `main`'s, and a write to `main` is outside this brief.

Visual: screenshots read-open 16 frame(s), sha256 bed41e13190f7c3df4621c8ba921ed832e6e3a80bbb951e0ab1517e10b0ab1b9, bd00a2a90b37f6ba34c6e865af0018a34c121288a4f7f6616f99ad6782bcb453, c20e4b38f32bca42f94d6f6c889887df15c9732878a08b0bf0c4da0a7ab10740, 7228414005ce2eba3c6dfc725bb3d3cf7a28c9cb161b5c91d340b7d8a5d35710, 000d063802fe415b8c1bd1e36e28a59d0486923de0426b80756560a01b945aa1, acfa318161281ac9200335576eaf0205074e476018feab72e009398def5eb602, acc9de628d80c26dfc318af6c993430fedc94a0105deabcc35467b3cfe163b26, 578e73fba83c2ddc751e69e0b047165354290f38cd855f359a9a0dd483b97bbd, b5f9830e21467b6fa1846e92b9614c8635e31af011445a5f3d311130d192a801, 61b55921c5515156f36a0549674f4e681b8f343a3c2d305394678c80dcb79508, 88ae9320f3d5e579f8f581a1f19f85ec0f69dcbaaebce8fbb31c67bf5726730e, f9a4a878bc9ecc37cbe90e810b90236b06f9a7cd30442e054989459fec0a9a92, 715e26cec6f28870c277cdf26abd5093a56a6c1868c274d6d6c9c70176a143fb, 1e1a42d662ac170fa6231fa9be7b244d4210794849536997644db605c58d26ee, fbc25f9c7f0b6aefb0b882017a346e6b24501cf16f6bb87c77ed9b01f27ecd73, 737232ae7b2dcea6b4edb88396b1c67e8ff6b793f41696e1910ec02d8b8e89b9, verdict recorded, PNGs deleted

CI: backend=github (ROUTE_DECISION backend=github kind=full runner_label=ubuntu-24.04); single backend: no other backend tried

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

## Next slice

The dye pads and grid crafting are re-gated at the next pin before other work
(both still `blocked(...)` at 7ec3f5b: no sub-hit/retrace surface,
`PrepareItemCraftEvent` with no grid inputs). The next gateable family is the
tank's comparator output on the *client* side of the dial (the dial's visual
swing, `not ported` in the 0.2.19 table): the tank renderer already draws the
rings and level, and the dial's invert flag is in the block entity's saved
compound, so gate first on `block_entity_update_tag` carrying the flag and a
rotation in `BlockEntityDrawContext`, then draw the dial turned when inverted.
Proof assertion, in game: flip the dial on a tank, take the frame, and assert
the dial pixels differ from the normal frame (with the parsed
`dial inverted` info line on the same run as the corroboration); if the
render context cannot express it, record `blocked(<symbol>)` instead.

## The dial's visual swing (0.2.21, 2026-12-18, pin `7ec3f5b`)

**Adopted, not duplicated.** The gates and the first red runs were made by a
predecessor session that died (its watcher pid was gone); this session found its
on-disk work, verified it, and finished it: the surface gates, the runtime test,
the render code and the manifest bump were kept; the rustfmt layout, the final
green run, the frame verdicts, this section and the report were redone here.

**Gate first (logged before any edit):**
`ports/_shared/evidence/enderstorage/topup-dial-render/gate1-licence.log`,
`gate2-dispatch.log`, `gate2b-precheck.log`, `gate3-merge-state.log`,
`gate4-manifest-package.log`, `gate5-route.log`, `gate6-regate-dyepads-grid.log`,
`gate7-dial-surface.log`. Licence `MIT` exit 0 (`enderstorage: MIT  status=ported
-> dispatchable`); dispatch OURS-on-main exit 0 (`registry -> OURS on main
(status=ported): publish an Update, never an Add`); `precheck-mod.py` exit 3 by
design (already ported, continue it). Merge state quoted from `gh` before any PR
action: no action on PR **#2733** (`state OPEN`, `mergedAt` null, title at the
gate `Update enderstorage 0.2.20`); main entry head **0.2.17** (PR #2705 merged
2026-12-17T19:01:16Z), so **0.2.21 was unused**. Manifest at gate time 0.2.20 /
`[native] horizon = 7ec3f5b46c...`; delivered package 89,795 B / `f9dcfb54...`,
25 entries. Route at the gate: `ROUTE_BACKEND=groundbox` (every backend at
capacity); the dispatched runs below then executed GitHub-hosted
(`ROUTE_DECISION backend=github kind=full runner_label=ubuntu-24.04`).

**The re-gated neighbours (`gate6-regate-dyepads-grid.log`).** Still blocked at
7ec3f5b: the dye pads (`BlockHit` has only `point`/`face`/`inside`, no sub-hit or
retrace surface) and grid crafting (`PrepareItemCraftEvent` carries no grid
inputs). No new surface, so they stay `blocked(...)` and are not part of this
slice.

**The dial surface (GREEN, `gate7-dial-surface.log`).** `BlockEntityDrawContext`
has `rotate_about(axis, degrees, pivot)` (`host/draw.rs:368`, degrees,
counterclockwise from the axis' positive end), and the tank's
`block_entity_update_tag` already carries the dial's `invert_redstone` flag to
the client (0.2.19's `update_tank_tag` -> `set_be_invert`). No blocked symbol.

**Upstream re-derived (jar `javap`, `gate7-jar-upstream.log`).**
`TileEnderTank$PressureState.invert()` toggles the saved flag the renderer reads;
the dial is a button on the tank model, not part of the block model (the
blockstate is `enderstorage:block/dummy`). The exact upstream angle is not
recoverable without decompiling, so the quarter turn is a recorded
simplification: the swing's direction is what the frame pair proves.

**TDD red first (hosted):** run **50196821161** @ the pre-implementation branch:
unit `EXIT:101` with four `E0425` errors (`dial_degrees` x2, `dial_arm_box`,
`dial_base_box`, `unit.log`); an earlier run **50196207339** was fmt-only
(`EXIT:1`, no test evidence) and is kept as such.

**Implementation:**

- `runtime.rs`: `dial_degrees(invert)` (0 upright, 90 inverted),
  `dial_arm_box()` and `dial_base_box()` (the arm and hub in texels, both proud
  of the cauldron's south wall), with `the_dial_swings_when_inverted`.
- `support.rs`: `submit_tank` draws the hub and, inside one push, rotates the
  arm by `dial_degrees(be_invert(&event.entity.nbt))` about the hub
  (`rotate_about([0.0, 0.0, 1.0], .., [0.5, 0.5, 1.0])`) before drawing it.
- `tools/e2e.sh`: the frame pair (HUD hidden with F1, same view before and
  after the flip) plus the parsed `dial inverted` info line; `SELFTEST=dialinvert`
  inverts the frame-pair assertion. `tools/shot_bands.py` gained the `dial`
  bounding-box mode. Manifest/Cargo version 0.2.21; the manifest description
  says the drawn dial swings a quarter turn while inverted.

**In-game proof (hosted Tier G primary, GH backend, `gh-slice.sh` + the
documented manual `gh workflow run -f selftest_name=dialinvert` fallback the
helper does not cover):** final run **50213017676** on
`AdLf0208/ender_storage_1_8` branch `test/github-actions-enderstorage` @
`0d39fc5`, conclusion **success**. Quoted from `e2e-human.log`:

```
  dial pixels: normal n=1701 w=18 h=95 | inverted n=1920 w=99 h=22
```

- Default leg `PASS` + `EXIT:0` (`e2e-human.log`); inverted SELFTEST
  `FAIL: (selftest: must fail) the normal dial frame is upright (w=18 h=95)`
  + `EXIT:1` (`e2e-selftest.log`).
- Ladder in the same run: fmt EXIT:0, unit EXIT:0 (**89 passed**), clippy
  EXIT:0, prepare EXIT:0, native-build EXIT:0; package built x2 byte-identical
  (`BUILD_CMP=identical`, `BUILD1_SHA256` = `BUILD2_SHA256`), `check` EXIT:0,
  `fits` `7ec3f5b  made for` EXIT:0.
- Runs kept honestly: 50196207339 fmt; 50196821161 the red E0425 (above);
  50205277705 fmt (two hand-written lines, fixed by hand-applying the exact
  rustfmt layout from the log - no host-side toolchain). The orphaned queued
  run 50198027383 (default SELFTEST, dead owner) was cancelled as superseded.
- Three green runs, final cited: **50205836143** and **50209201803** carried
  package `f49d3a3a...`; the port README was then refreshed and committed to
  the test branch (`0d39fc5` - the package packs the branch's README, and
  `verify-sdk-package` refuses a package that differs from the tree), and
  **50213017676** rebuilt it with the refreshed README as the final bytes.
  The prepared subset (`Cargo.toml horizon-mod.toml src assets data tools
  .cargo`) does not carry README, so the branch commit is the documented README
  route, not a prepare.
- Control/dialect secondary scripts are not run by the hosted entry template
  (`secondary_not_run_hosted: e2e-control.sh e2e-dialect.sh`).

| dial family | result |
|---|---|
| the dial's arm is upright at the normal setting | tested (frame: tall red box `w=18 h=95`) |
| the dial's arm turns a quarter when inverted | tested (frame: wide red box `w=99 h=22`, same hub) |
| the parsed info line corroborates the flag | tested (`signal 15, pressure off, dial inverted`) |
| the inversion can fail the run | tested (`SELFTEST=dialinvert` -> FAIL + `EXIT:1`) |
| the dial as a sub-hit button | `blocked(selection-subhit-region)` (unchanged; the stand-in gesture is a sneaking empty-hand click) |
| redstone eject into a non-tank fluid handler (pipes) | not asserted yet; the neighbour legs use our own tank |

**Ladder (final bytes):** hosted run 50213017676 above; package deployed from
its `hmod-package` artifact: **90,616 B**, SHA-256
`208eb0275a47984db4e31dda28edca2fedf145f79b4c34aa2b453d6c9e214257` (25 entries,
no packed `Cargo.lock`; `package-deployed.txt`). Final gates on the final
bytes: `check-slice.py enderstorage --strict` EXIT:0; `check-e2e-logs.py
enderstorage --strict` EXIT:0; `check-skills.py --notes ports/enderstorage
--strict` EXIT:0; `--vision` and `--ci` on this section and the report
EXIT:0; `verify-sdk-package.py enderstorage` 1/1 EXIT:0. Evidence:
`ports/_shared/evidence/enderstorage/topup-dial-render/`, the mirrored runs
under `ports/_shared/evidence/github-actions-probes/enderstorage/run-50.../`
and the shot verdicts `ports/_shared/evidence/enderstorage/shots-50213017676/shots-verdict.txt`
(and `shots-50205836143/`, `shots-50209201803/`).

Visual: screenshots read-open 18 frame(s), sha256 3d4f9a2a7473f40ea123fe1166e3d446da392419dd9f746b1101ae1aec42c3b8, 0f9cd2308e1b2b8b89d689b981b40b82401d2cd17e7554860f8f9d5713bf01f1, aa9b958c54e69e51ac584ad76c9f3f5f30e97fdf577a9f4df6a51de0aa7a8704, f3e9824e0bd7c8029df2b08f2e33d6bd22ef239f0f909b0f517d5716df20ad8f, d825138b800a6f8f44f5f202dc25b563e1e10d21366b098211171e8f15cf1e9d, 600a5510c400ab518a34dc522d7169918f9422e5935f456973dd0f4880bbbe21, e1cb0ff4863fb8bec944b4fa3fd8aeb1d237659db7591b3e641c6b5efb3675a5, d79ec243cc9c4ca71e0749cccee64d8df39ea3cfe76ed890ca5f27c041be1b5e, 8db1039ba510c15a78fb641b41835979d10df6abd0e81681df5b8d2746993bee, 4ff18be77922fa53839105bc9a57054b0f202a1dccabca6f21f20dac15380078, 50eeef1b523a3d6a6bb128ff0f0496b1600d4c005a881343be204b2ef93a514f, 1d938cd8c7c8e74c690375ac788b06b246f8e5ce925d4ec10c023ec547c9ff5e, 732b92007ea5048a7f0e879a085a437fafc6803e3c86dff89cd672318155802d, d4de024d664a6200646f4890726a3761f889e590e21b39be5a317f385eb67374, c195b1bb5904486adc14ff840d59b1f4c2654a9b1315b49276143958ca20f250, da24e444474b28f200d88146b8a4fca24713f435dea76b639fec32b1c937ba16, 958e6272379c1828d0841a3e7bf76560cf48e7766ef17ecb1f6c809885dceb6a, 56f1deee983eb82a8cf20d675b0d36dc9ab312aaaf6267924e519c8483246f6e, verdict recorded, PNGs deleted

CI: backend=github (ROUTE_DECISION backend=github kind=full runner_label=ubuntu-24.04); single backend: no other backend tried

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

## Next slice

The dye pads and grid crafting are re-gated at the next pin before other work
(both still `blocked(...)` at 7ec3f5b: no sub-hit/retrace surface,
`PrepareItemCraftEvent` with no grid inputs). The next gateable family is the
redstone eject into a **non-tank** fluid handler: a powered tank beside a
vanilla cauldron should push its contents into the cauldron (`water_cauldron`
level rises) while the tank drains - the 0.2.19 table's `not asserted` row,
where the neighbour today is our own tank. Assert the cauldron's parsed block
state before/after and the tank's info line, with an unpowered lever
differential; the chest lid animation stays gated on the engine's opener
counter.

## Eject into a cauldron: blocked at the cauldron's whole-level fill (2026-12-18, pin `7ec3f5b`, evidence-only, no bump)

**Gate first (logged before any edit):**
`ports/_shared/evidence/enderstorage/topup-cauldron-eject/gate1-licence.log`,
`gate2-dispatch.log`, `gate2b-precheck.log`, `gate3-merge-state.log`,
`gate4-manifest-package.log`, `gate5-route.log`, `gate6-cauldron-surface.log`,
`gate6b-regate-dyepads-grid.log`, `gate6c-lid-opener.log`,
`gate7-jar-upstream.log`. Licence `MIT` exit 0 (`enderstorage: MIT  status=ported
-> dispatchable`); dispatch OURS-on-main exit 0 (`registry -> OURS on main
(status=ported): publish an Update, never an Add`); `precheck-mod.py` exit 3 by
design (already ported, continue it). Merge state quoted from `gh` before any PR
action: no action on PR **#2733** (`state OPEN`, `mergedAt` null, title
`Update enderstorage 0.2.21`); main entry head **0.2.17** (PR #2705 merged
2026-12-17T19:01:16Z), so 0.2.22 would be the next unused version - not taken,
nothing changed. Manifest at gate time 0.2.21 / `[native] horizon = 7ec3f5b46c...`;
delivered package 90,616 B / `208eb027...`, 25 entries, no packed `Cargo.lock`.
Route observation only (`gh-slice.sh route enderstorage --kind full --dry-run`,
recorded not dispatched): `ROUTE_BACKEND=sengi`, `GH_ACTIVE_JOBS=44 >=
GH_CONCURRENT_LIMIT=20`.

**The specified observable cannot happen: `blocked(cauldron-whole-level-fill)`.**
The family was "a powered tank beside a vanilla cauldron pushes its contents in
(`water_cauldron` level rises) while the tank drains". A cauldron **is** a fluid
handler at this pin (so this is not a missing-symbol gap), but it fills only in
whole levels:

- the SDK's own `FLUIDS` doc
  (`horizon-mod-vocab/src/block/fluid_capability.rs:228-235`): "a cauldron:
  one tank holding the content its block has, vanilla's water (a bucket in
  thirds) and lava (a bucket only whole) ... filled and drained by whole levels";
- the pin's contents table
  (`crates/horizon-client/src/game/blocks/machines/cauldron_contents.rs:12-19`,
  water over level 1..3 of 1,000 mB) and `fill_level` (`:125-131`), proven by
  the pin's own test `a_cauldron_fill_stays_within_a_bucket_whatever_the_amount`
  (`:329`): `fill_level(0, 332) == 0`, `fill_level(0, 333) == 1`;
- `CauldronFluids::fill` (`native_fluids.rs:45-60`) keeps a fill only when a
  whole level fits, and the `fluid_tank_insert` cauldron branch (`:396-403`)
  returns only what it took;
- the port ejects upstream's **100 mB per direction per tick**
  (`src/runtime.rs:1119` `EJECT_PER_TICK`, `:1130-1134` `eject_amount`;
  `src/support.rs:2027-2064`). Upstream re-derived from the jar in this gate
  (`javap -p -c`, `gate7-jar-upstream.log`): `TileEnderTank.ejectLiquid`
  drains `bipush 100` per direction, fills the neighbour and drains what it
  filled; `TileEnderTank$PressureState.update` is
  `Level.hasNeighborSignal(pos) != invert_redstone`.

Arithmetic: a water cauldron holds `[0, 333, 666, 1000]` mB by level, so the
smallest rise is **333 mB**; one insert is at most **100 mB**, so `fill_level`
never advances for any level and the tank never drains. Raising
`EJECT_PER_TICK` or buffering the cauldron's partial fill would invent mechanics
upstream does not have, so the row stays blocked (no product change, no version).

Re-gated neighbours (same pin, no new surface): dye pads
`blocked(selection-subhit-region)` (`BlockHit` carries only
`point`/`face`/`inside`, `block/types.rs:320-327`; 0 sub-hit/retrace symbols in
the SDK) and grid crafting `blocked(no-grid-in-prepare_item_craft)`
(`prepare_item_craft()` takes no arguments). The chest lid animation: the
opener counter *is* on the pin as the `mod_container_viewers` hook (`0`..`n`
viewer changes, server side); the smooth swing is still not ported and is a
candidate for the next slice (gate first), not part of this one.

| tank eject family | result |
|---|---|
| eject into an adjacent mod tank: lever off keeps, on moves 4,000 mB | tested (0.2.19 leg, unchanged) |
| eject into a vanilla cauldron | `blocked(cauldron-whole-level-fill)` - the cauldron takes whole levels (min 333 mB); one insert is at most 100 mB (upstream), so no level can rise and the tank cannot drain |
| dye pads | `blocked(selection-subhit-region)` (re-gated at 7ec3f5b) |
| grid crafting | `blocked(no-grid-in-prepare_item_craft)` (re-gated at 7ec3f5b) |
| chest lid animation | not asserted; `mod_container_viewers` (the opener counter) exists at 7ec3f5b, the smooth swing stays open for a next slice |

**Hosted proof:** none dispatched - no product byte changed and no positive
in-game assertion is expressible while the cauldron is whole-level. The last
hosted run on these bytes stands green: **50213017676** (`e2e-human.log` PASS +
`EXIT:0`, `e2e-selftest.log` FAIL + `EXIT:1`), mirrored under
`ports/_shared/evidence/github-actions-probes/enderstorage/run-50213017676/`.

**Package:** unchanged `enderstorage.hmod` **90,616 B** sha256
`208eb0275a47984db4e31dda28edca2fedf145f79b4c34aa2b453d6c9e214257`;
`verify-sdk-package.py enderstorage` 1/1. No version: evidence-only.

Final gates on the unchanged bytes: `check-slice.py enderstorage --strict`
EXIT:0; `check-e2e-logs.py enderstorage --strict` EXIT:0 (69/69);
`check-skills.py --notes ports/enderstorage --strict` EXIT:0; `--vision` and
`--ci` on this section and the report EXIT:0.

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices (loaded; no Rust change)

Visual: headless (no in-game leg ran this slice: the family is blocked at the gate with no product change, so there was no frame to capture), no frames, no visual claim

CI: backend=none (no CI dispatch: blocked at the gate with no product change and no in-game assertion to run; route dry-run read ROUTE_BACKEND=sengi at GH_ACTIVE_JOBS=44 >= limit 20); single backend: no other backend tried

### Changelog

None: evidence-only. No package byte changed; the deliverable is the measured gate with exact citations.

## Next slice

The chest lid animation (gap 5 remainder: the lid turns with the open state but
does not swing): gate first that the render Part is called every frame while a
chest is open and that `BlockEntityDrawContext` (or the level host in it)
exposes the open state plus a frame delta or tick time to interpolate with;
`mod_container_viewers` (the engine's opener counter, `0`..`n` changes) is
present at 7ec3f5b if the state has to be driven server-side instead. Proof
assertion, in game: open a chest with `ctl interact`, capture frames at two
ticks, assert the lid band's pixel height grows between them and returns to the
closed height after closing (the parsed `open` block state as corroboration);
if the context cannot express a per-frame angle, record `blocked(<symbol>)`.
The dye pads and grid crafting are re-gated at the next pin first, as a
`blocked(...)` slice is re-checked at every pin.

## The chest lid's swing and the opener-driven open state (gap 5 remainder) (2026-12-18, pin `7ec3f5b`, 0.2.22)

**Adopted, not duplicated.** The gates and the first red dispatch were made by a predecessor session that died (its queued run had no owner); this session found its on-disk work, verified it, and finished it: the gate logs, the runtime rules and their tests, the render code, the opener hook, the e2e leg and the manifest bump were kept; the fmt fixes, the final green run, the frame verdicts, this section and the report were done here.

**Gate first (logged before any edit):**
`ports/_shared/evidence/enderstorage/topup-lid-animation/gate1-licence.log`,
`gate2-dispatch.log`, `gate3-merge-state.log`, `gate4-manifest-package.log`,
`gate5-route.log`, `gate6-regate-dyepads-grid.log`, `gate7-lid-surface.log`. Licence
`MIT` exit 0 (`enderstorage: MIT  status=ported -> dispatchable`); dispatch OURS-on-main
exit 0 (`registry -> OURS on main (status=ported): publish an Update, never an Add`);
`precheck-mod.py` exit 3 by design (already ported, continue it). Merge state quoted
from `gh` before any PR action: no action on PR **#2733** (`state OPEN`, `mergedAt`
null, title `Update enderstorage 0.2.21`); main entry head **0.2.17** (PR #2705 merged
2026-12-17T19:01:16Z), so **0.2.22 was unused**. Manifest at the gate 0.2.21 /
`[native] horizon = 7ec3f5b46c...`; delivered package 90,616 B / `208eb027...`, 25
entries (the 0.2.21 bytes). Route at the gate: `ROUTE_BACKEND=groundbox` (every
backend at capacity, GH core 74%).

**Re-gated neighbours (`gate6-regate-dyepads-grid.log`).** Still blocked at 7ec3f5b:
the dye pads (`BlockHit` carries only `point`/`face`/`inside`, no sub-hit or retrace
surface) and grid crafting (`PrepareItemCraftEvent` carries no grid inputs). No new
surface, so they stay `blocked(...)` and are not part of this slice.

**The lid surface (GREEN, `gate7-lid-surface.log`).** The render Part runs every
frame: `mod_block_entity_geometry` builds the draw per frame with the frame's partial
tick, and `BlockEntityDrawContext` exposes `partial()` (0 to 1), `game_time()`,
`animation_time()` (the `TextureManager` tick count - held by pause and `/tick freeze`,
per client) and `game_time_delta_ticks()`. The `open` property is the barrel
template's, readable from the state text; `mod_container_viewers` is the mod
container's opener counter (`ModContainerViewersEvent { dimension, pos, viewers,
previous }`) and `set_block_property` writes the state from it. Upstream re-derived
(jar `javap`): `TileEnderChest` keeps `a_lidAngle`/`b_lidAngle`/`c_numOpen`, its tick
approaches the target by 0.1, and `getRadianLidAngle(partial)` interpolates the two
angles and applies the cubic `(1-(1-d)^3) * -PI/2`. No blocked symbol.

**TDD red first (hosted):** run **50368119050** on scratch branch `red/lid-animation`
@ `da4222d8` (the tests-only tree of commit `5bd40b89`, fmt-fixed by hand from the log): unit `EXIT:101` with
`error[E0425]: cannot find function `lid_step` in this scope` (x4) and the same for
`lid_x_rot_at` (x4) (`red-run-50368119050.log`); the e2e job was skipped by the
`needs: ladder` gate. Kept honestly: **50315484142** was fmt-only (`Diff in
src/runtime.rs:2846`, no test evidence), and the first queued red dispatch
**50304324470** (Groundbox, never started) was cancelled as superseded by the
copy-branch red.

**Implementation:**

- `runtime.rs`: `lid_step(openness, open)` (vanilla `ChestLidController.tickLid` /
  upstream `MathHelper.approachLinear`: a tenth per tick toward the target, never
  past it) and `lid_x_rot_at(openness)` (the interpolated cubic to -90 degrees);
  `lid_x_rot(open)` now delegates to it. Tests: the step, the frame curve.
- `support.rs`: `LidAnim` keeps the previous and current openness and the tick it
  reached, advanced from `animation_time`'s whole ticks (one step per elapsed tick, a
  clock that went back re-seeds), interpolated by the frame's partial tick through the
  cubic; `lid_angle(pos, open, animation_time, partial)` holds one per chest position
  in `Core.chests` (cleared with the world) and seeds at the open state so a chunk
  load does not swing. `ChestEntity::block_entity_submit` sets the `lid`/`lock`
  parts' x rotation from it instead of the step from the state. `container_viewers`
  sets the block's `open` property from the viewer count (a barrel's
  `ContainerOpenersCounter`; `minecraft:generic_9x3` is in the engine's `MOD_MENUS`,
  so the chest's own menu counts). `lib.rs` implements `mod_container_viewers`.
  One test: the animation steps with the frame clock.
- Manifest/Cargo version 0.2.22; the manifest description says the lid swings with
  the container's open state.

**Harness fact measured (not a port bug):** a panorama capture outlasts the 10-tick
swing - the "early" frame right after `ctl interact` already reads the settled open
angle (`early n=29990 h=197` = `open`). The leg therefore asserts the closed/open
rise and the closed-again return with the parsed `open` state as corroboration, and
the early frame only as a corroboration (it may not exceed the settled frame); the
gradual step stays the unit-tested rule. First green attempt **50370145524** was
fmt-only red (three diffs, hand-applied exactly from the log - no host-side
toolchain: the `assert!` split in `runtime.rs`, the `entry` chain and the
`container_viewers` signature in `support.rs`).

**In-game proof (hosted Tier G primary, GH-hosted run, `gh-slice.sh` + manual
`gh workflow run` after the routed Sengi run starved):** run **50374247222** on
`AdLf0208/ender_storage_1_8` branch `test/github-actions-enderstorage` @ `cf17422a`
(`run.json`), conclusion **success**
(`ROUTE_DECISION backend=github kind=full runner_label=ubuntu-24.04`). Quoted from
`e2e-human.log`:

```
  state(32,64,6) while its menu is open: enderstorage:ender_chest[facing=north,open=true]
  state(32,64,6) after the menu closed: enderstorage:ender_chest[facing=north,open=false]
  lid teal: closed n=19850 h=187 | early n=29990 h=197 | open n=29990 h=197 | closed again n=19850 h=187
```

- The opener count sets the parsed `open` state true while the chest's container is
  open and false after it closes - the state the renderer turns the lid with.
- The drawn lid's teal bounding box grows from the closed frame to the open one
  (height 187 -> 197, area 19,850 -> 29,990) and comes back to the closed frame
  (19,850 / 187) - the swing the 0.2.17 chest leg could not show (its `open=true`
  setblock only proved the static turn).
- Default leg `PASS` + `EXIT:0` (`e2e-human.log`); inverted SELFTEST
  `FAIL: (selftest, must fail) expected an empty container at 4,64,0; got [{"count":5,"item":"minecraft:diamond"}]`
  + `EXIT:1` (`e2e-selftest-1.log`).
- Ladder in the same run: fmt EXIT:0, unit EXIT:0 (**92 passed**), clippy EXIT:0,
  prepare EXIT:0, native-build EXIT:0; the package was built twice byte-identical
  (`BUILD_CMP=identical`, `BUILD1_SHA256` = `BUILD2_SHA256`), `check` EXIT:0 and
  `fits` `7ec3f5b  made for` EXIT:0.
- Control/dialect secondary scripts are not run by the hosted entry template
  (`secondary_not_run_hosted: e2e-control.sh e2e-dialect.sh`).

| chest lid family | result |
|---|---|
| the render Part runs every frame while the chest is open | tested (four panoramas taken while the menu was open; the lid angle advances on the animation clock) |
| the lid rises while open | tested (`h 187 -> 197`, `n 19850 -> 29990`) |
| the lid returns to its closed frame after closing | tested (`n=19850 h=187` again) |
| the opener count drives the `open` state | tested (parsed `open=true` while open, `open=false` after) |
| the gradual 0.1/tick step and the frame interpolation | unit-tested (`lid_step`, the frame curve, `LidAnim`); the panorama cannot order the intermediate frame (measured above) |
| `SELFTEST=lid` named inversion | not run this slice; the default inverted SELFTEST leg ran (`EXIT:1`) |
| the chest lid as a sub-hit / block event | `blocked(selection-subhit-region)` for the click shape (unchanged); no block event is needed - the renderer reads the state |

**Ladder (final bytes):** hosted runs 50374247222 (the e2e/frame evidence) and
**50378946570** (the final package: the port README was committed to the test branch
- `b093fc97` - because `gh-slice.sh prepare` carries no README, and the hosted
workflow rebuilt from that branch head, so the deployed package packs the tree's
README); package deployed from the final run's `hmod-package` artifact: **92,897 B**,
SHA-256 `b31f9e326afb4aee9963bb85ac12b2397346f6a9fa806ef0243c5c2d2ed48446` (25
entries, no packed `Cargo.lock`; `package-deployed.txt`; the intermediate 93,016 B
`a19a9186...` of 50374247222 was superseded by the README sync). Final gates on the
final bytes: `check-slice.py enderstorage --strict` EXIT:0; `check-e2e-logs.py
enderstorage --strict` EXIT:0; `check-skills.py --notes ports/enderstorage --strict`
EXIT:0; `--vision` and `--ci` on this section and the report EXIT:0;
`verify-sdk-package.py enderstorage` 1/1 EXIT:0. Evidence:
`ports/_shared/evidence/enderstorage/topup-lid-animation/`, the mirrored runs
`ports/_shared/evidence/github-actions-probes/enderstorage/run-50374247222/` and
`run-50378946570/`, and the shot verdicts
`ports/_shared/evidence/enderstorage/shots-50374247222/shot-verdict.txt` and
`shots-50378946570/shot-verdict.txt` (manifests + verdict text; PNGs deleted).

Visual: screenshots read-open 48 frame(s), sha256 765004d8c4a609f47a1a0c1ceeb7c5e2227f626e54029f3abca617b554820cf9, 24a3c3f7390772023088eadb4fd7ed3f98a5e5a8322f3fd6f8f30ae43f3fe806, 8beb9188974c4c078b69e6a02abd255a7aafd4705464493b13bd63714a68762f, 0082548980081b667fe35a7bb5f0816e9c7db9dc5b1a89dc1ea62b9d6fe5b3c4, d89cb7a262e19905d5eee15b755792419337a74ba456c998f49ed0e60a1e6f35, 0d11e45dc5ec73bd0b6e5fa1cd21a4fa5fe3df1b2ac9a6ed591ea90ac1ca4919, d74c746271772257b57914aac7f7a1e3534bce5e82e8ff1117c7cfbeb154bcd8, e24f8ba6a09f6e1529b17e263a4159aee00572d7465f5e2400178112a8f074fa, 2466fdd2b17f19d518abcd63ae1766508ed6cb1a3a2fb6f8e61c456126f68622, bdbaefb22d488d6e590a03dc911f5edf56e2117edd410ea31e246336a45c34fc, 049ec0165a10d8532998a2276d2b4d94753f4a2bdea30f8ecc6269ab90839207, 5701683617214de5f7394ecf5bc13787e8195eba078174c1a12fddebe0975471, d21c14630363b3bf537153e5259acb4a3e953487bd729d8b32854012cde1591e, cd063f56ca48899552837e5c8e03092c67a71e9b8662210693a5a45d720578f9, ff87f956ec1c52a9c3add1ea4b31d7b416127b642025ed838217f59412197acb, a0bd63877130dfcc282919cf1d13e2bbfcd8d247909fff82bdafcdea26714471, 1d1947a0e4379e8320989b99e59da0a5da18b1a9dc3a657ea0e93164d06f4fc3, 3ca9c53aa1a1435f1b1c1ff11aa297636cb014cd36eb06fcd86dcd37a61351af, c5a1057a066df5c7e4f3986a7a52bc7a2901e240e2f064d89ca1eed9beb23b9f, d4c1fc3921b9a0fb392f9a3c74bd86e6a9873d87b026422a06738895ccf59729, 27b76b683eb0c4b3b8e4e9ec69c6f6bef9c9830285cc8c64f4615dbc77646dd3, fd740dc60f88f84cf26175f3b3632c32523382268b9115ce1dd73bb2229a33a1, 2d13ab558c7cb38a4b9037dfdacdc31a29063460c56e08bf0c854f5b00f8df41, 0b7cf204ec546b34c930e2f759d3ec91db923cae47d7b7ba9bd5aec6bcd971f7, e80334828daa462513350c0264ff3e857753afd971055ff0dcc922e9df7132e5, 689c9530c20684798f255d415793fdc2a91cfea75210e107a2a556ab3d8e74b2, e7c3856b386adeebd1254de26ce1c5c0e8c87dbf810d057447873ef15c857816, c36268fbd00f10862676960327e82adbd6f71cee88ef1464a4ed27572b4138e1, 3b2ae20039d7ee4bc6cc2eca6a5557ec304289c6a78d5a99f4ebb0593492a7fc, 3ca9c53aa1a1435f1b1c1ff11aa297636cb014cd36eb06fcd86dcd37a61351af (the first 22 are run 50374247222's, the last 8 run 50378946570's; per-face hashes in both runs' shots-manifest.txt; three byte-identical duplicate faces were read once), verdict recorded, PNGs deleted

CI: backend=github (ROUTE_DECISION backend=github kind=full runner_label=ubuntu-24.04); first tried sengi -> failed: queued 40+ min without starting (run 50369756281, cancelled; the earlier Sengi run 50315599075 waited 4h45m without starting); fallback github

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

### Changelog (0.2.22)

> **0.2.22 - the chest lid swings.** The chest's `open` state is now driven by the
> mod container's opener count (`mod_container_viewers`, as a barrel keeps its
> `ContainerOpenersCounter`) instead of never changing, and the renderer animates the
> lid toward it a tenth per client tick from the frame's animation clock, interpolated
> by the partial tick through vanilla's cubic - upstream's `ChestLidController` and
> `getRadianLidAngle`. Opening the chest swings the lid up and closing it swings it
> back; a chunk that loads with an open chest starts settled. Built against SDK
> `7ec3f5b` / mixins `e59da909` for 26.3.

## Next slice

The dye pads and grid crafting are re-gated at the next pin before other work
(both still `blocked(...)` at 7ec3f5b: no sub-hit/retrace surface,
`PrepareItemCraftEvent` with no grid inputs). The next gateable family is the
pouch menu at the configured `item_storage_size` (its coverage row: "pouch menu
rows follow the declared size | rows from `menu_rows(declared)` on the tested
pouch path; at-size pouch screen not asserted this slice"): gate first on the
pouch `open_menu(rows)` rows at 9 and 54 (the container declaration already
follows the size at startup), then prove it in game: flip
`item_storage_size=2` in `config/enderstorage.cfg`, relaunch, open a fresh pouch
and assert the parsed `ctl screen` slot count is 54 with a deposit that round-trips
through the pouch menu into the store, while `item_storage_size=0` gives a 9-slot
pouch menu - the default 27 as the control.

## The pouch menu at the configured item_storage_size (2026-12-18, pin `7ec3f5b`, evidence-only)

**Gate first (logged before any edit):**
`ports/_shared/evidence/enderstorage/topup-pouch-size/gate1-licence.log`,
`gate2-dispatch.log`, `gate3-merge-state.log`, `gate4-manifest-package.log`,
`gate5-route.log`, `gate6-regate-dyepads-grid.log`, `gate7-pouch-surface.log`.
Licence `MIT` exit 0 (`enderstorage: MIT  status=ported -> dispatchable`);
dispatch OURS-on-main exit 0 (`registry -> OURS on main (status=ported): publish an
Update, never an Add`); `precheck-mod.py` exit 3 by design (already ported, continue it).
Merge state quoted from `gh` before any PR action: no action on PR **#2733**
(`state OPEN`, `mergedAt` null, `Update enderstorage 0.2.22`), main entry head
**0.2.17**, so 0.2.18-0.2.22 ride the open PR and **0.2.23 was unused**.
Manifest at gate 0.2.22 / `[native] horizon = 7ec3f5b46c…`; delivered package
**92,897 B**, SHA-256 `b31f9e32…`, 25 entries. Route
(`gh-slice.sh route enderstorage --kind full --dry-run`): `ROUTE_BACKEND=github`
(GH active 11/20, core 88%).

**Re-gated neighbours at the same pin (`gate6`).** Dye pads stay
`blocked(dye-pad-subhit-region)` (`BlockHit` is `{point, face, inside}` only,
`horizon-mod-vocab/src/block/types.rs:320`; 0 retrace/sub-hit/indexed matches in
the vocab) and grid crafting stays `blocked(no-grid-in-prepare_item_craft)`
(`PrepareItemCraftEvent` carries `player`/`name`/`pos` only,
`mod_api_generated.rs:15302`). No new pin, no new surface.

**The pouch surface (`gate7`).** `open_menu(uuid, rows: u8, title, items, replace)`
is documented "a chest menu of `rows` rows (1 to 6)"
(`horizon-mod-vocab/src/host/menus.rs:9-27`); `runtime::menu_rows` (9 -> 1,
27 -> 3, 54 -> 6) is unit-tested (`runtime.rs:2338-2340`) and the pouch path
already passes `menu_rows(declared_slots())` with every index bound on
`declared_slots()` (`support.rs:1382`, `1543`, `1605`, `1708`, `1729`, `1784`,
`1791`, `1819`, `1826`, `1854`). No blocked symbol; the missing piece was the
in-game assertion.

**Evidence-only, no bump (no product change).** The new legs pass against the
delivered 0.2.22 source and `tools/e2e.sh` is not packed, so the package bytes
are unchanged (re-proved by the final run: two builds identical). Nothing in
`src/` changed, so no unit test was added and no red unit run exists: the size
rule was already unit-tested in 0.2.10. What changed is `tools/e2e.sh` only: the
two pouch legs below and an aim fix for the vanilla cauldron leg.

**In-game proof (hosted Tier G, final run 50393653003 on
`AdLf0208/ender_storage_1_8` branch `test/github-actions-enderstorage` @
`8e5b1092`, conclusion success, `ROUTE_DECISION backend=groundbox kind=full
runner_label=groundbox-2vcpu-ubuntu-2404` - the GitHub-hosted queue was at its
20-job cap and Groundbox was selected; the first green run was 50386763494 on
GitHub with the same PASS). Quoted from `e2e-human.log`:

```
== item_storage_size=2: the pouch menu is 54 slots and a deposit round-trips into the store ==
  pouch at item_storage_size=2: {"screen":"container","menu_slots":54}
  pouch after the deposit at 54: [{"count":5,"item":"minecraft:diamond","slot":300},{"count":3,"item":"minecraft:gold_ingot","slot":301},{"count":2,"item":"minecraft:quartz","slot":302}]
  has(0,64,0) minecraft:quartz x2: ok
== item_storage_size=0: the pouch menu is 9 slots ==
  pouch at item_storage_size=0: {"screen":"container","menu_slots":9}
```

- The pouch menu at `item_storage_size=2` parses **54** menu slots and a
  2-quartz deposit through it (slots 300-302 shown) reads back in the white
  chest A (`has(0,64,0) minecraft:quartz x2: ok`) - the store round-trip.
- At `item_storage_size=0` the same pouch path parses **9** menu slots and lists
  the white store's diamonds; the 27-slot default pouch screen is the control
  earlier in the same run.
- Default leg `PASS` + `EXIT:0` (the PASS line's new tail clause: "the pouch menu
  followed the declared item_storage_size (54 slots at =2 with a 2-quartz deposit
  reading back in the white chest, 9 slots at =0, 27 at the default control)");
  inverted SELFTEST `FAIL: (selftest, must fail) expected an empty container at
  4,64,0; got [{"count":5,"item":"minecraft:diamond"}]` + `EXIT:1`.
- Ladder in the final run: fmt EXIT:0, unit EXIT:0 (**92 passed**), clippy
  EXIT:0, prepare EXIT:0, native-build EXIT:0; package built twice byte-identical
  (`BUILD_CMP=identical`, `BUILD1_SHA256` = `BUILD2_SHA256` =
  `b31f9e32…`), `check` EXIT:0, `fits` `7ec3f5b  made for` EXIT:0.

**Runs kept honestly (each red for a harness/branch reason, not a port bug):**

- **50389456015** (README-sync run, ladder green): e2e red on the vanilla
  cauldron differential, `{"error":"no face of block [20, 64, 6] is visible from
  here"}` - the teleport kept the previous look direction. `tools/e2e.sh` now
  aims with `ctl look-at-block 20 64 6` before that interact.
- **50391347411**: e2e red at the render leg,
  `python3: can't open file '/home/adlf/.../ports/enderstorage/tools/shot_bands.py'`
  - a hand commit had put the unadapted `PORT=$CLONE/ports/enderstorage` copy of
  `e2e.sh` over the hosted-adapted one. Fixed by re-running `gh-slice.sh
  prepare` (which re-applies `CLONE=${CLONE:-$PWD}` / `PORT=${PORT:-$CLONE}`) and
  re-syncing the README.

**README sync (the package packs the branch README).** `prepare` re-cuts the
branch from author `main`, whose README differs from the port's, so the first
mirror deployed 93,016 B / `a19a9186…`. The port README (git blob `cf679fc2`,
the same blob the 0.2.22 final run built) was committed to the test branch
(`8c507cfd`) and the hosted rebuild redeployed the delivered package:
**92,897 B**, SHA-256
`b31f9e326afb4aee9963bb85ac12b2397346f6a9fa806ef0243c5c2d2ed48446` (25
entries, no packed `Cargo.lock`; `package-deployed.txt`).

**Coverage of the family**

| pouch-at-size family | result |
|---|---|
| pouch menu at item_storage_size=2 parses 54 slots | tested (`menu_slots:54`) |
| a deposit through the 54-slot pouch menu round-trips into the store | tested (quartz x2 at slot 302, `has(0,64,0) quartz x2`) |
| pouch menu at item_storage_size=0 parses 9 slots and lists the store | tested (`menu_slots:9`, diamonds listed) |
| default 27-slot pouch menu (control) | tested (earlier pouch leg, same run) |
| quick-move ranges and the last menu slot (353) at 54 | tested in the next section (topup-quickmove, run 50404110966) |
| live resize without a relaunch | `blocked(no-container-redeclaration-surface)` (unchanged, 0.2.10) |

**Final gates on the final bytes:** `verify-sdk-package.py enderstorage` 1/1
EXIT:0 with package 92,897 B sha256 `b31f9e32…`; `check-slice.py enderstorage
--strict` EXIT:0; `check-e2e-logs.py enderstorage --strict` EXIT:0;
`check-skills.py --notes ports/enderstorage --strict` EXIT:0; `--vision` and
`--ci` on this section and the report EXIT:0. Evidence:
`ports/_shared/evidence/enderstorage/topup-pouch-size/`, the mirrored runs
`ports/_shared/evidence/github-actions-probes/enderstorage/run-50386763494/`,
`run-50389456015/`, `run-50391347411/`, `run-50393653003/`, and the shot
verdicts `ports/_shared/evidence/enderstorage/shots-<runid>/shot-verdict.txt`
(manifests + verdict text; PNGs deleted).

Visual: screenshots read-open 39 frame(s) (42 files, 3 byte-identical duplicates read once), sha256 d58589ff88a1b2d2353b8edac23540d555399e1096514970006272ac2ef4353a, 2592de9f8e12823044aef6043384cb9c78b7c88abcd16e93c1047f19acfe053e, ac619f2fd5b4d6ef505cdfe50be1ad1109c1ae69be772df8ae88286814c8c122 (all 39 hashes in shots-50393653003/shot-verdict.txt), verdict recorded, PNGs deleted

CI: backend=groundbox (ROUTE_DECISION backend=groundbox kind=full runner_label=groundbox-2vcpu-ubuntu-2404); first tried github -> failed: run 50391347411 e2e red on an unadapted harness path (branch mistake, fixed by re-prepare) and run 50389456015 e2e red on the cauldron aim flake (harness, fixed); fallback groundbox (final run 50393653003 green)

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

## Next slice

Quick-move and the last slot at the 54-slot pouch menu (the size family's
remainder, from the coverage row above): gate first on the `menu_clicked`
quick-move events for a 54-slot server-built menu (the `declared_slots()`
ranges `0..54` / `54..90` in `support.rs` are already the rule) and drive it with
`ctl click-slot` on a player slot and on menu slot 353. Proof assertion, in
game at `item_storage_size=2`: shift-click a stack in the player inventory, assert
from the parsed `ctl screen` that it landed in a menu slot (>= 300) and after
closing reads back in the white chest; shift-click it again in the menu, assert it
returned to the player inventory; deposit one item into the **last** menu slot
(353) and assert it round-trips too - with the 27-slot default as the
differential. The dye pads and grid crafting are re-gated at the next pin before
other work, as a `blocked(...)` slice is re-checked at every pin.

## Quick-move and the last slot at the 54-slot pouch menu (2026-12-19, pin `7ec3f5b`, evidence-only)

**Gate first (logged before any edit):**
`ports/_shared/evidence/enderstorage/topup-quickmove/gate1-licence.log`,
`gate2-dispatch.log`, `gate3-merge-state.log`, `gate4-manifest-package.log`,
`gate5-route.log`, `gate6-regate-dyepads-grid.log`, `gate7-quickmove-surface.log`.
Licence `MIT` exit 0 (`enderstorage: MIT  status=ported -> dispatchable`);
dispatch OURS-on-main exit 0 (`publish an Update, never an Add`); `precheck-mod.py`
exit 3 by design (already ported, continue it). Merge state quoted from `gh`
before any PR action: PR **#2733** (`state OPEN`, `mergedAt` null,
`Update enderstorage 0.2.22`), main entry head **0.2.17**, so 0.2.18-0.2.22 ride
the open PR and **0.2.23 was unused** (no bump: evidence-only). Manifest 0.2.22;
delivered package re-measured **92,897 B**, SHA-256 `b31f9e32…`, 25 entries.
Route (`gh-slice.sh route enderstorage --kind full --dry-run` at the gate):
`ROUTE_BACKEND=github` (GH active 22/20 -> queued fallback, core 87%); the
actual run carries `ROUTE_DECISION backend=github kind=full run=50404110966
runner_label=ubuntu-24.04` (`route-decision.txt`).

**Re-gated neighbours at the same pin (`gate6`).** Dye pads stay
`blocked(dye-pad-subhit-region)` (`BlockHit` is `{point, face, inside}` only,
`horizon-mod-vocab/src/block/types.rs:320`; 0 retrace/sub-hit/indexed matches in
the vocab) and grid crafting stays `blocked(no-grid-in-prepare_item_craft)`
(`PrepareItemCraftEvent` carries `player`/`name`/`pos` only,
`mod_api_generated.rs:15302`). No new pin, no new surface.

**The quick-move surface (`gate7`).** `MenuClickedEvent { uuid, window, slot,
button, mode }` (`mod_api_generated.rs:11884`) carries the click mode, and
`ctl click-slot SLOT [right] [shift]` documents "shift moves the stack across"
(`horizon-ctl/commands.rs:527-530`). The port's ranges are already
`declared_slots()`-bound: `quick_move_to_player` targets
`declared_slots()..declared_slots() + 36` (`support.rs:1791`) and
`quick_move_to_menu` `0..declared_slots()` (`support.rs:1826`), and
`runtime::pouch_click` mode 1 (`CLICK_QUICK_MOVE`) is unit-tested
(`runtime.rs:2715`). No blocked symbol; the missing piece was the in-game
assertion.

**Evidence-only, no bump (no product change).** Nothing in `src/` changed, so no
unit test was added and no red unit run exists: the quick-move rule was already
unit-tested and the size rule in 0.2.10. What changed is `tools/e2e.sh` only
(not packed): the legs below. The package rebuilt on the runner is
byte-identical to the delivered one (two builds identical), so delivered
0.2.22 stays.

**In-game proof (hosted Tier G, run 50404110966 on `AdLf0208/ender_storage_1_8`
branch `test/github-actions-enderstorage` @ `3086653`, conclusion success,
`ROUTE_DECISION backend=github kind=full runner_label=ubuntu-24.04`). Quoted
from `e2e-human.log`:**

```
== item_storage_size=2: quick-move fills the 54-slot menu and the last slot (353) round-trips ==
  differential: a shift-click on an empty player slot (2) moved nothing
  quick-move in: redstone from player slot 1 -> menu slot 303
  has(0,64,0) minecraft:redstone x4: ok
  quick-move out: menu slot 303 -> the player inventory (4 redstone)
  last slot 353: [{"count":1,"item":"minecraft:lapis_lazuli","slot":353}]
  has(0,64,0) minecraft:lapis_lazuli x1: ok
== item_storage_size=1 (default): quick-move at 27 slots and the last slot (326) round-trips ==
  quick-move at 27: coal from player slot 1 -> menu slot 304
  last slot 326: [{"count":1,"item":"minecraft:prismarine_shard","slot":326}]
  has(0,64,0) minecraft:prismarine_shard x1: ok
```

- Default leg `PASS` + `EXIT:0` (the PASS line's new tail clause: "quick-move at
  the 54-slot pouch menu carried a stack from the player inventory into a menu
  slot and back (the closed chest reading it back, the last slot 353
  round-tripping, an empty-slot shift-click moving nothing), with the 27-slot
  default running the same legs at its last slot (326)").
- Inverted SELFTEST `FAIL` + `EXIT:1` (the generic inversion at the sharing
  assertion, unchanged). The harness also gained a named `SELFTEST=quickmove`
  inversion of the 54-slot quick-move assertion (the hosted `selftest_name`
  input), proved by a second dispatch (the documented manual
  `gh workflow run -f selftest_name=…` fallback): run **50407741270** reached
  it and the leg failed as required -
  `FAIL: (selftest: must fail) the quick-move carried the redstone into the 54-slot menu at slot 303`
  + `EXIT:1` (`e2e-selftest.log`); its default leg was `PASS` + `EXIT:0` again.
- Ladder in the run: fmt EXIT:0, unit EXIT:0 (**92 passed**), clippy EXIT:0,
  native-build EXIT:0; package built twice byte-identical (`BUILD_CMP=identical`,
  both `b31f9e32…`), `check` EXIT:0, `fits` `7ec3f5b  made for` EXIT:0.

**Coverage of the family**

| pouch quick-move family | result |
|---|---|
| shift-click in the player inventory deposits into the 54-slot menu | tested (`redstone player slot 1 -> menu slot 303`) |
| the closed chest reads the quick-moved stack back | tested (`has(0,64,0) redstone x4`) |
| shift-click in the menu returns the stack to the player inventory | tested (`menu slot 303 -> 4 redstone in the inventory`) |
| a deposit into the last 54-slot menu slot (353) round-trips | tested (`lapis at 353`, `has ... x1`) |
| the same legs at the 27 default, last slot 326 (differential) | tested (`coal -> 304`, `prismarine_shard at 326`) |
| shift-click on an empty slot moves nothing | tested (`empty player slot 2 moved nothing`) |
| quick-craft drag (mode 5) | `blocked(ctl-quick-craft-drag)` (unchanged) |

**Package:** unchanged - `ports/enderstorage/enderstorage.hmod` **92,897 B**,
SHA-256 `b31f9e326afb4aee9963bb85ac12b2397346f6a9fa806ef0243c5c2d2ed48446`, 25
entries, no packed `Cargo.lock`; redeployed by `gh-slice.sh mirror` from the
`hmod-package-50404110966` artifact (`package-deployed.txt`). No changelog: no
version was made.

Visual: screenshots read-open 80 frame(s) across the two runs (41 in run 50404110966 from 42 files, 39 in run 50407741270 from 42 files; byte-identical duplicates read once), sha256 d58589ff88a1b2d2353b8edac23540d555399e1096514970006272ac2ef4353a, afa0ea26398d55a4c3e2fec4b56279d561c0cb497d7bca8b6a16d7833b74d334, 083dcd26bc898c5e7770db703b01d9e658366aac70e7be469e9f36cd69e136be (every hash in shots-<runid>/shot-verdict.txt), verdict recorded, PNGs deleted

CI: backend=github (ROUTE_DECISION backend=github kind=full runner_label=ubuntu-24.04); single backend: no other backend tried

Skills: superpowers/using-superpowers,test-driven-development,verification-before-completion; BeautifulRust/rust-best-practices

## The chest's block-menu quick-move at 54 and 27 (2026-12-19, pin `7ec3f5b`, evidence-only)

**Gate first (logged before any edit):**
`ports/_shared/evidence/enderstorage/topup-chest-quickmove/gate1-licence.log`,
`gate2-dispatch.log`, `gate3-merge-state.log`, `gate4-manifest-package.log`,
`gate5-route.log`, `gate6-regate-dyepads-grid.log`, `gate7-quickmove-surface.log`.
Licence `MIT` exit 0 (`enderstorage: MIT  status=ported -> dispatchable`);
dispatch OURS-on-main exit 0 (`registry -> OURS on main (status=ported): publish an
Update, never an Add`); `precheck-mod.py` exit 3 by design (already ported, continue it).
Merge state quoted from `gh` before any PR action: PR **#2733** (`state OPEN`,
`mergedAt` null, `Update enderstorage 0.2.22`, head `submit/enderstorage-0.2.18`),
main entry head **0.2.17**, so 0.2.18-0.2.22 ride the open PR and **0.2.23 was
unused** (no bump: evidence-only). Manifest 0.2.22; delivered package re-measured
**92,897 B**, SHA-256 `b31f9e32…`, 25 entries. Route
(`gh-slice.sh route enderstorage --kind full --dry-run`): `ROUTE_BACKEND=github`
(GH active 18/20, core 89%); both runs printed
`ROUTE_DECISION backend=github kind=full runner_label=ubuntu-24.04`.

**Re-gated neighbours at the same pin (`gate6`).** Still blocked: the dye pads
`blocked(dye-pad-subhit-region)` (`BlockHit` is `{point, face, inside}` only,
`horizon-mod-vocab/src/block/types.rs:320`; 0 sub-hit/retrace/indexed-voxel
matches in the vocab) and grid crafting `blocked(no-grid-in-prepare_item_craft)`
(`PrepareItemCraftEvent { player, name, pos }`,
`mod_api_generated.rs:15302`). No new surface.

**The quick-move surface (`gate7`).** `ctl click-slot SLOT [right] [shift]`
("shift moves the stack across", the ctl command reference);
`MenuClickedEvent { uuid, window, slot, button, mode }`
(`mod_api_generated.rs:11884`); the block menu's quick-move is the engine's own
path (`lan/menu.rs:995 quick_move`), and the port's `menu_clicked` handler
returns early unless the window is one of its pouch windows (`support.rs:1537`,
`:1581`), so no port hook is involved - the missing piece was the in-game
assertion.

**Evidence-only, no bump (no product change).** Nothing in `src/` changed and
`tools/e2e.sh` is not packed: what changed is the harness only (the legs below,
an `open_menu` failure diagnostic and the named `chestquickmove` inversion). The
package rebuilt on the runner is byte-identical to the delivered one in both
runs (`BUILD_CMP=identical`, `b31f9e32…`).

**In-game proof (hosted Tier G primary, GH backend, `gh-slice.sh`):** run
**50420478392** on `AdLf0208/ender_storage_1_8` branch
`test/github-actions-enderstorage` @ `3040193`, conclusion **success**. Quoted
from `e2e-human.log`:

```
== item_storage_size=2: quick-move in chest A's 54-slot block menu and the last slot (353) round-trips ==
  open_menu attempt 1 at 0,64,0: interact={"error":"the win screen is open; close it first (close, or click-button)"} screen={"screen":"win"}
  chest quick-move in: glowstone from player slot 0 -> menu slot 302
  has(0,64,0) minecraft:glowstone_dust x8: ok
  chest quick-move out: menu slot 302 -> the player inventory (8 glowstone)
  last slot 353: [{"count":1,"item":"minecraft:amethyst_shard","slot":353}]
  has(0,64,0) minecraft:amethyst_shard x1: ok
== item_storage_size=1 (default): quick-move in a 27-slot chest block menu and the last slot (326) round-trips ==
  chest quick-move at 27: phantom membrane from player slot 0 -> menu slot 300
  has(2,64,16) minecraft:phantom_membrane x6: ok
  chest quick-move at 27 out: menu slot 300 -> the player inventory (6 phantom membrane)
  last slot 326: [{"count":1,"item":"minecraft:echo_shard","slot":326}]
  has(2,64,16) minecraft:echo_shard x1: ok
```

- The 54-slot chest A menu: a shift-click in the player inventory deposits the
  stack into menu slot 302 (parsed from `ctl screen`), the closed chest reads it
  back, a shift-click in the menu returns it, and a deposit into the last menu
  slot 353 round-trips.
- The 27-slot differential: a fresh chest at 2,64,16 on a fresh frequency
  (yellow, in no other leg) runs the same legs, landing at 300 and round-tripping
  through the last 27-slot menu slot 326.
- Chest A's interact at 0,64,0 (the End exit portal's column, the 0.2.16
  finding) first read the win screen; the bounded retry closed it and opened the
  menu - a measured harness fact, recorded, not a port behaviour.
- Default leg `PASS` + `EXIT:0` (`e2e-human.log`); inverted SELFTEST
  `FAIL: (selftest, must fail) expected an empty container at 4,64,0; got
  [{"count":5,"item":"minecraft:diamond"}]` + `EXIT:1` (`e2e-selftest.log`).

**Named inversion (the hosted `selftest_name` input, the documented manual
`gh workflow run -f selftest_name=chestquickmove` fallback):** run
**50422552316** on the same branch, conclusion **success** - its default leg
`PASS` + `EXIT:0` again, and the inverted leg reached the new assertion and
failed as required:
`FAIL: (selftest: must fail) the chest quick-move carried the glowstone into the
54-slot menu at slot 302` + `EXIT:1` (`e2e-selftest.log`).

- Ladder in both runs: fmt EXIT:0, unit EXIT:0 (**92 passed**, 0 failed), clippy
  EXIT:0 (0 warnings), native-build EXIT:0; package built twice byte-identical
  (`BUILD_CMP=identical`, `b31f9e32…`), `check` EXIT:0, `fits`
  `7ec3f5b  made for` EXIT:0.
- Control/dialect secondary scripts are not run by the hosted entry template
  (`secondary_not_run_hosted: e2e-control.sh e2e-dialect.sh`).

| chest quick-move family | result |
|---|---|
| shift-click in the player inventory deposits into the 54-slot chest menu | tested (`glowstone player slot 0 -> menu slot 302`) |
| the closed chest reads the quick-moved stack back | tested (`has(0,64,0) glowstone x8`) |
| shift-click in the menu returns the stack to the player inventory | tested (`menu slot 302 -> 8 glowstone`) |
| a deposit into the last 54-slot menu slot (353) round-trips | tested (`amethyst at 353`, `has ... x1`) |
| the same legs at a 27-slot default chest menu, last slot 326 (differential) | tested (`phantom membrane -> 300`, `echo shard at 326`) |
| the quick-move assertion is fail-capable | tested (`SELFTEST=chestquickmove` -> `FAIL: (selftest: must fail) …` + `EXIT:1`) |
| quick-craft drag (mode 5) | `blocked(ctl-quick-craft-drag)` (unchanged) |

**Package:** unchanged - `ports/enderstorage/enderstorage.hmod` **92,897 B**,
SHA-256 `b31f9e326afb4aee9963bb85ac12b2397346f6a9fa806ef0243c5c2d2ed48446`, 25
entries, no packed `Cargo.lock`; redeployed by `gh-slice.sh mirror` from each
run's `hmod-package-<runid>` artifact (`package-deployed.txt` in both evidence
dirs). No changelog: no version was made.

Visual: screenshots read-open 29 frame(s) across the two runs (22 in run 50420478392 - every assertion-bearing frame: all 18 single-shot frames and the 4 panorama north faces; 7 in run 50422552316), sha256 b9fb176a4da0b144f180bd1f7935043a36b0f1425d7ffbae3c7f48f852af071d 65c0e5135094723468c5443d2e7fcb5291d58e457f58bcf8c460915233660d35 cfc73e0226267c2ced6c3f02644e1dd82ad5ec7adb1a272a50eb06b5d029afc2 0f5e8cf1fce4da2016c8576d9d72b1cf1e13f56bb3c637be169d1b5dc41470f3 1ff55c812e9e5caa82bca6fe0484ff7b4f860c24e0ea59b1a8daa7c10c702310 ff2e44afc3b62787970d8458d4b3186ca9c73cc328a55ba87e9c0e2dfdb2b949 17760fae69877389d41ee28948cdcd2da12f05ad36181e23a6d45b1fb4969050 2fbb5e4149f5d8083d16902eb4f3822b267bb818c9226e19c81eaa4c88115970 82d07ddd9eb12a7c6d2b553ca4ba38c342d0463e642f8ec8a377921ae9a87c46 a31453c205d5ccd5e1f1c2589236f4b339c4f989da40e0dbb569483001b052fc 8082e5a0dc8d990f164bfa607f9faa73d4b8cd470bb8e58e5f5f3a4a19cd4710 17f8a78633c5db49cbf772699a48f015ed4f8c7504d48724c02b8c65f74914a8 bc87c22d4e00bad2561e02c2615ab8a4c27e9679d52b39e55fe90e38b9cc664d 365d7cda3090364488115e9c8e8aa006d72b60d66bd360011721e0b122ef706e e300bfdfe018532059fce1f384951431b9549f424f12d7bee62a071c16cfb675 7c46ff46e2acccd0f8bdefc233747b1b97d14d3197c3cadc4a5be9fa41b9e629 0cac2bbe2bd68a6e9964d660a615eddc522915fe7bcfe6a857e8ace6fd3988df b5f9830e21467b6fa1846e92b9614c8635e31af011445a5f3d311130d192a801 49b6f07d54cf780e684affc458e826696cd7d633c32a0a95c7a59ef2da188033 9750db33a8acdf7f2c2689bf4de5ab52e4edc528ad03bce1fc0473d6326c6416 73603ebfa42f25c238cab873f4c911121203510e4dc3faf81cd7b054cabbd783 10aaa429f630c83e5bda2bda3502dc180eb8b1592e9880f7e1b6d2b274a3d8c5 f023fdae995bdadaa2d7df888120707654a6d5ff1d8b60e46ff466b88b70d45d 8efc4dee19e394282b7fa7f9052a12a2a373d8c30849bd32d0e58e9fc3e6a9dc 4bd157a4a8abdf8e2ab0a36f32dd2f709155e542834a1a31cb35f62baa5a9fa7 b61fa4bc7e6377b51b8884c8d4ba06cf3bc847daf71705f7f4b6fc223faf0c21 2de2f431b82df38a3664b7cd66ca6acb33ddb225822517f3822a2fcbe45124e6 6be939266eadc6e443e753a404f19264b31e02a02cdbee20c8cf7d13f4c68a84 d9fa1daaf894c2eb7de8e9e56a7ef9f4def7d20ac5a5e0b158f2121f0fda52b3, verdict recorded, PNGs deleted

CI: backend=github (ROUTE_DECISION backend=github kind=full runner_label=ubuntu-24.04); single backend: no other backend tried

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/none (no Rust change)

## The chest hopper/comparator at 54 slots (2026-12-19, pin `7ec3f5b`, evidence-only)

**Gate first (logged before any edit):**
`ports/_shared/evidence/enderstorage/topup-hopper-comparator-54/gate1-licence.log`,
`gate2-dispatch.log`, `gate2-precheck.log`, `gate3-merge-state.log`,
`gate4-manifest-package.log`, `gate5-route.log`, `gate6-regate-dyepads-grid.log`,
`gate7-container-surface.log`, `gate8-jar-census.log`, `gate9-readme-parity.log`.
Licence `MIT` exit 0 (`enderstorage: MIT  status=ported -> dispatchable`); dispatch
OURS-on-main exit 0 (`publish an Update, never an Add`); `precheck-mod.py` exit 3 by
design (already ported, continue it). Merge state quoted from `gh` before any PR action:
PR **#2733** (`state OPEN`, `mergedAt` null, `Update enderstorage 0.2.22`), main entry
head **0.2.17**, so 0.2.18-0.2.22 ride the open PR and **0.2.23 was unused** (no bump:
evidence-only). Manifest 0.2.22; delivered package re-measured **92,897 B**, SHA-256
`b31f9e32…`, 25 entries. Route (`gh-slice.sh route enderstorage --kind full --dry-run`):
`ROUTE_BACKEND=github` (GH active 13/20, core 75%); the runs carry
`ROUTE_DECISION backend=github kind=full runner_label=ubuntu-24.04` (push-triggered on
the prepared branch: the explicit dispatch was queue-refused, `queue backlog 21 >= 20`,
so the push run carried it).

**Re-gated neighbours at the same pin (`gate6`).** Still blocked: the dye pads
`blocked(dye-pad-subhit-region)` (`BlockHit` is `{point, face, inside}` only,
`horizon-mod-vocab/src/block/types.rs:320`; 0 sub-hit/retrace/indexed-voxel matches in
the vocab) and grid crafting `blocked(no-grid-in-prepare_item_craft)`
(`PrepareItemCraftEvent { player, name, pos }`, `mod_api_generated.rs:15302`). No new
surface.

**The container surface (`gate7`).** `Registrar::block_container(&BlockKey, ModContainer)`
exists at the pin (`horizon-mod-vocab/src/parts/default_capabilities.rs:36`);
`ModContainer` is `{ slots: usize, faces: [Vec<usize>; 6], inputs, outputs, menu }`
(`item/containers.rs:209`); the engine documents a cap of **256 slots**
(`native_hooks/base.rs:1082`) and supports `minecraft:generic_9x6` = 54
(`horizon-client-render/src/chunk/block_entity.rs:119`). The engine's view takes
`container.slots` (`machines/mod.rs:327`), its comparator signal loops `0..view.len()`
(`:649`), and the hopper path reads `c.faces[face]` (`:176`), `c.inputs` (`:458`) and
`c.outputs` (`:627`) - all size-generic. The port declares
`r.block_container(&chest, container())` (`support.rs:953`) with
`container_for(declared_slots())` (`:965-985`), and `declared_slots_from_disk` reads
`item_storage_size` from `config/enderstorage.cfg` at registration (`:147-163`;
`runtime::storage_size` maps 2 -> 54). The jar's container side is
`container/ContainerEnderItemStorage`, `tile/TileEnderChest` and `block/BlockEnderChest`
(`gate8`); hoppers and comparators ride the vanilla container paths.

**In-game proof (hosted Tier G primary, GH backend):** run **50433770786** on
`AdLf0208/ender_storage_1_8` branch `test/github-actions-enderstorage` @ `f22ad0b`,
conclusion **success**. Quoted from `e2e-human.log`:

```
  hopper push at 54: gold parsed at container slot 53 (the last is 53)
  menu at 54: gold at client slot 353
  comparator with items at 54: minecraft:comparator[facing=west,mode=compare,powered=true]
  empty(30,64,16): ok
  comparator after the pull at 54: minecraft:comparator[facing=west,mode=compare,powered=false]
  has(30,63,16) minecraft:gold_ingot x3: ok
...
  hopper push at 27: gold parsed at container slot 26 (the last is 26)
  menu at 27: gold at client slot 326
  comparator with items at 27: minecraft:comparator[facing=west,mode=compare,powered=true]
  empty(28,64,16): ok
  comparator after the pull at 27: minecraft:comparator[facing=west,mode=compare,powered=false]
  has(28,63,16) minecraft:gold_ingot x3: ok
```

- The 54 leg fills 53 slots, so the hopper above can only insert into the fifty-fourth
  (53); it does, the menu parses it at 353, the comparator reads powered, and after the
  lower hopper drains the chest the comparator is unpowered and the gold is in the lower
  hopper. The 27-slot run is the differential at its last slot (26 / menu 326).
- Default leg `PASS` + `EXIT:0`; inverted SELFTEST (generic) `FAIL: (selftest, must fail)
  expected an empty container at 4,64,0; got [{"count":5,"item":"minecraft:diamond"}]`
  + `EXIT:1`.
- Named inversion: run **50436505134** (manual `gh workflow run -f selftest_name=hopper54`,
  the documented fallback), conclusion success: the default leg `PASS` + `EXIT:0` and the
  inverted leg reached the new assertion and failed as required -
  `FAIL: (selftest: must fail) the hopper carried the gold into the 54-slot chest at slot 53`
  + `EXIT:1`.
- Ladder in both runs: fmt EXIT:0, unit EXIT:0 (**92 passed**, 0 failed), clippy EXIT:0
  (0 warnings), native-build EXIT:0; package built twice byte-identical
  (`BUILD_CMP=identical`, `b31f9e32…`), `check` EXIT:0, `fits` `7ec3f5b  made for` EXIT:0.

**README parity incident (fixed on the test branch, not a product change).** The first run
of this slice, **50428130585** @ `20f14d7`, was green but built package **93,016 B**
`a19a9186…`: `gh-slice.sh prepare` re-cuts the test branch from the author repo's `main`,
which carries a stale `README.md` (3,443 B: pin `0b14f8a`, build-slot text, renderers
called deferred), while the port tree's README is 2,946 B and correct.
`verify-sdk-package.py` flagged `package matches the tree: differs: README.md`. The tree's
README was committed to the test branch (`f22ad0b`) and the run repeated; the package came
back byte-identical to the delivered one. The author repo's `main` README is still stale -
the orchestrator should refresh it before the next `prepare`.

**Evidence-only, no bump (no product change).** Nothing in `src/` changed (the container
declaration and its 54-slot unit test `a_declared_size_changes_the_container_and_its_menu`
already existed), so no red unit run exists; `tools/e2e.sh` is not packed. The package
rebuilt on the runner is byte-identical to the delivered one (two builds identical), so
delivered 0.2.22 stays.

**Coverage of the family**

| chest hopper/comparator family | result |
|---|---|
| hopper above inserts past the 27-slot range into slot 53 at 54 | tested (`hopper push at 54: ... slot 53`) |
| the 54-slot menu shows the hopper's stack at client slot 353 | tested (`menu at 54: gold at client slot 353`) |
| comparator beside reads the fill | tested (`powered=true`) |
| hopper below pulls everything out | tested (`empty(30,64,16): ok`, `powered=false`, gold x3 in the lower hopper) |
| the same legs at 27, last slot 26 / menu 326 (differential) | tested |
| the new assertion is fail-capable | tested (`SELFTEST=hopper54` -> `FAIL: (selftest: must fail) ...` + `EXIT:1`) |
| quick-craft drag (mode 5) | `blocked(ctl-quick-craft-drag)` (unchanged) |

**Package:** unchanged - `ports/enderstorage/enderstorage.hmod` **92,897 B**,
SHA-256 `b31f9e326afb4aee9963bb85ac12b2397346f6a9fa806ef0243c5c2d2ed48446`, 25 entries, no
packed `Cargo.lock`; redeployed by `gh-slice.sh mirror` from both runs' `hmod-package-<runid>`
artifacts (`package-deployed.txt`). No changelog: no version was made.

Visual: screenshots read-open 78 frame(s) across the two runs (run 50433770786: 39 unique of 42 files; run 50436505134: 42 files, 39 new and 3 byte-identical to the first run; every hash in each run's shot-verdict.txt), sha256 01f35f2fc1f852b183b6ade7d77e55bf124a020f652cf36ffd58a68a4e79b0af 02ffa60fc472bf468b9f7402d953699f1cc00a2b39594dea25a40567ad599f2a 083dcd26bc898c5e7770db703b01d9e658366aac70e7be469e9f36cd69e136be 0eb92aa306db3bd933a7f5e2b3295b3a35e9d7ca39fef1a6e0b50e562875d381 10aaa429f630c83e5bda2bda3502dc180eb8b1592e9880f7e1b6d2b274a3d8c5 1a4cb4306386ccc27eed779afa8dd9cc6945737cfe8e6d2381aeaebdfbe57deb 1bb4dbc6cd565a8f62b473c1d9d71117c2a1b3c9e572d0e345df172aea563e1b 1d1947a0e4379e8320989b99e59da0a5da18b1a9dc3a657ea0e93164d06f4fc3 2a1ccf2ea7edc34c8cf1164b6039cec5bd9aa927b6242ac852a82ab96b4c254e 2ef17fe0b5ada33e781317cbd8853bd3cd0edbcf64f6d1482f53c71f45edeb56 3344cec0b91d9a51c0e420e4a6bfb23d82e662d9a9f597f5497d6cfe6307f342 35472337796fed1d446afab776244b252548a9368bad764ddb25a1dcffa14aa4 354b90611ae49d02ad3731735301ff8ee89c4caa2db847e117ef5eb74e340704 3b17bf93112173ae6e2bbccfbe49402096806ad759a0b23e289957c2dfdae8af 3bff9bb8615824b163cbffb9c8852cd52e4d176f9dbc2499324effcd54d04b1d 435ce0a005b5f6d6aa3b357c4f0efeeb44f0ff35e5c8cf37259f3b4a639ef7a5 44536bd62c2a89266ef240c45c614ab78ebc1ca80c1c34e6af5a03145d93299b 47bbd96d3fa7f53e87757544f7a94600ecf6bff1553065704712f92eb28a8389 4d1379c398e6225e91c0bfd02d519647403120ec2b6c457adccdc4918f76f9df 4e5fb51ae666233e0347c30a021580e68861da72d24565fcaa05f7db14cf18fd 4f14065b82011286bfb306bdd2ff916d3005da66e8eada71ad01abc90504b0a5 4fb1b99ace58b7180bbd7635663a3c50b4cce92b182201578c84db95d813b076 57dc141d80338f39786a428b5e51d207cf89f59746995497dd300aa08caaa5c3 5b2a5186b12c04d58d3534fdcc3a67b9a5be1237653cb5dc9df173319abcd39d 5b869f44aded7d63fcbe485cd124b744a2a3e4d6b61f498fa5f9d8ee33fec3b2 5c25457432a4610386de71be131de559c1c883c91c0b8fc4cc8966285edc9d41 5eeaa4f209b69c76e3fc22678f382894a7a26e692553e0f372e7040b2fa36b45 630af4b6482a7ee74e44e8b0e08cf9259edfadd72dce8f163833fa765af8e4d5 645252b061aec5688d02116ac59a6db19f6c406b60265be47d35cd0c3bdd7386 66ae314f1218a545f788bf454bffbd8eaaf6e6e48e43225af42f91a172a2ea90 67791f2eaf1760e951bba539cf34f0ac16c417064726b8d71fdf2534a786673e 6f54247a31928245c3c332b46130b93dc3b57cd9829d84d878b5407c3630358a 70fcb32043b683425ef3b23577dbbc54beacfdae52ecd608443a5afd894785fb 7565e81b6170ac69afe987241330e1b0c2fd6762f228686ccf9d40fc093d4c0a 77610a62fb368156102bb91ccb1d5f4d9dfde3656a2df328cf4f5db2476c3a19 7ffc8302a444fcefe7e83519ce0a5f4bdbcfc5210c5cdabbcbddbcf368e82f23 81649f7af7a527511c9556fae6fa905e07b2a333ab865e857b93a1479103fbc1 81cc060177ed88f43860d061be676bc0bc7544bf8b95640ef962ee69f67a0763 86b52d5770cbfeff58556ab119cc1f79223b46aa26a0003ec7384bd0182b96ba 8ad7fa5d46c740c1f73c4b1653b0b0ccdffb0f99976e776e6578bb6bd5799686 8c0bc872611daa134341625b1e65431975369c6aee6feb1574d28a5810803aa8 93dab90e0c9be286ad190a8634953ce7c3480977dc0b7985d7894af0a69c4967 9a9a2625d1c5f2277b3000cc2849380459904b989afa6c3a9b75cb0f00efb81e 9ac1d9d48f640e9f104b4d7055a6964d81e7467862bcab8cff064099ce6fa229 9c1a18c833cba91b6103347427656e7635938250d86b16a5435296862b1acdbf 9e497b9ac571db25ab7e1baf5a48a34103980000669aa8fd8da1e0221fe881d5 9f536c07077db59d9e6894a663a24170b8026f4e9223aa4e4f53511df7555f3c a08b0ba9013fe034d80fa6963aa5209ee4c6005d519567d2071445f4a73c3a77 a6cc0e71c46657aeed93cf720dba24ee8a9fff3472a4c84dcb494a5418618431 a7562e4cbedfd35026cf327be7af8857c7cb1cdcafc918445a836ae825937c2b a964c80da4dcf688d26198d4b5ae8e86b7c0f36bdc0f800b15e3113463d3fb08 a9a1acbe5ed7de86a8eda79ff4877ea594ddf3175ce43c1c318e8bf1cd605cbf b5f9830e21467b6fa1846e92b9614c8635e31af011445a5f3d311130d192a801 ba9e99f60fb14da08b67d8e65d60e89ecb5ecbe629b607d07438eff9d6de72d4 bd85d157425ef9912d909444f9e76a67fd67edb6194cd9c12ecdd4a2f4da7f18 bff72f1f707e09ae2ecdc1b76f26db95c5b633324198847714ea18e9893c5a99 c4fd7fdc444e5126c53fb0c035a3eb0da4172bc3e79378b61ea7be03a1777b2e c564684eb598b9f5b4df4a6496659ed1a8936983ffeae6833ba1d07440258528 c610a527fb74b5139adb706a53c30562a01a4ade6cbf6dcce0c466dbbc2e89f9 c6f7b5d5ccff5ef4754aed798b689d558c2073937b419b2d302d7aa85ae2ab9e ca987f33fce056e2e75747bf96a0e5f063d95ceaf59fe69ef95e964f7a19621e cc9c287a5d562c5738a3b39dd9ef459c79c55850a9a4203c6071e39d9b5818c9 cf5ed0696680c0ca6af4f6d0f17d81cc27f7da58f229def770ec5c44bf0b03d7 d2c8cae051a47722055fb19bab8d1a959ad641e05cb1bcff1f0796e863e732f6 d337eb38a7cca6aaa8cb2ce1bc50a6e11acdcd3fde4b12da8bce54b5829a7ecb d715d63515e51413b64f32fddffb794fba7177331943452e25e9fedc6477f88c d89f39830d75e77b319b01f9c6321b37cac9d7cde68f0abddde9cbc8d82a218c db01a0d107b0536954383874e3467492c9a16dfaeef7d0508fc9b4b9b953a855 dc09a831b13be1e7ffd088c7bc0ed68bf9a988cf05cefaa6e57eadefd586012f e1360c61e935a0f1c5d810eab66af96fcd12a46aaef176f204c5f6c6a7905f7e e5a7b2e424cf0ac909bc445b40254293a4ac0e06c2e7914e13cda44b515f4dd2 e6cdef501c446aa117c5b8efa2b03b311b188eec37c8b9dcf5bb63eb768657b0 e8edf3b3c4c81fe7a02ba1ac6524787826955ed78eb12e065fe9b129e333e4ae e96ff978e9bc9160c2f1e02a6f38512a21beeeaa3a133deb88f494a484dbc804 ed23e47f8e727c1186fc3d19f8d74fa64cfa2c7f928da077df3a89debac78cc0 ee69ff55e0ea42f75dff87b375e17c772ee906eb81f97f36e613db3fbd099ada efdb1b953c2468e8808a68133709ed7f3d346fbbb8e101c7ccc1cf9c30b93a24 f7ed056708492da0f79d69ace5025abd66199245aae35146496dbb948c592879, verdict recorded, PNGs deleted

CI: backend=github (ROUTE_DECISION backend=github kind=full runner_label=ubuntu-24.04); single backend: no other backend tried

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/none (no Rust change)

## The chest comparator's exact analog value at 54 and 27 slots (2026-12-19, pin `7ec3f5b`, evidence-only)

**Gate first (logged before any edit):**
`ports/_shared/evidence/enderstorage/topup-chest-comparator/gate1-licence-dispatch.log`,
`gate2-merge-state.log`, `gate5-route.log`, `gate6-regate-dyepads-grid.log`,
`gate7-comparator-surface.log`, `gate8-jar-census.log`.
Licence `MIT` exit 0 (`enderstorage: MIT  status=ported -> dispatchable`); dispatch OURS-on-main
exit 0 (`registry -> OURS on main (status=ported): publish an Update, never an Add`).
Merge state quoted from `gh` before any PR action: open `enderstorage` PR **#2733**
(`state OPEN`, `mergedAt` null, `Update enderstorage 0.2.22`, head `submit/enderstorage-0.2.18`),
main entry head **0.2.17**, so 0.2.18-0.2.22 ride the open PR and **0.2.23 is unused** (no bump:
evidence-only). Manifest 0.2.22 (`horizon-mod.toml`, `Cargo.toml`); delivered package re-measured
**92,897 B**, SHA-256 `b31f9e32…`, 25 entries. Route (`gh-slice.sh route enderstorage --kind full
--dry-run`): `ROUTE_BACKEND=groundbox` at the gate (GH circuit open, Sengi out of credits); the
dispatched run carried `ROUTE_DECISION backend=github kind=full runner_label=ubuntu-24.04`.

**Re-gated neighbours at the same pin (`gate6`).** Still blocked: the dye pads
`blocked(dye-pad-subhit-region)` (`BlockHit` is `{point, face, inside}` only,
`horizon-mod-vocab/src/block/types.rs:320`; 0 sub-hit/retrace/indexed-voxel matches in the vocab)
and grid crafting `blocked(no-grid-in-prepare_item_craft)` (`PrepareItemCraftEvent { player,
name, pos }`, `mod_api_generated.rs:15302`). No new surface.

**The comparator surface (`gate7`, GREEN).** The chest's comparator is the engine's own
container comparator: `fn signal(&self, view: &View)` (`machines/mod.rs:640`) is vanilla's
`AbstractContainerMenu.getRedstoneSignalFromContainer` - per slot `count / max_stack`, over
`view.len()` slots, `floor(min(1,total)*14) + (total > 0)`. The port declares the container at
`declared_slots()` (`support.rs:953` `r.block_container(&chest, container())`; `container_for`
`:969`; `declared_slots_from_disk` `:147` reads `item_storage_size` at registration), so the
denominator is the declared size. The wire read is the tank comparator leg's proven pattern
(`tools/e2e.sh:2258` `wire_power() { ctl block … | grep -o 'power=[0-9]*' …; }`, run 50172444055),
and the 54-slot container was proven in game at run 50433770786. No blocked symbol.

**The jar census (`gate8`).** `EnderStorage-1.21.1-2.13.0.191.jar`: 279 files, **0**
comparator-named entries - the chest's comparator is its container
(`ContainerEnderItemStorage`, `TileEnderChest`, `BlockEnderChest` present), matching the 0.2.20
jar derivation (`BlockEnderStorage.getAnalogOutputSignal` -> the chest's
`ItemHandlerHelper.calcRedstoneFromInventory`, the tank's own formula).

**No unit test, no red unit run: there is no runtime rule to write.** The chest's analog value
is the engine's container formula; the port's only contribution - the declared container size -
is already unit-tested (`a_declared_size_changes_the_container_and_its_menu`). What changed is
`tools/e2e.sh` only (not packed).

**Harness fact measured (not a port bug).** A direct `ctl container` write into the block
entity's slots sends no neighbour update (unlike a hopper): re-placing the comparator alone left
the wire at 0 (run **50461116190**, red: `FAIL: expected 8 on the wire for 27 full stacks in the
54-slot chest, got '0'`, while the chest read-back and info lines already showed the 27 stacks).
The leg now re-places **both** the comparator and the wire after the fills, and the read settles.

**In-game proof (hosted Tier G primary, GH backend, `gh-slice.sh`):** final run **50465263933** on
`AdLf0208/ender_storage_1_8` branch `test/github-actions-enderstorage` @ `fb8e872`, conclusion
**success** (`ROUTE_DECISION backend=github kind=full runner_label=ubuntu-24.04`). Quoted from
`e2e-human.log`:

```
  empty 54-slot chest on the wire: 0 (want 0; minecraft:redstone_wire[east=side,north=none,power=0,south=none,west=side])
  chest after the fills: 27 slots, 1728 items total
  info after the fills: Ender Chest: gray / gray / gray (27 slots used, 27 in the store)
  comparator: minecraft:comparator[facing=west,mode=compare,powered=true]
  wire: minecraft:redstone_wire[east=side,north=none,power=8,south=none,west=side]
  27 full stacks in the 54-slot chest on the wire: 8 (want 8 = floor(14 * 27 / 54) + 1)
  empty 27-slot chest on the wire: 0 (want 0; minecraft:redstone_wire[east=side,north=none,power=0,south=none,west=side])
  chest after the fills: 27 slots, 1728 items total
  info after the fills: Ender Chest: light_blue / light_blue / light_blue (27 slots used, 27 in the store)
  comparator: minecraft:comparator[facing=west,mode=compare,powered=true]
  wire: minecraft:redstone_wire[east=side,north=none,power=15,south=none,west=side]
  27 full stacks in the 27-slot chest on the wire: 15 (want 15 = floor(14 * 27 / 27) + 1)
  barrel comparator: minecraft:comparator[facing=west,mode=compare,powered=true], wire power: 15 (want 15)
```

- Default leg `PASS` + `EXIT:0` (`e2e-human.log`); inverted SELFTEST
  `FAIL: (selftest, must fail) expected an empty container at 4,64,0; got [{"count":5,"item":"minecraft:diamond"}]`
  + `EXIT:1` (`e2e-selftest.log`).
- Ladder in the same run: fmt EXIT:0, unit EXIT:0 (**92 passed**), clippy EXIT:0, native-build
  EXIT:0; package built twice byte-identical (`BUILD_CMP=identical`, both `b31f9e32…`), `check`
  EXIT:0, `fits` `7ec3f5b  made for` EXIT:0.
- Control/dialect secondary scripts are not run by the hosted entry template
  (`secondary_not_run_hosted: e2e-control.sh e2e-dialect.sh`).

| chest comparator family | result |
|---|---|
| empty chest reads 0 on the wire (54 and 27) | tested (`power=0`) |
| 27 full stacks in the 54-slot chest read 8 | tested (`power=8`, the half-full `floor(14*27/54)+1`) |
| the same 27 stacks in the 27-slot chest read 15 | tested (`power=15`; a wrong denominator fails one of the pair) |
| a vanilla barrel with 27 full stacks reads 15 | tested (the read-path control) |
| the comparator reads powered with the items | tested (`powered=true` on the quoted state) |
| a fractional stack counts `count/max_stack` | the engine formula (pin unit level); next slice below |
| the chest comparator at the 9-slot declaration | not asserted this slice |

**Package:** unchanged - `ports/enderstorage/enderstorage.hmod` **92,897 B**, SHA-256
`b31f9e326afb4aee9963bb85ac12b2397346f6a9fa806ef0243c5c2d2ed48446`, 25 entries, no packed
`Cargo.lock`; redeployed by `gh-slice.sh mirror` from the `hmod-package-50465263933` artifact
(`package-deployed.txt`). No changelog: no version was made.

Visual: screenshots read-open 43 frame(s) across the two runs (40 unique in the final run 50465263933 from 43 files, 3 byte-identical duplicates read once; the red run 50461116190's 3 frames), sha256 a6cc0e71c46657aeed93cf720dba24ee8a9fff3472a4c84dcb494a5418618431, 2d34d66db4efe6f98e574a055553fc62846066931734c0dfa0dc4aecd93c8d68, c4d3c9703d0a82ce1325d877e9bc21fcf9e4bfff5bc9edd1101c057fb734defd (all hashes in shots-50465263933/shots-verdict.txt and shots-50461116190/shots-verdict.txt), verdict recorded, PNGs deleted

CI: backend=github (ROUTE_DECISION backend=github kind=full runner_label=ubuntu-24.04); single backend: no other backend tried

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,verification-before-completion; BeautifulRust/rust-best-practices (loaded; no Rust change)

## The chest comparator's fractional stacks and the 9-slot declaration (2026-12-19, pin `7ec3f5b`, evidence-only)

**Gate first (logged before any edit):**
`ports/_shared/evidence/enderstorage/topup-chest-comparator-fractional/gate1-licence.log`,
`gate2-dispatch.log`, `gate3-merge-state.log`, `gate4-manifest-package.log`,
`gate5-route.log`, `gate6-regate-dyepads-grid.log`, `gate7-comparator-surface.log`,
`gate8-jar-census.log`.
Licence `MIT` exit 0 (`enderstorage: MIT  status=ported -> dispatchable`); dispatch
OURS-on-main exit 0 (`registry -> OURS on main (status=ported): publish an Update, never an Add`);
`precheck-mod.py` exit 3 by design (already ported, continue it). Merge state quoted from
`gh` before any PR action: PR **#2733** (`state OPEN`, `mergedAt` null,
`Update enderstorage 0.2.22`), main entry head **0.2.17**, so 0.2.18-0.2.22 ride the open PR
and **0.2.23 is unused** (no bump: evidence-only). Manifest 0.2.22; delivered package
re-measured **92,897 B**, SHA-256 `b31f9e32…`, 25 entries. Route
(`gh-slice.sh route enderstorage --kind full --dry-run`):
`ROUTE_BACKEND=github` (GH circuit open on a queue-stalled run, backlog 27 >= 20, Sengi
credits-exhausted, Groundbox held, Circle token invalid -> GH queued fallback; GH core 86%).

**Re-gated neighbours at the same pin (`gate6`).** Still blocked: the dye pads
`blocked(dye-pad-subhit-region)` (`BlockHit` is `{point, face, inside}` only,
`horizon-mod-vocab/src/block/types.rs:320`; 0 sub-hit/retrace/indexed-voxel matches in the
vocab) and grid crafting `blocked(no-grid-in-prepare_item_craft)` (`PrepareItemCraftEvent`
carries `player`/`name`/`pos` only). No new surface.

**The comparator surface (`gate7`, GREEN).** The chest's comparator is the engine's own
container comparator: `fn signal(&self, view: &View)` (`machines/mod.rs:640`) sums
`count/max_stack` per slot over `view.len()` slots and returns
`floor(min(1,total)*14) + (total > 0)` - so a fractional stack counts its fraction, not its
slot, and the denominator is the declared container size. The port declares
`r.block_container(&chest, container())` (`support.rs:953`) with
`container_for(declared_slots())` (`:969`), and `declared_slots_from_disk` (`:147`) reads
`item_storage_size` at registration. The wire read is the tank comparator leg's proven
pattern (`ctl block <wire> | grep -o 'power=[0-9]*'`). The jar census (`gate8`) found
**0** comparator-named entries in `EnderStorage-1.21.1-2.13.0.191.jar` (279 files) - the
chest's comparator is its container, matching the 0.2.20 derivation.

**No unit test, no red unit run: there is no runtime rule to write.** The fractional rule
and the container formula are the engine's; the port's only contribution - the declared
container size - is already unit-tested (`support.rs:3365`
`a_declared_size_changes_the_container_and_its_menu`). The new proof is the in-game leg,
made fail-capable by a named inversion.

**In-game proof (hosted Tier G primary, GH backend), run `50471510530` on
`AdLf0208/ender_storage_1_8` branch `test/github-actions-enderstorage` @ `52b5038`,
conclusion success.** Quoted from `e2e-human.log`:

```
  chest after the fills: 27 slots, 864 items total
  info after the fills: Ender Chest: light_gray / light_gray / light_gray (27 slots used, 27 in the store)
  wire: minecraft:redstone_wire[east=side,north=none,power=4,south=none,west=side]
  27 stacks of 32 in the 54-slot chest on the wire: 4 (want 4 = floor(14 * 27 x 32/64 / 54) + 1)
...
  info after the fills: Ender Chest: green / green / green (9 slots used, 9 in the store)
  wire: minecraft:redstone_wire[east=side,north=none,power=15,south=none,west=side]
  9 full stacks in the 9-slot chest on the wire: 15 (want 15 = floor(14 * 9 / 9) + 1)
  info after the fills: Ender Chest: brown / brown / brown (4 slots used, 4 in the store)
  wire: minecraft:redstone_wire[east=side,north=none,power=7,south=none,west=side]
  4 full stacks in the 9-slot chest on the wire: 7 (want 7 = floor(14 * 4 / 9) + 1)
...
  info after the fills: Ender Chest: purple / purple / purple (27 slots used, 27 in the store)
  wire: minecraft:redstone_wire[east=side,north=none,power=8,south=none,west=side]
  27 stacks of 32 in the 27-slot chest on the wire: 8 (want 8 = floor(14 * 27 x 32/64 / 27) + 1)
```

**Named inversion (`SELFTEST=comparatorfraction`, the hosted `selftest_name` input, the
documented manual `gh workflow run -f selftest_name=…` fallback):** the same run's inverted
leg reached the new assertion and failed as required -
`FAIL: (selftest: must fail) the 54-slot chest read 4 on the wire` + `EXIT:1`
(`e2e-selftest.log`), while its default leg was `PASS` + `EXIT:0`.

**In-game proof (the generic inversion), run `50476256996` on the same branch @ `52b5038`,
conclusion success** (the routed dispatch was admission-refused on the open GitHub circuit,
so the run was created by the documented manual `gh workflow run` fallback on the same
backend and branch):
- Ladder: fmt EXIT:0; unit EXIT:0 (**92 passed**, 0 failed); clippy EXIT:0 (**0 warnings**);
  prepare EXIT:0; native-build EXIT:0; package built twice byte-identical
  (`BUILD_CMP=identical`, `BUILD1_SHA256=BUILD2_SHA256=b31f9e32…`), `check` EXIT:0, `fits`
  `7ec3f5b  made for` EXIT:0.
- Default e2e: `PASS` + `EXIT:0` (`e2e-human.log`), the four new legs quoted above.
- Inverted SELFTEST: `FAIL: (selftest, must fail) expected an empty container at 4,64,0;
  got [{"count":5,"item":"minecraft:diamond"}]` + `EXIT:1` (`e2e-selftest.log`).
- Control/dialect secondary scripts are not run by the hosted entry template
  (`secondary_not_run_hosted: e2e-control.sh e2e-dialect.sh`).

| chest comparator family | result |
|---|---|
| a fractional stack counts `count/max_stack`: 27 half stacks read 4 in the 54-slot chest | tested (`power=4`; the 27 full stacks' 8 is the same-run differential) |
| the same 27 half stacks in the 27-slot chest read 8 | tested (`power=8`) |
| at the 9-slot declaration 9 full stacks read 15 | tested (`power=15`) |
| at the 9-slot declaration 4 full stacks read 7 | tested (`power=7`; a wrong 27 denominator would read 5 and 3) |
| the new assertion is fail-capable | tested (`SELFTEST=comparatorfraction` -> `FAIL: (selftest: must fail) …` + `EXIT:1`) |
| a stack of a 16-max item counted by its own max_stack | not asserted yet - next slice below |

**Package:** unchanged - `ports/enderstorage/enderstorage.hmod` **92,897 B**, SHA-256
`b31f9e326afb4aee9963bb85ac12b2397346f6a9fa806ef0243c5c2d2ed48446`, 25 entries, no packed
`Cargo.lock`; redeployed by `gh-slice.sh mirror` from the `hmod-package-50476256996`
artifact (`package-deployed.txt`). No changelog: no version was made.

Visual: screenshots read-open 81 frame(s) across the two runs (42 in run 50471510530; in run 50476256996 39 of 42 frames read again and 3 byte-identical to the first run's read once), sha256 b9fb176a4da0b144f180bd1f7935043a36b0f1425d7ffbae3c7f48f852af071d, 1d1947a0e4379e8320989b99e59da0a5da18b1a9dc3a657ea0e93164d06f4fc3, cb9abce94333d601b683fb6cbc1cce6ee3373383fd65df12b6fdfae83477e97e (every hash in shots-50471510530/shots-verdict.txt and shots-50476256996/shots-verdict.txt), verdict recorded, PNGs deleted

CI: backend=github (ROUTE_DECISION backend=github kind=full runner_label=ubuntu-24.04; dispatch admission refused circuit-open: queue-stalled, so the run was created by manual gh workflow run on the same backend and branch); single backend: no other backend tried

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices (loaded; no Rust change)

## Next slice

A stack of a 16-max item counted by its own `max_stack` (the formula's per-item
half): the chest comparator legs all use 64-max dirt, so a fixed `/64` would
still pass them. Gate first on the engine's `max_stack(&s)` reading an item's
own limit at this pin (the component `max_stack_size`), then prove it in game:
27 slots of 8 ender pearls (a 16-max item) in the 54-slot chest read **4** on
the wire (8/16 = half a slot each, the same 13.5 total as 27 x 32 dirt - a fixed
64 denominator would read **1**), and the same 27 stacks in the 27-slot chest
read **8** (fixed 64 would read 2), each as `ctl block <wire> | grep -o
'power=[0-9]*'`, with this slice's 32-dirt legs as the same-value differential.
The dye pads and grid crafting are re-gated at the next pin before other work.

## A 16-max item counted by its own max_stack (2026-12-19, pin `7ec3f5b`, evidence-only)

**Gate first (logged before any edit):**
`ports/_shared/evidence/enderstorage/topup-max-stack/gate1-licence-dispatch.log`,
`gate2-merge-state.log`, `gate3-route.log`, `gate4-regate-dyepads-grid.log`,
`gate5-max-stack-surface.log`, `gate6-jar-census.log`. Licence `MIT` exit 0
(`enderstorage: MIT  status=ported -> dispatchable`); dispatch OURS-on-main exit 0
(`registry -> OURS on main (status=ported): publish an Update, never an Add`).
Merge state quoted from `gh` before any PR action: PR **#2733** (`state OPEN`,
`mergedAt` null, `Update enderstorage 0.2.22`, head `submit/enderstorage-0.2.18`),
main entry head **0.2.17**, so 0.2.18-0.2.22 ride the open PR and **0.2.23 is
unused** (no bump: evidence-only). Manifest 0.2.22; delivered package re-measured
**92,897 B**, SHA-256 `b31f9e32…`, 25 entries. Route
(`gh-slice.sh route enderstorage --kind full --dry-run`): `ROUTE_BACKEND=github`
(GH circuit open on a queue-stalled run, backlog 38 >= 20, Sengi credits-exhausted,
Groundbox quota-exhausted, Circle token invalid -> GH queued fallback, core 93%).
The dispatch admission was then refused (circuit-open), so the runs were created
by manual `gh workflow run` on the same backend and branch (the documented
fallback), each printing `ROUTE_DECISION backend=github kind=full
runner_label=ubuntu-24.04`.

**Re-gated neighbours at the same pin (`gate4`).** Still blocked: the dye pads
`blocked(dye-pad-subhit-region)` (`BlockHit` is `{point, face, inside}` only,
`horizon-mod-vocab/src/block/types.rs:320`; 0 sub-hit/retrace/indexed-voxel files
in the vocab) and grid crafting `blocked(no-grid-in-prepare_item_craft)`
(`PrepareItemCraftEvent { player, name, pos }` only, `mod_api_generated.rs:15302`).
No new surface.

**The max-stack surface (`gate5`, GREEN).** The container comparator divides by
`self.max_stack(&s)` (`machines/mod.rs:286`), which is
`stack.max_stack_size(self.items)` - the stack's own `minecraft:max_stack_size`
component (a removed one being vanilla's default of 1), else the item's
(`horizon-items/src/item_data.rs:887-892`, the `own_max_stack_size` at
`:874`). An ender pearl's item limit is 16, so the engine reads 16 for it at
this pin; no blocked symbol. The jar census (`gate6`): the ported
`EnderStorage-1.21.1-2.13.0.191.jar` (279 files) has 0 max-stack or comparator
named entries - the rule is the engine's container formula, as at 0.2.20.

**No unit test, no red unit run: there is no runtime rule to write.** The
per-item max-stack count is the engine's; the port's only contribution - the
declared container size - is already unit-tested. What changed is
`tools/e2e.sh` only (not packed): `chest_comparator_leg` gained an ITEM
argument (default `minecraft:dirt`) and an OWNED mode (a click with the
config's live personal item first, so the leg runs on a fresh `colours@uuid`
store when the public store of the colours holds another leg's leftovers), and
the two pearl legs below.

**In-game proof (hosted Tier G primary, GH backend, the manual `gh workflow run`
fallback):** final run **50498489406** on `AdLf0208/ender_storage_1_8` branch
`test/github-actions-enderstorage` @ `2decf4a`, conclusion **success**. Quoted
from `e2e-human.log`:

```
  27 stacks of 8 (minecraft:ender_pearl) in the 54-slot chest on the wire: 4 (want 4 = floor(14 * 27 x 8/max_stack / 54) + 1)
  27 stacks of 8 (minecraft:ender_pearl) in the 27-slot chest on the wire: 8 (want 8 = floor(14 * 27 x 8/max_stack / 27) + 1)
```

- 27 stacks of 8 ender pearls are 27 x 8/16 = 13.5 full-stack equivalents - the
  same total as the 32-dirt legs in the same run (which read 4 and 8) - so the
  wire reads **4** in the 54-slot chest and **8** in the 27-slot one. A fixed
  `/64` denominator would read **1** and **2**: the same-value differential
  against the dirt legs plus that arithmetic makes the assertion per-item.
- Default leg `PASS` + `EXIT:0` (`e2e-human.log`); inverted SELFTEST
  `FAIL: (selftest, must fail) expected an empty container at 4,64,0; got
  [{"count":5,"item":"minecraft:diamond"}]` + `EXIT:1` (`e2e-selftest.log`).
- **Named inversion (`SELFTEST=comparatorpearl`, the hosted `selftest_name`
  input, the documented manual `gh workflow run -f selftest_name=…
  fallback`):** run **50503958291** on the same branch, conclusion success - its
  default leg `PASS` + `EXIT:0` again with both pearl legs at 4 and 8, and the
  inverted leg reached the new assertion and failed as required:
  `FAIL: (selftest: must fail) the 54-slot chest read 4 on the wire` + `EXIT:1`
  (`e2e-selftest.log`).

**Runs kept honestly (each red for a harness reason, not a port bug):**

- **50487421595** @ `8afd7c4`: the pearl leg's chest stood off the arena floor
  (x=-10 < the floor's -8), so its comparator read air and the wire 0
  (`FAIL: expected 4 on the wire for 27 stacks of 8 in the 54-slot chest, got '0'`),
  and the OWNED assign was not yet attempted.
- **50494287864** @ `7905265`: the OWNED assign used a diamond while the run's
  config at that point carries `personalItem=minecraft:emerald` (an earlier leg
  flips it), so the click assigned nothing
  (`FAIL: the chest at -8,64,22 was not made owned: Ender Chest: pink / pink /
  pink (0 slots used, 0 in the store)`). The helper now reads the live
  `personalItem` from the config file, and both pearl chests moved onto the
  floor (-8,64,22 and 4,64,22).

| 16-max comparator family | result |
|---|---|
| 27 stacks of 8 ender pearls read 4 in the 54-slot chest | tested (`power=4`; the 32-dirt leg reads 4 too, a fixed 64 would read 1) |
| the same 27 stacks read 8 in the 27-slot chest | tested (`power=8`; a fixed 64 would read 2) |
| the same-value differential against the 64-max dirt legs | tested (same run: 4 and 4, 8 and 8) |
| the new assertion is fail-capable | tested (`SELFTEST=comparatorpearl` -> `FAIL: (selftest: must fail) …` + `EXIT:1`, run 50503958291) |
| a stack over its own limit (clamped ratio) | not asserted; the engine clamps `total` to 1.0 (`machines/mod.rs:657`) |
| max_stack through the hopper's room limit | not asserted yet - next slice below |

**Package:** unchanged - `ports/enderstorage/enderstorage.hmod` **92,897 B**,
SHA-256 `b31f9e326afb4aee9963bb85ac12b2397346f6a9fa806ef0243c5c2d2ed48446`, 25
entries, no packed `Cargo.lock`; the runner built it twice byte-identical in
both runs (the "Package build x2 byte-identical" ladder step green,
`package-manifest.txt` `BUILD1_SHA256` = the deployed sha) and `gh-slice.sh
mirror` redeployed the same bytes (`package-deployed.txt`). No changelog: no
version was made.

**Ladder in both runs:** fmt `EXIT:0`, unit `EXIT:0` (**92 passed**, 0 failed),
clippy `EXIT:0` (0 warnings), native-build `EXIT:0`, package build x2 green,
`cargo horizon-mod check` `EXIT:0`, `cargo horizon-mod fits` `EXIT:0`
(`7ec3f5b  made for`). Final gates on the final bytes: `check-slice.py
enderstorage --strict` EXIT:0; `check-e2e-logs.py enderstorage --strict`
EXIT:0; `check-skills.py --notes ports/enderstorage --strict` EXIT:0;
`--vision` and `--ci` on this section and the report EXIT:0;
`verify-sdk-package.py enderstorage` 1/1 EXIT:0.

Visual: screenshots read-open 73 frame(s) across the two runs (38 unique of 42 files in run 50498489406; 35 new of 42 in run 50503958291, 7 byte-identical to the first run's read once), sha256 be3a892b1254e25b07f8ffa79e7aa9e8e90193ea6b010633c85c3afe8e334c56, a0fa03b31bfc6f6603bfb9c6e5249ec4b696bccc96a13b1409d42d238de552ea, ffcea20f577fb4352eb99f3e8a9fcc8b462048cf0fa55e534af4671a337513f2 (every hash in the two shots-verdict.txt and shots-manifest.txt files), verdict recorded, PNGs deleted

CI: backend=github (ROUTE_DECISION backend=github kind=full runner_label=ubuntu-24.04; dispatch admission refused circuit-open: queue-stalled, so the runs were created by manual gh workflow run on the same backend and branch); single backend: no other backend tried

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices (loaded; no Rust change)

## Next slice

The hopper's room limit with a 16-max item: `HopperBlockEntity.canMergeItems` /
`room(limit, current, stack)` uses the stack's own `max_stack` (the same
`ItemStack::max_stack_size`), so a hopper must stop at 16 for ender pearls
while it fills to 64 for dirt. Gate first on the hopper path's `max_stack`
(`machines/mod.rs` `max_stack_in` -> `max_stack`, already read) and prove it in
game: a chest slot holding 12 ender pearls (via `ctl container`), a hopper
above holding 8 (`ctl container <hopper> minecraft:ender_pearl 8`), one wait:
assert `ctl container <chest>` slot 0 is 16 and the hopper keeps 4, with a
dirt differential on the same rig (12 + 8 -> 20 in the chest, hopper 0) - a
fixed 64 limit would put all 8 in. The dye pads and grid crafting are
re-gated at the next pin before other work, as a `blocked(...)` slice is
re-checked at every pin.

## The hopper's room limit with a 16-max item (2026-12-20, pin `7ec3f5b`, evidence-only)

**Gate first (logged before any edit):**
`ports/_shared/evidence/enderstorage/topup-hopper-room/gate1-licence-dispatch.log`,
`gate2-merge-state.log`, `gate3-manifest-package.log`, `gate4-route.log`,
`gate5-hopper-max-stack-surface.log`, `gate6-jar-census.log`, `gate7-dispatch.log`,
`gate8-regate-dyepads-grid.log`. Licence `MIT` exit 0
(`enderstorage: MIT  status=ported -> dispatchable`); dispatch OURS-on-main exit 0
(`registry -> OURS on main (status=ported): publish an Update, never an Add`).
Merge state quoted from `gh` before any PR action: PR **#2733** (`state MERGED`,
`mergedAt 2026-12-20T10:59:11Z`, `Update enderstorage 0.2.22`, head
`submit/enderstorage-0.2.18`), main entry head **0.2.22**, **no open
`submit/enderstorage-*` PR**, so **0.2.23 is unused** (no bump: evidence-only).
Manifest 0.2.22; delivered package re-measured **92,897 B**, SHA-256
`b31f9e32…`, 25 entries. Route (`gh-slice.sh route enderstorage --kind full
--dry-run`): `ROUTE_BACKEND=github` (GH circuit open on a queue-stalled run,
backlog 16 >= 20 queued runs, Sengi credits-exhausted, Groundbox
quota-exhausted, Circle token invalid -> GH queued fallback, core 86%); the run
was created by manual `gh workflow run` on the same backend and branch (the
documented fallback).

**Re-gated neighbours at the same pin (`gate8`).** Still blocked: the dye pads
`blocked(dye-pad-subhit-region)` (`BlockHit` is `{point, face, inside}` only,
`horizon-mod-vocab/src/block/types.rs:320`; 0 sub-hit/retrace/indexed-voxel
files in the vocab) and grid crafting `blocked(no-grid-in-prepare_item_craft)`
(`horizon_mod_vocab::hooks::prepare_item_craft` declares the hook with
`out = "result"` only - no grid or ingredients). No new surface.

**The hopper's room surface (`gate5`, GREEN).** `HopperBlockEntity.addItem`
walks the target's slots (`add_item` -> `try_move_in_item` ->
`move_in_item`), and a slot's limit is `c.max_stack(&stack)` =
`stack.max_stack_size(self.items)` - the stack's own
`minecraft:max_stack_size` component, else the item's
(`horizon-items/src/item_data.rs:885-892`). An ender pearl's item limit is 16,
so the hopper fills that slot to 16, not 64; the remainder walks to the next
slot that can take it (`for slot in view.slots_to_add_iter(face)`), exactly as
vanilla's `addItem` spills into an empty slot. No hard-coded 64 anywhere in
the path (`grep` in `gate5`). The jar census (`gate6`): the ported
`EnderStorage-1.21.1-2.13.0.191.jar` (279 files, sha1 `5b5fc717…`) has 0
max-stack or comparator named entries - the rule is the engine's.

**No unit test, no red unit run: there is no runtime rule to write.** The
per-item room limit is the engine's; the port's contribution - the declared
container - is already unit-tested. What changed is `tools/e2e.sh` only (not
packed): a `hopper_room_leg` helper (a chest starts with 12 of an item in slot
0, a hopper above holds 8, one wait, then slot 0 must read the item's own max),
two legs (ender pearls with a 16 cap, dirt with 20 as the same-rig
differential), the chest-menu screenshot for read-open, and the named inversion
`hopperroom`.

**In-game proof (hosted Tier G primary, GH backend, the manual `gh workflow
run -f selftest_name=hopperroom` fallback):** run **50639884930** on
`AdLf0208/ender_storage_1_8` branch `test/github-actions-enderstorage` @
`e4bd0b8`, conclusion **success**. Quoted from `e2e-human.log`:

```
  hopper room (minecraft:ender_pearl): 12 + 8 -> chest slot 0 = 16 (want 16 = its max_stack), slot 1 = 4, chest total 20, hopper left 0
  hopper room (minecraft:dirt): 12 + 8 -> chest slot 0 = 20 (want 20 = its max_stack), slot 1 = 0, chest total 20, hopper left 0
```

- The pearls stop slot 0 at **16** (the item's max): a fixed 64 would read
  20. The four the slot cannot take are **not kept by the hopper** - they spill
  into the next empty slot (1), because `add_item` walks every reachable slot
  and the container declares all 27 on every face. The brief's expected
  "hopper keeps 4" is corrected by the artefact: the hopper hands all 8 over
  and slot 1 holds 4. The dirt leg is the same rig with a 64-max item: all 8
  merge into slot 0 (20), which is what a fixed 64 limit would have done for
  the pearls too - the same-value differential plus the 16 vs 20 arithmetic
  makes the cap per-item.
- Default leg `PASS` + `EXIT:0`; inverted SELFTEST (`SELFTEST=hopperroom`, the
  hosted `selftest_name` input): `FAIL: (selftest: must fail) the chest's slot
  0 held 16 of minecraft:ender_pearl` + `EXIT:1` - the new assertion is
  fail-capable.

**The first run kept honestly (red for a harness reason, not a port bug):**
**50636549149** @ `3eaad06` - the two hopper legs already read 16/4 and 20/0,
but the menu screenshot leg failed (`FAIL: the menu does not show 16 ender
pearls in its first slot: []`): the player still held an item, so the first
right-click was claimed by the port's item path instead of opening the menu.
The leg now clears the hand (`clear @s`) before opening; run 50639884930 is
the fixed one.

| hopper room family | result |
|---|---|
| 12 pearls + 8 pushed stop chest slot 0 at 16 | tested (`slot 0 = 16`; a fixed 64 would read 20) |
| the remaining 4 spill into the next slot, the hopper empties | tested (`slot 1 = 4`, `hopper left 0`) |
| 12 dirt + 8 pushed fill one slot to 20 (differential) | tested (`slot 0 = 20`, `hopper left 0`) |
| 20 items conserved across chest + hopper | tested (both legs `chest total 20`) |
| the new assertion is fail-capable | tested (`SELFTEST=hopperroom` -> `FAIL: (selftest: must fail) …` + `EXIT:1`) |
| a stack over its own limit (clamped ratio) | not asserted; the engine clamps `total` to 1.0 (`machines/mod.rs:657`) - next slice |

**Package:** unchanged - `ports/enderstorage/enderstorage.hmod` **92,897 B**,
SHA-256 `b31f9e326afb4aee9963bb85ac12b2397346f6a9fa806ef0243c5c2d2ed48446`, 25
entries, no packed `Cargo.lock`; the runner built it twice byte-identical
(`BUILD_CMP=identical`) and `gh-slice.sh mirror` redeployed the same bytes
(`package-deployed.txt`). No changelog: no version was made.

**Ladder in the green run:** fmt `EXIT:0`, unit `EXIT:0` (**92 passed**, 0
failed), clippy `EXIT:0` (0 warnings), native-build `EXIT:0`, package build x2
green, `cargo horizon-mod check` `EXIT:0`, `cargo horizon-mod fits` `EXIT:0`
(`7ec3f5b  made for`).

Visual: screenshots read-open 43 frame(s), sha256 49d7548dda38473238e6e8bd36ee1c08fc8f3cc66629aaf91ab1048397c014b2, aa26c4c66a935deb550360d51ea4349f0f8fff5e6cd679972e3f1a6785f18321, 1725197c1da5d7586185622e635bfd6176275b839e900ffdc54d06847e0c0607 (every hash in shots-manifest.txt and shot-verdict.txt), verdict recorded, PNGs deleted

CI: backend=github (ROUTE_DECISION backend=github kind=full runner_label=ubuntu-24.04; dispatch admission refused circuit-open: queue-stalled, so the run was created by manual gh workflow run on the same backend and branch); single backend: no other backend tried

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices (loaded; no Rust change)

## Next slice

The chest comparator's clamp for a stack over its own limit: `machines/mod.rs:657` clamps
the fill ratio to 1.0 (`total.min(1.0)`), because a mod can write a stack over its own
`max_stack`. Prove it in game: a chest on a fresh frequency with one slot written to 20 ender
pearls through the block entity's own saved items (`/data merge block <x> <y> <z>
{Items:[{Slot:0b,id:"minecraft:ender_pearl",Count:20b}]}`), a comparator beside it reading
**15** on the wire (`ctl block <wire>`), where an unclamped 20/16 ratio would read above 15 -
with a legal 16-pearl slot on the same rig as the same-value differential and `ctl container`
showing the 20. The dye pads and grid crafting are re-gated at the next pin before other
work, as a `blocked(...)` slice is re-checked at every pin.

## The chest comparator's clamp for a stack over its own limit (2026-12-20, pin `7ec3f5b`, evidence-only)

**Gate first (logged before any edit):**
`ports/_shared/evidence/enderstorage/topup-clamp/gate1-licence-dispatch.log`,
`gate2-merge-state.log`, `gate3-route.log`, `gate4-clamp-surface.log`,
`gate5-jar-census.log`. Licence `MIT` exit 0
(`enderstorage: MIT  status=ported -> dispatchable`); dispatch OURS-on-main exit
0 (`registry -> OURS on main (status=ported): publish an Update, never an Add`).
Merge state quoted from `gh` before any PR action: PR **#2733** (`state MERGED`,
`mergedAt 2026-12-20T10:59:11Z`, `Update enderstorage 0.2.22`, head
`submit/enderstorage-0.2.18`), main entry head **0.2.22**, **no open
`submit/enderstorage-*` PR**, so **0.2.23 is unused** (no bump: evidence-only).
Manifest 0.2.22; delivered package re-measured **92,897 B**, SHA-256
`b31f9e32…`, 25 entries. Route (`gh-slice.sh route enderstorage --kind full
--dry-run`): `ROUTE_BACKEND=github` (GH circuit open on a queue-stalled run,
backlog 21 >= 20, Sengi credits-exhausted, Groundbox quota-exhausted, Circle
token invalid -> GH queued fallback, core 95%); the dispatch admission was
refused (circuit-open), so the runs were created by the branch push and by
manual `gh workflow run` on the same backend and branch (the documented
fallback), each printing `ROUTE_DECISION backend=github kind=full
runner_label=ubuntu-24.04`.

**The clamp surface (`gate4`, GREEN).** `machines/mod.rs:648-658`:
`total += s.count / max_stack(&s)` per non-empty slot, then
`total /= view.len()`, then `(total.min(1.0) * 14.0).floor() +
i32::from(total > 0.0)`; `max_stack` is `stack.max_stack_size(self.items).max(1)`
(the stack's own component, else the item's). No blocked symbol. The
`## Next slice` shape it corrects: with **one** 20-pearl slot in the 27-slot
chest the average is 1.25/27 = 0.046, so the wire reads **1** - the clamp
changes nothing there; it only bites once the average over the declared slots
exceeds 1.0: 27 slots of 20 average 1.25 and read **15** clamped vs **18**
unclamped. The jar census (`gate5`): the ported
`EnderStorage-1.21.1-2.13.0.191.jar` (279 files, sha1 `5b5fc717…`) has 0
comparator/max-stack named entries.

**No unit test, no red unit run: there is no runtime rule to write.** The clamp
is the engine's; the port's declared container is already unit-tested. What
changed is `tools/e2e.sh` only (not packed): a `chest_saved_items_leg` helper
(writes SLOTS slots of COUNT ender pearls through the block entity's own saved
items, asserts the container keeps them and the wire value), the three legs
below, the clamp menu screenshot for read-open, and the named inversion
`clamp`.

**Measured (hosted Tier G primary, GH backend):** green run **50649684127** on
`AdLf0208/ender_storage_1_8` branch `test/github-actions-enderstorage` @
`26c2144`, conclusion **success**. Quoted from `e2e-human.log`:

```
  27 saved stacks of 20 ender pearls in the 27-slot chest: 27 slots, 540 total
  27 stacks of 20 (16-max) in the 27-slot chest on the wire: 15 (want 15 clamped; unclamped would read 18 = floor(14 * 27 x 20/16 / 27) + 1)
  27 saved stacks of 16 ender pearls in the 27-slot chest: 27 slots, 432 total
  27 stacks of 16 (16-max) in the 27-slot chest on the wire: 15 (want 15 clamped; unclamped would read 15 = floor(14 * 27 x 16/16 / 27) + 1)
  1 saved stacks of 20 ender pearls in the 27-slot chest: 1 slots, 20 total
  1 stacks of 20 (16-max) in the 27-slot chest on the wire: 1 (want 1 clamped; unclamped would read 1 = floor(14 * 1 x 20/16 / 27) + 1)
```

- The clamp is the difference between 18 and 15: the same 27 x 20 rig without
  it would read 18, while 27 legal 16-stacks read 15 - an over-full chest
  reads exactly like a legally full one, never above.
- The one-slot leg is the brief's literal shape, measured: **1**, as the
  arithmetic above says.
- Default leg `PASS` + `EXIT:0`; inverted `SELFTEST=1` leg `FAIL` + `EXIT:1`
  (the sharing assertion, unchanged).
- **Named inversion (`SELFTEST=clamp`, the hosted `selftest_name` input, the
  manual `gh workflow run -f selftest_name=clamp` fallback):** run
  **50657136046** on the same branch @ `26c2144`, conclusion **success** -
  its default leg `PASS` + `EXIT:0`, and the inverted leg reached the new
  assertion and failed as required:
  `FAIL: (selftest: must fail) the 27-slot chest read 15 on the wire` +
  `EXIT:1`.

**Red run kept honestly (harness, not the port):** **50646984266** @
`bdfcf81` - ladder green, e2e red at the new leg: the first write used the
legacy item shape `Count:20b` (a byte, capital C), which
`save::decode_mod_block_entity` round-trips through `encode_items` (lowercase
`count`, an int) and drops on a mismatch (`save.rs:1095-1127`), so the
container read 0 slots (`FAIL: the saved-items write did not land 27 slots
...`). The helper now writes the engine's canonical shape.

**Pin observation (one line):** the inverted run logged `Rejected block entity
writeback: entity type enderstorage:ender_chest, hook block_entity_tick,
reason InvalidStack` once - the engine refuses to write an over-limit stack
back through the host API, which is consistent with the comparator's clamp;
the block entity keeps the directly written values and the comparator reads
them.

| comparator clamp family | result |
|---|---|
| 27 over-limit stacks (20 of a 16-max item) read 15, not the unclamped 18 | tested (`power=15`; arithmetic 18) |
| legal 27 x 16 stacks read the same 15 (same-value differential) | tested (`power=15`) |
| one over-limit slot reads 1 (the 27-slot average) | tested (`power=1`) |
| the container keeps the over-limit 20s (540 total) and the menu shows them | tested (`27 slots, 540 total`; `clamp-menu-pearls.png`) |
| the assertion is fail-capable | tested (`SELFTEST=clamp` -> `FAIL: (selftest: must fail) ...` + `EXIT:1`, run 50657136046) |

**Package:** unchanged - `ports/enderstorage/enderstorage.hmod` **92,897 B**,
SHA-256 `b31f9e326afb4aee9963bb85ac12b2397346f6a9fa806ef0243c5c2d2ed48446`, 25
entries, no packed `Cargo.lock`; the runner built it twice byte-identical
(`BUILD_CMP=identical`) in both runs and `gh-slice.sh mirror` redeployed the
same bytes (`package-deployed.txt`). No changelog: no version was made.

**Ladder in the green run:** fmt `EXIT:0`, unit `EXIT:0` (**92 passed**, 0
failed), clippy `EXIT:0` (0 warnings), native-build `EXIT:0`, package build x2
green, `cargo horizon-mod check` `EXIT:0`, `cargo horizon-mod fits` `EXIT:0`
(`7ec3f5b  made for`).

Visual: screenshots read-open 83 frame(s) across the three runs (3 from the red run 50646984266, 44 in run 50649684127, 36 new of 44 in run 50657136046 with 8 byte-identical to the first run's read once), sha256 4a19fc15b0eb1a24a0fb93b99fbc68c5f8d1cfb83b3bb8f580e00050c4e3a94e, 2bde76f7d9901c9d5898b3dc2a33431333e06016e96495cb33ecabb029551745, 8272d30c2bff8efe3b04f84b666f1cd8d46d5fb92be730a3335a766631a8b954 (every hash in the three shots-manifest.txt and shots-verdict.txt files), verdict recorded, PNGs deleted

CI: backend=github (ROUTE_DECISION backend=github kind=full runner_label=ubuntu-24.04; dispatch admission refused circuit-open: queue-stalled, so the runs were created by the branch push and by manual gh workflow run on the same backend and branch); single backend: no other backend tried

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices (loaded; no Rust change)

## Next slice

The hopper's room limit with a stack over its own limit: `room(limit, current,
stack)` caps at the item's `max_stack`, so a hopper holding 20 ender pearls
(written with `ctl container <hopper> minecraft:ender_pearl 20`) above an empty
chest must move only 16 into slot 0 and keep 4, where 20 dirt move all 20 -
prove it with `ctl container <chest>` slot 0 = 16 and `ctl container <hopper>` =
4 for the pearls, and 20/0 for the dirt differential on the same rig. The dye
pads and grid crafting are re-gated at the next pin before other work, as a
`blocked(...)` slice is re-checked at every pin.

## The hopper's room limit with a stack over its own limit (2026-12-20, pin `7ec3f5b`, evidence-only)

**Gate first (logged before any edit):**
`ports/_shared/evidence/enderstorage/topup-hopper-over/gate1-licence-dispatch.log`,
`gate2-merge-state.log`, `gate3-manifest-package.log`, `gate4-route.log`,
`gate5-hopper-max-stack-surface.log`,
`gate6-jar-census.log`, `gate7-dispatch.log`, `gate8-regate-dyepads-grid.log`.
Licence `MIT` exit 0 (`enderstorage: MIT  status=ported -> dispatchable`);
dispatch OURS-on-main exit 0 (`registry -> OURS on main (status=ported):
publish an Update, never an Add`). Merge state quoted from `gh` before any PR
action: PR **#2733** (`state MERGED`, `mergedAt 2026-12-20T10:59:11Z`,
`Update enderstorage 0.2.22`), main entry head **0.2.22**, **no open
`submit/enderstorage-*` PR**, so **0.2.23 is unused** (no bump: evidence-only).
Manifest 0.2.22; delivered package re-measured **92,897 B**, SHA-256
`b31f9e32…`, 25 entries. Route (`gh-slice.sh route enderstorage --kind full
--dry-run`): `ROUTE_BACKEND=github` (GH queued backlog >= 20; Cloudflare
ineligible; Sengi credits-exhausted; Groundbox quota-exhausted; Circle token
invalid), so the run was created by manual `gh workflow run` on the same
backend and branch (the documented fallback).

**Re-gated neighbours at the same pin (`gate8`).** Still blocked: the dye
pads `blocked(dye-pad-subhit-region)` (`BlockHit` is `{point, face, inside}`
only, `horizon-mod-vocab/src/block/types.rs:320`; 0 sub-hit/retrace/indexed
files in the vocab) and grid crafting `blocked(no-grid-in-prepare_item_craft)`.
No new surface.

**The hopper's room surface (`gate5`, GREEN).** `max_stack`
(`machines/mod.rs:286-287`) is `stack.max_stack_size(self.items).max(1)` -
the stack's own `minecraft:max_stack_size` component, else the item's
(`horizon-items/src/item_data.rs:887-892`); `max_stack_in` (`:295-300`) is
`container.min(self.max_stack(stack))`. The hopper's `add_item` (`:1085`)
walks `slots_to_add_iter(face)` and `move_in_item` (`:970`) caps a slot at
`max_stack_in` (`vanilla_max` at `:984`). `eject_into` (`:1647`) takes **one**
item per transfer (`take_one` + `add_item`) and the hopper then cools down 8
ticks. No hard-coded 64 in the path. The jar census (`gate6`): the ported
`EnderStorage-1.21.1-2.13.0.191.jar` (279 files, sha1 `5b5fc717…`) has 0
max-stack/comparator/hopper named entries - the rule is the engine's.

**No unit test, no red unit run: there is no runtime rule to write.** The
per-item room limit is the engine's; the port's contribution - the declared
container - is already unit-tested (92 tests). What changed is `tools/e2e.sh`
only (not packed): `hopper_room_leg` gained optional `START`/`PUSHED`
arguments (defaults 12/8 keep the existing calls), the wait now scales
(`PUSHED * 8 + 80` ticks) because each eject moves one item per 8-tick
cooldown, slot 1 is asserted, and two new legs run the over-limit shape on
the same rig, with the chest-menu screenshot for read-open and the named
inversion `hopperover`.

**In-game proof (hosted Tier G primary, GH backend):** run **50671469880** on
`AdLf0208/ender_storage_1_8` branch `test/github-actions-enderstorage` @
`234504f`, conclusion **success**. Quoted from `e2e-human.log`:

```
  hopper room (minecraft:ender_pearl): 0 + 20 -> chest slot 0 = 16 (want 16 = its max_stack), slot 1 = 4 (want 4), chest total 20, hopper left 0
  hopper room (minecraft:dirt): 0 + 20 -> chest slot 0 = 20 (want 20 = its max_stack), slot 1 = 0 (want 0), chest total 20, hopper left 0
```

- Slot 0 stops at **16** for the pearls (the item's max): a fixed 64 would
  read 20. The four it cannot take spill into slot 1. The dirt leg is the
  same rig with a 64-max item: all 20 merge into slot 0.
- The brief's expected "hopper keeps 4" is a **transfer-rate** artefact, not
  the room rule: the first run's fixed 120-tick wait left 4 in the hopper
  because `eject_into` moves one item per 8-tick cooldown; with the wait
  scaled to the pushed count the hopper hands all 20 over. Slot 0 reads 16
  either way.
- Default leg `PASS` + `EXIT:0`; inverted SELFTEST (`SELFTEST=hopperover`, the
  hosted `selftest_name` input): `FAIL: (selftest: must fail) the chest's slot
  0 held 16 of minecraft:ender_pearl` + `EXIT:1` - the new assertion is
  fail-capable.

**The first run kept honestly (red for a harness reason, not a port bug):**
**50668424078** @ `eb63655` - ladder success, the default e2e failed at the
new pearl leg: `hopper room (minecraft:ender_pearl): 0 + 20 -> chest slot 0 =
16 (want 16 = its max_stack), slot 1 = 0, chest total 16, hopper left 4` +
`FAIL: the hopper kept 4 of minecraft:ender_pearl: the next empty slot should
take them`. Root cause: the 120-tick wait was sized for the 8-item leg; one
eject moves exactly one item and then the hopper cools down 8 ticks
(`eject_into` above). Fixed by scaling the wait and asserting the complete
transfer.

| hopper over-limit family | result |
|---|---|
| 20 pearls pushed into an empty chest stop slot 0 at 16 | tested (`slot 0 = 16`; a fixed 64 would read 20) |
| the 4 remaining pearls spill into the next slot | tested (`slot 1 = 4`) |
| 20 dirt on the same rig merge all 20 into slot 0 | tested (`slot 0 = 20`, `slot 1 = 0`) |
| 20 items conserved across chest + hopper | tested (`chest total 20`, `hopper left 0`, both legs) |
| the new assertion is fail-capable | tested (`SELFTEST=hopperover` -> `FAIL: (selftest: must fail) …` + `EXIT:1`) |

**Package:** unchanged - `ports/enderstorage/enderstorage.hmod` **92,897 B**,
SHA-256 `b31f9e326afb4aee9963bb85ac12b2397346f6a9fa806ef0243c5c2d2ed48446`, 25
entries, no packed `Cargo.lock`; the runner built it twice byte-identical
(`BUILD_CMP=identical`) and `gh-slice.sh mirror` redeployed the same bytes
(`package-deployed.txt`). No changelog: no version was made.

**Ladder in the green run:** fmt `EXIT:0`, unit `EXIT:0` (**92 passed**, 0
failed), clippy `EXIT:0` (0 warnings), native-build `EXIT:0`, package build x2
green (`BUILD_CMP=identical`), `cargo horizon-mod check` `EXIT:0`, `cargo
horizon-mod fits` `EXIT:0` (`7ec3f5b  made for`).

Visual: screenshots read-open 45 frame(s), sha256 7f2ab2fc00ee14959fc272067ff18228a1b11228da5376df288df0bfcb586f13, 8949904971eb9badd67edf7dfc0de255c22ab6891e57698a69a9b33fb7fbd927, 783fcc2998ca72d56ac93fc2a83bc0129bb70a2d45748653696242240cb35b6c (every hash in shots-manifest.txt and shot-verdict.txt), verdict recorded, PNGs deleted

CI: backend=github (ROUTE_DECISION backend=github kind=full runner_label=ubuntu-24.04; dispatch admission refused circuit-open: queue-stalled, so the run was created by manual gh workflow run on the same backend and branch); single backend: no other backend tried

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices (loaded; no Rust change)

## Next slice

The hopper's room limit with a 1-max item (the ender pouch, `max_stack 1`):
the same helper with `ITEM=minecraft`-side `enderstorage:ender_pouch`, `CAP=1`,
`START=0`, `PUSHED=5` - slot 0 must hold exactly 1 pouch, slots 0-4 one each
and the hopper empty (a fixed 64 would merge all 5 into slot 0), with dirt as
the same-rig differential. Prove it in game: `ctl container <chest>` slot 0
count 1 and the chest total 5, `ctl container <hopper>` empty, and the named
`SELFTEST=pouchroom` inversion reading `(selftest: must fail) the chest's slot
0 held 1`. The dye pads and grid crafting are re-gated at the next pin before
other work, as a `blocked(...)` slice is re-checked at every pin.

## The hopper's room limit with a 1-max item (the ender pouch) (2026-12-21, pin `7ec3f5b`, evidence-only)

**Gate first (logged before any edit):**
`ports/_shared/evidence/enderstorage/topup-pouch-room/gate1-licence-dispatch.log`,
`gate2-merge-state.log`, `gate3-manifest-package.log`, `gate5-regate-dyepads-grid.log`.
Licence `MIT` exit 0 (`enderstorage: MIT  status=ported -> dispatchable`); dispatch
OURS-on-main exit 0 (`registry -> OURS on main (status=ported): publish an Update, never an
Add`); `precheck-mod.py` exit 3 by design (already ported, continue it). Merge state
quoted from `gh` before any PR action: no open `enderstorage` PR, main entry head
**0.2.22**, so **0.2.23 is unused** (no bump: evidence-only). Manifest 0.2.22 /
`[native] horizon = 7ec3f5b46c…` (no recut); delivered package re-measured **92,897 B**,
SHA-256 `b31f9e32…`, 25 entries. Route (`gh-slice.sh route enderstorage --kind full
--dry-run`): `ROUTE_BACKEND=github` (GH queued backlog 26 >= 20; Cloudflare ineligible;
Sengi credits-exhausted; Groundbox quota-exhausted; Circle token invalid -> GH queued
fallback, core 96%); dispatch admission was then refused (`queue-backlog`), so the runs
were the push-triggered run and a manual `gh workflow run` (the documented fallback) on
the same backend and branch, each printing `ROUTE_DECISION backend=github kind=full
runner_label=ubuntu-24.04`.

**Re-gated neighbours at the same pin (`gate5`).** Still blocked: the dye pads
`blocked(dye-pad-subhit-region)` (`BlockHit` is `{point, face, inside}` only,
`horizon-mod-vocab/src/block/types.rs:320-327`; 0 sub-hit/retrace/indexed-voxel matches in
the SDK api-source) and grid crafting `blocked(no-grid-in-prepare_item_craft)`
(`horizon-mod-vocab/src/hooks/prepare_item_craft.rs` declares `out = "result"` only - no
grid inputs). No new pin, no new surface.

**The room surface (measured in the run).** The hopper path is the engine's:
`HopperBlockEntity.add_item` walks the reachable slots and each slot is capped at
`max_stack_in` = `container.min(max_stack(stack))`, where `max_stack` is the stack's own
`minecraft:max_stack_size` component else the item's
(`horizon-items/src/item_data.rs:885-892`). The ender pouch is declared
`max_stack_size: 1` (`data/enderstorage/horizon/item/ender_pouch.json:3`), so a hopper
hands it over one per slot. The jar census recorded in the earlier sections stands: the
ported `EnderStorage-1.21.1-2.13.0.191.jar` has 0 max-stack/hopper named entries - the
rule is the engine's.

**No unit test, no red unit run: there is no runtime rule to write.** The per-item room
limit is the engine's; the port's contribution - the declared container - is already
unit-tested (92 tests). What changed is `tools/e2e.sh` only (not packed):
`hopper_room_leg` now asserts every slot the stack spills into (the expected per-slot
spread `min(cap, remaining)` with its item id) and clamps the slot-1 expectation to the
cap - the old single slot-1 read could not tell a 1-max spread - plus the pouch leg, the
dirt differential, the chest-menu screenshot and the named inversion `pouchroom`.

**In-game proof (hosted Tier G primary, GH backend):** run **50678479937** on
`AdLf0208/ender_storage_1_8` branch `test/github-actions-enderstorage` @ `7a8e863`,
conclusion **success** (`ROUTE_DECISION backend=github kind=full
runner_label=ubuntu-24.04`). Quoted from `e2e-human.log`:

```
== the hopper's room limit with a 1-max item (the ender pouch) ==
  hopper room (enderstorage:ender_pouch): 0 + 5 -> chest slot 0 = 1 (want 1 = its max_stack), slot 1 = 1 (want 1), chest total 5, hopper left 0
  hopper room (minecraft:dirt): 0 + 5 -> chest slot 0 = 5 (want 5 = its max_stack), slot 1 = 0 (want 0), chest total 5, hopper left 0
```

- The five pouches sit one per slot (the helper asserted slots 0-4 each hold exactly one
  `enderstorage:ender_pouch`): a fixed 64 would have merged all five into slot 0. The dirt
  leg is the same rig with a 64-max item: all five merge into slot 0 - the differential.
- Default leg `PASS` + `EXIT:0` (`e2e-human.log`); inverted SELFTEST (`SELFTEST=pouchroom`,
  the hosted `selftest_name` input): `FAIL: (selftest: must fail) the chest's slot 0 held 1
  of enderstorage:ender_pouch` + `EXIT:1` (`e2e-selftest.log`), while its default leg
  passed again - the new assertion is fail-capable.

**Kept honestly:** in the named-inversion run, attempt 1 (`e2e-selftest-1.log`) failed at
the pre-existing 54-slot hopper menu leg (`FAIL: the 54-slot menu does not show the
hopper's gold at slot 353: []`), a harness flake in a leg this slice did not touch, so the
template's bounded retry re-ran it; attempt 2 reached the pouchroom inversion and failed
as required. Also measured: a `setblock` at a position already holding the leg's mod
block reports `Could not set the block`, and the leg still starts from an empty chest
because the frequency switch commits the old contents and adopts the new empty store
(the same lines appear in the delivered over-limit legs).

| hopper room (1-max) family | result |
|---|---|
| 5 pushed pouches give one per slot (0-4), not five in slot 0 | tested (`slot 0 = 1`, slots 0-4 asserted one each) |
| the hopper empties | tested (`hopper left 0`) |
| 5 items conserved across chest + hopper | tested (`chest total 5`) |
| 5 dirt on the same rig merge into slot 0 (differential) | tested (`slot 0 = 5`, `slot 1 = 0`) |
| the new assertion is fail-capable | tested (`SELFTEST=pouchroom` -> `FAIL: (selftest: must fail) …` + `EXIT:1`) |
| a 1-max *block* item (a chest or tank item) in the hopper | not asserted; the pouch is the 1-max item this slice proves |

**Package:** unchanged - `ports/enderstorage/enderstorage.hmod` **92,897 B**, SHA-256
`b31f9e326afb4aee9963bb85ac12b2397346f6a9fa806ef0243c5c2d2ed48446`, 25 entries, no
packed `Cargo.lock`; the runner built it twice byte-identical (`BUILD_CMP=identical`) in
both runs and `gh-slice.sh mirror` redeployed the same bytes (`package-deployed.txt`). No
changelog: no version was made.

**Ladder in both runs:** fmt `EXIT:0`, unit `EXIT:0` (**92 passed**, 0 failed), clippy
`EXIT:0` (0 warnings), native-build `EXIT:0`, package build x2 green, `cargo horizon-mod
check` `EXIT:0`, `cargo horizon-mod fits` `EXIT:0` (`7ec3f5b  made for`).

Visual: screenshots read-open 92 frame(s) across the two runs (46 in run 50678479937 and 46 in run 50683412675), sha256 1d153b7ab892a7c9803a17c7aa3548890531ba8f69e9fb281cd1b4e45c9123b7, 664c6afd479b5ba9c3f3f0dbafaec14e0588b885698583a91cca8189be909408 (every hash in each run's shots-manifest.txt and shot-verdict.txt), verdict recorded, PNGs deleted

CI: backend=github (ROUTE_DECISION backend=github kind=full runner_label=ubuntu-24.04); single backend: no other backend tried

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices (loaded; no Rust change)

## The hopper's room limit with the block items (2026-12-21, pin `7ec3f5b`, evidence-only)

**Gate first (logged before any edit):**
`ports/_shared/evidence/enderstorage/topup-block-room/gate1-licence.log`,
`gate1-dispatch.log`, `gate3-route.log`, `gate4-max-stack-surface.log`,
`gate6-jar-census.log`. Licence `MIT` exit 0 (`enderstorage: MIT status=ported -> dispatchable`);
dispatch OURS-on-main exit 0 (`registry -> OURS on main (status=ported): publish an Update, never an
Add`). Merge state quoted from `gh` before any PR action: no open `enderstorage` PR, main entry head
**0.2.22**, so **0.2.23 is unused** (no bump: evidence-only). Manifest 0.2.22 /
`[native] horizon = 7ec3f5b46c…` (no recut); delivered package re-measured **92,897 B**, SHA-256
`b31f9e32…`, 25 entries. Route (`gh-slice.sh route enderstorage --kind full --dry-run`):
`ROUTE_BACKEND=github` (GH queued backlog 20 >= 20; Cloudflare ineligible; Sengi credits-exhausted;
Groundbox quota-exhausted; Circle token invalid -> GH queued fallback, core 90%), and the run was a
manual `gh workflow run` on the same backend and branch (the documented fallback), printing
`ROUTE_DECISION backend=github kind=full runner_label=ubuntu-24.04`.

**Re-gated neighbours at the same pin (`gate4`/`gate5`).** Still blocked: the dye pads
`blocked(dye-pad-subhit-region)` (`BlockHit` is `{point, face, inside}` only,
`horizon-mod-vocab/src/block/types.rs:320-327`; 0 sub-hit/retrace/indexed-voxel matches in the SDK
api-source) and grid crafting `blocked(no-grid-in-prepare_item_craft)`
(`horizon-mod-vocab/src/hooks/prepare_item_craft.rs:9` declares `out = "result"` only - no grid
inputs). No new pin, no new surface.

**The brief's cap was wrong, measured before the run.** The brief prescribed
`hopper_room_leg -4 64 -8 "white lime white" enderstorage:ender_chest 1 '' 0 3`, i.e. a 1-max block
item. The artefact says otherwise (`gate4-max-stack-surface.log`): a block's item is a copy of its
template's item entry (`horizon-client/src/mod_content.rs:1708-1730`: `max_stack_size: None`), and
only a declared `max_stack_size` is patched onto it (`:2051-2053`); neither block declaration sets
one, and the prepared 26.3 `items.json` reads `max_stack_size` **64** for `minecraft:barrel` and
`minecraft:cauldron` (16 for the pearl, 1 for the bundle). Upstream's `ItemEnderStorage extends
BlockItem` has no `stacksTo` override either (javap). So `enderstorage:ender_chest` and
`enderstorage:ender_tank` are **64-max**, and the leg runs `CAP=64 START=60 PUSHED=8`: a 1-max item
would read slot 0 = 1 and fail the assertion, so the corrected numbers are the ones that can fail.

**No unit test, no red unit run: there is no runtime rule to write.** The per-item room limit is the
engine's; the port's contribution - the declared container - is already unit-tested (92 tests). What
changed is `tools/e2e.sh` only (not packed): the new block-item leg (chest item then the tank item on
the same rig), the chest-menu frame with its read-open screenshot and the named inversion
`blockroom`.

**In-game proof (hosted Tier G primary, GH backend):** run **50712874156** on
`AdLf0208/ender_storage_1_8` branch `test/github-actions-enderstorage` @ `c824768`, conclusion
**success** (`ROUTE_DECISION backend=github kind=full runner_label=ubuntu-24.04`). Quoted from
`e2e-human.log`:

```
  hopper room (enderstorage:ender_chest): 60 + 8 -> chest slot 0 = 64 (want 64 = its max_stack), slot 1 = 4 (want 4), chest total 68, hopper left 0
  hopper room (enderstorage:ender_tank): 60 + 8 -> chest slot 0 = 64 (want 64 = its max_stack), slot 1 = 4 (want 4), chest total 68, hopper left 0
```

- Slot 0 fills to exactly the item's own 64 and the 4 that do not fit spill into slot 1 (the
  helper asserts every spilled slot and the item id in it); the hopper hands everything over.
- The tank item on the same rig is the second registered block item - its item is the cauldron's.
- The chest menu frame reads slot 300 = 64 `enderstorage:ender_chest`, slot 301 = 4.
- Default leg `PASS` + `EXIT:0` (`e2e-human.log`); inverted SELFTEST (`SELFTEST=blockroom`, the
  hosted `selftest_name` input): `FAIL: (selftest: must fail) the chest's slot 0 held 64 of
  enderstorage:ender_chest` + `EXIT:1` (`e2e-selftest.log`) - the new assertion is fail-capable.
  The same run carries both legs (RUN_SELFTEST=true in the prepared workflow).

| block-item room family | result |
|---|---|
| hopper fills slot 0 to 64 for `enderstorage:ender_chest` | tested (`slot 0 = 64`) |
| the 4 it cannot take spill into the next slot, same item | tested (`slot 1 = 4`) |
| the hopper empties and 68 are conserved | tested (`hopper left 0`, `chest total 68`) |
| the same for `enderstorage:ender_tank` | tested (`slot 0 = 64`, `slot 1 = 4`, hopper left 0) |
| the chest menu draws the 64 + 4 the container read | tested (`clamp`-style frame, slot 300 = 64, 301 = 4) |
| the new assertion is fail-capable | tested (`SELFTEST=blockroom` -> `FAIL: (selftest: must fail) …` + `EXIT:1`) |
| a block item's cap is its own, not a fixed 64 | not discriminated from dirt (both 64); the 16-max pearl and 1-max pouch legs above are the discrimination |

**Package:** unchanged - `ports/enderstorage/enderstorage.hmod` **92,897 B**, SHA-256
`b31f9e326afb4aee9963bb85ac12b2397346f6a9fa806ef0243c5c2d2ed48446`, 25 entries, no packed
`Cargo.lock`; the runner built it twice byte-identical (`BUILD_CMP=identical`) and
`gh-slice.sh mirror` redeployed the same bytes (`package-deployed.txt`). No changelog: no version
was made.

**Ladder in the run:** fmt `EXIT:0`, unit `EXIT:0` (**92 passed**, 0 failed), clippy `EXIT:0`
(0 warnings), native-build `EXIT:0`, package build x2 green (`BUILD_CMP=identical`),
`cargo horizon-mod check` `EXIT:0`, `cargo horizon-mod fits` `EXIT:0` (`7ec3f5b  made for`).

Visual: screenshots read-open 47 frame(s), sha256 47e69aafa6e511f9cf9de0a00d92593c01e3b9101a83bafd7981aee680253b67, 906990d9493f5b1554b8bcd031883e9d74b964255c263ef6c11ef594b1d6ed3d (all 47 in shots-50712874156/shots-manifest.txt and topup-block-room/shot-verdict.txt), verdict recorded, PNGs deleted

CI: backend=github (ROUTE_DECISION backend=github kind=full runner_label=ubuntu-24.04); single backend: no other backend tried

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,verification-before-completion; BeautifulRust/rust-best-practices (loaded; no Rust change)

## Next slice

The pin-gated re-checks are the next gateable work (gap 4 and gap 6, plus the tank-fill pin gap):
re-gate the dye pads and grid crafting at the next pin, and the tank fill by a full bucket, before
other work, as a `blocked(...)` slice is re-checked at every pin. If the tank-fill write is kept at
a new pin, the proof is the recorded one: `minecraft:water 1000 mB` on both tanks of a channel
after one water-bucket click, then a bucket drained back. If a pin stamps a sub-hit/retrace or grid
input, the dye pads' assertion is: aim at one pad of a chest, click a dye, assert only that band
changed (parsed `info`) and exactly one dye was consumed, with the next-band cycle as the
counterfactual.

## Pin-gated re-gate at 7ec3f5b: tank fill, dye pads, grid crafting (2026-12-21, pin `7ec3f5b`, evidence-only, no bump)

**Gate first (logged before any edit):**
`ports/_shared/evidence/enderstorage/topup-regate/gate1-licence.log`,
`gate2-dispatch.log`, `gate3-dyepads.log`, `gate4-gridcrafting.log`,
`gate5-tankfill.log`, `gate6-tankfill-ingame.log`, `jar-inventory.log`,
`main-entry.toml`. Licence `MIT` exit 0 (`enderstorage: MIT  status=ported ->
dispatchable`); dispatch OURS-on-main exit 0 (`registry -> OURS on main
(status=ported): publish an Update, never an Add`). Merge state quoted from `gh`
before any PR action: no open `enderstorage` PR; `mods/enderstorage.toml` on
`main` head **0.2.22** (PR #2733 `Update enderstorage 0.2.22` merged
2026-12-20T10:59:11Z), so 0.2.23 would be the next unused version - not taken:
no product change. Manifest 0.2.22; delivered package re-measured **92,897 B**,
SHA-256 `b31f9e32…`, 25 entries. Jar re-measured:
`EnderStorage-1.21.1-2.13.0.191.jar`, **279 files**, sha1 `5b5fc717…`.

**No new pin since the previous re-gate** (the pin is `7ec3f5b`), so the three
families were re-derived at the same pin:

- **Dye pads: `blocked(dye-pad-subhit-region)`.** `BlockHit` is `{point:
  [f64; 3], face: [i32; 3], inside: bool}` only
  (`horizon-mod-vocab/src/block/types.rs:320-327`; the core twin at
  `horizon-core/src/geometry/mod.rs:297`), and `grep -rniE
  'sub_?hit|retrace|indexed_?voxel'` over the SDK api-source finds **0**
  matches. The next-band dye cycle stands in.
- **Grid crafting: `blocked(no-grid-in-prepare_item_craft)`.**
  `PrepareItemCraftEvent` carries `player`, `name`, `pos` only
  (`generated/mod_api_generated.rs:15302-15306`), and the hook declares
  `out = "result"` only (`hooks/prepare_item_craft.rs`): the result can be
  replaced, the grid inputs cannot be read.
- **Tank fill by a full bucket: kept at 7ec3f5b, asserted.** The `fill_bucket`
  hook is at the pin, `resolve_tank_pos` is in the source (`src/support.rs:2570`,
  its test `a_bucket_heard_beside_the_tank_resolves_to_the_tank` at `:3440`), and
  `tools/e2e.sh` asserts the real behaviour: both white tanks `minecraft:water
  1000 mB, 1000 mB in the store` after one water-bucket click, the blue channel
  empty, nothing poured, then a bucket drained back. Quoted from the standing
  hosted run **50712874156** (the latest green run on the delivered bytes):

```
  info(18,64,0): Ender Tank: white / white / white (minecraft:water 1000 mB, 1000 mB in the store, signal 0, pressure off, dial normal)
  info(22,64,0): Ender Tank: white / white / white (minecraft:water 1000 mB, 1000 mB in the store, signal 0, pressure off, dial normal)
  info(20,64,4): Ender Tank: blue / blue / blue (empty 0 mB, 0 mB in the store, signal 0, pressure off, dial normal)
  beside the tank: minecraft:air
```

  and the drain-back click (`inventory_change: {"minecraft:bucket": -1,
  "minecraft:water_bucket": 1}`); default leg `PASS` + `EXIT:0`
  (`e2e-human.log:1406`), inverted SELFTEST `FAIL` + `EXIT:1`
  (`e2e-selftest.log:1162`).

**No hosted dispatch this slice (evidence-only).** Route (`gh-slice.sh route
enderstorage --kind full --dry-run`) read `ROUTE_BACKEND=github` with
`GH_HEALTH=unavailable circuit-open: queue-stalled ...`, `GH queued backlog 47 >=
20`, Sengi `credits-exhausted`, Groundbox `quota-exhausted`, CircleCI token
invalid. The queue is saturated and no product byte or new assertion changed, so
a new run would only add backlog; the standing green run above is the hosted
evidence (the 0.2.21 cauldron precedent: route observation only, recorded not
dispatched). The delivered package is byte-identical to the one that run built
twice (`BUILD1_SHA256 = BUILD2_SHA256 = PACKAGE_SHA256 = b31f9e32…`,
`package-manifest.txt`), so no bytes are unproven.

**No unit test, no red unit run: there is no runtime rule to write.** The two
families stay blocked and the tank rule already has its unit test and its
in-game assertion.

| family | result |
|---|---|
| tank fill by a full bucket at 7ec3f5b | tested (standing hosted run 50712874156: 1000 mB both white tanks, blue empty, nothing poured, drained back, `EXIT:0`; SELFTEST `EXIT:1`) |
| dye pads: aim at one pad, only that band changes | `blocked(dye-pad-subhit-region)` - `BlockHit` point/face/inside only, 0 sub-hit/retrace matches |
| grid crafting carrying the colours | `blocked(no-grid-in-prepare_item_craft)` - player/name/pos only |
| quick-craft drag (mode 5) | `blocked(ctl-quick-craft-drag)` (unchanged) |

**Package:** unchanged - `ports/enderstorage/enderstorage.hmod` **92,897 B**,
SHA-256 `b31f9e326afb4aee9963bb85ac12b2397346f6a9fa806ef0243c5c2d2ed48446`, 25
entries, no packed `Cargo.lock`. No changelog: no version was made.

**Observation for the orchestrator (not changed here):** the registry entry on
`main` still describes the tank as not storing fluid ("The tank does not store
fluid at this pin") - stale since 0.2.11; the entry belongs to the publish route,
not this slice.

Visual: headless (evidence-only re-gate: no in-game leg ran this slice - the tank-fill assertion is quoted from the standing hosted run 50712874156 and the dye-pad/grid families stay blocked), no frames, no visual claim

CI: backend=none (no CI dispatch this slice: evidence-only re-gate at the same pin with no product change; route dry-run read GH circuit-open queue-stalled with backlog 47, Sengi credits-exhausted, Groundbox quota-exhausted, Circle token invalid; the standing hosted run 50712874156 on the delivered bytes is quoted as the hosted evidence); single backend: no other backend tried

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices (loaded; no Rust change)

## Next slice

The store's flush on world save and container close (gap 8: "A crash can lose up
to one second of store changes (the debounced write)"): gate first on
`world_saved` (API 306 at 7ec3f5b, per the repin audit) and on the
container-close moment reaching `support`'s store write, then flush
`frequencies.dat`/`tanks.dat` there instead of only on the one-second debounce.
It fits machines (the store write is the port's block-entity/world-lifecycle
glue, the same surface it uses today). Proof assertion, in game: deposit an item
into a chest, run `save-all` (or close the menu), then kill the game process
inside the debounce window and relaunch - the chest must read the item back
(today the write can be lost), with the same sequence without the flush as the
counterfactual. The dye pads and grid crafting are re-gated at the next pin
first, as a `blocked(...)` slice is re-checked at every pin.

## The store's flush on world save and menu close (gap 8) (2026-12-21, pin `7ec3f5b`, 0.2.23)

**Adopted, not duplicated.** The implementation, the e2e flush leg and the hosted runs were
already on disk from an earlier session of this slice (the src edits at 14:42 local, the
harness at 18:00, the green run at 16:01Z); this respawned session verified them against the
artefacts, read-open all 47 frames of the green run and wrote this record. The delivered bytes
are the ones the recorded run built: `package-manifest.txt` has
`BUILD1_SHA256 = BUILD2_SHA256 = PACKAGE_SHA256 = 1c484641…` and `package-deployed.txt`
deployed the same sha to `ports/enderstorage/enderstorage.hmod`.

**Gate first (logged before any edit, re-run 2026-12-22):**
`ports/_shared/evidence/enderstorage/topup-flush/gate1-licence.log`,
`gate2-dispatch.log`, `gate3-merge-state.log`, `gate4-manifest-package.log`,
`gate5-regate.log`. Licence `MIT` exit 0 (`enderstorage: MIT  status=ported ->
dispatchable`); dispatch OURS-on-main exit 0 (`registry -> OURS on main (status=ported):
publish an Update, never an Add`). Merge state quoted from `gh` before any PR action:
**no open `enderstorage` PR** (`gh pr list -R horizon-rust/horizon-mods --state open
--search enderstorage` -> `[]`), `mods/enderstorage.toml` on `main` head **0.2.22**
(sha256 `b31f9e32…`), so **0.2.23 is unused** and is this slice's version. Manifest
0.2.23 / `[native] horizon = 7ec3f5b46c…` (no recut); delivered package re-measured
**93,887 B**, SHA-256 `1c484641cbc670945bf4ce553638ae439a8d0c7a960bab8fb75fca029f6686ea`,
25 entries, no packed `Cargo.lock`. Jar re-measured:
`EnderStorage-1.21.1-2.13.0.191.jar`, **279 files**, sha1 `5b5fc717…`.

**Re-gated neighbours (`gate5-regate.log`).** No new pin since the 2026-12-21 re-gate, and the
two blocked families were re-derived at 7ec3f5b anyway: the dye pads stay
`blocked(dye-pad-subhit-region)` (`BlockHit` is `{point, face, inside}` only,
`horizon-mod-vocab/src/block/types.rs:320-327`; 0 sub-hit/retrace/indexed-voxel matches in the
SDK api-source) and grid crafting stays `blocked(no-grid-in-prepare_item_craft)`
(`hooks/prepare_item_craft.rs` declares `out = "result"` only - no grid inputs).

**The surface.** `world_saved` is at the pin (`horizon-mod-vocab/src/hooks/world_saved.rs`,
API 306; `WorldSavedEvent { wait }` - `wait` is true when chunk writes were flushed). The
pouch menu's `menu_closed` event reaches the port's `on_menu_closed`. The store write had one
trigger, the one-second debounce in `server_tick` (`SAVE_INTERVAL_TICKS = 20`).

**TDD red first (hosted):** run **50796536578** on branch `test/github-actions-enderstorage`
@ `229edbf8` (`red-run-50796536578.log`): fmt `EXIT:0`, unit `EXIT:101` with
`error[E0425]: cannot find function `flush_store` in this scope` from the new
`support::tests` test, and the e2e job skipped by the `needs: ladder` gate. Kept honestly:
**50794810813** was fmt-only red (`Diff in src/support.rs:3379`, `EXIT:1` - no test
evidence). Two later e2e reds were **harness** reds on the same package bytes
(`1c484641`), not product reds: **50803188402** (`FAIL: the world save did not flush the
redstone to the store file (world_saved has no store write)` - the old harness did not
control the debounce window or the deposit slot) and **50815962549** (`FAIL: the light_blue
light_blue brown store is not empty at the start of the flush leg`). The delivered harness
waits on the debounce's own write before depositing, uses fixed menu slots, pre-checks the
flush store is empty and uses the unique `light_blue light_blue brown` triple.

**Implementation:**
- `support.rs`: `flush_store()` writes both store files now when they are dirty
  (`save_store`/`save_tanks` each write only a dirty store and clear its flag); the
  `world_saved` hook and `on_menu_closed` (for a pouch window the port opened) call it; the
  `server_tick` debounce stays as the backstop. One test:
  `a_flush_writes_the_dirty_store_now_and_leaves_a_clean_one_alone` (a dirty store is
  written and left clean, an in-memory change nobody marked dirty stays off the disk, the
  next dirty flush writes it; a world of the test's own under the temp dir).
- `lib.rs`: implements `world_saved` (the hook table lists it as 306).
- Manifest/Cargo version 0.2.23.

**In-game proof (hosted Tier G primary, GH backend):** run **50840803388** on
`AdLf0208/ender_storage_1_8` branch `test/github-actions-enderstorage` @ `412bd04f`,
conclusion **success**. Quoted from `e2e-human.log`:

```
  the debounce wrote minecraft:gold_ingot after ~0 ticks
  the debounce wrote minecraft:lapis_lazuli after ~10 ticks
  crashing the game: kill -9 8905
  the debounce wrote minecraft:coal after ~2 ticks
```

- A redstone deposit made inside the debounce window was **absent from
  `frequencies.dat` on disk** before `ctl save` and **present right after it**: the save
  wrote it, not the debounce (the window was started by the debounce's own write).
- The SIGKILL crash counterfactual: after relaunch the debounced gold and the world-saved
  redstone read back from the file, while the quartz deposited inside the window (never
  saved, never closed) is **gone** - so the assertion can fail in both directions.
- An emerald deposited inside a fresh window was absent before `ctl close` and present
  after it: the menu close flushes.
- The run's PASS line ends: `… and the store was written to disk by the debounce, at once
  by save-all and by the pouch menu's close, and a SIGKILL inside the debounce window kept
  the flushed deposits while the unflushed one was lost`. Default leg `PASS` + `EXIT:0`;
  the inverted SELFTEST leg `FAIL: (selftest, must fail) expected an empty container at
  4,64,0; got [{"count":5,"item":"minecraft:diamond"}]` + `EXIT:1` (`e2e-selftest.log`).
- Ladder in the same run: fmt `EXIT:0`, unit `EXIT:0` (**93 passed**, 0 failed - the 92
  before this slice plus the flush test), clippy `EXIT:0` (0 warnings), native-build
  `EXIT:0`; the package was built twice byte-identical (`BUILD_CMP=identical`),
  `cargo horizon-mod check` `EXIT:0` and `fits` `EXIT:0` on the pin.

| store flush family | result |
|---|---|
| a world save writes the dirty store at once | tested (`ctl save`: redstone absent before, present after) |
| a pouch menu close writes it at once | tested (emerald absent before `ctl close`, present after) |
| the debounce stays the backstop | tested (gold and lapis written by the debounce; the pre-save absences prove the flush is the writer) |
| a crash inside the window loses only the unflushed change | tested (SIGKILL: gold + redstone read back, quartz gone) |
| the unit rule: dirty flushes, clean does not | unit-tested (`a_flush_writes_the_dirty_store_now_and_leaves_a_clean_one_alone`) |
| `tanks.dat` flushed by the same call | not separately asserted (the item store is the asserted half; the tank file write is the pre-existing `save_tanks` path, already proven by the relaunch legs) |
| `SELFTEST=flush` named inversion | not run in the recorded runs; the generic inverted SELFTEST leg ran (`EXIT:1`), and the flush assertion's fail-capability is the in-run crash counterfactual |

**Package:** `ports/enderstorage/enderstorage.hmod` **93,887 B**, SHA-256
`1c484641cbc670945bf4ce553638ae439a8d0c7a960bab8fb75fca029f6686ea`, 25 entries, no
packed `Cargo.lock`; deployed from run 50840803388's `hmod-package` artifact
(`package-deployed.txt`), `verify-sdk-package.py enderstorage` 1/1.

Visual: screenshots read-open 47 frame(s), sha256 1f378f92df038a4b99f1161a719b7759ad5cd068fc397ce1d4e280f18c2c3ad2 (shots-manifest), dae86662f5c9e21371e326c1dae5b33ae631aa0cc2820166edfe92fc2e73f6ae (shot-verdict), verdict recorded, PNGs deleted

CI: backend=github (ROUTE_DECISION backend=github kind=full runner_label=ubuntu-24.04); single backend: no other backend tried

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

### Changelog (0.2.23)

> **0.2.23 - the store survives a crash.** `frequencies.dat` and `tanks.dat` are now
> written at once when the world saves (`world_saved`) and when a pouch menu closes,
> instead of only on the one-second debounced write; the debounce stays as the
> backstop. A crash right after a save or a close cannot lose what was already
> committed. Built against SDK `7ec3f5b` / mixins `e59da909` for 26.3.

## Next slice

The tank half of this flush (the coverage row `tanks.dat` above): assert in game that a
world save and a pouch menu close write `tanks.dat` too, with the crash counterfactual.
Gate first on the tank store's dirty flag reaching `save_tanks` from the same
`flush_store`; then prove it: place two tanks on a fresh non-uniform frequency, pour a
water bucket (`info` reads `minecraft:water 1000 mB` on both), `ctl save`, SIGKILL inside
the debounce window, relaunch - both tanks must read `1000 mB` back, while a second bucket
poured after the save and before the kill must be lost. The dye pads and grid crafting are
re-gated at the next pin first (both still `blocked(...)` at 7ec3f5b).

## The tank half of the store flush (top-up slice) (2026-12-22, pin `7ec3f5b`, evidence-only, no bump)

**Outcome: `blocked(in-game-flush-window)` - the tank half is not proven in game.** The product already
carries the tank flush and is unchanged; this slice's job was the in-game assertion, and no hosted run
reached the final assertions green. No version was selected or reused: `main` head is 0.2.22 and
**PR #3528** (`submit/enderstorage-0.2.23`, opened 2026-12-22T00:13:56Z) carries 0.2.23, so an
evidence-only slice keeps the delivered 0.2.23 bytes and bumps nothing.

**Gate first (all exit 0, logged before any edit; `ports/_shared/evidence/enderstorage/topup-tank/`):**
`gate1-licence.log` (MIT -> dispatchable), `gate2-dispatch.log` (OURS on main -> Update, never Add),
`gate3-merge-state.log` (PR #3528 open; main head 0.2.22, sha256 `b31f9e32…`),
`gate4-manifest-package.log` (manifest 0.2.23; delivered package **93,887 B**, sha256
`1c484641cbc670945bf4ce553638ae439a8d0c7a960bab8fb75fca029f6686ea`, 25 entries, no packed
`Cargo.lock`; the jar is `ports/_shared/licence-cache/EnderStorage-1.21.1-2.13.0.191.jar`),
`gate5-regate.log` (pin check timed out offline, exit 124 - no pin decision this slice; the dye
pads/grid crafting blockers at `7ec3f5b` stand from the 2026-12-21 re-gate: `prepare_item_craft`
declares `out = "result"` only) and `gate6-tank-dirty-path.log` (below).

**The tank dirty-flag gate (code path, `gate6-tank-dirty-path.log`).** The dirty flag reaches the same
flush: `sync_tank` sets `tanks_dirty` (support.rs:2039, 2052, 2178, 2302), `save_tanks` writes only a
dirty tank store and clears the flag on success (827-843), `flush_store` calls `save_store` then
`save_tanks` (850-858), `world_saved` calls `flush_store` (2237-2238), `on_menu_closed` calls it for a
pouch window the port opened (1929-1937), and the server-tick debounce tests `(dirty || tanks_dirty)`
(2216). The shared unit test `a_flush_writes_the_dirty_store_now_and_leaves_a_clean_one_alone`
(support.rs:3375) pins the write-only-when-dirty rule on the item store; the tank store is the same
code path. What is missing is the in-game `tanks.dat` assertion, not the implementation.

**Harness work (`tools/e2e.sh` only - it is not part of the package).** The hosted ctl round trip costs
~15-20 game ticks, the same size as the port's one-second debounce window, so every "make a change, then
check the disk before the debounce" step was a wall-clock race. Changes made here: real-time file
polling for anchors; the item save leg freezes the level after the deposit (`tick freeze`) so the
post-save check is exact; the item close leg holds the item before arming the window and retries; the
tank leg was rebuilt around a frozen `tick step 1` window (merge in exactly one tick, after a warm-up
that guarantees the debounce is not due), a verified water-bucket select and a retried save/close.

**Hosted runs (all `test/github-actions-enderstorage`, ladder green, e2e red; package byte-identical
every time):** 50941375714 (tank window missed 4x), 50952102148 (close-flush window never proven),
50956485235 and 50968481826 (the world save did not write the deposit), 50975773769 / 50979515064 /
50982268992 / 50988373149 / 50991878908 / 50995512451 (an anchor never wrote - the store file stopped
changing at that point of the run), 50985321005 (the 54-slot hopper menu gold), 51000514583 (the pour
drained the tank: an unverified empty bucket in the hand), 51003462187 (`ctl give` of the water bucket
did not reach the inventory while the level was frozen). The 2026-12-21 predecessors 50929065349
(the tank crash window missed; it did print `tanks.dat after the save: t lime,lime,purple
minecraft:water 1000`) and 50933484322 (the pouch close did not flush the emerald) are the previous
session's reds of the same family.

| tank flush family | result |
|---|---|
| the dirty flag reaches `save_tanks` from `flush_store` | gate: code path read (gate6); the shared unit test pins the write-only-when-dirty rule |
| a world save writes `tanks.dat` | not proven by this slice (once observed: run 50929065349's `tanks.dat after the save` line; the same check has also been satisfied by the debounce, so it is not conclusive) |
| a pouch close writes `tanks.dat` | not proven in game |
| a SIGKILL inside the window loses the unsaved pour | not proven in game |
| the named inversion `SELFTEST=tankflush` | implemented in the harness, never reached |

**Why blocked.** The failures are harness races and ctl-state quirks on the hosted runner, not product
defects: the package is byte-identical to the published 0.2.23, the ladder is green in every run, and
the item save/close legs have each passed in some runs and failed in others. The in-game window cannot
be controlled deterministically from the ctl surface as it stands.

Visual: screenshots read-open 3 frame(s), sha256 91da6b7b55af98de7b2d09b497897f567c08a701cd99fef1440636c76f3f8fe9 b93971c60025808a70c421708082b0f1df4ad65b68c565bcf24882b08a2cc5e4 db8c25fc190989a8daadb5a3f02ce93a6fac1b57a89654deaa79a643b116102d, verdict recorded, PNGs deleted

CI: backend=github (ROUTE_DECISION backend=github kind=full runner_label=ubuntu-24.04); single backend: no other backend tried

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

## Tank-flush half completed at c666da0 (the campaign re-cut) (2026-12-23, pin `c666da0`, 0.2.24)

**Gate first, then the re-cut (all exit 0, logged before any edit; `ports/_shared/evidence/enderstorage/topup-tank-c666da0/`):**
`gate1-licence.log` (MIT -> dispatchable), `gate2-dispatch.log` (OURS on main -> Update, never Add),
`gate2b-precheck.log` (exit 3: already ported - continuation), `gate3-merge-state.log` (`mods/enderstorage.toml`
on `main` heads at 0.2.23, entry sha `edc75d11…`; no open enderstorage PR), `gate4-manifest-package.log`
(manifest 0.2.23; delivered package **93,887 B**, sha256
`1c484641cbc670945bf4ce553638ae439a8d0c7a960bab8fb75fca029f6686ea`, 25 entries).
The campaign pin is now Horizon `c666da0ce8ba97d5542e9d321d40f9df10455e29` + mixins
`4b21053b491513f3991272cca1898e39889de06c` (launcher 0.2.114, game 26.3; 26.4 deferred), so this slice
re-cut the port first: `ports/tools/repin-port.sh enderstorage --bump patch --apply`
(`repin-print-diff.log`, `repin-apply.log`) moved `[native]` to c666da0/4b21053b, bumped the manifest to
**0.2.24** (0.2.23 is published on `main` at the retired 7ec3f5b, so the re-cut package cannot reuse it)
and staged `.horizon/sdk/` from `ports/_shared/sdk/c666da0/`; `Cargo.toml` matches at 0.2.24 and the
README's pin line names c666da0/4b21053b.

**Compile-check against the new surface (hosted, the only pipeline).** The first run at the new pin
(51343510154, ladder red) hit the one real break: `error[E0063]: missing field 'facing' in initializer of
'ModContainer'` at `src/support.rs:986` - the pin added `ModContainer.facing` (the block-state property
the container's faces turn with). Fixed with `facing: None` beside the existing fields: every face reaches
every slot, so the faces must not turn with the block. Everything else the port uses is hash-stable in the
surface diff (793 used ids checked against `surface.json`: 0 changed, 0 missing).

**Harness work (`tools/e2e.sh` only - it is not part of the package):**
- `info()` is marker-bracketed now: a unique chat marker after the command, the reply read as the first
  Ender line newer than it (the previous one as the stop), a 30-message window, `.chat[]?`, and one retry.
  `ctl messages` lists newest first (measured here), and the old 6-message window + `grep -m1` missed the
  reply in run 51352043104 (empty line).
- The dye leg reads the action bar right after the click with a bounded poll, before the slower
  info/inventory checks (the bar lives ~3 s; the read used to happen after four ctl round trips).
- The quick-craft drag leg is re-gated at c666da0: the drag no longer puts the stack in the press slot
  (it stays on the cursor; `ctl menu`'s `carried` reads it), so the leg asserts a conserved outcome
  (menu + cursor = 9, no split into slot 301) and that the close returns the 9 to the inventory; a real
  split still fails it. A read of `ctl screen` after the close was the harness's own `jq` null error
  (run 51347774758) - the closed game has no `.slots`.
- `warm_tank_window` detects the debounce write by the tank line's VALUE, not the file's md5: the write
  can land between one step's md5 read and the next step's (run 51358258833 reached 1021 with no md5
  change seen). The value is the "a write happened" signal only - the exact shell count stays the
  store's value.

**Hosted runs on `AdLf0208/ender_storage_1_8` branch `test/github-actions-enderstorage` (every red is kept):**

| run | backend | verdict |
|---|---|---|
| 51343510154 | sengi | ladder red: `E0063 missing field 'facing'` (the new surface; e2e skipped) |
| 51344563089 | sengi | e2e red: the drag leg - `FAIL: the degenerate drag did not put the whole 9-stack in the press slot 300: []` |
| 51347774758 | github | e2e red: the drag leg's closed-menu read - `jq: error Cannot iterate over null` `EXIT:5` |
| 51352043104 | sengi | e2e red: `FAIL: expected /enderstorage info to say 'minecraft:water 4000 mB', got ''` (the chat window) |
| 51358258833 | github | e2e red: `FAIL: the debounce did not write within 25 warm-up steps` (the md5 race) |
| **51365357069** | **github** | **success** - ladder green, e2e green, inverted SELFTEST `EXIT:1` |

**In-game proof (run 51365357069, quoted from `e2e-human.log`):**

```
  warm-up: the debounce wrote at step 1 (tank now 1, file 1)
  tanks.dat after the save: t lime,lime,purple minecraft:water 1001
  info(14,64,12): Ender Tank: lime / lime / purple (minecraft:water 1001 mB, 1001 mB in the store, signal 0, pressure off, dial normal)
  info(18,64,12): Ender Tank: lime / lime / purple (minecraft:water 1001 mB, 1001 mB in the store, signal 0, pressure off, dial normal)
  warm-up: the debounce wrote at step 2 (tank now 1003, file 1002)
  crashing the game: kill -9 9618
  info(14,64,12): Ender Tank: lime / lime / purple (minecraft:water 1002 mB, 1002 mB in the store, signal 0, pressure off, dial normal)
  info(18,64,12): Ender Tank: lime / lime / purple (minecraft:water 1002 mB, 1002 mB in the store, signal 0, pressure off, dial normal)
  warm-up: the debounce wrote at step 19 (tank now 1021, file 1021)
  the close flushed the tank at 2002 mB
```

The first bucket is merged in exactly one stepped tick inside a frozen window anchored by the debounce's own write; `ctl save` then writes `tanks.dat` (1001) and both tanks read 1001 back. A second bucket poured after the save is in memory only when the game is SIGKILLed; after the relaunch both tanks read the saved **1002** (the warm-up anchor's last write), not the poured 2002 - so the crash kept the saved fluid and lost the unsaved pour, and the assertion can fail in both directions. The pouch-menu close then wrote a tank change made while the menu was open (2002 mB), which the debounce had not written. Default leg `PASS` + `EXIT:0`; the inverted SELFTEST leg
`FAIL: (selftest, must fail) expected an empty container at 4,64,0; got [{"count":5,"item":"minecraft:diamond"}]` + `EXIT:1` (`e2e-selftest.log`).

| tank flush family | result |
|---|---|
| the dirty flag reaches `save_tanks` from `flush_store` | gate: code path read (prior section `gate6-tank-dirty-path.log`); the shared unit test pins the write-only-when-dirty rule |
| a world save writes `tanks.dat` | tested (`tanks.dat after the save: … 1001`; both tanks read 1001) |
| a pouch close writes `tanks.dat` | tested (`the close flushed the tank at 2002 mB`) |
| a SIGKILL inside the window loses the unsaved pour | tested (relaunch reads 1002, the poured 2002 is gone) |
| the named inversion `SELFTEST=tankflush` | implemented in the harness; the recorded runs used the generic inverted SELFTEST leg (`EXIT:1`) |

**Package:** `ports/enderstorage/enderstorage.hmod` **94,915 B**, SHA-256
`6f22b0a71da53770de9a80fd0f9be1385fe21b8cc43af683df8cdea7927d2849`, 25 entries, no packed
`Cargo.lock`; built twice byte-identical by run 51365357069 (`BUILD_CMP=identical`), `cargo horizon-mod
check` `EXIT:0` (`0.2.24 (native-mod, format native-1/c666da0…/4b21053b…, for 26.3)`) and `fits`
`EXIT:0` (`c666da0 made for`), deployed from its `hmod-package` artifact (`package-deployed.txt`).
Ladder in that run: fmt `EXIT:0`, unit `EXIT:0` (**93 passed**, 0 failed), clippy `EXIT:0` (0 warnings),
native-build `EXIT:0`.

Visual: screenshots read-open 47 frame(s), sha256 dc429b8872f35a346a4c5b186ccfa25c2f0f7ec82270a0f8d62f175c0f85134d (shots-manifest), 27bfba51de1a8353abf2145e34c57b3dcbdb3377c9d3675c424f8c64249d113c (shot-verdict), verdict recorded, PNGs deleted

CI: backend=github (ROUTE_DECISION backend=github kind=full runner_label=ubuntu-24.04); first tried sengi for the two earlier reds 51343510154 and 51352043104 (rerouted when GitHub was at its 20-job cap), then github for the green run; fallback github

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

### Changelog (0.2.24)

> **0.2.24 - re-cut to Horizon c666da0 + mixins 4b21053b (launcher 0.2.114).** The container declaration gains `facing: None` for the pin's new `ModContainer.facing` field (every face reaches every slot, so the faces do not turn with the block). No behaviour change: the tank store's flush on world save and pouch-menu close is now proven in game on a frozen-tick window - a poured bucket is in `tanks.dat` after `ctl save`, a second bucket poured after it is lost by a SIGKILL while both tanks read the saved amount back, and a tank change made while the pouch menu is open is written when it closes. Built against SDK `c666da0` / mixins `4b21053b` for 26.3.

## The named tank-flush inversion at c666da0 and the blocked-row re-gate (2026-12-23, pin `c666da0`, evidence-only, no bump)

**Outcome: done as evidence-only - the `SELFTEST=tankflush` inversion ran and failed as it must, and both blocked families stay blocked at c666da0.** No product change, so no version was made: the manifest and the delivered package stay **0.2.24** (94,915 B, sha256 `6f22b0a7…`), the version the 2026-12-23 hosted run below rebuilt byte-identical.

**Gate first (all exit 0, logged before any edit; `ports/_shared/evidence/enderstorage/topup-tankflush-c666da0/`):**
`gate1-licence.log` (MIT -> dispatchable), `gate2-dispatch.log` (OURS on main -> Update, never Add), `gate3-merge-state.log` (`mods/enderstorage.toml` on `main` heads at 0.2.24, published 2026-12-23; PR #3772 `Update enderstorage 0.2.24` still open), `gate4-manifest-package.log` (manifest 0.2.24 at c666da0/4b21053b; delivered package 94,915 B, sha256 `6f22b0a71da53770de9a80fd0f9be1385fe21b8cc43af683df8cdea7927d2849`, 25 entries), `gate5-regate.log` (below) and `gate6-route.log`.

**Re-gate at c666da0 (exact symbol greps, `gate5-regate.log`).** Both families are still blocked, with the same reasons as at `7ec3f5b`:
- **Dye pads: `blocked(dye-pad-subhit-region)`.** `BlockHit` is `{point, face, inside}` only (`horizon-mod-vocab/src/block/types.rs:327`; the core twin `horizon-core/src/geometry/mod.rs:307`), and `grep -rniE 'sub_?hit|retrace|indexed_?voxel'` over the whole SDK api-source finds **0** matches. There is no sub-hit/retrace/indexed-voxel symbol to aim a click at one wool pad.
- **Grid crafting: `blocked(no-grid-in-prepare_item_craft)`.** `hooks/prepare_item_craft.rs` declares `out = "result"` only, and `PrepareItemCraftEvent` carries `player`, `name`, `pos` (`generated/mod_api_generated.rs:16704`) - the result can be replaced, the grid inputs cannot be read.

**Hosted proof (Tier G primary, run 51392550746 on `AdLf0208/ender_storage_1_8` branch `test/github-actions-enderstorage` @ `e4f79a7`, conclusion success; `selftest_name=tankflush`).** The dispatch was the documented manual `gh workflow run` fallback (`-f selftest_name=tankflush -f runner_label=ubuntu-24.04`): `gh-slice.sh dispatch` reused the previous push run for the same head sha (51365357069, `selftest_name=1`) instead of creating a new run, so the workflow was dispatched by hand on the same backend and branch; route `ROUTE_DECISION backend=github kind=full runner_label=ubuntu-24.04` (GitHub was the only eligible provider: Sengi circuit-open queue-stalled, Groundbox probe-failed, Circle token invalid, Cloudflare platform-ineligible).

- Default leg: **`PASS` + `EXIT:0`** (`e2e-human.log`), with `tanks.dat after the save: t lime,lime,purple minecraft:water 1002` and `the close flushed the tank at 2003 mB`.
- Named inversion `SELFTEST=tankflush`: **`FAIL: (selftest: must fail) the world save flushed the tank to tanks.dat` + `EXIT:1`** (`e2e-selftest.log:943`, exit at `:1004`) - the save did flush the tank, so the inverted assertion fails exactly where it must: the assertion is fail-capable.
- Ladder in the same run: fmt `EXIT:0`, unit `EXIT:0` (**93 passed**, 0 failed), clippy `EXIT:0` (0 warnings), native-build `EXIT:0`; package built twice **byte-identical** (`BUILD1_SHA256 = BUILD2_SHA256 = PACKAGE_SHA256 = 6f22b0a7…`), `cargo horizon-mod check` `CHECK_EXIT=0`, `cargo horizon-mod fits` `FITS_EXIT=0`.

| tank-flush family | result |
|---|---|
| the named inversion `SELFTEST=tankflush` fails at the tank-save assertion | tested (`FAIL: (selftest: must fail) the world save flushed the tank to tanks.dat` + `EXIT:1`) |
| the default leg passes with the same assertion live | tested (`PASS` + `EXIT:0`; the save wrote `1002`, the close `2003`) |
| dye pads: aim at one pad, only that band changes | `blocked(dye-pad-subhit-region)` - `BlockHit` point/face/inside only, 0 sub-hit/retrace/indexed-voxel matches at c666da0 |
| grid crafting carrying the colours | `blocked(no-grid-in-prepare_item_craft)` - `out = "result"` only, the event carries player/name/pos |

Visual: screenshots read-open 47 frame(s), sha256 c16549c252acabc12256f4585f332245ed104a8b3e19e4b007146508b76118da (shots-manifest), 25d5ea11647c6813c3bd8a4ad97ff5eef0d2882148e7bbf83b8393d1fb7489f7 (shot-verdict), verdict recorded, PNGs deleted

CI: backend=github (ROUTE_DECISION backend=github kind=full runner_label=ubuntu-24.04); single backend: no other backend tried

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices (loaded; no Rust change)

## Next slice

The next pin's re-gate of the blocked families first (a `blocked(...)` row is re-checked at every pin): dye pads (`blocked(dye-pad-subhit-region)`), grid crafting (`blocked(no-grid-in-prepare_item_craft)`) and the cauldron eject (`blocked(cauldron-whole-level-fill)`), with the exact symbol greps in the new SDK. If the pin stays blocked, the next real family is gap 6, the carried shaped recipe's in-game craft: place the 8 obsidian + 1 ender chest recipe in a crafting table and assert the output id/count and the ingredients' consumption (`ctl setblock` a crafting table, fill the grid via the menu slots, read the result slot), with the default white/white/white frequency on the crafted item as the assertion and a wrong-recipe control as the differential.

## The carried ender chest recipe crafted in a real crafting table (2026-12-23, pin `c666da0`, evidence-only, no bump)

**Outcome: done as evidence-only - the carried shaped recipe crafts in game, consuming all nine ingredients, and the wrong-pattern control reads an empty result.** No product change, so no version was made: the manifest and the delivered package stay **0.2.24** (94,915 B, sha256 `6f22b0a71da53770de9a80fd0f9be1385fe21b8cc43af683df8cdea7927d2849`), the version the hosted runs below rebuilt byte-identical.

**Gate first (all exit 0, logged before any edit; `ports/_shared/evidence/enderstorage/regate-c666da0-craft/`):** `gate1-licence.log` (`enderstorage: MIT  status=ported -> dispatchable`), `gate2-dispatch.log` (`registry -> OURS on main (status=ported): publish an Update, never an Add`), `gate3-merge-state.log` (`mods/enderstorage.toml` on `main` heads at 0.2.24, `published = "2026-12-23"`, file sha256 `6f22b0a7…`; PR #3772 `Update enderstorage 0.2.24` is MERGED 2026-12-23T16:55:12Z - no open enderstorage PR), `gate4-manifest-package.log` (manifest 0.2.24 at `[native] horizon = c666da0…` / `mixins = 4b21053b…`; delivered package 94,915 B `6f22b0a7…`), `gate5-regate.log` (below).

**Re-gate of the blocked families at c666da0 (`gate5-regate.log`, exact symbol greps).** All three stay blocked, with the same reasons as at `7ec3f5b`:
- **Dye pads: `blocked(dye-pad-subhit-region)`.** `BlockHit` is `{point, face, inside}` only (`horizon-mod-vocab/src/block/types.rs:327`; the core twin `horizon-core/src/geometry/mod.rs:307`), and `grep -rniE 'sub_?hit|retrace|indexed_?voxel'` over the whole SDK api-source finds **0** matches - no sub-hit to aim a click at one wool pad.
- **Grid crafting: `blocked(no-grid-in-prepare_item_craft)`.** `hooks/prepare_item_craft.rs` declares `out = "result"` only, and the generated dispatch passes `player`, `name`, `pos`, `result` (`mod_api_generated.rs:16709-16710`) - the result can be replaced, the grid inputs cannot be read.
- **Cauldron eject: `blocked(cauldron-whole-level-fill)`.** `CauldronContent::fill_level` raises whole levels only, and the pin's own test pins it (`cauldron_contents.rs:279-285`: `fill_level(0, 332) == 0`, `fill_level(0, 333) == 1`); the SDK's `FLUIDS` doc (`block/fluid_capability.rs:231-233`) says a cauldron is "filled and drained by whole levels".

**What changed (harness only - neither file is part of the package):** `tools/craft_check.py` (new) and a craft phase in `tools/e2e.sh` right after the arena. The phase places a crafting table (`setblock`), fills the grid through the menu slots (grid 100-108 row-major, result 200), reads the result, takes it, and asserts. It runs the wrong-pattern control first (the same nine items with the chest and one obsidian swapped), then the exact pattern, and leaves the crafted chest in hotbar slot 0 so the harness places it and reads its frequency. `SELFTEST=craft` inverts the result assertion.

**The crafted recipe is the port's carried one, not the brief's stale line.** `data/enderstorage/recipe/ender_chest.json` is the jar's `enderstorage:create_recipe` carried as a vanilla `crafting_shaped`: pattern `BWB / OCO / BPB` with **4 blaze rods, 1 wool, 2 obsidian, 1 chest and 1 ender pearl** (`unzip -p EnderStorage-1.21.1-2.13.0.191.jar data/enderstorage/recipe/ender_chest.json` says the same with `c:` tags). The brief's "8 obsidian + 1 ender chest" is the 1.7.10-era shape; the artefact wins.

**Hosted runs on `AdLf0208/ender_storage_1_8` branch `test/github-actions-enderstorage` @ `b01a1e0`:**

| run | backend | verdict |
|---|---|---|
| **51407403702** | github | **success** - ladder green (fmt `EXIT:0`, unit **93 passed**, clippy `EXIT:0` 0 warnings), package x2 **byte-identical** `6f22b0a7…` (`CHECK_EXIT=0`, `FITS_EXIT=0`), e2e default `PASS` + `EXIT:0`, inverted `SELFTEST` (generic) `EXIT:1`, `SHOT_GATE=PASS frames=49` |
| **51411733143** | github | **success** (the named inversion `SELFTEST=craft`) - default leg `PASS` + `EXIT:0`; inverted leg `FAIL: (selftest: must fail) the crafting table read {"count": 1, "item": "enderstorage:ender_chest", "slot": 200} for the carried ender chest recipe` + `EXIT:1` |

The first dispatch (`gh-slice.sh dispatch enderstorage`) reused the push-triggered run for the head sha; the named inversion was dispatched with the documented manual `gh workflow run test-pipeline.yml --ref test/github-actions-enderstorage -f selftest_name=craft -f runner_label=ubuntu-24.04` fallback. Its `gh-slice.sh mirror` failed on transient network errors (connection reset, TLS handshake timeout, then a repo-resolution read reporting the existing repo as missing), so its artifacts were downloaded by hand with bounded retries and its shot verdict written by the agent; the package was not redeployed from it (the green run's identical bytes already are).

**Quoted from `e2e-human.log` (run 51407403702):**

```
  control (chest and obsidian swapped): null
  recipe ender_chest.json: crafting_shaped -> {"count": 1, "item": "enderstorage:ender_chest", "slot": 200}
  inventory: 1 enderstorage:ender_chest; ingredients left: {"minecraft:blaze_rod": 0, "minecraft:white_wool": 0, "minecraft:obsidian": 0, "minecraft:chest": 0, "minecraft:ender_pearl": 0}; grid after taking: []
craft PASS: the carried ender chest recipe crafted 1 enderstorage:ender_chest in a real crafting table, consuming all nine ingredients, and the wrong pattern read an empty result
  info(4,100,12): Ender Chest: white / white / white (0 slots used, 0 in the store)
  the crafted item placed a chest on the default white/white/white frequency
```

**Quoted from `e2e-selftest.log` (run 51411733143, the inversion):**

```
FAIL: (selftest: must fail) the crafting table read {"count": 1, "item": "enderstorage:ender_chest", "slot": 200} for the carried ender chest recipe
EXIT:1
```

| crafting family | result |
|---|---|
| the carried ender chest recipe crafts | tested (`crafting_shaped -> {"count": 1, "item": "enderstorage:ender_chest", "slot": 200}`) |
| all nine ingredients consumed, grid emptied | tested (`ingredients left` all 0, `grid after taking: []`) |
| the crafted item is the port's block on the default frequency | tested (`info(4,100,12): Ender Chest: white / white / white`) |
| wrong-pattern control | tested (`control (chest and obsidian swapped): null`) |
| the assertion can fail | tested (`SELFTEST=craft` -> `FAIL: (selftest: must fail) …` + `EXIT:1`) |
| grid crafting carrying the wool colours | `blocked(no-grid-in-prepare_item_craft)` (unchanged) |

Visual: screenshots read-open 2 frame(s), sha256 c5505decb91d17ec8e967e876ea809cf10f421a0468e534f7a18c24d59dc2e3e a8e2f54d87b4d0705b72fb76564697e01bbb87d41022db919ca17bff7edee469, verdict recorded, PNGs deleted

CI: backend=github (ROUTE_DECISION backend=github kind=full runner_label=ubuntu-24.04); single backend: no other backend tried

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices (loaded; no Rust change)

## Next slice

Craft the other two carried recipes through the same crafting-table harness: `data/enderstorage/recipe/ender_tank.json` (the cauldron variant of the same pattern) and `ender_pouch.json` (`BLB / LPL / BWB`). Assert each result id/count, that every ingredient is consumed, and a wrong-pattern control each; then select the crafted pouch and assert `ctl screen` lists its server-built menu (the pouch's own 27 slots) - the crafted item must be the working item, not just a registry entry. The dye pads, grid crafting carrying colours and the cauldron eject stay `blocked(...)` until a pin changes them; re-gate them first, as every `blocked(...)` row is re-checked at every pin.

## The carried ender tank and ender pouch recipes crafted, and the crafted pouch's 27-slot menu (2026-12-24, pin `c666da0`, evidence-only, no bump)

**Outcome: done as evidence-only - ender_tank and ender_pouch both craft in a real crafting table with their declared ingredient layouts, every ingredient is consumed, each wrong-pattern control reads an empty result, and the crafted pouch opens its server-built 27-slot menu; the blocked families stay blocked at c666da0.** No product change, so no version was made: the manifest and the delivered package stay **0.2.24** (94,915 B, sha256 `6f22b0a71da53770de9a80fd0f9be1385fe21b8cc43af683df8cdea7927d2849`), the version the hosted runs below rebuilt byte-identical.

**Gate first (all exit 0, logged before any edit; `ports/_shared/evidence/enderstorage/regate-c666da0-tankpouch/`):** `gate1-licence.log` (`enderstorage: MIT  status=ported -> dispatchable`, `LICENCE_EXIT:0`), `gate2-dispatch.log` (`registry -> OURS on main (status=ported): publish an Update, never an Add`, `DISPATCH_EXIT:0`), `gate2b-precheck.log` (exit 3 by design: already ported - continuation), `gate3-merge-state.log` (upstream `horizon-rust/horizon-mods` `mods/enderstorage.toml` on `main` heads at 0.2.24, `published = "2026-12-23"`, sha256 `6f22b0a7…`; PR #3772 `Update enderstorage 0.2.24` MERGED 2026-12-23T16:55:12Z; 0 open enderstorage PRs), `gate4-manifest-package.log` (manifest 0.2.24 at `[native] horizon = c666da0…` / `mixins = 4b21053b…`; delivered package 94,915 B, sha256 `6f22b0a7…`; the carried `ender_tank.json` = BWB/OCO/BPB with `minecraft:cauldron` and `#minecraft:wool`, `ender_pouch.json` = BLB/LPL/BWB with blaze powder, leather, ender pearl and `#minecraft:wool`; the jar `EnderStorage-1.21.1-2.13.0.191.jar` ships the same patterns as `enderstorage:create_recipe` with `c:` tags, carried as vanilla `crafting_shaped`), `gate5-regate.log` (blocked families re-gated, below).

**Re-gate at c666da0 (exact symbol lines, `gate5-regate.log`).** All three blocked families stay blocked:
- **Dye pads: `blocked(dye-pad-subhit-region)`.** `BlockHit` is `{point, face, inside}` only (`crates/horizon-mod-vocab/src/block/types.rs:327-334`; core twin `horizon-core/src/geometry/mod.rs:307`), and `grep -rniE 'sub_?hit|retrace|indexed_?voxel'` over the whole SDK api-source finds **0** matches - no sub-hit to aim a click at one wool pad.
- **Grid crafting: `blocked(no-grid-in-prepare_item_craft)`.** `hooks/prepare_item_craft.rs` declares `out = "result"` only, and `PrepareItemCraftEvent` carries `player`, `name`, `pos` (`generated/mod_api_generated.rs:16704-16707`); the dispatch passes `player, name, pos, result` (`:16709-16710`) - the result can be replaced, the grid inputs cannot be read.
- **Cauldron eject: `blocked(cauldron-whole-level-fill)`.** `block/fluid_capability.rs:233` says cauldrons are "filled and drained by whole levels"; the `register_cauldron_fluid_content` hook doc (`hooks/register_cauldron_fluid_content.rs:26-27`) says "a fill adds whole levels and turns an empty `minecraft:cauldron` into the content's block at the level the amount reaches".

**What changed (harness only - neither file is part of the package):** `tools/craft_check.py` (13,997 B) now handles all three carried recipes (`ender_chest`, `ender_tank`, `ender_pouch`): each run sets up a fresh crafting table in The End, places the exact nine ingredients through menu slots 100-108, asserts the wrong-pattern control reads an empty result slot 200, asserts the exact pattern reads the recipe's id and count 1, takes the result and asserts every ingredient is consumed and the grid is empty, and (for the pouch) closes the menu, aims at the sky, selects the crafted pouch, uses it, and asserts `ctl screen` lists its server-built `container` menu with 27 slots at >= 300 and title `Ender Pouch`. `SELFTEST=craft`/`crafttank`/`craftpouch` invert the respective result assertion (and `craftpouch` also the pouch-menu assertion). `tools/e2e.sh` gained the tank and pouch craft phases; the tank leg also places the crafted tank at 4,100,12 and asserts `Ender Tank: white / white / white`, the pouch stays crafted and cleared before the main arena.

**Hosted runs on `AdLf0208/ender_storage_1_8` branch `test/github-actions-enderstorage`:**

| run | head | backend | verdict |
|---|---|---|---|
| 51430014880 | `8a9390a9` | github | **red harness run** - ladder success, e2e failure: `{"error":"no visible face to place enderstorage:ender_tank against at [6, 100, 12]; it needs a solid neighbour in reach"}` + `FAIL: cannot place the crafted ender tank` + `EXIT:1` (chest and tank craft assertions already PASS) |
| **51432316059** | `355e02a0` | github | **success** - ladder green (fmt `EXIT:0`, unit **93 passed**, clippy `EXIT:0` 0 warnings), package x2 **byte-identical** `6f22b0a7…` (`CHECK_EXIT=0`, `FITS_EXIT=0`), e2e default `PASS` + `EXIT:0`, generic inverted `SELFTEST` `EXIT:1`, `SHOT_GATE=PASS frames=54` |
| **51441143337** | `355e02a0` | github | **success** (named inversion `SELFTEST=crafttank`) - default `PASS` + `EXIT:0`; inverted leg `FAIL: (selftest: must fail) the crafting table read {"count": 1, "item": "enderstorage:ender_tank", "slot": 200} for the carried ender_tank recipe` + `EXIT:1`; `SHOT_GATE=PASS frames=54` |
| **51449304346** | `355e02a0` | github | **success** (named inversion `SELFTEST=craftpouch`) - default `PASS` + `EXIT:0`; inverted leg `FAIL: (selftest: must fail) the crafting table read {"count": 1, "item": "enderstorage:ender_pouch", "slot": 200} for the carried ender_pouch recipe` and `FAIL: (selftest: must fail) the crafted pouch opened its 27-slot menu` + `EXIT:1`; `gh-slice.sh mirror` reported `SHOT_GATE=FAIL reason=missing-e2e-shots-artifact` on a transient network failure while the artifact existed on the run, so the 54-frame `e2e-shots-51449304346` artifact was downloaded by hand and its frames read open |

The first dispatch of the new harness (51430014880) failed on placing the crafted tank because the player was not aimed at a placeable face; the harness fix (teleport/aim before placement) was pushed as head `355e02a0` and all three later runs ran that head. The named inversions were dispatched by manual `gh workflow run` fallback (`gh-slice.sh dispatch` reuses the push run for the same head sha).

**Quoted from `e2e-human.log` (run 51432316059, default leg):**

```
== the carried ender tank recipe crafts in a real crafting table ==
  control (cauldron and obsidian swapped): null
  recipe ender_tank.json: crafting_shaped -> {"count": 1, "item": "enderstorage:ender_tank", "slot": 200}
  inventory: 1 enderstorage:ender_tank; ingredients left: {"minecraft:blaze_rod": 0, "minecraft:white_wool": 0, "minecraft:obsidian": 0, "minecraft:cauldron": 0, "minecraft:ender_pearl": 0}; grid after taking: []
craft PASS: the carried ender_tank recipe crafted 1 enderstorage:ender_tank in a real crafting table, consuming all nine ingredients, and the wrong pattern read an empty result
  info(4,100,12): Ender Tank: white / white / white (empty 0 mB, 0 mB in the store, signal 0, pressure off, dial normal)
== the carried ender pouch recipe crafts, and the crafted pouch opens its menu ==
  control (leather and ender pearl swapped): null
  recipe ender_pouch.json: crafting_shaped -> {"count": 1, "item": "enderstorage:ender_pouch", "slot": 200}
  inventory: 1 enderstorage:ender_pouch; ingredients left: {"minecraft:blaze_powder": 0, "minecraft:leather": 0, "minecraft:ender_pearl": 0, "minecraft:white_wool": 0}; grid after taking: []
  pouch menu: screen="container" title="Ender Pouch" slots=27
craft PASS: the carried ender_pouch recipe crafted 1 enderstorage:ender_pouch in a real crafting table, consuming all nine ingredients, and the wrong pattern read an empty result, and the first 27 slots of the pouch menu it opened are the store's
```

**Quoted from `e2e-selftest.log` (run 51449304346, `SELFTEST=craftpouch`):**

```
FAIL: (selftest: must fail) the crafting table read {"count": 1, "item": "enderstorage:ender_pouch", "slot": 200} for the carried ender_pouch recipe
FAIL: (selftest: must fail) the crafted pouch opened its 27-slot menu
EXIT:1
```

**Ladder in the green runs:** fmt `EXIT:0`, unit `EXIT:0` (**93 passed**, 0 failed; 0-test bin target also 0/0), clippy `EXIT:0` (0 warnings), package x2 `BUILD_CMP=identical`, `CHECK_EXIT=0`, `FITS_EXIT=0`.

| crafting family | result |
|---|---|
| the carried ender tank recipe crafts (`BWB/OCO/BPB`, cauldron) | tested (`crafting_shaped -> {"count": 1, "item": "enderstorage:ender_tank", "slot": 200}`) |
| the carried ender pouch recipe crafts (`BLB/LPL/BWB`) | tested (`crafting_shaped -> {"count": 1, "item": "enderstorage:ender_pouch", "slot": 200}`) |
| all nine ingredients of each consumed, grid emptied | tested (`ingredients left` all 0; `grid after taking: []` on both) |
| wrong-pattern control for each | tested (`control (cauldron and obsidian swapped): null`; `control (leather and ender pearl swapped): null`) |
| each crafted item is the working item | tested (crafted tank placed reads `Ender Tank: white / white / white`; crafted pouch menu `screen="container" title="Ender Pouch" slots=27`) |
| the pouch menu is the server-built 27-slot container | tested (`ctl screen` slots >= 300 count 27; `SELFTEST=craftpouch` flips both result and menu assertions) |
| the assertions can fail | tested (`SELFTEST=crafttank` and `SELFTEST=craftpouch` -> `FAIL: (selftest: must fail) …` + `EXIT:1`) |
| dye pads | `blocked(dye-pad-subhit-region)` (unchanged at c666da0) |
| grid crafting carrying the wool colours / recolour_recipe | `blocked(no-grid-in-prepare_item_craft)` (unchanged at c666da0) |
| cauldron eject | `blocked(cauldron-whole-level-fill)` (unchanged at c666da0) |

Visual: screenshots read-open 66 frame(s), sha256 0a56e7350d856099937245054aec6726af2cceba4109f4ec0eb28c52fe1fcd5d, 4164275b1e01a7a4e3fa4b9228e3cfc900ee86dbe025739ab49aa6be022b519d, 88e6d2846ea42ad237fe7b61f7a20ab6f497cd255ddf2c8a45a93f962926c332, verdict recorded, PNGs deleted

CI: backend=github (ROUTE_DECISION backend=github kind=full runner_label=ubuntu-24.04); single backend: no other backend tried

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices (loaded; no Rust change)

## Next slice

Re-gate the three blocked families at the next pin (dye pads `blocked(dye-pad-subhit-region)`, grid crafting carrying colours / `recolour_recipe` `blocked(no-grid-in-prepare_item_craft)`, cauldron eject `blocked(cauldron-whole-level-fill)`). If the pin still blocks them, the next carried data family is the jar's `recolour_ender_chest.json` / `recolour_ender_tank.json` / `recolour_ender_pouch.json` recipe shape: it is `enderstorage:recolour_recipe` with only a result (no key), so the closely related testable claim is the existing in-game re-colour path (`/enderstorage freq` and the dye click already prove block re-colour; the recipe itself stays blocked until a custom recipe type or grid inputs exist) - propose it only after the re-gate. The concrete next in-game assertion for the re-gate is a grep of `BlockHit` / `PrepareItemCraftEvent` / `register_cauldron_fluid_content` in the new SDK; if any gains a sub-hit or grid inputs, the assertion is `ctl screen` reading the crafted item's frequency component after placing the coloured wool in the grid.

## Re-cut to ee172b7 (0.2.25) and hosted re-proof of the crafted ender tank, ender pouch and pouch menu (2026-12-24, pin `ee172b7`, game 26.4.1)

**Outcome: the port was re-cut to the new campaign pin and the crafting slice was re-proved hosted on the 0.2.25 package.** Version **0.2.25** (95,061 B, sha256 `dceadb3612495f4648821fcb1e3d981618879ec8891df98e05234b284058b40a`), manifest `[native] game = "26.4.1"`, `horizon = "ee172b7b26ebc080a62d0914363e5e3c4de68c84"`, `mixins = "4b21053b491513f3991272cca1898e39889de06c"`, `.horizon/sdk/` staged to ee172b7 (`package_format 6`, `content_api "0.2"`). The `ender_chest`, `ender_tank` and `ender_pouch` carried recipes all craft in a real crafting table with wrong-pattern controls, the crafted pouch opens its server-built 27-slot menu, and the named inversions fail on the exact assertions. The re-gate at ee172b7 **unblocks grid crafting** (`prepare_item_craft_result` now carries `inputs` and `result`); dye pads and cauldron eject stay blocked.

**Re-cut (`recut-print-diff.log`, `recut-apply.log`):** `ports/tools/repin-port.sh enderstorage --bump patch --apply` (exit 0) bumped `horizon-mod.toml` 0.2.24 -> 0.2.25, moved game 26.3 -> 26.4.1 and horizon `c666da0` -> `ee172b7`, and staged `.horizon/sdk/`. `Cargo.toml` version and `README.md` pin text were brought to 0.2.25 / 26.4.1.

**Gate first (all exit 0, logged before any edit; `ports/_shared/evidence/enderstorage/regate-ee172b7-tankpouch/`):** `gate1-licence.log` (`enderstorage: MIT  status=ported -> dispatchable`, `LICENCE_EXIT:0`), `gate2-dispatch.log` (`OURS on main (status=ported): publish an Update, never an Add`, `DISPATCH_EXIT:0`), `gate2b-precheck.log` (exit 3 by design: already ported - continuation), `gate3-merge-state.log` (upstream `main` heads 0.2.24, `published = "2026-12-23"`, sha256 `6f22b0a7…`; 0 open enderstorage PRs), `gate4-manifest-package.log` (pre-recut manifest 0.2.24 at c666da0; package 94,915 B `6f22b0a7…`; carried `ender_tank.json` = BWB/OCO/BPB and `ender_pouch.json` = BLB/LPL/BWB), `gate5-regate.log` (below).

**Re-gate of the blocked families at ee172b7 (exact symbol lines, `gate5-regate.log`):**

| family | verdict at ee172b7 | exact evidence |
|---|---|---|
| dye pads | `blocked(dye-pad-subhit-region)` (unchanged) | `BlockHit` = `{point, face, inside}` (`horizon-mod-vocab/src/block/types.rs:328-335`); 0 matches for `sub_?hit|retrace|indexed_?voxel` over the api-source |
| grid crafting carrying colours / `recolour_recipe` | **UNBLOCKED** - `prepare_item_craft_result` added at ee172b7 | `hooks/prepare_item_craft_result.rs` declares `fn prepare_item_craft_result()` ("`inputs` is the grid in row order, empty cells included. `result` starts with the recipe output ... Each listener may replace it or clear it with None"); `PrepareItemCraftResultEvent { player, name, pos, inputs: &[Option<ItemStack>], result: &mut Option<ItemStack> }` in `generated/mod_api_generated.rs` |
| cauldron eject | `blocked(cauldron-whole-level-fill)` (unchanged) | `block/fluid_capability.rs` 233 "filled and drained by whole levels"; `register_cauldron_fluid_content` doc 26-27 "a fill adds whole levels" |

**Rust change for the new SDK: `src/support.rs` `container()`.** At ee172b7 `ModContainer.facing` was removed (it moved to the separate `block_container_facing` hook); our container reaches every slot from every face and is world-fixed, so the minimal fix was deleting `facing: None`. No other generated signature changed (`block_entity_update_tag`, `explosion_detonate` event/struct shapes are identical). The red proof was the first hosted run's compile error (`error[E0560]: struct ModContainer has no field named facing`, run 51603882888); the one-line fix made the next run green.

**Hosted runs on `AdLf0208/ender_storage_1_8` branch `test/github-actions-enderstorage` (head `2379097` after the fix):**

| run | head | backend | verdict |
|---|---|---|---|
| 51603882888 | `6a957327` | github | **red compile run** - `error[E0560]: struct ModContainer has no field named facing` in `src/support.rs`; ladder failure, e2e skipped (`E2E_SKIPPED ladder=failure`) |
| **51605117321** | `2379097` | github | **success** - ladder green (fmt `EXIT:0`, unit **93 passed**, clippy `EXIT:0` 0 warnings), package x2 **byte-identical** `dceadb36…` (`CHECK_EXIT=0`, `FITS_EXIT=0`), e2e default `PASS` + `EXIT:0`, generic inverted `SELFTEST` `EXIT:1`, `SHOT_GATE=PASS frames=54` |
| **51610002844** | `2379097` | github | **success** (named inversion `SELFTEST=crafttank`) - default `PASS` + `EXIT:0`; inverted leg `FAIL: (selftest: must fail) the crafting table read {"count": 1, "item": "enderstorage:ender_tank", "slot": 200} for the carried ender_tank recipe` + `EXIT:1`; `SHOT_GATE=PASS frames=54` |
| **51625642298** | `2379097` | github | **success** (named inversion `SELFTEST=craftpouch`) - default `PASS` + `EXIT:0`; inverted leg `FAIL: (selftest: must fail) the crafting table read {"count": 1, "item": "enderstorage:ender_pouch", "slot": 200} for the carried ender_pouch recipe` and `FAIL: (selftest: must fail) the crafted pouch opened its 27-slot menu` + `EXIT:1`; `SHOT_GATE=PASS frames=54` |

At dispatch time the shared workflow template still pinned launcher `0.2.114` / game `26.3`, so the branch workflow on `test/github-actions-enderstorage` was patched (branch only, campaign templates untouched) to launcher `0.2.123` (sha `abbc53360ae94e3e9613c42af239c6dc657cf36d911cc475313a5f3e1f10f1e5`) and `horizon-client/26.4.1`; the infra template flipped to the same values before the green run. The named inversions were dispatched by manual `gh workflow run` fallback.

**Quoted from `e2e-human.log` (run 51605117321, default leg, 0.2.25 at ee172b7 / 26.4.1):**

```
== the carried ender tank recipe crafts in a real crafting table ==
  control (cauldron and obsidian swapped): null
  recipe ender_tank.json: crafting_shaped -> {"count": 1, "item": "enderstorage:ender_tank", "slot": 200}
  inventory: 1 enderstorage:ender_tank; ingredients left: {"minecraft:blaze_rod": 0, "minecraft:white_wool": 0, "minecraft:obsidian": 0, "minecraft:cauldron": 0, "minecraft:ender_pearl": 0}; grid after taking: []
craft PASS: the carried ender_tank recipe crafted 1 enderstorage:ender_tank in a real crafting table, consuming all nine ingredients, and the wrong pattern read an empty result
== the carried ender pouch recipe crafts, and the crafted pouch opens its menu ==
  control (leather and ender pearl swapped): null
  recipe ender_pouch.json: crafting_shaped -> {"count": 1, "item": "enderstorage:ender_pouch", "slot": 200}
  pouch menu: screen="container" title="Ender Pouch" slots=27
craft PASS: the carried ender_pouch recipe crafted 1 enderstorage:ender_pouch in a real crafting table, consuming all nine ingredients, and the wrong pattern read an empty result, and the first 27 slots of the pouch menu it opened are the store's
```

**Quoted from `e2e-selftest.log` (run 51610002844, `SELFTEST=crafttank`):**

```
FAIL: (selftest: must fail) the crafting table read {"count": 1, "item": "enderstorage:ender_tank", "slot": 200} for the carried ender_tank recipe
EXIT:1
```

**Quoted from `e2e-selftest.log` (run 51625642298, `SELFTEST=craftpouch`):**

```
FAIL: (selftest: must fail) the crafting table read {"count": 1, "item": "enderstorage:ender_pouch", "slot": 200} for the carried ender_pouch recipe
FAIL: (selftest: must fail) the crafted pouch opened its 27-slot menu
EXIT:1
```

**Ladder in the green runs:** fmt `EXIT:0`, unit `EXIT:0` (**93 passed**, 0 failed; 0-test bin target also 0/0), clippy `EXIT:0` (0 warnings), package x2 `BUILD_CMP=identical`, `CHECK_EXIT=0`, `FITS_EXIT=0`; delivered package `ports/enderstorage/enderstorage.hmod` 95,061 B sha256 `dceadb36…`.

| crafting family | result at ee172b7 |
|---|---|
| the carried ender tank recipe crafts (`BWB/OCO/BPB`, cauldron) | tested (`crafting_shaped -> {"count": 1, "item": "enderstorage:ender_tank", "slot": 200}`) |
| the carried ender pouch recipe crafts (`BLB/LPL/BWB`) | tested (`crafting_shaped -> {"count": 1, "item": "enderstorage:ender_pouch", "slot": 200}`) |
| all nine ingredients of each consumed, grid emptied | tested (`ingredients left` all 0; `grid after taking: []`) |
| wrong-pattern control for each | tested (`control (cauldron and obsidian swapped): null`; `control (leather and ender pearl swapped): null`) |
| the crafted pouch menu is the server-built 27-slot container | tested (`ctl screen` `screen="container" title="Ender Pouch" slots=27`; `SELFTEST=craftpouch` inverts both assertions) |
| the assertions can fail | tested (`SELFTEST=crafttank` and `SELFTEST=craftpouch` -> `FAIL: (selftest: must fail) …` + `EXIT:1`) |
| dye pads | `blocked(dye-pad-subhit-region)` (unchanged at ee172b7) |
| grid crafting carrying the wool colours / `recolour_recipe` | **API unblocked at ee172b7** (`prepare_item_craft_result` gives `inputs` and `result`); not yet ported - next slice |
| cauldron eject | `blocked(cauldron-whole-level-fill)` (unchanged at ee172b7) |

Visual: screenshots read-open 68 frame(s), sha256 0911f52a290d431588eb916aa2962fc597803d64c3e674c06063109537ea0a8c, 87511581c048564025d230be2a0af6097340515aa59dd0dce22c6b68e65d6ad9, 4af5b3fdcb5b96f249c3358f0e04fe864e01040d8d887ca1d2d5aaf197808956, verdict recorded, PNGs deleted

CI: backend=github (ROUTE_DECISION backend=github kind=full runner_label=ubuntu-24.04); single backend: no other backend tried

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices (loaded; container fix in support.rs)

## Next slice

Implement the carried colour-carrying grid recipe family that ee172b7 unblocked: the jar's `recolour_ender_chest.json` / `recolour_ender_tank.json` / `recolour_ender_pouch.json` (`enderstorage:recolour_recipe`, replacing one wool colour on a placed-frequency item) through the new `prepare_item_craft_result` hook, whose `PrepareItemCraftResultEvent` now carries `inputs: &[Option<ItemStack>]` and `result: &mut Option<ItemStack>` (gap line: grid crafting carrying the wool colours / `recolour_recipe`). It fits tier machines as a content+item-component recipe handler. The concrete in-game assertion: place coloured wool plus an ender chest item in the grid, read the result slot 200 with `ctl screen`/`craft_check.py`, take it and assert the crafted item's frequency component (via the existing info/placement readback) carries the new colour while the other two colours stay, with a wrong-pattern control reading an empty result and a `SELFTEST=craftrecolour` inversion returning `FAIL: (selftest: must fail) ...` + `EXIT:1`.

## Colour-carrying grid crafting (0.2.26, 2026-12-25, pin `ee172b7`, game 26.4.1)

**Outcome: done — the three carried recolour recipes are implemented and proved in game.**
Version **0.2.26**, package **98,606 B**, SHA-256
`e49b36ca5728fd5da047ef7747ec97c12d76d0c86f6382c1d6b6c4f4aedfa193`, built twice
byte-identical. Class/tier: **content / machines** (content + item-component recipe handler
per `horizon/docs/modpacks.md`); MIT, rank 0.

**Gate first (all logs in `ports/_shared/evidence/enderstorage/recolour-ee172b7/`):**
`gate1-licence.log` (`MIT status=ported -> dispatchable`, exit 0),
`gate2-dispatch.log` (`OURS on main (status=ported): publish an Update, never an Add`, exit 0),
`gate3-merge-state.log` (`main` heads 0.2.25 `dceadb36…`, 0 open enderstorage PRs, next version 0.2.26),
`gate4-manifest-package.log` (pre-slice 0.2.25 at ee172b7 / 26.4.1, 95,061 B `dceadb36…`,
jar's three `recolour_ender_*.json` files), `gate5-regate.log` (below).

**Re-gate and deviation (exact symbol lines, `gate5-regate.log`):**

- **Grid crafting carrying colours: UNBLOCKED at ee172b7.**
  `hooks/prepare_item_craft_result.rs` and `PrepareItemCraftResultEvent { player, name, pos,
  inputs: &[Option<ItemStack>], result: &mut Option<ItemStack> }`
  (`generated/mod_api_generated.rs:23285-23293`), dispatched from
  `game/network/lan_crafting.rs:368,426`. Upstream `ReColourRecipe.java` (public source analysis,
  `ports/_shared/upstream/enderstorage/`, branch `1.21.1`) read for the exact rules: one ender
  item above the bottom row (`chest.y == 0` refusal), dyes strictly above it, column relative
  to the ender item choosing left/middle/right band, `EnumColour.mix` for same-column dyes
  with the `merge == colour` refusal, every other occupied cell invalid, owner preserved.
- **Deviation — the three `recolour_*.json` files are not packed.** Their
  `enderstorage:recolour_recipe` serializer is unregistered and
  `crafting/mod_kinds.rs:57` makes an unregistered serializer a fatal load error for a code
  mod; the hook supplies the same result from the grid instead.
- `blocked(dye-pad-subhit-region)` unchanged (`BlockHit` =
  `{point, face, inside}` at `horizon-mod-vocab/src/block/types.rs:328-335`, 0 matches for
  `sub_?hit|retrace|indexed_?voxel` over `api-source`).
- `blocked(cauldron-whole-level-fill)` unchanged (`block/fluid_capability.rs:246`,
  `register_cauldron_fluid_content.rs:26-27`).

**Rust change:** `src/runtime.rs` gains `Colour::mix`, `CraftCell` and `recolour_craft`
(+5 pure tests); `src/support.rs::prepare_craft_result` maps the row-order grid to `CraftCell`
and writes the new `enderstorage:frequency` component onto a fresh 1-count result stack of
the ender item in the grid; `src/lib.rs` implements `Hooks::prepare_item_craft_result`.
`Colour::mix` follows the three carried 26.4.1 vanilla two-dye recipes for white and the
closest RGB average otherwise (a documented approximation of CCL's `EnumColour.mix` for
multi-dye columns).

**TDD red first (hosted on `test/github-actions-enderstorage`):** run **51675289439**
(`red-unit-compile.log`, `fmt EXIT:0`, `error[E0432]: unresolved import CraftCell`,
`error[E0599]: no method named mix found for enum runtime::Colour`,
`E2E_SKIPPED ladder=failure`); earlier fmt red runs 51672232404 and 51673867928. Subsequent
green-cycle failures were diagnosed from mirrored logs: three new unit-test expectations
(white mixing, top-row refusal, two-dye column placement), the harness counting the crafted
result as a leftover ender input, and right-click `place()` failing on the max-stack-1 pouch
(fixed by `place_single`, a plain left-click for single inputs).

**Hosted green proof:** run **51690104286** (default + generic `SELFTEST=1`) and
**51694168838** (named inversion `SELFTEST=craftrecolour`), both `backend=github`,
`runner_label=ubuntu-24.04`: ladder green (fmt `EXIT:0`, unit **97 passed** / 0 failed,
clippy `EXIT:0` 0 warnings), package x2 `BUILD_CMP=identical`
`e49b36ca…` (`CHECK_EXIT=0`, `FITS_EXIT=0`), default e2e `PASS` + `EXIT:0`, generic
inversion `FAIL: (selftest, must fail) expected an empty container at 4,64,0; got
[{"count":5,"item":"minecraft:diamond"}]` + `EXIT:1`, named inversion
`FAIL: (selftest: must fail) the crafting table read {"components":
"{\"enderstorage:frequency\":\"red,blue,white\"}", "count": 1, "item":
"enderstorage:ender_chest", "slot": 200} for the carried recolour recipe of ender_chest`
and `FAIL: (selftest: must fail) the crafted ender_chest carried red,blue,white` + `EXIT:1`;
`SHOT_GATE=PASS frames=63` on both runs.

**Quoted from `e2e-human.log` (run 51690104286):**

```
  recolour control (ender_chest, blue dye beside the chest instead of above it): null
  recolour recipe (ender_chest, red,white,white + minecraft:blue_dye): {"components": "{\"enderstorage:frequency\":\"red,blue,white\"}", "count": 1, "item": "enderstorage:ender_chest", "slot": 200}
  info(4,100,12): Ender Chest: red / blue / white (0 slots used, 0 in the store)
  recolour control (ender_tank, green dye beside the tank instead of above it): null
  recolour recipe (ender_tank, orange,white,white + minecraft:green_dye): {"components": "{\"enderstorage:frequency\":\"green,white,white\"}", "count": 1, "item": "enderstorage:ender_tank", "slot": 200}
  info(4,100,12): Ender Tank: green / white / white (empty 0 mB, 0 mB in the store, signal 0, pressure off, dial normal)
  recolour control (ender_pouch, red dye below the pouch instead of above it): null
  recolour recipe (ender_pouch, white,white,blue + minecraft:red_dye): {"components": "{\"enderstorage:frequency\":\"white,white,red\"}", "count": 1, "item": "enderstorage:ender_pouch", "slot": 200}
recolour craft PASS: recolour_ender_chest, recolour_ender_tank and recolour_ender_pouch each replaced the dye column's colour band in a real crafting table, consumed the input and dyes, and kept the other two colours, with a wrong-pattern control each
```

| family at ee172b7 | result |
|---|---|
| `recolour_ender_chest.json` (blue dye above middle) | tested (`red,blue,white`, `Ender Chest: red / blue / white`) |
| `recolour_ender_tank.json` (green dye above left) | tested (`green,white,white`, `Ender Tank: green / white / white`) |
| `recolour_ender_pouch.json` (red dye above right) | tested (`white,white,red` component in crafted pouch) |
| wrong-pattern control for each | tested (dye beside/below → slot 200 `null`) |
| consumption and fail-capable inversion | tested (1 crafted item, 0 dyes, empty grid; `SELFTEST=1` and `SELFTEST=craftrecolour` → `EXIT:1`) |
| multi-dye same-column mixing in game | `not ported` (unit-tested in `runtime.rs`; only single-dye bands asserted in game) |
| dye pads | `blocked(dye-pad-subhit-region)` |
| cauldron eject | `blocked(cauldron-whole-level-fill)` |
| pouch quick-craft drag (mode 5) | `blocked(ctl-quick-craft-drag)` |

`verify-sdk-package.py enderstorage` **1/1**; `check-e2e-logs.py enderstorage --strict --shots`
**69/69 ok**. `ports/_shared/evidence/enderstorage/recolour-ee172b7/` carries the gate and
red logs; `shots-51690104286/` and `shots-51694168838/` carry the sha256 manifests and verdicts.

Visual: screenshots read-open 10 frame(s), sha256 e58f950a4e2e435350c0bc78d08b7addfc054fa34bc552ee5d84bf4b34cdba47, 3a8460e213c160cf65f68ab84d0bc92d191afc59cf6db3f8169d5a2a382bf0fb, d51732dc000ddabaa863bd3e24610fd4a73c0c929421cf2ac7e9f6de1a82fde0, fb0dc15f14affc4e10dc5a1218c932ec926c2cd7d72b9a50d189e115b82591c1, e52117c26f8d496515653044cdfe6b73bb3e7ff3cec1e4eb3b9df3466727328f, 5cd269fd80a352dd9a786e36acc3dc0790e277ca70faf6c3d5f282d368903a99, d42b8094581d121732cde74eb65792593f3703f96e37fe750a363d52d02879f8, 8a0f8a4f483b6c6b528fb14c71118c4a2a3b75be30219c0e15cf933b5d24f62d, 142c92b0a7063f18224eb66ce89ab9fd99ed60b368e3bedb0797d5e734e3a641, a1b7a142c994f6106b0068a189813b4c61eb75e0672b8fb4705f2a31a2827f3e, verdict recorded, PNGs deleted

CI: backend=github (ROUTE_DECISION backend=github kind=full runner_label=ubuntu-24.04); single backend: no other backend tried

CF: PENDING_PUBLISH

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

## Next slice

Re-gate the three remaining blocked families at the next pin (`blocked(dye-pad-subhit-region)`,
`blocked(cauldron-whole-level-fill)`, `blocked(ctl-quick-craft-drag)`). If none is unblocked,
the next workable gap is multi-dye same-column mixing through `prepare_item_craft_result`:
place red and yellow dye in the two cells above a blue,white,white ender chest, assert the
crafted result in slot 200 carries `orange,white,white` in its `enderstorage:frequency`
component, with two identical dyes in one column reading an empty result and
`SELFTEST=craftrecolourmix` returning `FAIL: (selftest: must fail) ...` + `EXIT:1`.
