"""Prepare the supplied Milk Frog sculpture, painted face and single shared Godot rig.
Run with numpy, scipy, pillow and manifold3d. Input GLB and attribution are in this repo.
"""

import json
import struct
from io import BytesIO
from pathlib import Path

import manifold3d as manifold
import numpy as np
from frog_correctives import corrective_shapes, vertex_normals
from PIL import Image
from scipy.sparse import coo_matrix
from scipy.sparse.csgraph import connected_components, dijkstra

ROOT = Path(__file__).resolve().parents[2]
DEST = ROOT / "assets/concert/milk_frog"
SCALE = 1.62
GROUND = 0.143


def godot(p):
    return (p - [0, 0, GROUND])[:, [0, 2, 1]] * [SCALE, SCALE, -SCALE]


def network(points, faces):
    edges = np.unique(
        np.sort(faces[:, [0, 1, 1, 2, 2, 0]].reshape(-1, 2), axis=1), axis=0
    )
    a, b = edges.T
    length = np.linalg.norm(points[a] - points[b], axis=1)
    graph = coo_matrix((length, (a, b)), shape=(len(points), len(points))).tocsr()
    return graph + graph.T


def sculpt():
    raw = (ROOT / "tools/concert/source/milk_frog.glb").read_bytes()
    n = struct.unpack_from("<I", raw, 12)[0]
    doc = json.loads(raw[20 : 20 + n])
    data = raw[28 + n :]

    def read(index):
        a = doc["accessors"][index]
        v = doc["bufferViews"][a["bufferView"]]
        size = {"SCALAR": 1, "VEC3": 3}[a["type"]]
        return np.frombuffer(
            data,
            {5126: "<f4", 5123: "<u2", 5125: "<u4"}[a["componentType"]],
            count=a["count"] * size,
            offset=v.get("byteOffset", 0) + a.get("byteOffset", 0),
        ).reshape(-1, size)

    prim = doc["meshes"][0]["primitives"][0]
    points, index = np.unique(
        read(prim["attributes"]["POSITION"]).round(6), axis=0, return_inverse=True
    )
    faces = index.ravel()[read(prim["indices"]).ravel()].reshape(-1, 3)
    _, island = connected_components(network(points, faces), directed=False)
    faces = faces[island[faces[:, 0]] == np.bincount(island).argmax()]
    ids, tris = np.unique(faces, return_inverse=True)
    body = manifold.Manifold(
        manifold.Mesh(
            np.ascontiguousarray(points[ids], np.float32),
            np.ascontiguousarray(tris.reshape(-1, 3), np.uint32),
        )
    )
    # Open the fused inner-arm seam only; its rounded top preserves the shoulder socket.
    seam = [
        (0.232, 0.602, 0.002),
        (0.234, 0.632, 0.005),
        (0.230, 0.678, 0.008),
        (0.222, 0.716, 0.009),
        (0.213, 0.753, 0.010),
        (0.195, 0.787, 0.009),
        (0.179, 0.813, 0.006),
        (0.170, 0.829, 0.001),
    ]
    for sign in [-1, 1]:
        left = [(sign * (x - r), z) for x, z, r in seam]
        right = [(sign * (x + r), z) for x, z, r in reversed(seam)]
        outline = np.array(left + right)
        cross = manifold.CrossSection([outline], manifold.FillRule.EvenOdd)
        cutter = cross.extrude(0.66).rotate((90, 0, 0)).translate((0, 0.33, 0))
        body = body - cutter
    if body.status() != manifold.Error.NoError:
        raise RuntimeError(body.status())
    mesh = body.to_mesh()
    p = np.array(mesh.vert_properties[:, :3], dtype=float)
    f = np.array(mesh.tri_verts, dtype=int)
    # Manifold preserves sharp CSG boundaries as duplicate vertices. Weld for harmonic skinning.
    p, idx = np.unique(p.round(6), axis=0, return_inverse=True)
    f = idx.ravel()[f]
    return p, f, doc["asset"]["extras"]


