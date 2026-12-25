#!/usr/bin/env bash
# In-game check for EnderStorage (frequency-linked chests and the shared tank).
#
# The End arena (stone floor at y=63, blocks at y=64). Every mod command is
# typed with `ctl chat "/cmd"` because `ctl command` runs the console path and
# bypasses the native `perform_command` hook. `SCRATCH` lives under `E2E_TMP`
# (the launcher exports one on /home): `/tmp` is a 7.5 GB tmpfs.
#
# Default run:
#  - the carried ender chest recipe (BWB / OCO / BPB) crafts in a real crafting
#    table through the menu slots: the result slot reads
#    enderstorage:ender_chest x1, taking it consumes all nine ingredients, and
#    a swapped pattern reads an empty result (the differential); the crafted
#    item places a chest on the default white/white/white frequency;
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
#    powered, and a hopper below pulls them out (comparator unpowered); at 54
#    slots (item_storage_size=2) the push lands in the last slot (53, menu 353)
#    and the comparator reads it before the pull empties it, with the 27-slot
#    run at 26 (menu 326) as the differential;
#  - the hopper's room limit follows the item's own max_stack: 12 ender pearls
#    (16-max) in a chest's slot 0 plus 8 pushed stop at 16 (the remaining 4 in
#    the next slot), where 12 + 8 dirt fill one slot to 20 - a fixed 64 limit
#    would put all 8 pearls into slot 0;
#  - the chest comparator's exact analog value (the engine's container formula
#    over the declared slots): 0 on the wire while a chest is empty, 8 for 27
#    full stacks in the 54-slot chest (half the slots) and 15 for the same 27
#    stacks in the 27-slot chest (the differential), with a vanilla barrel of
#    27 full stacks reading 15 as the read-path control; a fractional stack
#    counts count/max_stack (27 half stacks read 4 in the 54-slot chest and 8
#    in the 27-slot one), a 16-max item counts by its own max_stack (27 stacks
#    of 8 ender pearls read the same 4 and 8, where a fixed /64 would read 1
#    and 2), and at the 9-slot declaration 9 full stacks read 15
#    while 4 read 7 (the denominator is the declared size);
#  - the chest comparator's fill ratio is clamped to 1.0, so a stack written
#    over its own max_stack through the block entity's saved items cannot read
#    above a full chest: 27 slots of 20 ender pearls (33.75 equivalents, an
#    unclamped wire of 18) read 15, exactly like 27 legal stacks of 16, while
#    one such slot alone reads 1 (the average over 27 slots stays below 1);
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
#    pin - a ctl drag is conserved but its exact outcome is not stable across
#    pins (7ec3f5b: a whole-stack putdown in the press slot; c666da0: nothing
#    in the menu, the stack returning on close); a real split fails the leg;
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
#    same round-trip; the pouch's server-built menu follows the same size
#    (54 slots at =2 with a quartz deposit reading back in the white chest,
#    9 at =0, 27 at the default control); the file is then restored to =1
#    for the relaunch leg;
#  - quick-move at the 54-slot chest block menu (item_storage_size=2): a
#    shift-click in the player inventory moves a stack into the chest's own
#    menu and the closed chest reads it back, a shift-click in the menu moves
#    it back, and a deposit into the last menu slot (353) round-trips; the
#    27-slot default chest menu runs the same legs with 326 as its last slot;
#  - quick-move at the 54-slot pouch menu (item_storage_size=2): a shift-click
#    in the player inventory moves a stack into a menu slot (>= 300) and the
#    closed chest reads it back, a shift-click in the menu moves it back out,
#    and a deposit into the last menu slot (353) round-trips to the chest; the
#    27-slot default runs the same legs with 326 as its last slot
#    (differential), and shift-clicking an empty slot moves nothing;
#  - both store files survive `save` + relaunch;
#  - the store is flushed on world save and on menu close, not only on the
#    one-second debounce (gap 8): a deposit is read from the file on disk
#    after the debounce, after `save` and after the pouch menu closes, and a
#    SIGKILL inside the debounce window then keeps the flushed deposits while
#    losing an unflushed one (its absence is the crash counterfactual); the
#    tank half does the same on a fresh tank frequency: a poured bucket is in
#    tanks.dat after `save`, a second bucket poured after it is lost by the
#    SIGKILL (both tanks read the saved 1,000 mB back), and a tank change made
#    while a pouch menu is open is written by the menu's close;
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
# can fail; SELFTEST=craft flips the ender chest recipe result assertion,
# SELFTEST=crafttank the ender tank one, and SELFTEST=craftpouch the pouch
# recipe's result plus its menu assertion,
# SELFTEST=craftrecolour flips the recolour recipe result and component
# assertions, and SELFTEST=craftrecolourmix the multi-dye same-column mix ones,
# SELFTEST=dialinvert flips the dial's frame-pair assertion instead
# (it must FAIL too), SELFTEST=lid flips the chest lid's frame assertion,
# SELFTEST=quickmove flips the 54-slot pouch quick-move assertion,
# SELFTEST=chestquickmove flips the 54-slot chest block-menu quick-move one,
# SELFTEST=hopper54 flips the 54-slot hopper's high-slot assertion,
# SELFTEST=comparatorfraction flips the 54-slot half-stack comparator one,
# SELFTEST=comparatorpearl flips the 54-slot 16-max-item comparator one,
# SELFTEST=hopperroom flips the hopper's 16-max room-limit one,
# SELFTEST=hopperover flips the hopper's over-limit room one,
# SELFTEST=pouchroom flips the hopper's 1-max room-limit one,
# SELFTEST=blockroom flips the hopper's block-item room-limit one,
# SELFTEST=clamp flips the over-limit saved-stack clamp one,
# SELFTEST=flush flips the world-save store-flush assertion and
# SELFTEST=tankflush flips the tank half of it.
# `NEGATIVE=1` is not used.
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
    local before x y z r marker
    before=$(ctl state | jq -r '.player.position | @csv')
    IFS=, read -r x y z <<<"$before"
    ctl command "execute in minecraft:the_end run tp @s $(($1 + 3)).5 $(($2 + 1)) $(($3)).5" >/dev/null
    ctl wait 6 >/dev/null
    # The read is bracketed by a unique chat marker: only an Ender line between the
    # newest marker and the previous one can be its answer, so an older line in the
    # window is never mistaken for it (a refused readout answers "That block is out of
    # reach." and prints no Ender line at all). `ctl messages` lists newest first
    # (measured in run 51354492973), so the answer is the first Ender line after the
    # newest marker.
    read_info() {
        marker="info-probe-$1-$2-$3-$RANDOM$RANDOM"
        say "enderstorage info $1 $2 $3"
        ctl wait 4 >/dev/null
        ctl chat "$marker" >/dev/null
        ctl wait 2 >/dev/null
        ctl messages 30 | jq -r '.chat[]?' | awk -v m="$marker" '
            index($0, m) { if (found) exit; found = 1; next }
            found && /Ender (Chest|Tank):/ { line = $0; exit }
            END { print line }'
    }
    r=$(read_info "$1" "$2" "$3")
    if [ -z "$r" ]; then
        # One retry: the teleport may not have landed when the command ran (a refused readout).
        ctl wait 4 >/dev/null
        r=$(read_info "$1" "$2" "$3")
        [ -n "$r" ] || echo "  info debug ($1,$2,$3): no Ender reply before the marker: $(ctl messages 20 | jq -c '.chat // []' | head -c 600)" >&2
    fi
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
    local attempt reply screen
    ctl look-at-block "$1" "$2" "$3" >/dev/null || return 1
    ctl wait 4
    for attempt in 1 2 3; do
        reply=$(ctl interact "$1" "$2" "$3" 2>&1) || true
        ctl wait 8
        screen=$(ctl screen)
        if jq -e '.screen == "container"' <<<"$screen" >/dev/null; then return 0; fi
        echo "  open_menu attempt $attempt at $1,$2,$3: interact=$reply screen=$(jq -c '{screen}' <<<"$screen")" >&2
        ctl close >/dev/null 2>&1 || true
        ctl wait 4
    done
    return 1
}

# hopper_comparator_leg X Y Z FREQ N NAME: the chest container at N slots through
# the hopper/comparator paths. Place a chest on FREQ, fill N-1 of its slots, let a
# hopper above push a stack into the last slot, assert the comparator beside it
# reads powered and the stack parses at the last slot of the N-slot menu, then
# let a hopper below pull everything out and assert the comparator unpowered and
# the stack in the lower hopper. NAME is the SELFTEST inversion: under it the
# high-slot assertion is expected to have failed.
hopper_comparator_leg() {
    local x=$1 y=$2 z=$3 freq=$4 n=$5 name=$6
    local i idx got state
    ctl command "execute in minecraft:the_end run setblock $x $y $z enderstorage:ender_chest"
    ctl wait 10
    say "enderstorage freq $x $y $z $freq $freq $freq"
    ctl wait 10
    for ((i = 0; i < n - 1; i++)); do
        ctl container "$x" "$y" "$z" minecraft:dirt 1 >/dev/null
    done
    ctl command "execute in minecraft:the_end run setblock $x $((y + 1)) $z minecraft:hopper"
    ctl command "execute in minecraft:the_end run setblock $((x + 1)) $y $z minecraft:comparator[facing=west]"
    ctl container "$x" $((y + 1)) "$z" minecraft:gold_ingot 3 >/dev/null
    ctl wait 40
    got=$(ctl container "$x" "$y" "$z")
    idx=$(jq -r '[.slots | to_entries[] | select(.value != null and .value.item == "minecraft:gold_ingot")] | first | .key // empty' <<<"$got")
    if [ "$SELFTEST" = "$name" ]; then
        # The named inversion: the hopper is expected to have carried nothing
        # into the last slot, so the run must FAIL here.
        [ -z "$idx" ] || fail "(selftest: must fail) the hopper carried the gold into the $n-slot chest at slot $idx"
    else
        [ "$idx" = "$((n - 1))" ] || fail "the hopper did not carry the gold into the last $n-slot chest slot ($((n - 1))): index '$idx' of $(jq -c '[.slots | to_entries[] | select(.value != null)]' <<<"$got")"
    fi
    echo "  hopper push at $n: gold parsed at container slot $idx (the last is $((n - 1)))"
    ctl command "execute in minecraft:the_end run tp @s $x.5 $y $((z + 2)).5" >/dev/null
    ctl wait 4
    open_menu "$x" "$y" "$z" || fail "the $n-slot hopper chest did not open its menu"
    # The client's menu copy syncs a tick or two behind the server, and a menu
    # opened on open_menu's retry can be closed again by its own close packet
    # (runs 50985321005 and 51008295866 both read an empty menu here): re-read a
    # few times, then close and reopen (bounded) before asserting.
    menu_ok=
    for round in 1 2 3; do
        for _ in 1 2 3 4 5; do
            state=$(ctl screen)
            if jq -e --argjson slot "$((300 + n - 1))" '[.slots[] | select(.slot == $slot and .item == "minecraft:gold_ingot" and .count == 3)] | length == 1' <<<"$state" >/dev/null; then
                menu_ok=1
                break 2
            fi
            ctl wait 2
        done
        if [ "$round" -ge 3 ]; then break; fi
        echo "  the $n-slot menu read no gold (round $round, screen $(jq -r '.screen // "?"' <<<"$state")); reopening" >&2
        ctl close >/dev/null 2>&1 || true
        ctl wait 4
        open_menu "$x" "$y" "$z" || true
    done
    [ -n "$menu_ok" ] \
        || fail "the $n-slot menu does not show the hopper's gold at slot $((300 + n - 1)): $(jq -c '{screen, items: [.slots[] | select(.slot >= 300 and .item != null)]}' <<<"$state")"
    echo "  menu at $n: gold at client slot $((300 + n - 1))"
    ctl close
    ctl wait 4
    state=$(ctl block $((x + 1)) $y $z | jq -r '.state')
    echo "  comparator with items at $n: $state"
    case "$state" in
        *powered=true*) ;;
        *) fail "the comparator does not read the $n-slot chest's items: $state" ;;
    esac
    ctl command "execute in minecraft:the_end run setblock $x $((y - 1)) $z minecraft:hopper"
    ctl wait $(((n + 2) * 8 + 100))
    empty "$x" "$y" "$z"
    state=$(ctl block $((x + 1)) $y $z | jq -r '.state')
    echo "  comparator after the pull at $n: $state"
    case "$state" in
        *powered=false*) ;;
        *) fail "the comparator still reads items after the lower hopper pulled them at $n: $state" ;;
    esac
    has "$x" $((y - 1)) "$z" minecraft:gold_ingot 3
}

