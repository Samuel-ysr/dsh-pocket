// 试探 session/page 的参数形状
import fs from 'node:fs';
import path from 'node:path';
import crypto from 'node:crypto';

const baseUrl = 'http://127.0.0.1:53629';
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

const sessionId = process.argv[2];
const payloads = [
  ['request', { sessionId }],
  ['flat', { sessionId }],
  ['underscore', { _request: { sessionId } }],
  ['request+maxMessages', { sessionId, maxMessages: 50 }],
];

for (const [label, payload] of payloads) {
  const args = label === 'flat' ? payload : label === 'underscore' ? payload : { [label === 'request+maxMessages' ? 'request' : label]: payload };
  const res = await fetch(`${baseUrl}/api/session/page`, {
    method: 'POST',
    headers: { 'content-type': 'application/json', cookie },
    body: JSON.stringify({ type:'client-request', rpcId: crypto.randomUUID(), method:'session/page', payload:{ args } }),
  });
  const raw = await res.text();
  console.log(`[${label}] ${res.status}: ${raw.slice(0, 700)}\n`);
}
