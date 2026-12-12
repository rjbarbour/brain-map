"""Reviewed cranial nerve numbers for NextBrain source labels on either side."""

from __future__ import annotations

_CN_BY_SOURCE: dict[int, tuple[int, ...]] = {
    # Optic nerve and short roots
    # https://github.com/rjbarbour/brain-map/issues/57#issuecomment-7660121428
    114: (2,),
    386: (3,),
    535: (4,),
    624: (7,),
    # Brainstem nuclei and tracts
    # https://github.com/rjbarbour/brain-map/issues/57#issuecomment-7660131302
    447: (3,),
    464: (3,),
    520: (4,),
    600: (5,),
    630: (5,),
    645: (5,),
    659: (5,),
    666: (7,),
    669: (5,),
    677: (5,),
    682: (6,),
    683: (8,),
    689: (8,),
    690: (8,),
    693: (9, 10),
    694: (8,),
    703: (8,),
    717: (7, 9, 10),
    724: (12,),
    725: (10,),
    731: (8,),
    771: (11,),
}


def cranial_nerves_for(source_label_ids: list[int]) -> list[int] | None:
    """Return a fresh list for a reviewed singleton, or None to omit cranialNerves.

    Raise ValueError unless the input is a list of distinct positive integers.
    """
    if not isinstance(source_label_ids, list):
        raise ValueError("source_label_ids must be a list")
    if any(type(label) is not int or label <= 0 for label in source_label_ids):
        raise ValueError("source label IDs must be positive integers")
    if len(set(source_label_ids)) != len(source_label_ids):
        raise ValueError("source label IDs must be distinct")

    if len(source_label_ids) != 1:
        return None
    nerves = _CN_BY_SOURCE.get(source_label_ids[0])
    return list(nerves) if nerves is not None else None