# hopper_room_leg X Y Z "L M R" ITEM CAP NAME [START] [PUSHED]: the hopper's room
# limit with an item whose max_stack is CAP (a 16-max ender pearl, or 64-max
# dirt as the differential). A chest on the frequency starts with START
# (default 12) of ITEM in slot 0 and a hopper above it holds PUSHED
# (default 8): the hopper pushes one item per transfer through
# `HopperBlockEntity.addItem`/`room`, which limits a slot by the stack's own
# max_stack. Slot 0 must end at CAP for ITEM (a fixed 64 would read START +
# PUSHED for the pearl too), the hopper must hand everything over (a full slot
# sends the rest to the next empty one, as vanilla does), and the chest +
# hopper must still hold START + PUSHED. Each hopper eject moves ONE item and
# then cools down 8 ticks (`eject_into` -> `take_one` + `add_item`, cooldown 8),
# so the wait scales with PUSHED - a fixed 120-tick wait moved only 16 of 20 in
# run 50668424078 and the hopper still held 4. NAME is the SELFTEST inversion:
# under it slot 0 is expected to differ from CAP, so the run must fail.
hopper_room_leg() {
    local x=$1 y=$2 z=$3 freq=$4 item=$5 cap=$6 name=$7
    local start=${8:-12} pushed=${9:-8}
    local got first second total hopper_left want_second remaining i want got_slot
    ctl command "execute in minecraft:the_end run setblock $x $y $z enderstorage:ender_chest"
    ctl wait 10
    say "enderstorage freq $x $y $z $freq"
    ctl wait 10
    ctl command "execute in minecraft:the_end run setblock $x $((y + 1)) $z minecraft:hopper"
    ctl wait 4
    if [ "$start" -gt 0 ]; then ctl container "$x" "$y" "$z" "$item" "$start" >/dev/null; fi
    ctl container "$x" $((y + 1)) "$z" "$item" "$pushed" >/dev/null
    ctl wait $((pushed * 8 + 80))
    got=$(ctl container "$x" "$y" "$z")
    first=$(jq -r '.slots[0].count // 0' <<<"$got")
    second=$(jq -r '.slots[1].count // 0' <<<"$got")
    total=$(jq '[.slots[] | select(. != null) | .count] | add // 0' <<<"$got")
    hopper_left=$(ctl container "$x" $((y + 1)) "$z" | jq '[.slots[] | select(. != null) | .count] | add // 0')
    want_second=$((start + pushed > cap ? (start + pushed - cap > cap ? cap : start + pushed - cap) : 0))
    echo "  hopper room ($item): $start + $pushed -> chest slot 0 = $first (want $cap = its max_stack), slot 1 = $second (want $want_second), chest total $total, hopper left $hopper_left"
    if [ "$SELFTEST" = "$name" ]; then
        # The named inversion (the hosted SELFTEST_NAME): slot 0 is expected to
        # differ from CAP, so reading CAP must fail the run.
        [ "$first" != "$cap" ] || fail "(selftest: must fail) the chest's slot 0 held $first of $item"
    else
        [ "$first" = "$cap" ] || fail "expected $cap of $item in the chest's slot 0, got '$first' (a fixed 64 would hold $((start + pushed)))"
        [ "$second" = "$want_second" ] || fail "expected $want_second of $item in the chest's slot 1, got '$second'"
        # Every slot the stack spills into holds only what the item's own max
        # allows: a 1-max item gives one per slot (the pouch), a 16-max one 16
        # then 4. The old single slot-1 read could not tell a 1-max spread.
        remaining=$((start + pushed)); i=0
        while [ "$remaining" -gt 0 ]; do
            want=$((remaining > cap ? cap : remaining))
            got_slot=$(jq -r --argjson i "$i" '.slots[$i].count // 0' <<<"$got")
            [ "$got_slot" = "$want" ] || fail "expected $want of $item in the chest's slot $i, got '$got_slot'"
            [ "$(jq -r --argjson i "$i" '.slots[$i].item // ""' <<<"$got")" = "$item" ] || fail "the chest's slot $i does not hold $item"
            remaining=$((remaining - want)); i=$((i + 1))
        done
        [ "$hopper_left" = 0 ] || fail "the hopper kept $hopper_left of $item: the next empty slot should take them"
        [ $((total + hopper_left)) = $((start + pushed)) ] || fail "the $start + $pushed $item were not conserved: chest $total + hopper $hopper_left"
    fi
}

# chest_comparator_leg X Y Z FREQ N FILL WANT [COUNT] [NAME] [ITEM] [OWNED]:
# the chest container's exact comparator value at N slots - the engine's own
# container comparator (the vanilla formula, max-stack aware, over the declared
# container's slots: floor(14 * (FILL * COUNT / max_stack) / N) + 1 while
# non-empty). Place a chest on FREQ with a comparator beside it (facing the
# chest) and a redstone wire on the comparator's output; assert an empty chest
# reads 0 on the wire, fill FILL slots with stacks of COUNT (default 64) of ITEM
# (default minecraft:dirt, 64-max) and assert WANT. NAME is a SELFTEST
# inversion: under it the assertion is expected to have failed, so the run must
# exit non-zero. OWNED=1 first makes the chest personal (a diamond click, the
# 0.2.7 path): its store key is colours@uuid, a fresh store no other leg uses,
# when the public store of the colours cannot be assumed empty.
chest_comparator_leg() {
    local x=$1 y=$2 z=$3 freq=$4 n=$5 fill=$6 want=$7 count=${8:-64} name=${9:-} item=${10:-minecraft:dirt} owned=${11:-0}
    local i got listed filled
    ctl command "execute in minecraft:the_end run setblock $x $y $z enderstorage:ender_chest"
    ctl wait 10
    say "enderstorage freq $x $y $z $freq $freq $freq"
    ctl wait 10
    if [ "$owned" = 1 ]; then
        # A fresh store for the leg: the assign click turns the key into
        # colours@uuid, whose store starts empty even when the public store of
        # the same colours holds another leg's leftovers. The item is the
        # config's personal item at this point of the run (the file is flipped
        # between the diamond, the emerald and an invalid id by other legs).
        local personal
        personal=$(sed -n 's/^personalItem=//p' "$CFG" 2>/dev/null | tail -1)
        personal=${personal:-minecraft:diamond}
        ctl give "$personal" 1 >/dev/null
        ctl wait 4
        ctl select "$personal"
        ctl wait 4
        ctl command "execute in minecraft:the_end run tp @s $((x + 1)).5 $y $((z - 2)).5" >/dev/null
        ctl wait 6
        ctl interact "$x" "$y" "$z"
        ctl wait 8
        case "$(info "$x" "$y" "$z")" in
            *"(owner "*) ;;
            *) fail "the chest at $x,$y,$z was not made owned: $(info "$x" "$y" "$z")" ;;
        esac
    fi
    ctl command "execute in minecraft:the_end run setblock $((x + 1)) $y $z minecraft:comparator[facing=west]"
    ctl command "execute in minecraft:the_end run setblock $((x + 2)) $y $z minecraft:redstone_wire"
    ctl wait 10
    got=$(ctl block $((x + 2)) $y $z | grep -o 'power=[0-9]*' | head -1 | cut -d= -f2)
    echo "  empty $n-slot chest on the wire: $got (want 0; $(ctl block $((x + 2)) $y $z | jq -r '.state'))"
    [ "$got" = 0 ] || fail "an empty $n-slot chest's comparator read '$got' on the wire, want 0"
    for ((i = 0; i < fill; i++)); do
        ctl container "$x" "$y" "$z" "$item" "$count" >/dev/null
    done
    listed=$(ctl container "$x" "$y" "$z")
    filled=$(jq '[.slots[] | select(. != null)] | length' <<<"$listed")
    echo "  chest after the fills: $filled slots, $(jq '[.slots[] | select(. != null) | .count] | add // 0' <<<"$listed") items total"
    echo "  info after the fills: $(info "$x" "$y" "$z")"
    [ "$filled" -gt 0 ] || fail "the fills did not land in the $n-slot chest at $x,$y,$z"
    # Re-place the comparator and the wire so both re-read from scratch (a
    # direct container write need not send the neighbour update a hopper does).
    ctl command "execute in minecraft:the_end run setblock $((x + 1)) $y $z minecraft:air"
    ctl command "execute in minecraft:the_end run setblock $((x + 2)) $y $z minecraft:air"
    ctl command "execute in minecraft:the_end run setblock $((x + 1)) $y $z minecraft:comparator[facing=west]"
    ctl command "execute in minecraft:the_end run setblock $((x + 2)) $y $z minecraft:redstone_wire"
    ctl wait 20
    echo "  comparator: $(ctl block $((x + 1)) $y $z | jq -r '.state')"
    echo "  wire: $(ctl block $((x + 2)) $y $z | jq -r '.state')"
    got=$(ctl block $((x + 2)) $y $z | grep -o 'power=[0-9]*' | head -1 | cut -d= -f2)
    if [ "$count" = 64 ]; then
        echo "  $fill full stacks in the $n-slot chest on the wire: $got (want $want = floor(14 * $fill / $n) + 1)"
    else
        echo "  $fill stacks of $count ($item) in the $n-slot chest on the wire: $got (want $want = floor(14 * $fill x $count/max_stack / $n) + 1)"
    fi
    if [ -n "$name" ] && [ "$SELFTEST" = "$name" ]; then
        # The named inversion (the hosted SELFTEST_NAME): the true value is
        # expected to differ from WANT, so reading WANT must fail the run.
        [ "$got" != "$want" ] || fail "(selftest: must fail) the $n-slot chest read $got on the wire"
    else
        [ "$got" = "$want" ] || fail "expected $want on the wire for $fill stacks of $count in the $n-slot chest, got '$got'"
    fi
}

# barrel_comparator_leg X Y Z FILL WANT: the read-path control - a vanilla
# barrel with FILL full stacks must read WANT on the wire (the same vanilla
# container formula over its 27 slots), so a wrong chest value is the chest's,
# not the read path's.
barrel_comparator_leg() {
    local x=$1 y=$2 z=$3 fill=$4 want=$5
    local i got listed
    ctl command "execute in minecraft:the_end run setblock $x $y $z minecraft:barrel"
    ctl command "execute in minecraft:the_end run setblock $((x + 1)) $y $z minecraft:comparator[facing=west]"
    ctl command "execute in minecraft:the_end run setblock $((x + 2)) $y $z minecraft:redstone_wire"
    ctl wait 10
    for ((i = 0; i < fill; i++)); do
        ctl container "$x" "$y" "$z" minecraft:cobblestone 64 >/dev/null
    done
    listed=$(ctl container "$x" "$y" "$z")
    echo "  barrel after the fills: $(jq '[.slots[] | select(. != null)] | length' <<<"$listed") slots"
    ctl command "execute in minecraft:the_end run setblock $((x + 1)) $y $z minecraft:air"
    ctl command "execute in minecraft:the_end run setblock $((x + 2)) $y $z minecraft:air"
    ctl command "execute in minecraft:the_end run setblock $((x + 1)) $y $z minecraft:comparator[facing=west]"
    ctl command "execute in minecraft:the_end run setblock $((x + 2)) $y $z minecraft:redstone_wire"
    ctl wait 20
    got=$(ctl block $((x + 2)) $y $z | grep -o 'power=[0-9]*' | head -1 | cut -d= -f2)
    echo "  barrel comparator: $(ctl block $((x + 1)) $y $z | jq -r '.state'), wire power: $got (want $want)"
    [ "$got" = "$want" ] || fail "the vanilla barrel control read '$got' on the wire, want $want"
}

