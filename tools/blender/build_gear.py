"""Build every stage instrument and prop and export GLBs into assets/band/gear/.

Run from the repository root:
    /Applications/Blender.app/Contents/MacOS/Blender -b --python tools/blender/build_gear.py [-- guitar bass keys drums amps mic]

Each GLB keeps Godot character space (origin on the floor under the performer, +Y up, performer faces +Z). amps.glb and
mic.glb use stage (world) coordinates, positions are listed in layout.json. Preview renders go to assets/band/gear/preview/.
The performers' own meshes come from build_performers.py; this script only makes the instruments.
"""
import importlib
import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import bpy

import kit_gear as K
from kit_gear import OUT, V, Vector, Matrix

BUILDERS = {
    "guitar": ("gear_guitar", "build_guitar"),
    "bass": ("gear_bass", "build_bass"),
    "keys": ("gear_keys", "build_keys"),
    "drums": ("gear_drums", "build_drums"),
    "amps": ("gear_amps", "build_amps"),
    "mic": ("gear_amps", "build_mic"),
}
ROLE_OF = {"guitar": "guitar", "bass": "bass", "keys": "keys", "drums": "drummer"}
TINT = {"guitar": (0.33, 0.82, 0.93), "bass": (0.72, 0.66, 1.0), "keys": (1.0, 0.69, 0.91), "drums": (0.98, 0.76, 0.45),
        "amps": (0.30, 0.26, 0.55), "mic": (0.30, 0.26, 0.55)}


def shots_for(name):
    if name in ("amps", "mic"):
        return [("front", V(0, 1.4, 6.5), V(0, 0.6, 0), 40), ("three", V(5.0, 2.6, 5.0), V(0, 0.6, 0), 40)]
    if name == "drums":
        return [("front", V(0.0, 1.5, 3.4), V(0.0, 0.7, 0.2), 45), ("three", V(2.2, 1.9, 2.8), V(0.0, 0.6, 0.2), 45),
                ("top", V(0.0, 3.4, 1.2), V(0.0, 0.6, 0.2), 45), ("back", V(-1.8, 1.4, -2.9), V(0.0, 0.6, 0.2), 45)]
    if name == "keys":
        return [("front", V(0.0, 1.4, 2.6), V(0.0, 0.8, 0.3), 45), ("three", V(1.7, 1.6, 2.0), V(0.0, 0.8, 0.3), 45),
                ("top", V(0.0, 2.6, 1.2), V(0.0, 0.8, 0.3), 45)]
    return [("front", V(0.2, 1.2, 2.6), V(0.25, 1.0, 0.1), 45), ("three", V(1.6, 1.4, 2.1), V(0.25, 1.0, 0.1), 45),
            ("side", V(2.4, 1.1, 0.4), V(0.25, 1.0, 0.1), 45), ("close", V(0.7, 1.15, 1.1), V(0.15, 0.98, 0.15), 50),
            ("face", V(0.25, 1.0, 5.0), V(0.25, 1.0, 0.0), 85), ("back", V(0.9, 1.3, -2.4), V(0.1, 1.0, 0.0), 45),
            ("head", V(0.95, 1.45, 0.9), V(0.65, 1.12, 0.17), 60)]


def build_one(name, preview=True):
    K.reset_scene()
    mod_name, fn_name = BUILDERS[name]
    mod = importlib.import_module(mod_name)
    importlib.reload(mod)
    mats = K.make_materials(paint=TINT[name])
    result = getattr(mod, fn_name)()
    objs = result if isinstance(result, list) else [result]
    built = [g.build(mats) for g in objs]
    tris = sum(K.tri_count(o) for o in built)
    K.export_glb(built, OUT / f"{name}.glb")
    if preview:
        if name in ROLE_OF:
            K.add_reference(ROLE_OF[name])
        K.render_preview(shots_for(name), name, floor=name not in ("amps", "mic") or True)
    print(f"GEAR {name}: {tris} tris")
    return tris


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    names = argv or ["guitar", "bass", "keys", "drums", "amps", "mic"]
    OUT.mkdir(parents=True, exist_ok=True)
    for name in names:
        build_one(name)


main()
