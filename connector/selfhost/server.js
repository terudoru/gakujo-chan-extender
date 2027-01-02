import { createServer } from 'node:http';
import { isIP } from 'node:net';
import { Readable } from 'node:stream';
import { pipeline } from 'node:stream/promises';
import worker from '../dist/selfhost.js';
import { maxBytes as shareBytes } from '../src/shares.js';
import { googleEnabled } from '../src/google-config.js';

// One process, one public HTTPS origin. The proxy must overwrite Host,
// X-Forwarded-Proto and X-Real-IP. Never derive an OAuth endpoint from them.
export function publicOrigin(value) {
  const url = new URL(value);
  if (url.protocol !== 'https:' || url.origin !== value || url.port ||
      !url.hostname.includes('.') || url.hostname.endsWith('.')) {
    throw new Error('Invalid MBG_CONNECTOR_ORIGIN');
  }
  return url.origin;
}

export function limiter(max) {
  const counts = new Map();
  let minute;
  return {
    async limit({ key }) {
      const now = Math.floor(Date.now() / 60_000);
      if (minute !== now) {
        counts.clear();
        minute = now;
      }
      const count = counts.get(key) ?? 0;
      if (count >= max || (!count && counts.size >= 10_000)) return { success: false };
      counts.set(key, count + 1);
      return { success: true };
    },
  };
}

const forwarded = [
  'accept', 'authorization', 'content-type', 'cookie', 'if-match', 'origin',
  'mcp-protocol-version', 'mcp-session-id', 'last-event-id',
];

const responseHeaders = {
  'Cache-Control': 'no-store',
  'X-Content-Type-Options': 'nosniff',
  'X-Frame-Options': 'DENY',
};
const failureHeaders = { ...responseHeaders, Connection: 'close' };

// Reserve known sizes before 100 Continue and charge chunked uploads as
// their buffers are allocated.
const pageBytes = 64 * 1024;

