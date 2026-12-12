"""Synthetic fidelity controls for small, disjoint solids without cavities.

Voxel indices denote centres. Both the affine output and the mesh are in mm.
No self-intersection checks, real-data thresholds or production dependencies.
"""

from dataclasses import dataclass

import numpy as np
from scipy import ndimage
from scipy.sparse import csr_matrix
from scipy.sparse.csgraph import connected_components, maximum_bipartite_matching


@dataclass(frozen=True)
class Fidelity:
    source_volume_mm3: float
    volume_ratio: float
    source_centroid_mm: tuple[float, float, float]
    mesh_centroid_mm: tuple[float, float, float]
    centroid_drift_mm: float
    matched_components: int


def _shells(vertices, faces):
    """Join faces across edges, requiring exactly one use in each direction."""
    if (vertices.ndim != 2 or vertices.shape[1] != 3 or not np.isfinite(vertices).all()
            or faces.ndim != 2 or faces.shape[1] != 3 or not len(faces)
            or not np.issubdtype(faces.dtype, np.integer)
            or faces.min() < 0 or faces.max() >= len(vertices)):
        raise ValueError("Expected finite vertices and valid indexed triangles")

    owner = {}
    for i, (a, b, c) in enumerate(faces):
        for edge in ((a, b), (b, c), (c, a)):
            if edge in owner or edge[0] == edge[1]:
                raise ValueError("Non-manifold edge or inconsistent winding")
            owner[edge] = i

    rows, cols = [], []
    for (a, b), i in owner.items():
        if (b, a) not in owner:
            raise ValueError("Open mesh")
        rows.append(i)
        cols.append(owner[b, a])
    graph = csr_matrix((np.ones(len(rows)), (rows, cols)), shape=(len(faces), len(faces)))
    count, labels = connected_components(graph, directed=False)
    for i in range(count):
        yield vertices[faces[labels == i]]


def _solid_properties(triangles):
    # Integrate signed tetrahedra relative to a nearby vertex to reduce
    # cancellation. Preserve signs within a shell, then take its absolute volume.
    origin = triangles[0, 0]
    a, b, c = (triangles - origin).transpose(1, 0, 2)
    if np.any(np.all(np.cross(b - a, c - a) == 0, axis=1)):
        raise ValueError("Degenerate triangle")
    weights = np.einsum("ij,ij->i", a, np.cross(b, c))
    volume = abs(weights.sum()) / 6
    if not np.isfinite(volume) or volume == 0:
        raise ValueError("Expected a finite nonzero solid volume")
    centroid = origin + np.average(a + b + c, weights=weights, axis=0) / 4
    return volume, centroid


def _inside(point, triangles):
    # A closed shell subtends a signed solid angle of ±4π inside and 0 outside.
    rays = triangles - point
    lengths = np.linalg.norm(rays, axis=2)
    if np.any(lengths == 0):
        return False
    a, b, c = (rays / lengths[..., None]).transpose(1, 0, 2)
    numerator = np.einsum("ij,ij->i", a, np.cross(b, c))
    denominator = 1 + (a * b + b * c + c * a).sum(axis=1)
    angle = 2 * np.arctan2(numerator, denominator).sum()
    return np.isclose(abs(angle), 4 * np.pi)


def _matches(shells, centres, labels, source_count):
    """Pair each shell with at most one six-connected source and vice versa."""
    overlaps = np.zeros((len(shells), source_count), dtype=bool)
    for row, triangles in enumerate(shells):
        lo = triangles.min(axis=(0, 1))
        hi = triangles.max(axis=(0, 1))
        candidates = np.all((lo < centres) & (centres < hi), axis=1)
        for point, label in zip(centres[candidates], labels[candidates]):
            if not overlaps[row, label - 1] and _inside(point, triangles):
                overlaps[row, label - 1] = True
    pairs = maximum_bipartite_matching(csr_matrix(overlaps), perm_type="column")
    return int(np.count_nonzero(pairs >= 0))


def measure_fidelity(mask, affine, vertices, faces) -> Fidelity:
    """Compare a Boolean mask to closed triangle shells by mass and spatial inclusion."""
    mask = np.asarray(mask)
    affine = np.asarray(affine, dtype=float)
    if mask.ndim != 3 or mask.dtype != bool or not mask.any():
        raise ValueError("Expected a nonempty 3D Boolean mask")
    if (affine.shape != (4, 4) or not np.isfinite(affine).all()
            or not np.array_equal(affine[3], [0, 0, 0, 1])):
        raise ValueError("Expected a finite index-to-mm affine")

    linear = affine[:3, :3]
    centres = np.argwhere(mask) @ linear.T + affine[:3, 3]
    source_volume = len(centres) * abs(np.linalg.det(linear))
    if not np.isfinite(source_volume) or source_volume == 0:
        raise ValueError("Expected a finite nonzero source volume")
    source_centroid = centres.mean(axis=0)

    shells = list(_shells(np.asarray(vertices, dtype=float), np.asarray(faces)))
    volumes, centroids = zip(*map(_solid_properties, shells))
    mesh_centroid = np.average(centroids, weights=volumes, axis=0)
    labels, count = ndimage.label(mask)
    return Fidelity(
        source_volume_mm3=float(source_volume),
        volume_ratio=float(sum(volumes) / source_volume),
        source_centroid_mm=tuple(source_centroid),
        mesh_centroid_mm=tuple(mesh_centroid),
        centroid_drift_mm=float(np.linalg.norm(mesh_centroid - source_centroid)),
        matched_components=_matches(shells, centres, labels[mask], count),
    )
