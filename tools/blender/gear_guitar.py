"""Electric guitar and bass. Both are built by build_neck_instrument(); the spec dict carries what differs
(body outline, scale length, headstock, pickups). Neck position, tilt and body centre come from rig.json so the
instrument lines up with the performer's hands: the picking hand floats 2-3 cm over the strings at the body,
the fretting hand wraps the back of the neck at 55 % (guitar) / 40 % (bass) of the neck length.

Local frame of the instrument: u along the neck from the heel (u=0), v up across the neck, w out of the front face.
"""
import math

from mathutils import Matrix, Vector

from kit_gear import (RIG, V, Gear, catmull, ccw, frame, inset_outline, rrect, SLOT)


class Loc:
    """Instrument-local (u, v, w) -> character space."""

    def __init__(self, n0, n1):
        self.n0 = Vector(n0)
        self.a = (Vector(n1) - Vector(n0)).normalized()
        self.m = frame(self.n0, self.a, V(0, 0, 1))
        self.rot = self.m.to_3x3()

    def p(self, u, v, w=0.0):
        return self.m @ V(u, v, w)

    def d(self, u, v, w):
        return self.rot @ V(u, v, w)

    @property
    def w(self):
        return self.rot @ V(0, 0, 1)

    @property
    def v(self):
        return self.rot @ V(0, 1, 0)


def smoothstep(a, b, x):
    t = max(0.0, min(1.0, (x - a) / (b - a)))
    return t * t * (3 - 2 * t)


def fret_u(spec, i):
    return spec["nut"] - spec["scale"] * (1.0 - 2.0 ** (-i / 12.0))


