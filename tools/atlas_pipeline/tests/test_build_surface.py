"""Deterministic offline unit tests for the NextBrain CC0 atlas pipeline."""

from __future__ import annotations

import hashlib
import json
import zipfile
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

INNER_TIERS = ("deep_forebrain", "ventricles", "brainstem_nucleus", "brainstem_tract", "cn_root")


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
    assert {cfg["tier"] for _, cfg in regions(spec)} == set(INNER_TIERS)
    assert len(spec["brainstem"]) == 79
    assert {"310", "352", "385", "465", "521", "589", "693", "717", "724", "725"} <= set(spec["brainstem"])
    assert {"Hippocampus", "Amygdala", "Thalamus", "Hypothalamus", "Caudate", "Putamen"} <= set(spec["deepForebrain"])
    assert spec["ventricles"]["LateralVentricle"]["labelIds"] == [50]
    ids = [i for _, cfg in regions(spec) for i in cfg["labelIds"]]
    assert len(ids) == len(set(ids)) == 250
    assert sum(1 if i in spec["midlineLabelIds"] else 2 for i in map(int, spec["brainstem"])) == 153
    records = dict(regions(spec))
    assert records["ROI600"]["tier"] == "brainstem_tract"
    assert records["ROI645"]["tier"] == "brainstem_nucleus"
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


@pytest.fixture
def expanded_atlas(tmp_path: Path, monkeypatch):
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
    archive = tmp_path / "3dAtlas.zip"
    with zipfile.ZipFile(archive, "w") as zf:
        zf.write(source, "3dAtlas/atlas.labels.argmax.nii.gz")
        zf.writestr("3dAtlas/lut.freeview.txt", "".join(
            f"{i}  label_{i}  1 2 3 0\n" for i in [48, 118, 647, 465]
        ))
    source = archive
    surface = json.loads(surface_spec.read_text())
    surface["dataset"]["archiveSha256"] = build_surface.sha256_file(source)
    spec_path = tmp_path / "surface.json"
    spec_path.write_text(json.dumps(surface))
    with pytest.raises(ValueError, match="source_checksum"):
        build_surface_atlas(source, spec_path, out, include_inner=True)
    monkeypatch.setattr(build_surface, "SURFACE_SPEC", spec_path)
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
    return source, out, qa


def test_expanded_atlas_mirrors_centroids_and_preserves_tiny_labels(expanded_atlas):
    from tools.atlas_pipeline import build_surface

    source, out, qa = expanded_atlas
    data = json.loads((out / MANIFEST_FILENAME).read_text())
    structures = {s["entityName"]: s for s in data["structures"]}
    assert len(structures) == len(qa["parts"]) == 9
    assert qa["archiveSha256"] == build_surface.sha256_file(source)
    assert qa["manifestBytes"] == (out / MANIFEST_FILENAME).stat().st_size
    assert qa["exteriorTriangles"] == sum(p["triangles"] for p in qa["parts"][:4]) <= 35000
    coverage = qa["sourceCoverage"]
    assert coverage["sourceLabelCount"] == 4
    assert coverage["sampling"].keys() == coverage["labels"].keys()
    assert coverage["sampling"]["647"] == {
        "sampledVoxels": 1, "retainedVoxels": 1, "aboveThresholdVoxels": 1,
    }
    assert coverage["brainstemSourceCount"] == 2
    assert coverage["brainstemEntityCount"] == 3
    assert coverage["labels"]["465"] == {"lutName": "label_465", "entities": ["ROI465"]}
    assert coverage["labels"]["647"]["entities"] == ["LeftROI647", "RightROI647"]
    assert data["totalTriangles"] == sum(s["triangleCount"] for s in structures.values()) <= 300000
    assert structures["LeftCaudate"]["sourceLabelIds"] == [48, 118]
    left = np.array(structures["LeftCaudate"]["centroidMniMm"])
    np.testing.assert_allclose(structures["RightCaudate"]["centroidMniMm"], left * [-1, 1, 1], atol=0.001)
    assert structures["ROI465"]["hemisphere"] == "midline"
    assert structures["ROI465"]["centroidMniMm"][0] == pytest.approx(0, abs=0.01)
    np.testing.assert_allclose(structures["LeftROI647"]["centroidMniMm"], [-10, -8, -18], atol=0.01)
    np.testing.assert_allclose(structures["RightROI647"]["centroidMniMm"], [10, -8, -18], atol=0.01)
    for part in qa["parts"]:
        assert part["openEdges"] == part["nonManifoldEdges"] == 0
        assert part["outwardWinding"]

    original_qa = (out / build_surface.QA_FILENAME).read_text()
    coverage["sampling"]["118"]["retainedVoxels"] = 0
    (out / build_surface.QA_FILENAME).write_text(json.dumps(qa))
    with pytest.raises(ValueError, match="source_coverage"):
        validate_atlas_dir(out, max_triangles=300000)
    (out / build_surface.QA_FILENAME).write_text(original_qa)

    structures["LeftCaudate"]["sourceLabelIds"].pop()
    (out / MANIFEST_FILENAME).write_text(json.dumps(data))
    with pytest.raises(ValueError, match="source_coverage"):
        validate_atlas_dir(out, max_triangles=300000)


