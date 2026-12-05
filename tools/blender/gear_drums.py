"""Full drum kit: kick with pedal, snare, two rack toms, floor tom, hi-hat, crash, throne. No sticks (the sticks are
attached to the hands in Godot).

Drum head heights come from rig.json pads: the batter head surface is PADS.y + 0.02 and the stick tip, held at
wrist + (0, -0.14, +0.26), meets it exactly. Toms and snare tilt slightly toward the player, but head centres stay put.
"""
import math

from mathutils import Matrix, Vector

from kit_gear import RIG, V, Gear, axis_frame, loop_rrect, rrect, frame

PADS = {k: Vector(v) for k, v in RIG["pads"].items()}
KICK = Vector(RIG["kick"])
HEAD_UP = 0.020  # head surface above the pad centre


def _head_top(pad):
    return PADS[pad] + V(0, HEAD_UP, 0)


def shell_drum(g, centre, r, depth, tilt_deg=0.0, tilt_axis=(1, 0, 0), lugs=8, shell="paint", rim_h=0.0125,
               hoop_r=None, bottom_rim=True, segs=64, heads=True):
    """A drum whose batter head top is at `centre` (world), shell hanging below it. Axis is +Y tilted by tilt_deg."""
    R = Matrix.Rotation(math.radians(tilt_deg), 4, Vector(tilt_axis))
    base = Matrix.Translation(centre) @ R
    ax = (R.to_3x3() @ V(0, 1, 0))
    xf = base @ Matrix.Rotation(-math.pi / 2, 4, "X")  # local +Z -> world +Y (lathe axis)
    xf = base @ Matrix.Rotation(math.pi / 2, 4, "X") @ Matrix.Rotation(0, 4, "Z")
    # lathe about local Z, so build in a frame where local Z is the drum axis (world +Y after tilt)
    f = axis_frame(centre, ax)
    hoop_r = hoop_r or r + 0.0045
    # batter head: slightly domed disc with a thin ring
    top_loop = [(0.0, 0.0), (r - 0.012, 0.0), (r - 0.0035, 0.0006), (r, -0.0020)]
    # shell (outer wall with chamfered ends) from just under the head to depth
    wall = loop_rrect(r - 0.0050, r + 0.0010, -depth, -0.0045, 0.0022)
    g.lathe(f, wall, shell, segs=segs, closed=True)
    if heads:
        g.lathe(f, [(0.0, 0.0006), (r * 0.18, 0.0011), (r - 0.012, 0.0003), (r - 0.006, -0.0030), (0.0, -0.0030)], "cream",
                segs=segs, closed=False)
        g.lathe(f, [(0.0, -0.0030), (r - 0.006, -0.0030), (r - 0.012, 0.0003), (r * 0.18, 0.0011), (0.0, 0.0006)], "cream",
                segs=segs, closed=False) if False else None
    # top hoop: a rounded rectangular ring
    g.lathe(f, loop_rrect(r - 0.0060, hoop_r, -rim_h * 0.78, 0.0006, 0.0034), "metal", segs=segs, closed=True)
    if bottom_rim:
        g.lathe(f, loop_rrect(r - 0.0055, hoop_r, -depth - 0.0020, -depth + rim_h * 0.70, 0.0034), "metal", segs=segs,
                closed=True)
    # lugs: small cylinders on the shell between the hoops, with a bolt reaching up to the top hoop
    for k in range(lugs):
        a = math.tau * (k + 0.5) / lugs
        c, s = math.cos(a), math.sin(a)
        mid = -depth * 0.5
        g.box((c * (r + 0.0042), s * (r + 0.0042), mid), (0.0140, 0.0140, depth - rim_h * 1.3), "metal", r=0.0040, segs=2,
              xf=f @ Matrix.Rotation(a, 4, "Z"))
        g.cyl(f @ V(c * (r + 0.0088), s * (r + 0.0088), -rim_h * 0.78), Vector((0, 0, 0)).__class__((0, 0, 0)) + (f.to_3x3() @ V(0, 0, 1)),
              0.0042, 0.0125, "metal", round_=0.0014, segs=12) if False else None
        g.cyl(f @ V(c * (r + 0.0066), s * (r + 0.0066), -rim_h * 0.78), f.to_3x3() @ V(0, 0, 1), 0.0046, rim_h * 0.78 + 0.0030,
              "metal", round_=0.0012, segs=12)
    return f


