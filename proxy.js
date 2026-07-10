'use strict';
// Sits in front of the OD daemon (which stays loopback-only, 127.0.0.1) and is
// the only thing Railway's public domain actually points at. The daemon's own
// OD_API_TOKEN bearer-auth is explicitly documented upstream as something the
// web UI cannot satisfy from the browser (deploy docs: "the web UI does not
// put that secret in browser requests") -- their own recommended fix is a
// trusted reverse proxy that injects the header server-side. This is that
// proxy, gated with plain HTTP Basic Auth so a browser gets a normal login
// prompt instead of needing to know the daemon's token at all.
const http = require('http');

const TARGET_PORT = process.env.OD_INTERNAL_PORT || '7457';
const LISTEN_PORT = process.env.PORT || '7456';
const USER = process.env.OD_PROXY_USER || '';
const PASS = process.env.OD_PROXY_PASS || '';
// Left open so Railway's own healthcheck (and any external uptime monitor)
// doesn't need credentials -- matches the daemon's own open-probe list.
const OPEN_PATHS = new Set(['/api/health', '/api/version', '/api/daemon/status']);

function unauthorized(res) {
  res.writeHead(401, {
    'WWW-Authenticate': 'Basic realm="Open Design"',
    'Content-Type': 'text/plain',
  });
  res.end('Authentication required');
}

function checkAuth(req) {
  if (!USER || !PASS) return true;
  const header = req.headers['authorization'];
  if (!header || !header.startsWith('Basic ')) return false;
  let decoded;
  try {
    decoded = Buffer.from(header.slice(6), 'base64').toString('utf8');
  } catch {
    return false;
  }
  const idx = decoded.indexOf(':');
  if (idx === -1) return false;
  return decoded.slice(0, idx) === USER && decoded.slice(idx + 1) === PASS;
}

const server = http.createServer((req, res) => {
  const urlPath = (req.url || '/').split('?')[0];
  if (!OPEN_PATHS.has(urlPath) && !checkAuth(req)) {
    return unauthorized(res);
  }
  // Strip whatever Authorization the browser sent (Basic creds) -- the daemon
  // itself needs no token at all since it only ever sees loopback traffic
  // from this proxy.
  const headers = { ...req.headers };
  delete headers['authorization'];
  const proxyReq = http.request(
    { host: '127.0.0.1', port: TARGET_PORT, path: req.url, method: req.method, headers },
    (proxyRes) => {
      res.writeHead(proxyRes.statusCode || 502, proxyRes.headers);
      proxyRes.pipe(res);
    },
  );
  proxyReq.on('error', (err) => {
    if (!res.headersSent) res.writeHead(502, { 'Content-Type': 'text/plain' });
    res.end(`Bad gateway: ${err.message}`);
  });
  req.pipe(proxyReq);
});

// The web app may use websocket upgrades for live features -- proxy those
// too so nothing silently breaks behind the auth gate.
server.on('upgrade', (req, clientSocket, head) => {
  if (!checkAuth(req)) {
    clientSocket.write('HTTP/1.1 401 Unauthorized\r\nWWW-Authenticate: Basic realm="Open Design"\r\n\r\n');
    clientSocket.destroy();
    return;
  }
  const headers = { ...req.headers };
  delete headers['authorization'];
  const proxyReq = http.request({
    host: '127.0.0.1',
    port: TARGET_PORT,
    path: req.url,
    method: req.method,
    headers,
  });
  proxyReq.on('upgrade', (proxyRes, proxySocket, proxyHead) => {
    const headerLines = Object.entries(proxyRes.headers).map(([k, v]) => `${k}: ${v}`);
    clientSocket.write(`HTTP/1.1 101 Switching Protocols\r\n${headerLines.join('\r\n')}\r\n\r\n`);
    if (proxyHead && proxyHead.length) proxySocket.unshift(proxyHead);
    if (head && head.length) clientSocket.unshift(head);
    proxySocket.pipe(clientSocket);
    clientSocket.pipe(proxySocket);
  });
  proxyReq.on('error', () => clientSocket.destroy());
  proxyReq.end();
});

// :: (dual-stack) not 0.0.0.0 -- Railway's healthcheck prober connects over
// IPv6 and can't reach an IPv4-only bind (same fix as the daemon needed
// before it moved back to loopback-only).
server.listen(Number(LISTEN_PORT), '::', () => {
  console.log(
    `[proxy] listening on :${LISTEN_PORT} (dual-stack) -> 127.0.0.1:${TARGET_PORT}, basic-auth ${USER ? 'enabled' : 'DISABLED'}`,
  );
});
