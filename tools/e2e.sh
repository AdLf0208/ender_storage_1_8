#!/usr/bin/env bash
# In-game check for EnderStorage (frequency-linked chests and the shared tank).
#
# The End arena (stone floor at y=63, blocks at y=64). Every mod command is
# typed with `ctl chat "/cmd"` because `ctl command` runs the console path and
# bypasses the native `perform_command` hook. `SCRATCH` lives under `E2E_TMP`
# (the launcher exports one on /home): `/tmp` is a 7.5 GB tmpfs.
#
# Default run:
#  - two chests on the default white/white/white frequency share 27 slots: a
#    diamond put into A by `ctl container` appears in B after a tick;
#  - a blue/blue/blue chest C stays empty (frequency isolation);
#  - right-clicking A with no dye opens its 27-slot container menu (the BE
#    container + `minecraft:generic_9x3`);
#  - the menu title is the container's custom name: the block's own name at the
#    default frequency, the three colours for any other (gap 7), on the same
#    vanilla menu;
#  - the pouch menu title follows the same rule on the server-built menu: the
#    plain item name at the default frequency, the three colours for a blue
#    pouch (one screenshot of the titled pouch menu is taken for read-open);
#  - a hopper above a chest pushes items in, a comparator beside it reads them
#    powered, and a hopper below pulls them out (comparator unpowered);
#  - a dye click sets the next band, consumes one dye, shows the frequency on
#    the action bar and does not open the menu;
#  - `/enderstorage freq` re-colours: A's items are committed to white before
#    it takes the red store, so moving A back to white shows them again;
#  - breaking A drops its item with the frequency component and does not spill
#    a second copy of the store;
#  - an item given a blue frequency places a chest that shows the blue store's
#    items;
#  - a vanilla barrel never shares (differential control);
#  - a water bucket at a tank hits the recorded pin gap (it stays empty, nothing
#    is poured), and the tank's store is stocked through the block entity's own
#    compound, where the port keeps it;
#  - 0.2.4 bug 2: a tank placed from an item on a stocked frequency keeps the
#    shared 4,000 mB, and both tanks read it;
#  - 0.2.4 bug 1: a stack of eight empty buckets drains one bucket, keeps seven
#    and gains one full bucket (the vanilla cauldron does the same);
#  - owned (personal) frequencies: a diamond click makes a chest personal to
#    the clicking player (one diamond consumed), its store diverges from the
#    public store on the same colours, a pouch sneak-bound to it lists the
#    owned store while a public pouch on the same colours does not (and the
#    owned pouch's menu title names the owner while the public one stays
#    plain), two owned tanks share the owned fluid store, and a sneaking
#    diamond click detaches back to colours-only (diamond returned);
#  - owned round-trip: breaking an owned chest drops its item carrying the
#    owner, and placing that item restores an owned chest on the owned store;
#  - anarchyMode (config/enderstorage.cfg, written by the game at the
#    upstream default false): a pouch bound to another player's chest keeps
#    its owner; after the file is flipped to true on disk (the game reloads
#    it), the same bind is colours-only, breaking an owned chest drops
#    it colours-only plus one diamond, and with personalItem=emerald the
#    anarchy break drop is one emerald instead;
#  - pick-block (middle-click, upstream `getCloneItemStack`): the picked
#    chest item carries the block's frequency as-is at the default and
#    colours-only after the anarchy flip (no personal item on a pick);
#  - ctrl pick-block (include_data): the picked component matches the
#    plain pick in both modes (full at the default, colours-only under
#    anarchy; no block_entity_data surfaces for a mod block at this pin),
#    and placing the ctrl-picked item follows the component;
#  - pouch quick-craft drag (mode 5): blocked(ctl-quick-craft-drag) at this
#    pin — a ctl drag degenerates to a whole-stack putdown in the press
#    slot (asserted with conservation; a real split would fail the leg);
#  - personalItem (the same config file, default minecraft:diamond): after
#    the file is flipped to minecraft:emerald on disk, a diamond click on a
#    fresh chest assigns nothing and consumes nothing (info colours-only,
#    diamond count unchanged), an emerald click assigns (owner in info,
#    exactly one emerald consumed), and a sneaking emerald click detaches
#    returning exactly one emerald;
#  - personalItem invalid (flipped on disk to an id the item registry cannot
#    resolve): the port resets it to the diamond, so an emerald click assigns
#    nothing and consumes nothing while a diamond click assigns (owner in
#    info, exactly one diamond consumed) -- the emerald-config legs above are
#    the differential; one screenshot of the chest is taken for read-open;
#  - item_storage_size (same file, default 1 = 27, the parsed control): read
#    at startup like upstream, so the legs flip it on disk and relaunch --
#    at =2 a fresh chest parses 54 container slots with a deposit/read
#    round-trip and a 54-slot menu, at =0 a fresh chest parses 9 with the
#    same round-trip; the file is then restored to =1 for the relaunch leg;
#  - both store files survive `save` + relaunch;
#  - the custom chest renderer draws the whole chest (its block model is
#    empty) from its block entity: the frequency's three wool bands in
#    their colours (a blue chest's frame carries blue band pixels, none on
#    a white/default chest or a vanilla ender chest), its lid turns with the
#    open state (the chest's teal standing out from the closed frame's) and
#    a re-colour reaches the client copy (the bands turn red);
#  - the custom tank renderer draws the tank's three wool rings in the
#    frequency's colours (blue on the blue tank, none on the white tank or
#    the vanilla cauldron) and its fluid level from the declared `fluids`
#    compound (no water pixels while empty, more as the tank fills);
#  - the tank's redstone control (upstream `PressureState`/`ejectLiquid`): a
#    lever on the tank ejects up to 100 mB per tick into an adjacent fluid
#    handler while it is on and nothing while it is off, the same bucket
#    click under both lever states leaves its 1,000 mB in the tank or ejects
#    it into the neighbour, and the dial (a sneaking empty-hand click, since
#    sub-hit 4 is blocked at this pin) inverts the pressure; the dial's arm is
#    drawn upright normally and turned a quarter when inverted (a frame pair,
#    read-open by the agent);
#  - the tank's comparator output (upstream `TileEnderTank.comparatorOutput`):
#    a comparator beside a tank reads unpowered at 0 while it is empty and
#    4 / 8 / 15 on the wire at 4,000 / 8,000 / 16,000 mB, with a vanilla
#    cauldron's comparator (level 1 -> 1, level 3 -> 3) as the differential.
#
# SELFTEST=1 flips the sharing assertion (it must FAIL), proving the scenario
# can fail; SELFTEST=dialinvert flips the dial's frame-pair assertion instead
# (it must FAIL too). `NEGATIVE=1` is not used.
set -euo pipefail
export LC_ALL=C

CLONE=${CLONE:-$PWD}
PORT=${PORT:-$CLONE}
# The SDK package (0.2.0) carries its own content and a native `.hmod` cannot load on an unmodded
# game, so GAME must be a game the launcher built with this package:
#   horizon-launcher native-build ports/enderstorage --instance <i> --trust-native-code
# With a game built from the sources instead, point DEV_MOD at a content folder:
#   CONTENT_DIR=<folder with horizon-mod.toml + assets/ + data/>
EMBEDDED=${EMBEDDED:-1}
CONTENT_DIR=${CONTENT_DIR:-}
DEV_MOD=()
if [ "$EMBEDDED" != 1 ] && [ -n "$CONTENT_DIR" ]; then DEV_MOD=(--dev-mod "$CONTENT_DIR"); fi

CTL=${CTL:-$PORT/target/horizon-cargo/fast/horizon-ctl}
GAME=${GAME:-$PORT/target/horizon-cargo/fast/horizon-client}
RES=${RES:-${HORIZON_RES:-/home/adlf/Desktop/horizon/.local/horizon-client/26.3}}
SOCK=${SOCK:-/tmp/opencode/enderstorage-e2e.sock}
SELFTEST=${SELFTEST:-0}
KEEP=${KEEP:-0}
WORLD=EnderStorageE2E

[ -x "$CTL" ] || { echo "missing horizon-ctl: $CTL" >&2; exit 1; }
[ -x "$GAME" ] || { echo "missing horizon-client: $GAME" >&2; exit 1; }
[ -d "$RES/assets" ] || { echo "missing prepared resources: $RES" >&2; exit 1; }

SCRATCH=$(mktemp -d "${E2E_TMP:-/tmp/opencode}/enderstorage-home.XXXXXX")
SHOT_DIR=${SHOT_DIR:-$SCRATCH/shots}
mkdir -p "$SHOT_DIR"
export HORIZON_HOME=$SCRATCH/game
export HORIZON_LAUNCHER_HOME=$SCRATCH/launcher
export XDG_DATA_HOME=$SCRATCH/data
export XDG_CONFIG_HOME=$SCRATCH/config
export HORIZON_NO_AUDIO=1
mkdir -p "$(dirname "$SOCK")" "$XDG_CONFIG_HOME"
rm -f "$SOCK"

ctl() { "$CTL" --socket "$SOCK" "$@"; }
say() { ctl chat "/$1" >/dev/null; }
fail() { echo "FAIL: $*" >&2; ctl logs --lines 60 >&2 || true; exit 1; }

# The non-null slots of the container at a position, as JSON.
slots() { ctl container "$1" "$2" "$3" | jq -c '[.slots[] | select(. != null)]'; }
# has ITEM COUNT: the container at the position holds exactly COUNT of ITEM.
has() { # has X Y Z ITEM COUNT
    local got
    got=$(slots "$1" "$2" "$3")
    jq -e --arg item "$4" --argjson count "$5" \
        '[.[] | select(.item == $item) | .count] | add // 0 | . == $count' <<<"$got" >/dev/null \
        || fail "expected $5 x $4 at $1,$2,$3; got $got"
    echo "  has($1,$2,$3) $4 x$5: ok"
}
empty() { # empty X Y Z
    local got
    got=$(slots "$1" "$2" "$3")
    jq -e 'length == 0' <<<"$got" >/dev/null \
        || fail "expected an empty container at $1,$2,$3; got $got"
    echo "  empty($1,$2,$3): ok"
}
# expect_slots X Y Z N: the container at the position parses exactly N slots.
expect_slots() {
    local got
    got=$(ctl container "$1" "$2" "$3" | jq '.slots | length')
    echo "  container($1,$2,$3) slots: $got"
    [ "$got" = "$4" ] || fail "expected $4 slots at $1,$2,$3; got $got"
}
info() { # info X Y Z: the /enderstorage info line
    # Since 0.2.1 the readout requires physical access: the frequency it prints is the key to a
    # public linked store, so an ordinary player has to be able to touch the block. The harness
    # player stands beside it for the read and is put back exactly where it was, so the scenario's
    # own positioning is untouched. No operator is used: the run proves the ordinary-player path.
    local before x y z r
    before=$(ctl state | jq -r '.player.position | @csv')
    IFS=, read -r x y z <<<"$before"
    ctl command "execute in minecraft:the_end run tp @s $(($1 + 3)).5 $(($2 + 1)) $(($3)).5" >/dev/null
    ctl wait 3 >/dev/null
    say "enderstorage info $1 $2 $3"
    ctl wait 4 >/dev/null
    r=$(ctl messages 6 | jq -r '.chat[]' | grep -m1 -E 'Ender (Chest|Tank):' || true)
    ctl command "execute in minecraft:the_end run tp @s $x $y $z" >/dev/null
    ctl wait 2 >/dev/null
    printf '%s\n' "$r"
}
expect_info() { # expect_info X Y Z TEXT
    local line
    line=$(info "$1" "$2" "$3")
    echo "  info($1,$2,$3): $line"
    case "$line" in
        *"$4"*) ;;
        *) fail "expected /enderstorage info to say '$4', got '$line'" ;;
    esac
}

# open_menu X Y Z: aim at the block and right-click it until its container screen
# is open (bounded). A first click right after a previous menu close is sometimes
# refused server-side (measured: the 54-slot leg's own retry, and run 50023122536
# where the 9-slot leg had none and failed), so this retries with the screen
# re-read and closes any late-opened menu before the next attempt.
open_menu() {
    local attempt
    ctl look-at-block "$1" "$2" "$3" >/dev/null || return 1
    ctl wait 4
    for attempt in 1 2 3; do
        ctl interact "$1" "$2" "$3" >/dev/null
        ctl wait 8
        if ctl screen | jq -e '.screen == "container"' >/dev/null; then return 0; fi
        ctl close >/dev/null 2>&1 || true
        ctl wait 4
    done
    return 1
}

cleanup() {
    ctl quit >/dev/null 2>&1 || true
    sleep 1
    if [ "$KEEP" = 1 ]; then
        echo "kept scratch: $SCRATCH" >&2
    else
        rm -rf "$SCRATCH" 2>/dev/null || true
    fi
}
finish() { local rc=$?; cleanup; echo "EXIT:$rc"; return $rc; }
trap finish EXIT

launch() {
    rm -f "$SOCK"
    cd "$SCRATCH"
    "$CTL" --socket "$SOCK" launch \
        --game "$GAME" --world "$WORLD" --seed 20261105 --creative --offscreen --wait \
        --resources "$RES" "${DEV_MOD[@]}" >/dev/null
    ctl wait-ready 120
    ctl wait 40
}

# The first launch only: a stone floor and a clear volume in The End. The
# player's End chunk is not loaded the instant the teleport lands (a debug
# build loads terrain slowly), so wait for it before filling.
arena() {
    ctl command "execute in minecraft:the_end run tp @s 0.5 64 3.5"
    local loaded=false
    for _ in $(seq 1 120); do
        ctl wait 5
        if [ "$(ctl block 0 63 0 | jq -r '.loaded // false')" = true ]; then
            loaded=true
            break
        fi
    done
    [ "$loaded" = true ] || fail "the End arena chunk never loaded"
    # The floor reaches x=34: the anarchy chest stands at 28,64,0 and its
    # broken drop bounced to x=30.3 and fell into the End void on a floor
    # ending at 24 (measured: drops{chest,diamond} in the break reply, no
    # item entity left to read).
    ctl command "execute in minecraft:the_end run fill -8 63 -8 34 63 24 minecraft:stone"
    ctl command "execute in minecraft:the_end run fill -8 64 -8 34 74 24 minecraft:air"
    ctl command "execute in minecraft:the_end run kill @e[type=!player]"
    # Hostile mobs respawn in the End and the click legs run in survival: run
    # 49887697520 died before the owned-detach interact ("the player is dead;
    # use: respawn"). Peaceful keeps the arena free of hostile mobs for the
    # whole run and regenerates the player between the survival legs; no leg
    # asserts anything about mobs.
    ctl command "difficulty peaceful" >/dev/null
    ctl wait 20
}

