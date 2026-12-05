"""Shared modeling kit for the stage instruments (guitar, bass, keys, drums, amps, mic).

Everything is authored in Godot character space (+Y up, the character faces +Z, the character's right hand
is -X, origin on the floor under the character) and converted to Blender space (x, -z, y) once, when the
mesh is written, so the exported GLB lands back in Godot space with every vertex where it was authored.

Surfaces are built from lathes, rounded slabs (an outline lofted through bevel rings), swept tubes and bevelled
boxes. Shading normals are computed here (area weighted, split by angle) instead of relying on modifiers, so
big flat faces stay flat and bevels roll off smoothly.
"""
import json
import math
from pathlib import Path

import bmesh
import bpy
from mathutils import Matrix, Vector

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / "assets/band/gear"
PREVIEW = OUT / "preview"
RIG = json.loads((ROOT / "tools/blender/rig.json").read_text())

# Godot (x, y, z) -> Blender (x, -z, y). A proper rotation, so winding is preserved.
G2B = Matrix(((1, 0, 0, 0), (0, 0, -1, 0), (0, 1, 0, 0), (0, 0, 0, 1)))

SLOTS = ["paint", "paint2", "cream", "dark", "metal", "wood", "rubber", "glow"]
SLOT = {n: i for i, n in enumerate(SLOTS)}
# name: (base colour, metallic, roughness, emission strength). Godot replaces these with its own shaders.
LOOK = {
    "paint": ((0.33, 0.82, 0.93), 0.0, 0.35, 0.0),
    "paint2": ((0.996, 0.796, 0.478), 0.0, 0.35, 0.0),
    "cream": ((0.96, 0.93, 0.86), 0.0, 0.45, 0.0),
    "dark": ((0.075, 0.065, 0.11), 0.0, 0.4, 0.0),
    "metal": ((0.82, 0.82, 0.86), 1.0, 0.22, 0.0),
    "wood": ((0.45, 0.27, 0.17), 0.0, 0.55, 0.0),
    "rubber": ((0.10, 0.09, 0.13), 0.0, 0.8, 0.0),
    "glow": ((1.0, 0.82, 0.48), 0.0, 0.3, 4.0),
}


def V(x=0.0, y=0.0, z=0.0):
    return Vector((x, y, z))


# ---------------------------------------------------------------------------------------------------------------
# frames, curves
# ---------------------------------------------------------------------------------------------------------------

def frame(origin, a, hint=None):
    """Local->world matrix whose columns are (a, v, w): a along the given axis, w as close to `hint` as possible
    (default +Z), v = w x a. For a guitar neck along +X with w=+Z this gives v=+Y (up)."""
    a = Vector(a).normalized()
    hint = V(0, 0, 1) if hint is None else Vector(hint)
    w = (hint - a * hint.dot(a)).normalized()
    v = w.cross(a)
    m = Matrix((a, v, w)).transposed().to_4x4()
    m.translation = Vector(origin)
    return m


def axis_frame(origin, axis, hint=None):
    """Matrix whose local +Z is `axis` (lathes revolve about local Z)."""
    z = Vector(axis).normalized()
    hint = V(0, 1, 0) if abs(z.y) < 0.95 else V(1, 0, 0)
    x = (hint - z * hint.dot(z)).normalized()
    y = z.cross(x)
    m = Matrix((x, y, z)).transposed().to_4x4()
    m.translation = Vector(origin)
    return m


def place(origin, yaw_deg=0.0):
    return Matrix.Translation(Vector(origin)) @ Matrix.Rotation(math.radians(yaw_deg), 4, "Y")


def catmull(points, per=10, closed=True):
    """Centripetal Catmull-Rom through 2D/3D points. Returns a dense list of Vectors."""
    P = [Vector(p) for p in points]
    n = len(P)
    out = []
    segs = n if closed else n - 1
    for i in range(segs):
        if closed:
            p0, p1, p2, p3 = P[(i - 1) % n], P[i], P[(i + 1) % n], P[(i + 2) % n]
        else:
            p0 = P[max(i - 1, 0)]
            p1, p2 = P[i], P[i + 1]
            p3 = P[min(i + 2, n - 1)]
        t0 = 0.0
        t1 = t0 + max((p1 - p0).length, 1e-6) ** 0.5
        t2 = t1 + max((p2 - p1).length, 1e-6) ** 0.5
        t3 = t2 + max((p3 - p2).length, 1e-6) ** 0.5
        for k in range(per):
            t = t1 + (t2 - t1) * k / per
            a1 = p0 * ((t1 - t) / (t1 - t0)) + p1 * ((t - t0) / (t1 - t0))
            a2 = p1 * ((t2 - t) / (t2 - t1)) + p2 * ((t - t1) / (t2 - t1))
            a3 = p2 * ((t3 - t) / (t3 - t2)) + p3 * ((t - t2) / (t3 - t2))
            b1 = a1 * ((t2 - t) / (t2 - t0)) + a2 * ((t - t0) / (t2 - t0))
            b2 = a2 * ((t3 - t) / (t3 - t1)) + a3 * ((t - t1) / (t3 - t1))
            out.append(b1 * ((t2 - t) / (t2 - t1)) + b2 * ((t - t1) / (t2 - t1)))
    if not closed:
        out.append(P[-1].copy())
    return out


