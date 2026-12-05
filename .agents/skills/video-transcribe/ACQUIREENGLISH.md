# AcquireEnglish hook notes

Sibling of `video-notes`. Upstream:
[Paldom/video-to-skill](https://github.com/Paldom/video-to-skill).

For word_clips, prefer calling **this** skill when you only need timed text:

```bash
# Skill script (from installed path):
python3 .agents/skills/video-transcribe/scripts/fetch_transcript.py \
  "https://www.youtube.com/watch?v=…" \
  --out /tmp/ae-vt-demo --lang en --no-asr
# Drop --no-asr only when platform captions are missing and Whisper is OK locally.
```

Then:

```bash
python tools/word_clips/video_notes_transcript_to_seeds.py \
  --workdir /tmp/ae-vt-demo \
  --video-url misc/word_clips/samples/demo/<id>.mp4 \
  --srt-out tools/word_clips/cache/demo.en.srt \
  -o tools/word_clips/cache/video_notes_seeds.jsonl
```

See `video-notes/ACQUIREENGLISH.md` for the full corpus policy.
