#!/usr/bin/env python3
"""Craft a carried EnderStorage recipe in a real crafting table (gap 6).

Called by tools/e2e.sh as
``craft_check.py SOCK CTL SELFTEST SHOT_DIR RECIPE`` with RECIPE one of
``ender_chest``, ``ender_tank``, ``ender_pouch`` or ``recolour`` -- the port's own carried
``data/enderstorage/recipe/<RECIPE>.json`` files (the jar's
``enderstorage:create_recipe`` carried as vanilla ``minecraft:crafting_shaped``), plus the
jar's ``recolour_ender_*.json`` (`enderstorage:recolour_recipe`) behaviour through
ee172b7's ``prepare_item_craft_result`` hook:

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
   For ``recolour``: the three carried recolour families (chest, tank, pouch),
   each with a wrong-pattern control (dye beside/below instead of above),
   asserting the crafted item's ``enderstorage:frequency`` component carries
   the new colour while the other two stay; ``SELFTEST=craftrecolour`` inverts
   the result and component assertions.
   For ``recolourmix``: multi-dye same-column mixing through the same hook --
   a blue,white,white ender chest in the bottom-middle cell with red and yellow
   dye in the two cells above it in the left column mixes to orange,white,white
   in the crafted item's component, while two identical red dyes in that column
   read an empty result (upstream ``merge == colour -> null``);
   ``SELFTEST=craftrecolourmix`` inverts the result and component assertions.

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

# The jar's `recolour_ender_*.json` (`enderstorage:recolour_recipe`) behaviour,
# implemented through ee172b7's `prepare_item_craft_result` hook. One
# frequency-carrying ender item in the middle cell and dyes strictly above it
# (left / middle / right column = left / middle / right colour band); the
# crafted item carries the new frequency in its `enderstorage:frequency`
# component.
RECOLOUR = [
    {
        "id": "enderstorage:ender_chest",
        "start": "red,white,white",
        "dyes": [("minecraft:blue_dye", GRID["tm"])],
        "want": "red,blue,white",
        "wrong": [("minecraft:blue_dye", GRID["ml"])],
        "wrong_label": "blue dye beside the chest instead of above it",
    },
    {
        "id": "enderstorage:ender_tank",
        "start": "orange,white,white",
        "dyes": [("minecraft:green_dye", GRID["tl"])],
        "want": "green,white,white",
        "wrong": [("minecraft:green_dye", GRID["mr"])],
        "wrong_label": "green dye beside the tank instead of above it",
    },
    {
        "id": "enderstorage:ender_pouch",
        "start": "white,white,blue",
        "dyes": [("minecraft:red_dye", GRID["tr"])],
        "want": "white,white,red",
        "wrong": [("minecraft:red_dye", GRID["bm"])],
        "wrong_label": "red dye below the pouch instead of above it",
    },
]
ENDER_IDS = {case["id"] for case in RECOLOUR}


def main_recolour(sock, ctl_bin, selftest, shot_dir, failures, run, only=None):
    """Craft a carried recolour family and assert its frequency component."""
    invert = selftest == "craftrecolour"
    x, y, z = TABLE

    def wait(ticks=4):
        run("wait", str(ticks))

    def slots():
        screen = run("screen")
        if "slots" not in screen:
            raise SystemExit(f"no menu is open: {screen}")
        return screen["slots"]

    def inventory():
        return run("inventory")

    def find(item):
        for slot in slots():
            if slot.get("item") == item:
                return slot["slot"]
        raise SystemExit(f"missing {item} in the inventory: "
                         f"{json.dumps([s for s in slots() if s.get('item')])}")

    def place_single(item, target):
        # Every recolour input is given as a single item (including the
        # max-stack-1 pouch), so a plain left-click moves the whole stack.
        slot = find(item)
        run("click-slot", str(slot))
        wait(1)
        run("click-slot", str(target))
        wait(1)

    def result_slot():
        stack = [s for s in slots() if s["slot"] == RESULT]
        return stack[0] if stack and stack[0].get("item") else None

    def grid_contents():
        return [s for s in slots() if 100 <= s["slot"] <= 108 and s.get("item")]

    def setup(case, dyes):
        """A fresh table, one frequency-carrying ender item and the dye(s), menu open."""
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
        run("give", case["id"], "1")
        for item, _target in dyes:
            run("give", item, "1")
        wait(4)
        run("select", case["id"])
        wait(3)
        run("chat", "/enderstorage freq held " + case["start"].replace(",", " "))
        wait(4)
        inv = inventory()
        held = [s for s in inv.get("hotbar", []) if s.get("item") == case["id"]]
        if not held or case["start"] not in (held[0].get("components") or ""):
            raise SystemExit(f"the input {case['id']} did not take {case['start']}: {json.dumps(held)}")
        try:
            run("look-at-block", str(x), str(y), str(z))
        except SystemExit:
            pass
        opened = run("interact", str(x), str(y), str(z))
        wait(5)
        screen = run("screen")
        if "slots" not in screen:
            raise SystemExit(f"the crafting table did not open: interact {opened}, screen {screen}")
        place_single(case["id"], GRID["mm"])
        for item, target in dyes:
            place_single(item, target)
        print(f"  recolour grid ({name}): {json.dumps(grid_contents())}")

    for case in RECOLOUR:
        if only and case["id"].split(":")[1] != only:
            continue
        name = case["id"].split(":")[1]
        # 1. Wrong pattern: the same dye(s) beside/below the ender item, never above it.
        setup(case, case["wrong"])
        wrong = result_slot()
        print(f"  recolour control ({name}, {case['wrong_label']}): {json.dumps(wrong)}")
        run("screenshot", f"{shot_dir}/craft-recolour-{name}-wrong-pattern.png")
        if wrong is not None:
            failures.append(f"the wrong recolour pattern crafted {json.dumps(wrong)} for {name}")

        # 2. Exact pattern: dyes above the ender item replace that band.
        setup(case, case["dyes"])
        got = result_slot()
        print(f"  recolour recipe ({name}, {case['start']} + "
              f"{','.join(item for item, _ in case['dyes'])}): {json.dumps(got)}")
        run("screenshot", f"{shot_dir}/craft-recolour-{name}-result.png")
        if invert:
            if got is not None:
                failures.append(f"(selftest: must fail) the crafting table read {json.dumps(got)} "
                                f"for the carried recolour recipe of {name}")
        elif not got or got.get("item") != case["id"] or got.get("count") != 1:
            print(f"    grid: {json.dumps(grid_contents())}", file=sys.stderr)
            failures.append(f"the carried recolour recipe of {name} read {json.dumps(got)}, "
                            f"expected 1 {case['id']}")

        # 3. Take the result and assert the crafted item's frequency component.
        if not failures or invert:
            run("click-slot", str(RESULT))
            wait(3)
            run("click-slot", "0")
            wait(4)
            inv = inventory()
            counts = inv.get("counts", {})
            # The crafted result has the same id as the input ender item, so
            # exactly one of that id must remain (the crafted item), and every
            # dye must be consumed.
            left = {"ender input (expect 1 = the crafted item)": counts.get(case["id"], 0)}
            for item, _target in case["dyes"]:
                left[item] = counts.get(item, 0)
            grid_left = grid_contents()
            crafted = [s for s in inv.get("hotbar", [])
                       if s.get("item") == case["id"] and case["want"] in (s.get("components") or "")]
            print(f"  recolour inventory ({name}): crafted components "
                  f"{json.dumps([s.get('components') for s in crafted])}; "
                  f"ingredients left: {json.dumps(left)}; grid after taking: {json.dumps(grid_left)}")
            run("screenshot", f"{shot_dir}/craft-recolour-{name}-inventory.png")
            if invert:
                if crafted:
                    failures.append(f"(selftest: must fail) the crafted {name} carried {case['want']}")
            else:
                if len(crafted) != 1:
                    failures.append(f"the crafted {name} did not carry {case['want']}: "
                                    f"{json.dumps([s for s in inventory().get('hotbar', []) if s.get('item') == case['id']])}")
                if counts.get(case["id"], 0) != 1 or any(
                    counts.get(item, 0) != 0 for item, _ in case["dyes"]
                ):
                    failures.append(f"the recolour recipe of {name} did not consume every ingredient: {json.dumps(left)}")
                if grid_left:
                    failures.append(f"the grid still holds {json.dumps(grid_left)} after the recolour craft")

        try:
            run("close")
        except SystemExit:
            pass
        wait(2)
        run("command", f"execute in minecraft:the_end run setblock {x} {y} {z} minecraft:air")
        run("command", f"execute in minecraft:the_end run tp @s {x - 1.5} {y} {z + 0.5}")
        wait(2)
    if not failures:
        print("recolour craft PASS: recolour_ender_chest, recolour_ender_tank and recolour_ender_pouch "
              "each replaced the dye column's colour band in a real crafting table, consumed the "
              "input and dyes, and kept the other two colours, with a wrong-pattern control each")


def main_recolour_mix(sock, ctl_bin, selftest, shot_dir, failures, run):
    """Multi-dye same-column mixing through prepare_item_craft_result.

    A blue,white,white ender chest in the bottom-middle cell with red and
    yellow dye in the two cells above it in the left column (left of the
    chest) mixes to orange on the left band: the result slot 200 carries
    enderstorage:frequency = orange,white,white. Two identical red dyes in
    that column merge to the same colour, which upstream refuses
    (merge == colour -> null), so the result slot reads empty.
    """
    invert = selftest == "craftrecolourmix"
    x, y, z = TABLE
    chest_cell = GRID["bm"]
    dye_cells = [GRID["tl"], GRID["ml"]]

    def wait(ticks=4):
        run("wait", str(ticks))

    def slots():
        screen = run("screen")
        if "slots" not in screen:
            raise SystemExit(f"no menu is open: {screen}")
        return screen["slots"]

    def inventory():
        return run("inventory")

    def find(item):
        for slot in slots():
            if slot.get("item") == item:
                return slot["slot"]
        raise SystemExit(f"missing {item} in the inventory: "
                         f"{json.dumps([s for s in slots() if s.get('item')])}")

    def place_one(item, target):
        # Right-click places exactly one item from the stack; the leftover
        # (if any) goes back to its source slot.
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

    def setup(dyes):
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
        run("give", "enderstorage:ender_chest", "1")
        for item, _target in dyes:
            run("give", item, "1")
        wait(4)
        run("select", "enderstorage:ender_chest")
        wait(3)
        run("chat", "/enderstorage freq held blue white white")
        wait(4)
        inv = inventory()
        held = [s for s in inv.get("hotbar", []) if s.get("item") == "enderstorage:ender_chest"]
        if not held or "blue,white,white" not in (held[0].get("components") or ""):
            raise SystemExit(f"the input ender_chest did not take blue,white,white: {json.dumps(held)}")
        try:
            run("look-at-block", str(x), str(y), str(z))
        except SystemExit:
            pass
        opened = run("interact", str(x), str(y), str(z))
        wait(5)
        screen = run("screen")
        if "slots" not in screen:
            raise SystemExit(f"the crafting table did not open: interact {opened}, screen {screen}")
        place_one("enderstorage:ender_chest", chest_cell)
        for item, target in dyes:
            place_one(item, target)
        print(f"  recolourmix grid: {json.dumps(grid_contents())}")

    # 1. Control: two identical red dyes in the left column above the chest
    #    merge to red (merge == colour), which the recipe refuses: empty result.
    setup([("minecraft:red_dye", dye_cells[0]), ("minecraft:red_dye", dye_cells[1])])
    control = result_slot()
    print(f"  recolourmix control (two identical red dyes in one column): {json.dumps(control)}")
    run("screenshot", f"{shot_dir}/craft-recolourmix-control.png")
    if control is not None:
        failures.append(f"two identical red dyes in one column crafted {json.dumps(control)}; "
                        f"the merge == colour refusal did not hold")

    # 2. Red + yellow in the left column mix to orange: the result carries
    #    enderstorage:frequency = orange,white,white.
    setup([("minecraft:red_dye", dye_cells[0]), ("minecraft:yellow_dye", dye_cells[1])])
    got = result_slot()
    print(f"  recolourmix recipe (blue,white,white + red_dye + yellow_dye): {json.dumps(got)}")
    run("screenshot", f"{shot_dir}/craft-recolourmix-result.png")
    if invert:
        if got is not None:
            failures.append(f"(selftest: must fail) the crafting table read {json.dumps(got)} "
                            f"for the multi-dye recolour mix")
    elif (not got or got.get("item") != "enderstorage:ender_chest" or got.get("count") != 1
          or "orange,white,white" not in (got.get("components") or "")):
        print(f"    grid: {json.dumps(grid_contents())}", file=sys.stderr)
        failures.append(f"the multi-dye recolour mix read {json.dumps(got)}, "
                        f"expected 1 enderstorage:ender_chest carrying orange,white,white")

    # 3. Take the result and assert the crafted item's component, the consumed
    #    dyes and the emptied grid.
    if not failures or invert:
        run("click-slot", str(RESULT))
        wait(3)
        run("click-slot", "0")
        wait(4)
        inv = inventory()
        counts = inv.get("counts", {})
        crafted = [s for s in inv.get("hotbar", [])
                   if s.get("item") == "enderstorage:ender_chest"
                   and "orange,white,white" in (s.get("components") or "")]
        left = {
            "ender input (expect 1 = the crafted item)": counts.get("enderstorage:ender_chest", 0),
            "minecraft:red_dye": counts.get("minecraft:red_dye", 0),
            "minecraft:yellow_dye": counts.get("minecraft:yellow_dye", 0),
        }
        grid_left = grid_contents()
        print(f"  recolourmix inventory: crafted components "
              f"{json.dumps([s.get('components') for s in crafted])}; "
              f"ingredients left: {json.dumps(left)}; grid after taking: {json.dumps(grid_left)}")
        run("screenshot", f"{shot_dir}/craft-recolourmix-inventory.png")
        if invert:
            if crafted:
                failures.append("(selftest: must fail) the crafted ender_chest carried orange,white,white")
        else:
            if len(crafted) != 1:
                failures.append(f"the crafted ender_chest did not carry orange,white,white: "
                                f"{json.dumps([s for s in inv.get('hotbar', []) if s.get('item') == 'enderstorage:ender_chest'])}")
            if counts.get("enderstorage:ender_chest", 0) != 1 or any(
                counts.get(item, 0) != 0 for item in ("minecraft:red_dye", "minecraft:yellow_dye")
            ):
                failures.append(f"the multi-dye recolour mix did not consume every ingredient: {json.dumps(left)}")
            if grid_left:
                failures.append(f"the grid still holds {json.dumps(grid_left)} after the multi-dye craft")

    try:
        run("close")
    except SystemExit:
        pass
    wait(2)
    run("command", f"execute in minecraft:the_end run setblock {x} {y} {z} minecraft:air")
    run("command", f"execute in minecraft:the_end run tp @s {x - 1.5} {y} {z + 0.5}")
    wait(2)
    if not failures:
        print("recolourmix craft PASS: red and yellow dye in the left column above a blue,white,white "
              "ender chest mixed to orange,white,white on the crafted item's enderstorage:frequency "
              "component, consuming both dyes and the input, while two identical red dyes in that "
              "column read an empty result")


def main():
    sock, ctl_bin, selftest, shot_dir, name = sys.argv[1], sys.argv[2], sys.argv[3], sys.argv[4], sys.argv[5]
    failures = []

    def run(*args):
        out = subprocess.run([ctl_bin, "--socket", sock, *args], text=True, capture_output=True)
        if out.returncode != 0:
            raise SystemExit(f"ctl {' '.join(args)} exited {out.returncode}: {out.stdout}{out.stderr}")
        try:
            return json.loads(out.stdout)
        except json.JSONDecodeError as error:
            raise SystemExit(f"ctl {' '.join(args)}: not JSON ({error}): {out.stdout}{out.stderr}")

    if name == "recolour":
        only = sys.argv[6] if len(sys.argv) > 6 else None
        main_recolour(sock, ctl_bin, selftest, shot_dir, failures, run, only)
        if failures:
            for failure in failures:
                print(f"FAIL: {failure}", file=sys.stderr)
            raise SystemExit(1)
        return

    if name == "recolourmix":
        main_recolour_mix(sock, ctl_bin, selftest, shot_dir, failures, run)
        if failures:
            for failure in failures:
                print(f"FAIL: {failure}", file=sys.stderr)
            raise SystemExit(1)
        return

    spec = RECIPES[name]
    want, invert = spec["result"], selftest == spec["invert"]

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
