"""Build pose-space morphs for the milk frog from calibrated skinned poses."""

import numpy as np
from scipy.sparse import coo_matrix, diags
from scipy.sparse.linalg import splu


def vertex_normals(points, faces):
    normals = np.zeros_like(points)
    cross = np.cross(
        points[faces[:, 1]] - points[faces[:, 0]],
        points[faces[:, 2]] - points[faces[:, 0]],
    )
    for corner in faces.T:
        np.add.at(normals, corner, cross)
    return normals / np.maximum(np.linalg.norm(normals, axis=1, keepdims=True), 1e-12)


def repair_patch(rest, posed, graph, mask):
    """Rebuild near-rigid surface detail in a joint patch, with a pinned boundary."""
    a, b = graph.nonzero()
    edges = (a < b) & ((mask[a] > 0) | (mask[b] > 0))
    a, b = a[edges], b[edges]
    active = np.flatnonzero(mask > 0)
    rows = np.arange(len(a))
    incidence = coo_matrix(
        (
            np.tile([-1.0, 1.0], (len(rows), 1)).ravel(),
            (np.repeat(rows, 2), np.stack([a, b], axis=1).ravel()),
        ),
        shape=(len(rows), len(rest)),
    ).tocsr()
    rest_edges = incidence @ rest
    edge_weight = 1.0 / np.maximum(np.linalg.norm(rest_edges, axis=1), 0.0035)
    restricted = incidence[:, active]
    transpose = restricted.T.multiply(edge_weight).tocsr()
    laplacian = transpose @ restricted
    # Pin the edge of the patch over a band, with gentle regularization inside
    # so the repair cannot drag a hand off its prop or change the leg silhouette.
    pin = laplacian.diagonal() * (0.018 + 0.060 * (1 / mask[active] - 1))
    solve = splu((laplacian + diags(pin)).tocsc())
    rest_delta = incidence @ posed
    out = posed.copy()
    for _ in range(12):
        # Fit per-vertex rotations to the incident edges, then restore their
        # original lengths in those local frames with the seam vertices pinned.
        covariance = np.zeros((len(rest), 3, 3))
        outer = np.einsum("ni,nj,n->nij", incidence @ out, rest_edges, edge_weight)
        for vertex in (a, b):
            np.add.at(covariance, vertex, outer)
        u, _, vh = np.linalg.svd(covariance)
        u[:, :, -1] *= np.linalg.det(u @ vh)[:, None]
        rotation = u @ vh
        goal = np.einsum("nij,nj->ni", (rotation[a] + rotation[b]) * 0.5, rest_edges)
        out[active] = posed[active] + solve.solve(transpose @ (goal - rest_delta))
    delta = out - posed
    # Bound the sculpt displacement near thin edges of the cut armpit.
    scale = np.minimum(
        1, (0.046 * np.sqrt(mask)) / np.maximum(np.linalg.norm(delta, axis=1), 1e-9)
    )
    return delta * scale[:, None]


def corrective_shapes(points, vertices, faces, graph, bones, indices, weights, poses):
    if not poses:
        return {}
    locations = {name: point for name, _, point in bones}
    # Patch radii are in source mesh units and taper down at the anatomical seams.
    patches = {
        "UpperArm": (np.array([0.111, 0.170, 0.132]), np.array([0.014, 0, -0.008])),
        "ForeArm": (np.array([0.095, 0.111, 0.115]), np.zeros(3)),
        "Hand": (np.array([0.080, 0.087, 0.085]), np.array([0, 0.005, 0.006])),
        "Thigh": (np.array([0.115, 0.173, 0.125]), np.array([0.018, -0.005, 0.004])),
        "Shin": (np.array([0.100, 0.132, 0.112]), np.zeros(3)),
    }
    normals = vertex_normals(vertices, faces)
    results = {}
    for pose in poses:
        bone = pose["bone"]
        side = 1 if bone.endswith("L") else -1
        radii, offset = patches[bone[:-1]]
        center = locations[bone] + offset * [side, 1, 1]
        radius = np.linalg.norm((points - center) / radii, axis=1)
        mask = np.clip((1.0 - radius) / 0.53, 0.0, 1.0)
        mask = mask * mask * (3 - 2 * mask)
        mask[mask < 0.04] = 0
        # Store the repaired shape in bind space. Godot applies each morph
        # before skinning, so the patch follows the pose without moving bones.
        transforms = np.asarray([pose["skin"][name] for name, _, _ in bones])
        matrix = np.einsum(
            "vs,vsij->vij", weights, transforms[indices, :3, :].swapaxes(-1, -2)
        )
        translation = np.einsum("vs,vsi->vi", weights, transforms[indices, 3, :])
        posed = np.einsum("vij,vj->vi", matrix, vertices) + translation
        repair = repair_patch(vertices, posed, graph, mask)
        active = mask > 0
        delta = np.zeros_like(vertices)
        # Damp near singular mixtures to avoid spikes when a fold closes.
        m = matrix[active]
        mt = m.swapaxes(1, 2)
        delta[active] = np.linalg.solve(
            mt @ m + 0.005 * np.eye(3),
            mt @ repair[active, :, None],
        ).squeeze(-1)
        results[pose["name"]] = (
            delta,
            vertex_normals(vertices + delta, faces) - normals,
        )
    return results
