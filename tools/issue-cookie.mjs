// 用本机 DSH 的持久签名密钥铸造一个长期会话 Cookie（给手机 App 当"令牌"用）
// 用法: node issue-cookie.mjs <host:port> [输出文件] [有效天数]
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import crypto from 'node:crypto';

const authority = process.argv[2];
const outFile = process.argv[3] || path.join(os.homedir(), '.dsh', 'secrets', 'dsh-cookie.txt');
const days = Number(process.argv[4] || 20);
if (!authority) {
  console.error('用法: node issue-cookie.mjs <host:port> [输出文件] [有效天数]');
  process.exit(1);
}

const home = process.env.USERPROFILE || os.homedir();
const credPath = path.join(home, '.dsh', '.credentials.yaml');

const b64url = (buf) => Buffer.from(buf).toString('base64')
  .replaceAll('+', '-').replaceAll('/', '_').replace(/=+$/, '');

const text = fs.readFileSync(credPath, 'utf8');
const idx = text.indexOf('client-connection/browser-session');
if (idx < 0) throw new Error('凭证里没有 browser-session 记录');
const secretB64 = text.slice(idx).match(/secret:\s*([A-Za-z0-9_-]+)/)[1];
const secret = Buffer.from(secretB64.replaceAll('-', '+').replaceAll('_', '/'), 'base64');

const iat = Date.now();
const exp = iat + days * 24 * 3600 * 1000;
const body = b64url(Buffer.from(JSON.stringify({ version: 1, authority, issuedAt: iat, expiresAt: exp })));
const sig = b64url(crypto.createHmac('sha256', secret).update(body).digest());
const name = 'dsh-auth-' + b64url(crypto.createHash('sha256').update(authority).digest());
const cookie = `${name}=v1.${body}.${sig}`;

fs.mkdirSync(path.dirname(outFile), { recursive: true });
fs.writeFileSync(outFile, cookie + '\n', 'utf8');
console.log(`已写入 ${outFile}（${days} 天有效，authority=${authority}）`);

// 顺便验一下能不能读到会话列表
const base = `http://${authority}`;
const res = await fetch(`${base}/api/session/list`, {
  method: 'POST',
  headers: { 'content-type': 'application/json', cookie },
  body: JSON.stringify({
    type: 'client-request',
    rpcId: crypto.randomUUID(),
    method: 'session/list',
    payload: { args: { _request: {} } },
  }),
});
const json = await res.json();
const ok = json?.result?.ok;
console.log(`自检: HTTP ${res.status}, result.ok=${ok}${ok ? `, 会话数=${json.result.value.items?.length ?? 0}` : ''}`);