echo "== launch (The End arena, content + native bundle) =="
launch
arena

echo "== place A (default), B (default) and C (blue) =="
ctl command "execute in minecraft:the_end run setblock 0 64 0 enderstorage:ender_chest"
ctl command "execute in minecraft:the_end run setblock 4 64 0 enderstorage:ender_chest"
ctl command "execute in minecraft:the_end run setblock 8 64 0 enderstorage:ender_chest"
say "enderstorage freq 8 64 0 blue blue blue"
ctl wait 10
expect_info 0 64 0 "white / white / white"
expect_info 8 64 0 "blue / blue / blue"

echo "== the same frequency shares the 27 slots =="
ctl container 0 64 0 minecraft:diamond 5
ctl wait 6
if [ "$SELFTEST" = 1 ]; then
    # Deliberately wrong: B is on the same frequency, so it must hold them.
    got=$(slots 4 64 0)
    if jq -e 'length == 0' <<<"$got" >/dev/null; then
        echo "(selftest) the shared inventory is unexpectedly empty - the inversion passed"
    else
        fail "(selftest, must fail) expected an empty container at 4,64,0; got $got"
    fi
else
    has 4 64 0 minecraft:diamond 5
fi
has 0 64 0 minecraft:diamond 5
echo "A=$(slots 0 64 0)"
echo "B=$(slots 4 64 0)"

echo "== a different frequency is isolated =="
empty 8 64 0

echo "== the chest opens its 27-slot container menu =="
ctl interact 0 64 0
ctl wait 6
state=$(ctl screen)
jq -e '.screen == "container"' <<<"$state" >/dev/null || fail "the chest did not open a container: $(jq -c '{screen,container}' <<<"$state")"
jq -e '[.slots[] | select(.slot >= 300)] | length == 27' <<<"$state" >/dev/null \
    || fail "the menu does not have 27 container slots: $(jq -c '[.slots[] | select(.slot >= 300)] | length' <<<"$state")"
jq -e '[.slots[] | select(.slot >= 300 and .item == "minecraft:diamond" and .count == 5)] | length == 1' <<<"$state" >/dev/null \
    || fail "the menu does not show the shared diamonds"
ctl close
ctl wait 4

echo "== the chest menu title is the frequency (gap 7) =="
# The menu title is the container's custom name (BaseContainerBlockEntity.getName),
# kept on the frequency by the chest's tick: the default frequency keeps the
# block's own name, any other frequency names the three colours. The menu stays
# the vanilla 27-slot generic_9x3, so nothing about its slots changes.
ctl command "execute in minecraft:the_end run setblock 10 64 0 enderstorage:ender_chest"
ctl wait 6
ctl command "execute in minecraft:the_end run tp @s 10.5 64 2.5" >/dev/null
ctl wait 4
ctl interact 10 64 0
ctl wait 6
state=$(ctl screen)
jq -e '.screen == "container"' <<<"$state" >/dev/null || fail "the title chest did not open a container: $(jq -c '{screen,container}' <<<"$state")"
title=$(jq -r '[.title[].text] | join("")' <<<"$state")
echo "  default title: $title"
[ "$title" = "Ender Chest" ] || fail "the default-frequency title is not the block's own name: '$title'"
ctl close
ctl wait 4
say "enderstorage freq 10 64 0 cyan cyan cyan"
ctl wait 6
ctl interact 10 64 0
ctl wait 6
state=$(ctl screen)
title=$(jq -r '[.title[].text] | join("")' <<<"$state")
echo "  cyan title: $title"
case "$title" in
    *"cyan / cyan / cyan"*) ;;
    *) fail "the chest title does not name the frequency: '$title'" ;;
esac
jq -e '[.slots[] | select(.slot >= 300)] | length == 27' <<<"$state" >/dev/null \
    || fail "the titled menu is not the 27-slot generic_9x3: $(jq -c '[.slots[] | select(.slot >= 300)] | length' <<<"$state")"
ctl close
ctl wait 4

echo "== a hopper and a comparator still reach the chest container =="
# The title rides the container's name; the container stays the block entity's:
# a hopper above pushes in, a comparator beside reads it, a hopper below pulls out.
ctl command "execute in minecraft:the_end run setblock 6 64 0 enderstorage:ender_chest"
say "enderstorage freq 6 64 0 magenta magenta magenta"
ctl wait 6
ctl command "execute in minecraft:the_end run tp @s 6.5 64 2.5" >/dev/null
ctl wait 4
ctl command "execute in minecraft:the_end run setblock 6 65 0 minecraft:hopper"
ctl command "execute in minecraft:the_end run setblock 7 64 0 minecraft:comparator[facing=west]"
ctl container 6 65 0 minecraft:gold_ingot 3 >/dev/null
ctl wait 40
has 6 64 0 minecraft:gold_ingot 3
state=$(ctl block 7 64 0 | jq -r '.state')
echo "  comparator with items: $state"
case "$state" in
    *powered=true*) ;;
    *) fail "the comparator does not read the chest's items: $state" ;;
esac
ctl command "execute in minecraft:the_end run setblock 6 63 0 minecraft:hopper"
ctl wait 60
has 6 63 0 minecraft:gold_ingot 3
empty 6 64 0
state=$(ctl block 7 64 0 | jq -r '.state')
echo "  comparator after the pull: $state"
case "$state" in
    *powered=false*) ;;
    *) fail "the comparator still reads items after the hopper pulled them: $state" ;;
esac
ctl command "execute in minecraft:the_end run tp @s 0.5 64 3.5" >/dev/null
ctl wait 4

echo "== a dye click sets the next band and consumes one dye =="
# Survival: creative does not consume the dye (upstream checks instabuild).
ctl command "gamemode survival"
ctl give minecraft:red_dye 3
ctl wait 4
ctl select minecraft:red_dye
ctl wait 4
ctl interact 0 64 0
ctl wait 6
expect_info 0 64 0 "red / white / white"
ctl inventory | jq -e '[.hotbar[] | select(.item == "minecraft:red_dye") | .count] | add // 0 | . == 2' >/dev/null \
    || fail "the dye click did not consume one dye: $(ctl inventory | jq -c '[.hotbar[] | select(.item == "minecraft:red_dye")]')"
ctl messages 8 | jq -r '.actionbar // ""' | grep -q 'EnderStorage:' \
    || fail "no action-bar readout after the dye click"
# The dye click claimed the use: no menu opened.
ctl screen | jq -e '.screen != "container"' >/dev/null || fail "the dye click opened the menu"
ctl command "gamemode creative"

echo "== re-colouring commits to the old frequency =="
say "enderstorage freq 0 64 0 white white white"
ctl wait 6
expect_info 0 64 0 "white / white / white"
has 0 64 0 minecraft:diamond 5
say "enderstorage freq 4 64 0 red white white"
ctl wait 6
empty 4 64 0
ctl container 4 64 0 minecraft:gold_ingot 3
ctl wait 6
has 4 64 0 minecraft:gold_ingot 3
has 0 64 0 minecraft:diamond 5
say "enderstorage freq 0 64 0 red white white"
ctl wait 6
has 0 64 0 minecraft:gold_ingot 3
say "enderstorage freq 0 64 0 white white white"
ctl wait 6
has 0 64 0 minecraft:diamond 5

echo "== a broken chest drops its frequency and keeps the store =="
say "enderstorage freq 8 64 0 blue blue blue"
ctl container 8 64 0 minecraft:emerald 3
ctl wait 6
ctl command "gamemode survival"
ctl give minecraft:diamond_pickaxe
ctl wait 4
ctl select minecraft:diamond_pickaxe
ctl command "execute in minecraft:the_end run tp @s 7.5 64 2.5"
ctl wait 6
ctl break 8 64 0
ctl wait 10
drops=$(ctl entities 8 minecraft:item)
held_json=$(ctl inventory)
ground_blue=$(jq '[.entities[] | select(.item.item == "enderstorage:ender_chest" and (.item.components // "" | contains("blue,blue,blue")))] | length' <<<"$drops")
inv_blue=$(jq '([(.hotbar // [])[], (.main // [])[]] | map(select(. != null and .item == "enderstorage:ender_chest" and (.components // "" | contains("blue,blue,blue")))) | length)' <<<"$held_json")
echo "dropped/held blue chests: ground=$ground_blue inventory=$inv_blue"
# The pin's break helper may hand the drop straight to the player (it reports
# `picked_up`), so accept either a ground item or the inventory copy.
if [ "$ground_blue" -lt 1 ] && [ "$inv_blue" -lt 1 ]; then
    fail "the broken chest dropped no blue chest item: $drops / $(jq -c '{hotbar,main}' <<<"$held_json")"
fi
# Remove the picked-up copy so the next phase's held-item check is unambiguous.
ctl command "clear @s enderstorage:ender_chest"
ctl wait 4
# The store kept the emeralds: the same frequency placed elsewhere shows them.
ctl command "gamemode creative"
ctl give enderstorage:ender_chest 1
ctl wait 4
ctl select enderstorage:ender_chest
ctl wait 4
say "enderstorage freq held blue blue blue"
ctl wait 6
ctl inventory | jq -e '[.hotbar[] | select(.item == "enderstorage:ender_chest" and (.components // "" | contains("blue,blue,blue")))] | length == 1' >/dev/null \
    || fail "the held chest did not take the blue frequency: $(ctl inventory | jq -c '[.hotbar[] | select(.item == "enderstorage:ender_chest")]')"
ctl command "execute in minecraft:the_end run tp @s 11.5 64 3.5"
ctl wait 6
ctl place 12 64 0
ctl wait 8
has 12 64 0 minecraft:emerald 3

echo "== a vanilla barrel never shares =="
ctl command "execute in minecraft:the_end run setblock 16 64 0 minecraft:barrel"
ctl wait 4
ctl container 16 64 0 minecraft:stick 7
ctl wait 6
has 16 64 0 minecraft:stick 7
has 12 64 0 minecraft:emerald 3
has 12 64 0 minecraft:stick 0
has 16 64 0 minecraft:emerald 0

echo "== the pouch: use opens the same frequency store, deposit reads back in the chest =="
# White pouch (the default) over chest A (0,64,0, white, 5 diamonds).
ctl command "gamemode creative" >/dev/null
ctl command "clear @s" >/dev/null
ctl give enderstorage:ender_pouch 1
ctl wait 4
ctl select enderstorage:ender_pouch
ctl wait 4
ctl inventory | jq -e '[.hotbar[] | select(.item == "enderstorage:ender_pouch")] | length == 1' >/dev/null \
    || fail "the pouch did not reach the inventory: $(ctl inventory | jq -c '[.hotbar[] | select(.item == "enderstorage:ender_pouch")]')"
# Aim at the sky: `ctl use-item` right-clicks the crosshair target, and the
# previous legs left the crosshair on the blue chest at 12,64,0, whose own
# menu (3 emeralds) opened instead of the pouch's use-in-air. Measured in
# pouch/e2e-default.log first run: pouch screen showed emerald at slot 300.
ctl command "execute in minecraft:the_end run tp @s 1.5 64 5.5 0 -90" >/dev/null
ctl wait 4
echo "  state before pouch use: $(ctl state | jq -c '{pos: .player.position, target}')"
ctl use-item
ctl wait 8
state=$(ctl screen)
echo "  pouch screen: $(jq -c '{screen, slots: [.slots[] | select(.slot >= 300 and .item != null)]}' <<<"$state")"
jq -e '.screen == "container"' <<<"$state" >/dev/null \
    || fail "the pouch did not open a container menu: $(jq -c '{screen,container}' <<<"$state")"
jq -e '[.slots[] | select(.slot >= 300)] | length == 27' <<<"$state" >/dev/null \
    || fail "the pouch menu does not have 27 slots: $(jq -c '[.slots[] | select(.slot >= 300)] | length' <<<"$state")"
# The pouch menu is a server-built menu, so its title is the Text the port passed
# to open_menu: the plain item name at the default frequency (the differential
# for the blue pouch below, which names its colours).
title=$(jq -r '[.title[].text] | join("")' <<<"$state")
echo "  default pouch title: $title"
[ "$title" = "Ender Pouch" ] || fail "the default-frequency pouch title is not the plain item name: '$title'"
jq -e '[.slots[] | select(.slot >= 300 and .item == "minecraft:diamond" and .count == 5)] | length == 1' <<<"$state" >/dev/null \
    || fail "the pouch menu does not list the white store's 5 diamonds"
# Deposit 3 gold ingots through the pouch menu (pick up on the cursor from the
# inventory, place into the first empty menu slot), then read them back in A.
ctl give minecraft:gold_ingot 3
ctl wait 4
gold_screen_slot=$(ctl screen | jq -r '[.slots[] | select(.slot < 300 and .item == "minecraft:gold_ingot")] | first | .slot // empty')
[ -n "$gold_screen_slot" ] || fail "no gold ingots in the pouch menu's player inventory: $(ctl screen | jq -c '[.slots[] | select(.item != null)]')"
empty_menu_slot=$(ctl screen | jq -r '[.slots[] | select(.slot >= 300 and .item == null)] | first | .slot // empty')
[ -n "$empty_menu_slot" ] || fail "no empty slot in the pouch menu"
ctl click-slot "$gold_screen_slot"
ctl wait 4
ctl click-slot "$empty_menu_slot"
ctl wait 8
state=$(ctl screen)
echo "  pouch after deposit: $(jq -c '[.slots[] | select(.slot >= 300 and .item != null)]' <<<"$state")"
jq -e --argjson slot "$empty_menu_slot" '[.slots[] | select(.slot == $slot and .item == "minecraft:gold_ingot" and .count == 3)] | length == 1' <<<"$state" >/dev/null \
    || fail "the deposited gold is not in the pouch menu at slot $empty_menu_slot"
ctl close
ctl wait 4
has 0 64 0 minecraft:gold_ingot 3
has 0 64 0 minecraft:diamond 5

echo "== the pouch: a blue pouch shows the blue store, not the white one =="
ctl command "clear @s enderstorage:ender_pouch" >/dev/null
ctl wait 4
ctl give enderstorage:ender_pouch 1
ctl wait 4
ctl select enderstorage:ender_pouch
ctl wait 4
say "enderstorage freq held blue blue blue"
ctl wait 6
ctl command "execute in minecraft:the_end run tp @s 1.5 64 5.5 0 -90" >/dev/null
ctl wait 4
ctl use-item
ctl wait 8
state=$(ctl screen)
echo "  blue pouch screen: $(jq -c '[.slots[] | select(.slot >= 300 and .item != null)]' <<<"$state")"
jq -e '[.slots[] | select(.slot >= 300 and .item == "minecraft:emerald" and .count == 3)] | length == 1' <<<"$state" >/dev/null \
    || fail "the blue pouch does not list the blue store's 3 emeralds"
