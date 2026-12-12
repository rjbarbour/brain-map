"""Project explicit source associations onto an in-memory atlas catalogue."""

from __future__ import annotations

from collections.abc import Callable
from copy import deepcopy

from .hierarchy import validate_hierarchy


def _validate_sources(records: list[dict]) -> None:
    seen = set()
    for record in records:
        record_id = record["id"]
        if record_id in seen:
            raise ValueError(f"duplicate structure id {record_id!r}")
        seen.add(record_id)

        if "sourceLabelIds" not in record:
            continue
        labels = record["sourceLabelIds"]
        if (
            not isinstance(labels, list)
            or not labels
            or any(type(label) is not int or label <= 0 for label in labels)
            or len(set(labels)) != len(labels)
        ):
            raise ValueError(f"expected distinct positive integer sourceLabelIds for {record_id!r}")


def with_cranial_nerves(
    manifest: dict, *, lookup: Callable[[list[int]], list[int] | None]
) -> dict:
    """Copy a base-validated manifest, requiring exact support for every association."""
    validate_hierarchy(manifest)
    if manifest.get("schemaVersion") not in ("1.0.0", "1.1.0"):
        raise ValueError("expected schemaVersion 1.0.0 or 1.1.0")
    _validate_sources(manifest["structures"])

    result = deepcopy(manifest)
    for record in result["structures"]:
        labels = record.get("sourceLabelIds")
        nerves = lookup(labels.copy()) if labels is not None else None
        if nerves is not None and not isinstance(nerves, list):
            raise ValueError("lookup must return a list or None")

        anatomy = record.get("anatomy", {})
        if "cranialNerves" in anatomy and anatomy["cranialNerves"] != nerves:
            raise ValueError(f"conflicting cranialNerves for {record['id']!r}")
        if nerves is not None:
            # Records may share an anatomy object, and the lookup may reuse a list.
            record["anatomy"] = {**anatomy, "cranialNerves": nerves.copy()}
            result["schemaVersion"] = "1.1.0"

    validate_hierarchy(result)
    return result
