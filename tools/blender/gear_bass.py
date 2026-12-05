"""Four string bass: longer scale, slimmer offset body, split + single-coil pickups, four tuners on one side."""
from mathutils import Vector

from gear_guitar import V, Gear, build_neck_instrument, smoothstep


def bass_pickups(g, L, top):
    # split-coil: two staggered halves
    for k, (du, dv) in enumerate(((-0.118, -0.0155), (-0.098, 0.0155))):
        g.box((du, dv, top + 0.0038), (0.0200, 0.0370, 0.0076), "dark", r=0.0032, segs=3, xf=L.m)
        g.box((du, dv, top + 0.0079), (0.0150, 0.0330, 0.0018), "metal", r=0.0008, segs=2, xf=L.m)
        for j in range(2):
            v = dv + (j - 0.5) * 0.0165
            g.cyl(L.p(du, v, top + 0.0088), L.w, 0.0036, 0.0030, "dark", round_=0.0010, segs=12)
    # single-coil near the bridge
    g.box((-0.196, 0, top + 0.0036), (0.0300, 0.0700, 0.0072), "dark", r=0.0030, segs=3, xf=L.m)
    g.box((-0.196, 0, top + 0.0075), (0.0240, 0.0640, 0.0018), "metal", r=0.0008, segs=2, xf=L.m)
    for k in range(4):
        v = (k - 1.5) * 0.0165
        g.cyl(L.p(-0.196, v, top + 0.0084), L.w, 0.0030, 0.0030, "dark", round_=0.0008, segs=10)


def bass_extras(g, L, top):
    g.box((-0.292, 0.060, top + 0.0012), (0.0300, 0.0120, 0.0024), "metal", r=0.0008, segs=2, xf=L.m)


def _edge(u, side):
    return 0.0405


BASS = dict(
    nut=0.780, bridge=-0.255, scale=1.035, strings=4, body_t=0.0250, hw_heel=0.0238, hw_nut=0.0198,
    sp_bridge=0.0170, sp_nut=0.0106, bridge_w=0.074, string_r=(0.0021, 0.0011),
    dots=[3, 5, 7, 9, 12, 15],
    outline=[(-0.368, 0.0), (-0.360, -0.088), (-0.315, -0.134), (-0.250, -0.148), (-0.185, -0.126), (-0.140, -0.088),
             (-0.098, -0.092), (-0.050, -0.100), (-0.004, -0.088), (0.030, -0.060), (0.046, -0.024), (0.050, 0.026),
             (0.082, 0.092), (0.066, 0.124), (0.020, 0.126), (-0.040, 0.112), (-0.092, 0.098), (-0.150, 0.128),
             (-0.220, 0.152), (-0.292, 0.148), (-0.352, 0.092)],
    guard=[(-0.310, -0.050), (-0.262, -0.108), (-0.200, -0.118), (-0.150, -0.086), (-0.070, -0.082), (-0.040, -0.050),
           (-0.040, 0.034), (-0.075, 0.080), (-0.150, 0.092), (-0.220, 0.078), (-0.290, 0.070)],
    head=[(0.772, -0.0165), (0.800, -0.0215), (0.865, -0.0255), (0.925, -0.0230), (0.950, -0.0100), (0.952, 0.0050),
          (0.940, 0.0300), (0.905, 0.0420), (0.850, 0.0425), (0.800, 0.0400), (0.772, 0.0185)],
    logo=(0.860, -0.004, 0.0),
    tuners=[(0.806, 0.0215, 1), (0.842, 0.0225, 1), (0.878, 0.0225, 1), (0.914, 0.0215, 1)],
    head_edge=_edge,
    pickups=bass_pickups,
    knobs=[(-0.212, -0.100), (-0.260, -0.112), (-0.308, -0.098)],
    extras=bass_extras,
    pin_tail=(-0.364, 0.0), pin_horn=(0.074, 0.108),
)


def build_bass():
    g = Gear("bass")
    build_neck_instrument(g, "bass", BASS)
    return g
