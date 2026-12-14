/**
 * sidecar 冒烟测试：起服务 → 打两句 → 断言 span 与建议。
 *   npm test
 * 不依赖 pytest/后端，单独就能验证 Harper 这一层是不是通的。
 */
import { spawn } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import path from 'node:path';

const here = path.dirname(fileURLToPath(import.meta.url));
const port = 8899;
const proc = spawn(process.execPath, ['server.mjs'], {
  cwd: here,
  env: { ...process.env, PORT: String(port) },
  stdio: ['ignore', 'pipe', 'inherit'],
});

const wait = (ms) => new Promise((r) => setTimeout(r, ms));
async function health() {
  for (let i = 0; i < 60; i += 1) {
    try {
      const r = await fetch(`http://127.0.0.1:${port}/health`);
      if (r.ok) return await r.json();
    } catch {
      /* not ready yet */
    }
    await wait(500);
  }
  throw new Error('sidecar 没起来');
}

const post = (text) =>
  fetch(`http://127.0.0.1:${port}/check`, {
    method: 'POST',
    headers: { 'content-type': 'application/json' },
    body: JSON.stringify({ text }),
  }).then(async (r) => {
    const data = await r.json();
    if (!r.ok || !Array.isArray(data.lints)) {
      throw new Error(`Harper /check ${r.status}: ${data.error || 'missing lints'}`);
    }
    return data;
  });

let failed = 0;
function check(name, cond, detail) {
  if (cond) console.log(`PASS ${name}`);
  else {
    failed += 1;
    console.log(`FAIL ${name}: ${JSON.stringify(detail)}`);
  }
}

try {
  await health();
  const a = await post('He go to school every day.');
  const lint = a.lints.find((l) => l.kind === 'Agreement');
  check('He go → 报 Agreement', Boolean(lint), a);
  check('span 指向 go', lint && lint.text === 'go', lint);
  check('建议 goes', lint && lint.suggestions.includes('goes'), lint);

  const b = await post("My brother don't watch TV on weekdays.");
  check(
    "Harper 对名词主语的盲区（预期 0 条，本地规则会补）",
    b.lints.filter((l) => l.kind === 'Agreement').length === 0,
    b,
  );

  const c = await post('She have a book.');
  check('She have → 建议 has', c.lints.some((l) => l.suggestions.includes('has')), c);
} catch (e) {
  failed += 1;
  console.log('FAIL', e.message);
} finally {
  proc.kill('SIGTERM');
}

process.exit(failed ? 1 : 0);
