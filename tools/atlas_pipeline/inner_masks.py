"""Local ROI extraction from the pinned NextBrain hard segmentation."""

from __future__ import annotations

import colorsys
from collections.abc import Iterator
from typing import Any

import numpy as np
from scipy import ndimage


def regions(spec: dict[str, Any]) -> Iterator[tuple[str, dict[str, Any]]]:
    """Names are stable USD prim identifiers; label IDs refer to the archive's lut.freeview.txt."""
    for key, tier in [("deepForebrain", "deep_forebrain"), ("ventricles", "ventricles")]:
        for name, record in spec[key].items():
            yield name, {**record, "tier": tier}

    for key, tier in [("brainstem", "brainstem_nucleus"), ("cranialNerves", "cn_root")]:
        for label, display_name in spec[key].items():
            # Stable palette independent of which other labels are included.
            hue = (int(label) * 0.61803398875) % 1
            rgb = colorsys.hsv_to_rgb(hue, 0.58, 0.94)
            yield f"ROI{label}", {
                "displayName": display_name,
                "labelIds": [int(label)],
                "tier": tier,
                "colorHex": "#" + "".join(f"{round(255*c):02X}" for c in rgb),
            }


def _fuse_midline(mask: np.ndarray, origin: np.ndarray, dx: float) -> tuple[np.ndarray, np.ndarray]:
    """Mirror the negative half on x=0, closing only the small gap at the midline."""
    distance = int(round(-origin[0] / dx))
    half = np.zeros((distance + 1, *mask.shape[1:]), dtype=bool)
    half[:len(mask)] = mask[:distance + 1]
    # Only extend the innermost segmented slice across the small atlas gap.
    occupied = np.flatnonzero(half.any(axis=(1, 2)))
    if not occupied.size or (distance - occupied[-1]) * dx > 1.61:
        raise ValueError("midline_gap: no label voxels near x = 0")
    half[occupied[-1]:] = half[occupied[-1]]
    origin = origin.copy()
    origin[0] = -distance * dx
    return np.concatenate([half, half[-2::-1]]), origin


def inner_masks(
    labels: np.ndarray,
    origin_mm: np.ndarray,
    voxel_mm: np.ndarray,
    spec: dict[str, Any],
) -> Iterator[tuple[str, dict[str, Any], np.ndarray, np.ndarray, np.ndarray]]:
    """Crop before resampling so submillimeter labels never vanish on the outer surface grid."""
    # NIfTI stores X contiguously. Scan once in native order instead of comparing
    # each ROI against the full 480-million-voxel volume.
    boxes = ndimage.find_objects(labels.T)
    for name, cfg in regions(spec):
        ids = cfg["labelIds"]
        missing = [i for i in ids if i > len(boxes) or boxes[i - 1] is None]
        if missing:
            raise ValueError(f"missing_labels: {name} requires NextBrain IDs {missing}")
        axes = zip(*(boxes[i - 1][::-1] for i in ids))
        crop = tuple(slice(min(s.start for s in axis), max(s.stop for s in axis)) for axis in axes)
        mask = np.isin(labels[crop], ids)
        origin = origin_mm + voxel_mm * [s.start for s in crop]
        midline = ids[0] in spec["midlineLabelIds"]
        if midline:
            mask, origin = _fuse_midline(mask, origin, voxel_mm[0])

        # Keep small nuclei at source resolution. Coarser samples for the larger
        # regions bound the mobile triangle count without a mesh decimator.
        count = int(mask.sum())
        budget = 2000 if cfg["tier"] in ("deep_forebrain", "ventricles") else 500
        step = min(7, int(np.ceil((count / budget) ** (1 / 3))))
        offset = np.full(3, step // 2)
        if midline:
            offset[0] = (mask.shape[0] // 2) % step
        roi = mask[tuple(slice(i, None, step) for i in offset)]
        if midline and not roi[len(roi) // 2].any():
            # Center the Y/Z sampling lattice on an actual seam voxel.
            offset[1:] = np.argwhere(mask[len(mask) // 2])[0] % step
            roi = mask[tuple(slice(i, None, step) for i in offset)]
        if not roi.any():
            raise ValueError(f"empty_roi: {name} lost on resampling")

        # Preserve sizeable disconnected components (e.g. caudate tail) and
        # eliminate isolated outliers. Keep every voxel of the smallest labels.
        if count > 100 and not midline:
            components, _ = ndimage.label(roi)
            sizes = np.bincount(components.ravel())
            sizes[0] = 0
            roi = sizes[components] >= max(2, sizes.max() * 0.03)
        if not roi.any():
            raise ValueError(f"empty_roi: {name} lost on component filtering")

        side = "midline" if midline else "left"
        config = {**cfg, "hemisphere": side, "roughness": 0.62}
        yield name, config, roi, origin + voxel_mm * offset, voxel_mm * step
