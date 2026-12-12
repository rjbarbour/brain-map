"""Analytic millimetre fixtures for the synthetic fidelity probe."""

import numpy as np
import pytest

from tools.tests.mesh_fidelity_probe import measure_fidelity


def approx(expected):
    return pytest.approx(expected, abs=1e-6, rel=0)


@pytest.fixture
def cube():
    # Voxel centres at 0 and 1 put the six faces at -0.5 and 1.5.
    vertices = np.array([
        [-0.5, -0.5, -0.5], [1.5, -0.5, -0.5],
        [1.5, 1.5, -0.5], [-0.5, 1.5, -0.5],
        [-0.5, -0.5, 1.5], [1.5, -0.5, 1.5],
        [1.5, 1.5, 1.5], [-0.5, 1.5, 1.5],
    ])
    faces = np.array([
        [0, 2, 1], [0, 3, 2], [4, 5, 6], [4, 6, 7],
        [0, 1, 5], [0, 5, 4], [3, 7, 6], [3, 6, 2],
        [0, 4, 7], [0, 7, 3], [1, 2, 6], [1, 6, 5],
    ])
    return np.ones((2, 2, 2), dtype=bool), np.eye(4), vertices, faces


def test_exact_cube_repeatable_without_changing_inputs(cube):
    original = [array.copy() for array in cube]
    for _ in range(2):
        result = measure_fidelity(*cube)
        assert result.source_volume_mm3 == approx(8)
        assert result.volume_ratio == approx(1)
        assert result.source_centroid_mm == approx((0.5, 0.5, 0.5))
        assert result.mesh_centroid_mm == approx((0.5, 0.5, 0.5))
        assert result.centroid_drift_mm == approx(0)
        assert result.matched_components == 1
        for actual, before in zip(cube, original):
            np.testing.assert_array_equal(actual, before)


def test_translation_preserves_volume_but_loses_spatial_match(cube):
    mask, affine, vertices, faces = cube
    result = measure_fidelity(mask, affine, vertices + [2, 0, 0], faces)
    assert result.volume_ratio == approx(1)
    assert result.centroid_drift_mm == approx(2)
    assert result.matched_components == 0


def test_half_edges_preserve_centre_but_lose_seven_eighths_of_volume(cube):
    mask, affine, vertices, faces = cube
    result = measure_fidelity(mask, affine, (vertices - 0.5) / 2 + 0.5, faces)
    assert result.volume_ratio == approx(0.125)
    assert result.centroid_drift_mm == approx(0)


def test_missing_and_misplaced_second_cube(cube):
    _, affine, vertices, faces = cube
    mask = np.ones((6, 2, 2), dtype=bool)
    mask[2:4] = False
    # Opposite winding on the second shell must not cancel the first.
    both_faces = np.vstack((faces, faces[:, ::-1] + 8))
    both = np.vstack((vertices, vertices + [4, 0, 0]))
    complete = measure_fidelity(mask, affine, both, both_faces)
    assert complete.source_volume_mm3 == approx(16)
    assert complete.volume_ratio == approx(1)
    assert complete.centroid_drift_mm == approx(0)
    assert complete.matched_components == 2

    missing = measure_fidelity(mask, affine, vertices, faces)
    assert missing.volume_ratio == approx(0.5)
    assert missing.centroid_drift_mm == approx(2)
    assert missing.matched_components == 1

    misplaced = np.vstack((vertices, vertices + [8, 0, 0]))
    assert measure_fidelity(mask, affine, misplaced, both_faces).matched_components == 1

    # A fused shell contains both islands but can only be paired once.
    bridge = vertices.copy()
    bridge[bridge[:, 0] == 1.5, 0] = 5.5
    assert measure_fidelity(mask, affine, bridge, faces).matched_components == 1


def test_solid_centroid_weights_shells_by_volume_instead_of_vertex_count(cube):
    _, affine, vertices, faces = cube
    mask = np.zeros((5, 2, 2), dtype=bool)
    mask[:2] = True
    mask[4, 0, 0] = True
    small = (vertices - 0.5) / 2 + [4, 0, 0]
    result = measure_fidelity(
        mask, affine, np.vstack((vertices, small)), np.vstack((faces, faces + 8))
    )
    assert result.source_volume_mm3 == approx(9)
    assert result.volume_ratio == approx(1)
    assert result.mesh_centroid_mm == approx((8 / 9, 4 / 9, 4 / 9))
    assert result.centroid_drift_mm == approx(0)
    assert result.matched_components == 2


def test_reflection_requires_matching_source_transform(cube):
    mask, affine, vertices, faces = cube
    affine[0, 0] = 2
    affine[0, 3] = 3
    # Before reflection the centre is (4, 0.5, 0.5) mm.
    reflected = vertices * [-2, 1, 1] + [-3, 0, 0]
    wrong = measure_fidelity(mask, affine, reflected, faces)
    assert wrong.volume_ratio == approx(1)
    assert wrong.centroid_drift_mm == approx(8)
    assert wrong.matched_components == 0

    affine[0] *= -1
    recovered = measure_fidelity(mask, affine, reflected, faces)
    assert recovered.source_volume_mm3 == approx(16)
    assert recovered.volume_ratio == approx(1)
    assert recovered.source_centroid_mm == approx((-4, 0.5, 0.5))
    assert recovered.mesh_centroid_mm == approx((-4, 0.5, 0.5))
    assert recovered.centroid_drift_mm == approx(0)
    assert recovered.matched_components == 1


@pytest.mark.parametrize("invalid", [
    "empty mask", "empty mesh", "open", "nonfinite vertex", "nonfinite affine",
    "flat mesh", "singular affine",
])
def test_rejects_invalid_geometry(cube, invalid):
    mask, affine, vertices, faces = cube
    if invalid == "empty mask":
        mask[:] = False
    elif invalid == "empty mesh":
        vertices, faces = vertices[:0], faces[:0]
    elif invalid == "open":
        faces = faces[:-1]
    elif invalid == "nonfinite vertex":
        vertices[0, 1] = np.nan
    elif invalid == "nonfinite affine":
        affine[1, 3] = np.inf
    elif invalid == "flat mesh":
        vertices[:, 2] = 0
    elif invalid == "singular affine":
        affine[1, 1] = 0
    with pytest.raises(ValueError):
        measure_fidelity(mask, affine, vertices, faces)


def test_voxel_centre_must_be_inside_tetrahedron_not_just_its_bounding_box():
    mask = np.ones((1, 1, 1), dtype=bool)
    affine = np.eye(4)
    vertices = np.array([[0, 0, 0], [4, 0, 0], [0, 4, 0], [0, 0, 4]], dtype=float)
    faces = np.array([[0, 2, 1], [0, 1, 3], [0, 3, 2], [1, 2, 3]])

    # Both centres are inside the box. The sloped face lies at x + y + z = 4.
    affine[:3, 3] = [2, 2, 2]
    assert measure_fidelity(mask, affine, vertices, faces).matched_components == 0
    affine[:3, 3] = [1, 1, 1]
    assert measure_fidelity(mask, affine, vertices, faces).matched_components == 1
