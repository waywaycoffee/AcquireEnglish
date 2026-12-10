"""Count embedded audio clips per page for one OSS RAZ PDF. Run on ECS."""
import sys
from pathlib import Path

sys.path.insert(0, "/opt/acquireenglish/services/api")
from dotenv import load_dotenv

load_dotenv(Path("/opt/acquireenglish/services/api/.env"))
from app.services import oss_storage

relative = sys.argv[1]
dest = Path("/tmp/raz-clip-probe.pdf")
dest.write_bytes(oss_storage.get_bytes(relative))
print("bytes", dest.stat().st_size)

import pymupdf

doc = pymupdf.open(dest)
print("pages", doc.page_count)
# Reuse the repo extractor if present, else a local import path.
sys.path.insert(0, "/opt/acquireenglish/tools/reading")
try:
    from raz_audio import embedded_audio
except Exception as exc:
    print("import-fail", type(exc).__name__)
    raise
for index, page in enumerate(doc):
    clips = embedded_audio(doc, page)
    text = " ".join(page.get_text().split())[:80]
    print(f"page {index+1} clips {len(clips)} text {text}")