jq -e '[.slots[] | select(.slot >= 300 and .item == "minecraft:diamond")] | length == 0' <<<"$state" >/dev/null \
    || fail "the blue pouch shows the white store's diamonds (frequencies are not isolated)"
title=$(jq -r '[.title[].text] | join("")' <<<"$state")
echo "  blue pouch title: $title"
case "$title" in
    *"blue / blue / blue"*) ;;
    *) fail "the pouch title does not name the frequency: '$title'" ;;
esac
ctl screenshot "$SHOT_DIR/pouch-title-blue.png" || fail "the pouch-title screenshot failed"
echo "  screenshot: $SHOT_DIR/pouch-title-blue.png (read-open by the agent, never committed)"
ctl close
ctl wait 4

echo "== the pouch drag: a ctl drag degenerates to a whole-stack putdown (blocked(ctl-quick-craft-drag)) =="
# No control verb makes the client send a multi-slot QUICK_CRAFT drag into a
# mod menu at this pin (measured: press+move drags in 8 point variants place
# the whole stack in the press slot and never collect a second slot; zero
# mode-5 sequences reach menu_clicked — drag-gate/probe.log). So the
# observable behaviour is a plain putdown of the whole stack into the press
# slot; assert exactly that plus conservation, so a future pin that starts
# sending real drags fails this leg loudly instead of passing quietly.
ctl command "clear @s enderstorage:ender_pouch" >/dev/null
ctl wait 4
ctl give enderstorage:ender_pouch 1
ctl wait 4
ctl select enderstorage:ender_pouch
ctl wait 4
say "enderstorage freq held lime lime lime"
ctl wait 6
ctl give minecraft:gold_ingot 9
ctl wait 4
ctl command "execute in minecraft:the_end run tp @s 1.5 64 5.5 0 -90" >/dev/null
ctl wait 4
ctl use-item
ctl wait 8
state=$(ctl screen)
jq -e '[.slots[] | select(.slot >= 300 and .item != null)] | length == 0' <<<"$state" >/dev/null \
    || fail "the lime pouch menu is not empty before the drag leg: $(jq -c '[.slots[] | select(.slot >= 300 and .item != null)]' <<<"$state")"
gold_slot=$(ctl screen | jq -r '[.slots[] | select(.slot < 300 and .item == "minecraft:gold_ingot" and .count == 9)] | first | .slot // empty')
[ -n "$gold_slot" ] || fail "no 9-gold stack in the pouch menu's player inventory"
ctl click-slot "$gold_slot"
ctl wait 6
ui=$(ctl ui)
c300=$(jq -r '[.widgets[] | select(.id == "slot-300")] | first | "\(.bounds[0] + 8) \(.bounds[1] + 8)"' <<<"$ui")
c301=$(jq -r '[.widgets[] | select(.id == "slot-301")] | first | "\(.bounds[0] + 8) \(.bounds[1] + 8)"' <<<"$ui")
[ -n "$c300" ] && [ "$c300" != "null null" ] || fail "no slot-300 widget bounds in ctl ui: $ui"
[ -n "$c301" ] && [ "$c301" != "null null" ] || fail "no slot-301 widget bounds in ctl ui: $ui"
echo "  drag points: slot-300 ($c300) slot-301 ($c301)"
# Word-splitting the centre pairs is intended (drag-at takes X Y X Y...).
# shellcheck disable=SC2086
ctl drag-at $c300 $c301
ctl wait 8
state=$(ctl screen)
echo "  pouch after the degenerate drag: $(jq -c '[.slots[] | select(.slot >= 300 and .item != null)]' <<<"$state")"
jq -e '[.slots[] | select(.slot == 300 and .item == "minecraft:gold_ingot" and .count == 9)] | length == 1' <<<"$state" >/dev/null \
    || fail "the degenerate drag did not put the whole 9-stack in the press slot 300: $(jq -c '[.slots[] | select(.slot >= 300 and .item != null)]' <<<"$state")"
jq -e '[.slots[] | select(.slot == 301 and .item != null)] | length == 0' <<<"$state" >/dev/null \
    || fail "the drag unexpectedly split into slot 301 (blocked(ctl-quick-craft-drag) changed — re-gate the drag): $(jq -c '[.slots[] | select(.slot >= 300 and .item != null)]' <<<"$state")"
jq -e '[.slots[] | select(.slot >= 300 and .item == "minecraft:gold_ingot") | .count] | add == 9' <<<"$state" >/dev/null \
    || fail "the degenerate drag did not conserve the 9 gold in the menu: $(jq -c '[.slots[] | select(.slot >= 300 and .item != null)]' <<<"$state")"
ctl close
ctl wait 4
ctl command "clear @s enderstorage:ender_pouch" >/dev/null
ctl command "clear @s minecraft:gold_ingot" >/dev/null
ctl wait 4

echo "== the pouch: sneak-use on a chest binds the pouch to that frequency =="
ctl command "clear @s enderstorage:ender_pouch" >/dev/null
ctl wait 4
ctl give enderstorage:ender_pouch 1
ctl wait 4
ctl select enderstorage:ender_pouch
ctl wait 4
ctl command "execute in minecraft:the_end run tp @s 11.5 64 2.5" >/dev/null
ctl wait 6
# Hold shift with `key shift down`, not `interact --sneak`: measured at the
# hook (pouch/probe-sneak2.log) --sneak's two-tick press reads
# is_secondary_use_active=Some(false) when on_item_use_first runs and the
# chest menu opens instead; the persistent key press reads Some(true), binds
# the pouch to blue,blue,blue and opens no menu.
ctl key shift down
ctl wait 10
ctl interact 12 64 0
ctl wait 8
ctl key shift up
ctl wait 4
ctl inventory | jq -e '[.hotbar[] | select(.item == "enderstorage:ender_pouch" and (.components // "" | contains("blue,blue,blue")))] | length == 1' >/dev/null \
    || fail "sneak-using the pouch on the blue chest did not bind it: $(ctl inventory | jq -c '[.hotbar[] | select(.item == "enderstorage:ender_pouch")]')"
ctl screen | jq -e '.screen != "container"' >/dev/null \
    || { ctl close; }
ctl wait 4
ctl command "execute in minecraft:the_end run tp @s 1.5 64 5.5 0 -90" >/dev/null
ctl wait 4
ctl use-item
ctl wait 8
state=$(ctl screen)
echo "  bound pouch screen: $(jq -c '[.slots[] | select(.slot >= 300 and .item != null)]' <<<"$state")"
jq -e '[.slots[] | select(.slot >= 300 and .item == "minecraft:emerald" and .count == 3)] | length == 1' <<<"$state" >/dev/null \
    || fail "the bound pouch does not list the blue store's 3 emeralds"
ctl close
ctl wait 4
ctl command "clear @s" >/dev/null

echo "== the tank: a water bucket fills the shared tank, an empty bucket drains it back =="
# At 0b14f8a/0a875da/11cd443 this was a recorded pin gap (the declared tank kept no insert);
# at 7ec3f5b the insert persists, but the engine's bucket target is the cell above the tank,
# which `fill_bucket` resolves back to the tank it was aimed at. The fill asserts the real
# behaviour: both white tanks read the shared 1000 mB, the blue channel stays empty, and
# nothing is poured into the world. Drained straight back so the legs below start empty.
ctl command "execute in minecraft:the_end run setblock 18 64 0 enderstorage:ender_tank"
ctl command "execute in minecraft:the_end run setblock 22 64 0 enderstorage:ender_tank"
ctl command "execute in minecraft:the_end run setblock 20 64 4 enderstorage:ender_tank"
say "enderstorage freq 20 64 4 blue blue blue"
ctl wait 10
expect_info 18 64 0 "empty 0 mB"
expect_info 22 64 0 "empty 0 mB"
expect_info 20 64 4 "empty 0 mB"
# Stand beside the tank: `ctl interact` enforces the 4.5-block reach.
ctl command "execute in minecraft:the_end run tp @s 18.5 64 2.5"
ctl wait 6
ctl command "gamemode survival"
ctl give minecraft:water_bucket 1
ctl wait 4
ctl select minecraft:water_bucket
ctl wait 4
ctl interact 18 64 0
ctl wait 20
expect_info 18 64 0 "minecraft:water 1000 mB, 1000 mB in the store"
expect_info 22 64 0 "minecraft:water 1000 mB, 1000 mB in the store"
expect_info 20 64 4 "empty 0 mB"
# Nothing was poured: the fill went into the tank, not the cell above it.
pour=$(ctl block 18 65 0 | jq -r '.name // .block // empty')
[ "$pour" != "minecraft:water" ] || fail "the bucket poured into the world beside the tank"
echo "  beside the tank: $pour"
# Drain it back with the empty bucket now in hand (same spot, same aim).
ctl command "execute in minecraft:the_end run tp @s 18.5 64 2.5"
ctl wait 6
ctl interact 18 64 0
ctl wait 20
expect_info 18 64 0 "empty 0 mB"
expect_info 22 64 0 "empty 0 mB"
expect_info 20 64 4 "empty 0 mB"

echo "== bug 2: a tank placed from an item on a stocked frequency keeps the shared fluid =="
# 0.2.3 lost it: the placement switched the tank, recorded the store's tank as its snapshot
# without writing it into the entity, and the next tick read the entity's empty tank and
# subtracted the whole 4,000 mB from the store (tanks.dat `red,white,white - 0`). The compound
# write stocks the frequency; the red frequency differs from a fresh tank's white default, so
# the placement's pending switch is the path that lost it.
ctl command "gamemode creative" >/dev/null
ctl command "clear @s" >/dev/null
say "enderstorage freq 18 64 0 red white white"
ctl wait 10
ctl command 'execute in minecraft:the_end run data merge block 18 64 0 {fluids:[{Fluid:"minecraft:water",Amount:4000}]}'
ctl wait 10
expect_info 18 64 0 "minecraft:water 4000 mB, 4000 mB in the store"
ctl give enderstorage:ender_tank 1
ctl wait 4
ctl select enderstorage:ender_tank
ctl wait 4
say "enderstorage freq held red white white"
ctl wait 6
ctl command "execute in minecraft:the_end run tp @s 15.5 64 2.5"
ctl wait 6
ctl place 14 64 0
ctl wait 20
expect_info 18 64 0 "minecraft:water 4000 mB, 4000 mB in the store"
expect_info 14 64 0 "minecraft:water 4000 mB, 4000 mB in the store"
TANKS="$SCRATCH/saves/$WORLD/enderstorage/tanks.dat"
ctl save >/dev/null 2>&1 || true
grep -q 't red,white,white minecraft:water 4000' "$TANKS" \
    || fail "placing the second tank erased the shared fluid: $(cat "$TANKS" 2>/dev/null)"
echo "  tanks.dat after the second tank: $(grep 't red' "$TANKS")"

echo "== bug 1: an empty bucket drains one bucket and the rest of the stack survives =="
# 0.2.3 replaced the whole held stack with one full bucket: eight empty buckets became one item.
# A fresh tank stocks the white frequency through its compound, as above.
ctl command "execute in minecraft:the_end run setblock 20 64 0 enderstorage:ender_tank"
ctl wait 10
ctl command 'execute in minecraft:the_end run data merge block 20 64 0 {fluids:[{Fluid:"minecraft:water",Amount:4000}]}'
ctl wait 10
ctl command "execute in minecraft:the_end run tp @s 21.5 64 2.5"
ctl wait 6
expect_info 20 64 0 "minecraft:water 4000 mB, 4000 mB in the store"
ctl command "gamemode survival" >/dev/null
ctl command "clear @s" >/dev/null
ctl give minecraft:bucket 8
ctl wait 4
ctl select minecraft:bucket
ctl wait 4
ctl command "execute in minecraft:the_end run tp @s 21.5 64 2.5"
ctl wait 6
ctl interact 20 64 0
ctl wait 20
inv=$(ctl inventory)
buckets=$(jq '[ (.hotbar // [])[], (.main // [])[] | select(. != null and .item == "minecraft:bucket") | .count ] | add // 0' <<<"$inv")
full=$(jq '[ (.hotbar // [])[], (.main // [])[] | select(. != null and .item == "minecraft:water_bucket") | .count ] | add // 0' <<<"$inv")
echo "  inventory after the drain: $buckets empty + $full full"
[ "$buckets" = 7 ] || fail "the stack lost buckets: expected 7 empty buckets left, got $buckets ($(jq -c '{hotbar,main}' <<<"$inv"))"
[ "$full" = 1 ] || fail "the drain did not produce one full bucket: got $full ($(jq -c '{hotbar,main}' <<<"$inv"))"
expect_info 20 64 0 "minecraft:water 3000 mB, 3000 mB in the store"
ctl save >/dev/null 2>&1 || true
grep -q 't white,white,white minecraft:water 3000' "$TANKS" \
    || fail "the drain did not reach the tank's frequency: $(grep 't white' "$TANKS")"
echo "  tanks.dat after the drain: $(grep 't white,white,white minecraft:water' "$TANKS")"

echo "== a vanilla cauldron still takes the bucket and keeps the stack (differential control) =="
ctl command "execute in minecraft:the_end run setblock 20 64 6 minecraft:cauldron"
ctl wait 4
ctl command "execute in minecraft:the_end run tp @s 20.5 64 8.5"
ctl wait 6
ctl command "clear @s" >/dev/null
ctl give minecraft:water_bucket 1
ctl wait 4
ctl select minecraft:water_bucket
ctl wait 4
ctl interact 20 64 6
ctl wait 6
state=$(ctl block 20 64 6 | jq -r '.name // .block // empty')
[ "$state" = "minecraft:water_cauldron" ] \
    || fail "the vanilla cauldron did not take the water (state=$state)"
echo "  cauldron state: $state"
expect_info 18 64 0 "minecraft:water 4000 mB"