async function handle(req, res, env, host, uploads) {
  const fail = status => {
    res.writeHead(status, failureHeaders);
    res.end();
  };
  const { method, headers, url } = req;
  if (headers.host !== host || headers['x-forwarded-proto'] !== 'https') return fail(403);
  if (!url.startsWith('/') || url.startsWith('//') || /[\\#]/.test(url)) return fail(400);
  const target = new URL(env.ORIGIN + url);
  // The proxy and the application must agree about protected /share routes.
  if (target.origin !== env.ORIGIN || target.pathname !== url.split('?')[0]) return fail(400);
  if (!['GET', 'PUT', 'POST', 'DELETE'].includes(method)) return fail(405);
  const incoming = new Headers();
  for (const key of forwarded) {
    if (req.headersDistinct[key]?.length > 1) return fail(400);
    if (headers[key] !== undefined) incoming.set(key, headers[key]);
  }
  const ip = headers['x-real-ip'] ?? req.socket.remoteAddress;
  if (!isIP(ip)) return fail(400);
  incoming.set('CF-Connecting-IP', ip);
  const upload = method === 'PUT' && target.pathname === '/share';
  const limit = method === 'GET' ? 0 : upload ? shareBytes : 65536;
  const length = headers['content-length'] === undefined ? null : Number(headers['content-length']);
  if (length > limit) return fail(413);
  const controller = new AbortController();
  res.once('close', () => controller.abort());
  const dispatch = body => {
    const request = new Request(target, {
      method, headers: incoming, body, duplex: 'half', signal: controller.signal,
    });
    // OAuth attaches helpers to env and credentials to ctx for this request.
    return worker.fetch(request, { ...env }, {});
  };
  // Skip the upload for invalid headers. Let the Worker apply its rate limits
  // and return the same error and authentication challenge as for a small PUT.
  if (upload && (
    (incoming.has('Origin') && incoming.get('Origin') !== env.ORIGIN) ||
    !/^Bearer +[a-zA-Z0-9_-]{43}$/i.test(incoming.get('Authorization')) ||
    incoming.get('Content-Type')?.split(';')[0] !== 'application/json'
  )) {
    res.setHeader('Connection', 'close');
    return respond(res, await dispatch());
  }
  let reserved = 0;
  function reserve(bytes) {
    if (bytes > uploads.available) return false;
    uploads.available -= bytes;
    reserved += bytes;
    return true;
  }
  let response;
  try {
    if (upload && length && !reserve(length)) return fail(503);
    if (headers.expect) res.writeContinue();
    const chunks = [];
    let size = 0;
    for await (const chunk of req.iterator({ destroyOnReturn: false })) {
      if (size + chunk.length > (length ?? limit)) return fail(413);
      if (!upload) {
        chunks.push(chunk);
        size += chunk.length;
        continue;
      }
      // Coalesce small writes so even a fragmented upload holds at most
      // shareBytes / pageBytes buffers. Only allocate pages as data arrives.
      let offset = 0;
      while (offset < chunk.length) {
        if (size % pageBytes === 0) {
          const capacity = Math.min(pageBytes, (length ?? limit) - size);
          if (length === null && !reserve(capacity)) return fail(503);
          chunks.push(Buffer.alloc(capacity));
        }
        const copied = chunk.copy(chunks.at(-1), size % pageBytes, offset);
        offset += copied;
        size += copied;
      }
    }
    if (controller.signal.aborted) return;
    if (!req.complete || (length !== null && size !== length)) return fail(400);
    let body;
    if (size) {
      incoming.set('Content-Length', String(size));
      if (upload && size % pageBytes) chunks[chunks.length - 1] = chunks.at(-1).subarray(0, size % pageBytes);
      // Avoid concatenating and copying a large upload into Request.
      body = upload ? Readable.toWeb(Readable.from(chunks)) : Buffer.concat(chunks, size);
    }
    response = await dispatch(body);
  } finally {
    uploads.available += reserved;
  }
  return respond(res, response);
}

async function respond(res, response) {
  res.statusCode = response.status;
  for (const [name, value] of response.headers) {
    if (name !== 'set-cookie') res.setHeader(name, value);
  }
  const cookies = response.headers.getSetCookie();
  if (cookies.length) res.setHeader('Set-Cookie', cookies);
  for (const [name, value] of Object.entries(responseHeaders)) res.setHeader(name, value);
  if (response.body) await pipeline(Readable.fromWeb(response.body), res);
  else res.end();
}

export function createConnector(origin, storage, adminToken = '', google = {}) {
  if (adminToken && !/^[0-9a-f]{64}$/.test(adminToken)) throw new Error('Invalid MBG_ADMIN_TOKEN');
  const env = {
    ORIGIN: publicOrigin(origin), SELF_HOSTED: true,
    MBG_ADMIN_TOKEN: adminToken,
    MBG_GOOGLE_CLIENT_ID: google.MBG_GOOGLE_CLIENT_ID,
    MBG_GOOGLE_CLIENT_SECRET: google.MBG_GOOGLE_CLIENT_SECRET,
    DB: storage.DB, OAUTH_KV: storage.OAUTH_KV,
    LIMIT: limiter(30), IP_LIMIT: limiter(300), BURST_LIMIT: limiter(120),
  };
  googleEnabled(env);
  const host = new URL(origin).host;
  const uploads = { available: shareBytes };
  const serve = (req, res) => {
    handle(req, res, env, host, uploads).catch(() => {
      // Never log request URLs, credentials, SQL parameters or user data.
      if (res.headersSent) return res.destroy();
      res.writeHead(503, failureHeaders);
      res.end();
    });
  };
  const server = createServer({ requestTimeout: 30_000, headersTimeout: 15_000 }, serve);
  server.on('checkContinue', serve);
  return {
    server,
    async cleanup() {
      storage.purgeExpired();
      await worker.scheduled({}, { ...env });
    },
  };
}
