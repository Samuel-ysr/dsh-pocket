// 通过代理验证：HTTP + WebSocket 能不能正常拿到会话事件流
// 用法: node test-remote.mjs <baseUrl> <cookieFile> [sessionId]
import fs from 'node:fs';
import crypto from 'node:crypto';

const base = (process.argv[2] || 'http://100.107.0.120:53630').replace(/\/$/, '');
const cookieFile = process.argv[3];
const cookie = fs.readFileSync(cookieFile, 'utf8').trim();

async function rpc(endpoint, args) {
  const res = await fetch(`${base}/api/${endpoint}`, {
    method: 'POST',
    headers: { 'content-type': 'application/json', cookie },
    body: JSON.stringify({
      type: 'client-request', rpcId: crypto.randomUUID(), method: endpoint,
      payload: { args },
    }),
  });
  const json = await res.json();
  if (!json.result?.ok) throw new Error(`${endpoint}: ${JSON.stringify(json.result?.error)}`);
  return json.result.value;
}

const list = await rpc('session/list', { _request: {} });
console.log(`HTTP ok，会话数 ${list.items?.length ?? 0}`);

const sessionId = process.argv[4] || list.items?.[0]?.sessionId;
console.log(`订阅会话 ${sessionId}`);

const ws = new WebSocket(`${base.replace('http', 'ws')}/api/remote.mux`, { headers: { cookie } });
const streamId = crypto.randomUUID();
let got = 0;

ws.addEventListener('open', () => {
  ws.send(JSON.stringify({
    type: 'open', streamId, endpoint: 'session/follow',
    payload: { args: { request: { address: { kind: 'session', sessionId }, maxMessages: 5 } } },
  }));
});

ws.addEventListener('message', (event) => {
  const msg = JSON.parse(event.data);
  if (msg.streamId !== streamId) return;
  if (msg.type === 'item') {
    const kind = msg.value?.type;
    console.log(`WS 帧: ${kind}${kind === 'snapshot' ? ` (records ${msg.value.records?.length ?? 0})` : ''}`);
    got += 1;
    if (got >= 2) { ws.close(); process.exit(0); }
  }
  if (msg.type === 'error') {
    console.log('WS 错误:', JSON.stringify(msg.error));
    process.exit(1);
  }
});

ws.addEventListener('error', (e) => {
  console.log('WS 连接失败', e?.message ?? '');
  process.exit(1);
});

setTimeout(() => {
  console.log(got > 0 ? 'WS ok' : 'WS 超时没收到帧');
  process.exit(got > 0 ? 0 : 1);
}, 15000);