def loop_rrect(r0, r1, h0, h1, rad, n=3):
    """Closed (radius, height) loop of a rectangle with rounded corners, counter-clockwise, for lathe(closed=True)."""
    rad = max(0.0, min(rad, 0.5 * (r1 - r0), 0.5 * (h1 - h0)))
    if rad < 1e-6:
        return [(r0, h0), (r1, h0), (r1, h1), (r0, h1)]
    pts = []
    for cx, cy, a0 in ((r1 - rad, h0 + rad, -90), (r1 - rad, h1 - rad, 0), (r0 + rad, h1 - rad, 90), (r0 + rad, h0 + rad, 180)):
        for k in range(n + 1):
            a = math.radians(a0 + 90.0 * k / n)
            pts.append((cx + rad * math.cos(a), cy + rad * math.sin(a)))
    return pts


def two_bone(root, target, a, b, pole):
    """Knee/elbow position for a two bone chain (lengths a, b) from root to target, bending toward pole."""
    root, target, pole = Vector(root), Vector(target), Vector(pole)
    d = (target - root)
    dist = min(max(d.length, abs(a - b) + 1e-4), a + b - 1e-4)
    dirn = d.normalized()
    x = (dist * dist + a * a - b * b) / (2 * dist)
    h = math.sqrt(max(a * a - x * x, 0.0))
    perp = (pole - root) - dirn * (pole - root).dot(dirn)
    perp = perp.normalized() if perp.length > 1e-6 else Vector((0, 0, 1))
    return root + dirn * x + perp * h


def signed_area(pts):
    return 0.5 * sum(pts[i].x * pts[(i + 1) % len(pts)].y - pts[(i + 1) % len(pts)].x * pts[i].y for i in range(len(pts)))


def ccw(pts):
    pts = [Vector(p).to_2d() for p in pts]
    return pts if signed_area(pts) > 0 else pts[::-1]


def inset_outline(pts, d):
    """Move a CCW 2D outline inward by d (negative = outward) along its vertex normals."""
    n = len(pts)
    out = []
    for i in range(n):
        p0, p1, p2 = pts[i - 1], pts[i], pts[(i + 1) % n]
        e1 = (p1 - p0)
        e2 = (p2 - p1)
        if e1.length < 1e-9 or e2.length < 1e-9:
            out.append(p1.copy())
            continue
        e1.normalize()
        e2.normalize()
        n1, n2 = Vector((-e1.y, e1.x)), Vector((-e2.y, e2.x))
        m = n1 + n2
        m = n1 if m.length < 1e-6 else m.normalized()
        out.append(p1 + m * (d / max(0.5, m.dot(n1))))
    return out


def ellipse(rx, ry, n=48, cx=0.0, cy=0.0, p=2.0):
    pts = []
    for i in range(n):
        t = math.tau * i / n
        c, s = math.cos(t), math.sin(t)
        pts.append(Vector((cx + rx * math.copysign(abs(c) ** (2 / p), c), cy + ry * math.copysign(abs(s) ** (2 / p), s))))
    return pts


def rrect(cx, cy, hx, hy, r, per=5):
    """Rounded rectangle outline (CCW)."""
    r = min(r, hx, hy)
    pts = []
    for corner, (sx, sy, a0) in enumerate(((1, 1, 0), (-1, 1, 90), (-1, -1, 180), (1, -1, 270))):
        ccx, ccy = cx + sx * (hx - r), cy + sy * (hy - r)
        for k in range(per + 1):
            t = math.radians(a0 + 90 * k / per)
            pts.append(Vector((ccx + r * math.cos(t), ccy + r * math.sin(t))))
    return pts


