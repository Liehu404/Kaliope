"""Build the four stage performers as skinned, smooth-shaded Blender meshes and export GLB.

Usage (from the repository root):
    /Applications/Blender.app/Contents/MacOS/Blender -b --python tools/blender/build_performers.py
    /Applications/Blender.app/Contents/MacOS/Blender -b --python tools/blender/build_performers.py -- guitar   # one role

Reads tools/blender/rig.json (godot --headless --script res://tools/rig/dump_spec.gd) so the bone positions come
from the same table the game's skeleton is built from. Writes assets/band/figures/<role>.glb and, for review,
assets/band/figures/preview/<role>_*.png.

The figure is a slim designer-toy mannequin: faceless egg head, tapered limbs with soft cross sections,
short sleeves, trousers, sneakers. Roles differ by hair, hat and accessories. All materials are named, not coloured:
the game replaces them with its own shaders.
"""
import json
import math
import sys
from pathlib import Path

import bpy
import bmesh
from mathutils import Vector, Matrix

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(Path(__file__).resolve().parent))
import kit_figure as kf  # noqa: E402
from kit_figure import V, smoothstep, MATERIALS, MAT_INDEX  # noqa: E402

OUT = ROOT / "assets/band/figures"
RIG = json.loads((ROOT / "tools/blender/rig.json").read_text())


# ---------------------------------------------------------------------------------------------
# skeleton in character space
# ---------------------------------------------------------------------------------------------

def joints_for(role):
    hips_y = RIG["roles"][role]["hips_y"]
    out = {}
    for b in RIG["bones"]:
        off = Vector(b["offset"])
        if b["name"] == "Hips":
            off.y = hips_y
        out[b["name"]] = (out[b["parent"]] if b["parent"] else Vector((0, 0, 0))) + off
    return out


BONE_ORDER = [b["name"] for b in RIG["bones"]]
HEAD_S = 1.42        # the head is drawn larger than the rig's head sphere: friendlier, toy-like proportions
HEAD_LIFT = 0.012    # raised so the chin stays above the neck


# ---------------------------------------------------------------------------------------------
# weights
# ---------------------------------------------------------------------------------------------

def chain_weights(p, pts, bones, hw, parent=None, parent_hw=0.05):
    """Smooth weights along a polyline of joints. pts has len(bones)+1 points (the last is the end of the final bone)."""
    cum = [0.0]
    for i in range(len(pts) - 1):
        cum.append(cum[-1] + (pts[i + 1] - pts[i]).length)
    best = (1e9, 0.0)
    for i in range(len(pts) - 1):
        a, b = pts[i], pts[i + 1]
        ab = b - a
        t = max(0.0, min(1.0, (p - a).dot(ab) / max(ab.length_squared, 1e-9)))
        d = (a + ab * t - p).length
        if d < best[0]:
            best = (d, cum[i] + t * ab.length)
    u = best[1]
    # points beyond the open ends: use the unclamped projection so the parent blend works above the start
    a0 = pts[1] - pts[0]
    u0 = (p - pts[0]).dot(a0.normalized())
    if u0 < 0:
        u = u0
    bounds = cum[1:-1]
    w = {}
    n = len(bones)
    for k in range(n):
        lo = 1.0 if k == 0 else smoothstep(bounds[k - 1] - hw[k - 1], bounds[k - 1] + hw[k - 1], u)
        hi = 1.0 if k == n - 1 else 1.0 - smoothstep(bounds[k] - hw[k], bounds[k] + hw[k], u)
        w[bones[k]] = lo * hi
    if parent:
        pw = 1.0 - smoothstep(-parent_hw, parent_hw, u)
        for k in w:
            w[k] *= (1.0 - pw)
        w[parent] = pw
    s = sum(w.values()) or 1.0
    return {k: v / s for k, v in w.items() if v / s > 1e-4}


def fixed(bone):
    return lambda p: {bone: 1.0}


# ---------------------------------------------------------------------------------------------
# profile helpers
# ---------------------------------------------------------------------------------------------