def joints():
    bones = []

    def add(name, parent, x, y, z):
        bones.append((name, parent, np.array([x, y, z])))

    add("Hips", None, 0, 0.019, 0.524)
    add("Spine", "Hips", 0, 0.02, 0.699)
    add("Belly", "Spine", 0, -0.136, 0.64)
    add("Chest", "Spine", 0, 0.030, 0.823)
    add("Neck", "Chest", 0, 0.020, 0.965)
    add("Head", "Neck", 0, 0.012, 1.055)
    add("Jaw", "Head", 0, -0.122, 1.068)
    for suffix, sign in [("L", 1), ("R", -1)]:

        def b(n, parent, x, y, z, suffix=suffix, sign=sign):
            add(
                n + suffix,
                parent if parent in ("Head", "Chest", "Hips") else parent + suffix,
                sign * x,
                y,
                z,
            )

        b("Eye", "Head", 0.062, -0.106, 1.128)
        b("Clavicle", "Chest", 0.095, 0.027, 0.851)
        b("UpperArm", "Clavicle", 0.175, 0.039, 0.851)
        b("ForeArm", "UpperArm", 0.271, 0.041, 0.697)
        b("Hand", "ForeArm", 0.264, -0.043, 0.555)
        b("Palm", "Hand", 0.258, -0.052, 0.532)
        # The sculpt has three curled digits and an opposed thumb on each hand.
        for finger, x, y, z in [
            ("Thumb", 0.239, -0.077, 0.539),
            ("Index", 0.254, -0.071, 0.517),
            ("Middle", 0.260, -0.052, 0.510),
            ("Outer", 0.259, -0.035, 0.514),
        ]:
            b(finger, "Palm", x, y, z)
            b(finger + "Tip", finger, x - 0.012, y - 0.004, z - 0.016)
        b("Thigh", "Hips", 0.104, 0.019, 0.455)
        b("Shin", "Thigh", 0.133, 0.022, 0.329)
        b("Foot", "Shin", 0.150, 0.039, 0.196)
        b("Ball", "Foot", 0.169, -0.003, 0.162)
        for k, x, y in [
            ("ToeInner", 0.160, -0.088),
            ("ToeMiddle", 0.192, -0.100),
            ("ToeOuter", 0.222, -0.068),
        ]:
            b(k, "Ball", x, y, 0.157)
    # Helpers rotate through half a joint's angle, maintaining the round
    # silhouette where a bend would otherwise collapse under linear skinning.
    locations = {name: point for name, _, point in bones}
    for side in ("L", "R"):
        for helper, joint, parent in [
            ("ElbowDeform", "ForeArm", "UpperArm"),
            ("WristDeform", "Hand", "ForeArm"),
            ("KneeDeform", "Shin", "Thigh"),
        ]:
            add(helper + side, parent + side, *locations[joint + side])
    return bones


def smooth(lo, hi, v):
    t = np.clip((v - lo) / (hi - lo), 0, 1)
    return t * t * (3 - 2 * t)


def mid_joint(blend):
    # Split a standard two-bone blend across a half-angle deformation bone.
    return 1.78 * blend * (1 - blend)


