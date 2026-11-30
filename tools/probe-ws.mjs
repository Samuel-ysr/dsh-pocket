// 连 /api/remote.mux，打印 session/follow 的帧结构，并演示发消息→收流
import fs from 'node:fs';
import path from 'node:path';
import crypto from 'node:crypto';

const baseUrl = 'http://127.0.0.1:53629';
const sessionId = process.argv[2];
const prompt = process.argv[3];

const home = process.env.USERPROFILE || process.env.HOME;
const b64url = (b) => Buffer.from(b).toString('base64').replaceAll('+','-').replaceAll('/','_').replace(/=+$/,'');
const text = fs.readFileSync(path.join(home, '.dsh', '.credentials.yaml'), 'utf8');
const secretB64 = text.slice(text.indexOf('client-connection/browser-session')).match(/secret:\s*([A-Za-z0-9_-]+)/)[1];
const secret = Buffer.from(secretB64.replaceAll('-','+').replaceAll('_','/'), 'base64');
const authority = new URL(baseUrl).host;
const iat = Date.now(), exp = iat + 3600_000;
const body = b64url(Buffer.from(JSON.stringify({ version:1, authority, issuedAt:iat, expiresAt:exp })));
const sig = b64url(crypto.createHmac('sha256', secret).update(body).digest());
const cookie = `dsh-auth-${b64url(crypto.createHash('sha256').update(authority).digest())}=v1.${body}.${sig}`;

async function rpc(endpoint, payload, wrapper) {
  const res = await fetch(`${baseUrl}/api/${endpoint}`, {
    method: 'POST',
    headers: { 'content-type': 'application/json', cookie },
    body: JSON.stringify({
      type: 'client-request', rpcId: crypto.randomUUID(), method: endpoint,
      payload: { args: wrapper ? { [wrapper]: payload } : payload },
    }),
  });
  const json = await res.json();
  if (!json.result?.ok) throw new Error(`${endpoint}: ${JSON.stringify(json.result?.error)}`);
  return json.result.value;
}

const ws = new WebSocket(`${baseUrl.replace('http', 'ws')}/api/remote.mux`, { headers: { cookie } });
const streamId = crypto.randomUUID();
let opened = false;
let promptSent = false;

ws.addEventListener('open', () => {
  ws.send(JSON.stringify({
    type: 'open', streamId, endpoint: 'session/follow',
    payload: { args: { request: { address: { kind: 'session', sessionId }, maxMessages: 20 } } },
  }));
  opened = true;
});

ws.addEventListener('message', async (ev) => {
  const msg = JSON.parse(ev.data);
  if (msg.streamId !== streamId) return;
  if (msg.type === 'item' && msg.value?.type === 'snapshot') {
    const recs = msg.value.records ?? [];
    console.log(`SNAPSHOT records=${recs.length} keys=${Object.keys(msg.value).join(',')}`);
    console.log('  sample record keys:', Object.keys(recs[0] ?? {}).join(','), JSON.stringify(recs[0]).slice(0, 300));
    const evs = recs.map((r) => r.event ?? r).filter((e) => e?.type);
    console.log('  event types:', [...new Set(evs.map((e) => e.type))].join(' '));
    const sample = evs.find((e) => e.type === 'assistant/message');
    if (sample) console.log('  assistant/message sample:', JSON.stringify(sample).slice(0, 400));
    const userMsg = evs.find((e) => e.type === 'user/message');
    if (userMsg) console.log('  user/message sample:', JSON.stringify(userMsg).slice(0, 400));

    if (prompt && !promptSent) {
      promptSent = true;
      const accepted = await rpc('session/prompt', {
        sessionId, mode: 'queue', content: [{ type: 'text', text: prompt }],
        requestId: crypto.randomUUID(),
      }, 'request');
      console.log('PROMPT accepted:', JSON.stringify(accepted));
    }
  }
  if (msg.type === 'item' && msg.value?.type === 'event') {
    const e = msg.value.event;
    const brief = JSON.stringify(e).slice(0, 220);
    console.log(`EVENT ${e.type}: ${brief}`);
  }
});

setTimeout(() => { console.log('done'); process.exit(0); }, 45_000);