def catmull(keys, x):
    """keys: list of (x, a, b, ...) sorted by x. Catmull-Rom through the numeric columns."""
    if x <= keys[0][0]:
        return list(keys[0][1:])
    if x >= keys[-1][0]:
        return list(keys[-1][1:])
    i = 0
    while keys[i + 1][0] < x:
        i += 1
    p0 = keys[max(i - 1, 0)]
    p1, p2 = keys[i], keys[i + 1]
    p3 = keys[min(i + 2, len(keys) - 1)]
    t = (x - p1[0]) / (p2[0] - p1[0])
    out = []
    for c in range(1, len(p1)):
        m1 = 0.5 * (p2[c] - p0[c]) if i > 0 else (p2[c] - p1[c])
        m2 = 0.5 * (p3[c] - p1[c]) if i + 2 < len(keys) else (p2[c] - p1[c])
        # Hermite using centred differences scaled to the segment width
        w1 = (p2[0] - p0[0]) if i > 0 else (p2[0] - p1[0])
        w2 = (p3[0] - p1[0]) if i + 2 < len(keys) else (p2[0] - p1[0])
        h = p2[0] - p1[0]
        d1 = (p2[c] - p0[c]) / w1 * h if i > 0 else (p2[c] - p1[c])
        d2 = (p3[c] - p1[c]) / w2 * h if i + 2 < len(keys) else (p2[c] - p1[c])
        t2, t3 = t * t, t * t * t
        out.append((2 * t3 - 3 * t2 + 1) * p1[c] + (t3 - 2 * t2 + t) * d1 + (-2 * t3 + 3 * t2) * p2[c] + (t3 - t2) * d2)
    return out


def samples(lo, hi, step):
    n = max(2, int(round((hi - lo) / step)) + 1)
    return [lo + (hi - lo) * i / (n - 1) for i in range(n)]


# ---------------------------------------------------------------------------------------------
# body
# ---------------------------------------------------------------------------------------------

def head_profile(c, grow, t0, t1, rows):
    """Rings of the egg-shaped head between heights t0 and t1 (-1 chin .. 1 crown), scaled by grow about its centre."""
    ry = 0.108 * HEAD_S
    pts, radii = [], []
    for i in range(rows + 1):
        t = t0 + (t1 - t0) * i / rows
        base = math.sqrt(max(0.0, 1.0 - t * t))
        taper = 1.0 + 0.10 * t - 0.06 * max(0.0, -t) ** 2
        pts.append(V(0, c.y + ry * t * grow, c.z + 0.006 * (1.0 - t) * 0.5))
        radii.append((0.087 * HEAD_S * base * taper * grow + 0.0004, 0.097 * HEAD_S * base * (1.0 + 0.04 * t) * grow + 0.0004))
    return pts, radii