def build_neck_instrument(g, role, spec):
    r = RIG["roles"][role]
    L = Loc(r["neck"][0], r["neck"][1])
    nut, bridge = spec["nut"], spec["bridge"]
    nstr = spec["strings"]
    bt = spec["body_t"]  # half thickness of the body

    # ---------------------------------------------------------------- body: three layers with a cream binding
    outline = [Vector(p) for p in catmull(spec["outline"], per=9, closed=True)]
    outline = ccw(outline)
    inner = inset_outline(outline, 0.0034)
    g.slab(L.m, outline, -bt, bt * 0.20, "paint", rb=bt * 0.30, rt=0.0012)
    g.slab(L.m, outline, bt * 0.20 - 0.0003, bt * 0.20 + 0.0032, "cream", rb=0.0010, rt=0.0010)
    g.slab(L.m, inner, bt * 0.20 + 0.0020, bt, "paint", rb=0.0010, rt=bt * 0.28)

    # pickguard
    guard = ccw([Vector(p) for p in catmull(spec["guard"], per=8, closed=True)])
    g.slab(L.m, guard, bt - 0.0004, bt + 0.0018, "paint2", rb=0.0008, rt=0.0010)
    top = bt + 0.0018

    # ---------------------------------------------------------------- neck
    stations = [-0.02, 0.15, 0.35, nut]
    widths = [spec["hw_heel"], spec["hw_heel"] - 0.0006, spec["hw_nut"] + 0.0016, spec["hw_nut"] + 0.0004]
    thick = [0.0120, 0.0118, 0.0112, 0.0104]
    g.tube([L.p(u, 0, 0) for u in stations], [(w, t) for w, t in zip(widths, thick)], "wood",
           segs=22, up=L.w, p=2.5, ends="flat")
    # fretboard
    hw0, hw1 = spec["hw_heel"] + 0.0012, spec["hw_nut"] + 0.0006
    board = [V(0.015, -hw0), V(nut, -hw1), V(nut, hw1), V(0.015, hw0)]
    g.slab(L.m, board, 0.0030, 0.0128, "dark", rb=0.0012, rt=0.0016, n=3)
    # frets
    def half_width(u):
        return hw0 + (hw1 - hw0) * (u - 0.015) / (nut - 0.015)

    i = 1
    while fret_u(spec, i) > 0.026:
        u = fret_u(spec, i)
        h = half_width(u) + 0.0004
        g.tube([L.p(u, -h, 0.0130), L.p(u, h, 0.0130)], (0.0013, 0.0009), "metal", segs=8, up=L.w, ends="round",
               round_n=1)
        i += 1
    n_frets = i - 1
    # inlay dots between frets
    for k in spec["dots"]:
        if k > n_frets:
            continue
        u = 0.5 * (fret_u(spec, k) + fret_u(spec, k - 1))
        offsets = (-0.0065, 0.0065) if k % 12 == 0 else (0.0,)
        for dv in offsets:
            g.cyl(L.p(u, dv, 0.0124), L.w, 0.0034, 0.0012, "cream", round_=0.0004, segs=18)
    # nut
    g.box((nut + 0.0016, 0, 0.0128), (0.0042, 2 * hw1 + 0.0004, 0.0062), "cream", r=0.0010, segs=2, xf=L.m)

    # ---------------------------------------------------------------- headstock
    hs = ccw([Vector(p) for p in catmull(spec["head"], per=8, closed=True)])
    g.slab(L.m, hs, -0.0066, 0.0058, "paint", rb=0.0016, rt=0.0012)
    veneer = inset_outline(hs, 0.0036)
    g.slab(L.m, veneer, 0.0050, 0.0072, "dark", rb=0.0004, rt=0.0012)
    g.box(spec["logo"], (0.040, 0.007, 0.0010), "cream", r=0.0003, segs=1,
          xf=L.m @ Matrix.Translation(V(0, 0, 0.0072)))
    for tx, tv, side in spec["tuners"]:
        post = L.p(tx, tv, 0.0)
        g.cyl(post - L.w * 0.0125, L.w, 0.0036, 0.0230, "metal", round_=0.0008, segs=14)
        g.cyl(L.p(tx, tv, 0.0072), L.w, 0.0050, 0.0030, "metal", round_=0.0008, segs=14)
        # shaft out the side to a rounded paddle
        edge = spec["head_edge"](tx, side)
        g.cyl(L.p(tx, tv, -0.002), L.d(0, side, 0), 0.0022, abs(edge - tv) + 0.0150, "metal", segs=10)
        g.box((tx, side * (abs(edge) + 0.0175), -0.002), (0.0150, 0.0050, 0.0120), "cream", r=0.0022, segs=2, xf=L.m)

    # ---------------------------------------------------------------- bridge, pickups, knobs
    bz = top
    g.box((bridge + 0.004, 0, bz + 0.0020), (0.0160, spec["bridge_w"], 0.0040), "metal", r=0.0012, segs=2, xf=L.m)
    g.box((bridge - 0.016, 0, bz + 0.0012), (0.0120, spec["bridge_w"] * 0.9, 0.0024), "metal", r=0.0010, segs=2, xf=L.m)
    for k in range(nstr):
        v = (k - (nstr - 1) / 2) * spec["sp_bridge"]
        g.box((bridge + 0.0035, v, bz + 0.0050), (0.0070, 0.0072, 0.0050), "dark", r=0.0010, segs=2, xf=L.m)
    spec["pickups"](g, L, top)
    for (ku, kv) in spec["knobs"]:
        g.cyl(L.p(ku, kv, top), L.w, 0.0098, 0.0124, "dark", round_=0.0026, segs=28)
        g.cyl(L.p(ku, kv, top + 0.0123), L.w, 0.0070, 0.0012, "metal", round_=0.0004, segs=24)
        g.box((ku, kv + 0.0030, top + 0.0132), (0.0016, 0.0050, 0.0008), "cream", r=0.0002, segs=1, xf=L.m)
    spec["extras"](g, L, top)

    # ---------------------------------------------------------------- strings
    for k in range(nstr):
        vb = (k - (nstr - 1) / 2) * spec["sp_bridge"]
        vn = (k - (nstr - 1) / 2) * spec["sp_nut"]
        rad = spec["string_r"][0] + (spec["string_r"][1] - spec["string_r"][0]) * k / max(1, nstr - 1)
        pa = L.p(bridge + 0.0035, vb, bz + 0.0075)
        pb = L.p(nut + 0.0008, vn, 0.0140)
        mid = (pa + pb) * 0.5
        g.tube([pa, mid, pb], rad, "metal", segs=6, up=L.w, ends="flat")

    # ---------------------------------------------------------------- strap
    pin_tail = L.p(spec["pin_tail"][0], spec["pin_tail"][1], 0.0)
    pin_horn = L.p(spec["pin_horn"][0], spec["pin_horn"][1], 0.0)
    for pin in (pin_tail, pin_horn):
        g.sphere(pin, 0.0062, "metal", scale=(1, 1, 1), n=8, segs=14)
    strap(g, role, pin_horn, pin_tail)
    return L