echo "== owned: a diamond makes a chest personal; its store diverges from the public one =="
ctl command "execute in minecraft:the_end run setblock 24 64 0 enderstorage:ender_chest"
ctl wait 10
ctl command "gamemode survival" >/dev/null
ctl command "clear @s" >/dev/null
ctl give minecraft:diamond 4
ctl wait 4
ctl select minecraft:diamond
ctl wait 4
diamonds=$(ctl inventory | jq '[ (.hotbar // [])[], (.main // [])[] | select(. != null and .item == "minecraft:diamond") | .count ] | add // 0')
ctl command "execute in minecraft:the_end run tp @s 23.5 64 2.5"
ctl wait 6
ctl interact 24 64 0
ctl wait 8
after=$(ctl inventory | jq '[ (.hotbar // [])[], (.main // [])[] | select(. != null and .item == "minecraft:diamond") | .count ] | add // 0')
echo "  diamonds around the assign click: $diamonds -> $after"
[ "$after" = $((diamonds - 1)) ] || fail "assigning ownership did not consume one diamond ($diamonds -> $after)"
line=$(info 24 64 0)
echo "  info(24,64,0) after assign: $line"
owner=$(sed -n 's/.*(owner \([0-9a-f]*\)).*/\1/p' <<<"$line")
[ "${#owner}" = 32 ] || fail "the owned chest's info carries no 32-hex owner: $line"
case "$line" in
    *"white / white / white (owner $owner)"*) ;;
    *) fail "the owned chest's info does not name its owner: $line" ;;
esac
ctl command "gamemode creative" >/dev/null
# The owned store starts empty even though the public white store (chest A)
# holds 5 diamonds: same colours, different key.
has 24 64 0 minecraft:diamond 0
ctl container 24 64 0 minecraft:iron_ingot 7
ctl wait 8
has 24 64 0 minecraft:iron_ingot 7
has 24 64 0 minecraft:diamond 0
has 0 64 0 minecraft:iron_ingot 0
has 0 64 0 minecraft:diamond 5

echo "== owned: the chest menu title names the owner; a public chest of the same colours does not =="
# The owner rides the container's custom name as text (the 0.2.13 title
# surface): the owned white chest and the public white chest A carry the same
# three colours, told apart only by the owner suffix, exactly like the pouch.
ctl command "clear @s" >/dev/null
ctl wait 4
ctl command "execute in minecraft:the_end run tp @s 23.5 64 2.5" >/dev/null
ctl wait 6
ctl interact 24 64 0
ctl wait 6
state=$(ctl screen)
jq -e '.screen == "container"' <<<"$state" >/dev/null || fail "the owned chest did not open a container: $(jq -c '{screen,container}' <<<"$state")"
owned_chest_title=$(jq -r '[.title[].text] | join("")' <<<"$state")
echo "  owned chest title: $owned_chest_title"
case "$owned_chest_title" in
    *"white / white / white (owner $owner)"*) ;;
    *) fail "the owned chest title does not name its owner: '$owned_chest_title'" ;;
esac
ctl screenshot "$SHOT_DIR/owned-chest-title.png" || fail "the owned-chest-title screenshot failed"
echo "  screenshot: $SHOT_DIR/owned-chest-title.png (read-open by the agent, never committed)"
ctl close
ctl wait 4
# The public white chest (the title leg's chest, re-coloured back) on the same
# three colours keeps the plain block name - the differential for the owner.
say "enderstorage freq 10 64 0 white white white"
ctl wait 6
ctl command "execute in minecraft:the_end run tp @s 9.5 64 2.5" >/dev/null
ctl wait 6
ctl interact 10 64 0
ctl wait 6
state=$(ctl screen)
jq -e '.screen == "container"' <<<"$state" >/dev/null || fail "the public chest did not open a container: $(jq -c '{screen,container}' <<<"$state")"
public_chest_title=$(jq -r '[.title[].text] | join("")' <<<"$state")
echo "  public chest title: $public_chest_title"
[ "$public_chest_title" = "Ender Chest" ] || fail "the public default chest title is not the block's own name: '$public_chest_title'"
[ "$public_chest_title" != "$owned_chest_title" ] || fail "the owned and public chest titles are indistinguishable: '$public_chest_title'"
ctl close
ctl wait 4

echo "== owned: a pouch bound to the owned chest lists the owned store; a public pouch does not =="
ctl command "clear @s" >/dev/null
ctl wait 4
ctl give enderstorage:ender_pouch 1
ctl wait 4
ctl select enderstorage:ender_pouch
ctl wait 4
ctl command "execute in minecraft:the_end run tp @s 23.5 64 2.5"
ctl wait 6
ctl key shift down
ctl wait 10
ctl interact 24 64 0
ctl wait 8
ctl key shift up
ctl wait 4
pouch_comp=$(ctl inventory | jq -r '[.hotbar[] | select(.item == "enderstorage:ender_pouch")] | first | .components // ""')
echo "  bound pouch components: $pouch_comp"
case "$pouch_comp" in *"@$owner"*) ;; *) fail "the pouch bound to the owned chest does not carry its owner: $pouch_comp" ;; esac
ctl screen | jq -e '.screen != "container"' >/dev/null || { ctl close; fail "sneak-binding the pouch opened a container instead of binding"; }
ctl wait 4
# The bind must not have detached the chest (the pouch is not a diamond).
line=$(info 24 64 0)
case "$line" in *"(owner $owner)"*) ;; *) fail "binding the pouch disturbed the chest's owner: $line" ;; esac
ctl command "execute in minecraft:the_end run tp @s 1.5 64 5.5 0 -90" >/dev/null
ctl wait 4
ctl use-item
ctl wait 8
state=$(ctl screen)
echo "  owned pouch screen: $(jq -c '[.slots[] | select(.slot >= 300 and .item != null)]' <<<"$state")"
jq -e '[.slots[] | select(.slot >= 300 and .item == "minecraft:iron_ingot" and .count == 7)] | length == 1' <<<"$state" >/dev/null \
    || fail "the owned pouch does not list the owned store's 7 iron ingots"
jq -e '[.slots[] | select(.slot >= 300 and .item == "minecraft:diamond")] | length == 0' <<<"$state" >/dev/null \
    || fail "the owned pouch shows the public store's diamonds"
# The owner rides the title as text (Text has no owner field): the same
# colours as the public pouch below, told apart only by the owner suffix.
owned_title=$(jq -r '[.title[].text] | join("")' <<<"$state")
echo "  owned pouch title: $owned_title"
case "$owned_title" in
    *"white / white / white (owner $owner)"*) ;;
    *) fail "the owned pouch title does not name its owner: '$owned_title'" ;;
esac
ctl screenshot "$SHOT_DIR/owned-pouch-title.png" || fail "the owned-pouch-title screenshot failed"
echo "  screenshot: $SHOT_DIR/owned-pouch-title.png (read-open by the agent, never committed)"
ctl close
ctl wait 4
# A fresh public pouch on the same (white) colours lists the public store.
ctl command "clear @s enderstorage:ender_pouch" >/dev/null
ctl wait 4
ctl give enderstorage:ender_pouch 1
ctl wait 4
ctl select enderstorage:ender_pouch
ctl wait 4
ctl command "execute in minecraft:the_end run tp @s 1.5 64 5.5 0 -90" >/dev/null
ctl wait 4
ctl use-item
ctl wait 8
state=$(ctl screen)
echo "  public pouch screen: $(jq -c '[.slots[] | select(.slot >= 300 and .item != null)]' <<<"$state")"
jq -e '[.slots[] | select(.slot >= 300 and .item == "minecraft:diamond" and .count == 5)] | length == 1' <<<"$state" >/dev/null \
    || fail "the public pouch does not list the public white store's 5 diamonds"
jq -e '[.slots[] | select(.slot >= 300 and .item == "minecraft:iron_ingot")] | length == 0' <<<"$state" >/dev/null \
    || fail "the public pouch shows the owned store's iron (owned/public keys are not distinct)"
public_title=$(jq -r '[.title[].text] | join("")' <<<"$state")
echo "  public pouch title: $public_title"
[ "$public_title" = "Ender Pouch" ] || fail "the public default pouch title is not the plain item name: '$public_title'"
[ "$public_title" != "$owned_title" ] || fail "the owned and public pouch titles are indistinguishable: '$public_title'"
ctl close
ctl wait 4

echo "== owned: two owned tanks share the owned fluid store; the public white tank does not =="
ctl command "gamemode survival" >/dev/null
ctl command "clear @s" >/dev/null
ctl give minecraft:diamond 2
ctl wait 4
ctl select minecraft:diamond
ctl wait 4
ctl command "execute in minecraft:the_end run setblock 24 64 4 enderstorage:ender_tank"
ctl wait 10
ctl command "execute in minecraft:the_end run tp @s 23.5 64 2.5"
ctl wait 6
ctl interact 24 64 4
ctl wait 8
line=$(info 24 64 4)
echo "  info(24,64,4) after tank assign: $line"
case "$line" in *"(owner $owner)"*) ;; *) fail "the owned tank's info does not name the chest's owner: $line" ;; esac
ctl command 'execute in minecraft:the_end run data merge block 24 64 4 {fluids:[{Fluid:"minecraft:water",Amount:4000}]}'
ctl wait 10
expect_info 24 64 4 "minecraft:water 4000 mB, 4000 mB in the store"
ctl command "execute in minecraft:the_end run setblock 22 64 6 enderstorage:ender_tank"
ctl wait 10
ctl command "execute in minecraft:the_end run tp @s 21.5 64 4.5"
ctl wait 6
ctl interact 22 64 6
ctl wait 8
line=$(info 22 64 6)
echo "  info(22,64,6) second owned tank: $line"
case "$line" in *"(owner $owner)"*"minecraft:water 4000 mB, 4000 mB in the store"*) ;; *) fail "the second owned tank does not share the owned store: $line" ;; esac
line=$(info 20 64 0)
echo "  info(20,64,0) public white tank: $line"
case "$line" in *"(owner"*) fail "the public tank's info names an owner: $line" ;; *) ;; esac
case "$line" in *"3000 mB in the store"*) ;; *) fail "the public white tank lost its own store reading: $line" ;; esac
ctl command "gamemode creative" >/dev/null

echo "== owned: a sneaking diamond click detaches back to colours-only and returns the diamond =="
ctl command "gamemode survival" >/dev/null
ctl command "clear @s" >/dev/null
ctl give minecraft:diamond 1
ctl wait 4
ctl select minecraft:diamond
ctl wait 4
ctl command "execute in minecraft:the_end run tp @s 23.5 64 2.5"
ctl wait 6
ctl key shift down
ctl wait 10
ctl interact 24 64 0
ctl wait 8
ctl key shift up
ctl wait 4
diamonds=$(ctl inventory | jq '[ (.hotbar // [])[], (.main // [])[] | select(. != null and .item == "minecraft:diamond") | .count ] | add // 0')
echo "  diamonds after the detach click: $diamonds"
[ "$diamonds" = 2 ] || fail "detaching did not return the diamond: $diamonds in inventory"
line=$(info 24 64 0)
echo "  info(24,64,0) after detach: $line"
case "$line" in *"(owner"*) fail "the detached chest still names an owner: $line" ;; *) ;; esac
case "$line" in *"white / white / white"*) ;; *) fail "the detached chest is not colours-only: $line" ;; esac
# Colours-only means the public store again: diamonds back, iron left behind.
has 24 64 0 minecraft:diamond 5
has 24 64 0 minecraft:iron_ingot 0
# A pouch sneak-bound now carries colours only (no '@owner').
ctl command "gamemode creative" >/dev/null
ctl command "clear @s" >/dev/null
ctl wait 4
ctl give enderstorage:ender_pouch 1
ctl wait 4
ctl select enderstorage:ender_pouch
ctl wait 4
ctl command "execute in minecraft:the_end run tp @s 23.5 64 2.5"
ctl wait 6
ctl key shift down
ctl wait 10
ctl interact 24 64 0
ctl wait 8
ctl key shift up
ctl wait 4
pouch_comp=$(ctl inventory | jq -r '[.hotbar[] | select(.item == "enderstorage:ender_pouch")] | first | .components // ""')
echo "  pouch components after the detach bind: $pouch_comp"
case "$pouch_comp" in *"white,white,white"*) ;; *) fail "the pouch bound after detach is not colours-only: $pouch_comp" ;; esac
case "$pouch_comp" in *"@"*) fail "the pouch bound after detach still carries an owner: $pouch_comp" ;; *) ;; esac
ctl command "execute in minecraft:the_end run tp @s 1.5 64 5.5 0 -90" >/dev/null
ctl wait 4
ctl use-item
ctl wait 8
state=$(ctl screen)
echo "  detached pouch screen: $(jq -c '[.slots[] | select(.slot >= 300 and .item != null)]' <<<"$state")"
jq -e '[.slots[] | select(.slot >= 300 and .item == "minecraft:diamond" and .count == 5)] | length == 1' <<<"$state" >/dev/null \
    || fail "the detached pouch does not list the public store's 5 diamonds"
jq -e '[.slots[] | select(.slot >= 300 and .item == "minecraft:iron_ingot")] | length == 0' <<<"$state" >/dev/null \
    || fail "the detached pouch still shows the owned store's iron"
ctl close
ctl wait 4
ctl command "clear @s" >/dev/null

echo "== owned round-trip: a broken owned chest drops an owned item, and placing it restores the owned store =="
ctl command "execute in minecraft:the_end run setblock 26 64 0 enderstorage:ender_chest"
ctl wait 10
# A fresh colour triple (lime/lime/lime by three dye clicks), so this
# player's owned store for it starts empty instead of adopting the
# white owned store the earlier legs stocked with iron.
ctl give minecraft:lime_dye 3
ctl wait 4
ctl select minecraft:lime_dye
ctl wait 4
ctl command "execute in minecraft:the_end run tp @s 25.5 64 2.5"
ctl wait 6
ctl interact 26 64 0
ctl wait 6
ctl interact 26 64 0
ctl wait 6
ctl interact 26 64 0
ctl wait 8
ctl command "gamemode survival" >/dev/null
ctl command "clear @s" >/dev/null
ctl give minecraft:diamond 4
ctl wait 4
ctl select minecraft:diamond
ctl wait 4
diamonds=$(ctl inventory | jq '[ (.hotbar // [])[], (.main // [])[] | select(. != null and .item == "minecraft:diamond") | .count ] | add // 0')
ctl command "execute in minecraft:the_end run tp @s 25.5 64 2.5"
ctl wait 6
ctl interact 26 64 0
ctl wait 8
after=$(ctl inventory | jq '[ (.hotbar // [])[], (.main // [])[] | select(. != null and .item == "minecraft:diamond") | .count ] | add // 0')
echo "  diamonds around the round-trip assign click: $diamonds -> $after"
[ "$after" = $((diamonds - 1)) ] || fail "the round-trip assign click did not consume one diamond ($diamonds -> $after)"
line=$(info 26 64 0)
echo "  info(26,64,0) after assign: $line"
case "$line" in *"(owner $owner)"*) ;; *) fail "the round-trip chest is not owned by the harness player: $line" ;; esac
ctl command "gamemode creative" >/dev/null
ctl container 26 64 0 minecraft:iron_ingot 7
ctl wait 8
has 26 64 0 minecraft:iron_ingot 7
ctl command "gamemode survival" >/dev/null
ctl give minecraft:diamond_pickaxe 1
ctl wait 4
ctl select minecraft:diamond_pickaxe
ctl wait 4
ctl command "execute in minecraft:the_end run tp @s 25.5 64 2.5"
ctl wait 6
# The break reply attributes new item entities by numeric item id, and
# items_before holds every tracked entity id: a chest item left on the ground
# by an earlier break hides this break's own chest drop, and old untracked
# stacks are attributed to it (anarchy-break precedent, run 49722705689).
ctl command "execute in minecraft:the_end run kill @e[type=item]" >/dev/null
ctl wait 4
break_out=$(ctl break 26 64 0)
echo "  round-trip break reply: $break_out"
jq -e '.drops["enderstorage:ender_chest"] == 1' <<<"$break_out" >/dev/null \
    || fail "the round-trip break reply does not name one chest: $break_out"