def skin(points, graph, bones, arm):
    """Bind adjacent joints over broad transitions and lock the painted face to Head."""
    index = {name: i for i, (name, _, _) in enumerate(bones)}
    location = {name: point for name, _, point in bones}
    weights = np.zeros((len(points), len(bones)))
    x, y, z = points.T

    def assign(name, weight):
        weights[:, index[name]] += weight

    def project(origin, direction):
        direction = direction / np.linalg.norm(direction)
        return np.einsum("ij,j->i", points - origin, direction)

    def surface_distance(mask):
        return dijkstra(
            graph, directed=False, indices=np.flatnonzero(mask), min_only=True
        )

    # The source sculpture's arms sit flush against its belly. Measure on the cut
    # surface so the two sides of the axilla have independent weight gradients.
    torso_distance = surface_distance(
        ((arm < 0.01) & (z < 0.76)) | (abs(x) < 0.105) | (z > 0.965)
    )
    remaining = np.ones(len(points))
    for side, sign in [("L", 1), ("R", -1)]:
        arm_distance = surface_distance((arm > 0.99) & (z < 0.765) & (sign * x > 0))
        socket_width = np.maximum(torso_distance + arm_distance, 0.195)
        across_socket = 0.5 + 0.5 * (torso_distance - arm_distance) / socket_width
        shoulder = smooth(0.06, 0.94, across_socket) * smooth(0.10, 0.217, sign * x)
        remaining -= shoulder

        def joint(name, side=side):
            return location[name + side]

        elbow_ray = joint("Hand") - joint("UpperArm")
        wrist_ray = joint("Palm") - joint("ForeArm")
        to_forearm = smooth(-0.060, 0.059, project(joint("ForeArm"), elbow_ray))
        to_hand = smooth(-0.040, 0.036, project(joint("Hand"), wrist_ray))
        socket = (1 - to_forearm) * 0.48 * smooth(0.35, 0.78, 1 - shoulder)
        elbow_blend = mid_joint(to_forearm)
        wrist_blend = mid_joint(to_hand)
        upper = shoulder * (1 - to_forearm - 0.5 * elbow_blend)
        lower = shoulder * (to_forearm - 0.5 * elbow_blend)
        assign("Clavicle" + side, upper * socket)
        assign("UpperArm" + side, upper * (1 - socket))
        assign("ElbowDeform" + side, shoulder * elbow_blend)
        assign("ForeArm" + side, lower * (1 - to_hand - 0.5 * wrist_blend))
        assign("WristDeform" + side, lower * wrist_blend)

        hand = lower * (to_hand - 0.5 * wrist_blend)
        digits = ["Thumb", "Index", "Middle", "Outer"]
        tips = [joint(name + "Tip") for name in digits]
        digit_distances = np.linalg.norm(points[:, None, :] - tips, axis=2)
        shares = np.exp(
            -(
                ((digit_distances - digit_distances.min(axis=1, keepdims=True)) / 0.014)
                ** 2
            )
        )
        shares /= shares.sum(axis=1, keepdims=True)
        digit_weight = hand * (1 - smooth(0.511, 0.549, z)) * 0.72
        palm_share = smooth(-0.025, 0.023, project(joint("Palm"), wrist_ray)) * 0.72
        assign("Hand" + side, (hand - digit_weight) * (1 - palm_share))
        assign("Palm" + side, (hand - digit_weight) * palm_share)
        for i, name in enumerate(digits):
            flex = smooth(
                -0.021, 0.008, project(joint(name + "Tip"), tips[i] - joint(name))
            )
            assign(name + side, digit_weight * shares[:, i] * (1 - flex))
            assign(name + "Tip" + side, digit_weight * shares[:, i] * flex)

    # Thigh weighting fades into the pelvis well above the crotch. The far leg
    # has no influence over the opposite foot or its side of the pelvis.
    legs = remaining * (1 - smooth(0.388, 0.533, z))
    for side, sign in [("L", 1), ("R", -1)]:
        leg = legs * smooth(-0.045, 0.045, x * sign)
        to_shin = 1 - smooth(0.272, 0.397, z)
        to_foot = 1 - smooth(0.171, 0.251, z)
        to_ball = 1 - smooth(-0.071, 0.018, y)
        knee_blend = mid_joint(to_shin)
        shin = leg * (to_shin - 0.5 * knee_blend)
        assign("Thigh" + side, leg * (1 - to_shin - 0.5 * knee_blend))
        assign("KneeDeform" + side, leg * knee_blend)
        assign("Shin" + side, shin * (1 - to_foot))
        foot = shin * to_foot
        assign("Foot" + side, foot * (1 - to_ball))
        # The toes share the sculpted foot webbing. The ball owns the toe roll.
        assign("Ball" + side, foot * to_ball)

    remaining -= legs
    to_spine = smooth(0.49, 0.76, z)
    to_chest = smooth(0.69, 0.91, z)
    to_head = smooth(0.901, 1.017, z)
    neck = smooth(0.875, 0.969, z) * (1 - to_head)
    body = remaining * (1 - to_head - neck)
    belly = 0.49 * (1 - smooth(-0.092, 0.045, y))
    belly *= smooth(0.493, 0.615, z) * (1 - smooth(0.701, 0.820, z))
    assign("Hips", body * (1 - to_spine))
    assign("Spine", body * to_spine * (1 - to_chest) * (1 - belly))
    assign("Belly", body * to_spine * (1 - to_chest) * belly)
    assign("Chest", body * to_spine * to_chest)
    assign("Neck", remaining * neck)
    assign("Head", remaining * to_head)

    # Surface averaging removes changes in the gradient from uneven sculpt
    # tessellation. Keep the unmodified head for the eyes and mouth painted on it.
    adjacent = graph.copy()
    adjacent.data = 1 / np.maximum(adjacent.data, 0.003)
    adjacent = adjacent.multiply(1 / np.maximum(adjacent.sum(axis=1), 0.001)).tocsr()
    for _ in range(4):
        weights = 0.45 * weights + 0.55 * (adjacent @ weights)
    painted_head = z >= 1.023
    weights[painted_head] = 0.0
    weights[painted_head, index["Head"]] = 1.0
    order = np.argsort(-weights, axis=1, kind="stable")[:, :5]
    strongest = np.take_along_axis(weights, order, axis=1)
    packed = strongest[:, :4] - strongest[:, 4:]
    order = order[:, :4]
    totals = packed.sum(axis=1, keepdims=True)
    if not np.all(np.isfinite(totals) & (totals > 0)):
        raise ValueError("The skin contains vertices without valid weights")
    packed /= totals
    return order, packed


