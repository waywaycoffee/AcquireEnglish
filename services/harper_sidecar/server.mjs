/**
 * Harper sidecar：把 harper.js（Apache-2.0，WASM 本地跑）包成 HTTP。
 *
 *   npm install
 *   PORT=8787 npm start
 *   curl -s localhost:8787/check -H 'content-type: application/json' \
 *     -d '{"text":"He go to school every day."}'
 *
 * 后端 grammar_level/harper.py 直接调这个服务；没起服务时判题自动退回本地规则。
 * 只做"句子 → 问题区间 + 建议"，不判对错、不落库、不联网。
 */
import http from 'node:http';
import { LocalLinter } from 'harper.js';
// Avoid decoding local WASM paths incorrectly in non-ASCII workspaces.
import { binaryInlined as binary } from 'harper.js/binaryInlined';

const PORT = Number(process.env.PORT || 8787);
const MAX_CHARS = Number(process.env.MAX_CHARS || 5000);
const DIALECT = process.env.HARPER_DIALECT || 'American';

let linterPromise = null;

function getLinter() {
  if (!linterPromise) {
    const linter = new LocalLinter({ binary });
    linterPromise = linter.setup().then(() => linter);
  }
  return linterPromise;
}

async function lintText(text, language = 'plaintext') {
  const linter = await getLinter();
  const lints = await linter.lint(text, { language });
  return lints.map((lint) => {
    const span = lint.span();
    let suggestions = [];
    try {
      suggestions = lint.suggestions().map((s) => s.get_replacement_text());
    } catch {
      suggestions = [];
    }
    return {
      start: span.start,
      end: span.end,
      kind: lint.lint_kind_pretty(),
      message: lint.message(),
      suggestions,
      source: 'harper',
      // 便于前端画下划线时直接取原文
      text: text.slice(span.start, span.end),
    };
  });
}

function send(res, status, payload) {
  const body = JSON.stringify(payload);
  res.writeHead(status, {
    'content-type': 'application/json; charset=utf-8',
    'content-length': Buffer.byteLength(body),
    'cache-control': 'no-store',
  });
  res.end(body);
}

const server = http.createServer(async (req, res) => {
  if (req.method === 'GET' && req.url === '/health') {
    return send(res, 200, { ok: true, engine: 'harper.js', dialect: DIALECT });
  }
  if (req.method !== 'POST' || req.url !== '/check') {
    return send(res, 404, { error: 'not found' });
  }

  let raw = '';
  req.on('data', (chunk) => {
    raw += chunk;
    if (raw.length > MAX_CHARS * 8) req.destroy();
  });
  req.on('end', async () => {
    try {
      const { text, language } = JSON.parse(raw || '{}');
      if (typeof text !== 'string') return send(res, 400, { error: 'text required' });
      if (text.length > MAX_CHARS) {
        return send(res, 413, { error: `text too long (max ${MAX_CHARS})` });
      }
      const lints = await lintText(text, language === 'markdown' ? 'markdown' : 'plaintext');
      return send(res, 200, { lints, engine: 'harper.js' });
    } catch (err) {
      return send(res, 500, { error: String(err && err.message ? err.message : err) });
    }
  });
});

server.listen(PORT, '127.0.0.1', () => {
  console.log(`harper sidecar listening on 127.0.0.1:${PORT}`);
});