ctl wait 12
ctl collect 4 >/dev/null || true
ctl wait 6
drops=$(ctl entities 6 minecraft:item)
inv_now=$(ctl inventory)
owned_ground=$(jq --arg owner "$owner" '[.entities[] | select(.item.item == "enderstorage:ender_chest" and ((.item.components // "") | contains("@" + $owner)))] | length' <<<"$drops")
owned_inv=$(jq --arg owner "$owner" '[ (.hotbar // [])[], (.main // [])[] | select(. != null and .item == "enderstorage:ender_chest" and ((.components // "") | contains("@" + $owner))) ] | length' <<<"$inv_now")
plain_ground=$(jq '[.entities[] | select(.item.item == "enderstorage:ender_chest" and ((.item.components // "") | contains("@") | not))] | length' <<<"$drops")
plain_inv=$(jq '[ (.hotbar // [])[], (.main // [])[] | select(. != null and .item == "enderstorage:ender_chest" and ((.components // "") | contains("@") | not)) ] | length' <<<"$inv_now")
echo "  round-trip drop: owned ground=$owned_ground inv=$owned_inv, plain ground=$plain_ground inv=$plain_inv"
[ $((owned_ground + owned_inv)) -ge 1 ] || fail "the broken owned chest dropped no owned item: $drops / $(jq -c '{hotbar,main}' <<<"$inv_now")"
[ $((plain_ground + plain_inv)) = 0 ] || fail "the broken owned chest also dropped a plain (ownerless) chest item"
ctl command "gamemode creative" >/dev/null
ctl select enderstorage:ender_chest
ctl wait 4
ctl command "execute in minecraft:the_end run tp @s 25.5 64 6.5"
ctl wait 6
# A mob can spawn on the arena floor and stand in the placement cell: run
# 49885939513 failed here with `the block did not change (blocked by an
# entity, or the item cannot be placed)` while the cell was air. Sweep
# non-player entities first (the dropped chest is in the inventory above).
ctl command "execute in minecraft:the_end run kill @e[type=!player]" >/dev/null
ctl wait 4
ctl place 26 64 4
ctl wait 10
line=$(info 26 64 4)
echo "  info(26,64,4) after placing the dropped owned item: $line"
case "$line" in *"(owner $owner)"*) ;; *) fail "the placed round-trip chest does not name its owner: $line" ;; esac
has 26 64 4 minecraft:iron_ingot 7
has 0 64 0 minecraft:iron_ingot 0
ctl command "execute in minecraft:the_end run setblock 26 64 4 minecraft:air" >/dev/null
ctl command "clear @s" >/dev/null
ctl wait 4

echo "== anarchy: the registered config defaults public; a pouch bind keeps another owner's frequency =="
# The game writes config/enderstorage.cfg (this mod's registered Common
# config) with upstream's default anarchyMode=false when the world starts.
CFG=$(find "$SCRATCH" -name 'enderstorage.cfg' -type f | head -n 1)
[ -n "$CFG" ] || fail "the game wrote no enderstorage.cfg under $SCRATCH: $(find "$SCRATCH" -name '*.cfg' -o -name '*.toml' 2>/dev/null | head -5)"
echo "  config file: $CFG"
grep -q '^anarchyMode=false' "$CFG" || fail "the registered config does not default to anarchyMode=false: $(cat "$CFG")"
# A chest owned by ANOTHER uuid (the harness player cannot own it): stock
# its block entity compound with the owned frequency text the codec reads.
OTHER=00000000000000000000000000000001
ctl command "execute in minecraft:the_end run setblock 28 64 0 enderstorage:ender_chest"
ctl wait 10
ctl command "execute in minecraft:the_end run data merge block 28 64 0 {frequency:\"white,white,white@$OTHER\"}"
ctl wait 10
expect_info 28 64 0 "owner $OTHER"
# Pick-block (creative middle-click on the aimed-at block): stand beside the
# chest, aim at it, middle-click, and read the picked item's component.
pick_block() { # pick_block X Y Z: prints the picked chest item's components
    ctl command "execute in minecraft:the_end run tp @s $(($1 - 1)).5 64 $(($3 + 2)).5" >/dev/null
    ctl wait 6 >/dev/null
    ctl look-at-block "$1" "$2" "$3" >/dev/null
    ctl wait 4 >/dev/null
    ctl mouse middle click >/dev/null
    ctl wait 8 >/dev/null
    ctl inventory | jq -r '[.hotbar[] | select(.item == "enderstorage:ender_chest")] | first | .components // ""'
}
# Sneak-bind a pouch with anarchy still off: it carries the owner as-is.
ctl command "gamemode creative" >/dev/null
ctl command "clear @s" >/dev/null
ctl wait 4
ctl give enderstorage:ender_pouch 1
ctl wait 4
ctl select enderstorage:ender_pouch
ctl wait 4
ctl command "execute in minecraft:the_end run tp @s 27.5 64 2.5"
ctl wait 6
ctl key shift down
ctl wait 10
ctl interact 28 64 0
ctl wait 8
ctl key shift up
ctl wait 4
pouch_comp=$(ctl inventory | jq -r '[.hotbar[] | select(.item == "enderstorage:ender_pouch")] | first | .components // ""')
echo "  pouch components before the flip: $pouch_comp"
case "$pouch_comp" in *"white,white,white@$OTHER"*) ;; *) fail "with anarchy off the pouch bind did not keep the other owner: $pouch_comp" ;; esac
ctl screen | jq -e '.screen != "container"' >/dev/null || { ctl close; }

echo "== pick-block: with anarchy off the picked chest carries the other owner's frequency =="
picked_comp=$(pick_block 28 64 0)
echo "  picked chest components before the flip: $picked_comp"
case "$picked_comp" in *"white,white,white@$OTHER"*) ;; *) fail "with anarchy off the pick-block did not keep the other owner: $picked_comp" ;; esac
ctl command "clear @s enderstorage:ender_chest" >/dev/null
ctl wait 4

echo "== ctrl pick-block: with anarchy off the picked component carries the other owner =="
# Ctrl+middle-click (include_data): upstream's stack is the same createItem
# component as a plain pick (plus BE data this pin does not surface, below).
ctl command "execute in minecraft:the_end run tp @s 27.5 64 2.5" >/dev/null
ctl wait 6
ctl look-at-block 28 64 0 >/dev/null
ctl wait 4
ctl key ctrl down
ctl mouse middle click >/dev/null
ctl wait 8
picked_comp=$(ctl inventory | jq -r '[.hotbar[] | select(.item == "enderstorage:ender_chest")] | first | .components // ""')
ctl key ctrl up
ctl wait 4
echo "  ctrl-picked chest components before the flip: $picked_comp"
case "$picked_comp" in *"enderstorage:frequency\":\"white,white,white@$OTHER"*) ;; *) fail "with anarchy off the ctrl pick-block component did not keep the other owner: $picked_comp" ;; esac
# No minecraft:block_entity_data surfaces on the picked stack at this pin
# (the engine's pick patch for a mod block entity is empty and ctl inventory
# does not render the component); the component below is the observable.
ctl command "clear @s enderstorage:ender_chest" >/dev/null
ctl wait 4

echo "== anarchy: flipped on disk, the pouch bind strips the other owner and the chest keeps it =="
sed -i 's/^anarchyMode=false/anarchyMode=true/' "$CFG"
grep -q '^anarchyMode=true' "$CFG" || fail "could not flip anarchyMode in $CFG: $(cat "$CFG")"
ctl wait 100
ctl command "clear @s enderstorage:ender_pouch" >/dev/null
ctl wait 4
ctl give enderstorage:ender_pouch 1
ctl wait 4
ctl select enderstorage:ender_pouch
ctl wait 4
ctl command "execute in minecraft:the_end run tp @s 27.5 64 2.5"
ctl wait 6
ctl key shift down
ctl wait 10
ctl interact 28 64 0
ctl wait 8
ctl key shift up
ctl wait 4
pouch_comp=$(ctl inventory | jq -r '[.hotbar[] | select(.item == "enderstorage:ender_pouch")] | first | .components // ""')
echo "  pouch components after the flip: $pouch_comp"
case "$pouch_comp" in *"white,white,white"*) ;; *) fail "the anarchy bind is not colours-only: $pouch_comp" ;; esac
case "$pouch_comp" in *"@"*) fail "the anarchy bind still carries an owner: $pouch_comp" ;; *) ;; esac
ctl screen | jq -e '.screen != "container"' >/dev/null || { ctl close; }
# The bind strips only the pouch's copy: the chest is still the other's.
expect_info 28 64 0 "owner $OTHER"

echo "== pick-block: with anarchy on the picked chest is colours-only (and no personal item drops) =="
picked_comp=$(pick_block 28 64 0)
echo "  picked chest components after the flip: $picked_comp"
case "$picked_comp" in *"white,white,white"*) ;; *) fail "the anarchy pick-block is not colours-only: $picked_comp" ;; esac
case "$picked_comp" in *"@"*) fail "the anarchy pick-block still carries an owner: $picked_comp" ;; *) ;; esac
ctl command "clear @s enderstorage:ender_chest" >/dev/null
ctl wait 4

echo "== ctrl pick-block: under anarchy the component is colours-only and placement follows the component =="
ctl command "execute in minecraft:the_end run tp @s 27.5 64 2.5" >/dev/null
ctl wait 6
ctl look-at-block 28 64 0 >/dev/null
ctl wait 4
ctl key ctrl down
ctl mouse middle click >/dev/null
ctl wait 8
picked_comp=$(ctl inventory | jq -r '[.hotbar[] | select(.item == "enderstorage:ender_chest")] | first | .components // ""')
ctl key ctrl up
ctl wait 4
echo "  ctrl-picked chest components after the flip: $picked_comp"
case "$picked_comp" in *"enderstorage:frequency\":\"white,white,white\""* ) ;; *) fail "the anarchy ctrl pick-block component is not colours-only: $picked_comp" ;; esac
# (Its BE data would carry the full frequency upstream, but no
# block_entity_data surfaces for a mod block at this pin — see the notes.)
# Placing that ctrl-picked item: upstream's updateCustomBlockEntityTag
# merges the BE data, then setFreq(component) overwrites — the placed
# chest is colours-only even though its BE data named the other owner.
ctl command "execute in minecraft:the_end run tp @s 29.5 64 6.5" >/dev/null
ctl wait 6
ctl place 30 64 4
ctl wait 10
placed_line=$(info 30 64 4)
echo "  info(30,64,4) after placing the ctrl-picked chest: $placed_line"
case "$placed_line" in *"white / white / white"*) ;; *) fail "the placed ctrl-picked chest is not white/white/white: $placed_line" ;; esac
case "$placed_line" in *"(owner"*) fail "the placed ctrl-picked chest took the BE-data owner over its component: $placed_line" ;; *) ;; esac
ctl command "execute in minecraft:the_end run setblock 30 64 4 minecraft:air" >/dev/null
ctl command "clear @s enderstorage:ender_chest" >/dev/null
ctl wait 4

echo "== anarchy: breaking the owned chest drops it colours-only plus the diamond =="
ctl command "gamemode survival" >/dev/null
ctl command "clear @s" >/dev/null
ctl wait 4
ctl give minecraft:diamond_pickaxe 1
ctl wait 4
ctl select minecraft:diamond_pickaxe
ctl wait 4
ctl command "execute in minecraft:the_end run tp @s 27.5 64 2.5"
ctl wait 6
break_out=$(ctl break 28 64 0)
echo "  break reply: $break_out"
jq -e '.drops["enderstorage:ender_chest"] == 1 and .drops["minecraft:diamond"] == 1' <<<"$break_out" >/dev/null \
    || fail "the anarchy break reply does not name one chest and one diamond: $break_out"
ctl wait 12
drops=$(ctl entities 6 minecraft:item)
inv_now=$(ctl inventory)
ground_plain=$(jq '[.entities[] | select(.item.item == "enderstorage:ender_chest" and ((.item.components // "") | contains("@") | not))] | length' <<<"$drops")
ground_owned=$(jq '[.entities[] | select(.item.item == "enderstorage:ender_chest" and ((.item.components // "") | contains("@")))] | length' <<<"$drops")
inv_chests_plain=$(jq '([(.hotbar // [])[], (.main // [])[]] | map(select(. != null and .item == "enderstorage:ender_chest" and ((.components // "") | contains("@") | not))) | length)' <<<"$inv_now")
inv_chests_owned=$(jq '([(.hotbar // [])[], (.main // [])[]] | map(select(. != null and .item == "enderstorage:ender_chest" and ((.components // "") | contains("@")))) | length)' <<<"$inv_now")
ground_diamonds=$(jq '[.entities[] | select(.item.item == "minecraft:diamond") | .item.count] | add // 0' <<<"$drops")
inv_diamonds=$(jq '[ (.hotbar // [])[], (.main // [])[] | select(. != null and .item == "minecraft:diamond") | .count ] | add // 0' <<<"$inv_now")
echo "  anarchy break drops: chest plain ground=$ground_plain inv=$inv_chests_plain, chest owned ground=$ground_owned inv=$inv_chests_owned, diamonds ground=$ground_diamonds inv=$inv_diamonds"
[ $((ground_owned + inv_chests_owned)) = 0 ] || fail "the anarchy break dropped an owned chest item: ground=$ground_owned inv=$inv_chests_owned ($drops)"
[ $((ground_plain + inv_chests_plain)) -ge 1 ] || fail "the anarchy break dropped no colours-only chest item: $drops / $(jq -c '{hotbar,main}' <<<"$inv_now")"
[ $((ground_diamonds + inv_diamonds)) -ge 1 ] || fail "the anarchy break dropped no personal-item diamond beside the chest"
ctl command "gamemode creative" >/dev/null
ctl command "clear @s" >/dev/null
ctl wait 4