# ---------------------------------------------------------------------------------------------------------------
# materials / scene
# ---------------------------------------------------------------------------------------------------------------

def make_materials(paint=None, paint2=None):
    mats = {}
    for name in SLOTS:
        col, metal, rough, emit = LOOK[name]
        if name == "paint" and paint:
            col = paint
        if name == "paint2" and paint2:
            col = paint2
        m = bpy.data.materials.new(name)
        m.use_nodes = True
        bsdf = m.node_tree.nodes["Principled BSDF"]
        bsdf.inputs["Base Color"].default_value = (*col, 1.0)
        bsdf.inputs["Metallic"].default_value = metal
        bsdf.inputs["Roughness"].default_value = rough
        if emit > 0:
            bsdf.inputs["Emission Color"].default_value = (*col, 1.0)
            bsdf.inputs["Emission Strength"].default_value = emit
        m.diffuse_color = (*col, 1.0)
        m.metallic = metal
        m.roughness = rough
        mats[name] = m
    return mats


def reset_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)


# ---------------------------------------------------------------------------------------------------------------
# the builder
# ---------------------------------------------------------------------------------------------------------------

class Gear:
    """One exported mesh object. Add parts in Godot space, then call build()."""

    def __init__(self, name):
        self.name = name
        self.bm = bmesh.new()

    # -- low level ------------------------------------------------------------------------------------------
    def merge(self, src, xf=None):
        src.verts.index_update()
        vmap = {}
        for v in src.verts:
            vmap[v.index] = self.bm.verts.new(xf @ v.co if xf is not None else v.co)
        flip = xf is not None and xf.determinant() < 0
        for f in src.faces:
            vs = [vmap[v.index] for v in f.verts]
            if flip:
                vs.reverse()
            nf = self.bm.faces.new(vs)
            nf.material_index = f.material_index
        src.free()

    @staticmethod
    def _faces(src, mat):
        idx = SLOT[mat] if isinstance(mat, str) else mat
        for f in src.faces:
            f.material_index = idx

    # -- primitives -----------------------------------------------------------------------------------------
    def box(self, center, size, mat, r=0.0, segs=3, xf=None):
        """Bevelled box. `xf` (optional) places it in a frame; otherwise axis aligned at `center`."""
        t = bmesh.new()
        bmesh.ops.create_cube(t, size=1.0)
        for v in t.verts:
            v.co = Vector((v.co.x * size[0], v.co.y * size[1], v.co.z * size[2]))
        if r > 0:
            bmesh.ops.bevel(t, geom=list(t.edges), offset=min(r, 0.45 * min(size)), segments=segs, profile=0.5,
                            affect="EDGES", clamp_overlap=False)
        self._faces(t, mat)
        m = Matrix.Translation(Vector(center))
        self.merge(t, xf @ m if xf is not None else m)

    def lathe(self, xf, profile, mats, segs=40, closed=False):
        """Revolve a (radius, height) profile about the local Z axis of xf.
        Profile order is counter-clockwise in the (r, h) half plane: start on the axis at the bottom, go out
        and up the outer wall, finish on the axis at the top (or set closed=True for a ring section)."""
        t = bmesh.new()
        rings = []
        for r, h in profile:
            if r < 1e-9:
                rings.append([t.verts.new(Vector((0, 0, h)))])
            else:
                rings.append([t.verts.new(Vector((r * math.cos(math.tau * i / segs), r * math.sin(math.tau * i / segs), h)))
                              for i in range(segs)])
        n = len(profile)
        count = n if closed else n - 1
        for k in range(count):
            a, b = rings[k], rings[(k + 1) % n]
            mi = mats if isinstance(mats, str) else mats[k]
            if len(a) == 1 and len(b) == 1:
                continue
            for i in range(segs):
                j = (i + 1) % segs
                if len(a) == 1:
                    f = t.faces.new((a[0], b[j], b[i]))
                elif len(b) == 1:
                    f = t.faces.new((a[i], a[j], b[0]))
                else:
                    f = t.faces.new((a[i], a[j], b[j], b[i]))
                f.material_index = SLOT[mi]
        self.merge(t, xf)

    def slab(self, xf, outline, w0, w1, mat, rb=0.003, rt=0.005, n=4):
        """Outline (CCW 2D, local u,v) extruded from w0 to w1 with rounded rims."""
        pts = ccw(outline)
        steps = []
        for k in range(n + 1):
            a = math.pi / 2 * k / n
            steps.append((rb * (1 - math.sin(a)), w0 + rb * (1 - math.cos(a))))
        for k in range(n + 1):
            a = math.pi / 2 * k / n
            steps.append((rt * (1 - math.cos(a)), w1 - rt + rt * math.sin(a)))
        t = bmesh.new()
        rings = []
        for inset, w in steps:
            ring = inset_outline(pts, inset) if inset > 1e-9 else pts
            rings.append([t.verts.new(Vector((p.x, p.y, w))) for p in ring])
        m = len(pts)
        for k in range(len(rings) - 1):
            for i in range(m):
                j = (i + 1) % m
                t.faces.new((rings[k][i], rings[k][j], rings[k + 1][j], rings[k + 1][i]))
        t.faces.new(rings[-1])
        t.faces.new(rings[0][::-1])
        self._faces(t, mat)
        self.merge(t, xf)

    def tube(self, pts, radii, mat, segs=14, ups=None, up=None, p=2.0, ends="flat", xf=None, round_n=3):
        """Sweep an (optionally elliptical) section along a polyline.
        radii: number, (ru, rv), or one of those per point. ups: per point normal hint, or `up` for all.
        ends: 'flat' | 'round' | None. Section axes: e2 = normal hint, e1 = tangent x e2."""
        P = [Vector(q) for q in pts]
        n = len(P)

        def rad(i):
            r = radii[i] if isinstance(radii, list) else radii
            if isinstance(r, (int, float)):
                return (r, r)
            return (r[0], r[1])

        tans = []
        for i in range(n):
            if i == 0:
                tv = P[1] - P[0]
            elif i == n - 1:
                tv = P[-1] - P[-2]
            else:
                tv = P[i + 1] - P[i - 1]
            tans.append(tv.normalized())
        hint = Vector(up) if up is not None else V(0, 0, 1)
        t = bmesh.new()
        rings = []
        prev_e2 = None
        for i in range(n):
            tv = tans[i]
            h = Vector(ups[i]) if ups is not None else (prev_e2 if prev_e2 is not None else hint)
            e2 = h - tv * h.dot(tv)
            if e2.length < 1e-6:
                e2 = V(1, 0, 0) - tv * tv.x
            e2.normalize()
            prev_e2 = e2
            e1 = tv.cross(e2)
            ru, rv = rad(i)
            ring = []
            for k in range(segs):
                a = math.tau * k / segs
                c, s = math.cos(a), math.sin(a)
                cx = math.copysign(abs(c) ** (2 / p), c)
                sy = math.copysign(abs(s) ** (2 / p), s)
                ring.append(t.verts.new(P[i] + e1 * (ru * cx) + e2 * (rv * sy)))
            rings.append((ring, P[i], tv, e1, e2, ru, rv))
        extra0, extra1 = [], []
        if ends == "round":
            for end, store, sign in ((0, extra0, -1), (n - 1, extra1, 1)):
                ring0, c0, tv, e1, e2, ru, rv = rings[end]
                for k in range(1, round_n + 1):
                    a = math.pi / 2 * k / round_n
                    off = tv * (sign * max(ru, rv) * math.sin(a))
                    sc = math.cos(a)
                    if k == round_n:
                        store.append([t.verts.new(c0 + off)])
                    else:
                        store.append([t.verts.new(c0 + off + e1 * (ru * sc * math.cos(math.tau * i / segs)) +
                                                  e2 * (rv * sc * math.sin(math.tau * i / segs))) for i in range(segs)])
        seq = extra0[::-1] + [r[0] for r in rings] + extra1
        for a, b in zip(seq[:-1], seq[1:]):
            for i in range(segs):
                j = (i + 1) % segs
                if len(a) == 1:
                    t.faces.new((a[0], b[i], b[j]))
                elif len(b) == 1:
                    t.faces.new((a[i], a[j], b[0]))
                else:
                    t.faces.new((a[i], a[j], b[j], b[i]))
        if ends == "flat":
            t.faces.new(rings[-1][0])
            t.faces.new(rings[0][0][::-1])
        # ring order is counter-clockwise about -tangent, so every face above points inward: flip them all.
        bmesh.ops.reverse_faces(t, faces=list(t.faces))
        self._faces(t, mat)
        self.merge(t, xf)

    # -- shortcuts ------------------------------------------------------------------------------------------
    def sphere(self, center, r, mat, scale=(1, 1, 1), n=18, segs=28, xf=None):
        prof = [(r * math.cos(-math.pi / 2 + math.pi * k / n) if 0 < k < n else 0.0,
                 r * math.sin(-math.pi / 2 + math.pi * k / n)) for k in range(n + 1)]
        m = Matrix.Translation(Vector(center)) @ Matrix.Diagonal(Vector((*scale, 1.0)))
        self.lathe(xf @ m if xf is not None else m, prof, mat, segs=segs)

    def cyl(self, base, axis, r, h, mat, round_=0.0, segs=32, n=3, top=None):
        """Cylinder from `base` along `axis` for length h, optionally with rounded rims. top = top radius."""
        xf = axis_frame(base, axis)
        rt = r if top is None else top
        rb = min(round_, r * 0.5, h * 0.45)
        prof = [(0, 0)]
        if rb > 1e-6:
            for k in range(n + 1):
                a = -math.pi / 2 + math.pi / 2 * k / n
                prof.append((r - rb + rb * math.cos(a), rb + rb * math.sin(a)))
            for k in range(n + 1):
                a = math.pi / 2 * k / n
                prof.append((rt - rb + rb * math.cos(a), h - rb + rb * math.sin(a)))
        else:
            prof += [(r, 0), (rt, h)]
        prof.append((0, h))
        self.lathe(xf, prof, mat, segs=segs)

    def torus(self, center, axis, R, r, mat, segs=48, minor=10):
        xf = axis_frame(center, axis)
        prof = [(R + r * math.cos(math.tau * k / minor + math.pi), r * math.sin(math.tau * k / minor + math.pi))
                for k in range(minor)]
        self.lathe(xf, prof, mat, segs=segs, closed=True)

    # -- output ---------------------------------------------------------------------------------------------
    def build(self, mats, angle=40.0):
        bm = self.bm
        bmesh.ops.transform(bm, matrix=G2B, verts=bm.verts)
        bm.normal_update()
        limit = math.cos(math.radians(angle))
        areas = {f.index: 0.0 for f in bm.faces}
        bm.faces.ensure_lookup_table()
        for f in bm.faces:
            areas[f.index] = max(f.calc_area(), 1e-10)
        normals = []
        for f in bm.faces:
            for loop in f.loops:
                acc = Vector()
                for g in loop.vert.link_faces:
                    if g.normal.dot(f.normal) >= limit:
                        acc += g.normal * areas[g.index]
                normals.append(acc.normalized() if acc.length > 1e-12 else f.normal.copy())
        me = bpy.data.meshes.new(self.name)
        bm.to_mesh(me)
        tris = sum(len(f.verts) - 2 for f in bm.faces)
        bm.free()
        for name in SLOTS:
            me.materials.append(mats[name])
        me.shade_smooth()
        me.normals_split_custom_set(normals)
        ob = bpy.data.objects.new(self.name, me)
        bpy.context.scene.collection.objects.link(ob)
        ob["tris"] = tris
        return ob


