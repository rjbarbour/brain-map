"""Check the standalone lookup against the reviewed CN index from #57."""

from copy import deepcopy

import pytest

from tools.atlas_pipeline.cn_associations import _CN_BY_SOURCE, cranial_nerves_for


# Keep the evidence in CN order, including both V tracts and the three short roots.
# https://github.com/rjbarbour/brain-map/issues/57#issuecomment-7660131302
# https://github.com/rjbarbour/brain-map/issues/57#issuecomment-7660121428
SOURCES_BY_CN = {
    2: {114},
    3: {447, 464, 386},
    4: {520, 535},
    5: {630, 645, 659, 669, 600, 677},
    6: {682},
    7: {666, 717, 624},
    8: {683, 689, 690, 694, 703, 731},
    9: {693, 717},
    10: {693, 717, 725},
    11: {771},
    12: {724},
}


def test_exact_reviewed_sources_and_associations():
    sources = set().union(*SOURCES_BY_CN.values())
    assert len(sources) == 26
    assert set(_CN_BY_SOURCE) == sources

    links = 0
    for source in sorted(sources):
        expected = sorted(cn for cn, ids in SOURCES_BY_CN.items() if source in ids)
        result = cranial_nerves_for([source])
        assert result == expected, f"source {source}"
        assert all(type(cn) is int for cn in result)
        links += len(result)
    assert links == 29


def test_mirrored_records_share_associations_but_get_fresh_lists():
    left = {
        "id": "alpha-L", "entityName": "LeftMeshA", "displayName": "Sample A",
        "hemisphere": "left", "tier": "brainstem_nucleus", "sourceLabelIds": [717],
    }
    right = {
        "id": "beta-R", "entityName": "RightMeshB", "displayName": "Other caption",
        "hemisphere": "right", "tier": "cn_root", "sourceLabelIds": [717],
    }
    original = deepcopy((left, right))
    left_cns = cranial_nerves_for(left["sourceLabelIds"])
    right_cns = cranial_nerves_for(right["sourceLabelIds"])
    assert left_cns == right_cns == [7, 9, 10]
    left_cns.clear()
    assert right_cns == [7, 9, 10]
    assert cranial_nerves_for([717]) == [7, 9, 10]
    assert (left, right) == original


@pytest.mark.parametrize("source", [687, 465, 161, 208, 50, 538, 24, 826, 699, 99999])
def test_unlisted_singleton_has_no_association(source):
    assert cranial_nerves_for([source]) is None


@pytest.mark.parametrize("ids", [[], [48, 118, 393], [693, 717], [717, 687], [677, 600]])
def test_empty_or_grouped_sources_have_no_association(ids):
    original = ids.copy()
    assert cranial_nerves_for(ids) is None
    assert ids == original


@pytest.mark.parametrize(
    "ids",
    [
        None, 693, "693", (693,), {693: 1},
        [True], [False], [693.0], ["693"], [0], [-1], [None], [[693]],
        [693, 693], [693, 717, 693], [717, True], [693, 0], [687, "693"],
    ],
)
def test_malformed_sources_are_rejected_before_lookup(ids):
    original = deepcopy(ids)
    with pytest.raises(ValueError):
        cranial_nerves_for(ids)
    assert ids == original
