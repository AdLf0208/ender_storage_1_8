#!/usr/bin/env python3
"""Craft a carried EnderStorage recipe in a real crafting table (gap 6).

Called by tools/e2e.sh as
``craft_check.py SOCK CTL SELFTEST SHOT_DIR RECIPE`` with RECIPE one of
``ender_chest``, ``ender_tank`` or ``ender_pouch`` -- the port's own carried
``data/enderstorage/recipe/<RECIPE>.json`` files (the jar's
``enderstorage:create_recipe`` carried as vanilla ``minecraft:crafting_shaped``):

    ender_chest  BWB    B = blaze rod x4     W = #minecraft:wool (white wool)
                 OCO    O = obsidian x2     C = chest
                 BPB    P = ender pearl
    ender_tank   BWB    the same pattern with a cauldron in the middle
                 OCO
                 BPB
    ender_pouch  BLB    B = blaze powder x4  L = leather x3
                 LPL    P = ender pearl      W = #minecraft:wool
                 BWB

The crafting table menu through ``ctl screen`` is the measured one (the
dialect prover uses the same): crafting grid 100-108 row-major, result 200.

Asserts, and each can fail:

1. the wrong-pattern control -- the same nine items with two of them swapped --
   reads an empty result slot (the differential: the read path does not just
   report "something" for any nine ingredients);
2. the exact pattern reads the recipe's result id and count in the result slot;
3. taking the result puts exactly that one item in the hotbar, empties the
   grid and consumes every one of the nine ingredients (exactly the needed
   counts were given, so any leftover fails);
4. for the pouch: the crafted item is the working item, not just a registry
   entry -- selecting it and using it in air opens its server-built menu with
   the store's 27 slots in the parsed ``ctl screen`` reply;
5. ``SELFTEST=craft`` (chest), ``crafttank`` (tank) or ``craftpouch`` (pouch)
   flips that recipe's result assertion, so the inverted hosted leg must exit 1;
   ``craftpouch`` also flips assertion 4, so the one run proves both pouch
   assertions are fail-capable.

Frames: one screenshot of the crafting table menu with the result in it and
one of the wrong pattern's empty result (plus the pouch menu for the pouch),
written to SHOT_DIR for the agent to read open against the parsed assertions.
The agent deletes them after the verdict; they are never committed.
"""
import json
import subprocess
import sys

GRID = {
    "tl": 100, "tm": 101, "tr": 102,
    "ml": 103, "mm": 104, "mr": 105,
    "bl": 106, "bm": 107, "br": 108,
}
RESULT = 200
TABLE = (2, 100, 12)
PLATFORM = (-2, 99, 8, 8, 99, 16)  # x1 y1 z1 x2 y2 z2, so every probe tp stays on it

