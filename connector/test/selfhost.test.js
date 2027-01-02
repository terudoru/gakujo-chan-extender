import assert from 'node:assert/strict';
import { createHash, randomBytes } from 'node:crypto';
import { once } from 'node:events';
import { mkdtempDisposable } from 'node:fs/promises';
import { request } from 'node:http';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { test } from 'node:test';
import { Client, StreamableHTTPClientTransport } from '@modelcontextprotocol/client';
import { createConnector, publicOrigin } from '../selfhost/server.js';
import { openStorage } from '../selfhost/storage.js';
import { exerciseGoogle, fakeGoogle, fixture, google } from './google-flow.js';

const origin = 'https://agenda.example.org';
const json = { 'content-type': 'application/json' };
const snapshot = {
  capturedAt: '2026-12-20T09:00:00+09:00', classes: null,
  assignments: [{ title: '演習', course: '科目', kind: 'レポート', due: '2026-12-24T12:00:00+09:00', status: '未提出' }],
};
const secret = () => randomBytes(32).toString('base64url');
const bearer = key => ({ authorization: 'Bearer ' + key });

// An isolated loopback proxy; neither OAuth redirects nor client requests
// leave this process's test server.
async function start(filename = ':memory:', adminToken, credentials) {
  const storage = openStorage(filename, origin);
  const { server, cleanup } = createConnector(origin, storage, adminToken, credentials);
  server.listen(0, '127.0.0.1');
  await once(server, 'listening');
  function open(path, { method = 'GET', headers = {} } = {}) {
    return request({
      hostname: '127.0.0.1', port: server.address().port, path, method, agent: false,
      headers: { host: 'agenda.example.org', 'x-forwarded-proto': 'https', 'x-real-ip': '192.0.2.10',
        ...Object.fromEntries(new Headers(headers)) },
    });
  }
  async function send(path, { method, headers, body } = {}) {
    const out = open(path, { method, headers });
    const reply = once(out, 'response');
    if (body instanceof URLSearchParams) {
      out.setHeader('Content-Type', 'application/x-www-form-urlencoded');
      body = body.toString();
    }
    if (body) out.write(body); // Exercise chunked uploads, including byte limits.
    out.end();
    const [res] = await reply;
    const bytes = [];
    for await (const part of res) bytes.push(part);
    return new Response(bytes.length ? Buffer.concat(bytes) : null, {
      status: res.statusCode, headers: res.headers,
    });
  }
  return {
    send, open, server, cleanup, storage,
    async [Symbol.asyncDispose]() {
      server.close();
      await once(server, 'close');
      storage.close();
    },
  };
}

test('Google app login and client consent share an identity on SQLite', async t => {
  const identity = fakeGoogle();
  t.mock.method(globalThis, 'fetch', (url, init) => identity.handler(new Request(url, init)));
  await using app = await start(':memory:', '', google);
  await exerciseGoogle(app.send, identity, app.storage.DB, app.storage.OAUTH_KV);
});

function googleFixture(t, app) {
  const identity = fakeGoogle();
  t.mock.method(globalThis, 'fetch', (url, init) => identity.handler(new Request(url, init)));
  return fixture(app.send, identity);
}

for (const cases of [
  [{ nonce: 'wrong' }, { aud: 'other' }, { azp: 'other' }, { iss: 'https://other.example' }],
  [{ exp: 1 }, { iat: 1 }, { email_verified: false }, { sub: '' }, null],
]) test('Google login rejects invalid assertions starting with ' + Object.keys(cases[0])[0], async t => {
  await using app = await start(':memory:', '', google);
  const { begin, device } = googleFixture(t, app);
  for (const claims of cases) {
    const key = secret();
    const pending = await begin(key, 'subject', claims ?? {}, claims === null);
    const callback = await pending.finish();
    assert.equal(callback.status, 400);
    assert.doesNotMatch(await callback.text(), /fake-code|fake-google|synthetic-client-secret|example.org|subject/);
    assert.equal((await pending.confirm()).status, 410);
    assert.equal((await (await device(key, '/google', 'GET')).json()).linked, false);
  }
});