def arm_membership(points, graph):
    cut = np.where(points[:, 2] < 0.824)[0]
    _, components = connected_components(graph[cut][:, cut], directed=False)
    arm = np.zeros(len(points))
    for i in range(components.max() + 1):
        ids = cut[components == i]
        if abs(points[ids, 0].mean()) > 0.20:
            arm[ids] = 1
    arm = np.maximum(
        arm,
        (
            smooth(0.148, 0.233, abs(points[:, 0]))
            * smooth(0.786, 0.855, points[:, 2])
            * (1 - smooth(0.85, 0.948, points[:, 2]))
        ),
    )
    return arm


GOLD = [237.0, 169.0, 56.0]


def coat_texture():
    # The front, back and hands use separate UV islands. Painting the oval in
    # texture space gives the cream bib a continuous edge even in a close-up.
    size = 768
    row, col = np.mgrid[0:size, 0:size]
    u = (col + 0.5) / size
    x = (u - 0.5) * 0.72
    z = 1.24 - (row + 0.5) / size * 1.12
    r = (x / 0.201) ** 2 + ((z - 0.681) / 0.192) ** 2
    cream = 1 - smooth(0.978, 1.018, r)
    rgb = np.broadcast_to(GOLD, (size, size, 3)).copy()
    rgb += (np.array([234, 191, 126]) - GOLD) * cream[:, :, None]
    dark = np.maximum(
        (1 - smooth(0.540, 0.609, z)) * (u < 0.055), 1 - smooth(0.164, 0.240, z)
    )
    rgb += (np.array([92, 67, 32]) - rgb) * dark[:, :, None]
    buf = BytesIO()
    Image.fromarray(np.uint8(rgb)).save(buf, format="PNG", optimize=True)
    return buf.getvalue()


def face_texture():
    size = 768
    row, col = np.mgrid[0:size, 0:size]
    x = (col + 0.5) / size * 0.28 - 0.14
    z = 1.23 - (row + 0.5) / size * 0.24
    rgb = np.broadcast_to(GOLD, (size, size, 3)).copy()

    def paint(c, mask):
        nonlocal rgb
        rgb = rgb * (1 - mask[:, :, None]) + np.array(c) * mask[:, :, None]

    for sign in (-1, 1):
        dx = x * sign - 0.064
        dz = z - 1.130
        r = ((dx + 0.12 * dz) / 0.0255) ** 2 + (dz / 0.0301) ** 2
        paint([212, 182, 108], 1 - smooth(0.95, 1.08, r))
        paint([205, 215, 142], 1 - smooth(0.81, 0.99, r))
        iris = ((dx + 0.002) / 0.021) ** 2 + ((dz - 0.0007) / 0.0245) ** 2
        paint([139, 176, 103], 1 - smooth(0.85, 1.0, iris))
        pupil = ((dx + 0.0038) / 0.0148) ** 2 + ((dz - 0.0006) / 0.0178) ** 2
        paint([22, 28, 19], 1 - smooth(0.85, 1, pupil))
        glint = ((dx + 0.007) / 0.0033) ** 2 + ((dz - 0.009) / 0.0038) ** 2
        paint([247, 245, 210], (1 - smooth(0.72, 1.0, glint)) * 0.82)
    smile = 1.0674 + 0.0050 * (x / 0.040) ** 2
    mask = (1 - smooth(0.00085, 0.0025, np.abs(z - smile))) * (
        1 - smooth(0.035, 0.043, np.abs(x))
    )
    paint([80, 53, 26], mask)
    buf = BytesIO()
    Image.fromarray(np.uint8(rgb)).save(buf, format="PNG", optimize=True)
    return buf.getvalue()


