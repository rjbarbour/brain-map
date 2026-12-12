"""Literal centre and cell-face heights for fictional XYZ label placements."""

import numpy as np
import pytest

from tools.tests.shell_sampling_probe import compare_shell_sampling


@pytest.fixture
def shell():
    labels = np.zeros((9, 7, 7), dtype=np.int16)
    labels[1, 1, 1] = 771
    labels[2, 1, 2] = labels[8, 6, 6] = 725
    labels[4, 3, 6] = 499
    labels[0, 0, 0] = 647  # On every grid, below every requested label.
    affine = np.diag([1, 1.5, 1.25, 1])
    affine[:3, 3] = (-8, -9, -70)
    return labels, affine, [771, 725, 499]  # Deliberately reverse the tie order.


def occupancy(count, center, face):
    return {"count": count, "min_center_z_mm": center, "min_face_z_mm": face}


@pytest.fixture
def native():
    return {
        "origin_mm": (-8, -9, -70),
        "stride": (1, 1, 1),
        "spacing_mm": (1, 1.5, 1.25),
        **occupancy(4, -68.75, -69.375),
        "lowest_ids": [771],
        "by_id": {
            499: occupancy(1, -62.5, -63.125),
            725: occupancy(2, -67.5, -68.125),
            771: occupancy(1, -68.75, -69.375),
        },
    }


def test_4mm_keeps_a_label_while_losing_its_lowest_voxel(shell, native):
    labels, affine, ids = shell
    originals = labels.copy(), affine.copy(), ids.copy()
    coarse = compare_shell_sampling(labels, affine, ids, 4)
    assert coarse["native"] == native
    assert coarse["sampled"] == {
        "origin_mm": (-8, -9, -70),
        "stride": (4, 3, 3),
        "spacing_mm": (4, 4.5, 3.75),
        **occupancy(2, -62.5, -64.375),
        "lowest_ids": [499, 725],
        "by_id": {
            499: occupancy(1, -62.5, -64.375),
            725: occupancy(1, -62.5, -64.375),
            771: occupancy(0, None, None),
        },
    }
    assert (coarse["sampled"]["by_id"][725]["min_center_z_mm"]
            - coarse["native"]["by_id"][725]["min_center_z_mm"]) == 5
    for value, original in zip(shell, originals):
        np.testing.assert_array_equal(value, original)


def test_2mm_recovers_both_725_voxels_but_still_misses_771(shell, native):
    labels, affine, ids = shell
    originals = labels.copy(), affine.copy(), ids.copy()
    fine = compare_shell_sampling(labels, affine, ids, 2)
    assert fine["native"] == native
    assert fine["sampled"] == {
        "origin_mm": (-8, -9, -70),
        "stride": (2, 1, 2),
        "spacing_mm": (2, 1.5, 2.5),
        **occupancy(3, -67.5, -68.75),
        "lowest_ids": [725],
        "by_id": {
            499: occupancy(1, -62.5, -63.75),
            725: occupancy(2, -67.5, -68.75),
            771: occupancy(0, None, None),
        },
    }
    for value, original in zip(shell, originals):
        np.testing.assert_array_equal(value, original)


def test_empty_sampled_union_ignores_surviving_unrequested_labels(shell):
    labels, affine, _ = shell
    result = compare_shell_sampling(labels, affine, [771], 4)
    assert result["native"]["count"] == 1
    assert result["sampled"] == {
        "origin_mm": (-8, -9, -70),
        "stride": (4, 3, 3),
        "spacing_mm": (4, 4.5, 3.75),
        **occupancy(0, None, None),
        "lowest_ids": [],
        "by_id": {771: occupancy(0, None, None)},
    }


def test_stride_rounds_ties_to_even_and_clamps_to_one(shell):
    labels, _, ids = shell
    affine = np.diag([1, 5, 0.5, 1])
    sampled = compare_shell_sampling(labels, affine, ids, 2.5)["sampled"]
    assert sampled["stride"] == (2, 1, 5)
    assert sampled["spacing_mm"] == (2, 5, 2.5)


@pytest.mark.parametrize("labels", [np.zeros((2, 2), int), np.zeros((2, 2, 2)),
                                    np.full((1, 1, 1), -1)])
def test_rejects_invalid_labels(labels):
    with pytest.raises(ValueError):
        compare_shell_sampling(labels, np.eye(4), [1], 4)


@pytest.mark.parametrize("row,col,value", [
    (0, 0, -1), (2, 2, 0), (1, 2, 0.1), (2, 3, np.nan), (3, 0, 1), (3, 3, 2),
])
def test_rejects_invalid_affine(shell, row, col, value):
    labels, affine, ids = shell
    affine[row, col] = value
    with pytest.raises(ValueError):
        compare_shell_sampling(labels, affine, ids, 4)


@pytest.mark.parametrize("ids", [[725, 725], [0], [-1], [1.5], [True]])
def test_rejects_invalid_ids(shell, ids):
    labels, affine, _ = shell
    with pytest.raises(ValueError):
        compare_shell_sampling(labels, affine, ids, 4)


@pytest.mark.parametrize("target", [0, -1, np.nan, np.inf, True])
def test_rejects_invalid_target(shell, target):
    with pytest.raises(ValueError):
        compare_shell_sampling(*shell, target)