# chest_saved_items_leg X Y Z FREQ N SLOTS COUNT WANT [NAME]:
# the chest comparator's clamp for a stack over its own max_stack. The engine's
# container formula (machines/mod.rs signal()) is
#   floor(14 * min(1, sum(count/max_stack) / N)) + 1 while non-empty,
# so with 16-max ender pearls a slot written to COUNT > 16 is a stack over its
# own limit: SLOTS such slots sum to SLOTS * COUNT/16 equivalents, and the
# clamp pins the wire at 15 once that average reaches 1.0. The stacks are
# written through the block entity's own saved items (`/data merge block ...
# {Items:[...]}`, the pin's BlockDataAccessor.setData loads the live entity),
# then the container is read back (it must still show the over-limit COUNT) and
# the wire is asserted: WANT is the clamped value, and the echo names the
# unclamped one. NAME is a SELFTEST inversion: under it the assertion is
# expected to have failed, so the run must exit non-zero.
chest_saved_items_leg() {
    local x=$1 y=$2 z=$3 freq=$4 n=$5 slots=$6 count=$7 want=$8 name=${9:-}
    local i got listed items unclamped
    ctl command "execute in minecraft:the_end run setblock $x $y $z enderstorage:ender_chest"
    ctl wait 10
    # FREQ is the full three-band frequency ("left middle right": three words).
    say "enderstorage freq $x $y $z $freq"
    ctl wait 10
    items=""
    for ((i = 0; i < slots; i++)); do
        # The engine's own stack shape (save::encode_items: lowercase `count`, an int):
        # a legacy `Count:20b` fails decode_mod_block_entity's round-trip and is dropped.
        items+="${items:+,}{Slot:${i}b,id:\"minecraft:ender_pearl\",count:${count}}"
    done
    ctl command "execute in minecraft:the_end run data merge block $x $y $z {Items:[$items]}"
    ctl wait 10
    listed=$(ctl container "$x" "$y" "$z")
    echo "  $slots saved stacks of $count ender pearls in the $n-slot chest: $(jq '[.slots[] | select(. != null)] | length' <<<"$listed") slots, $(jq '[.slots[] | select(. != null) | .count] | add // 0' <<<"$listed") total"
    [ "$(jq '[.slots[] | select(. != null)] | length' <<<"$listed")" = "$slots" ] \
        || fail "the saved-items write did not land $slots slots in the $n-slot chest at $x,$y,$z: $listed"
    [ "$(jq '[.slots[] | select(. != null) | .count] | add // 0' <<<"$listed")" = "$((slots * count))" ] \
        || fail "the chest no longer holds the written over-limit count: $listed"
    ctl command "execute in minecraft:the_end run setblock $((x + 1)) $y $z minecraft:comparator[facing=west]"
    ctl command "execute in minecraft:the_end run setblock $((x + 2)) $y $z minecraft:redstone_wire"
    ctl wait 20
    got=$(ctl block $((x + 2)) $y $z | grep -o 'power=[0-9]*' | head -1 | cut -d= -f2)
    unclamped=$(awk -v s="$slots" -v c="$count" -v n="$n" 'BEGIN { t = s * (c / 16) / n; printf "%d", int(t * 14) + (t > 0) }')
    echo "  $slots stacks of $count (16-max) in the $n-slot chest on the wire: $got (want $want clamped; unclamped would read $unclamped = floor(14 * $slots x $count/16 / $n) + 1)"
    if [ -n "$name" ] && [ "$SELFTEST" = "$name" ]; then
        # The named inversion (the hosted SELFTEST_NAME): the true value is
        # expected to differ from WANT, so reading WANT must fail the run.
        [ "$got" != "$want" ] || fail "(selftest: must fail) the $n-slot chest read $got on the wire"
    else
        [ "$got" = "$want" ] || fail "expected $want on the wire for $slots saved $count-stacks in the $n-slot chest, got '$got'"
    fi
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

echo "== the carried ender chest recipe crafts in a real crafting table (gap 6) =="
# The recipe is the jar's `enderstorage:create_recipe` carried as a vanilla
# crafting_shaped (BWB / OCO / BPB: 4 blaze rods, 1 wool, 2 obsidian, 1 chest,
# 1 ender pearl). The helper crafts it through the crafting table menu (grid
# 100-108, result 200), asserts the result id/count, that taking it consumes
# all nine ingredients, and that a swapped pattern reads an empty result; it
# leaves one crafted chest in hotbar slot 0 for the place leg.
python3 "$PORT/tools/craft_check.py" "$SOCK" "$CTL" "$SELFTEST" "$SHOT_DIR" ender_chest \
    || fail "the carried ender chest recipe's in-game craft check failed"
ctl select enderstorage:ender_chest >/dev/null || fail "the crafted chest is not in the hotbar"
ctl place 4 100 12 || fail "cannot place the crafted ender chest"
ctl wait 6
expect_info 4 100 12 "Ender Chest: white / white / white"
echo "  the crafted item placed a chest on the default white/white/white frequency"
ctl command "execute in minecraft:the_end run setblock 4 100 12 minecraft:air" >/dev/null
ctl command "clear @s" >/dev/null
ctl command "execute in minecraft:the_end run tp @s 0.5 64 3.5" >/dev/null
ctl wait 4

echo "== the carried ender tank recipe crafts in a real crafting table =="
# The same BWB / OCO / BPB pattern with a cauldron where the chest was: the
# helper asserts the result id/count, that every ingredient is consumed, and
# that the cauldron/obsidian-swapped pattern reads an empty result. The
# crafted tank must then be the working item: placing it opens the default
# white/white/white frequency.
python3 "$PORT/tools/craft_check.py" "$SOCK" "$CTL" "$SELFTEST" "$SHOT_DIR" ender_tank \
    || fail "the carried ender tank recipe's in-game craft check failed"
ctl select enderstorage:ender_tank >/dev/null || fail "the crafted tank is not in the hotbar"
ctl place 4 100 12 || fail "cannot place the crafted ender tank"
ctl wait 6
expect_info 4 100 12 "Ender Tank: white / white / white"
echo "  the crafted item placed a tank on the default white/white/white frequency"
ctl command "execute in minecraft:the_end run setblock 4 100 12 minecraft:air" >/dev/null
ctl command "clear @s" >/dev/null
ctl command "execute in minecraft:the_end run tp @s 0.5 64 3.5" >/dev/null
ctl wait 4

echo "== the carried ender pouch recipe crafts, and the crafted pouch opens its menu =="
# BLB / LPL / BWB: 4 blaze powder, 3 leather, 1 ender pearl, 1 wool. The
# helper asserts the result id/count, the consumed ingredients and the
# leather/pearl-swapped control, then selects the crafted pouch and uses it
# in air: its server-built menu lists the store's 27 slots.
python3 "$PORT/tools/craft_check.py" "$SOCK" "$CTL" "$SELFTEST" "$SHOT_DIR" ender_pouch \
    || fail "the carried ender pouch recipe's in-game craft check failed"
ctl command "clear @s" >/dev/null
ctl command "execute in minecraft:the_end run tp @s 0.5 64 3.5" >/dev/null
ctl wait 4

echo "== the carried colour-carrying grid recipe re-colours an ender chest in a crafting table =="
# The jar's recolour_ender_chest.json (`enderstorage:recolour_recipe`), implemented
# through ee172b7's `prepare_item_craft_result` hook. A red,white,white chest in the
# middle grid cell plus a blue dye directly above it must craft a red,blue,white chest;
# a dye beside the chest instead of above it reads an empty result.
python3 "$PORT/tools/craft_check.py" "$SOCK" "$CTL" "$SELFTEST" "$SHOT_DIR" recolour ender_chest \
    || fail "the carried recolour ender chest recipe's in-game craft check failed"
ctl select enderstorage:ender_chest >/dev/null || fail "the re-coloured chest is not in the hotbar"
ctl place 4 100 12 || fail "cannot place the re-coloured ender chest"
ctl wait 6
expect_info 4 100 12 "Ender Chest: red / blue / white"
echo "  the crafted item placed a chest on the red / blue / white frequency"
ctl command "execute in minecraft:the_end run setblock 4 100 12 minecraft:air" >/dev/null
ctl command "clear @s" >/dev/null
ctl command "execute in minecraft:the_end run tp @s 0.5 64 3.5" >/dev/null
ctl wait 4

echo "== the colour-carrying grid recipe re-colours an ender tank =="
# recolour_ender_tank.json: green dye above the left column changes only the left band.
python3 "$PORT/tools/craft_check.py" "$SOCK" "$CTL" "$SELFTEST" "$SHOT_DIR" recolour ender_tank \
    || fail "the carried recolour ender tank recipe's in-game craft check failed"
ctl select enderstorage:ender_tank >/dev/null || fail "the re-coloured tank is not in the hotbar"
ctl place 4 100 12 || fail "cannot place the re-coloured ender tank"
ctl wait 6
expect_info 4 100 12 "Ender Tank: green / white / white"
echo "  the crafted item placed a tank on the green / white / white frequency"
ctl command "execute in minecraft:the_end run setblock 4 100 12 minecraft:air" >/dev/null
ctl command "clear @s" >/dev/null
ctl command "execute in minecraft:the_end run tp @s 0.5 64 3.5" >/dev/null
ctl wait 4

echo "== the colour-carrying grid recipe re-colours an ender pouch =="
# recolour_ender_pouch.json: red dye above the right column changes only the right band;
# craft_check.py asserts the crafted pouch's `enderstorage:frequency` component directly.
python3 "$PORT/tools/craft_check.py" "$SOCK" "$CTL" "$SELFTEST" "$SHOT_DIR" recolour ender_pouch \
    || fail "the carried recolour ender pouch recipe's in-game craft check failed"
ctl command "clear @s" >/dev/null
ctl command "execute in minecraft:the_end run tp @s 0.5 64 3.5" >/dev/null
ctl wait 4

echo "== multi-dye same-column mixing re-colours an ender chest in a crafting table =="
# A blue,white,white ender chest in the bottom-middle cell with red and yellow dye
# in the two cells above it in the left column (left of the chest) mixes to orange
# on the left band: the result slot 200 carries enderstorage:frequency =
# orange,white,white. Two identical red dyes in that column merge to the same
# colour (upstream refuses merge == colour), so the control reads an empty result.
python3 "$PORT/tools/craft_check.py" "$SOCK" "$CTL" "$SELFTEST" "$SHOT_DIR" recolourmix \
    || fail "the multi-dye recolour mix's in-game craft check failed"
ctl select enderstorage:ender_chest >/dev/null || fail "the mixed chest is not in the hotbar"
ctl place 4 100 12 || fail "cannot place the mixed ender chest"
ctl wait 6
expect_info 4 100 12 "Ender Chest: orange / white / white"
echo "  the crafted item placed a chest on the orange / white / white frequency"
ctl command "execute in minecraft:the_end run setblock 4 100 12 minecraft:air" >/dev/null
ctl command "clear @s" >/dev/null
ctl command "execute in minecraft:the_end run tp @s 0.5 64 3.5" >/dev/null
ctl wait 4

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
ctl wait 2
# The action bar lives 60 ticks (~3 s): read it right after the click, before the
# slower info/inventory checks, and retry briefly (it can lag the click reply).
bar=
for _ in $(seq 1 20); do
    bar=$(ctl messages 8 | jq -r '.actionbar // ""')
    case "$bar" in *EnderStorage:*) break ;; esac
done
echo "  action bar after the dye click: $bar"
case "$bar" in
    *EnderStorage:*) ;;
    *) fail "no action-bar readout after the dye click (last: '$bar')" ;;
esac
expect_info 0 64 0 "red / white / white"
ctl inventory | jq -e '[.hotbar[] | select(.item == "minecraft:red_dye") | .count] | add // 0 | . == 2' >/dev/null \
    || fail "the dye click did not consume one dye: $(ctl inventory | jq -c '[.hotbar[] | select(.item == "minecraft:red_dye")]')"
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
menu_press=$(ctl menu 2>&1 || true)
echo "  menu after the pickup (raw, first 300 chars): $(head -c 300 <<<"$menu_press")"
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
menu_after=$(ctl menu 2>&1 || true)
echo "  menu after the drag (raw, first 300 chars): $(head -c 300 <<<"$menu_after")"
# Re-gated at c666da0 (2026-12-23): the verb's outcome is not stable across pins. At
# 7ec3f5b it put the whole stack in the press slot; at c666da0 the menu stays empty
# (the stack stays on the cursor and the close returns it). Both are conserved
# outcomes and neither is a real mode-5 drag; a split into the menu is the change
# this leg must fail on.
placed=$(jq -r '[.slots[] | select(.slot >= 300 and .item == "minecraft:gold_ingot") | .count] | add // 0' <<<"$state")
carried=$(jq -r '(.carried // {}) | if .item == "minecraft:gold_ingot" then .count else 0 end' <<<"$menu_after" 2>/dev/null || echo 0)
if [ "$placed" -eq 9 ]; then
    echo "  the ctl drag degenerated to a whole-stack putdown in the press slot 300"
elif [ "$placed" -eq 0 ]; then
    echo "  the ctl drag placed nothing in the menu at c666da0 (the stack stayed on the cursor)"
else
    fail "the ctl drag placed $placed gold in the menu: blocked(ctl-quick-craft-drag) changed - re-gate the drag: $(jq -c '[.slots[] | select(.slot >= 300 and .item != null)]' <<<"$state")"
fi
[ $((placed + carried)) -eq 9 ] \
    || fail "the drag did not conserve the 9 gold: menu $placed + cursor $carried"
jq -e '[.slots[] | select(.slot == 301 and .item != null)] | length == 0' <<<"$state" >/dev/null \
    || fail "the drag unexpectedly split into slot 301 (blocked(ctl-quick-craft-drag) changed - re-gate the drag): $(jq -c '[.slots[] | select(.slot >= 300 and .item != null)]' <<<"$state")"
ctl close
ctl wait 4
inv=$(ctl inventory)
kept=$(jq -r '[.. | objects | select(.item? == "minecraft:gold_ingot") | .count] | add // 0' <<<"$inv")
if [ "$placed" -eq 9 ]; then expect_kept=0; else expect_kept=9; fi
[ "$kept" -eq "$expect_kept" ] \
    || fail "the 9 gold are not conserved after the close: the menu had $placed, the player inventory has $kept (expected $expect_kept): $(head -c 300 <<<"$inv")"
echo "  after the close: the menu had $placed gold, the player inventory has $kept"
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
# Aim first: the teleport keeps the previous look direction and `ctl interact`
# needs a visible face (run 50389456015 failed here with
# "no face of block [20, 64, 6] is visible from here").
ctl look-at-block 20 64 6
ctl wait 4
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

echo "== item_storage_size=2: a hopper reaches the last of the 54 slots and the comparator reads it =="
# The container is declared at 54 with every slot an input and an output on
# every face (support.rs container_for), so the hopper above the chest must
# fill the fifty-fourth slot (53) - a slot the 27-slot default does not even
# have - the comparator must read the fill, and the hopper below must pull it
# all back out. The 27-slot run after the relaunch does the same at slot 26.
hopper_comparator_leg 30 64 16 pink 54 hopper54

echo "== item_storage_size=2: the chest's comparator carries the exact value at 54 slots =="
# The engine's own container comparator over the declared 54-slot container:
# 27 full stacks is half the slots, so floor(14 * 27/54) + 1 = 8 on the wire.
# The 27-slot run after the relaunch is the differential (the same 27 stacks
# read 15 there) and a vanilla barrel is the read-path control.
chest_comparator_leg -4 64 20 gray 54 27 8
# A fractional stack counts count/max_stack, not the slot: 27 half stacks
# (32 of a 64-max item) are 13.5 full-stack equivalents, so
# floor(14 * 13.5/54) + 1 = 4 - the 27 full stacks just above read 8. The named
# inversion (comparatorfraction) proves this assertion can fail.
chest_comparator_leg -6 64 10 light_gray 54 27 4 32 comparatorfraction
# The same 13.5 full-stack equivalents from a 16-max item: 27 stacks of 8
# ender pearls count 8/16 = half a slot each, so the wire reads the same 4 as
# the 32-dirt leg above - a fixed /64 denominator would read
# floor(14 * 27x8/64 / 54) + 1 = 1. The chest is made owned first (the
# diamond click): the public pink store holds another leg's leftovers, while
# pink@uuid is a fresh store. The named inversion (comparatorpearl) proves
# this assertion can fail.
chest_comparator_leg -8 64 22 pink 54 27 4 8 comparatorpearl minecraft:ender_pearl 1

echo "== item_storage_size=2: quick-move in chest A's 54-slot block menu and the last slot (353) round-trips =="
# The chest's own block container menu (the vanilla menu the 54-slot
# declaration gives at =2), not the pouch's server-built one: a shift-click in
# the player inventory deposits into the 54-slot menu (client slots 300-353), a
# shift-click in the menu returns it, and a deposit into the last menu slot
# (353) round-trips to the chest's store. Glowstone and amethyst are in no
# other leg, so the exact reads are unambiguous; the 27-slot default runs the
# same legs at its last slot (326) as the differential after the relaunch.
ctl command "clear @s" >/dev/null
ctl command "execute in minecraft:the_end run tp @s 0.5 64 2.5" >/dev/null
ctl wait 4
open_menu 0 64 0 || fail "the 54-slot chest A did not open a container at item_storage_size=2"
state=$(ctl screen)
jq -e '[.slots[] | select(.slot >= 300)] | length == 54' <<<"$state" >/dev/null \
    || fail "chest A's menu is not 54 slots at item_storage_size=2: $(jq -c '[.slots[] | select(.slot >= 300)] | length' <<<"$state")"