# The jar's patterns over the 26.3 vanilla ingredients the carried files use.
RECIPES = {
    "ender_chest": {
        "result": "enderstorage:ender_chest",
        "pattern": [
            ("minecraft:blaze_rod", GRID["tl"]),
            ("minecraft:white_wool", GRID["tm"]),
            ("minecraft:blaze_rod", GRID["tr"]),
            ("minecraft:obsidian", GRID["ml"]),
            ("minecraft:chest", GRID["mm"]),
            ("minecraft:obsidian", GRID["mr"]),
            ("minecraft:blaze_rod", GRID["bl"]),
            ("minecraft:ender_pearl", GRID["bm"]),
            ("minecraft:blaze_rod", GRID["br"]),
        ],
        # The same nine items, one pair out of place: the chest at the
        # left-middle cell and an obsidian where the chest belongs.
        "wrong": [
            ("minecraft:blaze_rod", GRID["tl"]),
            ("minecraft:white_wool", GRID["tm"]),
            ("minecraft:blaze_rod", GRID["tr"]),
            ("minecraft:chest", GRID["ml"]),
            ("minecraft:obsidian", GRID["mm"]),
            ("minecraft:obsidian", GRID["mr"]),
            ("minecraft:blaze_rod", GRID["bl"]),
            ("minecraft:ender_pearl", GRID["bm"]),
            ("minecraft:blaze_rod", GRID["br"]),
        ],
        "wrong_label": "chest and obsidian swapped",
        "invert": "craft",
        "menu": False,
    },
    "ender_tank": {
        "result": "enderstorage:ender_tank",
        "pattern": [
            ("minecraft:blaze_rod", GRID["tl"]),
            ("minecraft:white_wool", GRID["tm"]),
            ("minecraft:blaze_rod", GRID["tr"]),
            ("minecraft:obsidian", GRID["ml"]),
            ("minecraft:cauldron", GRID["mm"]),
            ("minecraft:obsidian", GRID["mr"]),
            ("minecraft:blaze_rod", GRID["bl"]),
            ("minecraft:ender_pearl", GRID["bm"]),
            ("minecraft:blaze_rod", GRID["br"]),
        ],
        "wrong": [
            ("minecraft:blaze_rod", GRID["tl"]),
            ("minecraft:white_wool", GRID["tm"]),
            ("minecraft:blaze_rod", GRID["tr"]),
            ("minecraft:cauldron", GRID["ml"]),
            ("minecraft:obsidian", GRID["mm"]),
            ("minecraft:obsidian", GRID["mr"]),
            ("minecraft:blaze_rod", GRID["bl"]),
            ("minecraft:ender_pearl", GRID["bm"]),
            ("minecraft:blaze_rod", GRID["br"]),
        ],
        "wrong_label": "cauldron and obsidian swapped",
        "invert": "crafttank",
        "menu": False,
    },
    "ender_pouch": {
        "result": "enderstorage:ender_pouch",
        "pattern": [
            ("minecraft:blaze_powder", GRID["tl"]),
            ("minecraft:leather", GRID["tm"]),
            ("minecraft:blaze_powder", GRID["tr"]),
            ("minecraft:leather", GRID["ml"]),
            ("minecraft:ender_pearl", GRID["mm"]),
            ("minecraft:leather", GRID["mr"]),
            ("minecraft:blaze_powder", GRID["bl"]),
            ("minecraft:white_wool", GRID["bm"]),
            ("minecraft:blaze_powder", GRID["br"]),
        ],
        "wrong": [
            ("minecraft:blaze_powder", GRID["tl"]),
            ("minecraft:leather", GRID["tm"]),
            ("minecraft:blaze_powder", GRID["tr"]),
            ("minecraft:ender_pearl", GRID["ml"]),
            ("minecraft:leather", GRID["mm"]),
            ("minecraft:leather", GRID["mr"]),
            ("minecraft:blaze_powder", GRID["bl"]),
            ("minecraft:white_wool", GRID["bm"]),
            ("minecraft:blaze_powder", GRID["br"]),
        ],
        "wrong_label": "leather and ender pearl swapped",
        "invert": "craftpouch",
        "menu": True,
    },
}


