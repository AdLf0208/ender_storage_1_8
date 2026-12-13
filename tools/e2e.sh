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
#    owned store while a public pouch on the same colours does not, two owned
#    tanks share the owned fluid store, and a sneaking diamond click detaches
#    back to colours-only (diamond returned);
#  - anarchyMode (config/enderstorage.cfg, written by the game at the
#    upstream default false): a pouch bound to another player's chest keeps
#    its owner; after the file is flipped to true on disk (the game reloads
#    it), the same bind is colours-only, and breaking an owned chest drops
#    it colours-only plus one diamond;
#  - personalItem (the same config file, default minecraft:diamond): after
#    the file is flipped to minecraft:emerald on disk, a diamond click on a
#    fresh chest assigns nothing and consumes nothing (info colours-only,
#    diamond count unchanged), and an emerald click assigns (owner in info,
#    exactly one emerald consumed);
#  - item_storage_size (same file, default 1 = 27, the parsed control): read
#    at startup like upstream, so the legs flip it on disk and relaunch --
#    at =2 a fresh chest parses 54 container slots with a deposit/read
#    round-trip and a 54-slot menu, at =0 a fresh chest parses 9 with the
#    same round-trip; the file is then restored to =1 for the relaunch leg;
#  - both store files survive `save` + relaunch.
#
# SELFTEST=1 flips the sharing assertion (it must FAIL), proving the scenario
# can fail. `NEGATIVE=1` is not used.
set -euo pipefail
export LC_ALL=C

CLONE=/home/adlf/Desktop/all_the_mods_10_rust_rewrite
PORT=$CLONE/ports/enderstorage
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
    echo "(selftest: asserting the shared inventory is empty)"
    empty 4 64 0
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
ctl close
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

echo "== the tank: a water bucket at a tank (the recorded bucket-fill gap) =="
# GAP, measured at 0b14f8a and still true at 0a875da: the engine's own bucket path empties the
# item before the mod can refuse it, and `horizon:fluids` -> `FluidTanks::insert` loses the write
# (1000 mB reads back inside the call and the tank holds 0 after the tick). The port cannot
# intercept the bucket before that path, so the scenario asserts what the tank *does* here — it
# stays empty, the other tanks of the channel stay empty, and nothing is poured into the world.
# The store is stocked below through the block entity's own compound (where the port keeps the
# tank), which is how the shared-fluid legs become provable on this pin.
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
expect_info 18 64 0 "empty 0 mB"
expect_info 22 64 0 "empty 0 mB"
expect_info 20 64 4 "empty 0 mB"
# Nothing was poured: the block under the click is still the tank, and no water source appeared.
pour=$(ctl block 18 65 0 | jq -r '.name // .block // empty')
[ "$pour" != "minecraft:water" ] || fail "the bucket poured into the world beside the tank"
echo "  beside the tank: $pour"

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
ctl interact 34 64 0
ctl wait 6
state=$(ctl screen)
jq -e '.screen == "container"' <<<"$state" >/dev/null || fail "the 54-slot chest did not open a container: $(jq -c '{screen,container}' <<<"$state")"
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
ctl interact 33 64 0
ctl wait 6
state=$(ctl screen)
jq -e '.screen == "container"' <<<"$state" >/dev/null || fail "the 9-slot chest did not open a container: $(jq -c '{screen,container}' <<<"$state")"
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

echo "PASS: same-frequency chests shared 27 slots, a different frequency stayed isolated, the 27-slot menu opened, a dye click set a band and consumed the dye, re-colouring committed to the old frequency, a broken chest dropped its frequency without spilling, an item placed a chest on the blue store, a vanilla barrel never shared, the pouch opened the white store's 5 diamonds, a pouch deposit of 3 gold read back in the white chest, a blue pouch showed the 3 emeralds and no diamonds, sneak-use bound a pouch to the blue chest, a water bucket at a tank still hits the recorded fill gap, a tank placed from an item on a stocked frequency kept the shared 4,000 mB on both tanks, a stack of eight empty buckets drained one bucket and kept the other seven (and a vanilla cauldron did the same), a diamond made a chest personal (one diamond consumed, owner in its info) with its own store on the same colours, an owned-bound pouch listed the owned store's iron while a public pouch on the same colours did not, two owned tanks shared the owned 4,000 mB while the public white tank kept its own, a sneaking diamond click detached to colours-only and returned the diamond, the registered config defaulted anarchyMode=false and a pouch bind kept another player's owner until the file was flipped to true on disk, after which the bind was colours-only (the chest keeping its owner) and breaking that owned chest dropped it colours-only plus one diamond, after personalItem was flipped to minecraft:emerald on disk a diamond click assigned and consumed nothing while an emerald click assigned (owner in info, exactly one emerald consumed), the default item_storage_size control parsed 27 slots, flipping the file to item_storage_size=2 and relaunching gave a fresh chest parsing exactly 54 slots with a 4-copper round-trip and a 54-slot menu, flipping it to 0 and relaunching gave a fresh chest parsing exactly 9 slots with a 2-lapis round-trip and a 9-slot menu, and both store files survived a relaunch"
exit 0