class Builder:
    def __init__(self, role):
        self.role = role
        self.J = joints_for(role)
        self.h = RIG["roles"][role]["hips_y"]
        self.f = kf.Figure()
        self.dl = self.f.bm.verts.layers.deform.verify()
        self.group = {name: i for i, name in enumerate(BONE_ORDER)}

    # every sweep goes through here so weights are applied to the new vertices
    def tube(self, pts, radii, mats, wfn, p=2.0, n=28, dome0=None, dome1=None, up=V(0, 0, 1), region="body", dome_rings=6, shift=None):
        before = set(self.f.bm.verts)
        rings = self.f.sweep(pts, radii, region, mats, n=n, up=up, p=p, dome0=dome0, dome1=dome1, dome_rings=dome_rings)
        for v in self.f.bm.verts:
            if v in before:
                continue
            if shift is not None:
                v.co = shift(v.co.copy())
            for bone, w in wfn(v.co.copy()).items():
                v[self.dl][self.group[bone]] = w
        return rings

    def blob(self, center, radii, mat, wfn, n=28, rows=14, y_from=None, y_to=None):
        before = set(self.f.bm.verts)
        self.f.ellipsoid(center, radii, "blob", mat, n=n, rows=rows, y_from=y_from, y_to=y_to)
        for v in self.f.bm.verts:
            if v in before:
                continue
            for bone, w in wfn(v.co.copy()).items():
                v[self.dl][self.group[bone]] = w

    def ring(self, center, rx, rz, tube, mat, wfn, tube_z=None, n=56, m=14):
        before = set(self.f.bm.verts)
        self.f.torus(center, rx, rz, tube, "ring", mat, n=n, m=m, tube_z=tube_z)
        for v in self.f.bm.verts:
            if v in before:
                continue
            for bone, w in wfn(v.co.copy()).items():
                v[self.dl][self.group[bone]] = w

    # --- torso -----------------------------------------------------------------------------
    def torso(self, broad=1.0):
        J, h = self.J, self.h
        # keys: rel y, rx, rz, z-shift
        keys = [
            (-0.040, 0.112 * broad, 0.084, 0.000),
            (-0.020, 0.126 * broad, 0.090, -0.004),
            (0.020, 0.128 * broad, 0.088, -0.004),
            (0.120, 0.104 * broad, 0.074, 0.000),
            (0.220, 0.116 * broad, 0.080, 0.004),
            (0.330, 0.140 * broad, 0.090, 0.008),
            (0.430, 0.152 * broad, 0.088, 0.006),
            (0.495, 0.138 * broad, 0.078, 0.000),
            (0.540, 0.070, 0.058, -0.004),
            (0.575, 0.040, 0.040, -0.006),
        ]
        ys = samples(-0.040, 0.575, 0.024)
        pts, radii = [], []
        for y in ys:
            rx, rz, zs = catmull(keys, y)
            pts.append(V(0, h + y, zs))
            radii.append((rx, rz))
        belt = 0.075
        mats = []
        for i in range(len(ys) - 1):
            y = 0.5 * (ys[i] + ys[i + 1])
            if y < belt - 0.012:
                mats.append("cloth_b")
            elif y < belt + 0.012:
                mats.append("dark")
            elif y < 0.50:
                mats.append("cloth_a")
            else:
                mats.append("cloth_a" if y < 0.53 else "skin")
        spine = [J["Hips"], J["Spine"], J["Chest"], J["Neck"], J["Head"]]
        names = ["Hips", "Spine", "Chest", "Neck"]
        wfn = lambda p: chain_weights(p, spine, names, [0.06, 0.07, 0.05])
        self.tube(pts, radii, mats, wfn, p=2.4, n=36, dome0=0.0, dome1=0.0, region="torso", dome_rings=0)
        # pelvis: a soft rounded seat that the thighs grow out of
        self.blob(V(0, h - 0.010, -0.004), (0.122 * broad, 0.082, 0.090), "cloth_b", fixed("Hips"), n=36, rows=18)

    def neck_and_head(self, shape=None):
        J, h = self.J, self.h
        neck_y0, neck_y1 = h + 0.50, h + 0.66
        pts = [V(0, y, -0.004 + 0.02 * smoothstep(neck_y0, neck_y1, y)) for y in samples(neck_y0, neck_y1, 0.03)]
        wn = lambda p: chain_weights(p, [J["Chest"], J["Neck"], J["Head"], J["Head"] + V(0, 0.2, 0)],
                                     ["Chest", "Neck", "Head"], [0.04, 0.04])
        self.tube(pts, [0.040] * len(pts), ["skin"] * (len(pts) - 1), wn, n=22, region="neck")
        # collar: a soft ring where the shirt meets the neck
        self.ring(V(0, h + 0.512, 0.004), 0.066, 0.052, 0.020, "cloth_a", lambda p: chain_weights(p, [J["Chest"], J["Neck"], J["Head"]], ["Chest", "Neck"], [0.04]), n=40, m=12)
        c = J["Head"] + V(*RIG["head_center"]) + V(0, HEAD_LIFT, 0)
        pts, radii = head_profile(c, 1.0, -1.0, 1.0, 28)
        self.tube(pts, radii, ["skin"] * (len(pts) - 1), fixed("Head"), p=2.15, n=36, dome0=0.0, dome1=0.0, region="head", dome_rings=0)
        return c

    # --- arms ------------------------------------------------------------------------------
    def arm(self, side):
        J = self.J
        s = "R" if side < 0 else "L"
        shoulder = J["UpperArm" + s]
        elbow = J["ForeArm" + s]
        wrist = J["Hand" + s]
        # start inside the shoulder, a little toward the chest
        start = shoulder + V(-side * -0.0, 0.0, 0.0)
        along = []
        for u in samples(0.0, 1.0, 0.05):
            along.append(u)
        pts, radii, mats = [], [], []
        # radius keys along the arm length (0 shoulder .. 0.5 elbow .. 1 wrist)
        keys = [(0.0, 0.064, 0.062), (0.12, 0.060, 0.058), (0.45, 0.047, 0.045), (0.50, 0.043, 0.042),
                (0.62, 0.046, 0.044), (0.85, 0.035, 0.033), (1.0, 0.031, 0.029)]
        top = shoulder + V(0, 0.015, 0)
        for u in samples(0.0, 1.0, 0.045):
            if u <= 0.5:
                q = top.lerp(elbow, u / 0.5)
            else:
                q = elbow.lerp(wrist, (u - 0.5) / 0.5)
            pts.append(q)
            rx, rz = catmull(keys, u)
            sleeve = 1.0 + (0.07 * smoothstep(0.27, 0.30, u) * (1.0 - smoothstep(0.30, 0.33, u))) if u < 0.34 else 1.0
            radii.append((rx * sleeve, rz * sleeve))
        for i in range(len(pts) - 1):
            u = 0.5 * (i + i + 1) * 0.045
            mats.append("cloth_a" if u < 0.30 else "skin")
        wfn = lambda p: chain_weights(p, [shoulder, elbow, wrist], ["UpperArm" + s, "ForeArm" + s], [0.05],
                                      parent="Chest", parent_hw=0.04)
        self.tube(pts, radii, mats, wfn, n=24, dome0=0.0, dome1=0.0, region="arm" + s, dome_rings=0)
        # shoulder cap
        self.blob(shoulder + V(0.0, 0.0, 0.0), (0.056, 0.058, 0.054), "cloth_a",
                  lambda p: chain_weights(p, [shoulder, elbow, wrist], ["UpperArm" + s, "ForeArm" + s], [0.05],
                                          parent="Chest", parent_hw=0.07), n=20, rows=10)
        # hand: soft fist and a thumb. It is flattened by the IK, so it always hangs straight down.
        hand = lambda p: {"Hand" + s: 1.0}
        self.blob(wrist + V(0.0, -0.054, 0.004), (0.046, 0.064, 0.050), "skin", hand, n=24, rows=14)
        self.tube([wrist + V(-side * 0.020, -0.020, 0.030), wrist + V(-side * 0.012, -0.050, 0.046)],
                  [0.012, 0.010], ["skin", "skin"], hand, n=12, dome0=0.0, dome1=0.0, dome_rings=3, region="thumb")

    # --- legs ------------------------------------------------------------------------------
    def leg(self, side, baggy=1.0):
        J = self.J
        s = "R" if side < 0 else "L"
        hip, knee, ankle = J["Thigh" + s], J["Shin" + s], J["Foot" + s]
        keys = [(0.0, 0.080 * baggy, 0.082 * baggy), (0.25, 0.073 * baggy, 0.073 * baggy), (0.50, 0.057 * baggy, 0.058 * baggy),
                (0.58, 0.060 * baggy, 0.062 * baggy), (0.72, 0.056 * baggy, 0.056 * baggy), (0.95, 0.048 * baggy, 0.048 * baggy),
                (1.0, 0.050 * baggy, 0.050 * baggy)]
        pts, radii, mats = [], [], []
        top = hip + V(0, 0.02, 0)
        for u in samples(0.0, 1.0, 0.045):
            q = top.lerp(knee, u / 0.5) if u <= 0.5 else knee.lerp(ankle + V(0, 0.02, 0), (u - 0.5) / 0.5)
            pts.append(q)
            rx, rz = catmull(keys, u)
            cuff = 1.0 + 0.06 * smoothstep(0.90, 0.93, u)
            radii.append((rx * cuff, rz * cuff))
        for i in range(len(pts) - 1):
            mats.append("cloth_b")
        wfn = lambda p: chain_weights(p, [hip, knee, ankle], ["Thigh" + s, "Shin" + s], [0.05], parent="Hips", parent_hw=0.06)
        self.tube(pts, radii, mats, wfn, n=26, dome0=0.0, dome1=0.0, region="leg" + s, dome_rings=0)
        # sneaker: loft along +Z from the heel, level because the IK flattens the foot
        foot = lambda p: {"Foot" + s: 1.0}
        x = ankle.x
        base_y = ankle.y - 0.052
        keys = [(-0.090, 0.0, 0.0), (-0.080, 0.042, 0.050), (-0.03, 0.056, 0.066), (0.04, 0.056, 0.062), (0.11, 0.062, 0.052),
                (0.17, 0.058, 0.040), (0.205, 0.040, 0.028), (0.225, 0.010, 0.010)]
        zs = samples(-0.085, 0.222, 0.02)
        pts, radii = [], []
        for z in zs:
            hw_, hh = catmull(keys, z)
            hh = max(hh, 0.006)
            pts.append(V(x, base_y + 0.012 + hh * 0.5, ankle.z + z))
            radii.append((max(hw_, 0.006), hh * 0.5 + 0.004))
        self.tube([V(p.x, p.y, p.z) for p in pts], radii, ["shoe"] * (len(pts) - 1), foot, n=22, dome0=0.0, dome1=0.0,
                  dome_rings=3, region="shoe", up=V(0, 1, 0))
        # sole
        spts, srad = [], []
        for z in samples(-0.087, 0.220, 0.02):
            hw_, hh = catmull(keys, z)
            spts.append(V(x, base_y + 0.008, ankle.z + z))
            srad.append((max(hw_ + 0.004, 0.008), 0.015))
        self.tube(spts, srad, ["sole"] * (len(spts) - 1), foot, n=18, p=3.0, dome0=0.0, dome1=0.0, dome_rings=3, region="sole",
                  up=V(0, 1, 0))
        # heel collar so the trouser cuff sits inside the shoe
        self.ring(V(x, ankle.y - 0.006, ankle.z), 0.044, 0.044, 0.010, "dark", foot, n=32, m=8)