def strap(g, role, pin_horn, pin_tail):
    hips = RIG["roles"][role]["hips_y"]
    k = hips - 0.80
    path = [
        pin_horn,
        V(0.150, 1.080 + k, 0.116),
        V(0.116, 1.180 + k, 0.090),
        V(0.099, 1.270 + k, 0.076),
        V(0.093, 1.333 + k, 0.034),
        V(0.093, 1.338 + k, -0.032),
        V(0.099, 1.268 + k, -0.092),
        V(0.042, 1.140 + k, -0.104),
        V(-0.060, 1.000 + k, -0.100),
        V(-0.145, 0.870 + k, -0.060),
        V(-0.172, 0.810 + k, 0.020),
        V(-0.166, 0.775 + k, 0.100),
        pin_tail,
    ]
    dense = catmull(path, per=7, closed=False)
    ups = []
    for p in dense:
        radial = V(p.x * 1.0, 0.0, (p.z + 0.004) * 1.6)
        if radial.length < 1e-6:
            radial = V(0, 0, 1)
        radial.normalize()
        s = smoothstep(1.255 + k, 1.325 + k, p.y)
        n = (radial * (1 - s) + V(0, 1, 0) * s).normalized()
        ups.append(n)
    g.tube(dense, (0.0205, 0.0022), "dark", segs=10, ups=ups, p=4.0, ends="round", round_n=2)
    g.tube(dense, (0.0070, 0.0030), "paint2", segs=10, ups=ups, p=4.0, ends="flat")


# ----------------------------------------------------------------------------------------------------------------
# guitar
# ----------------------------------------------------------------------------------------------------------------

def guitar_pickups(g, L, top):
    for pu in (-0.082, -0.190):
        g.box((pu, 0, top + 0.0040), (0.0420, 0.0780, 0.0080), "dark", r=0.0034, segs=3, xf=L.m)
        g.box((pu, 0, top + 0.0083), (0.0350, 0.0710, 0.0020), "metal", r=0.0008, segs=2, xf=L.m)
        for row in (-1, 1):
            for k in range(6):
                v = (k - 2.5) * 0.0104
                g.cyl(L.p(pu + row * 0.0100, v, top + 0.0092), L.w, 0.0027, 0.0030, "dark", round_=0.0008, segs=10)


def guitar_extras(g, L, top):
    # toggle switch on the upper bout
    g.box((-0.135, 0.092, top + 0.0020), (0.0240, 0.0110, 0.0040), "metal", r=0.0016, segs=2, xf=L.m)
    g.cyl(L.p(-0.135, 0.092, top + 0.0040), L.d(0.0, 0.25, 1.0), 0.0030, 0.0200, "metal", round_=0.0010, segs=10)
    g.sphere(L.p(-0.135, 0.092 + 0.0050, top + 0.0230), 0.0058, "cream", n=8, segs=12)


GUITAR = dict(
    nut=0.600, bridge=-0.255, scale=0.855, strings=6, body_t=0.0240, hw_heel=0.0222, hw_nut=0.0188,
    sp_bridge=0.0104, sp_nut=0.0072, bridge_w=0.066, string_r=(0.0013, 0.0006),
    dots=[3, 5, 7, 9, 12, 15, 17],
    outline=[(-0.362, 0.0), (-0.353, -0.092), (-0.303, -0.148), (-0.232, -0.162), (-0.165, -0.138), (-0.118, -0.106),
             (-0.074, -0.116), (-0.026, -0.128), (0.020, -0.116), (0.034, -0.060), (0.040, -0.026), (0.040, 0.026),
             (0.054, 0.082), (0.036, 0.122), (-0.010, 0.138), (-0.066, 0.126), (-0.114, 0.104), (-0.165, 0.124),
             (-0.232, 0.150), (-0.303, 0.140), (-0.353, 0.088)],
    guard=[(-0.300, -0.060), (-0.255, -0.112), (-0.200, -0.126), (-0.145, -0.100), (-0.088, -0.100), (-0.040, -0.074),
           (-0.034, 0.012), (-0.070, 0.082), (-0.128, 0.086), (-0.180, 0.058), (-0.240, 0.044), (-0.300, 0.034)],
    head=[(0.592, -0.0200), (0.640, -0.0290), (0.700, -0.0410), (0.745, -0.0420), (0.772, -0.0230), (0.778, 0.0),
          (0.772, 0.0230), (0.745, 0.0420), (0.700, 0.0410), (0.640, 0.0290), (0.592, 0.0200)],
    logo=(0.660, 0.0, 0.0),
    tuners=[(0.665, 0.0245, 1), (0.705, 0.0275, 1), (0.745, 0.0270, 1),
            (0.665, -0.0245, -1), (0.705, -0.0275, -1), (0.745, -0.0270, -1)],
    head_edge=lambda u, side: side * (0.029 + 0.011 * smoothstep(0.64, 0.70, u)),
    pickups=guitar_pickups,
    knobs=[(-0.205, -0.112), (-0.252, -0.118), (-0.299, -0.104)],
    extras=guitar_extras,
    pin_tail=(-0.357, 0.0), pin_horn=(0.050, 0.100),
)


def build_guitar():
    g = Gear("guitar")
    build_neck_instrument(g, "guitar", GUITAR)
    return g
