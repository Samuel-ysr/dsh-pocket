// 把对外监听（比如 Tailscale IP）转发到本机 DSH，并把 Host 改写成 127.0.0.1
// 为什么需要：DSH 只接受 loopback 的 Host 头，直接转发会被 403 forbidden
// 用法: node host-proxy.mjs <监听地址> <监听端口> [目标端口]
import http from 'node:http';
import net from 'node:net';

const listenHost = process.argv[2] || '127.0.0.1';
const listenPort = Number(process.argv[3] || 53630);
const targetHost = '127.0.0.1';
const targetPort = Number(process.argv[4] || 53629);
const targetAuthority = `${targetHost}:${targetPort}`;

const server = http.createServer((req, res) => {
  const chunks = [];
  req.on('data', (chunk) => chunks.push(chunk));
  req.on('error', () => res.destroy());
  req.on('end', () => {
    const body = Buffer.concat(chunks);
    const headers = { ...req.headers, host: targetAuthority };
    delete headers['content-length'];
    delete headers['transfer-encoding'];
    delete headers['origin'];
    delete headers['referer'];
    headers['content-length'] = String(body.length);

    const upstream = http.request(
      { host: targetHost, port: targetPort, method: req.method, path: req.url, headers },
      (up) => {
        res.writeHead(up.statusCode || 502, up.headers);
        up.pipe(res);
      }
    );
    upstream.on('error', (error) => {
      if (!res.headersSent) res.writeHead(502, { 'content-type': 'text/plain; charset=utf-8' });
      res.end('proxy error: ' + error.message);
    });
    upstream.end(body);
  });
});

// WebSocket（/api/remote.mux）走 upgrade，需要裸 socket 双向管道
server.on('upgrade', (req, socket, head) => {
  const upstream = net.connect(targetPort, targetHost, () => {
    const headers = Object.entries({
      ...req.headers,
      host: targetAuthority,
      origin: `http://${targetAuthority}`
    })
      .map(([key, value]) => `${key}: ${value}`)
      .join('\r\n');
    upstream.write(`${req.method} ${req.url} HTTP/1.1\r\n${headers}\r\n\r\n`);
    if (head?.length) upstream.write(head);
    socket.pipe(upstream);
    upstream.pipe(socket);
  });
  upstream.on('error', () => socket.destroy());
  socket.on('error', () => upstream.destroy());
});

server.listen(listenPort, listenHost, () => {
  console.log(`代理已启动: http://${listenHost}:${listenPort} -> http://${targetAuthority}`);
});
