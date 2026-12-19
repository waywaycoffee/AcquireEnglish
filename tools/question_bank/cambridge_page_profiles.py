#!/usr/bin/env python3
"""Structural profiles for Cambridge page-mode paper indexes.

The mobile parser enforces section/key counts and media filename shapes.  This
module keeps the server-side preflight checks independent from OSS access so
they can be unit tested and reused by level-specific staged publishers.
"""
from __future__ import annotations

import re
from dataclasses import dataclass
from typing import Mapping, Sequence

MEDIA_NAME_RE = re.compile(r"^[a-f0-9]{64}\.(jpg|mp3)$")
IMAGE_NAME_RE = re.compile(r"^[a-f0-9]{64}\.jpg$")
AUDIO_NAME_RE = re.compile(r"^[a-f0-9]{64}\.mp3$")


@dataclass(frozen=True)
class PaperProfile:
    sections: int
    key_counts: tuple[int, ...]
    # Each entry is either one allowed mode or a tuple of allowed modes.
    modes: tuple[int | tuple[int, ...], ...]
    minutes: int
    audio_required: bool
    audio_count: int | None
    script_required: bool


PET_PROFILE = (
    PaperProfile(6, (5, 5, 5, 5, 6, 6), (3, 8, 4, 8, 4, 0), 45, False, 0, False),
    PaperProfile(2, (1, 1), (-1, -1), 45, False, 0, False),
    PaperProfile(4, (7, 6, 6, 6), (3, 3, 0, 3), 30, True, 4, True),
    PaperProfile(4, (1, 1, 1, 1), (-2, -2, -2, -2), 12, False, 0, False),
)

FCE_PROFILE = (
    PaperProfile(
        7,
        (8, 8, 8, 6, 6, 6, 10),
        (4, 0, 0, 0, 4, 7, (4, 5)),
        75,
        False,
        0,
        False,
    ),
    PaperProfile(2, (1, 1), (-1, -1), 80, False, 0, False),
    PaperProfile(4, (8, 10, 5, 7), (3, 0, 8, 3), 45, True, 4, False),
    PaperProfile(4, (1, 1, 1, 1), (-2, -2, -2, -2), 14, False, 0, False),
)

KET_PROFILE = (
    PaperProfile(
        7,
        (6, 7, 5, 6, 6, 1, 1),
        (3, 3, 3, 3, 0, -1, -1),
        60,
        False,
        0,
        False,
    ),
    PaperProfile(5, (5, 5, 5, 5, 5), (3, 0, 3, 3, 8), 32, True, 5, True),
    PaperProfile(2, (1, 1), (-2, -2), 10, False, 0, False),
)

PROFILES = {"pet": PET_PROFILE, "fce": FCE_PROFILE, "ket": KET_PROFILE}
CHOICE_WIDTHS = {
    3: "ABC",
    4: "ABCD",
    5: "ABCDE",
    7: "ABCDEFG",
    8: "ABCDEFGH",
}


def _valid_hash_media(name: object, pattern: re.Pattern[str]) -> bool:
    return isinstance(name, str) and bool(pattern.fullmatch(name))


def _valid_non_empty_string(value: object) -> bool:
    return isinstance(value, str) and bool(value.strip())


def _valid_non_negative_int(value: object) -> bool:
    return isinstance(value, int) and not isinstance(value, bool) and value >= 0


