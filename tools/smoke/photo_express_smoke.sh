#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
export PATH="${FLUTTER_BIN:-/Users/way/development/flutter/bin}:$PATH"
TMP="$(mktemp -d)"
cleanup() { rm -rf "$TMP"; }
trap cleanup EXIT
mkdir -p "$TMP/lib" "$TMP/bin"
cp "$ROOT/apps/mobile/lib/features/digital_human/domain/guided_lesson.dart" "$TMP/lib/guided_lesson.dart"
cat > "$TMP/pubspec.yaml" <<'PUB'
name: guided_lesson_smoke
environment:
  sdk: '>=3.3.0 <4.0.0'
PUB
cp "$ROOT/apps/mobile/tool/photo_express_smoke.dart" "$TMP/bin/smoke.dart"
perl -i -pe "s#import .*guided_lesson.dart.;#import 'package:guided_lesson_smoke/guided_lesson.dart';#" "$TMP/bin/smoke.dart"
(
  cd "$TMP"
  dart pub get >/dev/null
  dart run bin/smoke.dart
)
LAYER="$ROOT/apps/mobile/lib/features/digital_human/presentation/guided_lesson_layer.dart"
python3 - <<PY
from pathlib import Path
text = Path(r"""$LAYER""").read_text()
checks = [
  ("_promoteExpressToShadow(" in text, "has promote helper"),
  ("_shadowUntilPassed(" in text, "has shadow-until-pass helper"),
  ("score >= passScore" in text, "pass gate uses passScore"),
  ("kind: 'shadow'" in text or 'kind: "shadow"' in text, "promotes to shadow kind"),
  ("读准再继续" in text or "until it sounds right" in text, "invite to shadow until pass"),
]
for ok, label in checks:
  assert ok, label
  print(f"PASS source: {label}")
print("LAYER SOURCE CONTRACTS PASSED")
PY
API_PY="$ROOT/services/api/.venv/bin/python"
if [[ -x "$API_PY" ]]; then
  cd "$ROOT/services/api"
  "$API_PY" -m pytest -q tests/test_basic_lesson.py::test_adapt_quiz_express_and_photo_fallback
fi
echo "PHOTO EXPRESS SMOKE OK"