def build_throne(g):
    top = 0.300
    c = V(0.0, 0.0, -0.050)
    g.lathe(Matrix.Translation(c + V(0, top - 0.060, 0)) @ Matrix.Rotation(-math.pi / 2, 4, "X") @ Matrix.Rotation(0, 4, "Z"),
            [(0.0, 0.0), (0.0, 0.0)], "rubber", segs=4) if False else None
    f = axis_frame(c + V(0, top - 0.058, 0), V(0, 1, 0))
    # cushion: soft dome with piping
    prof = [(0.0, 0.0), (0.150, 0.0), (0.176, 0.014), (0.182, 0.034), (0.176, 0.050), (0.150, 0.0585), (0.090, 0.0620),
            (0.0, 0.0630)]
    g.lathe(f, prof, "paint2", segs=64)
    g.lathe(f, loop_rrect(0.179, 0.186, 0.026, 0.0345, 0.0030), "cream", segs=64, closed=True)
    # seat pan
    g.lathe(f, [(0.0, -0.014), (0.168, -0.014), (0.174, -0.008), (0.174, 0.001), (0.0, 0.001)], "dark", segs=48)
    # post and clamp
    g.cyl(c + V(0, 0.175, 0), V(0, 1, 0), 0.0155, 0.070, "metal", round_=0.0040, segs=24)
    g.cyl(c + V(0, 0.160, 0), V(0, 1, 0), 0.0215, 0.020, "dark", round_=0.0060, segs=24)
    # three legs with feet
    for k in range(3):
        a = math.radians(90 + k * 120)
        d = V(math.cos(a), 0, math.sin(a))
        g.tube([c + V(0, 0.170, 0) + d * 0.015, c + d * 0.285 + V(0, 0.020, 0)], 0.0120, "metal", segs=14, up=V(0, 1, 0),
               ends="round")
        g.cyl(c + d * 0.285, V(0, 1, 0), 0.0215, 0.018, "rubber", round_=0.0060, segs=18)


def build_kick(g):
    r, depth = 0.275, 0.350
    c = KICK
    f = axis_frame(c + V(0, 0, 0.160), V(0, 0, 1))  # batter side faces the player (+Z)... resonant head faces the camera
    # shell axis is z; resonant head (front, with the ring logo) faces +Z toward the audience
    f = axis_frame(c + V(0, 0, depth / 2), V(0, 0, 1))
    wall = loop_rrect(r - 0.0060, r + 0.0010, -depth, 0.0, 0.0030)
    g.lathe(f, wall, "paint", segs=72, closed=True)
    # front resonant head with a ring logo and an off-centre port
    g.lathe(f, [(0.0, 0.0010), (r * 0.30, 0.0016), (r - 0.016, 0.0008), (r - 0.008, -0.0030), (0.0, -0.0030)], "cream", segs=72)
    g.lathe(f, loop_rrect(0.100, 0.118, 0.0014, 0.0050, 0.0016), "paint2", segs=64, closed=True)
    g.lathe(f, loop_rrect(0.050, 0.060, 0.0014, 0.0040, 0.0012), "paint2", segs=48, closed=True)
    g.lathe(f, loop_rrect(0.0, 0.020, 0.0010, 0.0050, 0.0016), "paint2", segs=32, closed=True) if False else None
    # hoops (front, back)
    g.lathe(f, loop_rrect(r - 0.0050, r + 0.0075, -0.0360, 0.0090, 0.0050), "paint2", segs=72, closed=True)
    g.lathe(f, loop_rrect(r - 0.0050, r + 0.0075, -depth - 0.0090, -depth + 0.0360, 0.0050), "paint2", segs=72, closed=True)
    # tension rods: 8 around, with lugs on the shell
    for k in range(8):
        a = math.tau * (k + 0.5) / 8
        c_, s_ = math.cos(a), math.sin(a)
        rot = f @ Matrix.Rotation(a, 4, "Z")
        g.box((r + 0.0060, 0.0, -depth / 2), (0.0160, 0.0140, depth - 0.050), "metal", r=0.0045, segs=2, xf=rot)
        g.cyl(f @ V(c_ * (r + 0.0100), s_ * (r + 0.0100), -0.0100), f.to_3x3() @ V(0, 0, 1), 0.0052, 0.0165, "metal",
              round_=0.0016, segs=12)
        g.cyl(f @ V(c_ * (r + 0.0100), s_ * (r + 0.0100), -depth + 0.0090), f.to_3x3() @ V(0, 0, -1), 0.0052, 0.0165, "metal",
              round_=0.0016, segs=12)
    # bass drum spurs (two angled legs) and a pair of claw hooks on the hoop
    for sx in (-1, 1):
        base = c + V(sx * (r - 0.040), -r + 0.060, depth / 2 - 0.080)
        g.box(base, (0.050, 0.040, 0.060), "dark", r=0.010, segs=2)
        g.tube([base + V(0, -0.010, 0.020), base + V(sx * 0.100, -0.050, 0.230), base + V(sx * 0.160, -0.045, 0.300)],
               0.0095, "metal", segs=14, up=V(0, 1, 0), ends="round")
        g.cyl(base + V(sx * 0.160, -0.045, 0.300) - V(0, 0.003, 0), V(0, 1, 0), 0.0200, 0.018, "rubber", round_=0.0050, segs=16)