@pytest.mark.parametrize("tier", [*INNER_TIERS, "brainstem_tracts", "cortex"])
def test_validator_inner_tier_contract(expanded_atlas, tier: str):
    from tools.atlas_pipeline.build_surface import QA_FILENAME

    _, out, qa = expanded_atlas
    manifest_path = out / MANIFEST_FILENAME
    qa_path = out / QA_FILENAME
    original_manifest = manifest_path.read_bytes()
    original_qa = qa_path.read_bytes()
    manifest = json.loads(original_manifest)
    entity = "LeftROI647"
    record = next(s for s in manifest["structures"] if s["entityName"] == entity)
    record["tier"] = tier

    try:
        manifest_path.write_text(json.dumps(manifest), encoding="utf-8")
        saved = manifest_path.read_bytes()
        updated = {**qa, "manifestBytes": len(saved), "manifestSha256": hashlib.sha256(saved).hexdigest()}
        qa_path.write_text(json.dumps(updated), encoding="utf-8")
        if tier in INNER_TIERS:
            assert validate_atlas_dir(out, max_triangles=300000) == updated
        else:
            with pytest.raises(ValueError, match="tier") as error:
                validate_atlas_dir(out, max_triangles=300000)
            assert entity in str(error.value)
            assert tier in str(error.value)
    finally:
        manifest_path.write_bytes(original_manifest)
        qa_path.write_bytes(original_qa)


