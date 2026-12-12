"""Validate optional atlas hierarchy metadata independently of package checks."""

from __future__ import annotations

from graphlib import TopologicalSorter


_KINDS = ("nucleus", "tract", "root", "region", "cavity")


def _nonblank(value: object, field: str) -> str:
    if not isinstance(value, str) or not value.strip():
        raise ValueError(f"{field} must be a nonblank string")
    return value


def _validate_nerves(nerves: object) -> None:
    if not isinstance(nerves, list) or not nerves:
        raise ValueError("cranialNerves must be a nonempty array")
    previous = 0
    for nerve in nerves:
        # bool is an int subclass in Python, but a distinct JSON type.
        if type(nerve) is not int or not previous < nerve <= 12:
            raise ValueError("cranialNerves must be strictly increasing integers from 1 to 12")
        previous = nerve


def _validate_groups(groups: object) -> set[str]:
    if not isinstance(groups, list):
        raise ValueError("anatomicalGroups must be an array")
    ids = set()
    graph = TopologicalSorter()
    for group in groups:
        if not isinstance(group, dict) or group.keys() - {"id", "displayName", "parentId"}:
            raise ValueError("groups may contain only id, displayName and parentId")
        group_id = _nonblank(group.get("id"), "group id")
        _nonblank(group.get("displayName"), "group displayName")
        if group_id in ids:
            raise ValueError(f"duplicate group id {group_id!r}")
        ids.add(group_id)

    # Resolve links after collecting all IDs so parents may follow their children.
    for group in groups:
        if "parentId" in group:
            parent = _nonblank(group["parentId"], "group parentId")
            if parent not in ids:
                raise ValueError(f"unknown group parentId {parent!r}")
            graph.add(group["id"], parent)
    graph.prepare()  # CycleError is a ValueError, including for self-links.
    return ids


def validate_hierarchy(manifest: dict) -> None:
    """Raise ValueError for invalid hierarchy metadata without altering the manifest."""
    if not isinstance(manifest, dict) or not isinstance(manifest.get("structures"), list):
        raise ValueError("expected a manifest with a structures array")
    group_ids = _validate_groups(manifest.get("anatomicalGroups", []))
    for record in manifest["structures"]:
        if not isinstance(record, dict):
            raise ValueError("each structure must be an object")
        record_id = _nonblank(record.get("id"), "structure id")
        if record_id in group_ids:
            raise ValueError(f"group id {record_id!r} conflicts with a structure id")

        if "anatomy" not in record:
            continue
        anatomy = record["anatomy"]
        if not isinstance(anatomy, dict):
            raise ValueError("anatomy must be an object")
        if "parentId" in anatomy:
            parent = _nonblank(anatomy["parentId"], "anatomy parentId")
            if parent not in group_ids:
                raise ValueError(f"unknown anatomy parentId {parent!r}")
        if "kind" in anatomy and anatomy["kind"] not in _KINDS:
            raise ValueError(f"invalid anatomy kind for {record_id!r}")
        if "cranialNerves" in anatomy:
            _validate_nerves(anatomy["cranialNerves"])