def _validate_structured_questions(
    questions: object,
    expected_count: int,
    set_id: str,
    role: str,
    section_index: int,
) -> None:
    if not isinstance(questions, list) or len(questions) != expected_count:
        actual = len(questions) if isinstance(questions, list) else type(questions).__name__
        raise ValueError(
            f"{set_id} {role} P{section_index}: questions must contain "
            f"{expected_count} ordered items, got {actual}"
        )

    allowed_keys = {
        "stem", "options", "explanation", "evidence", "distractors",
        "audioTrack", "startMs", "endMs",
    }
    for question_index, question in enumerate(questions, start=1):
        loc = f"{set_id} {role} P{section_index} Q{question_index}"
        if not isinstance(question, Mapping):
            raise ValueError(f"{loc}: question must be an object")
        unknown = set(question) - allowed_keys
        if unknown:
            raise ValueError(f"{loc}: unexpected question fields {sorted(unknown)}")

        for text_field in ("stem", "explanation", "evidence", "distractors"):
            if text_field in question and not _valid_non_empty_string(question[text_field]):
                raise ValueError(f"{loc}: {text_field} must be a non-empty string")

        if "options" in question:
            options = question["options"]
            if (
                not isinstance(options, list)
                or not options
                or not all(_valid_non_empty_string(option) for option in options)
            ):
                raise ValueError(f"{loc}: options must be a non-empty string array")
            if len(options) != len(set(options)):
                raise ValueError(f"{loc}: options must not contain duplicates")
            if options != sorted(options):
                raise ValueError(f"{loc}: options must be in alphabetical order")

        for int_field in ("audioTrack", "startMs", "endMs"):
            if int_field in question and not _valid_non_negative_int(question[int_field]):
                raise ValueError(f"{loc}: {int_field} must be a non-negative integer")

        if (
            "startMs" in question
            and "endMs" in question
            and question["endMs"] < question["startMs"]
        ):
            raise ValueError(f"{loc}: endMs must not be earlier than startMs")