def accessories(b, role):
    """Hair, hats and the small things that tell the four apart. Hair is a shell that follows the head profile,
    so it never has a jagged cut line; the hairline is raised at the front and low at the back."""
    J, h = b.J, b.h
    S = HEAD_S
    c = J["Head"] + V(*RIG["head_center"]) + V(0, HEAD_LIFT, 0)
    hw = fixed("Head")
    ry = 0.108 * S

    def shell(grow, t0, mat, tilt=0.05, rows=22, region="hair"):
        pts, radii = head_profile(c, grow, t0, 1.0, rows)
        def lift(q):
            t = (q.y - c.y) / (ry * grow)
            front = (q.z - c.z) / (0.097 * S)
            k = max(0.0, 1.0 - (t - t0) / (1.0 - t0) * 1.6)
            return V(q.x, q.y + tilt * front * k, q.z)
        b.tube(pts, radii, [mat] * (len(pts) - 1), hw, p=2.15, n=40, dome0=0.0, dome1=0.0, region=region, dome_rings=0, shift=lift)

    def band(grow, y, height, thick, mat, region):
        """A horizontal band hugging the head at height y (fraction of ry), e.g. visor or sweatband."""
        pts = []
        for ang in samples(-82.0, 82.0, 6.0) if region == "visor" else samples(0.0, 360.0, 8.0)[:-1]:
            a = math.radians(ang)
            t = y
            base = math.sqrt(max(0.0, 1.0 - t * t))
            rx = 0.087 * S * base * grow
            rz = 0.097 * S * base * grow
            pts.append(c + V(rx * math.sin(a), ry * t * grow, rz * math.cos(a)))
        if region == "visor":
            b.tube(pts, [(thick, height)] * len(pts), [mat] * (len(pts) - 1), hw, p=2.5, n=18, dome0=0.0, dome1=0.0,
                   dome_rings=3, region=region, up=V(0, 1, 0))
        else:
            b.ring(c + V(0, ry * y * grow, 0.0), 0.087 * S * math.sqrt(max(0.0, 1.0 - y * y)) * grow,
                   0.097 * S * math.sqrt(max(0.0, 1.0 - y * y)) * grow, thick, mat, hw, tube_z=height, n=56, m=14)

    if role == "guitar":
        # swept-back pompadour: a hair shell plus a smooth rolled quiff along a curve
        shell(1.045, -0.05, "hair", tilt=0.07)
        keys = [(0.0, 0.050, 0.070), (0.25, 0.108, 0.074), (0.5, 0.160, 0.030), (0.75, 0.158, -0.040), (1.0, 0.112, -0.095)]
        pts, radii = [], []
        for u in samples(0.0, 1.0, 0.1):
            y, z = catmull([(k[0], k[1], k[2]) for k in keys], u)
            pts.append(c + V(0, y * S, z * S))
            fat = 0.040 + 0.036 * math.sin(math.pi * min(1.0, u * 1.15)) ** 0.8
            radii.append((0.066 * S * (0.75 + 0.25 * math.sin(math.pi * u)), fat * S))
        b.tube(pts, radii, ["hair"] * (len(pts) - 1), hw, n=34, p=2.0, dome0=0.0, dome1=0.0, dome_rings=6, region="quiff", up=V(1, 0, 0))
    elif role == "bass":
        # knit beanie with a folded cuff and pom-pom, sitting above the brow
        shell(1.085, 0.02, "accent", tilt=0.0, region="beanie")
        band(1.098, 0.10, 0.030 * S, 0.020 * S, "cloth_a", "cuff")
        b.blob(c + V(0, 0.178 * S, -0.004 * S), (0.034 * S, 0.034 * S, 0.034 * S), "accent", hw, n=18, rows=10)
    elif role == "keys":
        # bob haircut with headphones
        shell(1.05, -0.45, "hair", tilt=0.09)
        pts = [c + V(0, 0.010 * S, -0.050 * S), c + V(0, -0.070 * S, -0.058 * S), c + V(0, -0.140 * S, -0.048 * S), c + V(0, -0.190 * S, -0.036 * S)]
        b.tube(pts, [(0.092 * S, 0.060 * S), (0.094 * S, 0.062 * S), (0.086 * S, 0.056 * S), (0.062 * S, 0.040 * S)], ["hair"] * 3, hw,
               p=2.3, n=36, dome0=0.0, dome1=0.0, dome_rings=4, region="bob")
        arc = [c + V(-0.120 * S, 0.0, 0.0), c + V(-0.114 * S, 0.074 * S, 0.0), c + V(-0.070 * S, 0.126 * S, 0.0), c + V(0, 0.142 * S, 0.0),
               c + V(0.070 * S, 0.126 * S, 0.0), c + V(0.114 * S, 0.074 * S, 0.0), c + V(0.120 * S, 0.0, 0.0)]
        b.tube(arc, [(0.011 * S, 0.022 * S)] * 7, ["dark"] * 6, hw, n=18, p=2.4, dome0=0.0, dome1=0.0, dome_rings=4, region="phones", up=V(0, 0, 1))
        for sx in (-1, 1):
            b.blob(c + V(sx * 0.122 * S, 0.0, 0.0), (0.028 * S, 0.062 * S, 0.056 * S), "accent", hw, n=22, rows=12)
    elif role == "drummer":
        # cropped hair with a sweatband above the brow
        shell(1.04, -0.02, "hair", tilt=0.04)
        band(1.05, 0.30, 0.018 * S, 0.014 * S, "accent", "sweat")


