// 用本機的 Chrome（無畫面、獨立暫存設定檔）跑網頁版效能量測，收集遊戲印出的 BENCH 行。
// 用法：node tools/web_bench.mjs [網址參數，如 q=0] [--size=1600x900] [--cpu=4] [--dpr=2] [--swiftshader]
//   --shot=路徑前綴：每量完一個地點存一張截圖
//   先 docker compose -f docker/compose.yml up -d web
import { spawn } from 'node:child_process';
import { mkdtempSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';

const opts = Object.fromEntries(process.argv.slice(2).filter(a => a.startsWith('--')).map(a => { const [k, v] = a.slice(2).split('='); return [k, v ?? '1']; }));
const query = process.argv.slice(2).filter(a => !a.startsWith('--')).join('&');
const [w, h] = (opts.size || '1600x900').split('x').map(Number);
const url = `${opts.url || 'http://localhost:8080/'}?bench=1${query ? '&' + query : ''}`;
const chrome = '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome';
const profile = mkdtempSync(join(tmpdir(), 'tds-bench-'));
const port = 9300 + Math.floor(Math.random() * 500);
const flags = [`--remote-debugging-port=${port}`, `--user-data-dir=${profile}`, '--headless=new',
  '--no-first-run', '--no-default-browser-check', '--disable-background-timer-throttling',
  '--disable-renderer-backgrounding', '--disable-backgrounding-occluded-windows', `--window-size=${w},${h}`,
  '--disable-gpu-vsync', '--disable-frame-rate-limit'];
if (opts.swiftshader) flags.push('--use-angle=swiftshader', '--enable-unsafe-swiftshader');
const proc = spawn(chrome, [...flags, 'about:blank'], { stdio: 'ignore' });
const cleanup = () => { try { proc.kill(); } catch {} setTimeout(() => rmSync(profile, { recursive: true, force: true }), 500); };
process.on('exit', cleanup);

async function target() {
  for (let i = 0; i < 50; i++) {
    try {
      const list = await (await fetch(`http://127.0.0.1:${port}/json/list`)).json();
      const page = list.find(t => t.type === 'page');
      if (page) return page.webSocketDebuggerUrl;
    } catch {}
    await new Promise(r => setTimeout(r, 200));
  }
  throw new Error('Chrome 沒有啟動');
}

const ws = new WebSocket(await target());
let id = 0;
const pending = new Map();
const send = (method, params = {}) => new Promise(res => { const i = ++id; pending.set(i, res); ws.send(JSON.stringify({ id: i, method, params })); });
const t0 = Date.now();
const results = [];
const timeout = setTimeout(() => { console.log('逾時'); finish(1); }, (Number(opts.timeout) || 300) * 1000);
function finish(code) { clearTimeout(timeout); ws.close(); cleanup(); process.exit(code); }

ws.onmessage = async ev => {
  const m = JSON.parse(ev.data);
  if (m.id && pending.has(m.id)) { pending.get(m.id)(m.result); pending.delete(m.id); return; }
  if (m.method === 'Runtime.consoleAPICalled') {
    const text = m.params.args.map(a => a.value ?? a.description ?? '').join(' ');
    if (text.startsWith('BENCH')) {
      console.log(`[${((Date.now() - t0) / 1000).toFixed(1)}s] ${text}`);
      if (text.startsWith('BENCH ')) {
        const r = JSON.parse(text.slice(6));
        results.push(r);
        if (opts.shot) {
          const img = await send('Page.captureScreenshot', { format: 'jpeg', quality: 85 });
          const file = `${opts.shot}-${results.length}.jpg`;
          writeFileSync(file, Buffer.from(img.data, 'base64'));
        }
      }
      if (text.startsWith('BENCH_DONE')) {
        const mem = await send('Runtime.evaluate', { expression: 'JSON.stringify({js_heap_mb: performance.memory && performance.memory.usedJSHeapSize/1048576|0})', returnByValue: true });
        console.log('瀏覽器記憶體', mem.result.value, '總時間', ((Date.now() - t0) / 1000).toFixed(1) + 's');
        finish(0);
      }
    } else if (opts.verbose || m.params.type === 'error') console.log('  console:', text.slice(0, 300));
  } else if (m.method === 'Runtime.exceptionThrown') console.log('  例外:', JSON.stringify(m.params.exceptionDetails).slice(0, 300));
  else if (m.method === 'Inspector.targetCrashed') { console.log('分頁當掉（可能記憶體不足）'); finish(1); }
};
await new Promise(r => ws.onopen = r);
await send('Runtime.enable');
await send('Inspector.enable');
await send('Emulation.setDeviceMetricsOverride', { width: w, height: h, deviceScaleFactor: Number(opts.dpr || 1), mobile: false });
if (opts.cpu) await send('Emulation.setCPUThrottlingRate', { rate: Number(opts.cpu) });
const info = await send('Runtime.evaluate', { expression: '(() => { const g = document.createElement("canvas").getContext("webgl2"); const d = g.getExtension("WEBGL_debug_renderer_info"); return g.getParameter(d.UNMASKED_RENDERER_WEBGL); })()', returnByValue: true });
console.log('GPU:', info.result.value, ' 網址:', url);
await send('Page.navigate', { url });
