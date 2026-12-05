"""Smooth sculpting helpers for the performers. Everything is authored in Godot character space
(+Y up, character faces +Z, the character's right hand is -X) and converted to Blender space
(x, -z, y) only when the mesh is written, so the exported GLB lands back in character space."""
import math
from mathutils import Vector, Matrix
import bmesh


def V(x, y, z):
    return Vector((x, y, z))


def smoothstep(a, b, x):
    if a == b:
        return 1.0 if x >= a else 0.0
    t = max(0.0, min(1.0, (x - a) / (b - a)))
    return t * t * (3.0 - 2.0 * t)


MATERIALS = ["skin", "cloth_a", "cloth_b", "accent", "hair", "shoe", "sole", "dark", "glow"]
MAT_INDEX = {name: i for i, name in enumerate(MATERIALS)}


class Figure:
    """A bmesh that remembers, per vertex, which body region it belongs to (used for skin weights)."""

    def __init__(self):
        self.bm = bmesh.new()
        self.region_layer = self.bm.verts.layers.int.new("region")
        self.regions = []

    def _region(self, name):
        if name not in self.regions:
            self.regions.append(name)
        return self.regions.index(name)

    def _vert(self, p, region):
        v = self.bm.verts.new(p)
        v[self.region_layer] = region
        return v

    def sweep(self, pts, radii, region, mats, n=28, up=V(0, 0, 1), p=2.0, dome0=None, dome1=None,
              dome_rings=5, xf=None):
        """A tube along a polyline with elliptical (or squarer, p>2) cross sections.
        radii: per point (ru, rv) or one number. mats: material name per band between points.
        dome0/dome1: rounded cap height at the start/end (None = open, 0 = flat lid)."""
        rid = self._region(region)
        count = len(pts)
        pts = [Vector(q) for q in pts]
        frames = []
        for i in range(count):
            if i == 0:
                t = pts[1] - pts[0]
            elif i == count - 1:
                t = pts[-1] - pts[-2]
            else:
                t = pts[i + 1] - pts[i - 1]
            t.normalize()
            if i == 0:
                u = up.cross(t)
                if u.length < 1e-6:
                    u = V(1, 0, 0).cross(t)
                u.normalize()
            else:
                u = frames[-1][1] - t * frames[-1][1].dot(t)
                u.normalize()
            v = t.cross(u)
            frames.append((t, u, v))

        def rr(i):
            r = radii[i]
            return (r, r) if isinstance(r, (int, float)) else r

        def ring(c, u, v, ru, rv):
            out = []
            e = 2.0 / p
            for k in range(n):
                a = 2.0 * math.pi * k / n
                ca, sa = math.cos(a), math.sin(a)
                x = math.copysign(abs(ca) ** e, ca)
                y = math.copysign(abs(sa) ** e, sa)
                q = c + u * (ru * x) + v * (rv * y)
                if xf is not None:
                    q = xf @ q
                out.append(self._vert(q, rid))
            return out

        rings = []
        ring_mats = []
        if dome0 is not None:
            t, u, v = frames[0]
            ru, rv = rr(0)
            if dome0 > 0 and dome_rings > 0:
                for k in range(dome_rings, 0, -1):
                    th = (math.pi / 2) * k / (dome_rings + 1)
                    rings.append(ring(pts[0] - t * (dome0 * math.sin(th)), u, v, ru * math.cos(th), rv * math.cos(th)))
        for i in range(count):
            t, u, v = frames[i]
            ru, rv = rr(i)
            rings.append(ring(pts[i], u, v, ru, rv))
        first_main = len(rings) - count
        if dome1 is not None:
            t, u, v = frames[-1]
            ru, rv = rr(count - 1)
            if dome1 > 0 and dome_rings > 0:
                for k in range(1, dome_rings + 1):
                    th = (math.pi / 2) * k / (dome_rings + 1)
                    rings.append(ring(pts[-1] + t * (dome1 * math.sin(th)), u, v, ru * math.cos(th), rv * math.cos(th)))
        # material per band: dome bands copy their neighbour
        band_mats = [mats[0]] * first_main + list(mats) + [mats[-1]] * (len(rings) - first_main - count)
        for i in range(len(rings) - 1):
            mi = MAT_INDEX[band_mats[i]]
            for k in range(n):
                f = self.bm.faces.new((rings[i][k], rings[i][(k + 1) % n], rings[i + 1][(k + 1) % n], rings[i + 1][k]))
                f.material_index = mi
        for cap, which in ((dome0, 0), (dome1, 1)):
            if cap is None:
                continue
            t, u, v = frames[0] if which == 0 else frames[-1]
            c = pts[0] - t * cap if which == 0 else pts[-1] + t * cap
            if xf is not None:
                c = xf @ c
            apex = self._vert(c, rid)
            edge = rings[0] if which == 0 else rings[-1]
            mi = MAT_INDEX[band_mats[0] if which == 0 else band_mats[-1]]
            for k in range(n):
                f = self.bm.faces.new((edge[(k + 1) % n], edge[k], apex) if which == 0 else (edge[k], edge[(k + 1) % n], apex))
                f.material_index = mi
        return rings

    def ellipsoid(self, center, radii, region, mat, n=28, rows=16, xf=None, y_from=None, y_to=None,
                  squash_top=0.0):
        """A closed ellipsoid. y_from/y_to (as fractions -1..1 of the Y radius) clip it to a band and close the
        bottom with a flat lid, which is how the hair caps and hats are made."""
        rx, ry, rz = radii
        lo = -1.0 if y_from is None else y_from
        hi = 1.0 if y_to is None else y_to
        th_lo = math.acos(max(-1.0, min(1.0, -lo)))     # angle from the bottom pole
        th_hi = math.acos(max(-1.0, min(1.0, -hi)))
        pts, rad = [], []
        for k in range(rows + 1):
            th = th_lo + (th_hi - th_lo) * k / rows
            yy = -math.cos(th)
            s = math.sin(th)
            if squash_top and yy > 0:
                s *= 1.0 + squash_top * yy * (1.0 - yy)
            pts.append(Vector(center) + V(0, ry * yy, 0))
            rad.append((rx * s, rz * s))
        d0 = 0.0 if y_from is not None else None
        d1 = 0.0 if y_to is not None else None
        # full poles use a real dome; clipped ends use a flat lid
        if y_from is None:
            pts[0] = pts[0] + V(0, 0.0001, 0)
            rad[0] = (rx * 0.02, rz * 0.02)
        if y_to is None:
            rad[-1] = (rx * 0.02, rz * 0.02)
        return self.sweep(pts, rad, region, [mat] * (len(pts) - 1), n=n, up=V(0, 0, 1),
                          dome0=0.0 if y_from is not None else 0.0, dome1=0.0, xf=xf)

    def torus(self, center, rx, rz, tube, region, mat, n=48, m=14, xf=None, tube_z=None):
        rid = self._region(region)
        rings = []
        tz = tube if tube_z is None else tube_z
        for i in range(n):
            a = 2.0 * math.pi * i / n
            radial = V(math.cos(a), 0, math.sin(a))
            base = Vector(center) + V(rx * math.cos(a), 0, rz * math.sin(a))
            row = []
            for j in range(m):
                b = 2.0 * math.pi * j / m
                q = base + radial * (tube * math.cos(b)) + V(0, tz * math.sin(b), 0)
                if xf is not None:
                    q = xf @ q
                row.append(self._vert(q, rid))
            rings.append(row)
        mi = MAT_INDEX[mat]
        for i in range(n):
            for j in range(m):
                f = self.bm.faces.new((rings[i][j], rings[(i + 1) % n][j], rings[(i + 1) % n][(j + 1) % m], rings[i][(j + 1) % m]))
                f.material_index = mi

    def finish(self, angle_deg=48.0):
        bmesh.ops.recalc_face_normals(self.bm, faces=self.bm.faces[:])
        bmesh.ops.remove_doubles(self.bm, verts=[v for v in self.bm.verts], dist=1e-6)
        for f in self.bm.faces:
            f.smooth = True


def to_blender(p):
    return (p[0], -p[2], p[1])