test('Google login at a shared IP supports a class of devices but still limits each owner', async t => {
  await using app = await start(':memory:', '', google);
  const { link, device } = googleFixture(t, app);
  t.mock.timers.enable({ apis: ['Date'], now: Date.now() });
  for (let i = 0; i < 31; i++) await link(secret(), 'student-' + i);
  const key = secret();
  for (let i = 0; i < 30; i++) assert.equal((await device(key, '/google/start')).status, 200);
  assert.equal((await device(key, '/google/start')).status, 429);
  assert.equal((await device(secret(), '/google/start')).status, 200);
  t.mock.timers.tick(60_000);
  for (let i = 0; i < 120; i++) assert.equal((await device(secret(), '/google/start')).status, 200);
  assert.equal((await device(secret(), '/google/start')).status, 429);
  assert.equal((await device(key, '/google', 'GET')).status, 200);
});

test('Google links are immutable, pending attempts are disposable and DELETE always wins', async t => {
  await using app = await start(':memory:', '', google);
  const { link, begin, device, action, stop } = googleFixture(t, app);
  const key = secret();
  const label = await link(key, 'alice');
  assert.equal(await link(key, 'alice'), label);
  const changed = await begin(key, 'bob');
  assert.equal((await changed.finish()).status, 200);
  assert.equal((await changed.confirm()).status, 409);
  const cancelled = await begin(key, 'alice');
  assert.equal((await action(key, 'cancel', cancelled.attempt)).status, 204);
  assert.equal((await cancelled.finish()).status, 400);
  const pending = await begin(key, 'alice');
  await Promise.all([pending.finish(), stop(key)]);
  assert.equal((await pending.confirm()).status, 410);
  const race = await begin(key, 'bob');
  assert.equal((await race.finish()).status, 200);
  await Promise.all([race.confirm(), stop(key)]);
  assert.deepEqual(await (await device(key, '/google', 'GET')).json(), { required: true, linked: false });
  const db = app.storage.DB;
  assert.equal(await db.prepare('SELECT count(*) AS n FROM google_pending').first('n'), 0);
});

test('Google cleanup expires pending attempts and unused links', async t => {
  await using app = await start(':memory:', '', google);
  const { link, begin } = googleFixture(t, app);
  const key = secret();
  const db = app.storage.DB;
  await link(key, 'alice');
  await db.prepare('UPDATE google_links SET linked=0').run();
  await begin(key, 'alice');
  await db.prepare('UPDATE google_pending SET expires=0').run();
  await app.cleanup();
  for (const table of ['google_pending', 'google_links']) {
    assert.equal(await db.prepare('SELECT count(*) AS n FROM ' + table).first('n'), 0);
  }
});

test('Google consent and exchange recheck suspension, retirement, expiry and revocation', async t => {
  await using app = await start(':memory:', '', google);
  const { link, upload, device, client, read, stop } = googleFixture(t, app);
  const db = app.storage.DB;
  const key = secret();
  const label = await link(key, 'alice');
  assert.equal((await upload(key, '課題')).status, 204);
  await db.prepare("INSERT INTO members(id,name,quota) VALUES ('one','test',10000)").run();
  await db.prepare("INSERT INTO member_devices(owner,member_id) SELECT owner,'one' FROM shares").run();
  const suspend = value => db.prepare('UPDATE members SET suspended=?').bind(value).run();
  const { consent, exchange } = await client();
  async function permit() {
    const page = await consent('alice');
    return page.submit(page.options[label]);
  }
  const before = await consent('alice');
  await suspend(1);
  assert.equal((await before.submit(before.options[label])).status, 400);
  await suspend(0);
  const paused = await permit();
  await suspend(1);
  assert.equal((await exchange(paused)).status, 503);
  await suspend(0);
  const expired = await permit();
  await db.prepare('UPDATE shares SET expires=0').run();
  assert.equal((await exchange(expired)).status, 400);
  assert.equal((await upload(key, '課題')).status, 204);
  const tokens = await (await exchange(await permit())).json();
  const direct = await (await device(key, '/token')).json();
  const list = await (await device(key, '/connections', 'GET')).json();
  const oauth = list.connections.find(item => item.type === 'oauth');
  assert.equal((await device(key, '/connections/' + oauth.id, 'DELETE')).status, 204);
  assert.equal((await read(tokens.access_token)).status, 401);
  assert.equal((await read(direct.token)).status, 200);
  const stopped = await permit();
  await stop(key);
  assert.equal((await exchange(stopped)).status, 400);
  assert.equal((await read(direct.token)).status, 401);
});

