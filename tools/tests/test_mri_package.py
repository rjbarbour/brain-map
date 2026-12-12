"""Synthetic package admission checks for the test-only MRI probe (#59)."""

from hashlib import sha256

import pytest

from tools.tests.mri_sampling_probe import Probe


DATA = bytes(range(105))
AFFINE = (
    (-1, 0, 0, 1),
    (0, 1, 0, -2),
    (0, 0, 1, -3),
    (0, 0, 0, 1),
)
PACKAGE = dict(
    data=DATA,
    shape=(3, 5, 7),
    affine=AFFINE,
    reference="synthetic",
    expected_reference="synthetic",
    sha256=sha256(DATA).hexdigest(),
    coverage=((-1, -2, -3), (1, 2, 3)),
    byte_limit=105,
)


def test_accepts_exact_byte_limit_and_full_centre_coverage():
    probe = Probe(**PACKAGE)
    assert probe.sample((0, 0, 0)) == ((1, 2, 3), 52)


@pytest.mark.parametrize(
    "change",
    [
        pytest.param(dict(byte_limit=104), id="one-byte-over-limit"),
        pytest.param(
            dict(data=DATA[:-1], sha256=sha256(DATA[:-1]).hexdigest()),
            id="truncated-with-matching-hash",
        ),
        pytest.param(dict(sha256=sha256(DATA[::-1]).hexdigest()), id="wrong-hash"),
        pytest.param(dict(reference="other"), id="wrong-reference"),
        pytest.param(dict(shape=(3, 35)), id="missing-axis"),
        pytest.param(dict(shape=(3, 5, 7, 1)), id="extra-axis"),
        pytest.param(dict(shape=(3, 0, 7)), id="zero-dimension"),
        pytest.param(dict(shape=(-3, -5, 7)), id="negative-dimensions"),
        pytest.param(dict(shape=(3, 5.0, 7)), id="floating-dimension"),
        pytest.param(
            dict(affine=(AFFINE[0], (-2, 0, 0, 2), *AFFINE[2:])),
            id="singular-affine",
        ),
        pytest.param(
            dict(affine=((float("nan"), 0, 0, 1), *AFFINE[1:])),
            id="nan-scale",
        ),
        pytest.param(
            dict(affine=((-1, 0, 0, float("inf")), *AFFINE[1:])),
            id="infinite-translation",
        ),
        pytest.param(dict(coverage=((-1.25, -2, -3), (1, 2, 3))), id="missing-low-x"),
        pytest.param(dict(coverage=((-1, -2, -3), (1, 2, 3.25))), id="missing-high-z"),
    ],
)
def test_rejects_before_returning_a_sampler(change):
    with pytest.raises(ValueError):
        Probe(**(PACKAGE | change))


def test_boolean_is_not_a_dimension_even_when_length_and_coverage_match():
    # A singleton i axis covers only x = 1 mm. True would count as 1 in a product.
    package = PACKAGE | dict(shape=(1, 15, 7), coverage=((1, -2, -3), (1, 12, 3)))
    Probe(**package)
    with pytest.raises(ValueError):
        Probe(**(package | dict(shape=(True, 15, 7))))