def build_role(role):
    b = Builder(role)
    broad = {"guitar": 1.06, "bass": 1.12, "keys": 1.02, "drummer": 1.10}[role]
    b.torso(broad)
    b.neck_and_head()
    b.arm(-1)
    b.arm(1)
    b.leg(-1, 1.0)
    b.leg(1, 1.0)
    accessories(b, role)
    return b


# ---------------------------------------------------------------------------------------------
# blender export
# ---------------------------------------------------------------------------------------------

def to_blender_space(bm):
    for v in bm.verts:
        v.co = Vector((v.co.x, -v.co.z, v.co.y))


def make_materials():
    colors = {
        "skin": (0.96, 0.86, 0.80), "cloth_a": (0.90, 0.90, 0.95), "cloth_b": (0.25, 0.25, 0.36),
        "accent": (0.33, 0.82, 0.93), "hair": (0.12, 0.09, 0.16), "shoe": (0.95, 0.93, 0.90),
        "sole": (0.60, 0.60, 0.70), "dark": (0.06, 0.05, 0.10), "glow": (1.0, 0.8, 0.5),
    }
    mats = []
    for name in MATERIALS:
        m = bpy.data.materials.new(name)
        m.diffuse_color = (*colors[name], 1.0)
        m.use_nodes = True
        bsdf = m.node_tree.nodes.get("Principled BSDF")
        if bsdf:
            bsdf.inputs["Base Color"].default_value = (*colors[name], 1.0)
            bsdf.inputs["Roughness"].default_value = 0.55
        mats.append(m)
    return mats