def build_kick_pedal(g):
    c = KICK
    foot_z = 0.600  # where the right foot rests (rig FootR z)
    # footboard
    board = rrect(0.0, 0.0, 0.040, 0.105, 0.016, per=5)
    xf = Matrix.Translation(V(-0.100, 0.020, 0.600)) @ Matrix.Rotation(math.radians(-14), 4, "X") @ frame(V(0, 0, 0), (1, 0, 0), (0, 1, 0))
    g.slab(xf @ Matrix.Translation(V(0, 0, 0)), board, 0.0, 0.0075, "metal", rb=0.0015, rt=0.0030)
    g.box((-0.100, 0.016, 0.585), (0.090, 0.0040, 0.200), "rubber", r=0.0015, segs=1,
          xf=Matrix.Translation(V(0, 0, 0)) @ Matrix.Rotation(0, 4, "X")) if False else None
    g.box((-0.100, 0.0125, 0.640), (0.100, 0.020, 0.085), "dark", r=0.005, segs=2)
    # heel plate and base
    g.box((-0.100, 0.0070, 0.760), (0.112, 0.014, 0.120), "dark", r=0.005, segs=2)
    # spring housing and beater arm up to the kick head
    g.cyl(V(-0.100, 0.015, 0.735), V(0, 1, 0), 0.0200, 0.140, "metal", round_=0.0060, segs=20)
    g.tube([V(-0.100, 0.130, 0.735), V(-0.100, 0.250, 0.775), V(-0.100, 0.305, 0.790)], 0.0075, "metal", segs=12,
           up=V(1, 0, 0), ends="round")
    g.sphere(V(-0.100, 0.320, 0.795), 0.0300, "dark", n=14, segs=24, scale=(1, 1, 1))
    g.tube([V(-0.100, 0.060, 0.610), V(-0.100, 0.070, 0.700), V(-0.100, 0.100, 0.740)], 0.0075, "metal", segs=10,
           up=V(1, 0, 0), ends="round")
    # clamp onto the bass drum hoop
    g.box((-0.100, 0.020, 0.805), (0.080, 0.050, 0.030), "dark", r=0.008, segs=2)