test('Google credential removal never restores pairing on linked devices', async t => {
  await using temp = await mkdtempDisposable(join(tmpdir(), 'mbg-google-'));
  const filename = join(temp.path, 'legacy.sqlite');
  const key = secret();
  const call = (app, method, body) => app.send('/share', { method,
    headers: { ...json, ...bearer(key) }, body: JSON.stringify(body) });
  let pairing;
  {
    await using legacy = await start(filename);
    for (const credentials of [{ MBG_GOOGLE_CLIENT_ID: google.MBG_GOOGLE_CLIENT_ID },
      { MBG_GOOGLE_CLIENT_SECRET: google.MBG_GOOGLE_CLIENT_SECRET }, { ...google, MBG_GOOGLE_CLIENT_ID: 'invalid' }]) {
      assert.throws(() => createConnector(origin, legacy.storage, '', credentials));
    }
    assert.equal((await call(legacy, 'PUT', snapshot)).status, 204);
    pairing = (await (await call(legacy, 'POST')).json()).code;
  }
  {
    await using enabled = await start(filename, '', google);
    const { link } = googleFixture(t, enabled);
    await link(key, 'alice');
  }
  {
    await using disabled = await start(filename);
    const status = await disabled.send('/share/google', { headers: bearer(key) });
    assert.equal(status.status, 503);
    assert.notEqual((await call(disabled, 'POST')).status, 200);
    const redirect = 'https://client.example.org/callback';
    const registration = await disabled.send('/register', { method: 'POST', headers: json,
      body: JSON.stringify({ redirect_uris: [redirect], token_endpoint_auth_method: 'none' }) });
    const { client_id } = await registration.json();
    const page = await disabled.send('/authorize?' + new URLSearchParams({
      response_type: 'code', client_id, redirect_uri: redirect, code_challenge: secret(),
      code_challenge_method: 'S256', resource: origin + '/mcp', scope: 'agenda:read',
    }));
    const handle = /name="handle" value="([^"]+)"/.exec(await page.text())[1];
    const denied = await disabled.send('/authorize', { method: 'POST',
      headers: { origin, cookie: page.headers.get('set-cookie').split(';')[0] },
      body: new URLSearchParams({ handle, decision: 'allow', code: pairing }) });
    assert.equal(denied.status, 400);
    assert.equal((await call(disabled, 'DELETE')).status, 204);
  }
});