ctl give minecraft:glowstone_dust 8
ctl wait 4
state=$(ctl screen)
src_glow=$(jq -r '[.slots[] | select(.slot < 300 and .item == "minecraft:glowstone_dust")] | first | .slot // empty' <<<"$state")
[ -n "$src_glow" ] || fail "no glowstone in the player inventory of chest A's 54-slot menu: $(jq -c '[.slots[] | select(.item != null)]' <<<"$state")"
ctl click-slot "$src_glow" shift
ctl wait 10
state=$(ctl screen)
menu_glow=$(jq -r '[.slots[] | select(.slot >= 300 and .item == "minecraft:glowstone_dust")] | first | .slot // empty' <<<"$state")
if [ "$SELFTEST" = chestquickmove ]; then
    # The named inversion (the hosted SELFTEST_NAME): the chest shift-click is
    # expected to have moved nothing, so the run must FAIL here.
    [ -z "$menu_glow" ] || fail "(selftest: must fail) the chest quick-move carried the glowstone into the 54-slot menu at slot $menu_glow"
else
    [ -n "$menu_glow" ] || fail "the chest shift-click did not move the glowstone into the 54-slot menu: $(jq -c '[.slots[] | select(.item != null)]' <<<"$state")"
    [ "$menu_glow" -ge 300 ] && [ "$menu_glow" -le 353 ] || fail "the glowstone landed outside the 54-slot menu range: $menu_glow"
    jq -e '[.slots[] | select(.slot < 300 and .item == "minecraft:glowstone_dust")] | length == 0' <<<"$state" >/dev/null \
        || fail "the chest shift-click left glowstone in the player inventory: $(jq -c '[.slots[] | select(.item == "minecraft:glowstone_dust")]' <<<"$state")"
fi
echo "  chest quick-move in: glowstone from player slot $src_glow -> menu slot $menu_glow"
ctl close
ctl wait 6
has 0 64 0 minecraft:glowstone_dust 8
open_menu 0 64 0 || fail "the 54-slot chest A did not reopen"
state=$(ctl screen)
menu_glow=$(jq -r '[.slots[] | select(.slot >= 300 and .item == "minecraft:glowstone_dust")] | first | .slot // empty' <<<"$state")
[ -n "$menu_glow" ] || fail "glowstone not in the reopened 54-slot chest menu: $(jq -c '[.slots[] | select(.item != null)]' <<<"$state")"
ctl click-slot "$menu_glow" shift
ctl wait 10
state=$(ctl screen)
jq -e '[.slots[] | select(.slot >= 300 and .item == "minecraft:glowstone_dust")] | length == 0' <<<"$state" >/dev/null \
    || fail "the shift-click in the chest menu did not move the glowstone out: $(jq -c '[.slots[] | select(.slot >= 300 and .item != null)]' <<<"$state")"
jq -e '[.slots[] | select(.slot < 300 and .item == "minecraft:glowstone_dust") | .count] | add // 0 | . == 8' <<<"$state" >/dev/null \
    || fail "the shift-click did not put the glowstone back in the player inventory: $(jq -c '[.slots[] | select(.item == "minecraft:glowstone_dust")]' <<<"$state")"
echo "  chest quick-move out: menu slot $menu_glow -> the player inventory (8 glowstone)"
ctl give minecraft:amethyst_shard 1
ctl wait 4
state=$(ctl screen)
src_amethyst=$(jq -r '[.slots[] | select(.slot < 300 and .item == "minecraft:amethyst_shard")] | first | .slot // empty' <<<"$state")
[ -n "$src_amethyst" ] || fail "no amethyst in the player inventory of chest A's 54-slot menu: $(jq -c '[.slots[] | select(.item != null)]' <<<"$state")"
ctl click-slot "$src_amethyst"
ctl wait 4
state=$(ctl screen)
jq -e '[.slots[] | select(.slot == 353 and .item == null)] | length == 1' <<<"$state" >/dev/null \
    || fail "the last 54-slot menu slot (353) is not empty before the deposit: $(jq -c '[.slots[] | select(.slot == 353)]' <<<"$state")"
ctl click-slot 353
ctl wait 10
state=$(ctl screen)
echo "  last slot 353: $(jq -c '[.slots[] | select(.slot == 353)]' <<<"$state")"
jq -e '[.slots[] | select(.slot == 353 and .item == "minecraft:amethyst_shard" and .count == 1)] | length == 1' <<<"$state" >/dev/null \
    || fail "the deposit into the last 54-slot chest menu slot (353) did not land: $(jq -c '[.slots[] | select(.slot >= 300 and .item != null)]' <<<"$state")"
ctl close
ctl wait 6
has 0 64 0 minecraft:amethyst_shard 1
ctl command "clear @s" >/dev/null
ctl wait 4

echo "== item_storage_size=2: the pouch menu is 54 slots and a deposit round-trips into the store =="
# The pouch's server-built menu takes its rows from the same declared size
# (`menu_rows(declared)`), so at =2 it must open 6 rows = 54 slots and its
# clicks must reach the 54-slot store. A fresh pouch on the white store;
# chest A (0,64,0) is the read-back for the deposit (quartz is in no other leg).
ctl command "clear @s" >/dev/null
ctl give enderstorage:ender_pouch 1
ctl wait 4
ctl select enderstorage:ender_pouch
ctl wait 4
ctl command "execute in minecraft:the_end run tp @s 1.5 64 5.5 0 -90" >/dev/null
ctl wait 4
ctl use-item
ctl wait 8
state=$(ctl screen)
echo "  pouch at item_storage_size=2: $(jq -c '{screen, menu_slots: ([.slots[] | select(.slot >= 300)] | length)}' <<<"$state")"
jq -e '.screen == "container"' <<<"$state" >/dev/null \
    || fail "the pouch did not open a container menu at item_storage_size=2: $(jq -c '{screen,container}' <<<"$state")"
jq -e '[.slots[] | select(.slot >= 300)] | length == 54' <<<"$state" >/dev/null \
    || fail "the pouch menu does not have 54 slots at item_storage_size=2: $(jq -c '[.slots[] | select(.slot >= 300)] | length' <<<"$state")"
ctl give minecraft:quartz 2
ctl wait 4
src_slot=$(ctl screen | jq -r '[.slots[] | select(.slot < 300 and .item == "minecraft:quartz")] | first | .slot // empty')
[ -n "$src_slot" ] || fail "no quartz in the 54-slot pouch menu's player inventory: $(ctl screen | jq -c '[.slots[] | select(.item != null)]')"
empty_menu_slot=$(ctl screen | jq -r '[.slots[] | select(.slot >= 300 and .item == null)] | first | .slot // empty')
[ -n "$empty_menu_slot" ] || fail "no empty slot in the 54-slot pouch menu"
ctl click-slot "$src_slot"
ctl wait 4
ctl click-slot "$empty_menu_slot"
ctl wait 8
state=$(ctl screen)
echo "  pouch after the deposit at 54: $(jq -c '[.slots[] | select(.slot >= 300 and .item != null)]' <<<"$state")"
jq -e --argjson slot "$empty_menu_slot" '[.slots[] | select(.slot == $slot and .item == "minecraft:quartz" and .count == 2)] | length == 1' <<<"$state" >/dev/null \
    || fail "the deposited quartz is not in the 54-slot pouch menu at slot $empty_menu_slot"
ctl close
ctl wait 4
has 0 64 0 minecraft:quartz 2

echo "== item_storage_size=2: quick-move fills the 54-slot menu and the last slot (353) round-trips =="
# The quick-move ranges are declared_slots()-bound (support.rs): a shift-click
# in the player inventory targets the menu (0..54 -> client slots 300-353), a
# shift-click in the menu targets the 36 player slots (54..90). The last menu
# slot at 54 is the client slot 353; the 27 default's last is 326 (the
# differential after the relaunch below).
ctl command "clear @s" >/dev/null
ctl give enderstorage:ender_pouch 1
ctl wait 4
ctl select enderstorage:ender_pouch
ctl wait 4
ctl command "execute in minecraft:the_end run tp @s 1.5 64 5.5 0 -90" >/dev/null
ctl wait 4
ctl use-item
ctl wait 8
state=$(ctl screen)
jq -e '[.slots[] | select(.slot >= 300)] | length == 54' <<<"$state" >/dev/null \
    || fail "the pouch menu is not 54 slots before the quick-move leg: $(jq -c '[.slots[] | select(.slot >= 300)] | length' <<<"$state")"
ctl give minecraft:redstone 4
ctl wait 4
state=$(ctl screen)
src_slot=$(jq -r '[.slots[] | select(.slot < 300 and .item == "minecraft:redstone")] | first | .slot // empty' <<<"$state")
[ -n "$src_slot" ] || fail "no redstone in the player inventory of the 54-slot pouch menu: $(jq -c '[.slots[] | select(.item != null)]' <<<"$state")"
empty_src=$(jq -r '[.slots[] | select(.slot < 300 and .item == null)] | first | .slot // empty' <<<"$state")
[ -n "$empty_src" ] || fail "no empty player slot in the 54-slot pouch menu"
ctl click-slot "$empty_src" shift
ctl wait 6
state=$(ctl screen)
jq -e '[.slots[] | select(.slot >= 300 and .item == "minecraft:redstone")] | length == 0' <<<"$state" >/dev/null \
    || fail "shift-clicking an empty player slot moved something: $(jq -c '[.slots[] | select(.slot >= 300 and .item != null)]' <<<"$state")"
echo "  differential: a shift-click on an empty player slot ($empty_src) moved nothing"
ctl click-slot "$src_slot" shift
ctl wait 10
state=$(ctl screen)
menu_rs=$(jq -r '[.slots[] | select(.slot >= 300 and .item == "minecraft:redstone")] | first | .slot // empty' <<<"$state")
if [ "$SELFTEST" = quickmove ]; then
    # The named inversion (the hosted SELFTEST_NAME): the shift-click is
    # expected to have moved nothing, so the run must FAIL here.
    [ -z "$menu_rs" ] || fail "(selftest: must fail) the quick-move carried the redstone into the 54-slot menu at slot $menu_rs"
else
    [ -n "$menu_rs" ] || fail "the shift-click did not move the redstone into the 54-slot menu: $(jq -c '[.slots[] | select(.item != null)]' <<<"$state")"
    jq -e '[.slots[] | select(.slot < 300 and .item == "minecraft:redstone")] | length == 0' <<<"$state" >/dev/null \
        || fail "the shift-click left redstone in the player inventory: $(jq -c '[.slots[] | select(.item == "minecraft:redstone")]' <<<"$state")"
fi
echo "  quick-move in: redstone from player slot $src_slot -> menu slot $menu_rs"
ctl close
ctl wait 4
has 0 64 0 minecraft:redstone 4
ctl select enderstorage:ender_pouch
ctl wait 4
ctl command "execute in minecraft:the_end run tp @s 1.5 64 5.5 0 -90" >/dev/null
ctl wait 4
ctl use-item
ctl wait 8
state=$(ctl screen)
menu_rs=$(jq -r '[.slots[] | select(.slot >= 300 and .item == "minecraft:redstone")] | first | .slot // empty' <<<"$state")
[ -n "$menu_rs" ] || fail "redstone not in the reopened 54-slot menu: $(jq -c '[.slots[] | select(.item != null)]' <<<"$state")"
ctl click-slot "$menu_rs" shift
ctl wait 10
state=$(ctl screen)
jq -e '[.slots[] | select(.slot >= 300 and .item == "minecraft:redstone")] | length == 0' <<<"$state" >/dev/null \
    || fail "the shift-click in the menu did not move the redstone out: $(jq -c '[.slots[] | select(.slot >= 300 and .item != null)]' <<<"$state")"
jq -e '[.slots[] | select(.slot < 300 and .item == "minecraft:redstone") | .count] | add // 0 | . == 4' <<<"$state" >/dev/null \
    || fail "the shift-click did not put the redstone back in the player inventory: $(jq -c '[.slots[] | select(.item == "minecraft:redstone")]' <<<"$state")"
echo "  quick-move out: menu slot $menu_rs -> the player inventory (4 redstone)"
ctl give minecraft:lapis_lazuli 1
ctl wait 4
state=$(ctl screen)
src_lapis=$(jq -r '[.slots[] | select(.slot < 300 and .item == "minecraft:lapis_lazuli")] | first | .slot // empty' <<<"$state")
[ -n "$src_lapis" ] || fail "no lapis in the player inventory of the 54-slot pouch menu: $(jq -c '[.slots[] | select(.item != null)]' <<<"$state")"
ctl click-slot "$src_lapis"
ctl wait 4
ctl click-slot 353
ctl wait 10
state=$(ctl screen)
echo "  last slot 353: $(jq -c '[.slots[] | select(.slot == 353)]' <<<"$state")"
jq -e '[.slots[] | select(.slot == 353 and .item == "minecraft:lapis_lazuli" and .count == 1)] | length == 1' <<<"$state" >/dev/null \
    || fail "the deposit into the last 54-slot menu slot (353) did not land: $(jq -c '[.slots[] | select(.slot >= 300 and .item != null)]' <<<"$state")"
ctl close
ctl wait 4
has 0 64 0 minecraft:lapis_lazuli 1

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

echo "== item_storage_size=0: the chest comparator's denominator is the 9-slot declaration =="
# The declared container is 9 slots, so the engine's formula divides by 9:
# 9 full stacks are floor(14 * 9/9) + 1 = 15 and 4 are floor(14 * 4/9) + 1 = 7.
# A wrong 27 denominator would read 5 and 3, so the pair pins the denominator.
chest_comparator_leg -6 64 12 green 9 9 15
chest_comparator_leg -6 64 14 brown 9 4 7

echo "== item_storage_size=0: the pouch menu is 9 slots =="
ctl command "clear @s" >/dev/null
ctl give enderstorage:ender_pouch 1
ctl wait 4
ctl select enderstorage:ender_pouch
ctl wait 4
ctl command "execute in minecraft:the_end run tp @s 1.5 64 5.5 0 -90" >/dev/null
ctl wait 4
ctl use-item
ctl wait 8
state=$(ctl screen)
echo "  pouch at item_storage_size=0: $(jq -c '{screen, menu_slots: ([.slots[] | select(.slot >= 300)] | length)}' <<<"$state")"
jq -e '.screen == "container"' <<<"$state" >/dev/null \
    || fail "the pouch did not open a container menu at item_storage_size=0: $(jq -c '{screen,container}' <<<"$state")"