def export_role(role):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    b = build_role(role)
    bm = b.f.bm
    b.f.finish()
    to_blender_space(bm)
    mesh = bpy.data.meshes.new(role.capitalize())
    mats = make_materials()
    for m in mats:
        mesh.materials.append(m)
    # copy deform weights into vertex groups
    obj = bpy.data.objects.new(role.capitalize(), mesh)
    bpy.context.collection.objects.link(obj)
    for name in BONE_ORDER:
        obj.vertex_groups.new(name=name)
    dl = bm.verts.layers.deform.verify()
    bm.to_mesh(mesh)
    # to_mesh keeps the deform layer as vertex group weights
    for p in mesh.polygons:
        p.use_smooth = True
    mesh.update()
    # armature (names and rest positions only; the game builds its own skeleton and skin)
    arm_data = bpy.data.armatures.new("Armature")
    arm = bpy.data.objects.new("Armature", arm_data)
    bpy.context.collection.objects.link(arm)
    bpy.context.view_layer.objects.active = arm
    bpy.ops.object.mode_set(mode="EDIT")
    J = b.J
    bones = {}
    for rec in RIG["bones"]:
        eb = arm_data.edit_bones.new(rec["name"])
        head = J[rec["name"]]
        eb.head = (head.x, -head.z, head.y)
        eb.tail = (head.x, -head.z, head.y + 0.05)
        bones[rec["name"]] = eb
    for rec in RIG["bones"]:
        if rec["parent"]:
            bones[rec["name"]].parent = bones[rec["parent"]]
    bpy.ops.object.mode_set(mode="OBJECT")
    mod = obj.modifiers.new("Armature", "ARMATURE")
    mod.object = arm
    obj.parent = arm
    OUT.mkdir(parents=True, exist_ok=True)
    path = OUT / f"{role}.glb"
    bpy.ops.object.select_all(action="SELECT")
    bpy.ops.export_scene.gltf(filepath=str(path), export_format="GLB", use_selection=True, export_yup=True, export_apply=False,
                              export_skins=True, export_animations=False, export_def_bones=False, export_leaf_bone=False,
                              export_normals=True, export_materials="EXPORT")
    tris = sum(len(p.vertices) - 2 for p in mesh.polygons)
    print(f"EXPORTED {role}: {tris} triangles -> {path}")
    return obj