def main():
    sock, ctl_bin, selftest, shot_dir, name = sys.argv[1], sys.argv[2], sys.argv[3], sys.argv[4], sys.argv[5]
    spec = RECIPES[name]
    want, invert = spec["result"], selftest == spec["invert"]
    failures = []

    def run(*args):
        out = subprocess.run([ctl_bin, "--socket", sock, *args], text=True, capture_output=True)
        if out.returncode != 0:
            raise SystemExit(f"ctl {' '.join(args)} exited {out.returncode}: {out.stdout}{out.stderr}")
        try:
            return json.loads(out.stdout)
        except json.JSONDecodeError as error:
            raise SystemExit(f"ctl {' '.join(args)}: not JSON ({error}): {out.stdout}{out.stderr}")

    def wait(ticks=4):
        run("wait", str(ticks))

    def slots():
        screen = run("screen")
        if "slots" not in screen:
            raise SystemExit(f"no menu is open: {screen}")
        return screen["slots"]

    def inventory_counts():
        return run("inventory").get("counts", {})

    def find(item):
        for slot in slots():
            if slot.get("item") == item:
                return slot["slot"]
        raise SystemExit(f"missing {item} in the inventory: "
                         f"{json.dumps([s for s in slots() if s.get('item')])}")

    def place(item, target):
        slot = find(item)
        run("click-slot", str(slot))
        wait(1)
        run("click-slot", str(target), "right")
        wait(1)
        run("click-slot", str(slot))
        wait(1)

    def result_slot():
        stack = [s for s in slots() if s["slot"] == RESULT]
        return stack[0] if stack and stack[0].get("item") else None

    def grid_contents():
        return [s for s in slots() if 100 <= s["slot"] <= 108 and s.get("item")]

    x, y, z = TABLE

    def setup(placements):
        """A fresh table, exactly the needed ingredients, the menu open."""
        try:
            run("close")
        except SystemExit:
            pass
        wait(2)
        run("command", f"execute in minecraft:the_end run fill {' '.join(map(str, PLATFORM))} minecraft:stone")
        run("command", f"execute in minecraft:the_end run setblock {x} {y} {z} minecraft:air")
        run("command", f"execute in minecraft:the_end run setblock {x} {y} {z} minecraft:crafting_table")
        run("command", f"execute in minecraft:the_end run tp @s {x - 1.5} {y} {z + 0.5}")
        wait(4)
        run("command", "gamemode creative @s")
        run("command", "clear @s")
        counts = {}
        for item, _target in placements:
            counts[item] = counts.get(item, 0) + 1
        for item, count in counts.items():
            run("give", item, str(count))
        wait(4)
        try:
            run("look-at-block", str(x), str(y), str(z))
        except SystemExit:
            pass
        opened = run("interact", str(x), str(y), str(z))
        wait(5)
        screen = run("screen")
        if "slots" not in screen:
            raise SystemExit(f"the crafting table did not open: interact {opened}, screen {screen}")
        for item, target in placements:
            place(item, target)

    # 1. The wrong-pattern control first: it leaves the inventory clearable
    #    before the product craft below, whose result stays in the hotbar for
    #    the caller's place/menu leg.
    setup(spec["wrong"])
    wrong = result_slot()
    print(f"  control ({spec['wrong_label']}): {json.dumps(wrong)}")
    run("screenshot", f"{shot_dir}/craft-{name}-wrong-pattern.png")
    if wrong is not None:
        failures.append(f"the wrong pattern crafted {json.dumps(wrong)}; the result read is not discriminating")

    # 2. The carried recipe's exact pattern.
    setup(spec["pattern"])
    got = result_slot()
    print(f"  recipe {name}.json: crafting_shaped -> {json.dumps(got)}")
    run("screenshot", f"{shot_dir}/craft-{name}-result.png")
    if invert:
        # The named inversion: the correct pattern is expected to read
        # nothing, so a real result must FAIL the run.
        if got is not None:
            failures.append(f"(selftest: must fail) the crafting table read {json.dumps(got)} "
                            f"for the carried {name} recipe")
    elif not got or got.get("item") != want or got.get("count") != 1:
        print(f"    grid: {json.dumps(grid_contents())}", file=sys.stderr)
        failures.append(f"the carried recipe read {json.dumps(got)}, expected 1 {want}")

    # 3. Take it (also under the inversion, so assertion 4 can run): the result
    #    onto the cursor, then into hotbar slot 0. Taking the result consumes
    #    the grid.
    if not failures or invert:
        run("click-slot", str(RESULT))
        wait(3)
        run("click-slot", "0")
        wait(4)
        counts = inventory_counts()
        made = counts.get(want, 0)
        left = {item: counts.get(item, 0) for item, _ in spec["pattern"]}
        grid_left = grid_contents()
        print(f"  inventory: {made} {want}; ingredients left: {json.dumps(left)}; "
              f"grid after taking: {json.dumps(grid_left)}")
        if made != 1:
            failures.append(f"the crafted item reached the inventory as {made}, not 1")
        if any(left.values()):
            failures.append(f"the recipe did not consume every ingredient: {json.dumps(left)}")
        if grid_left:
            failures.append(f"the grid still holds {json.dumps(grid_left)} after the craft")

        # 4. The pouch is the working item: its server-built menu opens from
        #    the crafted stack with the store's 27 slots.
        if spec["menu"]:
            try:
                run("close")
            except SystemExit:
                pass
            wait(2)
            # Aim at the sky first: `ctl use-item` right-clicks the crosshair
            # target, and a block would open its menu instead of the pouch's.
            run("command", f"execute in minecraft:the_end run tp @s {x - 1.5} {y} {z + 0.5} 0 -90")
            wait(4)
            run("select", want)
            wait(4)
            run("use-item")
            wait(6)
            screen = run("screen")
            listed = [s for s in screen.get("slots", []) if s["slot"] >= 300]
            title = "".join(part.get("text", "") for part in screen.get("title", []))
            print(f"  pouch menu: screen={json.dumps(screen.get('screen'))} title={json.dumps(title)} "
                  f"slots={len(listed)}")
            run("screenshot", f"{shot_dir}/craft-{name}-menu.png")
            if invert:
                if screen.get("screen") == "container" and len(listed) == 27:
                    failures.append("(selftest: must fail) the crafted pouch opened its 27-slot menu")
            elif screen.get("screen") != "container" or len(listed) != 27:
                failures.append(f"the crafted pouch did not open a 27-slot menu: "
                                f"{json.dumps({k: screen.get(k) for k in ('screen',)})} slots={len(listed)}")
            try:
                run("close")
            except SystemExit:
                pass
            wait(2)

    try:
        run("close")
    except SystemExit:
        pass
    wait(2)
    run("command", f"execute in minecraft:the_end run setblock {x} {y} {z} minecraft:air")
    run("command", f"execute in minecraft:the_end run tp @s {x - 1.5} {y} {z + 0.5}")
    wait(2)
    if failures:
        for failure in failures:
            print(f"FAIL: {failure}", file=sys.stderr)
        raise SystemExit(1)
    print(f"craft PASS: the carried {name} recipe crafted 1 {want} in a real crafting table, "
          f"consuming all nine ingredients, and the wrong pattern read an empty result"
          + (", and the first 27 slots of the pouch menu it opened are the store's" if spec["menu"] else ""))


if __name__ == "__main__":
    main()