test('admin requires a configured secret and membership and mode persist after restart', async () => {
  await using temp = await mkdtempDisposable(join(tmpdir(), 'mbg-admin-'));
  const filename = join(temp.path, 'users.sqlite');
  const admin = randomBytes(32).toString('hex');
  const device = secret();
  const call = (app, path, method, data, key = admin) => app.send(path, {
    method, headers: { ...bearer(key), ...json }, body: JSON.stringify(data),
  });
  {
    await using old = await start(filename);
    assert.equal((await old.send('/admin')).status, 404);
    assert.equal((await call(old, '/admin/users', 'GET')).status, 404);
    assert.throws(() => createConnector(origin, old.storage, 'short'));
  }
  {
    await using app = await start(filename, admin);
    const page = await app.send('/admin');
    assert.equal(page.status, 200);
    assert.ok(!(await page.text()).includes(admin));
    const { revision } = await (await call(app, '/admin/users', 'GET')).json();
    assert.match(revision, /^[0-9a-f]{32}$/);
    const switchMode = mode => app.send('/admin/mode', {
      method: 'PUT', headers: { ...bearer(admin), ...json, 'if-match': '"' + revision + '"' },
      body: JSON.stringify({ mode }),
    });
    assert.equal((await switchMode('multi')).status, 204);
    assert.equal((await switchMode('personal')).status, 409);
    const result = await call(app, '/admin/users', 'POST', { name: 'テスト', quotaBytes: 4000 });
    assert.equal(result.status, 201);
    const { code } = await result.json();
    assert.equal((await call(app, '/share/join', 'POST', { code }, device)).status, 204);
    const beforeUpload = await call(app, '/share/connections', 'GET', undefined, device);
    assert.equal(beforeUpload.status, 200);
    assert.deepEqual(await beforeUpload.json(), { usedBytes: 0, quotaBytes: 4000, connections: [] });
    assert.equal((await call(app, '/share/connections', 'GET', undefined, secret())).status, 404);
    assert.equal((await call(app, '/share', 'PUT', snapshot, device)).status, 204);
  }
  await using restarted = await start(filename, admin);
  const list = await (await call(restarted, '/admin/users', 'GET')).json();
  assert.equal(list.mode, 'multi');
  assert.equal(list.users[0].devices, 1);
  assert.equal((await call(restarted, '/share', 'PUT', snapshot, secret())).status, 403);
  assert.equal((await call(restarted, '/share', 'PUT', snapshot, device)).status, 204);
});

test('an unanswered create is identifiable after restart without replaying a code', async () => {
  await using temp = await mkdtempDisposable(join(tmpdir(), 'mbg-receipts-'));
  const filename = join(temp.path, 'users.sqlite');
  const admin = randomBytes(32).toString('hex');
  const headers = { ...bearer(admin), ...json };
  const requestId = randomBytes(16).toString('hex');
  const body = JSON.stringify({ name: '再照会', quotaBytes: 5000, requestId });
  const users = async app => (await app.send('/admin/users', { headers })).json();
  let prior;
  {
    await using app = await start(filename, admin);
    const { revision } = await users(app);
    assert.equal((await app.send('/admin/mode', {
      method: 'PUT', headers: { ...headers, 'if-match': '"' + revision + '"' },
      body: JSON.stringify({ mode: 'multi' }),
    })).status, 204);
    const created = await app.send('/admin/users', { method: 'POST', headers, body });
    assert.equal(created.status, 201);
    prior = await created.json();
  }
  await using app = await start(filename, admin);
  const retry = await app.send('/admin/users', { method: 'POST', headers, body });
  assert.equal(retry.status, 409);
  assert.deepEqual(await retry.json(), { error: 'already_created' });
  const view = await users(app);
  assert.equal(view.users.length, 1);
  const [user] = view.users;
  assert.equal(user.requestId, requestId);
  assert.equal(user.inviteId, prior.inviteId);
  assert.equal(user.id, prior.id);
  assert.ok(!JSON.stringify(view).includes(prior.code));
  const reissued = await app.send('/admin/users/' + user.id + '/invite', {
    method: 'POST', headers: { ...headers, 'if-match': '"' + user.revision + '"' },
  });
  assert.equal(reissued.status, 201);
  const next = await reissued.json();
  assert.notEqual(next.inviteId, prior.inviteId);
  assert.equal((await users(app)).users[0].inviteId, next.inviteId);
});

test('self-host response headers also cover proxy rejections and unavailable workers', async t => {
  await using app = await start();
  const ok = await app.send('/openapi.json');
  assert.equal(ok.status, 200);
  const rejected = await app.send('/openapi.json', { headers: { host: 'other.test' } });
  assert.equal(rejected.status, 403);
  const { default: worker } = await import('../dist/selfhost.js');
  t.mock.method(worker, 'fetch', async () => { throw new Error('worker offline'); });
  const unavailable = await app.send('/openapi.json');
  assert.equal(unavailable.status, 503);
  for (const response of [ok, rejected, unavailable]) {
    assert.equal(response.headers.get('Cache-Control'), 'no-store');
    assert.equal(response.headers.get('X-Content-Type-Options'), 'nosniff');
    assert.equal(response.headers.get('X-Frame-Options'), 'DENY');
    if (!response.ok) {
      assert.equal(response.headers.get('Connection'), 'close');
      assert.equal(response.body, null);
    }
  }
});