def validate_page_set(
    public_set: Mapping[str, object],
    level: str,
    *,
    require_script_pages: bool | None = None,
) -> None:
    """Validate a public set without touching OSS or the filesystem.

    ``require_script_pages`` defaults to the level profile.  PET currently
    publishes transcript page images; FCE's mobile schema permits an empty
    script array.
    """
    if level not in PROFILES:
        raise ValueError(f"unsupported level: {level}")
    profiles = PROFILES[level]
    if require_script_pages is None:
        require_script_pages = any(p.script_required for p in profiles)

    if set(public_set) != {"id", "name", "papers"}:
        raise ValueError(f"{public_set.get('id', '?')}: unexpected top-level keys")
    set_id = public_set["id"]
    if not isinstance(set_id, str) or not set_id:
        raise ValueError("set id must be a non-empty string")
    if not isinstance(public_set["name"], str) or not public_set["name"].strip():
        raise ValueError(f"{set_id}: name must be non-empty")

    papers = public_set["papers"]
    if not isinstance(papers, list) or len(papers) != len(profiles):
        raise ValueError(f"{set_id}: expected {len(profiles)} papers")

    role_names = {
        "fce": ("reading", "writing", "listening", "speaking"),
        "pet": ("reading", "writing", "listening", "speaking"),
        "ket": ("reading_writing", "listening", "speaking"),
    }[level]
    for paper_index, (paper, profile) in enumerate(zip(papers, profiles)):
        role = role_names[paper_index]
        if not isinstance(paper, Mapping):
            raise ValueError(f"{set_id} {role}: paper must be an object")
        if set(paper) != {"minutes", "audio", "script", "sections"}:
            raise ValueError(f"{set_id} {role}: unexpected paper keys {sorted(paper)}")
        if not isinstance(paper["minutes"], int) or not 1 <= paper["minutes"] <= 120:
            raise ValueError(f"{set_id} {role}: minutes must be an integer in [1,120]")
        if paper["minutes"] != profile.minutes and role != "listening":
            # Listening duration is derived from the actual audio assets.
            raise ValueError(
                f"{set_id} {role}: minutes {paper['minutes']} != {profile.minutes}"
            )

        sections = paper["sections"]
        if not isinstance(sections, list) or len(sections) != profile.sections:
            raise ValueError(f"{set_id} {role}: expected {profile.sections} sections")

        for section_index, (section, expected_keys, allowed_mode) in enumerate(
            zip(sections, profile.key_counts, profile.modes), start=1
        ):
            if not isinstance(section, Mapping):
                raise ValueError(f"{set_id} {role} P{section_index}: not an object")
            allowed_section_keys = {"pages", "mode", "keys", "passage", "questions"}
            unknown_section_keys = set(section) - allowed_section_keys
            if unknown_section_keys:
                raise ValueError(
                    f"{set_id} {role} P{section_index}: unexpected section keys "
                    f"{sorted(unknown_section_keys)}"
                )
            mode = section["mode"]
            allowed = allowed_mode if isinstance(allowed_mode, tuple) else (allowed_mode,)
            if mode not in allowed:
                raise ValueError(
                    f"{set_id} {role} P{section_index}: mode {mode!r} not in {allowed}"
                )
            keys = section["keys"]
            if not isinstance(keys, list) or len(keys) != expected_keys:
                actual = len(keys) if isinstance(keys, list) else type(keys).__name__
                raise ValueError(
                    f"{set_id} {role} P{section_index}: expected {expected_keys} keys, "
                    f"got {actual}"
                )
            pages = section["pages"]
            if not isinstance(pages, list) or not pages:
                raise ValueError(f"{set_id} {role} P{section_index}: pages must be non-empty")
            for page in pages:
                if not _valid_hash_media(page, IMAGE_NAME_RE):
                    raise ValueError(f"{set_id} {role} P{section_index}: bad image {page!r}")

            for question, key in enumerate(keys, start=1):
                if not isinstance(key, str) or not key.strip():
                    raise ValueError(
                        f"{set_id} {role} P{section_index} Q{question}: empty key"
                    )
                if isinstance(mode, int) and mode > 0:
                    width = CHOICE_WIDTHS.get(mode)
                    if width is None:
                        raise ValueError(
                            f"{set_id} {role} P{section_index}: unsupported choice mode {mode}"
                        )
                    if len(key) != 1 or key not in width:
                        raise ValueError(
                            f"{set_id} {role} P{section_index} Q{question}: "
                            f"invalid choice {key!r}; expected one of {width}"
                        )

            if "passage" in section and not _valid_non_empty_string(section["passage"]):
                raise ValueError(
                    f"{set_id} {role} P{section_index}: passage must be a non-empty string"
                )
            if "questions" in section:
                _validate_structured_questions(
                    section["questions"], expected_keys, set_id, role, section_index
                )

        audio = paper["audio"]
        if not isinstance(audio, list):
            raise ValueError(f"{set_id} {role}: audio must be a list")
        if profile.audio_required:
            expected_audio = profile.audio_count or 0
            if len(audio) != expected_audio or len(set(audio)) != expected_audio:
                raise ValueError(
                    f"{set_id} {role}: expected {expected_audio} unique audio files"
                )
            for name in audio:
                if not _valid_hash_media(name, AUDIO_NAME_RE):
                    raise ValueError(f"{set_id} {role}: bad audio name {name!r}")
        elif audio:
            raise ValueError(f"{set_id} {role}: only listening may declare audio")

        script = paper["script"]
        if not isinstance(script, list):
            raise ValueError(f"{set_id} {role}: script must be a list")
        if profile.script_required:
            if require_script_pages and not script:
                raise ValueError(f"{set_id} {role}: transcript pages are required")
            for name in script:
                if not _valid_hash_media(name, IMAGE_NAME_RE):
                    raise ValueError(f"{set_id} {role}: bad script image {name!r}")
        elif script:
            raise ValueError(f"{set_id} {role}: only listening may declare script")


def expected_prefix_for(level: str) -> tuple[str, ...]:
    if level == "fce":
        return ("fce", "fce2", "fce3", "fce4")
    if level == "pet":
        return tuple(f"pet{i}" if i > 1 else "pet" for i in range(1, 10))
    if level == "ket":
        return tuple(f"ket{i}" if i > 1 else "ket" for i in range(1, 7))
    raise ValueError(f"unsupported level: {level}")