def tri_count(ob):
    me = ob.data
    me.calc_loop_triangles()
    return len(me.loop_triangles)


# ---------------------------------------------------------------------------------------------------------------
# export and preview
# ---------------------------------------------------------------------------------------------------------------

def export_glb(objects, path):
    for o in bpy.data.objects:
        o.select_set(False)
    for o in objects:
        o.select_set(True)
    bpy.context.view_layer.objects.active = objects[0]
    Path(path).parent.mkdir(parents=True, exist_ok=True)
    bpy.ops.export_scene.gltf(filepath=str(path), export_format="GLB", use_selection=True, export_yup=True,
                              export_apply=False, export_normals=True, export_texcoords=False,
                              export_materials="EXPORT", export_cameras=False, export_lights=False)


def _ref_mat(name, col):
    m = bpy.data.materials.new(name)
    m.diffuse_color = (*col, 1.0)
    return m


def add_reference(role, hide_from_export=True):
    """Stick figure stand-in for the performer: head, torso, hand and foot targets. Preview only."""
    rest = json.loads((OUT / "ref_rig.json").read_text())["rest"][role]
    hips = RIG["roles"][role]["hips_y"]
    body = _ref_mat("ref_body", (0.62, 0.60, 0.70))
    hand_r = _ref_mat("ref_hr", (0.95, 0.35, 0.35))
    hand_l = _ref_mat("ref_hl", (0.35, 0.55, 0.95))
    objs = []

    def part(name, build, mat):
        g = Gear(name)
        build(g)
        ob = g.build({n: mat for n in SLOTS})
        objs.append(ob)

    # torso profile copied from build_performers.torso(): (height above hips, half width, half depth, z shift)
    keys = [(-0.040, 0.112, 0.084, 0.0), (-0.020, 0.126, 0.090, -0.004), (0.020, 0.128, 0.088, -0.004),
            (0.120, 0.104, 0.074, 0.0), (0.220, 0.116, 0.080, 0.004), (0.330, 0.140, 0.090, 0.008),
            (0.430, 0.152, 0.088, 0.006), (0.495, 0.138, 0.078, 0.0), (0.540, 0.070, 0.058, -0.004),
            (0.575, 0.040, 0.040, -0.006)]
    part("ref_torso", lambda g: g.tube([V(0, hips + k[0], k[3]) for k in keys], [(k[1], k[2]) for k in keys], "paint",
                                       segs=28, up=V(0, 0, 1), p=2.4, ends="round"), body)
    part("ref_head", lambda g: g.sphere((0, hips + 0.725, 0.01), 0.105, "paint"), body)
    part("ref_hand_r", lambda g: g.sphere(rest["HandR"], 0.030, "paint"), hand_r)
    part("ref_hand_l", lambda g: g.sphere(rest["HandL"], 0.030, "paint"), hand_l)
    for key in ("FootR", "FootL"):
        part("ref_" + key, lambda g, key=key: g.box((rest[key][0], rest[key][1] - 0.025, rest[key][2] + 0.05),
                                                    (0.09, 0.05, 0.24), "paint", r=0.01), body)
    # arms and legs follow the rig's two-bone IK with the same pole targets as the game
    spine_y = hips + 0.10
    for key, sx in (("HandR", -1), ("HandL", 1)):
        sh = V(sx * 0.19, hips + 0.48, 0.0)
        pole = V(0, spine_y, 0) + V(sx * 0.9, -0.25, -0.15)
        elbow = two_bone(sh, rest[key], 0.33, 0.31, pole)
        part("ref_arm_" + key, lambda g, sh=sh, elbow=elbow, key=key: g.tube(
            [sh, elbow, Vector(rest[key])], 0.024, "paint", ends="round"), body)
    knee_z = 1.4 if role == "drummer" else 1.0
    for key, sx in (("FootR", -1), ("FootL", 1)):
        hip = V(sx * 0.09, hips - 0.03, 0.0)
        pole = V(sx * 0.35, hips * 0.8, knee_z)
        knee = two_bone(hip, rest[key], 0.44, 0.42, pole)
        part("ref_leg_" + key, lambda g, hip=hip, knee=knee, key=key: g.tube(
            [hip, knee, Vector(rest[key])], 0.040, "paint", ends="round"), body)
    return objs