test('public HTTPS origin, proxy boundaries, request caps and rate limits', async t => {
  for (const invalid of ['http://a.test', origin + '/', origin + ':8443', origin + '/mcp',
    origin + '?x', 'https://a:b@a.test', undefined]) assert.throws(() => publicOrigin(invalid));
  await using app = await start();
  for (const headers of [{ host: 'other.test' }, { 'x-forwarded-proto': 'http' }]) {
    assert.equal((await app.send('/openapi.json', { headers })).status, 403);
  }
  const info = await app.send('/.well-known/oauth-protected-resource/mcp');
  assert.equal((await info.json()).resource, origin + '/mcp');
  assert.equal((await app.send('/mcp/../share/status')).status, 400);
  const config = await (await app.send('/.well-known/oauth-authorization-server')).json();
  assert.equal(config.registration_endpoint, origin + '/register');
  assert.ok(config.code_challenge_methods_supported.includes('S256'));
  assert.ok(config.token_endpoint_auth_methods_supported.includes('none'));
  assert.ok(config.scopes_supported.includes('agenda:read'));
  assert.ok(config.scopes_supported.includes('offline_access'));
  assert.ok(!config.client_id_metadata_document_supported);
  assert.equal((await app.send('/share', { method: 'PUT', headers: { origin: 'https://elsewhere.test' } })).status, 403);
  assert.equal((await app.send('/share', { method: 'POST', body: 'x'.repeat(65537) })).status, 413);
  assert.equal((await app.send('/share/token', { method: 'PUT', body: 'x'.repeat(65537) })).status, 413);
  assert.equal((await app.send('/register', { method: 'POST', body: 'a'.repeat(65537) })).status, 413);
  // A test spanning a minute boundary must stay in a single rate window.
  t.mock.timers.enable({ apis: ['Date'], now: Date.now() });
  const owner = secret();
  for (let i = 0; i < 30; i++) {
    assert.equal((await app.send('/share/status', { headers: bearer(owner) })).status, 200);
  }
  assert.equal((await app.send('/share/status', { headers: bearer(owner) })).status, 429);
  assert.equal((await app.send('/share', { method: 'DELETE', headers: bearer(owner) })).status, 204);
  t.mock.timers.tick(60_000);
  assert.equal((await app.send('/share/status', { headers: bearer(owner) })).status, 200);
});

test('share PUT checks headers before 100 Continue and releases capacity on cancellation', async () => {
  await using app = await start();
  const owner = bearer(secret());
  const budget = 64 * 1024 * 1024;
  const begin = headers => app.open('/share', {
    method: 'PUT', headers: { expect: '100-continue', 'content-length': String(budget), ...headers },
  });
  for (const [headers, status] of [
    [json, 401],
    [{ ...json, ...bearer('invalid') }, 401],
    [{ ...json, ...owner, origin: '' }, 403],
    [{ ...json, ...owner, origin: 'https://elsewhere.test' }, 403],
    [owner, 415],
    [{ ...json, ...owner, 'content-length': String(budget + 1) }, 413],
  ]) {
    const out = begin(headers);
    out.once('continue', () => out.destroy(new Error('unexpected 100 Continue')));
    const [res] = await once(out, 'response');
    res.resume();
    assert.equal(res.statusCode, status);
    if (status === 401) assert.match(res.headers['www-authenticate'], /^Bearer /);
  }

  const pending = once(app.server, 'checkContinue');
  const upload = begin({ ...owner, ...json, origin });
  const put = () => app.send('/share', {
    method: 'PUT', headers: { ...owner, ...json }, body: JSON.stringify(snapshot),
  });
  try {
    const status = await Promise.race([
      once(upload, 'continue').then(() => 100),
      once(upload, 'response').then(([res]) => res.statusCode),
    ]);
    assert.equal(status, 100);
    const [, response] = await pending;
    const closed = once(response, 'close');
    upload.write(JSON.stringify(snapshot));
    assert.equal((await put()).status, 503);
    upload.destroy();
    await closed;
  } finally {
    upload.destroy();
  }
  assert.deepEqual(await (await app.send('/share/status', { headers: owner })).json(), { active: false });
  assert.equal((await put()).status, 204);
});

