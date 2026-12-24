#!/usr/bin/env bash
# Unmodded control for EnderStorage: the same Nightly (CONTROL_GAME, exported by
# hosted workflow env (gh-slice.sh)) without this package must refuse every mod id. The
# modded legs prove the ids come from the package, not from vanilla.
#
# SELFTEST=1 inverts the expectation (the control must accept the ids), so the
# run ends FAIL + EXIT:1 — proof the refusal assertion can fail.
set -euo pipefail
export LC_ALL=C

CLONE=/home/adlf/Desktop/all_the_mods_10_rust_rewrite
PORT=$CLONE/ports/enderstorage
GAME=${CONTROL_GAME:-${GAME:-}}
CTL=${CTL:-$CLONE/ports/_shared/bin/horizon-11cd443/horizon-ctl}
RES=${RES:-${HORIZON_RES:-/home/adlf/Desktop/horizon/.local/horizon-client/26.3}}
SOCK=${SOCK:-/tmp/opencode/enderstorage-control.sock}
SELFTEST=${SELFTEST:-0}
WORLD=EnderStorageControl
KEEP=${KEEP:-0}

[ -n "$GAME" ] && [ -x "$GAME" ] || { echo "FAIL: CONTROL_GAME is not executable: ${GAME:-unset} (run hosted workflow env (gh-slice.sh) enderstorage)" >&2; echo "EXIT:1"; exit 1; }
[ -x "$CTL" ] || { echo "FAIL: missing horizon-ctl: $CTL" >&2; echo "EXIT:1"; exit 1; }
[ -d "$RES/assets" ] || { echo "FAIL: missing prepared resources: $RES" >&2; echo "EXIT:1"; exit 1; }

SCRATCH=$(mktemp -d "${E2E_TMP:-/tmp/opencode}/enderstorage-control-home.XXXXXX")
export HORIZON_HOME=$SCRATCH/game
export HORIZON_LAUNCHER_HOME=$SCRATCH/launcher
export XDG_DATA_HOME=$SCRATCH/data
export XDG_CONFIG_HOME=$SCRATCH/config
export HORIZON_NO_AUDIO=1
mkdir -p "$(dirname "$SOCK")" "$XDG_CONFIG_HOME"
rm -f "$SOCK"

ctl() { "$CTL" --socket "$SOCK" "$@"; }
fail() { echo "FAIL: $*" >&2; ctl logs --lines 40 >&2 || true; exit 1; }
cleanup() {
    local rc=$?
    ctl quit >/dev/null 2>&1 || true
    sleep 1
    [ "$KEEP" = 1 ] || rm -rf "$SCRATCH" 2>/dev/null || true
    echo "EXIT:$rc"
    return $rc
}
trap cleanup EXIT

echo "== control launch (unmodded CONTROL_GAME) =="
echo "  GAME=$GAME"
cd "$SCRATCH"
"$CTL" --socket "$SOCK" launch --game "$GAME" --world "$WORLD" --seed 20261105 \
    --creative --offscreen --wait --resources "$RES" >/dev/null
ctl wait-ready 120
ctl wait 40
[ "$(ctl state | jq -r '.screen')" = "playing" ] || fail "the control game is not playing after launch"

ctl command "gamemode creative @s" >/dev/null
ctl command "difficulty peaceful" >/dev/null
ctl command "kill @e[type=!player]" >/dev/null
ctl fill -2 63 -2 6 63 6 minecraft:stone >/dev/null
ctl fill -2 64 -2 6 66 6 minecraft:air >/dev/null
ctl tp 0 64 3 >/dev/null
ctl wait 20

echo "== setblock enderstorage:ender_chest (must be refused) =="
reply=$(ctl command "setblock 2 64 0 enderstorage:ender_chest" 2>&1 || true)
echo "  reply: $reply"
reply_tank=$(ctl command "setblock 4 64 0 enderstorage:ender_tank" 2>&1 || true)
echo "  reply: $reply_tank"
ctl wait 10
block_chest=$(ctl block 2 64 0 | jq -r '.block // .name // empty')
block_tank=$(ctl block 4 64 0 | jq -r '.block // .name // empty')
echo "  block at 2,64,0: $block_chest"
echo "  block at 4,64,0: $block_tank"

echo "== give enderstorage:ender_chest (must be refused) =="
give_reply=$(ctl give enderstorage:ender_chest 1 2>&1 || true)
echo "  give reply: $give_reply"
ctl wait 10
inv_chests=$(ctl inventory | jq '[ (.hotbar // [])[], (.main // [])[] | select(. != null and .item == "enderstorage:ender_chest") ] | length')
echo "  enderstorage:ender_chest items in inventory: $inv_chests"

echo "== give enderstorage:ender_pouch (must be refused) =="
give_reply_pouch=$(ctl give enderstorage:ender_pouch 1 2>&1 || true)
echo "  give reply: $give_reply_pouch"
ctl wait 10
inv_pouches=$(ctl inventory | jq '[ (.hotbar // [])[], (.main // [])[] | select(. != null and .item == "enderstorage:ender_pouch") ] | length')
echo "  enderstorage:ender_pouch items in inventory: $inv_pouches"

unknown_seen=no
case "$reply $reply_tank" in
    *Unknown*|*unknown*) unknown_seen=yes ;;
esac
echo "  unknown-id wording seen in replies: $unknown_seen"

if [ "$SELFTEST" = 1 ]; then
    # Inverted expectation: the control must accept the ids. It must not.
    [ "$block_chest" = "enderstorage:ender_chest" ] \
        || fail "SELFTEST: expected the unmodded control to accept enderstorage:ender_chest, got block='$block_chest'"
    fail "SELFTEST: the control unexpectedly accepted the mod id"
fi

case "$block_chest" in
    enderstorage:*) fail "the unmodded control accepted enderstorage:ender_chest (block=$block_chest)" ;;
esac
case "$block_tank" in
    enderstorage:*) fail "the unmodded control accepted enderstorage:ender_tank (block=$block_tank)" ;;
esac
[ "$inv_chests" = "0" ] || fail "the unmodded control gave enderstorage:ender_chest x$inv_chests"
[ "$inv_pouches" = "0" ] || fail "the unmodded control gave enderstorage:ender_pouch x$inv_pouches"
case "$give_reply_pouch" in
    *unknown*|*Unknown*) ;;
    *) fail "the unmodded control's pouch give reply does not refuse the id: $give_reply_pouch" ;;
esac
[ "$unknown_seen" = "yes" ] || fail "no Unknown wording in the setblock replies: $reply / $reply_tank"

echo "PASS: the unmodded control game refused enderstorage:ender_chest, enderstorage:ender_tank and enderstorage:ender_pouch (block=$block_chest / $block_tank, inventory chests=$inv_chests, pouches=$inv_pouches, Unknown wording=$unknown_seen)"
exit 0
