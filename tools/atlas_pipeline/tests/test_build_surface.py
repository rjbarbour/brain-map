"""Deterministic offline unit tests for the simplified NextBrain CC0 outer-surface pipeline."""

from __future__ import annotations

import json
from pathlib import Path

import nibabel as nib
import numpy as np
import pytest

from tools.atlas_pipeline.build_surface import (
    MANIFEST_FILENAME,
    USDZ_FILENAME,
    build_surface_atlas,
    mni_mm_to_realitykit_m,
    validate_atlas_dir,
)


def _make_synthetic_hemi_nifti(path: Path) -> Path:
    """Create a small single-hemisphere MNI152 RAS+ synthetic NIfTI with cortex, cerebellum & brainstem."""
    # Grid: x in [-40, +4], y in [-40, +30], z in [-36, +34] at 2.0 mm isotropic
    shape = (23, 36, 36)
    affine = np.array(
        [
            [2.0, 0.0, 0.0, -40.0],
            [0.0, 2.0, 0.0, -40.0],
            [0.0, 0.0, 2.0, -36.0],
            [0.0, 0.0, 0.0, 1.0],
        ],
        dtype=np.float64,
    )
    vol = np.zeros(shape, dtype=np.int32)
    ix, iy, iz = np.indices(shape)
    x = affine[0, 0] * ix + affine[0, 3]
    y = affine[1, 1] * iy + affine[1, 3]
    z = affine[2, 2] * iz + affine[2, 3]

    # Cerebral hemisphere ellipsoid strictly on x <= -2 mm (label 7 = forebrain)
    hemi = ((x + 18.0) / 14.0) ** 2 + ((y - 2.0) / 22.0) ** 2 + ((z - 10.0) / 16.0) ** 2 <= 1.0
    vol[hemi & (x <= -2.0)] = 7

    # Cerebellum posterior-inferior touching midline x = -2 mm (label 595)
    cereb = ((x + 10.0) / 10.0) ** 2 + ((y + 22.0) / 9.0) ** 2 + ((z + 16.0) / 8.0) ** 2 <= 1.0
    vol[cereb & (x <= -1.0)] = 595

    # Brainstem cylinder-like blob near midline x = -2 mm (label 580 = pons)
    stem = ((x + 4.0) / 5.0) ** 2 + ((y + 8.0) / 6.0) ** 2 + ((z + 18.0) / 12.0) ** 2 <= 1.0
    vol[stem & (x <= -1.0)] = 580

    img = nib.Nifti1Image(vol, affine)
    nib.save(img, str(path))
    return path


def test_mni_to_realitykit_transform_preserves_right_handed_orientation():
    # det([ -1 0 0; 0 0 1; 0 1 0 ]) == +1
    basis_mni = np.eye(3, dtype=np.float64) * 1000.0
    basis_rk = mni_mm_to_realitykit_m(basis_mni)
    assert np.isclose(np.linalg.det(basis_rk), 1.0, atol=1e-9)

    sample = mni_mm_to_realitykit_m(np.array([[10.0, 20.0, 30.0]]))
    np.testing.assert_allclose(sample[0], [-0.010, 0.030, 0.020], atol=1e-9)


def test_synthetic_fixture_builds_watertight_4_part_usdz_and_manifest(tmp_path: Path):
    nii_path = _make_synthetic_hemi_nifti(tmp_path / "synthetic_hemi.nii.gz")
    spec_path = Path("tools/atlas_pipeline/surface_spec.json")
    out_dir = tmp_path / "dist"

    qa = build_surface_atlas(nii_path, spec_path, out_dir)

    assert (out_dir / USDZ_FILENAME).exists()
    assert (out_dir / MANIFEST_FILENAME).exists()
    assert qa["totalTriangles"] > 0
    assert qa["totalTriangles"] <= 35000

    names = [p["entityName"] for p in qa["parts"]]
    assert names == ["LeftHemisphere", "RightHemisphere", "Cerebellum", "BrainstemShell"]
    for part in qa["parts"]:
        assert part["openEdges"] == 0
        assert part["nonManifoldEdges"] == 0
        assert part["outwardWinding"] is True

    manifest = json.loads((out_dir / MANIFEST_FILENAME).read_text(encoding="utf-8"))
    assert manifest["schemaVersion"] == "1.0.0"
    assert manifest["dataset"]["license"] == "CC0-1.0"
    assert len(manifest["structures"]) == 4


def test_validator_rejects_triangle_budget_and_non_cc0_license(tmp_path: Path):
    nii_path = _make_synthetic_hemi_nifti(tmp_path / "synthetic_hemi.nii.gz")
    spec_path = Path("tools/atlas_pipeline/surface_spec.json")
    out_dir = tmp_path / "dist"
    build_surface_atlas(nii_path, spec_path, out_dir)

    # Triangle budget failure gate
    with pytest.raises(ValueError, match="triangle_budget"):
        validate_atlas_dir(out_dir, max_triangles=10)

    # License hygiene failure gate
    manifest_path = out_dir / MANIFEST_FILENAME
    manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
    manifest["structures"][0]["license"] = "CC-BY-NC-4.0"
    manifest_path.write_text(json.dumps(manifest), encoding="utf-8")
    with pytest.raises(ValueError, match="license_hygiene"):
        validate_atlas_dir(out_dir, max_triangles=35000)


