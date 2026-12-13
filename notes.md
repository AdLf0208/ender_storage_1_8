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
7. **Menu title** is the block's name (`block.enderstorage.ender_chest`); the
   frequency is not in the title (no per-open title for a mod container).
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
| quick-craft drag (mode 5) | `not ported` — `pouch_click` returns `Nothing`; recorded gap |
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
| place a block from an owned item / break drop carries owner | not asserted this slice — same component/queue path as the tested public placement and drop legs |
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
| detach returns the configured item | not asserted this slice — same `give_personal_item` path as the tested diamond detach legs |
| anarchy break drop follows the configured item | not asserted this slice — same `personal_item_id` path as the tested diamond drop leg |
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
| pouch menu rows follow the declared size | rows from `menu_rows(declared)` on the tested pouch path; at-size pouch screen not asserted this slice |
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
