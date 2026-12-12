"""Local ROI extraction from the pinned NextBrain hard segmentation."""

from __future__ import annotations

import colorsys
import zipfile
from collections.abc import Iterator
from pathlib import Path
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
                "tier": "brainstem_tract" if int(label) in spec.get("brainstemTractIds", []) else tier,
                "colorHex": "#" + "".join(f"{round(255*c):02X}" for c in rgb),
            }


def source_coverage(source: Path, spec: dict[str, Any], boxes: list) -> dict[str, Any]:
    """Reconcile each selected source with the pinned LUT, segmentation and intended prim names."""
    lut = {}
    with zipfile.ZipFile(source) as archive:
        if "3dAtlas/lut.freeview.txt" not in archive.namelist():
            raise ValueError("missing_labels: missing archive LUT")
        with archive.open("3dAtlas/lut.freeview.txt") as table:
            for line in table:
                number, name, *_ = line.decode("utf-8").split()
                label = int(number)
                if label in lut:
                    raise ValueError(f"duplicate_label: LUT ID {label}")
                lut[label] = name

    available = {i for i, box in enumerate(boxes, start=1) if box is not None}
    selected = {}
    midline = set(spec["midlineLabelIds"])
    for name, cfg in regions(spec):
        ids = cfg["labelIds"]
        if not ids or (midline.intersection(ids) and len(ids) != 1):
            raise ValueError(f"invalid_labels: {name}")
        entities = [name] if ids[0] in midline else ["Left" + name, "Right" + name]
        for label in ids:
            if label in selected:
                raise ValueError(f"duplicate_label: {label}")
            if label not in lut or label not in available:
                raise ValueError(f"missing_labels: {name} requires ID {label} in LUT and segmentation")
            selected[label] = {"lutName": lut[label], "entities": entities}
    if not midline.issubset(selected):
        raise ValueError("invalid_labels: midline labels outside selection")

    # The LUT describes more ventricular regions than this hard segmentation encodes.
    candidates = {50, 328, 383, 620, 688} if spec["ventricles"] else set()
    if candidates - lut.keys() or (candidates & available) - selected.keys():
        raise ValueError("ventricle_coverage: review LUT and unaccounted lateral ventricle labels")
    stem = {int(i) for i in spec["brainstem"]}
    return {
        "sourceLabelCount": len(selected),
        "brainstemSourceCount": len(stem),
        "brainstemEntityCount": sum(len(selected[i]["entities"]) for i in stem),
        "lateralVentricleIdsAbsentFromSegmentation": sorted(candidates - available),
        "labels": {str(i): selected[i] for i in sorted(selected)},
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


def _sample_group(
    labels: np.ndarray, mask: np.ndarray, ids: list[int], step: int, preferred: list[int] | None
) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """Prefer the nearest source lattice containing every ID, refining one axis at a time."""
    stride = np.full(3, step)
    while True:
        # Prefer reviewed offsets for the pinned volume, then try their nearest neighbors.
        center = np.asarray(preferred) if preferred is not None else stride // 2
        offsets = sorted(np.ndindex(*stride), key=lambda p: sum((p - center) ** 2))
        for offset in offsets:
            slices = tuple(slice(i, None, d) for i, d in zip(offset, stride))
            sampled = np.where(mask[slices], labels[slices], 0)
            if len(np.unique(sampled[sampled != 0])) == len(ids):
                return sampled, np.asarray(offset), stride
        if stride.max() == 1:
            raise ValueError(f"missing_labels: no lattice retains all source IDs {ids}")
        stride[stride.argmax()] -= 1


def _filter_components(sampled: np.ndarray) -> np.ndarray:
    """Remove outliers but keep the largest component carrying any otherwise lost ID."""
    components, _ = ndimage.label(sampled != 0)
    sizes = np.bincount(components.ravel())
    sizes[0] = 0
    keep = sizes >= max(2, sizes.max() * 0.03)
    for label in np.unique(sampled):
        if label == 0:
            continue
        candidates = components[sampled == label]
        if not keep[candidates].any():
            keep[candidates[sizes[candidates].argmax()]] = True
    return keep[components]


def inner_masks(
    labels: np.ndarray,
    origin_mm: np.ndarray,
    voxel_mm: np.ndarray,
    spec: dict[str, Any],
    *,
    boxes: list | None = None,
) -> Iterator[tuple[str, dict[str, Any], np.ndarray, np.ndarray, np.ndarray]]:
    """Crop before resampling so submillimeter labels never vanish on the outer surface grid."""
    # NIfTI stores X contiguously. Scan once in native order instead of comparing
    # each ROI against the full 480-million-voxel volume.
    if boxes is None:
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
        if len(ids) > 1:
            sampled, offset, stride = _sample_group(labels[crop], mask, ids, step, cfg.get("samplingOffset"))
        else:
            stride = np.full(3, step)
            offset = np.full(3, step // 2)
            if midline:
                offset[0] = (mask.shape[0] // 2) % step
            roi = mask[tuple(slice(i, None, step) for i in offset)]
            if midline and not roi[len(roi) // 2].any():
                # Center the Y/Z sampling lattice on an actual seam voxel.
                offset[1:] = np.argwhere(mask[len(mask) // 2])[0] % step
                roi = mask[tuple(slice(i, None, step) for i in offset)]
            sampled = np.where(roi, ids[0], 0)
        if not sampled.any():
            raise ValueError(f"empty_roi: {name} lost on resampling")

        roi = _filter_components(sampled) if count > 100 and not midline else sampled != 0
        # A singleton can fall below marching cubes' 0.5 isovalue at sigma 0.6.
        # Use the tiny-label smoothing scale if any ID would be lost.
        sigma = 0.4 if midline or roi.sum() < 100 else 0.6
        above = roi & (ndimage.gaussian_filter(roi.astype(np.float32), sigma, mode="constant") > 0.5)
        if sigma > 0.4 and set(ids) - set(np.unique(sampled[above])):
            sigma = 0.4
            above = roi & (ndimage.gaussian_filter(roi.astype(np.float32), sigma, mode="constant") > 0.5)
        counts = {}
        for label in ids:
            hits = sampled == label
            counts[str(label)] = {
                "sampledVoxels": int(hits.sum()),
                "retainedVoxels": int(roi[hits].sum()),
                "aboveThresholdVoxels": int(above[hits].sum()),
            }
            if not counts[str(label)]["aboveThresholdVoxels"]:
                raise ValueError(f"missing_labels: {name} lost ID {label} during filtering")

        side = "midline" if midline else "left"
        config = {**cfg, "hemisphere": side, "roughness": 0.62, "gaussianSigma": sigma, "sampling": counts}
        yield name, config, roi, origin + voxel_mm * offset, voxel_mm * stride