def test_inner_spec_maps_distinct_nextbrain_labels():
    from tools.atlas_pipeline.build_surface import INNER_SPEC
    from tools.atlas_pipeline.inner_masks import regions

    spec = json.loads(INNER_SPEC.read_text())
    assert len(spec["brainstem"]) == 79
    assert {"310", "352", "385", "465", "521", "589", "693", "717", "724", "725"} <= set(spec["brainstem"])
    assert {"Hippocampus", "Amygdala", "Thalamus", "Hypothalamus", "Caudate", "Putamen"} <= set(spec["deepForebrain"])
    assert spec["ventricles"]["LateralVentricle"]["labelIds"] == [50]
    ids = [i for _, cfg in regions(spec) for i in cfg["labelIds"]]
    assert len(ids) == len(set(ids))
    assert {436, 465, 521} <= set(spec["midlineLabelIds"]) <= set(ids)


def test_inner_masks_reject_absent_or_distant_midline_labels():
    from tools.atlas_pipeline.inner_masks import inner_masks

    labels = np.zeros((12, 8, 8), dtype=np.uint16)
    spec = {
        "deepForebrain": {}, "ventricles": {}, "cranialNerves": {},
        "brainstem": {"465": "Periaqueductal gray"}, "midlineLabelIds": [465],
    }
    origin = np.array([-10.0, 0.0, 0.0])
    with pytest.raises(ValueError, match="missing_labels"):
        list(inner_masks(labels, origin, np.ones(3), spec))
    labels[0, 1, 1] = 465
    with pytest.raises(ValueError, match="midline_gap"):
        list(inner_masks(labels, origin, np.ones(3), spec))

    # A 1 mm gap closes at x=0 without shifting the source Y or Z coordinates.
    labels[9, 1, 1] = 465
    [(_, cfg, mask, base, spacing)] = list(inner_masks(labels, origin, np.ones(3), spec))
    assert cfg["hemisphere"] == "midline"
    np.testing.assert_array_equal(mask, mask[::-1])
    center = len(mask) // 2
    assert mask[center, 0, 0]
    np.testing.assert_allclose(base + [center, 0, 0] * spacing, [0, 1, 1])


def test_expanded_atlas_mirrors_centroids_and_preserves_tiny_labels(tmp_path: Path, monkeypatch):
    from tools.atlas_pipeline import build_surface

    source = _make_synthetic_hemi_nifti(tmp_path / "hemi.nii.gz")
    img = nib.load(source)
    labels = np.asarray(img.dataobj).copy()
    labels[15, 16, 9] = 647  # one source voxel at MNI (-10, -8, -18)
    labels[19:21, 15:18, 12:15] = 465
    labels[7:10, 15:18, 21:23] = 48
    labels[7:10, 15:18, 23:25] = 118
    nib.save(nib.Nifti1Image(labels, img.affine), source)
    surface_spec = Path("tools/atlas_pipeline/surface_spec.json")
    out = tmp_path / "dist"
    with pytest.raises(ValueError, match="source_checksum"):
        build_surface_atlas(source, surface_spec, out, include_inner=True)
    assert not out.exists()

    # Pin the synthetic data and use a representative subset of the real label map.
    surface = json.loads(surface_spec.read_text())
    surface["dataset"]["archiveSha256"] = build_surface.sha256_file(source)
    spec_path = tmp_path / "surface.json"
    spec_path.write_text(json.dumps(surface))
    inner = json.loads(build_surface.INNER_SPEC.read_text())
    inner["brainstem"] = {i: inner["brainstem"][i] for i in ("647", "465")}
    inner["deepForebrain"] = {"Caudate": {**inner["deepForebrain"]["Caudate"], "labelIds": [48, 118]}}
    inner["midlineLabelIds"] = [465]
    inner["cranialNerves"] = {}
    inner["ventricles"] = {}
    inner_path = tmp_path / "inner.json"
    inner_path.write_text(json.dumps(inner))
    monkeypatch.setattr(build_surface, "INNER_SPEC", inner_path)

    qa = build_surface_atlas(source, spec_path, out, include_inner=True)
    data = json.loads((out / MANIFEST_FILENAME).read_text())
    structures = {s["entityName"]: s for s in data["structures"]}
    assert len(structures) == len(qa["parts"]) == 9
    assert data["totalTriangles"] == sum(s["triangleCount"] for s in structures.values()) <= 300000
    assert structures["LeftCaudate"]["sourceLabelIds"] == [48, 118]
    assert structures["ROI465"]["hemisphere"] == "midline"
    assert structures["ROI465"]["centroidMniMm"][0] == pytest.approx(0, abs=0.01)
    np.testing.assert_allclose(structures["LeftROI647"]["centroidMniMm"], [-10, -8, -18], atol=0.01)
    np.testing.assert_allclose(structures["RightROI647"]["centroidMniMm"], [10, -8, -18], atol=0.01)
    for part in qa["parts"]:
        assert part["openEdges"] == part["nonManifoldEdges"] == 0
        assert part["outwardWinding"]


@pytest.mark.parametrize(
    ("field", "value", "reason"),
    [
        ("entityName", "RightHemisphere", "structure_names"),
        ("centroidMniMm", [1e6, 1e6, 1e6], "centroid"),
        ("displayName", "Unexpected edit", "checksum"),
        ("triangleCount", 1, "triangle_count"),
    ],
)
def test_validator_rejects_inconsistent_manifest(tmp_path: Path, field: str, value, reason: str):
    source = _make_synthetic_hemi_nifti(tmp_path / "hemi.nii.gz")
    out = tmp_path / "dist"
    build_surface_atlas(source, Path("tools/atlas_pipeline/surface_spec.json"), out)
    path = out / MANIFEST_FILENAME
    manifest = json.loads(path.read_text())
    manifest["structures"][0][field] = value
    path.write_text(json.dumps(manifest))
    with pytest.raises(ValueError, match=reason):
        validate_atlas_dir(out)