jq -e '[.slots[] | select(.slot >= 300)] | length == 9' <<<"$state" >/dev/null \
    || fail "the pouch menu does not have 9 slots at item_storage_size=0: $(jq -c '[.slots[] | select(.slot >= 300)] | length' <<<"$state")"
jq -e '[.slots[] | select(.slot >= 300 and .item == "minecraft:diamond" and .count >= 1)] | length >= 1' <<<"$state" >/dev/null \
    || fail "the 9-slot pouch menu lists none of the white store's diamonds: $(jq -c '[.slots[] | select(.slot >= 300 and .item != null)]' <<<"$state")"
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

echo "== the store is flushed on world save and on menu close, not only on the debounce =="
# Gap 8: the store was written only by the one-second debounce, so a crash
# could lose up to a second of changes. The port now writes it when the world
# saves (world_saved) and when a pouch menu closes (menu_closed); the debounce
# stays as the backstop. Every step reads frequencies.dat on disk, and the
# deposits go through a pouch on a fresh frequency, so the store file is the
# only copy of them (a chest would keep its own mirror in the chunk save).
# A non-uniform triple no other leg can produce (the frequency legs repeat one
# colour, so only a literal mixed triple could collide, and this one is not).
FLUSH_FREQ="light_blue light_blue brown"
# store_has FREQ ITEM: the store file on disk holds ITEM under FREQ.
store_has() {
    python3 - "$STORE" "$1" "$2" <<'PY'
import sys
path, freq, item = sys.argv[1], sys.argv[2].replace(" ", ","), sys.argv[3]
inside = False
try:
    text = open(path, encoding="utf-8", errors="replace").read()
except FileNotFoundError:
    sys.exit(1)
for line in text.splitlines():
    if line.startswith("f "):
        inside = line[2:].strip().split("@")[0] == freq
    elif inside and line.startswith("i "):
        parts = line.split(" ", 2)
        if len(parts) < 3 or not parts[2].startswith("hex:"):
            continue
        try:
            snbt = bytes.fromhex(parts[2][4:]).decode("utf-8", "replace")
        except ValueError:
            continue
        if item in snbt:
            sys.exit(0)
sys.exit(1)
PY
}
# open_flush_pouch: give a pouch, colour it FLUSH_FREQ and open its menu in the air.
open_flush_pouch() {
    ctl command "clear @s" >/dev/null
    ctl give enderstorage:ender_pouch 1
    ctl wait 2
    ctl select enderstorage:ender_pouch
    ctl wait 2
    say "enderstorage freq held $FLUSH_FREQ"
    ctl command "execute in minecraft:the_end run tp @s 1.5 64 5.5 0 -90" >/dev/null
    ctl wait 4
    ctl use-item
    ctl wait 8
    state=$(ctl screen)
    jq -e '.screen == "container"' <<<"$state" >/dev/null || fail "the pouch on $FLUSH_FREQ opened no container: $(jq -c '{screen}' <<<"$state")"
}
# deposit ITEM COUNT SLOT: give a stack, pick it up from the player inventory and
# put it into the named menu slot (fixed slots, because the client's menu copy
# lags a tick behind the server and a "first empty" pick can aim at a slot the
# server has just filled, turning the place into a swap).
deposit() {
    local item=$1 count=$2 dst=$3 screen src
    ctl give "$item" "$count"
    ctl wait 2
    screen=$(ctl screen)
    src=$(jq -r --arg item "$item" '[.slots[] | select(.slot < 300 and .item == $item)] | first | .slot // empty' <<<"$screen")
    [ -n "$src" ] || fail "no $item in the player inventory of the pouch menu: $(jq -c '[.slots[] | select(.item != null)]' <<<"$screen")"
    ctl click-slot "$src"
    ctl wait 2
    ctl click-slot "$dst"
}
# debounce_written ITEM [BEFORE_MD5]: wait (bounded) for the debounce to write ITEM, which
# restarts its one-second window: a deposit made right after it cannot be
# written by the debounce for ~20 ticks, so the next check is about the flush.
# The caller takes BEFORE_MD5 before its deposit: a ctl round trip costs about the
# debounce window, so a baseline read after the deposit often misses the write
# (run 51011309240: the anchor was in the store and on the disk already when the
# poll started). 1 when no write was seen.
debounce_written() {
    # An anchor only needs the NEXT write of the store file: any write restarts
    # the port's one-second debounce. Watch the file's content in real time (a
    # shell sleep does not advance the game, which keeps ticking by itself).
    local item=$1 before=${2:-} now _
    [ -n "$before" ] || before=$(md5sum "$STORE" 2>/dev/null || echo none)
    for _ in $(seq 1 300); do
        sleep 0.1
        now=$(md5sum "$STORE" 2>/dev/null || echo none)
        [ "$now" != "$before" ] && break
    done
    if [ "$now" != "$before" ]; then
        echo "  the debounce wrote after $item (the store file changed; polled in real time)"
        return 0
    fi
    echo "  the debounce never wrote after $item (the store file did not change)" >&2
    return 1
}
# crash_game: kill the game without a save, as a power loss does (never `ctl quit`, which saves).
crash_game() {
    local pid
    pid=$(pgrep -n -f -- "$GAME" || true)
    [ -n "$pid" ] || fail "no running game process matched $GAME"
    echo "  crashing the game: kill -9 $pid"
    kill -9 "$pid" 2>/dev/null || true
    for _ in $(seq 1 100); do
        kill -0 "$pid" 2>/dev/null || break
        sleep 0.1
    done
    if kill -0 "$pid" 2>/dev/null; then fail "the game process $pid survived SIGKILL"; fi
    sleep 1
}
open_flush_pouch
state=$(ctl screen)
jq -e '[.slots[] | select(.slot >= 300 and .item != null)] | length == 0' <<<"$state" >/dev/null \
    || fail "the $FLUSH_FREQ store is not empty at the start of the flush leg: $(jq -c '[.slots[] | select(.slot >= 300 and .item != null)]' <<<"$state")"
# The debounce's own write starts the one-second window: a deposit made right
# after it cannot be written by the debounce for ~20 ticks, so what lands on
# the disk next is the hook's doing.
gold_before=$(md5sum "$STORE" 2>/dev/null || echo none)
deposit minecraft:gold_ingot 5 300
debounce_written minecraft:gold_ingot "$gold_before" || fail "the debounce never wrote the gold anchor to the store file"
# Inside the window: the deposit is in the store but not on the disk yet.
# A world save must write it now (world_saved), not a second later. A ctl
# round trip costs about the debounce window, so a missed window (the debounce
# wrote the deposit first) retries with the next item instead of failing the
# run; the pre-check is what makes the post-save check about the save.
save_flushed=
save_slot=301
for save_item in minecraft:redstone minecraft:coal minecraft:glowstone_dust; do
    deposit "$save_item" 4 "$save_slot"
    save_slot=$((save_slot + 1))
    # Freeze the level: the debounce runs on the server tick, so while frozen
    # the world save's flush is the only writer and the checks below are exact.
    ctl command "tick freeze" >/dev/null
    if store_has "$FLUSH_FREQ" "$save_item"; then
        echo "  the debounce wrote $save_item before the freeze: the window was missed for it; trying the next item"
        ctl command "tick unfreeze" >/dev/null
        continue
    fi
    ctl save
    if [ "$SELFTEST" = flush ]; then
        # The named inversion (the hosted SELFTEST_NAME): the save is expected
        # NOT to have flushed, so the run must FAIL here (it does flush).
        if store_has "$FLUSH_FREQ" "$save_item"; then
            fail "(selftest: must fail) the world save flushed the $save_item to the store file"
        fi
        fail "the world save did not flush the $save_item even under the selftest inversion"
    fi
    if store_has "$FLUSH_FREQ" "$save_item"; then
        save_flushed=$save_item
        ctl command "tick unfreeze" >/dev/null
        break
    fi
    # Which half is wrong: the store never took it (the menu shows it either
    # way) or the save never wrote it (a close does write it).
    echo "  diagnostic: the store file's section after the save:" >&2
    grep -A6 -F "f $(tr ' ' ',' <<<"$FLUSH_FREQ")" "$STORE" | cut -c1-90 >&2 || true
done
[ -n "$save_flushed" ] || fail "the world save did not flush any deposit to the store file (world_saved has no store write)"
# The crash counterfactual: another deposit inside a fresh window is in the
# store but not on the disk, so the crash must lose it - while the saved
# deposit and the debounced gold and lapis come back from the file.
lapis_before=$(md5sum "$STORE" 2>/dev/null || echo none)
deposit minecraft:lapis_lazuli 2 302
debounce_written minecraft:lapis_lazuli "$lapis_before" || fail "the debounce never wrote the lapis anchor to the store file"
deposit minecraft:quartz 7 303
# Frozen, the debounce cannot write the quartz: the crash is the only way it
# could reach the disk, and it must not.
ctl command "tick freeze" >/dev/null
if store_has "$FLUSH_FREQ" minecraft:quartz; then
    ctl command "tick unfreeze" >/dev/null
    fail "the debounce wrote the quartz before the crash: the flush window was missed"
fi
crash_game
launch
open_flush_pouch
state=$(ctl screen)
jq -e '[.slots[] | select(.slot >= 300 and .item == "minecraft:gold_ingot" and .count == 5)] | length == 1' <<<"$state" >/dev/null \
    || fail "the debounced gold is gone after the crash: $(jq -c '[.slots[] | select(.slot >= 300 and .item != null)]' <<<"$state")"
jq -e --arg item "$save_flushed" '[.slots[] | select(.slot >= 300 and .item == $item and .count == 4)] | length == 1' <<<"$state" >/dev/null \
    || fail "the world-saved $save_flushed is gone after the crash: $(jq -c '[.slots[] | select(.slot >= 300 and .item != null)]' <<<"$state")"
jq -e '[.slots[] | select(.slot >= 300 and .item == "minecraft:quartz")] | length == 0' <<<"$state" >/dev/null \
    || fail "the unflushed quartz survived the crash: the counterfactual proves nothing: $(jq -c '[.slots[] | select(.slot >= 300 and .item != null)]' <<<"$state")"
# The close flush: a deposit made inside the debounce window is written when
# the menu closes, not by the debounce. The deposit is ONE shift-click from the
# player inventory into the menu (no cursor stack carried across the anchor
# wait: runs 51025730019/51028835592 lost the cursor placement), and the close
# follows in the same ctl script so the debounce cannot write it in between.
close_flush_item() {
    # close_flush_item ITEM SLOT ANCHOR: arm the window with ANCHOR's own
    # debounce write, shift-click ITEM into the menu, close, and assert it
    # reached the disk; 1 when the anchor never wrote (the caller tries the next
    # item).
    local item=$1 dst=$2 anchor=$3 screen src anchor_before script_out
    ctl give "$item" 3
    ctl wait 2
    screen=$(ctl screen)
    src=$(jq -r --arg item "$item" '[.slots[] | select(.slot < 300 and .item == $item)] | first | .slot // empty' <<<"$screen")
    [ -n "$src" ] || fail "no $item in the player inventory for the close-flush deposit: $(jq -c '[.slots[] | select(.item != null)]' <<<"$screen")"
    # The anchor is deposited now, so its write is a fresh window. The chest is
    # touched first and given a tick: a block entity that has just (re)loaded
    # adopts the store on its first tick, which would wipe an anchor deposited
    # before it (the post-relaunch anchor that never wrote).
    ctl container 0 64 0 >/dev/null
    sleep 1
    anchor_before=$(md5sum "$STORE" 2>/dev/null || echo none)
    ctl container 0 64 0 "$anchor" 1
    if ! debounce_written "$anchor" "$anchor_before"; then
        ctl close >/dev/null 2>&1 || true
        ctl wait 4
        open_flush_pouch
        return 1
    fi
    # One ctl script: the shift-click into the menu, a two-tick wait so the
    # server processes it (the click reply is client-side; a close sent right
    # after it removed the menu first in runs 51028835592/51033840579), then
    # the close. A separate ctl process costs about the debounce window, and the
    # anchor write just reset it.
    script_out=$(printf 'click-slot %s shift\nwait 2\nclose\n' "$src" | ctl script --keep-going 2>&1) || true
    echo "  placing script: $(tr '\n' ' ' <<<"$script_out" | cut -c1-160)"
    ctl wait 4
    if store_has "$FLUSH_FREQ" "$item"; then
        echo "  the close flushed $item"
        return 0
    fi
    # Diagnose before failing: reopen the pouch and read the store's mirror. If
    # the menu shows the item, the deposit reached the store and only the close
    # failed to write it; if not, the shift-click did not take.
    open_flush_pouch
    screen=$(ctl screen)
    if jq -e --arg item "$item" '[.slots[] | select(.slot >= 300 and .item == $item)] | length >= 1' <<<"$screen" >/dev/null; then
        fail "closing the pouch menu did not flush $item: the store holds it (the reopened menu shows it) but the disk does not (menu_closed has no store write): $(grep -A6 -F "f $(tr ' ' ',' <<<"$FLUSH_FREQ")" "$STORE" | cut -c1-90)"
    fi
    echo "  the deposit of $item did not reach the store: $(jq -c '[.slots[] | select(.slot >= 300 and .item != null) | {slot,item,count}]' <<<"$screen")"
    return 1
}
close_flushed=
for spec in "minecraft:emerald 321 minecraft:rabbit_foot" \
            "minecraft:magma_cream 322 minecraft:glow_ink_sac" \
            "minecraft:fire_charge 323 minecraft:prismarine_crystals"; do
    # shellcheck disable=SC2086
    close_flush_item $spec && { close_flushed=$spec; break; }
done
[ -n "$close_flushed" ] || fail "the debounce wrote every close-flush item before its close: the window was never proven"
ctl command "clear @s" >/dev/null