def build_hihat(g):
    p = _head_top("hat")
    top = p.y + 0.005  # cymbal top surface
    x, z = p.x, p.z
    # cymbals: thin shallow cone with a bell, lathed from a profile
    def cymbal(y, r, flip):
        sg = -1.0 if flip else 1.0
        prof = [(0.0, 0.0), (0.030, 0.0), (0.050, 0.007 * sg), (0.058, 0.0090 * sg), (0.060, 0.0090 * sg) if False else (0.060, 0.0060 * sg),
                (0.140, 0.0050 * sg), (r - 0.003, 0.0030 * sg), (r, 0.0022 * sg), (r, 0.0017 * sg), (r - 0.003, 0.0013 * sg),
                (0.140, 0.0034 * sg), (0.060, 0.0044 * sg), (0.052, 0.0054 * sg), (0.030, -0.0001 * sg), (0.0, -0.0001 * sg)]
        g.lathe(axis_frame(V(x, y, z), V(0, 1, 0)), prof, "metal" if not flip else "metal", segs=72)
    g.lathe(axis_frame(V(x, top - 0.034, z), V(0, 1, 0)), [(0.0, 0.0), (0.0, 0.0)], "metal", segs=3) if False else None
    cymbal(top - 0.0100, 0.152, False)
    cymbal(top - 0.0480, 0.152, True)
    # clutch and cap
    g.cyl(V(x, top - 0.052, z), V(0, 1, 0), 0.0105, 0.058, "metal", round_=0.0030, segs=20)
    g.cyl(V(x, top - 0.0050, z), V(0, 1, 0), 0.0185, 0.0150, "dark", round_=0.0050, segs=24)
    # stand: tube down to a tripod and the pedal
    g.cyl(V(x, 0.060, z), V(0, 1, 0), 0.0105, top - 0.060 - 0.050, "metal", round_=0.0020, segs=16)
    g.cyl(V(x, 0.380, z), V(0, 1, 0), 0.0145, 0.055, "dark", round_=0.0040, segs=18)
    g.cyl(V(x, 0.060, z), V(0, 1, 0), 0.0250, 0.050, "dark", round_=0.0080, segs=20)
    for k in range(3):
        a = math.radians(210 + k * 120 + 30)
        d = V(math.cos(a), 0, math.sin(a))
        g.tube([V(x, 0.075, z) + d * 0.020, V(x, 0.014, z) + d * 0.260], 0.0100, "metal", segs=12, up=V(0, 1, 0), ends="round")
        g.cyl(V(x, 0.0, z) + d * 0.260, V(0, 1, 0), 0.0200, 0.016, "rubber", round_=0.0050, segs=16)
    # pedal footboard toward the player's left foot (rig FootL rests at x=0.28, z=0.30)
    g.slab(Matrix.Translation(V(0.28, 0.0, 0.30)) @ frame(V(0, 0, 0), (1, 0, 0), (0, 1, 0)), rrect(0, 0, 0.040, 0.100, 0.016, per=5),
           0.0, 0.0140, "dark", rb=0.003, rt=0.005) if False else None
    g.box((0.28, 0.0075, 0.300), (0.085, 0.015, 0.190), "dark", r=0.006, segs=2)
    g.box((0.28, 0.0155, 0.300), (0.070, 0.004, 0.175), "rubber", r=0.0015, segs=1)
    g.tube([V(0.28, 0.020, 0.230), V(x, 0.050, z - 0.020)], 0.0075, "metal", segs=10, up=V(0, 1, 0), ends="round")