test('concurrent MCP and REST reads stay isolated after restart', async () => {
  await using temp = await mkdtempDisposable(join(tmpdir(), 'mbg-devices-'));
  const db = join(temp.path, 'devices.sqlite');
  const devices = ['甲', '乙'].map(title => ({
    owner: bearer(secret()),
    data: { ...snapshot, assignments: [{ ...snapshot.assignments[0], title }] },
  }));
  {
    await using app = await start(db);
    for (const device of devices) {
      const put = await app.send('/share', {
        method: 'PUT', headers: { ...device.owner, ...json }, body: JSON.stringify(device.data),
      });
      assert.equal(put.status, 204);
      const response = await app.send('/share/token', { method: 'POST', headers: device.owner });
      assert.equal(response.status, 200);
      device.headers = bearer((await response.json()).token);
    }
  }
  await using app = await start(db);
  await Promise.all(devices.map(async ({ headers, data }) => {
    const client = new Client({ name: 'local', version: '1' });
    await client.connect(new StreamableHTTPClientTransport(new URL(origin + '/mcp'), {
      requestInit: { headers }, fetch: (url, init) => app.send(new URL(url).pathname, init),
    }));
    try {
      const [result, response] = await Promise.all([
        client.callTool({ name: 'get_gakujo_agenda', arguments: {} }),
        app.send('/mcp/agenda', { headers }),
      ]);
      assert.deepEqual(result.structuredContent, data);
      assert.deepEqual(JSON.parse(result.content[0].text), data);
      assert.deepEqual(await response.json(), data);
    } finally {
      await client.close();
    }
  }));
});