echo "== the tank store is flushed on world save too, and a crash keeps only the saved fluid =="
# The tank half of the flush (the coverage row above): the item store's flush
# is asserted; this leg asserts the same for tanks.dat. The tank store marks
# itself dirty when a tank's fluids merge into it (support.rs tick_tank ->
# sync_tank -> tanks_dirty) and flush_store calls save_tanks, so a world save
# writes it. A fresh non-uniform triple no other leg uses keeps the store empty,
# and two tanks on it share it.
TANK_FLUSH_FREQ="lime lime purple"
# tank_store_has FLUID AMOUNT: tanks.dat on disk holds it under TANK_FLUSH_FREQ.
tank_store_has() {
    grep -qE "^t ${TANK_FLUSH_FREQ// /,} $1 $2( |$)" "$TANKS"
}
ctl command "execute in minecraft:the_end run setblock 14 64 12 enderstorage:ender_tank"
ctl command "execute in minecraft:the_end run setblock 18 64 12 enderstorage:ender_tank"
ctl wait 10
# Stand beside each tank for its freq command (the readout requires access).
ctl command "execute in minecraft:the_end run tp @s 14.5 64 14.5" >/dev/null
ctl wait 4
say "enderstorage freq 14 64 12 $TANK_FLUSH_FREQ"
ctl wait 10
expect_info 14 64 12 "empty 0 mB"
ctl command "execute in minecraft:the_end run tp @s 18.5 64 14.5" >/dev/null
ctl wait 4
say "enderstorage freq 18 64 12 $TANK_FLUSH_FREQ"
ctl wait 10
expect_info 18 64 12 "empty 0 mB"
ctl command "execute in minecraft:the_end run tp @s 14.5 64 14.5" >/dev/null
ctl wait 4
ctl look-at-block 14 64 12 >/dev/null || fail "could not aim at 14,64,12"
ctl wait 4
ctl command "gamemode survival" >/dev/null
# tank_now: what the shared tank holds now (the block and the store agree after
# its tick); tank_saved: the last value known to be on the disk.
tank_now=0
tank_saved=0
# warm_tank_window: with the level frozen, merge one mB into the tank and step
# exactly one tick until a stepped tick WRITES: that write restarts the 20-tick
# debounce (support.rs save_store sets last_save = ticks), so the next 19
# stepped ticks cannot be a debounce write and the pour's own step is
# deterministic. Detection reads the tank line's VALUE, not the file's md5: the
# write can land between one step's md5 read and the next step's, which run
# 51358258833 did (the file reached 1021 with no md5 change seen and the window
# gave up at 25). The file can lag one merge behind the store at that write
# (run 51041694488), so its value is only the "a write happened" signal, never
# trusted as the store's value: the exact shell count is kept.
warm_tank_window() {
    local i file_before file_now day0 day1
    file_before=$(sed -n "s/^t ${TANK_FLUSH_FREQ// /,} minecraft:water \([0-9][0-9]*\).*/\1/p" "$TANKS" 2>/dev/null | tail -1)
    day0=$(ctl state | jq -r '.day_time // empty')
    for i in $(seq 1 25); do
        ctl command "execute in minecraft:the_end run data merge block 14 64 12 {fluids:[{Fluid:\"minecraft:water\",Amount:$((tank_now + 1))}]}"
        ctl command "tick step 1"
        tank_now=$((tank_now + 1))
        file_now=$(sed -n "s/^t ${TANK_FLUSH_FREQ// /,} minecraft:water \([0-9][0-9]*\).*/\1/p" "$TANKS" 2>/dev/null | tail -1)
        if [ "$file_now" != "$file_before" ]; then
            echo "  warm-up: the debounce wrote at step $i (tank now $tank_now, file ${file_now:-none})"
            return 0
        fi
    done
    day1=$(ctl state | jq -r '.day_time // empty')
    echo "  warm-up failed: tank_now=$tank_now, tanks.dat: $(grep '^t' "$TANKS" 2>/dev/null | tr '\n' ' '), day_time $day0 -> $day1" >&2
    fail "the debounce did not write within 25 warm-up steps: the window is not controllable"
}
# prepare_pour: give and select the water bucket with the level RUNNING, and
# assert the select. A frozen level does not apply inventory writes: in run
# 51003462187 the give answered given:1 but the next select read "no
# minecraft:water_bucket in the inventory" - the give lands on the next tick and
# none runs while frozen. The give also syncs to the client a tick late (the
# 0.2.0 finding), so it waits before the select. The hand is cleared and
# re-checked: after a pour the selected slot holds the empty bucket, and an
# unverified select poured nothing (run 51000514583 drained the tank instead).
prepare_pour() {
    ctl command "clear @s" >/dev/null
    ctl give minecraft:water_bucket 1
    ctl wait 2
    selected=$(ctl select minecraft:water_bucket)
    jq -e '.held.item == "minecraft:water_bucket"' <<<"$selected" >/dev/null \
        || fail "the water bucket is not in the held slot: $selected"
}
# pour_and_step: with the bucket already in the hand (prepare_pour), pour it and
# step one tick so the tank merges it; 0 when the debounce did not write it (the
# deterministic window), 1 when it did (the caller re-warms and retries).
pour_and_step() {
    reply=$(ctl interact 14 64 12)
    case "$reply" in
        *'"minecraft:water_bucket":-1'*) ;;
        *) fail "the bucket was not poured from the held stack: $reply" ;;
    esac
    ctl command "tick step 1"
    tank_now=$((tank_now + 1000))
    if tank_store_has minecraft:water $tank_now; then
        ctl save >/dev/null
        tank_saved=$tank_now
        return 1
    fi
    return 0
}
# The save flushes the tank. Frozen, the debounce cannot write the pour, and one
# stepped tick is the merge's own tick, so the save is the only writer the check
# below can see. The bucket is in the hand before the freeze (prepare_pour).
prepare_pour
ctl command "tick freeze"
warm_tank_window
tank_attempt=0
while :; do
    tank_attempt=$((tank_attempt + 1))
    [ "$tank_attempt" -le 4 ] || fail "the debounce window was missed 4 times: cannot prove the tank flush"
    pour_and_step && break
    # The debounce wrote the pour: the window was missed. The next bucket needs
    # a running level, then a fresh frozen window.
    ctl command "tick unfreeze" >/dev/null
    prepare_pour
    ctl command "tick freeze" >/dev/null
    warm_tank_window
done
ctl save >/dev/null
if [ "$SELFTEST" = tankflush ]; then
    # The named inversion (the hosted SELFTEST_NAME): the save is expected
    # NOT to have flushed the tank, so the run must FAIL here (it flushes).
    if tank_store_has minecraft:water $tank_now; then
        fail "(selftest: must fail) the world save flushed the tank to tanks.dat"
    fi
    fail "the world save did not flush the tank even under the selftest inversion"