def build_crash(g):
    p = _head_top("crash")
    x, y, z = p.x, p.y, p.z
    # larger, domed with concentric lathe grooves
    r = 0.255
    prof = [(0.0, 0.0), (0.020, 0.0)]
    prof += [(0.040, 0.0200), (0.055, 0.0330)] if False else []
    prof = [(0.0, 0.000), (0.014, 0.0000), (0.042, 0.0140), (0.056, 0.0210), (0.066, 0.0100), (0.090, 0.0020)]
    n = 22
    for k in range(n + 1):
        u = k / n
        rr = 0.090 + (r - 0.090) * u
        h = 0.0020 - 0.0120 * u + 0.0007 * math.sin(u * 40.0)  # sag toward the rim with fine grooves
        prof.append((rr, h))
    prof += [(r, -0.0105), (r, -0.0130), (r - 0.004, -0.0138)]
    for k in range(n, -1, -1):
        u = k / n
        rr = 0.090 + (r - 0.090) * u
        h = 0.0020 - 0.0120 * u + 0.0007 * math.sin(u * 40.0) - 0.0030
        prof.append((rr - 0.004 * (1 - u) * 0.0, h))
    prof += [(0.070, -0.0100), (0.058, 0.0140), (0.044, 0.0080), (0.016, -0.0030), (0.0, -0.0030)]
    # tilt the cymbal forward a little (toward the player, rim lower at the front)
    tilt = Matrix.Rotation(math.radians(9), 4, "X")
    axis = tilt.to_3x3() @ V(0, 1, 0)
    # the stick tip must hit the top surface near radius 0.12 from the centre; place the cymbal centre slightly above the pad
    g.lathe(axis_frame(V(x, y + 0.012, z - 0.035), axis), prof, "metal", segs=96)
    g.cyl(V(x, y + 0.006, z - 0.035), axis, 0.0170, 0.026, "dark", round_=0.0050, segs=24)
    # stand
    sx, sz = x - 0.060, z - 0.150
    g.cyl(V(sx, 0.050, sz), V(0, 1, 0), 0.0125, y - 0.060 - 0.050, "metal", round_=0.0020, segs=16)
    g.cyl(V(sx, 0.70, sz), V(0, 1, 0), 0.0165, 0.045, "dark", round_=0.0040, segs=18)
    g.tube([V(sx, y - 0.060, sz), V(sx + 0.020, y - 0.030, sz + 0.080), V(x, y - 0.005, z - 0.035)], 0.0090, "metal", segs=12,
           up=V(0, 1, 0), ends="round")
    g.cyl(V(sx, y - 0.075, sz), V(0, 1, 0), 0.0200, 0.040, "dark", round_=0.0060, segs=20)
    for k in range(3):
        a = math.radians(90 + k * 120 + 15)
        d = V(math.cos(a), 0, math.sin(a))
        g.tube([V(sx, 0.075, sz) + d * 0.020, V(sx, 0.014, sz) + d * 0.380], 0.0110, "metal", segs=12, up=V(0, 1, 0),
               ends="round")
        g.cyl(V(sx, 0.0, sz) + d * 0.380, V(0, 1, 0), 0.0220, 0.016, "rubber", round_=0.0050, segs=16)


def build_snare(g):
    p = _head_top("snare")
    r, depth = 0.178, 0.150
    tilt = -4.0
    f = shell_drum(g, p, r, depth, tilt_deg=tilt, lugs=10, shell="paint", rim_h=0.0145, segs=72)
    # snare strainer on the side and throw-off lever
    g.box(f @ V(0, -r - 0.012, -depth * 0.55), (0.085, 0.0200, 0.050), "metal", r=0.0080, segs=2, xf=Matrix.Identity(4))
    g.cyl(f @ V(0.0, -r - 0.020, -depth * 0.55), f.to_3x3() @ V(0, -1, 0), 0.0105, 0.020, "dark", round_=0.0040, segs=18)
    g.tube([f @ V(0.0, -r - 0.028, -depth * 0.55), f @ V(0.0, -r - 0.050, -depth * 0.40)], 0.0045, "metal", segs=8, up=V(1, 0, 0),
           ends="round")
    # stand: basket with three arms and a tripod, to the floor
    top_y = (f @ V(0, 0, -depth)).y
    cx, cz = p.x, p.z
    g.cyl(V(cx, top_y - 0.080, cz), V(0, 1, 0), 0.0150, 0.080, "dark", round_=0.0040, segs=20)
    g.cyl(V(cx, 0.18, cz), V(0, 1, 0), 0.0130, top_y - 0.18 - 0.050, "metal", round_=0.0020, segs=16)
    g.cyl(V(cx, 0.380, cz), V(0, 1, 0), 0.0185, 0.050, "dark", round_=0.0040, segs=18)
    for k in range(3):
        a = math.radians(90 + k * 120)
        d = V(math.cos(a), 0, math.sin(a))
        g.tube([V(cx, top_y - 0.060, cz) + d * 0.015, V(cx, top_y - 0.010, cz) + d * (r - 0.028)], 0.0075, "metal", segs=10,
               up=V(0, 1, 0), ends="round")
        g.box(V(cx, top_y - 0.004, cz) + d * (r - 0.028), (0.030, 0.014, 0.020), "dark", r=0.004, segs=2,
              xf=Matrix.Rotation(-a, 4, "Y")) if False else None
        leg_a = math.radians(90 + k * 120 + 60)
        e = V(math.cos(leg_a), 0, math.sin(leg_a))
        g.tube([V(cx, 0.200, cz) + e * 0.020, V(cx, 0.014, cz) + e * 0.300], 0.0105, "metal", segs=12, up=V(0, 1, 0), ends="round")
        g.cyl(V(cx, 0.0, cz) + e * 0.300, V(0, 1, 0), 0.0200, 0.016, "rubber", round_=0.0050, segs=16)