test('persistent share over 256 KiB, OAuth pairing, refresh, real MCP client, REST, update and disconnect', async () => {
  await using temp = await mkdtempDisposable(join(tmpdir(), 'mbg-'));
  const db = join(temp.path, 'test.sqlite');
  const key = secret();
  const owner = bearer(key);
  const documents = label => Array.from({ length: 4 }, (_, i) => ({
    format: 'txt', content: '資料'.repeat(12000) + label + i,
  }));
  const notices = Array.from({ length: 80 }, (_, i) => ({
    title: '連絡' + i, contentStatus: 'available', content: '資料'.repeat(4800) + i,
  }));
  const initial = { ...snapshot, documents: documents('初回'), readMessages: notices, readComplete: true };
  const changed = { ...snapshot, assignments: [], documents: documents('更新') };
  const body = JSON.stringify(initial);
  const replacement = JSON.stringify(changed);
  assert.ok(Buffer.byteLength(body) > 2 * 1024 * 1024);
  assert.ok(Buffer.byteLength(replacement) > 256 * 1024);
  const redirect = 'https://client.example.org/callback';
  const verifier = secret();
  let clientId, refresh, token;
  {
    await using app = await start(db);
    const { send } = app;
    const put = await send('/share', { method: 'PUT', headers: { ...owner, ...json }, body });
    assert.equal(put.status, 204);
    assert.equal(put.headers.get('x-mbg-reconnect'), 'required');
    assert.ok((await (await send('/share/status', { headers: owner })).json()).active);
    ({ token } = await (await send('/share/token', { method: 'POST', headers: owner })).json());
    assert.ok(token?.startsWith('mbg_'));
    const { code } = await (await send('/share', { method: 'POST', headers: owner })).json();
    const registration = await send('/register', { method: 'POST', headers: json,
      body: JSON.stringify({ client_name: 'Local', redirect_uris: [redirect], token_endpoint_auth_method: 'none' }) });
    clientId = (await registration.json()).client_id;
    assert.ok(clientId);
    const page = await send('/authorize?' + new URLSearchParams({
      client_id: clientId, response_type: 'code', redirect_uri: redirect,
      code_challenge: createHash('sha256').update(verifier).digest('base64url'),
      code_challenge_method: 'S256', scope: 'agenda:read offline_access', resource: origin + '/mcp',
    }));
    assert.equal(page.status, 200);
    const handle = /name="handle" value="([^"]+)"/.exec(await page.text())[1];
    const consent = await send('/authorize', {
      method: 'POST', headers: { origin, cookie: page.headers.get('set-cookie').split(';')[0] },
      body: new URLSearchParams({ code, handle, decision: 'allow' }),
    });
    assert.equal(consent.status, 303);
    const response = await send('/token', { method: 'POST', body: new URLSearchParams({
      client_id: clientId, grant_type: 'authorization_code', redirect_uri: redirect, code_verifier: verifier,
      code: new URL(consent.headers.get('location')).searchParams.get('code'),
    }) });
    assert.equal(response.status, 200);
    refresh = (await response.json()).refresh_token;
    assert.ok(refresh);
  }
  await using app = await start(db);
  const { send } = app;
  const refreshed = await send('/token', { method: 'POST', body: new URLSearchParams({
    client_id: clientId, grant_type: 'refresh_token', refresh_token: refresh,
  }) });
  assert.equal(refreshed.status, 200);
  const access = (await refreshed.json()).access_token;
  const conflict = await send('/mcp/agenda?includeContent=false&includeContent=true', {
    headers: bearer(access),
  });
  assert.equal(conflict.status, 400);
  assert.deepEqual(await conflict.json(), { error: 'conflicting_parameter' });
  const client = new Client({ name: 'local', version: '1' });
  await client.connect(new StreamableHTTPClientTransport(new URL(origin + '/mcp'), {
    requestInit: { headers: bearer(access) },
    fetch: (url, init) => send(new URL(url).pathname, init),
  }));
  const [tool] = (await client.listTools()).tools;
  const result = await client.callTool({ name: tool.name, arguments: {} });
  assert.deepEqual(result.structuredContent, { ...snapshot, readComplete: true,
    readMessages: notices.map(({ title, contentStatus }) => ({ title, contentStatus })) });
  const withDocuments = () => client.callTool({
    name: tool.name, arguments: { includeAttachments: true, includeContent: true },
  });
  assert.deepEqual((await withDocuments()).structuredContent, initial);
  assert.ok(await app.storage.DB.prepare('SELECT 1 FROM share_parts').first());
  const update = await send('/share', {
    method: 'PUT', headers: { ...owner, ...json, 'content-length': String(Buffer.byteLength(replacement)) },
    body: replacement,
  });
  assert.equal(update.status, 204);
  assert.equal(update.headers.get('x-mbg-reconnect'), 'unchanged');
  assert.deepEqual((await withDocuments()).structuredContent, changed);
  assert.equal(await app.storage.DB.prepare('SELECT 1 FROM share_parts').first(), null);
  const read = value => send('/mcp/agenda?includeAttachments=true', { headers: bearer(value) });
  for (const value of [access, token]) assert.deepEqual(await (await read(value)).json(), changed);
  assert.equal((await send('/share', { method: 'DELETE', headers: owner })).status, 204);
  await assert.rejects(withDocuments, { status: 401 });
  await client.close();
  for (const value of [access, token]) assert.equal((await read(value)).status, 401);
  assert.deepEqual(await (await send('/share/status', { headers: owner })).json(), { active: false });
  await app.storage.DB.prepare('UPDATE grant_cleanup SET due=0').run();
  await app.cleanup();
  assert.equal(await app.storage.DB.prepare('SELECT 1 FROM grant_cleanup').first(), null);
});
