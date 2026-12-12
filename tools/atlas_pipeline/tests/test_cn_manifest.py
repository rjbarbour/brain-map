"""Synthetic producer contract. All labels and associations here are fictional."""

import json
from copy import deepcopy

import pytest

from tools.atlas_pipeline.cn_manifest import with_cranial_nerves


class _Lookup:
    def __init__(self):
        self.calls = []
        self.answers = {(901,): [7, 9, 10], (902,): [9, 10]}

    def __call__(self, labels):
        assert isinstance(labels, list)
        self.calls.append(labels.copy())
        answer = self.answers.get(tuple(labels))
        # Exercise both ownership boundaries. Mirrored hits reuse the same answer.
        labels.clear()
        return answer


@pytest.fixture
def manifest():
    def record(key, mesh, side, labels=None):
        result = {
            "id": key,
            "entityName": mesh,
            "displayName": "Repeated caption",
            "tier": "cortex" if labels is None else "brainstem_nucleus",
            "hemisphere": side,
            "triangleCount": 12,
            "colorHex": "#DDDDDD",
            "license": "CC0-1.0",
            "centroidMniMm": [0, 1, 2],
        }
        if labels is not None:
            result["sourceLabelIds"] = labels
        return result

    return {
        "schemaVersion": "1.0.0",
        "dataset": {
            "name": "Fixture", "doi": "test", "license": "CC0-1.0", "archiveSha256": "fixture"
        },
        "boundsMniMm": {"min": [-5, -5, -5], "max": [5, 5, 5]},
        "totalTriangles": 72,
        "structures": [
            record("shared-R", "MeshA", "right", [901]),
            record("shell", "MeshB", "left"),
            record("pair-L", "MeshC", "left", [902]),
            record("shared-L", "MeshD", "left", [901]),
            record("group", "MeshE", "midline", [901, 902]),
            record("unknown", "MeshF", "left", [903]),
        ],
    }


def test_exact_join_and_idempotence(manifest):
    before = deepcopy(manifest)
    expected = deepcopy(manifest)
    expected["schemaVersion"] = "1.1.0"
    records = {s["id"]: s for s in expected["structures"]}
    records["shared-R"]["anatomy"] = {"cranialNerves": [7, 9, 10]}
    records["pair-L"]["anatomy"] = {"cranialNerves": [9, 10]}
    records["shared-L"]["anatomy"] = {"cranialNerves": [7, 9, 10]}

    lookup = _Lookup()
    result = with_cranial_nerves(manifest, lookup=lookup)
    assert lookup.calls == [[901], [902], [901], [901, 902], [903]]
    assert result == expected
    assert manifest == before
    right, _, pair, left, _, _ = result["structures"]
    right_cn = right["anatomy"]["cranialNerves"]
    left_cn = left["anatomy"]["cranialNerves"]
    assert right_cn is not left_cn
    assert right_cn is not lookup.answers[(901,)]
    assert left_cn is not lookup.answers[(901,)]
    assert pair["anatomy"]["cranialNerves"] is not lookup.answers[(902,)]

    again = with_cranial_nerves(result, lookup=lookup)
    assert again == result == expected
    assert again["structures"][0]["anatomy"]["cranialNerves"] is not right_cn
    right["centroidMniMm"].clear()
    result["dataset"].clear()
    assert manifest == before
    assert again == expected


def test_reordered_records_preserve_hierarchy_and_source_order(manifest):
    manifest["schemaVersion"] = "1.1.0"
    manifest["anatomicalGroups"] = [{"id": "g", "displayName": "Group"}]
    records = manifest["structures"]
    records[0]["anatomy"] = {"kind": "tract", "parentId": "g", "notes": ["keep"]}
    records[4]["sourceLabelIds"].reverse()
    records.reverse()
    expected = deepcopy(manifest)
    lookup = _Lookup()
    result = with_cranial_nerves(manifest, lookup=lookup)
    assert manifest == expected
    assert lookup.calls == [[903], [902, 901], [901], [902], [901]]
    for record in expected["structures"]:
        if record["id"] in ("shared-R", "shared-L"):
            record.setdefault("anatomy", {})["cranialNerves"] = [7, 9, 10]
        elif record["id"] == "pair-L":
            record["anatomy"] = {"cranialNerves": [9, 10]}
    assert result == expected


@pytest.mark.parametrize("version", ["1.0.0", "1.1.0"])
def test_no_matches_preserve_version_and_omissions(manifest, version):
    manifest["schemaVersion"] = version
    expected = deepcopy(manifest)
    result = with_cranial_nerves(manifest, lookup=lambda labels: None)
    assert result == manifest == expected
    result["structures"][0]["sourceLabelIds"].clear()
    assert manifest == expected


def _assert_rejected(manifest, lookup):
    before = json.dumps(manifest)
    with pytest.raises(ValueError):
        with_cranial_nerves(manifest, lookup=lookup)
    assert json.dumps(manifest) == before


@pytest.mark.parametrize(
    "labels",
    [None, [], 901, "901", [0], [-1], [901, 901], [901, True], [901.0], ["901"], [[901]]],
)
def test_bad_source_membership(manifest, labels):
    manifest["structures"][-1]["sourceLabelIds"] = labels
    _assert_rejected(manifest, _Lookup())


@pytest.mark.parametrize(
    "answer",
    [[], [10, 9], [9, 9], [0], [13], [True], [9.0], ["9"], [None], [[9]], 9, "9", (9,)],
)
def test_bad_lookup_after_valid_hits(manifest, answer):
    lookup = _Lookup()
    lookup.answers[(903,)] = answer
    _assert_rejected(manifest, lookup)


def test_duplicate_ids_with_distinct_mesh_names(manifest):
    manifest["structures"][-1]["id"] = "shared-R"
    _assert_rejected(manifest, _Lookup())


@pytest.mark.parametrize("version", ["1.0.1", "1.2.0", "2.0.0", None])
def test_unsupported_version(manifest, version):
    manifest["schemaVersion"] = version
    _assert_rejected(manifest, _Lookup())


@pytest.mark.parametrize("key", ["shared-L", "unknown", "shell"])
def test_existing_association_without_agreement(manifest, key):
    manifest["schemaVersion"] = "1.1.0"
    record = next(s for s in manifest["structures"] if s["id"] == key)
    record["anatomy"] = {"cranialNerves": [7]}
    _assert_rejected(manifest, _Lookup())


def test_invalid_input_cannot_be_repaired_by_lookup(manifest):
    manifest["schemaVersion"] = "1.1.0"
    manifest["structures"][0]["anatomy"] = {"cranialNerves": [True]}
    _assert_rejected(manifest, lambda labels: [1])


@pytest.mark.parametrize("answer", [[True], [1.0]])
def test_equal_values_still_require_integer_lookup_results(manifest, answer):
    manifest["schemaVersion"] = "1.1.0"
    manifest["structures"][0]["anatomy"] = {"cranialNerves": [1]}
    lookup = _Lookup()
    lookup.answers[(901,)] = answer
    _assert_rejected(manifest, lookup)


def test_shared_input_anatomy_does_not_leak_to_unmatched_record(manifest):
    manifest["schemaVersion"] = "1.1.0"
    right, *_, unknown = manifest["structures"]
    right["anatomy"] = unknown["anatomy"] = {"kind": "region"}
    before = deepcopy(manifest)
    result = with_cranial_nerves(manifest, lookup=_Lookup())
    assert result["structures"][0]["anatomy"] == {"kind": "region", "cranialNerves": [7, 9, 10]}
    assert result["structures"][-1]["anatomy"] == {"kind": "region"}
    assert manifest == before