def build_rack_toms(g):
    # shared mount on top of the kick drum
    top = KICK + V(0, 0.275, 0.045)
    g.box(top + V(0, 0.010, 0), (0.090, 0.030, 0.100), "dark", r=0.010, segs=2)
    for pad, side in (("tom1", -1), ("tom2", 1)):
        p = _head_top(pad)
        r, depth = 0.153, 0.150
        tilt = 11.0
        f = shell_drum(g, p, r, depth, tilt_deg=tilt, tilt_axis=(1, 0, 0), lugs=8, shell="paint", rim_h=0.0125, segs=64)
        # arm from the shared mount to a clamp on the shell
        clamp = f @ V(0, -r - 0.012, -depth * 0.5)
        g.box(clamp, (0.050, 0.030, 0.060), "dark", r=0.008, segs=2)
        g.tube([top + V(side * 0.010, 0.035, 0), top + V(side * 0.030, 0.090, -0.020), V(p.x, p.y - 0.115, p.z - 0.160),
                clamp + V(0, 0.0, -0.010)], 0.0085, "metal", segs=12, up=V(0, 0, 1), ends="round")
    g.cyl(top, V(0, 1, 0), 0.0200, 0.045, "dark", round_=0.0060, segs=20)
    g.cyl(top + V(0, 0.045, 0), V(0, 1, 0), 0.0145, 0.080, "metal", round_=0.0030, segs=16)


def build_floor_tom(g):
    p = _head_top("floor")
    r, depth = 0.200, 0.370
    f = shell_drum(g, p, r, depth, tilt_deg=0.0, lugs=10, shell="paint", rim_h=0.0140, segs=72)
    for k in range(3):
        a = math.radians(90 + k * 120 + 20)
        d = V(math.cos(a), 0, math.sin(a))
        top = V(p.x, p.y - depth * 0.55, p.z) + d * (r + 0.008)
        g.box(top, (0.050, 0.060, 0.034), "dark", r=0.010, segs=2, xf=Matrix.Rotation(-a, 4, "Y"))
        g.cyl(top + V(0, -0.020, 0) + d * 0.004, V(0, 1, 0), 0.0135, p.y - depth * 0.55 - 0.045, "metal", round_=0.0030, segs=14,
              top=0.0135)
        g.cyl(V(top.x, 0.0, top.z), V(0, 1, 0), 0.0220, 0.020, "rubber", round_=0.0060, segs=16)
        g.cyl(V(top.x, 0.020, top.z), V(0, 1, 0), 0.0155, 0.030, "dark", round_=0.0040, segs=16)
    # legs are rods from the lug brackets to the floor
    for k in range(3):
        a = math.radians(90 + k * 120 + 20)
        d = V(math.cos(a), 0, math.sin(a))
        top = V(p.x, p.y - depth * 0.55, p.z) + d * (r + 0.020)
        g.tube([top, V(top.x, 0.030, top.z)], 0.0115, "metal", segs=12, up=V(0, 1, 0), ends="round")


def build_drums():
    g = Gear("drums")
    build_throne(g)
    build_kick(g)
    build_kick_pedal(g)
    build_snare(g)
    build_rack_toms(g)
    build_floor_tom(g)
    build_hihat(g)
    build_crash(g)
    return g
