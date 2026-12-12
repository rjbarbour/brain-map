"""Test-only occupancy measurements on synthetic, axis-aligned XYZ grids."""

import numpy as np


def compare_shell_sampling(labels, affine, shell_ids, target_mm) -> dict:
    """Compare requested labels before and after origin-aligned subsampling.

    Inferior faces are grid-cell boundaries, not extracted surface bounds.
    """
    labels = np.asarray(labels)
    if (
        labels.ndim != 3
        or not labels.size
        or labels.dtype.kind not in "iu"
        or np.any(labels < 0)
    ):
        raise ValueError("expected a nonempty 3D array of nonnegative integers")

    affine = np.asarray(affine)
    if (
        affine.shape != (4, 4)
        or affine.dtype.kind not in "iuf"
        or not np.isfinite(affine).all()
        or not np.array_equal(affine[3], (0, 0, 0, 1))
    ):
        raise ValueError("expected a finite homogeneous 4x4 affine")
    axes = affine[:3, :3]
    voxel_mm = np.diag(axes).astype(float)
    if np.any(voxel_mm <= 0) or not np.array_equal(axes, np.diag(voxel_mm)):
        raise ValueError("expected a positive-diagonal RAS+ affine")
    origin = tuple(affine[:3, 3].astype(float).tolist())

    try:
        ids = tuple(shell_ids)
    except TypeError as error:
        raise ValueError("expected an iterable of shell IDs") from error
    if not ids or any(
        isinstance(i, bool) or not isinstance(i, (int, np.integer)) or i <= 0
        for i in ids
    ):
        raise ValueError("expected positive integer shell IDs")
    ids = tuple(map(int, ids))
    if len(set(ids)) != len(ids):
        raise ValueError("expected distinct shell IDs")
    if (
        not np.isscalar(target_mm)
        or np.asarray(target_mm).dtype.kind not in "iuf"
        or not np.isfinite(target_mm)
        or target_mm <= 0
    ):
        raise ValueError("expected a positive finite target in mm")

    def measure(grid, stride):
        spacing = tuple((voxel_mm * stride).tolist())
        dz = target_mm if grid is not labels else spacing[2]
        by_id = {}
        for label in ids:
            z = np.nonzero(grid == label)[2]
            center = origin[2] + int(z.min()) * dz if z.size else None
            by_id[label] = {
                "count": z.size,
                "min_center_z_mm": center,
                "min_face_z_mm": center - dz / 2 if z.size else None,
            }

        minima = {i: row["min_center_z_mm"] for i, row in by_id.items() if row["count"]}
        lowest = min(minima.values(), default=None)
        return {
            "origin_mm": origin,
            "stride": stride,
            "spacing_mm": spacing,
            "count": sum(row["count"] for row in by_id.values()),
            "min_center_z_mm": lowest,
            "min_face_z_mm": lowest - dz / 2 if lowest is not None else None,
            "lowest_ids": sorted(i for i, z in minima.items() if z == lowest),
            "by_id": by_id,
        }

    # Match build_surface's per-axis rounding and index-zero sampling phase.
    strides = tuple(max(1, int(s)) for s in np.round(float(target_mm) / voxel_mm))
    sampled = labels[::strides[0], ::strides[1], ::strides[2]]
    return {
        "native": measure(labels, (1, 1, 1)),
        "sampled": measure(sampled, strides),
    }
