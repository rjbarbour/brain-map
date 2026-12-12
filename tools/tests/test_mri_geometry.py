"""Executable literals from https://github.com/rjbarbour/brain-map/issues/41#issuecomment-7659761169."""

from hashlib import sha256

import pytest

from tools.tests.mri_sampling_probe import Probe, keeps


# Intensity -> (voxel centre, MNI mm, model metres). Neither direction uses
# the other direction's output as its input.
CENTRES = {
    52: ((1, 2, 3), (0, 0, 0), (0, 0, 0)),
    53: ((2, 2, 3), (-1, 0, 0), (.001, 0, 0)),
    51: ((0, 2, 3), (1, 0, 0), (-.001, 0, 0)),
    55: ((1, 3, 3), (0, 1, 0), (0, 0, .001)),
    49: ((1, 1, 3), (0, -1, 0), (0, 0, -.001)),
    67: ((1, 2, 4), (0, 0, 1), (0, .001, 0)),
    37: ((1, 2, 2), (0, 0, -1), (0, -.001, 0)),
    0: ((0, 0, 0), (1, -2, -3), (-.001, -.003, -.002)),
    2: ((2, 0, 0), (-1, -2, -3), (.001, -.003, -.002)),
    12: ((0, 4, 0), (1, 2, -3), (-.001, -.003, .002)),
    14: ((2, 4, 0), (-1, 2, -3), (.001, -.003, .002)),
    90: ((0, 0, 6), (1, -2, 3), (-.001, .003, -.002)),
    92: ((2, 0, 6), (-1, -2, 3), (.001, .003, -.002)),
    102: ((0, 4, 6), (1, 2, 3), (-.001, .003, .002)),
    104: ((2, 4, 6), (-1, 2, 3), (.001, .003, .002)),
}
AFFINE = ((-1, 0, 0, 1), (0, 1, 0, -2), (0, 0, 1, -3), (0, 0, 0, 1))
# #41 allows 1e-9 m per component. Here each index step spans 1 mm.
ABS_M = 1e-9
ABS_MM = ABS_M * 1000


def make_probe(affine=AFFINE, coverage=((-1, -2, -3), (1, 2, 3))):
    data = bytes(range(105))
    return Probe(
        data=data, shape=(3, 5, 7), affine=affine,
        reference="synthetic", expected_reference="synthetic",
        sha256=sha256(data).hexdigest(), coverage=coverage, byte_limit=105,
    )


def assert_sample(probe, model, ijk, value):
    continuous, observed = probe.sample(model)
    assert continuous == pytest.approx(ijk, abs=ABS_MM, rel=0)
    assert observed == value


@pytest.mark.parametrize("value", CENTRES)
def test_centre_both_directions(value):
    probe = make_probe()
    ijk, mni, model = CENTRES[value]
    k, remainder = divmod(value, 15)
    j, i = divmod(remainder, 3)
    assert (i, j, k) == ijk
    assert probe.mni_mm(ijk) == pytest.approx(mni, abs=ABS_MM, rel=0)
    assert probe.model_m(ijk) == pytest.approx(model, abs=ABS_M, rel=0)
    assert_sample(probe, model, ijk, value)


@pytest.mark.parametrize(
    "model, ijk, value",
    [
        ((-.001501, 0, 0), (-.501, 2, 3), None),
        ((-.001500, 0, 0), (-.500, 2, 3), 51),
        ((-.001499, 0, 0), (-.499, 2, 3), 51),
        ((.001499, 0, 0), (2.499, 2, 3), 53),
        ((.001500, 0, 0), (2.500, 2, 3), None),
        ((.001501, 0, 0), (2.501, 2, 3), None),
        ((0, 0, -.002501), (1, -.501, 3), None),
        ((0, 0, -.002500), (1, -.500, 3), 46),
        ((0, 0, -.002499), (1, -.499, 3), 46),
        ((0, 0, .002499), (1, 4.499, 3), 58),
        ((0, 0, .002500), (1, 4.500, 3), None),
        ((0, 0, .002501), (1, 4.501, 3), None),
        ((0, -.003501, 0), (1, 2, -.501), None),
        ((0, -.003500, 0), (1, 2, -.500), 7),
        ((0, -.003499, 0), (1, 2, -.499), 7),
        ((0, .003499, 0), (1, 2, 6.499), 97),
        ((0, .003500, 0), (1, 2, 6.500), None),
        ((0, .003501, 0), (1, 2, 6.501), None),
    ],
)
def test_half_open_outer_faces(model, ijk, value):
    assert_sample(make_probe(), model, ijk, value)


@pytest.mark.parametrize(
    "model, ijk, value",
    [
        ((-.0005, 0, 0), (.5, 2, 3), 52),
        ((0, 0, .0005), (1, 2.5, 3), 55),
        ((0, -.0005, 0), (1, 2, 2.5), 52),
    ],
)
def test_internal_ties_choose_larger_index(model, ijk, value):
    assert_sample(make_probe(), model, ijk, value)


@pytest.mark.parametrize(
    "plane, kept, discarded",
    [("sagittal", 53, 51), ("coronal", 49, 55), ("axial", 37, 67)],
)
def test_flipping_only_changes_visibility(plane, kept, discarded):
    probe = make_probe()
    for value in (kept, discarded, 52):
        ijk, _, model = CENTRES[value]
        assert_sample(probe, model, ijk, value)
        assert keeps(model, plane, False) == (value != discarded)
        assert_sample(probe, model, ijk, value)
        assert keeps(model, plane, True) == (value != kept)
        assert_sample(probe, model, ijk, value)


@pytest.mark.parametrize(
    "affine, value, wrong_ijk, wrong_value",
    [
        pytest.param(
            ((1, 0, 0, -1), (0, 1, 0, -2), (0, 0, 1, -3), (0, 0, 0, 1)),
            53, (0, 2, 3), 51, id="reflected-x",
        ),
        pytest.param(
            ((-1, 0, 0, 1), (0, 0, 1, -3), (0, 1, 0, -2), (0, 0, 0, 1)),
            55, (1, 2, 4), 67, id="swapped-y-z",
        ),
        pytest.param(
            ((-1, 0, 0, 1.5), (0, 1, 0, -2), (0, 0, 1, -3), (0, 0, 0, 1)),
            52, (1.5, 2, 3), 53, id="half-step-i",
        ),
    ],
)
def test_centre_assertion_detects_mutated_affine(affine, value, wrong_ijk, wrong_value):
    # The common central box allows each bad transform through package validation.
    probe = make_probe(affine, coverage=((-0.5, -1, -1), (0.5, 1, 1)))
    ijk, _, model = CENTRES[value]
    assert_sample(probe, model, wrong_ijk, wrong_value)
    with pytest.raises(AssertionError):
        assert_sample(probe, model, ijk, value)