echo "== personalItem: flipped to emerald on disk, a diamond click assigns and consumes nothing =="
# The registered config wrote upstream's default personalItem=minecraft:diamond
# (the owned legs above ran on it); the game reloads the file on change, as
# the anarchy flip above proved for the same file.
grep -q '^personalItem=minecraft:diamond' "$CFG" || fail "the registered config does not default to personalItem=minecraft:diamond: $(cat "$CFG")"
sed -i 's/^personalItem=minecraft:diamond/personalItem=minecraft:emerald/' "$CFG"
grep -q '^personalItem=minecraft:emerald' "$CFG" || fail "could not flip personalItem in $CFG: $(cat "$CFG")"
ctl wait 100
ctl command "gamemode survival" >/dev/null
ctl command "clear @s" >/dev/null
ctl wait 4
ctl give minecraft:diamond 4
ctl wait 4
ctl select minecraft:diamond
ctl wait 4
ctl command "execute in minecraft:the_end run setblock 32 64 0 enderstorage:ender_chest"
ctl wait 10
ctl command "execute in minecraft:the_end run tp @s 31.5 64 2.5"
ctl wait 6
diamonds=$(ctl inventory | jq '[ (.hotbar // [])[], (.main // [])[] | select(. != null and .item == "minecraft:diamond") | .count ] | add // 0')
ctl interact 32 64 0
ctl wait 8
after=$(ctl inventory | jq '[ (.hotbar // [])[], (.main // [])[] | select(. != null and .item == "minecraft:diamond") | .count ] | add // 0')
echo "  diamonds around the non-personal click: $diamonds -> $after"
[ "$after" = "$diamonds" ] || fail "a diamond click consumed a diamond while personalItem=minecraft:emerald ($diamonds -> $after)"
ctl close >/dev/null 2>&1 || true
ctl wait 4
line=$(info 32 64 0)
echo "  info(32,64,0) after the diamond click: $line"
case "$line" in *"(owner"*) fail "a diamond click assigned an owner while personalItem=minecraft:emerald: $line" ;; *) ;; esac
case "$line" in *"white / white / white"*) ;; *) fail "the chest after the diamond click is not colours-only: $line" ;; esac

echo "== personalItem: an emerald click assigns and consumes exactly one emerald =="
ctl command "clear @s" >/dev/null
ctl wait 4
ctl give minecraft:emerald 3
ctl wait 4
ctl select minecraft:emerald
ctl wait 4
ctl command "execute in minecraft:the_end run tp @s 31.5 64 2.5"
ctl wait 6
emeralds=$(ctl inventory | jq '[ (.hotbar // [])[], (.main // [])[] | select(. != null and .item == "minecraft:emerald") | .count ] | add // 0')
ctl interact 32 64 0
ctl wait 8
after=$(ctl inventory | jq '[ (.hotbar // [])[], (.main // [])[] | select(. != null and .item == "minecraft:emerald") | .count ] | add // 0')
echo "  emeralds around the personal click: $emeralds -> $after"
[ "$after" = $((emeralds - 1)) ] || fail "the emerald click did not consume exactly one emerald ($emeralds -> $after)"
ctl close >/dev/null 2>&1 || true
ctl wait 4
line=$(info 32 64 0)
echo "  info(32,64,0) after the emerald click: $line"
owner2=$(sed -n 's/.*(owner \([0-9a-f]*\)).*/\1/p' <<<"$line")
[ "${#owner2}" = 32 ] || fail "the emerald click assigned no 32-hex owner: $line"
case "$line" in *"white / white / white (owner $owner2)"*) ;; *) fail "the emerald-assigned chest does not name its owner: $line" ;; esac
ctl command "gamemode creative" >/dev/null
ctl command "clear @s" >/dev/null
ctl wait 4

echo "== personalItem: a sneaking emerald click detaches and returns exactly one emerald =="
ctl command "gamemode survival" >/dev/null
ctl command "clear @s" >/dev/null
ctl wait 4
ctl give minecraft:emerald 3
ctl wait 4
ctl select minecraft:emerald
ctl wait 4
ctl command "execute in minecraft:the_end run tp @s 31.5 64 2.5"
ctl wait 6
emeralds=$(ctl inventory | jq '[ (.hotbar // [])[], (.main // [])[] | select(. != null and .item == "minecraft:emerald") | .count ] | add // 0')
ctl key shift down
ctl wait 10
ctl interact 32 64 0
ctl wait 8
ctl key shift up
ctl wait 4
ctl close >/dev/null 2>&1 || true
ctl wait 4
after=$(ctl inventory | jq '[ (.hotbar // [])[], (.main // [])[] | select(. != null and .item == "minecraft:emerald") | .count ] | add // 0')
echo "  emeralds around the detach click: $emeralds -> $after"
[ "$after" = $((emeralds + 1)) ] || fail "the emerald detach did not return exactly one emerald ($emeralds -> $after)"
line=$(info 32 64 0)
echo "  info(32,64,0) after the emerald detach: $line"
case "$line" in *"(owner"*) fail "the emerald-detached chest still names an owner: $line" ;; *) ;; esac
case "$line" in *"white / white / white"*) ;; *) fail "the emerald-detached chest is not colours-only: $line" ;; esac
has 32 64 0 minecraft:diamond 5
ctl command "gamemode creative" >/dev/null
ctl command "clear @s" >/dev/null
ctl wait 4

echo "== anarchy break: with personalItem=emerald the drop is colours-only plus exactly one emerald (no diamond) =="
# Both config keys are already flipped on disk (anarchyMode=true from the
# anarchy legs, personalItem=emerald from the legs above). Re-assign the
# chest at 32,64,0 with an emerald, then break it in survival.
ctl command "gamemode survival" >/dev/null
ctl command "clear @s" >/dev/null
ctl wait 4
ctl give minecraft:emerald 3
ctl wait 4
ctl select minecraft:emerald
ctl wait 4
ctl command "execute in minecraft:the_end run tp @s 31.5 64 2.5"
ctl wait 6
ctl interact 32 64 0
ctl wait 8
ctl close >/dev/null 2>&1 || true
ctl wait 4
line=$(info 32 64 0)
echo "  info(32,64,0) after the re-assign: $line"
case "$line" in *"(owner"*) ;; *) fail "the re-assigned chest names no owner: $line" ;; esac
ctl command "clear @s minecraft:emerald" >/dev/null
ctl give minecraft:diamond_pickaxe 1
ctl wait 4
ctl select minecraft:diamond_pickaxe
ctl wait 4
ctl command "execute in minecraft:the_end run tp @s 31.5 64 2.5"
ctl wait 6
ctl command "execute in minecraft:the_end run kill @e[type=minecraft:item]" >/dev/null
ctl wait 4
break_out=$(ctl break 32 64 0)
echo "  anarchy-configured break reply: $break_out"
jq -e '.drops["enderstorage:ender_chest"] == 1 and .drops["minecraft:emerald"] == 1 and (.drops["minecraft:diamond"] // 0) == 0' <<<"$break_out" >/dev/null \
    || fail "the anarchy-configured break reply does not name one chest, one emerald and no diamond: $break_out"
ctl wait 12
drops=$(ctl entities 6 minecraft:item)
inv_now=$(ctl inventory)
ground_plain=$(jq '[.entities[] | select(.item.item == "enderstorage:ender_chest" and ((.item.components // "") | contains("@") | not))] | length' <<<"$drops")
ground_owned=$(jq '[.entities[] | select(.item.item == "enderstorage:ender_chest" and ((.item.components // "") | contains("@")))] | length' <<<"$drops")
inv_plain=$(jq '[ (.hotbar // [])[], (.main // [])[] | select(. != null and .item == "enderstorage:ender_chest" and ((.components // "") | contains("@") | not)) ] | length' <<<"$inv_now")
inv_owned=$(jq '[ (.hotbar // [])[], (.main // [])[] | select(. != null and .item == "enderstorage:ender_chest" and ((.components // "") | contains("@"))) ] | length' <<<"$inv_now")
ground_emeralds=$(jq '[.entities[] | select(.item.item == "minecraft:emerald") | .item.count] | add // 0' <<<"$drops")
inv_emeralds=$(jq '[ (.hotbar // [])[], (.main // [])[] | select(. != null and .item == "minecraft:emerald") | .count ] | add // 0' <<<"$inv_now")
ground_diamonds=$(jq '[.entities[] | select(.item.item == "minecraft:diamond") | .item.count] | add // 0' <<<"$drops")
inv_diamonds=$(jq '[ (.hotbar // [])[], (.main // [])[] | select(. != null and .item == "minecraft:diamond") | .count ] | add // 0' <<<"$inv_now")
echo "  anarchy-configured drops: chest plain ground=$ground_plain inv=$inv_plain, chest owned ground=$ground_owned inv=$inv_owned, emeralds ground=$ground_emeralds inv=$inv_emeralds, diamonds ground=$ground_diamonds inv=$inv_diamonds"
[ $((ground_owned + inv_owned)) = 0 ] || fail "the anarchy-configured break dropped an owned chest item: $drops"
[ $((ground_plain + inv_plain)) -ge 1 ] || fail "the anarchy-configured break dropped no colours-only chest item: $drops / $(jq -c '{hotbar,main}' <<<"$inv_now")"
[ $((ground_emeralds + inv_emeralds)) = 1 ] || fail "the anarchy-configured break did not drop exactly one emerald in total: $drops / $(jq -c '{hotbar,main}' <<<"$inv_now")"
[ $((ground_diamonds + inv_diamonds)) = 0 ] || fail "the anarchy-configured break dropped a diamond instead of the configured emerald: $drops"
ctl command "gamemode creative" >/dev/null
ctl command "clear @s" >/dev/null
ctl wait 4

echo "== item_storage_size: the registered default parses a 27-slot control =="
grep -q '^item_storage_size=1' "$CFG" || fail "the registered config does not default to item_storage_size=1: $(cat "$CFG")"
expect_slots 0 64 0 27

echo "== item_storage_size=2 on disk + relaunch: a fresh chest parses 54 slots and round-trips =="
# Upstream reads the key once at load and the pin declares the container at
# registration, so the flip applies at the next launch (the blocked live
# part is recorded in notes.md gap 9); the game re-reads the file at startup.
sed -i 's/^item_storage_size=1/item_storage_size=2/' "$CFG"
grep -q '^item_storage_size=2' "$CFG" || fail "could not flip item_storage_size to 2 in $CFG: $(cat "$CFG")"
ctl quit >/dev/null 2>&1 || true
sleep 3
launch
ctl command "execute in minecraft:the_end run setblock 34 64 0 enderstorage:ender_chest"
ctl wait 10
say "enderstorage freq 34 64 0 lime lime lime"
ctl wait 10
expect_slots 34 64 0 54
ctl container 34 64 0 minecraft:copper_ingot 4
ctl wait 8
has 34 64 0 minecraft:copper_ingot 4
expect_slots 34 64 0 54
ctl command "execute in minecraft:the_end run tp @s 33.5 64 2.5"
ctl wait 6
open_menu 34 64 0 || fail "the 54-slot chest did not open a container"
state=$(ctl screen)
jq -e '[.slots[] | select(.slot >= 300)] | length == 54' <<<"$state" >/dev/null \
    || fail "the menu does not have 54 container slots: $(jq -c '[.slots[] | select(.slot >= 300)] | length' <<<"$state")"
echo "  54-slot menu: $(jq -c '[.slots[] | select(.slot >= 300 and .item != null)]' <<<"$state")"
ctl close
ctl wait 4

echo "== item_storage_size=0 on disk + relaunch: a fresh chest parses 9 slots and round-trips =="
sed -i 's/^item_storage_size=2/item_storage_size=0/' "$CFG"
grep -q '^item_storage_size=0' "$CFG" || fail "could not flip item_storage_size to 0 in $CFG: $(cat "$CFG")"
ctl quit >/dev/null 2>&1 || true
sleep 3
launch
ctl command "execute in minecraft:the_end run setblock 33 64 0 enderstorage:ender_chest"
ctl wait 10
say "enderstorage freq 33 64 0 black black black"
ctl wait 10
expect_slots 33 64 0 9
ctl container 33 64 0 minecraft:lapis_lazuli 2
ctl wait 8
has 33 64 0 minecraft:lapis_lazuli 2
expect_slots 33 64 0 9
ctl command "execute in minecraft:the_end run tp @s 33.5 64 2.5"
ctl wait 6
open_menu 33 64 0 || fail "the 9-slot chest did not open a container"
state=$(ctl screen)
jq -e '[.slots[] | select(.slot >= 300)] | length == 9' <<<"$state" >/dev/null \
    || fail "the menu does not have 9 container slots: $(jq -c '[.slots[] | select(.slot >= 300)] | length' <<<"$state")"
echo "  9-slot menu: $(jq -c '[.slots[] | select(.slot >= 300 and .item != null)]' <<<"$state")"
ctl close
ctl wait 4
# Restore the default for the relaunch leg below (it relaunches by itself).
sed -i 's/^item_storage_size=0/item_storage_size=1/' "$CFG"
grep -q '^item_storage_size=1' "$CFG" || fail "could not restore item_storage_size=1 in $CFG: $(cat "$CFG")"
ctl command "gamemode creative" >/dev/null

echo "== the store file exists and survives a relaunch =="
STORE="$SCRATCH/saves/$WORLD/enderstorage/frequencies.dat"
[ -s "$STORE" ] || fail "missing store file $STORE"
grep -q 'f blue,blue,blue' "$STORE" || fail "the store file has no blue frequency: $(head -20 "$STORE")"
echo "  frequencies.dat: $(grep 'f blue,blue,blue' "$STORE")"
[ -s "$TANKS" ] || fail "missing tank file $TANKS"
echo "  tanks.dat: $(head -5 "$TANKS" | tr '\n' ' ')"
ctl save >/dev/null
ctl quit >/dev/null 2>&1 || true
sleep 3
launch
has 12 64 0 minecraft:emerald 3
has 0 64 0 minecraft:diamond 5
expect_info 18 64 0 "minecraft:water 4000 mB"
expect_info 20 64 0 "minecraft:water 3000 mB"

