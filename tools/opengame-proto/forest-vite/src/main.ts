import './style.css';
import { ForestApp } from './app';

const host = document.querySelector<HTMLElement>('#app');
if (!host) throw new Error('#app missing');

const app = new ForestApp(host);
void app.start().catch((err) => {
  console.error(err);
  host.innerHTML = `<pre style="color:#fff;padding:16px">启动失败：${String(err)}</pre>`;
});
