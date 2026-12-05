"""61 key stage piano on an X stand with a sustain pedal.

Layout (character space, performer faces +Z): the performer stands at z=0 with the hands resting at x=+-0.20, y=1.01,
z=0.36. White key tops sit at y=0.950 and black key tops at y=0.968, so a resting hand hovers a few centimetres above
the keys and the +-0.045 m dips of the 'note' and 'chord' animations land on the keys. Key pitch is 0.0295 m, so the
keyboard is 1.062 m wide (x = -0.531 .. +0.531).
"""
import math

from mathutils import Matrix, Vector

from kit_gear import V, Gear, ccw, frame, rrect

WHITE_PITCH = 0.0295
WHITE_COUNT = 36
KEY_Z0, KEY_Z1 = 0.300, 0.480
WHITE_TOP, WHITE_BOTTOM = 0.950, 0.924
BLACK_TOP = 0.968
BODY_TOP = 0.925
BODY_BOTTOM = 0.855
TOPDOWN = frame((0, 0, 0), (1, 0, 0), (0, 1, 0))  # local (u, v, w) -> (x, y=w, z=-v)


def topdown_at(y, z=0.0):
    m = TOPDOWN.copy()
    m.translation = V(0, y, z)
    return m


def build_keys():
    g = Gear("keys")
    half = WHITE_PITCH * WHITE_COUNT / 2

    # ------------------------------------------------------------------ body
    body = rrect(0.0, -0.355, 0.585, 0.175, 0.052, per=6)
    g.slab(topdown_at(BODY_BOTTOM), body, 0.0, BODY_TOP - BODY_BOTTOM, "paint", rb=0.012, rt=0.007)
    # front lip in front of the keys
    lip = rrect(0.0, -0.512, 0.560, 0.024, 0.010, per=4)
    g.slab(topdown_at(BODY_TOP - 0.002), lip, 0.0, 0.016, "paint", rb=0.002, rt=0.006)
    # rear felt rail behind the keys
    g.box((0.0, 0.952, KEY_Z0 - 0.0075), (2 * half + 0.010, 0.040, 0.015), "rubber", r=0.004, segs=2)
    # underside glow strip on the front face
    g.box((0.0, BODY_BOTTOM + 0.028, 0.5305), (1.020, 0.007, 0.0030), "glow", r=0.0012, segs=1)

    # end cheeks (wood): rounded plates standing at both ends, wrapping the ends of the body.
    cheek = rrect(0.0, 0.0, 0.215, 0.082, 0.040, per=6)
    for sx in (-1, 1):
        # local u -> +Z, v -> +Y, w -> sx * X (outward)
        xf = Matrix(((0, 0, sx, sx * 0.585 - sx * 0.002), (0, 1, 0, 0.918), (1, 0, 0, 0.355), (0, 0, 0, 1)))
        g.slab(xf, cheek, 0.0, 0.043, "wood", rb=0.003, rt=0.010)
        g.cyl(V(sx * (0.585 + 0.0425), 0.918, 0.355), V(sx, 0, 0), 0.0105, 0.0035, "metal", round_=0.0012, segs=20)

    # ------------------------------------------------------------------ keys
    white_x = [(-half + (i + 0.5) * WHITE_PITCH) for i in range(WHITE_COUNT)]
    for x in white_x:
        g.box((x, (WHITE_TOP + WHITE_BOTTOM) / 2, (KEY_Z0 + KEY_Z1) / 2),
              (WHITE_PITCH - 0.0018, WHITE_TOP - WHITE_BOTTOM, KEY_Z1 - KEY_Z0), "cream", r=0.0028, segs=2)
    for i in range(WHITE_COUNT - 1):
        if i % 7 in (0, 1, 3, 4, 5):
            x = -half + (i + 1) * WHITE_PITCH
            bl = 0.100
            g.box((x, (BLACK_TOP + WHITE_TOP - 0.006) / 2 + 0.003, KEY_Z0 + bl / 2 + 0.002),
                  (0.0170, BLACK_TOP - WHITE_TOP + 0.014, bl), "dark", r=0.0030, segs=2)

    # ------------------------------------------------------------------ control panel (tilted back)
    tilt = math.radians(12.0)
    Mp = Matrix.Translation(V(0, 0.925, 0.245)) @ Matrix.Rotation(tilt, 4, "X")
    R3 = Mp.to_3x3()
    panel_outline = rrect(0.0, 0.0, 0.560, 0.066, 0.022, per=5)
    g.slab(Mp @ TOPDOWN, panel_outline, 0.0, 0.030, "dark", rb=0.003, rt=0.006)
    top = 0.030
    n = R3 @ V(0, 1, 0)

    def pp(x, h, dz=0.0):
        return Mp @ V(x, h, dz)

    # knobs: two clusters, one on each side, bigger rotary at the centre-left
    knob_x = [-0.470, -0.405, -0.340, -0.275, 0.275, 0.340, 0.405, 0.470]
    for k, x in enumerate(knob_x):
        dz = 0.026 if k % 2 == 0 else -0.026
        g.cyl(pp(x, top, dz), n, 0.0105, 0.0150, "metal", round_=0.0030, segs=28)
        g.cyl(pp(x, top + 0.0148, dz), n, 0.0078, 0.0030, "dark", round_=0.0010, segs=22)
        g.box((x, top + 0.0176, dz + 0.0034), (0.0020, 0.0006, 0.0070), "cream", r=0.0002, segs=1, xf=Mp)
    # one large rotary
    g.cyl(pp(-0.130, top, 0.0), n, 0.0215, 0.0170, "paint2", round_=0.0060, segs=36)
    g.cyl(pp(-0.130, top + 0.0168, 0.0), n, 0.0150, 0.0030, "dark", round_=0.0014, segs=30)
    g.box((-0.130, top + 0.0206, 0.0075), (0.0030, 0.0008, 0.0150), "cream", r=0.0002, segs=1, xf=Mp)
    # display window with three lit bars
    g.slab(Mp @ TOPDOWN @ Matrix.Translation(V(0.05, 0, 0)), rrect(0, 0, 0.082, 0.032, 0.008, per=4), top - 0.0004,
           top + 0.0032, "metal", rb=0.0006, rt=0.0012)
    g.slab(Mp @ TOPDOWN @ Matrix.Translation(V(0.05, 0, 0)), rrect(0, 0, 0.076, 0.026, 0.006, per=4), top + 0.0024,
           top + 0.0046, "dark", rb=0.0004, rt=0.0008)
    for k in range(3):
        g.box((0.05 + (k - 1) * 0.044, top + 0.0056, 0.0), (0.030, 0.0010, 0.0090), "glow", r=0.0003, segs=1, xf=Mp)
    # a row of buttons beside the display
    for k in range(5):
        g.box((0.170 + k * 0.0235, top + 0.0040, 0.0), (0.0170, 0.0080, 0.0170), "paint2" if k == 0 else "cream",
              r=0.0030, segs=2, xf=Mp)
    # pitch and mod wheels in a slot at the left end of the keys
    g.slab(topdown_at(BODY_TOP - 0.001), rrect(-0.558, -0.375, 0.026, 0.060, 0.010, per=4), 0.0, 0.0030, "dark",
           rb=0.0008, rt=0.0012)
    for k, dz in enumerate((0.352, 0.398)):
        g.cyl(V(-0.566, 0.9345, dz), V(1, 0, 0), 0.0270, 0.0130, "rubber", round_=0.0040, segs=32)

    # ------------------------------------------------------------------ stand
    top_y = BODY_BOTTOM + 0.006
    for z in (0.325, 0.500):
        a = [V(-0.36, top_y, z), V(0.52, 0.014, z)]
        b = [V(0.36, top_y, z), V(-0.52, 0.014, z)]
        g.tube(a, 0.0110, "metal", segs=18, up=V(0, 0, 1), ends="round")
        g.tube(b, 0.0110, "metal", segs=18, up=V(0, 0, 1), ends="round")
        mid = (a[0] + a[1]) * 0.5
        g.cyl(V(0, mid.y, z - 0.020), V(0, 0, 1), 0.0200, 0.040, "dark", round_=0.0060, segs=24)
        for sx in (-1, 1):
            g.cyl(V(sx * 0.52, 0.0, z), V(0, 1, 0), 0.0200, 0.014, "rubber", round_=0.0050, segs=20)
            g.box((sx * 0.36, BODY_BOTTOM - 0.008, z), (0.050, 0.016, 0.036), "dark", r=0.005, segs=2)
    g.tube([V(0, 0.4385, 0.325), V(0, 0.4385, 0.500)], 0.0105, "metal", segs=14, up=V(1, 0, 0), ends="round")
    for sx in (-1, 1):
        g.tube([V(sx * 0.36, BODY_BOTTOM - 0.002, 0.325), V(sx * 0.36, BODY_BOTTOM - 0.002, 0.500)], 0.0090, "metal",
               segs=12, up=V(1, 0, 0), ends="round")

    # ------------------------------------------------------------------ sustain pedal
    ped = rrect(0.0, 0.0, 0.040, 0.085, 0.020, per=5)
    xf = Matrix.Translation(V(-0.20, 0.0, 0.22)) @ Matrix.Rotation(math.radians(-8), 4, "X") @ TOPDOWN
    g.slab(Matrix.Translation(V(-0.20, 0.0, 0.22)) @ TOPDOWN, rrect(0, 0, 0.046, 0.092, 0.022, per=5), 0.0, 0.012,
           "dark", rb=0.003, rt=0.005)
    g.slab(xf @ Matrix.Translation(V(0, 0, 0.012)), ped, 0.0, 0.010, "metal", rb=0.002, rt=0.004)
    return g
