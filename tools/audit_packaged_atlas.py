"""Compare an extracted app's atlas with independent release evidence offline."""

import argparse
import hashlib
import json
import re
import stat
import sys
from pathlib import Path


MESH = "BrainSurface.usdz"
MANIFEST = "manifest.json"
PAYLOAD_SUFFIXES = (
    ".usd", ".usda", ".usdc", ".usdz", ".glb", ".gltf", ".obj", ".stl",
    ".ply", ".off", ".vtk", ".vtp", ".vtu", ".dae", ".fbx", ".scn",
    ".surf", ".pial", ".white", ".inflated", ".sphere", ".gii", ".trk", ".tck",
    ".nii", ".mgh", ".mgz", ".nrrd", ".nhdr", ".mnc", ".img", ".hdr",
    ".mha", ".mhd", ".dcm", ".mif",
)


class AuditError(Exception):
    """Only fixed, non-sensitive reason codes may leave the checker."""


class Parser(argparse.ArgumentParser):
    def error(self, message):
        self.exit(2, "INVALID_ARGUMENTS\n")


class Pin(argparse.Action):
    def __call__(self, parser, namespace, values, option_string=None):
        if getattr(namespace, self.dest) is not None:
            parser.error("DUPLICATE_PIN")
        setattr(namespace, self.dest, values)


def locate_pair(app):
    if app.suffix != ".app" or not stat.S_ISDIR(app.lstat().st_mode):
        raise AuditError("INVALID_APP")

    # Inspect an immutable tree without following links or opening special files.
    found = {MESH: [], MANIFEST: []}
    pending = [app]
    while pending:
        directory = pending.pop()
        for path in sorted(directory.iterdir()):
            mode = path.lstat().st_mode
            if stat.S_ISLNK(mode):
                raise AuditError("SYMLINK")
            if stat.S_ISDIR(mode):
                if path.name in found:
                    raise AuditError("INVALID_LOCATION")
                pending.append(path)
            elif not stat.S_ISREG(mode):
                raise AuditError("SPECIAL_FILE")
            elif path.name in found:
                found[path.name].append(path.parent)
            elif path.name.lower().removesuffix(".gz").endswith(PAYLOAD_SUFFIXES):
                raise AuditError("EXTRA_PAYLOAD")
            elif path.name.lower() == MANIFEST:
                raise AuditError("SHADOW_MANIFEST")

    if any(len(parents) > 1 for parents in found.values()):
        raise AuditError("SHADOW_COPY")
    if not all(found.values()):
        raise AuditError("MISSING_FILE")
    directory = found[MESH][0]
    if directory != found[MANIFEST][0] or directory not in (app, app / "StagedAtlas"):
        raise AuditError("INVALID_LOCATION")
    return directory


def unique_object(pairs):
    obj = dict(pairs)
    if len(obj) != len(pairs):
        raise AuditError("DUPLICATE_KEY")
    return obj


def reject_constant(value):
    raise AuditError("INVALID_JSON")


def check_manifest(data, doi, archive):
    manifest = json.loads(data.decode("utf-8"), object_pairs_hook=unique_object,
                          parse_constant=reject_constant)
    if not isinstance(manifest, dict):
        raise AuditError("INVALID_MANIFEST")
    schema = manifest.get("schemaVersion")
    if not isinstance(schema, str) or not re.fullmatch(r"1\.[0-9]+(?:\.[0-9]+)?", schema):
        raise AuditError("INVALID_SCHEMA")
    dataset = manifest.get("dataset")
    if not isinstance(dataset, dict):
        raise AuditError("INVALID_DATASET")
    if dataset.get("doi") != doi:
        raise AuditError("DOI_MISMATCH")
    digest = dataset.get("archiveSha256")
    if not isinstance(digest, str) or digest.lower() != archive:
        raise AuditError("ARCHIVE_MISMATCH")
    if dataset.get("license") != "CC0-1.0":
        raise AuditError("DATASET_LICENSE")
    records = manifest.get("structures")
    if not isinstance(records, list) or not records:
        raise AuditError("INVALID_STRUCTURES")
    for record in records:
        if not isinstance(record, dict) or record.get("license") != "CC0-1.0":
            raise AuditError("STRUCTURE_LICENSE")


def audit(args):
    directory = locate_pair(args.app)
    digest = hashlib.sha256()
    with (directory / MESH).open("rb") as mesh:
        for block in iter(lambda: mesh.read(1024 * 1024), b""):
            digest.update(block)
    if digest.hexdigest() != args.usdz_sha256:
        raise AuditError("USDZ_MISMATCH")
    data = (directory / MANIFEST).read_bytes()
    if hashlib.sha256(data).hexdigest() != args.manifest_sha256:
        raise AuditError("MANIFEST_MISMATCH")
    check_manifest(data, args.dataset_doi, args.archive_sha256)


def sha256_pin(value):
    if not re.fullmatch(r"[0-9a-fA-F]{64}", value):
        raise argparse.ArgumentTypeError("INVALID_HASH")
    return value.lower()


def main():
    parser = Parser(
        description=__doc__, allow_abbrev=False,
        epilog="Supply all pins from a trusted source independent of the app. "
               "Checks provenance consistency only. Does not certify rights or bundle safety. "
               "Exit 0 for OK, 1 for failed evidence, 2 for invalid arguments.",
    )
    parser.add_argument("app", type=Path, help="already extracted, read-only .app directory")
    parser.add_argument("--usdz-sha256", required=True, action=Pin, type=sha256_pin, metavar="HEX",
                        help="expected SHA-256 of BrainSurface.usdz")
    parser.add_argument("--manifest-sha256", required=True, action=Pin, type=sha256_pin, metavar="HEX",
                        help="expected SHA-256 of manifest.json")
    parser.add_argument("--dataset-doi", required=True, action=Pin, metavar="DOI", help="expected dataset DOI")
    parser.add_argument("--archive-sha256", required=True, action=Pin, type=sha256_pin, metavar="HEX",
                        help="expected SHA-256 of the source dataset archive")
    args = parser.parse_args()
    if not re.fullmatch(r"10\.[0-9]+/\S+", args.dataset_doi):
        parser.error("INVALID_DOI")
    try:
        audit(args)
    except AuditError as error:
        print(error, file=sys.stderr)
    except OSError:
        print("READ_ERROR", file=sys.stderr)
    except (ValueError, RecursionError):
        print("INVALID_JSON", file=sys.stderr)
    else:
        print("OK")
        return 0
    return 1


if __name__ == "__main__":
    sys.exit(main())