echo "== personalItem: an unresolvable id resets to the diamond in game =="
# The config still carries personalItem=minecraft:emerald from the legs above.
# Flip it to an id the item registry cannot resolve: the port must fall back
# to the diamond (upstream resets an unresolvable id to the diamond;
# runtime::personal_item + support::personal_item_id). The game reloads the
# file on change, as the anarchy and personalItem flips above proved on this
# same file.
grep -q '^personalItem=minecraft:emerald' "$CFG" || fail "expected personalItem=minecraft:emerald before the invalid flip: $(cat "$CFG")"
sed -i 's/^personalItem=minecraft:emerald/personalItem=minecraft:definitely_not_an_item/' "$CFG"
grep -q '^personalItem=minecraft:definitely_not_an_item' "$CFG" || fail "could not flip personalItem to an invalid id in $CFG: $(cat "$CFG")"
ctl wait 100
ctl command "gamemode survival" >/dev/null
ctl command "clear @s" >/dev/null
ctl wait 4
ctl command "execute in minecraft:the_end run setblock 30 64 4 enderstorage:ender_chest"
ctl wait 10
say "enderstorage freq 30 64 4 orange orange orange"
ctl wait 10
ctl give minecraft:emerald 3
ctl wait 4
ctl select minecraft:emerald
ctl command "execute in minecraft:the_end run tp @s 29.5 64 6.5"
ctl wait 6
emeralds=$(ctl inventory | jq '[ (.hotbar // [])[], (.main // [])[] | select(. != null and .item == "minecraft:emerald") | .count ] | add // 0')
ctl interact 30 64 4
ctl wait 8
ctl close >/dev/null 2>&1 || true
ctl wait 4
after=$(ctl inventory | jq '[ (.hotbar // [])[], (.main // [])[] | select(. != null and .item == "minecraft:emerald") | .count ] | add // 0')
echo "  emeralds around the click with an invalid personalItem: $emeralds -> $after"
[ "$after" = "$emeralds" ] || fail "an emerald click consumed an emerald while personalItem is invalid ($emeralds -> $after)"
line=$(info 30 64 4)
echo "  info(30,64,4) after the emerald click: $line"
case "$line" in *"(owner"*) fail "an emerald click assigned an owner while personalItem is invalid: $line" ;; *) ;; esac
ctl give minecraft:diamond 4
ctl wait 4
ctl select minecraft:diamond
diamonds=$(ctl inventory | jq '[ (.hotbar // [])[], (.main // [])[] | select(. != null and .item == "minecraft:diamond") | .count ] | add // 0')
ctl command "execute in minecraft:the_end run tp @s 29.5 64 6.5"
ctl wait 6
ctl interact 30 64 4
ctl wait 8
after=$(ctl inventory | jq '[ (.hotbar // [])[], (.main // [])[] | select(. != null and .item == "minecraft:diamond") | .count ] | add // 0')
echo "  diamonds around the click with an invalid personalItem (reset to the diamond): $diamonds -> $after"
[ "$after" = $((diamonds - 1)) ] || fail "the invalid personalItem did not reset to the diamond: the diamond click consumed nothing ($diamonds -> $after)"
ctl screenshot "$SHOT_DIR/invalid-personalitem-assign.png" || fail "the invalid-personalItem screenshot failed"
echo "  screenshot: $SHOT_DIR/invalid-personalitem-assign.png (read-open by the agent, never committed)"
line=$(info 30 64 4)
echo "  info(30,64,4) after the diamond click: $line"
owner_invalid=$(sed -n 's/.*(owner \([0-9a-f]*\)).*/\1/p' <<<"$line")
[ "${#owner_invalid}" = 32 ] || fail "the diamond click assigned no 32-hex owner while personalItem is invalid: $line"
case "$line" in *"(owner $owner_invalid)"*) ;; *) fail "the invalid-personalItem chest's info does not name its owner: $line" ;; esac
ctl command "gamemode creative" >/dev/null
ctl command "clear @s" >/dev/null
ctl wait 4

echo "== the chest renderer draws the chest and its frequency bands (gap 5) =="
# The custom chest renderer (ChestEntity's block_entity_submit) draws the whole
# chest - its block model is empty, as a chest's always is - with the
# frequency's three wool bands and its lid turned by the open state. The blue
# chest's blue family pixels are absent from a white/default chest and from a
# vanilla ender chest (the ender texture has none under the same rule); setting
# open=true moves only the lid, with two closed frames as the stability control.
ctl command "gamemode creative" >/dev/null
ctl command "clear @s" >/dev/null
ctl wait 4
# F1 hides the HUD (chat, crosshair, hotbar) for the frames: chat text reaches
# into the central crop and its fade otherwise changes the frame between shots.
ctl key f1 tap
ctl wait 4
ctl command "execute in minecraft:the_end run setblock 16 64 10 enderstorage:ender_chest"
ctl wait 6
say "enderstorage freq 16 64 10 blue blue blue"
ctl command "execute in minecraft:the_end run setblock 20 64 10 enderstorage:ender_chest"
ctl command "execute in minecraft:the_end run setblock 24 64 10 minecraft:ender_chest"
ctl wait 10
# Settle before the frames: chunks streamed in after the tp fade in, and a
# frame taken mid-fade skips the block entity submit entirely.
ctl wait 200
shot_at() { # shot_at X Z NAME: stand 4 south, aim at the south face, take one frame
    ctl command "execute in minecraft:the_end run tp @s $(($1)).5 64 $(($2 + 4)).5" >/dev/null
    ctl wait 8
    ctl look-at-block "$1" 64 "$2" south >/dev/null || fail "could not aim at $1,64,$2"
    ctl wait 6
    echo "  state($1,64,$2): $(ctl block "$1" 64 "$2" | jq -r '.state')"
    echo "  camera: $(ctl state | jq -c '{pos:.player.position,yaw,pitch,target}')"
    ctl screenshot "$SHOT_DIR/$3.png" || fail "the $3 screenshot failed"
    echo "  screenshot: $SHOT_DIR/$3.png (read-open by the agent, never committed)"
}
shot_at 16 10 render-blue
shot_at 20 10 render-white
shot_at 24 10 render-vanilla
ctl command "execute in minecraft:the_end run setblock 16 64 10 enderstorage:ender_chest[facing=north,open=true]"
shot_at 16 10 render-blue-open
ctl command "execute in minecraft:the_end run setblock 16 64 10 enderstorage:ender_chest[facing=north,open=false]"
shot_at 16 10 render-blue-closed2
bands() { python3 "$PORT/tools/shot_bands.py" "$SHOT_DIR/$1.png" "$2"; }
blue_chest_blue=$(bands render-blue blue)
blue_chest_white=$(bands render-blue white)
white_chest_blue=$(bands render-white blue)
vanilla_blue=$(bands render-vanilla blue)
blue_chest_teal=$(bands render-blue teal)
vanilla_teal=$(bands render-vanilla teal)
open_teal=$(bands render-blue-open teal)
closed_teal=$(bands render-blue-closed2 teal)
echo "  band pixels: blue chest blue=$blue_chest_blue white=$blue_chest_white | white chest blue=$white_chest_blue | vanilla chest blue=$vanilla_blue"
echo "  chest model teal: blue chest=$blue_chest_teal vanilla=$vanilla_teal | lid open=$open_teal closed=$closed_teal"
[ "$blue_chest_blue" -ge 200 ] || fail "the blue chest's frame carries no blue band pixels ($blue_chest_blue)"
# The negative controls may catch a few background pixels (the End sky shaded
# blue measured 32 at one camera angle, run 50108948226): the differential is a
# fraction of the blue chest's own count, which a real band would blow past.
[ "$white_chest_blue" -le $((blue_chest_blue / 20)) ] || fail "the white chest carries blue band pixels ($white_chest_blue): the bands do not follow the frequency"
[ "$vanilla_blue" -le $((blue_chest_blue / 20)) ] || fail "the vanilla ender chest carries blue band pixels ($vanilla_blue)"
[ "$blue_chest_teal" -ge $((vanilla_teal + 2000)) ] || fail "the chest model did not draw (teal $blue_chest_teal vs vanilla $vanilla_teal)"
[ "$open_teal" -ge $((closed_teal + 3000)) ] || fail "the open lid changed nothing measurable (teal open=$open_teal closed=$closed_teal)"
# A re-colour must reach the client copy: the queued frequency applies on the
# next tick and re-sends the block entity, so the bands turn red.
say "enderstorage freq 16 64 10 red red red"
ctl wait 20
shot_at 16 10 render-recoloured
red_bands=$(bands render-recoloured red)
echo "  re-coloured chest red band pixels: $red_bands"
[ "$red_bands" -ge 200 ] || fail "a re-colour did not reach the client copy: no red band pixels ($red_bands)"

echo "== the tank renderer draws its frequency bands and fluid level (gap 5, tank half) =="
# The tank's block model is the cauldron template (it draws itself), so the
# custom renderer adds to it: three wool rings around the body in the
# frequency's colours, and the fluid level inside the bowl read from the
# declared `fluids` compound the update tag sends to the client. The tanks
# stand at the arena's north edge so the frames' background is the floor and
# the void - no other mod block's wool can leak into the blue count. The blue
# tank's blue family pixels are absent from a white/default tank and from a
# vanilla cauldron; the fluid is proved from above, where the bowl's opening
# is visible, and its water pixels grow with the amount.
ctl command "gamemode creative" >/dev/null
ctl command "clear @s" >/dev/null
ctl wait 4
ctl command "execute in minecraft:the_end run setblock 16 64 -6 enderstorage:ender_tank"
ctl wait 6
say "enderstorage freq 16 64 -6 blue blue blue"
ctl command "execute in minecraft:the_end run setblock 20 64 -6 enderstorage:ender_tank"
ctl command "execute in minecraft:the_end run setblock 24 64 -6 minecraft:cauldron"
ctl wait 10
ctl wait 200
shot_at 16 -6 tank-blue
shot_at 20 -6 tank-white
shot_at 24 -6 tank-vanilla
tank_blue=$(bands tank-blue blue)
tank_white=$(bands tank-white blue)
cauldron_blue=$(bands tank-vanilla blue)
echo "  band pixels: blue tank blue=$tank_blue | white tank blue=$tank_white | vanilla cauldron blue=$cauldron_blue"
[ "$tank_blue" -ge 200 ] || fail "the blue tank's frame carries no blue band pixels ($tank_blue)"
[ "$tank_white" -le $((tank_blue / 20)) ] || fail "the white tank carries blue band pixels ($tank_white): the bands do not follow the frequency"
[ "$cauldron_blue" -le $((tank_blue / 20)) ] || fail "the vanilla cauldron carries blue band pixels ($cauldron_blue)"
# The fluid level, from a platform above the tank (a standing view cannot see
# into the cauldron): empty first, then 8,000 mB, then a full tank.
ctl command "execute in minecraft:the_end run setblock 16 66 -3 minecraft:glass"
ctl wait 4
ctl command "execute in minecraft:the_end run tp @s 16.5 67 -2.5" >/dev/null
ctl wait 8
ctl look-at-block 16 64 -6 south >/dev/null || fail "could not aim down at 16,64,-6"
ctl wait 6
ctl screenshot "$SHOT_DIR/tank-water-empty.png" || fail "the tank-water-empty screenshot failed"
echo "  screenshot: $SHOT_DIR/tank-water-empty.png (read-open by the agent, never committed)"
water_empty=$(bands tank-water-empty water)
ctl command 'execute in minecraft:the_end run data merge block 16 64 -6 {fluids:[{Fluid:"minecraft:water",Amount:8000}]}'
ctl wait 20
line=$(info 16 64 -6)
echo "  info(16,64,-6) after stocking 8,000 mB: $line"
case "$line" in *"minecraft:water 8000 mB"*) ;; *) fail "the stocked tank does not read 8,000 mB: $line" ;; esac
ctl screenshot "$SHOT_DIR/tank-water-8000.png" || fail "the tank-water-8000 screenshot failed"
echo "  screenshot: $SHOT_DIR/tank-water-8000.png (read-open by the agent, never committed)"
water_8000=$(bands tank-water-8000 water)
ctl command 'execute in minecraft:the_end run data merge block 16 64 -6 {fluids:[{Fluid:"minecraft:water",Amount:16000}]}'
ctl wait 20
line=$(info 16 64 -6)
echo "  info(16,64,-6) after stocking 16,000 mB: $line"
case "$line" in *"minecraft:water 16000 mB"*) ;; *) fail "the full tank does not read 16,000 mB: $line" ;; esac
ctl screenshot "$SHOT_DIR/tank-water-full.png" || fail "the tank-water-full screenshot failed"
echo "  screenshot: $SHOT_DIR/tank-water-full.png (read-open by the agent, never committed)"
water_full=$(bands tank-water-full water)
echo "  water pixels: empty=$water_empty 8,000 mB=$water_8000 full=$water_full"
[ "$water_empty" -le 10 ] || fail "an empty tank shows water pixels ($water_empty)"
[ "$water_8000" -ge 100 ] || fail "8,000 mB drew no fluid pixels ($water_8000)"
[ "$water_full" -gt "$water_8000" ] || fail "a fuller tank did not draw more fluid ($water_8000 -> $water_full)"
# Put the blue store back where it was (empty) and the arena back.
ctl command 'execute in minecraft:the_end run data merge block 16 64 -6 {fluids:[{Fluid:"minecraft:empty",Amount:0}]}'
ctl wait 20
ctl command "execute in minecraft:the_end run setblock 16 66 -3 minecraft:air"
ctl command "execute in minecraft:the_end run tp @s 16.5 64 -2.5" >/dev/null
ctl wait 6
ctl key f1 tap
ctl wait 4

echo "== the tank's redstone control ejects into a neighbour, and the lever differentials (gap 5) =="
# Upstream TileEnderTank: a_pressure = hasNeighborSignal(pos) != invert_redstone and
# while it is pressed the server tick drains 100 mB per adjacent fluid handler
# (ejectLiquid). Two adjacent tanks of different frequencies and a lever prove it:
# off keeps the stocked 4,000 mB, on moves it into the neighbour. The lever stands
# on a stone cube above the tank (a lever attached to the tank is the same signal,
# but a cauldron's open top cannot support it), which conducts the lever's power.
ctl command "gamemode creative" >/dev/null
ctl command "clear @s" >/dev/null
ctl wait 4
ctl command "execute in minecraft:the_end run setblock 26 64 10 enderstorage:ender_tank"
ctl command "execute in minecraft:the_end run setblock 27 64 10 enderstorage:ender_tank"
say "enderstorage freq 26 64 10 orange orange orange"
say "enderstorage freq 27 64 10 lime lime lime"
ctl wait 10
ctl command 'execute in minecraft:the_end run data merge block 26 64 10 {fluids:[{Fluid:"minecraft:water",Amount:4000}]}'
ctl wait 10
expect_info 26 64 10 "minecraft:water 4000 mB, 4000 mB in the store"
expect_info 27 64 10 "empty 0 mB"
ctl command "execute in minecraft:the_end run setblock 26 65 10 minecraft:stone"
ctl command "execute in minecraft:the_end run setblock 26 66 10 minecraft:lever[face=floor,facing=north,powered=false]"
ctl wait 40
expect_info 26 64 10 "signal 0, pressure off, dial normal"
expect_info 26 64 10 "minecraft:water 4000 mB, 4000 mB in the store"
expect_info 27 64 10 "empty 0 mB"
echo "  lever off: the stocked tank kept its 4,000 mB and the neighbour none"
ctl command "execute in minecraft:the_end run setblock 26 66 10 minecraft:lever[face=floor,facing=north,powered=true]"
ctl wait 45
expect_info 26 64 10 "signal 15, pressure on, dial normal"
expect_info 26 64 10 "empty 0 mB"
expect_info 27 64 10 "minecraft:water 4000 mB"
echo "  lever on: the tank ejected its 4,000 mB into the neighbour"

