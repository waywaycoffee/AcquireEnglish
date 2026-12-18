"""OCR backends used for scanned Cambridge question-bank pages.

Two upstream projects were evaluated for the handoff:

* PaperCutter-VL (MIT, commit 8838a5fd432de9e37b0ce7bdc7b47b3bdad88326):
  page-by-page PaddleOCR-VL prediction, Markdown aggregation and a
  template-driven LLM extraction step.  Only the OCR half is wrapped here;
  the LLM extraction stage needs an external endpoint and is intentionally not
  invoked by this repository (the deterministic Cambridge parser lives in
  ``cambridge_parse.py``).
* PaddleOCR / PaddleOCR-VL (Apache-2.0, paddleocr 3.8.0, paddlepaddle 3.3.0):
  layout detection (PP-DocLayoutV2) plus PaddleOCR-VL recognition.  The
  weights match PaperCutter-VL's model pair, so passing
  ``pipeline_version="v1"`` reproduces PaperCutter-VL's OCR stage exactly.

Heavy models are only meant to run on the offline development machine; the
engine imports ``paddleocr`` lazily so unit tests and text-layer parsing never
need the 2.2 GB of weights.
"""

from __future__ import annotations

import json
import os
from pathlib import Path

THIRD_PARTY = {
    "papercutter_vl": {
        "repo": "https://github.com/DovikN-913/PaperCutter-VL",
        "license": "MIT",
        "commit": "8838a5fd432de9e37b0ce7bdc7b47b3bdad88326",
        "models": ["PaddlePaddle/PP-DocLayoutV2", "PaddlePaddle/PaddleOCR-VL"],
    },
    "paddleocr": {
        "license": "Apache-2.0",
        "version": "3.8.0",
        "paddlepaddle": "3.3.0",
        "pipeline_version": "v1",
        "models": ["PP-DocLayoutV2", "PaddleOCR-VL"],
    },
}


class OcrError(RuntimeError):
    pass


def _default_model_root() -> Path:
    env = os.environ.get("AE_OCR_MODEL_ROOT")
    if env:
        return Path(env)
    return Path(__file__).resolve().parents[2] / ".tmp" / "models" / "models"


class PaddleOCRVLEngine:
    """Thin cached wrapper around ``paddleocr.PaddleOCRVL`` (pipeline v1)."""

    def __init__(self, model_root: Path | str | None = None, *,
                 cache_dir: Path | str | None = None, dpi: int = 144):
        self.model_root = Path(model_root) if model_root else _default_model_root()
        self.cache_dir = Path(cache_dir) if cache_dir else None
        self.dpi = dpi
        self._pipe = None

    # -- model dirs -----------------------------------------------------
    @property
    def layout_dir(self) -> Path:
        return (self.model_root / "PaddlePaddle--PP-DocLayoutV2"
                / "snapshots" / "master")

    @property
    def vl_dir(self) -> Path:
        return (self.model_root / "PaddlePaddle--PaddleOCR-VL"
                / "snapshots" / "master")

    def available(self) -> bool:
        return self.layout_dir.is_dir() and self.vl_dir.is_dir()

    def _load(self):
        if self._pipe is not None:
            return self._pipe
        if not self.available():
            raise OcrError(f"PaddleOCR-VL weights not found under {self.model_root}")
        os.environ.setdefault("PADDLE_PDX_DISABLE_MODEL_SOURCE_CHECK", "True")
        try:
            from paddleocr import PaddleOCRVL
        except Exception as exc:  # pragma: no cover - depends on local install
            raise OcrError(f"paddleocr import failed: {exc}") from exc
        self._pipe = PaddleOCRVL(
            pipeline_version="v1",
            layout_detection_model_dir=str(self.layout_dir),
            vl_rec_model_dir=str(self.vl_dir),
            doc_orientation_classify_model_dir=str(self.layout_dir),
            doc_unwarping_model_dir=str(self.layout_dir),
        )
        return self._pipe

    # -- prediction -----------------------------------------------------
    def recognize_image(self, image_path: Path | str) -> dict:
        """Run layout + recognition on one image, returning JSON-safe dict."""
        cache = None
        if self.cache_dir is not None:
            self.cache_dir.mkdir(parents=True, exist_ok=True)
            cache = self.cache_dir / (Path(image_path).stem + ".ocr.json")
            if cache.exists():
                return json.loads(cache.read_text(encoding="utf-8"))
        pipe = self._load()
        outputs = pipe.predict(input=str(image_path))
        if not outputs:
            raise OcrError(f"no OCR result for {image_path}")
        result = outputs[0]
        payload = result.json
        if isinstance(payload, dict) and "res" in payload:
            payload = payload["res"]
        if not isinstance(payload, dict):
            raise OcrError("unexpected PaddleOCR-VL result shape")
        if cache is not None:
            cache.write_text(json.dumps(payload, ensure_ascii=False, default=str),
                             encoding="utf-8")
        return payload

    def recognize_pdf_page(self, pdf_path: Path | str, page_no: int, *,
                           cache_dir: Path | str | None = None,
                           page_image: Path | str | None = None) -> dict:
        """Render one PDF page at ``self.dpi`` and OCR it.

        Returns a digitised-page dict with ``width``/``height`` (OCR pixel
        space) and ``blocks`` with pixel bboxes; use
        ``result_to_page_layout`` together with the PDF page size in points to
        scale into PDF coordinates.
        """
        import pymupdf

        image_path = Path(page_image) if page_image else None
        if image_path is None:
            cache_dir = Path(cache_dir) if cache_dir else self.cache_dir
            if cache_dir is None:
                raise OcrError("cache_dir or page_image is required")
            cache_dir.mkdir(parents=True, exist_ok=True)
            image_path = cache_dir / f"{Path(pdf_path).stem}-p{page_no}.png"
            if not image_path.exists():
                with pymupdf.open(pdf_path) as doc:
                    page = doc[page_no - 1]
                    scale = self.dpi / 72.0
                    pix = page.get_pixmap(matrix=pymupdf.Matrix(scale, scale),
                                          alpha=False)
                    pix.save(image_path)
        if self.cache_dir is None:
            self.cache_dir = Path(pdf_path).resolve().parent
        return self.recognize_image(image_path)


def result_to_page_layout(result: dict, *, page_no: int,
                          page_width_pt: float,
                          page_height_pt: float) -> dict:
    """Convert a PaddleOCR-VL result into PDF-point blocks for parsing."""
    width = float(result.get("width") or 0)
    height = float(result.get("height") or 0)
    if width <= 0 or height <= 0:
        raise OcrError("OCR result is missing width/height")
    sx = page_width_pt / width
    sy = page_height_pt / height
    blocks = []
    for raw in result.get("parsing_res_list") or []:
        bbox = raw.get("block_bbox")
        if not bbox or len(bbox) != 4:
            continue
        content = str(raw.get("block_content") or "").strip()
        x0, y0, x1, y1 = (float(v) for v in bbox)
        blocks.append({
            "page": page_no,
            "bbox": [round(x0 * sx, 2), round(y0 * sy, 2),
                     round(x1 * sx, 2), round(y1 * sy, 2)],
            "text": content,
            "label": str(raw.get("block_label") or ""),
        })
    blocks.sort(key=lambda b: (b["bbox"][1], b["bbox"][0]))
    return {
        "page": page_no,
        "width": page_width_pt,
        "height": page_height_pt,
        "text": "\n".join(b["text"] for b in blocks if b["text"]),
        "blocks": blocks,
        "source": "paddleocr-vl",
    }