def render_preview(role, obj):
    """Workbench contact sheet for self-review: front, three-quarter, side, back."""
    scene = bpy.context.scene
    scene.render.engine = "BLENDER_WORKBENCH"
    shading = scene.display.shading
    shading.light = "STUDIO"
    shading.color_type = "MATERIAL"
    shading.show_cavity = False
    scene.render.resolution_x = 640
    scene.render.resolution_y = 960
    scene.world = bpy.data.worlds.new("w")
    scene.world.color = (0.12, 0.10, 0.25)
    cam_data = bpy.data.cameras.new("c")
    cam_data.lens = 85
    cam = bpy.data.objects.new("c", cam_data)
    bpy.context.collection.objects.link(cam)
    scene.camera = cam
    (OUT / "preview").mkdir(exist_ok=True)
    J = joints_for(role)
    mid = Vector((0, -0.0, 0.85))
    views = {"front": (0, 5.6, 0.85, 0.2), "quarter": (35, 5.6, 0.85, 0.2), "side": (90, 5.6, 0.85, 0.2), "back": (180, 5.6, 0.85, 0.2),
             "face": (28, 2.2, 1.45, 0.0)}
    for name, (az, dist, look_z, lift) in views.items():
        a = math.radians(az)
        # character faces +Z in game space = -Y in Blender space
        cam.location = (math.sin(a) * dist, -math.cos(a) * dist, look_z + lift)
        direction = Vector((0, 0, look_z)) - cam.location
        cam.rotation_euler = direction.to_track_quat("-Z", "Y").to_euler()
        scene.render.filepath = str(OUT / "preview" / f"{role}_{name}.png")
        bpy.ops.render.render(write_still=True)


if __name__ == "__main__":
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    roles = argv or ["guitar", "bass", "keys", "drummer"]
    for r in roles:
        o = export_role(r)
        render_preview(r, o)