fi
tank_store_has minecraft:water $tank_now || fail "the world save did not flush the tank to tanks.dat (world_saved has no tank write): $(grep '^t' "$TANKS" 2>/dev/null)"
tank_saved=$tank_now
echo "  tanks.dat after the save: $(grep "^t ${TANK_FLUSH_FREQ// /,}" "$TANKS")"
expect_info 14 64 12 "minecraft:water ${tank_saved} mB, ${tank_saved} mB in the store"
expect_info 18 64 12 "minecraft:water ${tank_saved} mB, ${tank_saved} mB in the store"
ctl command "tick unfreeze" >/dev/null
# The crash counterfactual: another bucket, poured after the save and before
# the kill, is merged but never written (the frozen window above), so the crash
# must lose it while the saved amount reads back. The pour is proven by the
# interact's own reply.
prepare_pour
ctl command "tick freeze"
warm_tank_window
tank_attempt=0
while :; do
    tank_attempt=$((tank_attempt + 1))
    [ "$tank_attempt" -le 4 ] || fail "the debounce window was missed 4 times: cannot prove the crash counterfactual"
    pour_and_step && break
    ctl command "tick unfreeze" >/dev/null
    prepare_pour
    ctl command "tick freeze" >/dev/null
    warm_tank_window
done
# The warm-up's last merge is already on the disk (its anchor write restarted the
# debounce), so the value a crash must keep is the disk's, not the earlier save's:
# run 51230250218 expected the save's 1001 but the anchor had written 1002. Read
# it before the kill (the file is untouched by SIGKILL); the second bucket below
# is in memory only, so the relaunch must read this value and never its own.
tank_saved=$(sed -n "s/^t ${TANK_FLUSH_FREQ// /,} minecraft:water \([0-9][0-9]*\).*/\1/p" "$TANKS" | tail -1)
tank_saved=${tank_saved:-0}
crash_game
launch
expect_info 14 64 12 "minecraft:water ${tank_saved} mB, ${tank_saved} mB in the store"
expect_info 18 64 12 "minecraft:water ${tank_saved} mB, ${tank_saved} mB in the store"
# The store lost the unsaved pour, so the exact shell count is the disk's again.
tank_now=$tank_saved
# The close half: a tank change made while the pouch menu is open is written by
# the menu's close, not by the debounce (the window is anchored by the iron
# deposit's own debounce write, as the item half does).
open_flush_pouch
iron_before=$(md5sum "$STORE" 2>/dev/null || echo none)
deposit minecraft:iron_ingot 2 324
debounce_written minecraft:iron_ingot "$iron_before" || fail "the debounce never wrote the iron anchor to the store file"
tank_close_flushed=
# Attempt 1 is exact: warm_tank_window resets the debounce with its observed
# write, the merge takes one stepped tick, and while frozen the close is the
# only writer the check can see.
ctl command "tick freeze" >/dev/null
warm_tank_window
tank_val=$((tank_saved + 1000))
ctl command "execute in minecraft:the_end run data merge block 14 64 12 {fluids:[{Fluid:\"minecraft:water\",Amount:$tank_val}]}"
ctl command "tick step 1"
if tank_store_has minecraft:water $tank_val; then
    echo "  the debounce wrote the tank at $tank_val mB before the close"
else
    ctl close
    ctl wait 2
    if tank_store_has minecraft:water $tank_val; then
        tank_close_flushed=$tank_val
        echo "  the close flushed the tank at $tank_val mB"
    fi
fi
ctl command "tick unfreeze" >/dev/null
# Attempt 2 (the hedge, only when the frozen close did not flush): the classic
# unfrozen sequence, merge, step, check, close, check, retried with a higher
# value when the debounce wins the race.
if [ -z "$tank_close_flushed" ]; then
    for _ in 1 2 3; do
        tank_val=$((tank_val + 1000))
        ctl command "execute in minecraft:the_end run data merge block 14 64 12 {fluids:[{Fluid:\"minecraft:water\",Amount:$tank_val}]}"
        ctl command "tick step 1"
        if tank_store_has minecraft:water $tank_val; then
            echo "  the debounce wrote the tank at $tank_val mB before the close: the window was missed; trying $((tank_val + 1000))"
            continue
        fi
        ctl close
        ctl wait 4
        if tank_store_has minecraft:water $tank_val; then
            echo "  the close flushed the tank at $tank_val mB"
            tank_close_flushed=$tank_val
            break
        fi
        fail "closing the pouch menu did not flush the tank store ($tank_val mB): the store holds it and the disk does not (menu_closed has no tank write): $(grep '^t' "$TANKS" 2>/dev/null)"
    done
fi
[ -n "$tank_close_flushed" ] || fail "the debounce wrote every tank close-flush value before its close: the window was never proven"
ctl command "clear @s" >/dev/null

echo "== item_storage_size=1 (default): quick-move in a 27-slot chest block menu and the last slot (326) round-trips =="
# The 54-slot chest leg's differential: the same shift-moves at the default
# size, where a chest's block menu is 27 slots (client slots 300-326) and the
# last menu slot is 326. A fresh chest on a fresh frequency (yellow, in no
# other leg) keeps the store empty, so every read is exact and slot 326 is
# empty (asserted); chest A at 0,64,0 stands on the End exit portal's column
# and was measured to read the win screen on an interact in an earlier run
# (0.2.16 notes), so it is not reused here. Phantom membrane and echo shard
# are in no other leg.
ctl command "clear @s" >/dev/null
ctl command "execute in minecraft:the_end run setblock 2 64 16 enderstorage:ender_chest"
ctl wait 10
say "enderstorage freq 2 64 16 yellow yellow yellow"
ctl wait 10
ctl command "execute in minecraft:the_end run tp @s 2.5 64 18.5" >/dev/null
ctl wait 4
open_menu 2 64 16 || fail "the 27-slot fresh chest did not open a container at the default item_storage_size"
state=$(ctl screen)
jq -e '[.slots[] | select(.slot >= 300)] | length == 27' <<<"$state" >/dev/null \
    || fail "the fresh chest's menu is not 27 slots at the default: $(jq -c '[.slots[] | select(.slot >= 300)] | length' <<<"$state")"
ctl give minecraft:phantom_membrane 6
ctl wait 4
state=$(ctl screen)
src_phan=$(jq -r '[.slots[] | select(.slot < 300 and .item == "minecraft:phantom_membrane")] | first | .slot // empty' <<<"$state")
[ -n "$src_phan" ] || fail "no phantom membrane in the player inventory of the fresh chest's 27-slot menu: $(jq -c '[.slots[] | select(.item != null)]' <<<"$state")"
ctl click-slot "$src_phan" shift
ctl wait 10
state=$(ctl screen)
menu_phan=$(jq -r '[.slots[] | select(.slot >= 300 and .item == "minecraft:phantom_membrane")] | first | .slot // empty' <<<"$state")
[ -n "$menu_phan" ] || fail "the chest shift-click did not move the phantom membrane into the 27-slot menu: $(jq -c '[.slots[] | select(.item != null)]' <<<"$state")"
[ "$menu_phan" -ge 300 ] && [ "$menu_phan" -le 326 ] || fail "the phantom membrane landed outside the 27-slot menu range: $menu_phan"
jq -e '[.slots[] | select(.slot < 300 and .item == "minecraft:phantom_membrane")] | length == 0' <<<"$state" >/dev/null \
    || fail "the chest shift-click left phantom membrane in the player inventory: $(jq -c '[.slots[] | select(.item == "minecraft:phantom_membrane")]' <<<"$state")"
echo "  chest quick-move at 27: phantom membrane from player slot $src_phan -> menu slot $menu_phan"
ctl close
ctl wait 6
has 2 64 16 minecraft:phantom_membrane 6
open_menu 2 64 16 || fail "the 27-slot fresh chest did not reopen"
state=$(ctl screen)
menu_phan=$(jq -r '[.slots[] | select(.slot >= 300 and .item == "minecraft:phantom_membrane")] | first | .slot // empty' <<<"$state")
[ -n "$menu_phan" ] || fail "phantom membrane not in the reopened 27-slot chest menu: $(jq -c '[.slots[] | select(.item != null)]' <<<"$state")"
ctl click-slot "$menu_phan" shift
ctl wait 10
state=$(ctl screen)
jq -e '[.slots[] | select(.slot >= 300 and .item == "minecraft:phantom_membrane")] | length == 0' <<<"$state" >/dev/null \
    || fail "the shift-click in the 27-slot chest menu did not move the phantom membrane out: $(jq -c '[.slots[] | select(.slot >= 300 and .item != null)]' <<<"$state")"
jq -e '[.slots[] | select(.slot < 300 and .item == "minecraft:phantom_membrane") | .count] | add // 0 | . == 6' <<<"$state" >/dev/null \
    || fail "the shift-click did not put the phantom membrane back in the player inventory: $(jq -c '[.slots[] | select(.item == "minecraft:phantom_membrane")]' <<<"$state")"
echo "  chest quick-move at 27 out: menu slot $menu_phan -> the player inventory (6 phantom membrane)"
ctl give minecraft:echo_shard 1
ctl wait 4
state=$(ctl screen)
src_echo=$(jq -r '[.slots[] | select(.slot < 300 and .item == "minecraft:echo_shard")] | first | .slot // empty' <<<"$state")
[ -n "$src_echo" ] || fail "no echo shard in the player inventory of the fresh chest's 27-slot menu: $(jq -c '[.slots[] | select(.item != null)]' <<<"$state")"
ctl click-slot "$src_echo"
ctl wait 4
state=$(ctl screen)
jq -e '[.slots[] | select(.slot == 326 and .item == null)] | length == 1' <<<"$state" >/dev/null \
    || fail "the last 27-slot menu slot (326) is not empty before the deposit: $(jq -c '[.slots[] | select(.slot == 326)]' <<<"$state")"
ctl click-slot 326
ctl wait 10
state=$(ctl screen)
echo "  last slot 326: $(jq -c '[.slots[] | select(.slot == 326)]' <<<"$state")"
jq -e '[.slots[] | select(.slot == 326 and .item == "minecraft:echo_shard" and .count == 1)] | length == 1' <<<"$state" >/dev/null \
    || fail "the deposit into the last 27-slot chest menu slot (326) did not land: $(jq -c '[.slots[] | select(.slot >= 300 and .item != null)]' <<<"$state")"
ctl close
ctl wait 6
has 2 64 16 minecraft:echo_shard 1
ctl command "clear @s" >/dev/null
ctl wait 4

echo "== item_storage_size=1 (default): the hopper reaches the last of the 27 slots (the differential) =="
# The 54-slot leg's differential: the same hopper/comparator run at the default
# size, where the last slot is 26 and the menu shows it at client slot 326.
hopper_comparator_leg 28 64 16 orange 27 hopper27

echo "== item_storage_size=1 (default): the chest's comparator at 27 slots, and the barrel control =="
# The 54-slot leg's differential: the same 27 full stacks in a 27-slot chest
# are all the slots, so the wire reads 15, not 8 - a wrong denominator fails
# one of the pair. The vanilla barrel with 27 full stacks reads 15 as the
# read-path control.
chest_comparator_leg -4 64 22 light_blue 27 27 15
# The same 27 half stacks in the 27-slot chest: floor(14 * 13.5/27) + 1 = 8
# (the 54-slot run read 4 for the same stacks, so the denominator is the size).
chest_comparator_leg -6 64 16 purple 27 27 8 32
# The 16-max item again at 27 slots: the same 27 x 8 ender pearls are the same
# 13.5 equivalents, so the wire reads 8 - the 54-slot pearl leg above read 4,
# and a fixed /64 denominator would read floor(14 * 27x8/64 / 27) + 1 = 2.
# The chest is made owned first, as the 54-slot pearl leg's is.
chest_comparator_leg 4 64 22 magenta 27 27 8 8 '' minecraft:ender_pearl 1
barrel_comparator_leg 0 64 22 27 15

echo "== a saved stack over its own max_stack is clamped by the chest's comparator =="
# The engine's fill ratio is clamped to 1.0 (machines/mod.rs signal():
# (total.min(1.0) * 14.0).floor() + 1): a mod can write a stack over its own
# max_stack through the block entity's saved items, and without the clamp 27
# slots of 20 ender pearls (a 16-max item: 27 x 1.25 = 33.75 equivalents over
# 27 slots) would read floor(14 * 1.25) + 1 = 18. The clamp pins it at 15.
# The named inversion (clamp) proves the assertion can fail.
chest_saved_items_leg -4 64 18 "black yellow black" 27 27 20 15 clamp
# The same-value differential: the same rig with legal 16-pearl stacks (one
# full equivalent per slot, the average exactly 1.0) also reads 15 - an
# over-full chest reads exactly like a legally full one, never above it.
chest_saved_items_leg 0 64 18 "yellow black yellow" 27 27 16 15
# The one-slot shape measured: one slot of 20 is 1.25 equivalents over 27
# slots (average 0.046), so the wire reads 1 - a single over-limit slot cannot
# reach 15; the clamp only bites once the average over the declared slots
# exceeds 1.0.
chest_saved_items_leg 4 64 18 "gray yellow gray" 27 1 20 1
# The menu frame for read-open: every one of the 27 slots shows the 20 the
# container kept after the merge.
ctl command "clear @s" >/dev/null
ctl command "execute in minecraft:the_end run tp @s -4.5 64 19.5" >/dev/null
ctl wait 4
open_menu -4 64 18 || fail "the over-limit chest did not open its menu"
state=$(ctl screen)
jq -e '[.slots[] | select(.slot >= 300 and .item == "minecraft:ender_pearl" and .count == 20)] | length == 27' <<<"$state" >/dev/null \
    || fail "the menu does not show 27 slots of 20 ender pearls: $(jq -c '[.slots[] | select(.slot >= 300 and .item != null)] | group_by(.count) | map({count: .[0].count, n: length})' <<<"$state")"
ctl screenshot "$SHOT_DIR/clamp-menu-pearls.png" || fail "the clamp-menu screenshot failed"
echo "  screenshot: $SHOT_DIR/clamp-menu-pearls.png (read-open by the agent, never committed)"
ctl close
ctl wait 4

echo "== the hopper's room limit counts the item's own max_stack (16, not 64) =="
# The same hopper path as the 54/27 legs above, but the destination slot is
# nearly full of a small-max item: 12 ender pearls + 8 pushed must stop slot 0
# at 16 (the item's max), and the four the slot cannot take go to the next
# empty one - a fixed 64 limit would put all 8 into slot 0. Dirt on the same
# rig is the differential: 12 + 8 fills one slot to 20.
hopper_room_leg -4 64 -8 "gray orange gray" minecraft:ender_pearl 16 hopperroom
hopper_room_leg 0 64 -8 "gray lime gray" minecraft:dirt 20 ''
# The chest menu of the pearl leg is the frame for read-open: slot 0 shows the
# 16 the parsed container read, slot 1 the 4 that did not fit. The hand is
# cleared first: a held dye or personal item claims the click (re-colour or
# assign) instead of opening the menu - measured in run 50636549149.
ctl command "clear @s" >/dev/null
ctl command "execute in minecraft:the_end run tp @s -2.5 64 -6.5" >/dev/null
ctl wait 4
open_menu -4 64 -8 || fail "the hopper room chest did not open its menu"
state=$(ctl screen)
jq -e '[.slots[] | select(.slot == 300 and .item == "minecraft:ender_pearl" and .count == 16)] | length == 1' <<<"$state" >/dev/null \
    || fail "the menu does not show 16 ender pearls in its first slot: $(jq -c '[.slots[] | select(.slot >= 300 and .item != null)]' <<<"$state")"
ctl screenshot "$SHOT_DIR/hopper-room-pearls.png" || fail "the hopper-room screenshot failed"
echo "  screenshot: $SHOT_DIR/hopper-room-pearls.png (read-open by the agent, never committed)"
ctl close
ctl wait 4

echo "== the hopper's room limit with a stack over its own limit (20 of a 16-max item) =="
# A hopper holding 20 of a 16-max item above an empty chest: slot 0 stops at 16
# (the item's max) and the 4 it cannot take spill into the next empty slot,
# because add_item walks every reachable slot - the hopper hands all 20 over,
# as vanilla does (the hopperroom leg above measured the same for its 4). Dirt
# (64-max) on the same rig merges all 20 into slot 0. The named inversion
# (hopperover) proves the assertion can fail.
hopper_room_leg -4 64 -8 "orange gray orange" minecraft:ender_pearl 16 hopperover 0 20
hopper_room_leg 0 64 -8 "lime gray lime" minecraft:dirt 20 '' 0 20
# The chest menu of the pearl leg is the frame for read-open: slot 0 shows the
# 16 the parsed container read, slot 1 the 4 that did not fit.
ctl command "clear @s" >/dev/null
ctl command "execute in minecraft:the_end run tp @s -2.5 64 -6.5" >/dev/null
ctl wait 4
open_menu -4 64 -8 || fail "the hopper over-limit chest did not open its menu"
state=$(ctl screen)
jq -e '[.slots[] | select(.slot == 300 and .item == "minecraft:ender_pearl" and .count == 16)] | length == 1' <<<"$state" >/dev/null \
    || fail "the menu does not show 16 ender pearls in its first slot: $(jq -c '[.slots[] | select(.slot >= 300 and .item != null)]' <<<"$state")"
jq -e '[.slots[] | select(.slot == 301 and .item == "minecraft:ender_pearl" and .count == 4)] | length == 1' <<<"$state" >/dev/null \
    || fail "the menu does not show 4 ender pearls in its second slot: $(jq -c '[.slots[] | select(.slot >= 300 and .item != null)]' <<<"$state")"
ctl screenshot "$SHOT_DIR/hopper-over-pearls.png" || fail "the hopper-over screenshot failed"
echo "  screenshot: $SHOT_DIR/hopper-over-pearls.png (read-open by the agent, never committed)"
ctl close
ctl wait 4

echo "== the hopper's room limit with a 1-max item (the ender pouch) =="
# The same helper with a 1-max item: 5 pushed from an empty hopper give one
# pouch per slot (0-4), never all 5 merged into slot 0 (a fixed 64 would).
# Dirt (64-max) on the same rig merges all 5 into slot 0 - the differential.
hopper_room_leg -4 64 -8 "magenta lime cyan" enderstorage:ender_pouch 1 pouchroom 0 5
hopper_room_leg 0 64 -8 "cyan magenta lime" minecraft:dirt 5 '' 0 5
# The chest menu of the pouch leg is the frame for read-open: slots 0-4 each
# show the one pouch the parsed container read.
ctl command "clear @s" >/dev/null
ctl command "execute in minecraft:the_end run tp @s -2.5 64 -6.5" >/dev/null
ctl wait 4
open_menu -4 64 -8 || fail "the pouch room chest did not open its menu"
state=$(ctl screen)
jq -e '[.slots[] | select(.slot >= 300 and .slot <= 304 and .item == "enderstorage:ender_pouch" and .count == 1)] | length == 5' <<<"$state" >/dev/null \
    || fail "the menu does not show one pouch in each of its first five slots: $(jq -c '[.slots[] | select(.slot >= 300 and .item != null)]' <<<"$state")"
ctl screenshot "$SHOT_DIR/hopper-room-pouch.png" || fail "the pouch-room screenshot failed"
echo "  screenshot: $SHOT_DIR/hopper-room-pouch.png (read-open by the agent, never committed)"
ctl close
ctl wait 4

echo "== the hopper's room limit counts a block item's own max_stack (64) =="
# The block items the port registers are copies of their template's item (the
# chest is the barrel's, the tank the cauldron's), and neither block declares a
# max_stack_size component, so both are 64-max - not the 1 a block-entity item
# might suggest (measured: mod_content.rs copies the template entry; the
# prepared items.json reads 64 for barrel and cauldron). The same helper fills
# slot 0 to exactly 64 and spills the rest; a 1-max block item would read 1 in
# slot 0 and fail. The tank item on the same rig is the second registered block
# item, and the named inversion (blockroom) proves the assertion can fail.
hopper_room_leg -4 64 -8 "white lime white" enderstorage:ender_chest 64 blockroom 60 8
hopper_room_leg 0 64 -8 "lime white lime" enderstorage:ender_tank 64 '' 60 8
# The chest menu of the chest-item leg is the frame for read-open: slot 0 shows
# the 64 the parsed container read, slot 1 the 4 that did not fit.
ctl command "clear @s" >/dev/null
ctl command "execute in minecraft:the_end run tp @s -2.5 64 -6.5" >/dev/null
ctl wait 4
open_menu -4 64 -8 || fail "the block-item room chest did not open its menu"
state=$(ctl screen)
jq -e '[.slots[] | select(.slot == 300 and .item == "enderstorage:ender_chest" and .count == 64)] | length == 1' <<<"$state" >/dev/null \
    || fail "the menu does not show 64 ender chest items in its first slot: $(jq -c '[.slots[] | select(.slot >= 300 and .item != null)]' <<<"$state")"
jq -e '[.slots[] | select(.slot == 301 and .item == "enderstorage:ender_chest" and .count == 4)] | length == 1' <<<"$state" >/dev/null \
    || fail "the menu does not show 4 ender chest items in its second slot: $(jq -c '[.slots[] | select(.slot >= 300 and .item != null)]' <<<"$state")"
ctl screenshot "$SHOT_DIR/hopper-room-block.png" || fail "the block-room screenshot failed"
echo "  screenshot: $SHOT_DIR/hopper-room-block.png (read-open by the agent, never committed)"
ctl close
ctl wait 4

echo "== item_storage_size=1 (default): quick-move at 27 slots and the last slot (326) round-trips =="
# The 54-slot leg's differential: the same quick-move and last-slot legs at the
# default size, where the menu is 27 slots (client slots 300-326) and quick-move
# targets 0..27 / 27..63. A leg that only worked for 54 would fail here.
ctl command "clear @s" >/dev/null
ctl give enderstorage:ender_pouch 1
ctl wait 4
ctl select enderstorage:ender_pouch
ctl wait 4
ctl command "execute in minecraft:the_end run tp @s 1.5 64 5.5 0 -90" >/dev/null
ctl wait 4
ctl use-item
ctl wait 8
state=$(ctl screen)
jq -e '[.slots[] | select(.slot >= 300)] | length == 27' <<<"$state" >/dev/null \
    || fail "the default pouch menu is not 27 slots: $(jq -c '[.slots[] | select(.slot >= 300)] | length' <<<"$state")"
ctl give minecraft:coal 3
ctl wait 4
state=$(ctl screen)
src_coal=$(jq -r '[.slots[] | select(.slot < 300 and .item == "minecraft:coal")] | first | .slot // empty' <<<"$state")
[ -n "$src_coal" ] || fail "no coal in the player inventory of the 27-slot pouch menu: $(jq -c '[.slots[] | select(.item != null)]' <<<"$state")"
ctl click-slot "$src_coal" shift
ctl wait 10
state=$(ctl screen)
menu_coal=$(jq -r '[.slots[] | select(.slot >= 300 and .item == "minecraft:coal")] | first | .slot // empty' <<<"$state")
[ -n "$menu_coal" ] || fail "the shift-click did not move the coal into the 27-slot menu: $(jq -c '[.slots[] | select(.item != null)]' <<<"$state")"
echo "  quick-move at 27: coal from player slot $src_coal -> menu slot $menu_coal"
ctl click-slot "$menu_coal" shift
ctl wait 10
state=$(ctl screen)
jq -e '[.slots[] | select(.slot >= 300 and .item == "minecraft:coal")] | length == 0' <<<"$state" >/dev/null \
    || fail "the shift-click in the 27-slot menu did not move the coal out: $(jq -c '[.slots[] | select(.slot >= 300 and .item != null)]' <<<"$state")"
jq -e '[.slots[] | select(.slot < 300 and .item == "minecraft:coal") | .count] | add // 0 | . == 3' <<<"$state" >/dev/null \
    || fail "the shift-click did not put the coal back in the player inventory: $(jq -c '[.slots[] | select(.item == "minecraft:coal")]' <<<"$state")"
ctl give minecraft:prismarine_shard 1
ctl wait 4
state=$(ctl screen)
src_shard=$(jq -r '[.slots[] | select(.slot < 300 and .item == "minecraft:prismarine_shard")] | first | .slot // empty' <<<"$state")
[ -n "$src_shard" ] || fail "no prismarine shard in the player inventory of the 27-slot pouch menu: $(jq -c '[.slots[] | select(.item != null)]' <<<"$state")"
ctl click-slot "$src_shard"
ctl wait 4
ctl click-slot 326
ctl wait 10
state=$(ctl screen)
echo "  last slot 326: $(jq -c '[.slots[] | select(.slot == 326)]' <<<"$state")"
jq -e '[.slots[] | select(.slot == 326 and .item == "minecraft:prismarine_shard" and .count == 1)] | length == 1' <<<"$state" >/dev/null \
    || fail "the deposit into the last 27-slot menu slot (326) did not land: $(jq -c '[.slots[] | select(.slot >= 300 and .item != null)]' <<<"$state")"
ctl close
ctl wait 4
has 0 64 0 minecraft:prismarine_shard 1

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

echo "== the chest lid swings while its container is open (gap 5 remainder) =="
# The lid used to be a step from the block's `open` state, and that state never
# flipped for a mod block (the engine's opener counter matches vanilla
# barrel/lid/shulker names only). `mod_container_viewers` is the mod container's
# own opener count, so the port sets `open` from it as a barrel does, and the
# renderer swings the lid a tenth per client tick off the frame's animation
# clock through vanilla's cubic (upstream's TileEnderChest keeps the same
# ChestLidController and sends a block event). A panorama is the world pass
# without the container screen, so the frames are taken while the menu is
# genuinely open; the parsed block state is the corroboration.
ctl command "gamemode creative" >/dev/null
ctl command "clear @s" >/dev/null
ctl wait 4
ctl command "execute in minecraft:the_end run setblock 32 64 6 enderstorage:ender_chest"
ctl wait 6
say "enderstorage freq 32 64 6 blue blue blue"
ctl wait 10
ctl command "execute in minecraft:the_end run tp @s 32.5 64 10.5" >/dev/null
ctl wait 6
ctl look-at-block 32 64 6 south >/dev/null || fail "could not aim at 32,64,6"
ctl wait 6
pano() { ctl panorama "$SHOT_DIR/$1.png" --size 1024 --format cube || fail "the $1 panorama failed"; }
tealbox() { python3 "$PORT/tools/shot_bands.py" "$SHOT_DIR/$1_north.png" tealbox; }
pano lid-closed
ctl interact 32 64 6
pano lid-early
ctl wait 6
pano lid-open
state=$(ctl block 32 64 6 | jq -r '.state')
echo "  state(32,64,6) while its menu is open: $state"
case "$state" in *open=true*) ;; *) fail "the container's opener did not set the chest open: $state" ;; esac
ctl close
ctl wait 15
pano lid-closed2
state=$(ctl block 32 64 6 | jq -r '.state')
echo "  state(32,64,6) after the menu closed: $state"
case "$state" in *open=false*) ;; *) fail "the closed container did not clear the chest's open state: $state" ;; esac
read -r c_closed w_closed h_closed <<<"$(tealbox lid-closed)"
read -r c_early w_early h_early <<<"$(tealbox lid-early)"
read -r c_open w_open h_open <<<"$(tealbox lid-open)"
read -r c_again w_again h_again <<<"$(tealbox lid-closed2)"
echo "  lid teal: closed n=$c_closed h=$h_closed | early n=$c_early h=$h_early | open n=$c_open h=$h_open | closed again n=$c_again h=$h_again"
if [ "$SELFTEST" = lid ]; then
    # The named inversion (the hosted SELFTEST_NAME): the open frame is
    # expected to be no taller than the closed one, so the run must FAIL here.
    [ "$h_open" -le "$h_closed" ] || fail "(selftest: must fail) the open lid frame is taller than the closed one (closed h=$h_closed open h=$h_open)"
