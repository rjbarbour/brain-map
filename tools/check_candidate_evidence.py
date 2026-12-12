"""Compare release observations offline without printing evidence values."""

import json
import re
import sys
from pathlib import Path

KINDS = ("simulator", "assignment", "installation", "device", "archive")
FIELDS = (
    "mainSha", "version", "appleBuild", "atlasTag",
    "usdzSha256", "manifestSha256", "mri", "mriSha256",
)
HEX_LENGTHS = {"mainSha": 40, "usdzSha256": 64, "manifestSha256": 64, "mriSha256": 64}


def _valid_field(field, value):
    if not isinstance(value, str) or not value.strip():
        return False
    if field in HEX_LENGTHS:
        return len(value) == HEX_LENGTHS[field] and re.fullmatch("[0-9a-fA-F]+", value) is not None
    if field == "mri":
        return value in ("included", "excluded")
    return True


def _identity_errors(identity, path, expected=None):
    """Validate a candidate and optionally compare with a validated reference."""
    if not isinstance(identity, dict):
        return [path]

    errors = []
    for field in FIELDS:
        if field == "mriSha256":
            mri = identity.get("mri")
            if mri == "excluded" and field in identity:
                errors.append(f"{path}.{field}")
                continue
            if mri != "included" and field not in identity:
                continue

        value = identity.get(field)
        if not _valid_field(field, value):
            errors.append(f"{path}.{field}")
        elif expected is not None and field in expected:
            reference = expected[field]
            if field in HEX_LENGTHS:
                value, reference = value.lower(), reference.lower()
            if value != reference:
                errors.append(f"{path}.{field}")
    return errors


def check_evidence(record):
    """Return observed kinds, pending kinds and invalid or mismatched field paths."""
    if not isinstance(record, dict):
        return [], list(KINDS), ["input"]

    candidate = record.get("candidate")
    errors = _identity_errors(candidate, "candidate")
    reference = candidate if not errors else None
    rows = record.get("observations")
    if not isinstance(rows, list):
        return [], list(KINDS), errors + ["observations"]

    seen = set()
    for index, row in enumerate(rows):
        path = f"observations[{index}]"
        if not isinstance(row, dict):
            errors.append(path)
            continue

        kind = row.get("kind")
        row_errors = _identity_errors(row.get("candidate"), f"{path}.candidate", reference)
        if kind not in KINDS:
            row_errors.append(f"{path}.kind")
        if reference is not None and not row_errors:
            seen.add(kind)
        errors.extend(row_errors)

    observed = [kind for kind in KINDS if kind in seen]
    pending = [kind for kind in KINDS if kind not in seen]
    return observed, pending, errors


def _unique_object(pairs):
    # Last-key-wins decoding could silently hide a conflicting build or observation.
    result = dict(pairs)
    if len(result) != len(pairs):
        raise ValueError
    return result


def _reject_constant(_value):
    # Python's decoder otherwise accepts NaN and infinities outside JSON.
    raise ValueError


def main(args):
    if args in (["-h"], ["--help"]):
        print("Usage: python3 tools/check_candidate_evidence.py evidence.json")
        print("Supply a candidate and observations, each with its own candidate and kind.")
        print("Exit 0 means consistent identities. Categories may still be pending.")
        return 0
    if len(args) != 1:
        print("input")
        return 1

    try:
        record = json.loads(
            Path(args[0]).read_text(encoding="utf-8"),
            object_pairs_hook=_unique_object,
            parse_constant=_reject_constant,
        )
    except (OSError, ValueError, RecursionError):
        print("input")
        return 1

    observed, pending, errors = check_evidence(record)
    print("observed:", *observed)
    print("pending:", *pending)
    for path in errors:
        print(path)
    return int(bool(errors))


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