def author():
    p, f, credit = sculpt()
    bones = joints()
    graph = network(p, f)
    arm = arm_membership(p, graph)
    joints_4, w = skin(p, graph, bones, arm)
    v = godot(p)
    n = vertex_normals(v, f)
    references_path = ROOT / "tools/concert/source/milk_frog_poses.json"
    references = json.loads(references_path.read_text())
    morphs = corrective_shapes(p, v, f, graph, bones, joints_4, w, references)
    c = p[f].mean(1)
    face = (c[:, 2] > 1.012) & (c[:, 1] < -0.045) & (abs(c[:, 0]) < 0.12)
    # Split only along the material boundary. Each surface keeps its own normals/UV island.
    d = {
        "asset": {
            "version": "2.0",
            "generator": "Kaliope Milk Frog rig",
            "copyright": credit["author"] + " | CC BY 4.0",
            "extras": credit,
        },
        "scene": 0,
        "scenes": [{"nodes": [0, len(bones)]}],
        "nodes": [],
        "buffers": [{}],
        "bufferViews": [],
        "accessors": [],
    }
    buf = bytearray()

    def view(raw):
        buf.extend(bytes(-len(buf) % 4))
        i = len(d["bufferViews"])
        d["bufferViews"].append(
            {"buffer": 0, "byteOffset": len(buf), "byteLength": len(raw)}
        )
        buf.extend(raw)
        return i

    def arr(a, t, kind):
        dtype = {5126: "<f4", 5125: "<u4", 5123: "<u2", 5121: "u1"}[t]
        a = np.ascontiguousarray(a, dtype=dtype)
        i = len(d["accessors"])
        m = {
            "bufferView": view(a.tobytes()),
            "componentType": t,
            "count": len(a),
            "type": kind,
        }
        if kind == "VEC3":
            m.update(min=a.min(0).tolist(), max=a.max(0).tolist())
        d["accessors"].append(m)
        return i

    zero_morphs = {}

    def morph_accessor(delta):
        # A corrective touches only a small patch. Keep the glTF zero-filled
        # outside that patch when serializing its morph target.
        changed = np.flatnonzero(np.any(np.abs(delta) > 1e-6, axis=1))
        if not len(changed):
            if len(delta) not in zero_morphs:
                zero_morphs[len(delta)] = arr(delta, 5126, "VEC3")
            return zero_morphs[len(delta)]
        values = np.ascontiguousarray(delta[changed], dtype="<f4")
        use_short_indices = len(delta) <= 65536
        ids = changed.astype("<u2" if use_short_indices else "<u4")
        index = len(d["accessors"])
        d["accessors"].append(
            {
                "componentType": 5126,
                "count": len(delta),
                "type": "VEC3",
                "min": np.minimum(0, values.min(0)).tolist(),
                "max": np.maximum(0, values.max(0)).tolist(),
                "sparse": {
                    "count": len(changed),
                    "indices": {
                        "bufferView": view(ids.tobytes()),
                        "componentType": 5123 if use_short_indices else 5125,
                    },
                    "values": {"bufferView": view(values.tobytes())},
                },
            }
        )
        return index

    names = [s[0] for s in bones]
    bind = godot(np.array([s[2] for s in bones]))
    ib = []
    poses = []
    for i, (name, parent, q) in enumerate(bones):
        local = bind[i] - (bind[names.index(parent)] if parent else 0)
        node = {"name": name, "translation": local.tolist()}
        kids = [k for k, b in enumerate(bones) if b[1] == name]
        if kids:
            node["children"] = kids
        d["nodes"].append(node)
        m = np.eye(4)
        m[:3, 3] = -bind[i]
        ib.append(m.T.flatten())
        poses.append(
            f'bones/{i}/name = "{name}"\nbones/{i}/parent = {names.index(parent) if parent else -1}\nbones/{i}/rest = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, '
            + ", ".join(f"{t:.7f}" for t in local)
            + ")\n"
            + f"bones/{i}/enabled = true\nbones/{i}/position = Vector3("
            + ", ".join(f"{t:.7f}" for t in local)
            + f")\nbones/{i}/rotation = Quaternion(0, 0, 0, 1)\nbones/{i}/scale = Vector3(1, 1, 1)"
        )
    d["nodes"].append({"name": "MilkFrogSurface", "mesh": 0, "skin": 0})
    d["skins"] = [
        {
            "name": "MilkFrog",
            "skeleton": 0,
            "joints": list(range(len(bones))),
            "inverseBindMatrices": arr(ib, 5126, "MAT4"),
        }
    ]
    d["images"] = [
        {
            "name": "PaintedFace",
            "mimeType": "image/png",
            "bufferView": view(face_texture()),
        }
    ]
    d["images"].append(
        {
            "name": "OchrePalette",
            "mimeType": "image/png",
            "bufferView": view(coat_texture()),
        }
    )
    d["textures"] = [{"source": 0}, {"source": 1}]
    d["materials"] = [
        {
            "name": "OchreCoat",
            "pbrMetallicRoughness": {
                "roughnessFactor": 0.78,
                "metallicFactor": 0,
                "baseColorTexture": {"index": 1},
            },
        },
        {
            "name": "PaintedFace",
            "pbrMetallicRoughness": {
                "baseColorTexture": {"index": 0},
                "roughnessFactor": 0.57,
                "metallicFactor": 0,
            },
        },
    ]
    prims = []
    for mi, mask in enumerate([~face, face]):
        cut_faces = f[mask]
        if mi == 0:
            # Split UVs where a limb meets the upper torso, preserving normal continuity.
            island = np.where(
                arm[cut_faces].mean(axis=1) > 0.52,
                1,
                np.where(p[cut_faces, 1].mean(axis=1) > 0, 2, 0),
            )
            packed = cut_faces * 3 + island[:, None]
            pairs, idx = np.unique(packed, return_inverse=True)
            ids, island = pairs // 3, pairs % 3
            u = np.where(
                island == 1, 0.022, np.where(island == 2, 0.965, 0.5 + p[ids, 0] / 0.72)
            )
            body_uv = np.c_[u, (1.24 - p[ids, 2]) / 1.12]
        else:
            ids, idx = np.unique(cut_faces, return_inverse=True)
        a = {
            "POSITION": arr(v[ids], 5126, "VEC3"),
            "NORMAL": arr(n[ids], 5126, "VEC3"),
            "JOINTS_0": arr(joints_4[ids], 5121, "VEC4"),
            "WEIGHTS_0": arr(w[ids], 5126, "VEC4"),
        }
        if mi == 0:
            a["TEXCOORD_0"] = arr(body_uv, 5126, "VEC2")
        else:
            a["TEXCOORD_0"] = arr(
                np.c_[(p[ids, 0] + 0.14) / 0.28, (1.23 - p[ids, 2]) / 0.24],
                5126,
                "VEC2",
            )
        primitive = {
            "material": mi,
            "attributes": a,
            "indices": arr(idx.ravel(), 5123, "SCALAR"),
        }
        if morphs:
            primitive["targets"] = [
                {
                    "POSITION": morph_accessor(delta[ids]),
                    "NORMAL": morph_accessor(normal[ids]),
                }
                for delta, normal in morphs.values()
            ]
        prims.append(primitive)
    mesh = {"name": "MilkFrog", "primitives": prims}
    if morphs:
        mesh["extras"] = {"targetNames": list(morphs)}
        mesh["weights"] = [0.0] * len(morphs)
    d["meshes"] = [mesh]
    buf.extend(bytes(-len(buf) % 4))
    d["buffers"][0]["byteLength"] = len(buf)
    raw = json.dumps(d, separators=(",", ":")).encode()
    raw += b" " * (-len(raw) % 4)
    (DEST / "milk_frog.glb").write_bytes(
        struct.pack("<4sII", b"glTF", 2, 28 + len(raw) + len(buf))
        + struct.pack("<I4s", len(raw), b"JSON")
        + raw
        + struct.pack("<I4s", len(buf), b"BIN\0")
        + buf
    )
    scene = """[gd_scene format=3]

[ext_resource type="PackedScene" path="res://assets/concert/milk_frog/milk_frog.glb" id="model"]
[ext_resource type="Script" path="res://scripts/rig/concert_skin.gd" id="skin"]

[node name="Skeleton" type="Skeleton3D"]
"""
    scene += (
        "\n".join(poses)
        + '\n\n[node name="Body" type="MeshInstance3D" parent="."]\nskeleton = NodePath("..")\nscript = ExtResource("skin")\ncharacter = ExtResource("model")\n'
    )
    if references:
        keys = []
        for ref in references:
            q = ", ".join(f"{v:.7f}" for v in ref["rotation"])
            keys.append(f'&"{ref["name"]}": ["{ref["bone"]}", Quaternion({q})]')
        scene += "pose_references = {\n" + ",\n".join(keys) + "\n}\n"
    (ROOT / "scenes/band/milk_frog_rig.tscn").write_text(scene)
    print(
        f"{len(f)} triangles, {len(bones)} rig bones, {len(p)} vertices, {sum(arm > 0.98)} arm vertices"
    )


if __name__ == "__main__":
    author()
