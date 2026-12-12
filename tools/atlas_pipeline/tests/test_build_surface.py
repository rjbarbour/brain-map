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
