// CDP 截图脚本：node shot.mjs <url> '<plan-json>' [--port 9333]
// plan 步骤：{wait:ms} / {eval:"expr"} / {shot:"/abs/path.png"}
import { spawn } from 'node:child_process';
import fs from 'node:fs';

const url = process.argv[2];
const plan = JSON.parse(process.argv[3] || '[]');
const PORT = 9333;
const CHROME = '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome';

const proc = spawn(CHROME, [
  '--headless=new', `--remote-debugging-port=${PORT}`,
  '--user-data-dir=/tmp/cdp-prince', '--no-first-run', '--disable-gpu',
  '--hide-scrollbars', '--force-device-scale-factor=2', '--window-size=430,932',
  '--allow-file-access-from-files', 'about:blank'
], { stdio: 'ignore', detached: false });

const sleep = ms => new Promise(r => setTimeout(r, ms));

async function json(path, method = 'GET') {
  for (let i = 0; i < 40; i++) {
    try {
      const r = await fetch(`http://127.0.0.1:${PORT}${path}`, { method });
      if (r.ok) return await r.json();
    } catch (_) {}
    await sleep(250);
  }
  throw new Error('CDP not ready');
}

const t = await json('/json/new?about:blank', 'PUT');
const ws = new WebSocket(t.webSocketDebuggerUrl);
let id = 0; const pend = new Map();
ws.onmessage = e => { const m = JSON.parse(e.data); if (m.id && pend.has(m.id)) { pend.get(m.id)(m); pend.delete(m.id); } };
await new Promise(r => ws.onopen = r);
const send = (method, params = {}) => new Promise(res => { const i = ++id; pend.set(i, res); ws.send(JSON.stringify({ id: i, method, params })); });

await send('Page.enable');
await send('Runtime.enable');
await send('Emulation.setDeviceMetricsOverride', { width: 430, height: 932, deviceScaleFactor: 2, mobile: true });
await send('Page.navigate', { url });
await sleep(1200);

let shots = 0;
for (const step of plan) {
  if (step.wait) await sleep(step.wait);
  if (step.eval) {
    const r = await send('Runtime.evaluate', { expression: step.eval, returnByValue: true, awaitPromise: true });
    console.log('EVAL', JSON.stringify(r.result?.result?.value ?? r.result?.exceptionDetails?.text ?? null));
  }
  if (step.shot) {
    const r = await send('Page.captureScreenshot', { format: 'png', captureBeyondViewport: false });
    fs.writeFileSync(step.shot, Buffer.from(r.result.data, 'base64'));
    shots++;
  }
}
console.log('shots', shots);
ws.close(); proc.kill();
process.exit(0);