def render_preview(shots, prefix, size=(960, 720), floor=True, bg=(0.10, 0.08, 0.20), ref=None):
    """shots: list of (label, eye, target, lens_mm) in Godot space. Workbench render with studio light."""
    sc = bpy.context.scene
    sc.render.engine = "BLENDER_WORKBENCH"
    sc.render.resolution_x, sc.render.resolution_y = size
    sc.render.resolution_percentage = 100
    sc.display.shading.light = "STUDIO"
    sc.display.shading.color_type = "MATERIAL"
    sc.display.shading.show_specular_highlight = True
    sc.display.shading.show_cavity = False
    sc.display.shading.show_shadows = True
    sc.display.shading.shadow_intensity = 0.35
    sc.display.render_aa = "8"
    world = bpy.data.worlds.new("w")
    world.color = bg
    sc.world = world
    cam = bpy.data.cameras.new("cam")
    cam_ob = bpy.data.objects.new("cam", cam)
    sc.collection.objects.link(cam_ob)
    sc.camera = cam_ob
    cam.clip_start, cam.clip_end = 0.05, 100.0
    if floor:
        g = Gear("ref_floor")
        g.cyl((0, -0.02, 0), (0, 1, 0), 6.0, 0.02, "paint", segs=64)
        fm = _ref_mat("ref_floor", (0.16, 0.13, 0.30))
        ob = g.build({n: fm for n in SLOTS})
    PREVIEW.mkdir(parents=True, exist_ok=True)
    paths = []
    for label, eye, target, lens in shots:
        cam.lens = lens
        cam_ob.location = G2B @ Vector(eye)
        d = (G2B @ Vector(target)) - cam_ob.location
        cam_ob.rotation_euler = d.to_track_quat("-Z", "Y").to_euler()
        sc.render.filepath = str(PREVIEW / f"{prefix}_{label}.png")
        bpy.ops.render.render(write_still=True)
        paths.append(sc.render.filepath)
    return paths
