// 临时页面：只给 Tailscale 网内的设备看，把令牌显示出来方便手机上复制
// 用法: node token-page.mjs <监听地址> <端口> <cookie文件> <服务器地址> [有效分钟]
import fs from 'node:fs';
import http from 'node:http';

const listenHost = process.argv[2] || '127.0.0.1';
const port = Number(process.argv[3] || 53631);
const cookieFile = process.argv[4];
const serverAddress = process.argv[5] || '';
const minutes = Number(process.argv[6] || 15);

const token = fs.readFileSync(cookieFile, 'utf8').trim();

const html = `<!doctype html>
<html lang="zh-CN"><head>
<meta charset="utf-8" />
<meta name="viewport" content="width=device-width, initial-scale=1" />
<title>口袋 DSH 配置</title>
<style>
  :root { color-scheme: dark; }
  body { margin:0; padding:28px 20px; background:#0e1116; color:#f2f4f8;
         font-family:-apple-system,"PingFang SC",system-ui,sans-serif; }
  h1 { font-size:20px; margin:0 0 18px; }
  .card { background:#171b22; border:1px solid rgba(255,255,255,.07); border-radius:16px;
          padding:16px; margin-bottom:14px; }
  .label { font-size:12px; color:rgba(255,255,255,.45); margin-bottom:8px; }
  .value { font-family:ui-monospace,Menlo,monospace; font-size:13px; word-break:break-all; line-height:1.6; }
  button { width:100%; margin-top:12px; padding:13px; border:0; border-radius:12px;
           background:linear-gradient(180deg,#4f8fff,#3b6ed6); color:#fff; font-size:15px; font-weight:600; }
  button:active { opacity:.8; }
  .tip { font-size:12px; color:rgba(255,255,255,.35); line-height:1.7; }
</style></head>
<body>
  <h1>口袋 DSH 配置</h1>

  <div class="card">
    <div class="label">服务器地址</div>
    <div class="value" id="server">${serverAddress}</div>
    <button onclick="copy('server')">复制地址</button>
  </div>

  <div class="card">
    <div class="label">令牌</div>
    <div class="value" id="token">${token}</div>
    <button onclick="copy('token')">复制令牌</button>
  </div>

  <p class="tip">复制之后回「口袋 DSH」→ 设置 → 电脑上的 DSH，粘进去保存。<br/>
  这个页面是临时的，${minutes} 分钟后自动关掉。</p>

<script>
function copy(id) {
  const text = document.getElementById(id).textContent;
  const done = () => { document.querySelectorAll('button').forEach(b => b.blur()); alert('已复制'); };
  if (navigator.clipboard && window.isSecureContext) {
    navigator.clipboard.writeText(text).then(done).catch(() => fallback(text, done));
  } else { fallback(text, done); }
}
function fallback(text, done) {
  const ta = document.createElement('textarea');
  ta.value = text; ta.style.position = 'fixed'; ta.style.opacity = '0';
  document.body.appendChild(ta); ta.select();
  try { document.execCommand('copy'); done(); } catch (e) { alert('复制失败，手动长按选中'); }
  document.body.removeChild(ta);
}
</script>
</body></html>`;

const server = http.createServer((req, res) => {
  res.writeHead(200, { 'content-type': 'text/html; charset=utf-8', 'cache-control': 'no-store' });
  res.end(html);
});

server.listen(port, listenHost, () => {
  console.log(`令牌页已启动: http://${listenHost}:${port}（${minutes} 分钟后关闭）`);
  setTimeout(() => {
    console.log('到时，关闭');
    server.close(() => process.exit(0));
  }, minutes * 60 * 1000);
});
