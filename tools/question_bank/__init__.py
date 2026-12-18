"""Independent KET / PET / FCE question-bank sampling, parsing and acceptance.

Nothing in this package imports ``tools.cambridge.papers``. The exam shape comes
from ``spec.py``, which is a hand transcription of
``apps/mobile/lib/features/cambridge/domain/cambridge_catalog.dart`` and is
guarded by ``catalog_audit.py`` plus a unit test.

Pipeline:

1. ``spec``        expected paper / part / item counts, read from the catalog.
2. ``catalog_audit`` verifies the transcription still matches the Dart catalog.
3. ``validate``    checks a candidate or published index against ``spec``.
4. ``items``       per-part proofreading records (source page, region, answer
                   variants, audio range, subjective requirement).
5. ``audit``       writes the acceptance report that gates batch import.
"""