else
    [ "$c_closed" -ge 500 ] || fail "the closed chest drew no teal pixels in its panorama face ($c_closed)"
    [ "$h_open" -gt "$h_closed" ] || fail "the lid did not rise while open (closed h=$h_closed open h=$h_open)"
    [ "$c_open" -gt "$c_closed" ] || fail "the lid's drawn area did not grow while open (closed n=$c_closed open n=$c_open)"
    # The panorama capture outlasts the 10-tick swing (measured: the early
    # frame already reads the settled angle), so the early frame corroborates
    # the rise but cannot order it; the gradual step is `runtime::lid_step`'s
    # unit test and `LidAnim`'s frame-clock test.
    [ "$c_early" -le "$c_open" ] || fail "the early frame drew more than the settled open one (early n=$c_early open n=$c_open)"
fi
[ "$c_again" -le $((c_closed + 300)) ] && [ "$c_again" -ge $((c_closed - 300)) ] || fail "the lid did not return to its closed frame after the menu closed (closed n=$c_closed again n=$c_again)"
[ "$h_again" -le "$h_closed" ] || fail "the closed-again frame is taller than the first closed one (h=$h_again vs $h_closed)"

echo "PASS: same-frequency chests shared 27 slots, a different frequency stayed isolated, the 27-slot menu opened, a dye click set a band and consumed the dye, re-colouring committed to the old frequency, a broken chest dropped its frequency without spilling, an item placed a chest on the blue store, a vanilla barrel never shared, the pouch opened the white store's 5 diamonds, a pouch deposit of 3 gold read back in the white chest, a ctl drag over two empty pouch slots stayed conserved with no split into the second slot (blocked(ctl-quick-craft-drag) re-gated at c666da0: the exact press-slot outcome is not stable across pins), a blue pouch showed the 3 emeralds and no diamonds, sneak-use bound a pouch to the blue chest, a water bucket filled the shared tank (1000 mB on both white tanks, blue empty, nothing poured) and an empty bucket drained it back, a tank placed from an item on a stocked frequency kept the shared 4,000 mB on both tanks, a stack of eight empty buckets drained one bucket and kept the other seven (and a vanilla cauldron did the same), a diamond made a chest personal (one diamond consumed, owner in its info) with its own store on the same colours, an owned-bound pouch listed the owned store's iron while a public pouch on the same colours did not, the owned pouch's menu title named its owner while the same-coloured public pouch's title stayed plain, two owned tanks shared the owned 4,000 mB while the public white tank kept its own, a sneaking diamond click detached to colours-only and returned the diamond, a broken owned chest dropped an owned item whose placement at a fresh position restored the owner and its iron store (the public chest holding no iron), the registered config defaulted anarchyMode=false and a pouch bind kept another player's owner until the file was flipped to true on disk, after which the bind was colours-only (the chest keeping its owner), a middle-click pick-block of that chest carried its frequency as-is before the flip and colours-only after it, a ctrl pick-block carried the same component as the plain pick in both modes (full at the default, colours-only under anarchy, and the chest placed from the anarchy ctrl-picked item stayed colours-only, following the component), and breaking that owned chest dropped it colours-only plus one diamond (plus one emerald, no diamond, once personalItem was flipped to emerald), after personalItem was flipped to minecraft:emerald on disk a diamond click assigned and consumed nothing while an emerald click assigned (owner in info, exactly one emerald consumed) and a sneaking emerald click detached returning exactly one emerald (info colours-only, public store visible again), the default item_storage_size control parsed 27 slots, flipping the file to item_storage_size=2 and relaunching gave a fresh chest parsing exactly 54 slots with a 4-copper round-trip and a 54-slot menu, flipping it to 0 and relaunching gave a fresh chest parsing exactly 9 slots with a 2-lapis round-trip and a 9-slot menu, both store files survived a relaunch, and with an invalid personalItem on disk a diamond click still assigned (owner in info, exactly one diamond consumed) while an emerald click consumed nothing, the chest menu title was the block's own name at the default frequency and cyan / cyan / cyan after a re-colour on the same 27-slot vanilla menu, the pouch menu title was the plain item name at the default frequency and blue / blue / blue for the blue pouch, the owned chest's menu title named its owner while the same-coloured public chest's title stayed plain, and a hopper above pushed 3 gold into a chest while a comparator beside read it powered and a hopper below pulled the gold back out (comparator unpowered), the chest renderer drew the whole chest from its block entity (the frequency's three wool bands in their colours: the blue chest's frame carried blue band pixels, none on the white chest or the vanilla ender chest), its lid turned with the open state (the chest's teal standing out from the closed frame's) and a re-colour reached the client copy (the bands turned red), and the tank renderer drew its frequency's wool rings around the cauldron body (blue on the blue tank, none on the white tank or the vanilla cauldron) and its fluid level from the declared fluids compound (no water pixels while empty, and more as it filled to 16,000 mB), the tank's redstone control ejected its 4,000 mB into an adjacent tank while a lever powered it and kept it while the lever was off, the same bucket fill stayed in an unpowered tank and was ejected by a powered one, and the dial (a sneaking empty-hand click, sub-hit 4 being blocked) inverted the pressure so the lever ejected nothing until it was flipped back, and a comparator beside the tank read 0 unpowered while it was empty and 4, 8 then 15 on the wire at 4,000, 8,000 and 16,000 mB (a vanilla cauldron's comparator read 1 and 3 as the differential), and the chest lid swung taller while its container was open (the opener count set the block's parsed open state true, then false after it closed) and came back to its closed frame, and the pouch menu followed the declared item_storage_size (54 slots at =2 with a 2-quartz deposit reading back in the white chest, 9 slots at =0, 27 at the default control), and quick-move at the 54-slot pouch menu carried a stack from the player inventory into a menu slot and back (the closed chest reading it back, the last slot 353 round-tripping, an empty-slot shift-click moving nothing), with the 27-slot default running the same legs at its last slot (326), and quick-move in the chest's own 54-slot block menu carried a stack from the player inventory into the menu and back (the closed chest reading it back, its last slot 353 round-tripping), with the 27-slot default chest menu running the same legs at its last slot (326), and a hopper above a 54-slot chest filled its fifty-fourth slot (53, the menu showing the stack at 353) while a comparator beside read it powered and a hopper below pulled everything back out (the comparator unpowered, the gold in the lower hopper), with the 27-slot run doing the same at its last slot (26, menu 326), and the chest comparator carried the exact analog value on the wire (8 at 27 full stacks in the 54-slot chest, 15 for the same 27 stacks in the 27-slot chest, 0 while empty), with a vanilla barrel of 27 full stacks reading 15 as the read-path control, and a fractional stack counted count/max_stack on the same wire (27 half stacks read 4 in the 54-slot chest against the 27 full stacks' 8, and 8 in the 27-slot chest), and a 16-max item was counted by its own max_stack (27 stacks of 8 ender pearls read the same 4 in the 54-slot chest and 8 in the 27-slot chest, where a fixed 64 denominator would read 1 and 2), and at the 9-slot declaration 9 full stacks read 15 while 4 read 7, and a hopper above a chest of 12 ender pearls pushed its 8 in but slot 0 stopped at the item's 16 max (the remaining 4 in the next slot), where 12 + 8 dirt filled one slot to 20), and the store was written to disk by the debounce, at once by save-all and by the pouch menu's close, and a SIGKILL inside the debounce window kept the flushed deposits while the unflushed one was lost, and the tank store was flushed by the save and by the pouch menu's close too (after the SIGKILL both tanks read the saved ${tank_saved} mB back while the bucket poured after the save was lost, and a tank change made while the menu was open was written when it closed)"
exit 0
