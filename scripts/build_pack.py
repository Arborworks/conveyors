"""Builds the Conveyors resource pack: textures drawn here (no outside art; CC0, like the pack's JSON), models,
blockstates and item definitions. Writes the pack folder (pack/, committed) and a reproducible zip.

    python3 -I scripts/build_pack.py OUT.zip

What the pack does (the mod works without it; vanilla clients without the pack see plain buttons and crafters):
  * the 3 x 4 x 2 floor-button states the mod uses as belts (crimson / warped / polished blackstone button,
    face=floor, facing = the way items move, powered true or false) get an animated, flat belt model;
  * the crafter state crafting=true (never found at rest in vanilla) gets the inserter model;
  * the four items get their own icons (item_model).
Blockstate files only name those variants; the game falls back to its own files for every other state.
Format numbers (pack.mcmeta) are those of 26.3, resource pack 97.
"""
import json
import os
import shutil
import sys
import zipfile

from PIL import Image

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "pack")
TIERS = {   # name: (stand-in block, rail, base, base2, chevron, chevron-shadow, pixels moved per frame)
    "amber": ("crimson_button", (96, 60, 20), (176, 122, 40), (160, 108, 34), (255, 206, 90), (120, 80, 24), 1),
    "crimson": ("warped_button", (80, 20, 28), (150, 40, 45), (136, 34, 40), (255, 120, 110), (96, 24, 30), 2),
    "cobalt": ("polished_blackstone_button", (20, 36, 84), (40, 82, 172), (34, 72, 156), (140, 196, 255), (22, 48, 110), 3),
}
YROT = {"north": 0, "east": 90, "south": 180, "west": 270}


