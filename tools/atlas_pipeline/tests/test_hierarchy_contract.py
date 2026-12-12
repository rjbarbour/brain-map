"""Executable examples for the optional atlas hierarchy, independent of mesh QA."""

import json
from copy import deepcopy
from pathlib import Path

import pytest

from tools.atlas_pipeline.hierarchy import validate_hierarchy


CASES = json.loads(
    (Path(__file__).parent / "fixtures" / "hierarchy_v1.json").read_text(encoding="utf-8")
)
EXPECTED = {
    "legacy": True,
    "grouped_bilateral": True,
    "midline": True,
    "unknown": True,
    "shared_cn": True,
    "missing_parent": False,
    "cycle": False,
    "boolean_cn": False,
}


def example(name):
    return deepcopy(next(case["input"] for case in CASES if case["name"] == name))


def assert_contract(manifest, accepted):
    # Python equality alone cannot distinguish True, 1 and 1.0 after coercion.
    before = json.dumps(manifest)
    if accepted:
        assert validate_hierarchy(manifest) is None
    else:
        with pytest.raises(ValueError):
            validate_hierarchy(manifest)
    assert json.dumps(manifest) == before


def test_examples_cover_the_agreed_cases():
    assert sorted(case["name"] for case in CASES) == sorted(EXPECTED)
    legacy = example("legacy")
    assert legacy["schemaVersion"] == "1.0.0"
    assert "anatomicalGroups" not in legacy
    assert all("anatomy" not in record for record in legacy["structures"])
    assert any(record["hemisphere"] == "midline" for record in example("midline")["structures"])
    assert any("anatomy" not in record for record in example("unknown")["structures"])
    assert [
        record["anatomy"]["cranialNerves"] for record in example("shared_cn")["structures"]
    ] == [[9, 10], [7, 9, 10]]


@pytest.mark.parametrize("case", CASES, ids=lambda case: case["name"])
def test_frozen_contract(case):
    expected = EXPECTED[case["name"]]
    assert case["accepted"] is expected
    assert case["reason"].strip()
    if case["name"] != "legacy":
        assert case["input"]["schemaVersion"] == "1.1.0"
    assert_contract(deepcopy(case["input"]), expected)


def test_relationships_use_ids_even_after_renaming():
    manifest = example("grouped_bilateral")
    records = {record["id"]: record for record in manifest["structures"]}
    left, right = records["hip-L"], records["hip-R"]
    assert (left["entityName"], right["entityName"]) == ("LeftHippocampus", "RightHippocampus")
    parent = left["anatomy"]["parentId"]
    assert right["anatomy"]["parentId"] == parent
    group = next(group for group in manifest["anatomicalGroups"] if group["id"] == parent)
    left["displayName"] = "Renamed record"
    group["displayName"] = "Renamed group"
    assert_contract(manifest, True)
    left["anatomy"]["parentId"] = group["displayName"]
    assert_contract(manifest, False)


@pytest.fixture
def manifest():
    return example("unknown")


def test_forward_reference_and_group_only_parent(manifest):
    manifest["anatomicalGroups"] = [
        {"id": "child", "displayName": "Child", "parentId": "root"},
        {"id": "root", "displayName": "Root"},
    ]
    record = manifest["structures"][0]
    record["anatomy"] = {"parentId": "child", "kind": "tract", "cranialNerves": [1, 12]}
    assert_contract(manifest, True)
    record["anatomy"]["parentId"] = record["id"]
    assert_contract(manifest, False)


def test_disjoint_ids():
    manifest = example("grouped_bilateral")
    manifest["anatomicalGroups"].append({"id": "hip-R", "displayName": "Collision"})
    assert_contract(manifest, False)


GROUP = {"id": "g", "displayName": "Group"}


@pytest.mark.parametrize(
    "groups",
    [
        None, {}, [None], [{"id": "g"}], [{"displayName": "Group"}],
        [GROUP, {**GROUP, "displayName": "Duplicate"}],
        [{**GROUP, "parentId": "missing"}],
        [{**GROUP, "parentId": "g"}],
        [
            {**GROUP, "parentId": "h"},
            {"id": "h", "displayName": "Other", "parentId": "g"},
        ],
        [{**GROUP, "meshPath": "/BrainAtlasRoot/Unexpected"}],
        [{**GROUP, "triangleCount": 12}],
    ],
)
def test_invalid_groups(manifest, groups):
    manifest["anatomicalGroups"] = groups
    assert_contract(manifest, False)


@pytest.mark.parametrize("field", ["id", "displayName", "parentId"])
@pytest.mark.parametrize("value", [None, "", " \t", 1, []])
def test_group_strings(manifest, field, value):
    manifest["anatomicalGroups"] = [{**GROUP, field: value}]
    assert_contract(manifest, False)


@pytest.mark.parametrize(
    "anatomy",
    [
        {}, {"kind": "nucleus"}, {"kind": "tract"}, {"kind": "root"},
        {"kind": "region"}, {"kind": "cavity"}, {"cranialNerves": [1, 12]},
    ],
)
def test_fields_can_be_supplied_independently_without_groups(manifest, anatomy):
    manifest["structures"][0]["anatomy"] = anatomy
    assert_contract(manifest, True)


@pytest.mark.parametrize(
    "anatomy",
    [
        None, [], "region",
        {"parentId": None}, {"parentId": []}, {"parentId": "missing"},
        {"kind": None}, {"kind": []}, {"kind": "Nucleus"}, {"kind": "unknown"},
    ],
)
def test_invalid_anatomy(manifest, anatomy):
    manifest["structures"][0]["anatomy"] = anatomy
    assert_contract(manifest, False)


@pytest.mark.parametrize(
    "nerves",
    [
        None, [], 9, "9", [10, 9], [9, 9], [0], [13],
        ["9"], [9.0], [9.5], [True], [False], [None], [7, "9"], [[9]],
    ],
)
def test_invalid_cranial_nerves(manifest, nerves):
    manifest["structures"][0]["anatomy"] = {"cranialNerves": nerves}
    assert_contract(manifest, False)
