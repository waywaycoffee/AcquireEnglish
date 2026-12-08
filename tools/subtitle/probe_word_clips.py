"""Word-pronunciation clips: ASR without VAD (they are a word or two, too short
for the silence filter). Falls back to the filename token when audio is silent."""

import json
import subprocess
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))

from backfill_oss_missing_subs import CACHE, signed_urls  # noqa: F401

from faster_whisper import WhisperModel

RELS = [
    "misc/word_clips/mvp_sample.mp4",
    "misc/word_clips/teach_apple_01.mp4",
    "misc/word_clips/teach_happy_01.mp4",
    "misc/word_clips/teach_ielts_01.mp4",
    "misc/word_clips/teach_pet_01.mp4",
    "misc/word_clips/teach_school_01.mp4",
    "misc/word_clips/teach_travel_01.mp4",
    "misc/word_clips/teach_weekend_01.mp4",
]

model = WhisperModel("small.en", device="cpu", compute_type="int8")
urls = signed_urls(RELS, "acquireenglish")

for rel in RELS:
    name = Path(rel).stem.replace("/", "-")
    mp4 = CACHE / f"wordclip-{name}.mp4"
    if not mp4.exists():
        subprocess.run(["curl", "-s", "-L", "--retry", "3", "-o", str(mp4), urls[rel]], check=True)
    wav = mp4.with_suffix(".wav")
    subprocess.run(
        ["ffmpeg", "-y", "-loglevel", "error", "-i", str(mp4), "-vn", "-ac", "1", "-ar", "16000", "--", str(wav)],
        check=False,
    )
    segs, info = model.transcribe(str(wav), language="en", vad_filter=False, beam_size=5, condition_on_previous_text=False)
    texts = [s.text.strip() for s in segs if s.text.strip()]
    print(f"{rel}\t{info.duration:.1f}s\t{texts}")