def belt_frame(tier, offset):
    """16x16 tile, the arrows point up (north) and sit `offset` pixels further down."""
    _, rail, base, base2, chev, shadow, _ = TIERS[tier]
    im = Image.new("RGBA", (16, 16))
    px = im.load()
    for y in range(16):
        for x in range(16):
            if x in (0, 15):
                px[x, y] = rail + (255,)
            elif x in (1, 14):
                px[x, y] = tuple(min(255, c + 24) for c in rail) + (255,)
            else:
                px[x, y] = (base if (y // 2 + x // 8) % 2 == 0 else base2) + (255,)
    for period in (0, 8):                                  # two chevrons per tile
        for r in range(4):
            for dx in (0, 1):
                for sx in (7 - r - dx + 1, 8 + r + dx - 1):
                    y = (period + r + offset) % 16
                    if 2 <= sx <= 13:
                        px[sx, y] = chev + (255,)
                        px[sx, (y + 1) % 16] = shadow + (255,) if px[sx, (y + 1) % 16][:3] in (base, base2) else px[sx, (y + 1) % 16]
    return im


def belt_strip(tier):
    step = TIERS[tier][6]
    frames = [belt_frame(tier, (i * step) % 16) for i in range(16)]
    strip = Image.new("RGBA", (16, 16 * 16))
    for i, f in enumerate(frames):
        strip.paste(f, (0, i * 16))
    return strip, frames[0]


def icon_belt(tier):
    """A small perspective icon: a belt strip running up-right with arrows."""
    _, rail, base, base2, chev, shadow, _ = TIERS[tier]
    im = Image.new("RGBA", (16, 16), (0, 0, 0, 0))
    px = im.load()
    for i in range(16):                       # the strip, 6 px wide, running along the diagonal
        for w in range(-3, 4):
            x, y = i, 15 - i + w
            if 0 <= y < 16:
                px[x, y] = (rail if abs(w) == 3 else (base if (i // 2) % 2 == 0 else base2)) + (255,)
    for i in (3, 8, 13):                      # chevrons
        for w in (-1, 0, 1):
            x, y = i - abs(w), 15 - i + w
            if 0 <= x < 16 and 0 <= y < 16:
                px[x, y] = chev + (255,)
    return im


def icon_inserter():
    im = Image.new("RGBA", (16, 16), (0, 0, 0, 0))
    px = im.load()
    steel, dark, accent, light = (140, 140, 150), (60, 60, 72), (232, 160, 40), (206, 206, 216)
    for x in range(2, 14):
        for y in range(12, 15):
            px[x, y] = dark + (255,)
    for y in range(5, 12):
        for x in (7, 8):
            px[x, y] = steel + (255,)
    for x in range(3, 13):
        px[x, 4] = light + (255,)
        px[x, 5] = steel + (255,)
    for y in range(5, 9):
        px[3, y] = accent + (255,)
        px[12, y] = accent + (255,)
    return im


def inserter_texture():
    """4 colour fields of 8x8: steel, dark, accent, light (the model's uv points into them)."""
    im = Image.new("RGBA", (16, 16))
    px = im.load()
    fields = {(0, 0): (140, 140, 150), (1, 0): (62, 62, 74), (0, 1): (232, 160, 40), (1, 1): (206, 206, 216)}
    for (fx, fy), col in fields.items():
        for y in range(8):
            for x in range(8):
                shade = 10 if (x + y) % 5 == 0 else 0
                px[fx * 8 + x, fy * 8 + y] = tuple(min(255, c + shade) for c in col) + (255,)
    return im


def box(frm, to, tex, uv, faces=("north", "east", "south", "west", "up", "down")):
    return {"from": frm, "to": to, "faces": {f: {"uv": uv, "texture": tex} for f in faces}}


def write(path, data):
    full = os.path.join(ROOT, path)
    os.makedirs(os.path.dirname(full), exist_ok=True)
    if isinstance(data, Image.Image):
        data.save(full, optimize=False)
    elif isinstance(data, (dict, list)):
        with open(full, "w") as f:
            json.dump(data, f, indent=2, sort_keys=False)
            f.write("\n")
    else:
        with open(full, "w") as f:
            f.write(data)


def main():
    out = sys.argv[1]
    shutil.rmtree(ROOT, ignore_errors=True)
    write("pack.mcmeta", {"pack": {"description": "Conveyors: belts and inserters for Arbor (CC0)", "min_format": 97, "max_format": 97}})
    write("README.txt", "Conveyors resource pack. Textures and models drawn by scripts/build_pack.py; CC0 (public domain).\n")
    for tier, (block, *_rest) in TIERS.items():
        strip, still = belt_strip(tier)
        write(f"assets/conveyors/textures/block/belt_{tier}.png", strip)
        write(f"assets/conveyors/textures/block/belt_{tier}.png.mcmeta", {"animation": {"frametime": 1, "interpolate": False}})
        write(f"assets/conveyors/textures/item/belt_{tier}.png", icon_belt(tier))
        # a flat belt: 16 x 16 x 1 pixels, the top animated, a thin darker skirt on the sides
        write(f"assets/conveyors/models/block/belt_{tier}.json", {
            "textures": {"belt": f"conveyors:block/belt_{tier}", "particle": f"conveyors:block/belt_{tier}"},
            "elements": [{
                "from": [0, 0, 0], "to": [16, 1, 16],
                "faces": {
                    "up": {"uv": [0, 0, 16, 16], "texture": "#belt"},
                    "north": {"uv": [0, 0, 16, 1], "texture": "#belt"}, "south": {"uv": [0, 0, 16, 1], "texture": "#belt"},
                    "east": {"uv": [0, 0, 16, 1], "texture": "#belt"}, "west": {"uv": [0, 0, 16, 1], "texture": "#belt"},
                },
            }],
        })
        write(f"assets/conveyors/models/item/belt_{tier}.json", {"parent": "minecraft:item/generated", "textures": {"layer0": f"conveyors:item/belt_{tier}"}})
        write(f"assets/conveyors/items/belt_{tier}.json", {"model": {"type": "minecraft:model", "model": f"conveyors:item/belt_{tier}"}})
        variants = {}
        for facing, y in YROT.items():
            for powered in ("false", "true"):
                v = {"model": f"conveyors:block/belt_{tier}"}
                if y:
                    v["y"] = y
                variants[f"face=floor,facing={facing},powered={powered}"] = v
        write(f"assets/minecraft/blockstates/{block}.json", {"variants": variants})
    # inserter: base plate, pillar, an arm along the way items move (north = the way), a front claw in amber
    write("assets/conveyors/textures/block/inserter.png", inserter_texture())
    S, D, A, L = [0, 0, 8, 8], [8, 0, 16, 8], [0, 8, 8, 16], [8, 8, 16, 16]
    write("assets/conveyors/models/block/inserter.json", {
        "textures": {"t": "conveyors:block/inserter", "particle": "conveyors:block/inserter"},
        "elements": [
            box([0, 0, 0], [16, 3, 16], "#t", D),
            box([1, 3, 1], [15, 4, 15], "#t", S),
            box([6, 4, 6], [10, 11, 10], "#t", S),
            box([7, 10, 1], [9, 12, 15], "#t", L),
            box([5, 6, 0], [11, 13, 3], "#t", A),
            box([5, 6, 13], [11, 12, 16], "#t", D),
            box([2, 3, 7], [4, 5, 9], "#t", A, ("up", "north", "south", "east", "west")),
        ],
    })
    write("assets/conveyors/textures/item/inserter.png", icon_inserter())
    write("assets/conveyors/models/item/inserter.json", {"parent": "minecraft:item/generated", "textures": {"layer0": "conveyors:item/inserter"}})
    write("assets/conveyors/items/inserter.json", {"model": {"type": "minecraft:model", "model": "conveyors:item/inserter"}})
    variants = {}
    for orient, y in YROT.items():
        for trig in ("false", "true"):
            v = {"model": "conveyors:block/inserter"}
            if y:
                v["y"] = y
            variants[f"crafting=true,orientation={orient}_up,triggered={trig}"] = v
    write("assets/minecraft/blockstates/crafter.json", {"variants": variants})

    names = []
    for base, _dirs, files in os.walk(ROOT):
        for f in files:
            names.append(os.path.relpath(os.path.join(base, f), ROOT))
    with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as z:
        for n in sorted(names):
            info = zipfile.ZipInfo(n.replace(os.sep, "/"), date_time=(1980, 2, 1, 0, 0, 0))
            info.compress_type = zipfile.ZIP_DEFLATED
            with open(os.path.join(ROOT, n), "rb") as fh:
                z.writestr(info, fh.read())
    print("pack: %d files -> %s" % (len(names), out))


main()
