// 探测 DSH 私有 HTTP 协议：鉴权 / 列会话 / 建会话 / 发消息 / 读历史
// 用法: node probe.mjs [baseUrl] [--prompt]
import fs from 'node:fs';
import path from 'node:path';
import crypto from 'node:crypto';

const baseUrl = process.argv[2]?.startsWith('http') ? process.argv[2] : 'http://127.0.0.1:53629';
const doPrompt = process.argv.includes('--prompt');
const home = process.env.USERPROFILE || process.env.HOME;
const credPath = path.join(home, '.dsh', '.credentials.yaml');

const b64url = (buf) => Buffer.from(buf).toString('base64')
  .replaceAll('+', '-').replaceAll('/', '_').replace(/=+$/, '');

function readSecret() {
  const text = fs.readFileSync(credPath, 'utf8');
  const idx = text.indexOf('client-connection/browser-session');
  if (idx < 0) throw new Error('no browser-session record');
  const m = text.slice(idx).match(/secret:\s*([A-Za-z0-9_-]+)/);
  if (!m) throw new Error('no secret field');
  return Buffer.from(m[1].replaceAll('-', '+').replaceAll('_', '/'), 'base64');
}

function mintCookie(base, secret, lifetimeMs = 3600_000) {
  const authority = new URL(base).host;
  const iat = Date.now();
  const exp = iat + lifetimeMs;
  const body = b64url(Buffer.from(JSON.stringify({ version: 1, authority, issuedAt: iat, expiresAt: exp }), 'utf8'));
  const sig = b64url(crypto.createHmac('sha256', secret).update(body).digest());
  const name = 'dsh-auth-' + b64url(crypto.createHash('sha256').update(authority).digest());
  return `${name}=v1.${body}.${sig}`;
}

const cookie = mintCookie(baseUrl, readSecret());

async function rpc(endpoint, payload, wrapper) {
  const rpcId = crypto.randomUUID();
  const body = {
    type: 'client-request',
    rpcId,
    method: endpoint,
    payload: { args: wrapper ? { [wrapper]: payload } : payload },
  };
  const res = await fetch(`${baseUrl}/api/${endpoint}`, {
    method: 'POST',
    headers: { 'content-type': 'application/json', cookie },
    body: JSON.stringify(body),
  });
  const json = await res.json();
  if (!json.result?.ok) {
    throw new Error(`${endpoint} failed: ${JSON.stringify(json.result?.error ?? json)}`);
  }
  return json.result.value;
}

const list = await rpc('session/list', {}, '_request');
console.log('✓ session/list ok, items:', list.items?.length ?? 0);
if (list.items?.[0]) console.log('  first:', JSON.stringify(list.items[0]).slice(0, 300));

const created = await rpc('session/create', { cwd: 'D:\\dsh\\workspace' }, 'request');
console.log('✓ session/create ok, sessionId:', created.sessionId);

if (doPrompt) {
  const requestId = crypto.randomUUID();
  const accepted = await rpc('session/prompt', {
    sessionId: created.sessionId,
    mode: 'queue',
    content: [{ type: 'text', text: '回复两个字：收到' }],
    requestId,
  }, 'request');
  console.log('✓ session/prompt ok:', JSON.stringify(accepted));

  // 轮询历史，看助手回复是否落盘
  for (let i = 0; i < 30; i++) {
    await new Promise((r) => setTimeout(r, 2000));
    const h = await rpc('session/history', { sessionId: created.sessionId }, 'request');
    const texts = h.events
      .map((e) => e.event)
      .filter((e) => e?.type === 'assistant/message' || e?.type === 'user/message')
      .map((e) => `${e.type}: ${JSON.stringify(e).slice(0, 120)}`);
    console.log(`  [${i}] events=${h.events.length}`);
    if (texts.length) console.log(texts.join('\n'));
    const done = h.events.some((e) => e.event?.type === 'turn/end');
    if (done) { console.log('✓ turn ended'); break; }
  }
}