@pytest.mark.parametrize(
    ("field", "value", "reason"),
    [
        ("entityName", "RightHemisphere", "structure_names"),
        ("id", "RightHemisphere", "structure_names"),
        ("centroidMniMm", [0, float("nan"), 0], "centroid"),
        ("hemisphere", "right", "structure_names"),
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


def test_source_coverage_checks_lut_and_absent_ventricular_regions(tmp_path: Path):
    from tools.atlas_pipeline.inner_masks import source_coverage

    archive = tmp_path / "atlas.zip"
    with zipfile.ZipFile(archive, "w") as zf:
        zf.writestr("3dAtlas/lut.freeview.txt", "".join(
            f"{i} region_{i} 0 0 0 0\n" for i in [50, 328, 383, 620, 688]
        ))
    spec = {
        "deepForebrain": {}, "brainstem": {}, "cranialNerves": {}, "midlineLabelIds": [],
        "ventricles": {"LateralVentricle": {"labelIds": [50]}},
    }
    boxes = [None] * 688
    boxes[49] = (slice(0, 1),) * 3
    result = source_coverage(archive, spec, boxes)
    assert result["lateralVentricleIdsAbsentFromSegmentation"] == [328, 383, 620, 688]
    boxes[327] = boxes[49]
    with pytest.raises(ValueError, match="ventricle_coverage"):
        source_coverage(archive, spec, boxes)
    spec["brainstem"] = {"50": "Duplicate"}
    with pytest.raises(ValueError, match="duplicate_label"):
        source_coverage(archive, spec, boxes)
    spec["brainstem"] = {"647": "Missing in LUT"}
    boxes[646] = boxes[49]
    with pytest.raises(ValueError, match="missing_labels"):
        source_coverage(archive, spec, boxes)


def test_empty_mask_is_rejected():
    from tools.atlas_pipeline.build_surface import extract_watertight_part

    with pytest.raises(ValueError, match="empty_roi"):
        extract_watertight_part(np.zeros((2, 2, 2), dtype=bool), np.zeros(3), np.ones(3), "Empty", {}, 0, 0)


def test_legacy_centroids_optional_but_bounds_and_schema_required(tmp_path: Path):
    from tools.atlas_pipeline.build_surface import QA_FILENAME, SURFACE_SPEC, sha256_file

    out = tmp_path / "dist"
    qa = build_surface_atlas(_make_synthetic_hemi_nifti(tmp_path / "hemi.nii.gz"), SURFACE_SPEC, out)
    path = out / MANIFEST_FILENAME
    data = json.loads(path.read_text())
    for record in data["structures"]:
        del record["centroidMniMm"]
    path.write_text(json.dumps(data))
    qa["manifestSha256"] = sha256_file(path)
    qa["manifestBytes"] = path.stat().st_size
    (out / QA_FILENAME).write_text(json.dumps(qa))
    assert validate_atlas_dir(out) == qa
    for bounds in [
        {"min": [1, 2, 3], "max": [0, 0, 0]},
        {"min": [0, 0], "max": [1, 1]},
        {"min": [0, 0, 0], "max": [1, 1, float("inf")]},
        {"min": [0, 0, 0], "max": [1, 1, 1]},
    ]:
        path.write_text(json.dumps({**data, "boundsMniMm": bounds}))
        with pytest.raises(ValueError, match="bounds"):
            validate_atlas_dir(out)
    path.write_text(json.dumps({**data, "schemaVersion": "1.invalid"}))
    with pytest.raises(ValueError, match="schema_version"):
        validate_atlas_dir(out)


def test_qa_rejects_open_edges_inward_faces_and_changed_asset(tmp_path: Path):
    from tools.atlas_pipeline.build_surface import QA_FILENAME, SURFACE_SPEC

    out = tmp_path / "dist"
    qa = build_surface_atlas(_make_synthetic_hemi_nifti(tmp_path / "hemi.nii.gz"), SURFACE_SPEC, out)
    for key, value, reason in [
        ("openEdges", 1, "watertightness"),
        ("nonManifoldEdges", 1, "watertightness"),
        ("outwardWinding", False, "winding"),
    ]:
        original = qa["parts"][0][key]
        qa["parts"][0][key] = value
        (out / QA_FILENAME).write_text(json.dumps(qa))
        with pytest.raises(ValueError, match=reason):
            validate_atlas_dir(out)
        qa["parts"][0][key] = original

    (out / QA_FILENAME).write_text(json.dumps(qa))
    (out / USDZ_FILENAME).write_bytes(b"mismatched asset")
    with pytest.raises(ValueError, match="checksum"):
        validate_atlas_dir(out)


@pytest.mark.parametrize("conflicting_offsets", [False, True])
def test_group_sampling_retains_rare_ids_through_filtering(conflicting_offsets: bool):
    from tools.atlas_pipeline.inner_masks import inner_masks

    # A step-two center lattice misses the isolated even-coordinate voxel.
    # The second rare ID, when present, needs a finer X stride to sample both.
    labels = np.zeros((23, 16, 16), dtype=np.uint16)
    labels[:16] = 48
    labels[22, 8, 8] = 118
    ids = [48, 118]
    if conflicting_offsets:
        labels[3, 8, 8] = 393
        ids.append(393)
    spec = {
        "deepForebrain": {"Caudate": {"labelIds": ids}}, "ventricles": {},
        "brainstem": {}, "cranialNerves": {}, "midlineLabelIds": [],
    }
    [(_, cfg, mask, base, spacing)] = inner_masks(labels, np.zeros(3), np.ones(3), spec)
    np.testing.assert_array_equal(spacing, [1 if conflicting_offsets else 2, 2, 2])
    indices = (np.argwhere(mask) * spacing + base).astype(int)
    assert set(labels[tuple(indices.T)]) == set(ids)
    assert cfg["sampling"]["118"] == {
        "sampledVoxels": 1, "retainedVoxels": 1, "aboveThresholdVoxels": 1,
    }
    assert cfg["gaussianSigma"] == 0.4


@pytest.mark.parametrize("side", [-1, 1])
def test_cortical_pick_after_sagittal_cut(side):
    """A ray from the discarded half must hit the retained hemisphere first."""
    from tools.atlas_pipeline.build_surface import extract_watertight_part, mirror_mesh

    spec = json.loads(Path("tools/atlas_pipeline/surface_spec.json").read_text())
    gap = spec["midlineGapMm"]
    parts = spec["parts"]

    def pair(limit):
        # 4 mm voxels centred at x=-17 through -1 have a medial face at +1 mm.
        left = extract_watertight_part(
            np.ones((5, 5, 5), dtype=bool), np.array([-17, -8, -8]), np.full(3, 4.0),
            "LeftHemisphere", parts["LeftHemisphere"], gaussian_sigma=0, taubin_iters=0,
            medial_limit_mm=limit,
        )
        return left, mirror_mesh(left, "RightHemisphere", parts["RightHemisphere"])

    def pick(meshes):
        # Two-sided Möller–Trumbore, exactly as AtlasRay. RK.x = -MNI.x / 1000.
        # Cast into the retained side through the flat wall, away from triangle edges.
        origin = np.array([side * 0.10, 0.0007, 0.0019])
        direction = np.array([-side, 0., 0.])
        hits = []
        for mesh in meshes:
            a, b, c = mesh.vertices_rk.astype(float)[mesh.faces].transpose(1, 0, 2)
            h = np.cross(direction, c - a)
            det = np.sum((b - a) * h, axis=1)
            q = np.cross(origin - a, b - a)
            with np.errstate(divide="ignore", invalid="ignore"):
                u = np.sum((origin - a) * h, axis=1) / det
                v = (q @ direction) / det
                t = np.sum((c - a) * q, axis=1) / det
            x = origin[0] + t * direction[0]
            keep = (det != 0) & (u >= 0) & (v >= 0) & (u + v <= 1) & (t > 0) & (side * x <= 0)
            if keep.any():
                hits.append((t[keep].min(), mesh.hemisphere))
        return min(hits)

    expected = "left" if side < 0 else "right"
    wrong = "right" if side < 0 else "left"
    distance, hit = pick(pair(None))
    assert hit == wrong and distance == pytest.approx(0.101)
    fixed = pair(-gap)
    distance, hit = pick(fixed)
    assert hit == expected and distance == pytest.approx(0.10 + gap / 1000)
    for mesh in fixed:
        assert mesh.open_edges == mesh.non_manifold_edges == 0 and mesh.outward_winding
        assert np.min(np.abs(mesh.vertices_rk[:, 0])) == pytest.approx(gap / 1000)
        assert np.max(np.abs(mesh.vertices_rk[:, 0])) == pytest.approx(0.019)