echo "== the same bucket click under the lever: off keeps it, on ejects it =="
# One fill click per pair, the only difference the lever. Pair 1 (off): the
# bucket's 1,000 mB stays in the tank it was poured into. Pair 2 (on): the same
# click is followed by the eject, so the tank reads empty and its neighbour has it.
ctl command "execute in minecraft:the_end run setblock 20 64 10 enderstorage:ender_tank"
ctl command "execute in minecraft:the_end run setblock 21 64 10 enderstorage:ender_tank"
say "enderstorage freq 20 64 10 pink pink pink"
say "enderstorage freq 21 64 10 purple purple purple"
ctl wait 10
ctl command "execute in minecraft:the_end run setblock 20 65 10 minecraft:stone"
ctl command "execute in minecraft:the_end run setblock 20 66 10 minecraft:lever[face=floor,facing=north,powered=false]"
ctl command "execute in minecraft:the_end run tp @s 20.5 64 12.5"
ctl wait 6
ctl command "gamemode survival" >/dev/null
ctl command "clear @s" >/dev/null
ctl give minecraft:water_bucket 1
ctl wait 4
ctl select minecraft:water_bucket
ctl wait 4
ctl interact 20 64 10
ctl wait 25
expect_info 20 64 10 "minecraft:water 1000 mB, 1000 mB in the store"
expect_info 21 64 10 "empty 0 mB"
echo "  lever off: the bucket fill stayed in the tank"
ctl command "execute in minecraft:the_end run setblock 30 64 10 enderstorage:ender_tank"
ctl command "execute in minecraft:the_end run setblock 31 64 10 enderstorage:ender_tank"
say "enderstorage freq 30 64 10 magenta magenta magenta"
say "enderstorage freq 31 64 10 brown brown brown"
ctl wait 10
ctl command "execute in minecraft:the_end run setblock 30 65 10 minecraft:stone"
ctl command "execute in minecraft:the_end run setblock 30 66 10 minecraft:lever[face=floor,facing=north,powered=true]"
ctl command "execute in minecraft:the_end run tp @s 30.5 64 12.5"
ctl wait 6
ctl give minecraft:water_bucket 1
ctl wait 4
ctl select minecraft:water_bucket
ctl wait 4
ctl interact 30 64 10
ctl wait 25
expect_info 30 64 10 "empty 0 mB"
expect_info 31 64 10 "minecraft:water 1000 mB"
echo "  lever on: the same fill was ejected into the neighbour"

echo "== the dial inverts the pressure (sub-hit 4 is blocked; the stand-in is a sneaking empty-hand click) =="
# Upstream's dial (sub-hit 4) toggles PressureState.invert_redstone, which the BE
# saves. The pin has no sub-hit region (blocked(selection-subhit-region)), so a
# sneaking click with an empty hand is the gesture. With the lever on, inverting
# turns the pressure off: the tank keeps what it is stocked with.
ctl command "clear @s" >/dev/null
ctl command "execute in minecraft:the_end run tp @s 30.5 64 12.5"
ctl wait 6
# The dial's visual swing (the 0.2.19 table's `not ported` row): the tank's
# renderer draws a hub and an arm; the arm stands upright at the normal setting
# and turns a quarter when the dial inverts the redstone. The frames are taken
# from the same view before and after the flip with the HUD hidden (chat and
# the action bar would otherwise change pixels between them), and the parsed
# info line below is the corroboration that the flag really flipped.
ctl key f1 tap
ctl wait 4
ctl look-at-block 30 64 10 south >/dev/null || fail "could not aim at 30,64,10"
ctl wait 6
ctl screenshot "$SHOT_DIR/dial-normal.png" || fail "the dial-normal screenshot failed"
echo "  screenshot: $SHOT_DIR/dial-normal.png (read-open by the agent, never committed)"
ctl key shift down
ctl interact 30 64 10
ctl key shift up
ctl wait 10
expect_info 30 64 10 "signal 15, pressure off, dial inverted"
ctl look-at-block 30 64 10 south >/dev/null
ctl wait 6
ctl screenshot "$SHOT_DIR/dial-inverted.png" || fail "the dial-inverted screenshot failed"
echo "  screenshot: $SHOT_DIR/dial-inverted.png (read-open by the agent, never committed)"
ctl key f1 tap
ctl wait 4
read -r dial_n dial_w dial_h <<<"$(bands dial-normal dial)"
read -r dial_in dial_iw dial_ih <<<"$(bands dial-inverted dial)"
echo "  dial pixels: normal n=$dial_n w=$dial_w h=$dial_h | inverted n=$dial_in w=$dial_iw h=$dial_ih"
[ "$dial_n" -ge 100 ] || fail "the normal dial drew no red pixels ($dial_n)"
[ "$dial_in" -ge 100 ] || fail "the inverted dial drew no red pixels ($dial_in)"
if [ "$SELFTEST" = dialinvert ]; then
    # The named inversion (the hosted SELFTEST_NAME): the turned shape is
    # expected on the wrong frame, so the run must FAIL here.
    [ "$dial_w" -gt "$dial_h" ] || fail "(selftest: must fail) the normal dial frame is upright (w=$dial_w h=$dial_h)"
    [ "$dial_ih" -gt "$dial_iw" ] || fail "(selftest: must fail) the inverted dial frame is turned (w=$dial_iw h=$dial_ih)"
else
    [ "$dial_h" -gt "$dial_w" ] || fail "the normal dial is not upright (w=$dial_w h=$dial_h)"
    [ "$dial_iw" -gt "$dial_ih" ] || fail "the inverted dial did not turn (w=$dial_iw h=$dial_ih)"
fi
ctl command 'execute in minecraft:the_end run data merge block 30 64 10 {fluids:[{Fluid:"minecraft:water",Amount:1000}]}'
ctl wait 40
expect_info 30 64 10 "minecraft:water 1000 mB"
echo "  inverted: the lever ejected nothing"
ctl key shift down
ctl interact 30 64 10
ctl key shift up
ctl wait 45
expect_info 30 64 10 "empty 0 mB"
echo "  back to normal: the lever ejected again"

echo "== the tank's comparator output rises with its amount (Tank: 14 * amount / capacity + 1) =="
# Upstream TileEnderTank.comparatorOutput (javap): amount = the storage's fluid amount;
# answer = 14 * amount / capacity + (amount > 0 ? 1 : 0). BlockEnderStorage answers
# hasAnalogOutputSignal true and routes getAnalogOutputSignal to it. The comparator faces
# east, so its input is the block it faces (the tank at 12) and its output feeds the
# redstone wire at 10, whose `power` property carries the analog value. The vanilla
# cauldron beside it is the differential (level 1 reads 1, level 3 reads 3): the read
# path is the game's, so the tank's 15 at a full 16,000 mB is the tank's own formula.
ctl command "execute in minecraft:the_end run setblock 12 64 20 enderstorage:ender_tank"
say "enderstorage freq 12 64 20 green green green"
ctl wait 10
ctl command "execute in minecraft:the_end run setblock 11 64 20 minecraft:comparator[facing=east]"
ctl command "execute in minecraft:the_end run setblock 10 64 20 minecraft:redstone_wire"
ctl wait 10
comparator() { ctl block 11 64 20; }
wire_power() { ctl block 10 64 20 | grep -o 'power=[0-9]*' | head -1 | cut -d= -f2; }
expect_comparator() { # expect_comparator powered=BOOL
    local state
    state=$(comparator)
    echo "  comparator: $state"
    case "$state" in *"$1"*) ;; *) fail "expected a comparator $1 beside the tank, got: $state" ;; esac
}
expect_power() { # expect_power N
    local got
    got=$(wire_power)
    echo "  comparator output on the wire: $got (want $1)"
    [ "$got" = "$1" ] || fail "expected the tank's comparator output to be $1, the wire carried '$got'"
}
expect_comparator "powered=false"
expect_power 0
echo "  empty: the comparator is unpowered"
ctl command 'execute in minecraft:the_end run data merge block 12 64 20 {fluids:[{Fluid:"minecraft:water",Amount:4000}]}'
ctl wait 10
expect_info 12 64 20 "minecraft:water 4000 mB"
expect_comparator "powered=true"
expect_power 4
ctl command 'execute in minecraft:the_end run data merge block 12 64 20 {fluids:[{Fluid:"minecraft:water",Amount:8000}]}'
ctl wait 10
expect_info 12 64 20 "minecraft:water 8000 mB"
expect_power 8
ctl command 'execute in minecraft:the_end run data merge block 12 64 20 {fluids:[{Fluid:"minecraft:water",Amount:16000}]}'
ctl wait 10
expect_info 12 64 20 "minecraft:water 16000 mB"
expect_power 15
echo "  a fuller tank reads higher: 4,000 -> 4, 8,000 -> 8, 16,000 -> 15"
ctl command "execute in minecraft:the_end run setblock 16 64 20 minecraft:water_cauldron[level=1]"
ctl command "execute in minecraft:the_end run setblock 15 64 20 minecraft:comparator[facing=east]"
ctl command "execute in minecraft:the_end run setblock 14 64 20 minecraft:redstone_wire"
ctl wait 10
cauldron_power() { ctl block 14 64 20 | grep -o 'power=[0-9]*' | head -1 | cut -d= -f2; }
got=$(cauldron_power)
echo "  vanilla cauldron level 1 on the wire: $got (want 1)"
[ "$got" = 1 ] || fail "the vanilla cauldron differential did not read 1, got '$got'"
ctl command "execute in minecraft:the_end run setblock 16 64 20 minecraft:water_cauldron[level=3]"
ctl wait 10
got=$(cauldron_power)
echo "  vanilla cauldron level 3 on the wire: $got (want 3)"
[ "$got" = 3 ] || fail "the vanilla cauldron differential did not read 3, got '$got'"
ctl command 'execute in minecraft:the_end run data merge block 12 64 20 {fluids:[{Fluid:"minecraft:empty",Amount:0}]}'
ctl wait 10

echo "PASS: same-frequency chests shared 27 slots, a different frequency stayed isolated, the 27-slot menu opened, a dye click set a band and consumed the dye, re-colouring committed to the old frequency, a broken chest dropped its frequency without spilling, an item placed a chest on the blue store, a vanilla barrel never shared, the pouch opened the white store's 5 diamonds, a pouch deposit of 3 gold read back in the white chest, a ctl drag over two empty pouch slots degenerated to a conserved whole-stack putdown in the press slot (blocked(ctl-quick-craft-drag), the second slot staying empty), a blue pouch showed the 3 emeralds and no diamonds, sneak-use bound a pouch to the blue chest, a water bucket filled the shared tank (1000 mB on both white tanks, blue empty, nothing poured) and an empty bucket drained it back, a tank placed from an item on a stocked frequency kept the shared 4,000 mB on both tanks, a stack of eight empty buckets drained one bucket and kept the other seven (and a vanilla cauldron did the same), a diamond made a chest personal (one diamond consumed, owner in its info) with its own store on the same colours, an owned-bound pouch listed the owned store's iron while a public pouch on the same colours did not, the owned pouch's menu title named its owner while the same-coloured public pouch's title stayed plain, two owned tanks shared the owned 4,000 mB while the public white tank kept its own, a sneaking diamond click detached to colours-only and returned the diamond, a broken owned chest dropped an owned item whose placement at a fresh position restored the owner and its iron store (the public chest holding no iron), the registered config defaulted anarchyMode=false and a pouch bind kept another player's owner until the file was flipped to true on disk, after which the bind was colours-only (the chest keeping its owner), a middle-click pick-block of that chest carried its frequency as-is before the flip and colours-only after it, a ctrl pick-block carried the same component as the plain pick in both modes (full at the default, colours-only under anarchy, and the chest placed from the anarchy ctrl-picked item stayed colours-only, following the component), and breaking that owned chest dropped it colours-only plus one diamond (plus one emerald, no diamond, once personalItem was flipped to emerald), after personalItem was flipped to minecraft:emerald on disk a diamond click assigned and consumed nothing while an emerald click assigned (owner in info, exactly one emerald consumed) and a sneaking emerald click detached returning exactly one emerald (info colours-only, public store visible again), the default item_storage_size control parsed 27 slots, flipping the file to item_storage_size=2 and relaunching gave a fresh chest parsing exactly 54 slots with a 4-copper round-trip and a 54-slot menu, flipping it to 0 and relaunching gave a fresh chest parsing exactly 9 slots with a 2-lapis round-trip and a 9-slot menu, both store files survived a relaunch, and with an invalid personalItem on disk a diamond click still assigned (owner in info, exactly one diamond consumed) while an emerald click consumed nothing, the chest menu title was the block's own name at the default frequency and cyan / cyan / cyan after a re-colour on the same 27-slot vanilla menu, the pouch menu title was the plain item name at the default frequency and blue / blue / blue for the blue pouch, the owned chest's menu title named its owner while the same-coloured public chest's title stayed plain, and a hopper above pushed 3 gold into a chest while a comparator beside read it powered and a hopper below pulled the gold back out (comparator unpowered), the chest renderer drew the whole chest from its block entity (the frequency's three wool bands in their colours: the blue chest's frame carried blue band pixels, none on the white chest or the vanilla ender chest), its lid turned with the open state (the chest's teal standing out from the closed frame's) and a re-colour reached the client copy (the bands turned red), and the tank renderer drew its frequency's wool rings around the cauldron body (blue on the blue tank, none on the white tank or the vanilla cauldron) and its fluid level from the declared fluids compound (no water pixels while empty, and more as it filled to 16,000 mB), the tank's redstone control ejected its 4,000 mB into an adjacent tank while a lever powered it and kept it while the lever was off, the same bucket fill stayed in an unpowered tank and was ejected by a powered one, and the dial (a sneaking empty-hand click, sub-hit 4 being blocked) inverted the pressure so the lever ejected nothing until it was flipped back, and a comparator beside the tank read 0 unpowered while it was empty and 4, 8 then 15 on the wire at 4,000, 8,000 and 16,000 mB (a vanilla cauldron's comparator read 1 and 3 as the differential)"
exit 0
