import assert from 'node:assert/strict';
import { createHash, randomBytes } from 'node:crypto';
import { exportJWK, generateKeyPair, SignJWT } from 'jose';
import { Client, StreamableHTTPClientTransport } from '@modelcontextprotocol/client';

export const origin = 'https://agenda.example.org';
export const google = {
  MBG_GOOGLE_CLIENT_ID: 'synthetic.apps.googleusercontent.com',
  MBG_GOOGLE_CLIENT_SECRET: 'synthetic-client-secret',
};
const pair = await generateKeyPair('RS256');
const wrong = await generateKeyPair('RS256');
const jwk = { ...await exportJWK(pair.publicKey), kid: 'test', alg: 'RS256' };
const secret = () => randomBytes(32).toString('base64url');
const challenge = text => createHash('sha256').update(text).digest('base64url');
const bearer = key => ({ authorization: 'Bearer ' + key });
const json = { 'content-type': 'application/json' };
const snapshot = title => ({
  capturedAt: '2026-12-20T09:00:00+09:00', classes: null,
  assignments: [{ title, course: '科目', kind: 'レポート', due: '2026-12-24T12:00:00+09:00', status: '未提出' }],
});

export function fakeGoogle(ResponseClass = Response) {
  const codes = new Map();
  function authorize(response, sub, overrides = {}, badSignature = false) {
    assert.equal(response.status, 303);
    const url = new URL(response.headers.get('location'));
    assert.equal(url.origin + url.pathname, 'https://accounts.google.com/o/oauth2/v2/auth');
    const p = url.searchParams;
    assert.equal(p.get('redirect_uri'), origin + '/google/callback');
    assert.equal(p.get('client_id'), google.MBG_GOOGLE_CLIENT_ID);
    assert.equal(p.get('scope'), 'openid email');
    assert.equal(p.get('prompt'), 'select_account');
    assert.equal(p.get('code_challenge_method'), 'S256');
    assert.ok(!p.has('include_granted_scopes') && !p.has('access_type'));
    assert.ok(p.get('nonce') && p.get('state'));
    const code = 'fake-code-' + secret();
    codes.set(code, { p, sub, overrides, badSignature });
    return '/google/callback?' + new URLSearchParams({ state: p.get('state'), code });
  }
  async function handler(request) {
    if (request.url === 'https://www.googleapis.com/oauth2/v3/certs') {
      return ResponseClass.json({ keys: [jwk] });
    }
    assert.equal(request.url, 'https://oauth2.googleapis.com/token');
    const body = new URLSearchParams(await request.text());
    const item = codes.get(body.get('code'));
    assert.ok(item);
    codes.delete(body.get('code'));
    const { p, sub, overrides, badSignature } = item;
    assert.equal(body.get('client_secret'), google.MBG_GOOGLE_CLIENT_SECRET);
    for (const key of ['client_id', 'redirect_uri']) assert.equal(body.get(key), p.get(key));
    assert.equal(challenge(body.get('code_verifier')), p.get('code_challenge'));
    const now = Math.floor(Date.now() / 1000);
    const token = await new SignJWT({
      iss: 'https://accounts.google.com', aud: p.get('client_id'), sub, iat: now, exp: now + 3600,
      nonce: p.get('nonce'), email_verified: true, email: 'person@example.org', ...overrides,
    }).setProtectedHeader({ alg: 'RS256', kid: 'test' }).sign((badSignature ? wrong : pair).privateKey);
    return ResponseClass.json({ id_token: token, access_token: 'fake-google-access' });
  }
  return { authorize, handler };
}

const cookie = response => response.headers.getSetCookie().map(value => value.split(';')[0]).join('; ');
const assertPrivate = text =>
  assert.doesNotMatch(text, /person@example|fake-code-|fake-google-access|synthetic-client-secret|google-sub-/);
const ownerId = key => createHash('sha256').update(key).digest('hex');

export function fixture(send, googleServer) {
  const device = (key, path, method = 'POST', data) => send('/share' + path, {
    method, headers: { ...bearer(key), ...json }, body: JSON.stringify(data),
  });
  const action = (key, path, attempt) => device(key, '/google/' + path, 'POST', { attempt });
  const upload = (key, title) => device(key, '', 'PUT', snapshot(title));
  const stop = key => device(key, '', 'DELETE');
  const read = token => send('/mcp/agenda', { headers: bearer(token) });
  async function begin(key, sub, overrides, badSignature) {
    const result = await device(key, '/google/start');
    assert.equal(result.status, 200);
    const { ticket, label, comparison, attempt } = await result.json();
    const url = '/google/start?ticket=' + ticket;
    const startPage = await (await send(url)).text();
    assert.ok(startPage.includes(label) && startPage.includes(comparison) && !startPage.includes(key));
    assert.equal((await send(url)).status, 200);
    const start = await send('/google/start', {
      method: 'POST', headers: { origin }, body: new URLSearchParams({ ticket }),
    });
    const callback = googleServer.authorize(start, sub, overrides, badSignature);
    const finish = (path = callback, binding = cookie(start)) => send(path, { headers: { cookie: binding } });
    const confirm = () => action(key, 'confirm', attempt);
    return { label, comparison, callback, finish, confirm, attempt, startPage };
  }
  async function link(key, sub) {
    const pending = await begin(key, sub);
    assert.equal((await pending.finish()).status, 200);
    assert.equal((await pending.confirm()).status, 204);
    return pending.label;
  }
  async function client() {
    const redirect = 'https://client.example.org/callback';
    const { client_id } = await (await send('/register', { method: 'POST', headers: json,
      body: JSON.stringify({ client_name: 'Test client', redirect_uris: [redirect], token_endpoint_auth_method: 'none' }),
    })).json();
    const verifier = secret();
    function authorize() {
      return send('/authorize?' + new URLSearchParams({
        response_type: 'code', client_id, redirect_uri: redirect, code_challenge: challenge(verifier),
        code_challenge_method: 'S256', resource: origin + '/mcp', scope: 'agenda:read offline_access', state: 'app-state',
      }));
    }
    async function consent(sub) {
      const start = await authorize();
      const path = googleServer.authorize(start, sub);
      const page = await send(path, { headers: { cookie: cookie(start) } });
      assert.equal(page.status, 200);
      const html = await page.text();
      assert.match(html, /person@example.org/);
      assert.doesNotMatch(html, /ペアリングコード|fake-google-access|google-sub-/);
      const handle = /name="handle" value="([^"]+)"/.exec(html)[1];
      const options = Object.fromEntries([...html.matchAll(/name="choice" value="([^"]+)"[^>]*>\s*(端末 [A-F0-9]+)/g)]
        .map(match => [match[2], match[1]]));
      function submit(choice, decision = 'allow') {
        return send('/authorize', { method: 'POST', headers: { cookie: cookie(page), origin },
          body: new URLSearchParams({ handle, decision, choice }) });
      }
      return { html, submit, options };
    }
    async function exchange(response) {
      assert.equal(response.status, 303);
      const location = response.headers.get('location');
      assertPrivate(location);
      const url = new URL(location);
      assert.equal(url.origin + url.pathname, redirect);
      assert.equal(url.searchParams.get('state'), 'app-state');
      return send('/token', { method: 'POST', body: new URLSearchParams({
        grant_type: 'authorization_code', client_id, redirect_uri: redirect,
        code: url.searchParams.get('code'), code_verifier: verifier,
      }) });
    }
    const refresh = refresh_token => send('/token', { method: 'POST',
      body: new URLSearchParams({ grant_type: 'refresh_token', client_id, refresh_token }) });
    return { authorize, consent, exchange, refresh };
  }
  return { device, action, upload, read, stop, begin, link, client };
}

async function checkMcpCancellation(send, authorize) {
  async function cancellation() {
    const start = await authorize();
    const state = new URL(start.headers.get('location')).searchParams.get('state');
    const params = new URLSearchParams({
      state, error: 'access_denied', error_description: 'private', redirect_uri: 'https://other.example.org/',
    });
    return (extra = '', binding = cookie(start)) =>
      send('/google/callback?' + params + extra, { headers: { cookie: binding } });
  }
  const cancel = await cancellation();
  const localError = response => {
    assert.equal(response.status, 400);
    assert.equal(response.headers.has('location'), false);
  };
  localError(await cancel('', ''));
  localError(await cancel('&state=duplicate'));
  const denied = await cancel();
  assert.equal(denied.status, 303);
  const url = new URL(denied.headers.get('location'));
  assert.equal(url.origin + url.pathname, 'https://client.example.org/callback');
  assert.deepEqual([...url.searchParams].sort(), [
    ['error', 'access_denied'], ['iss', origin], ['state', 'app-state'],
  ]);
  assert.equal(denied.headers.get('referrer-policy'), 'no-referrer');
  assert.match(denied.headers.get('set-cookie'), /Max-Age=0/i);
  localError(await cancel());
  for (const extra of ['&code=unexpected', '&error=other']) {
    const malformed = await cancellation();
    localError(await malformed(extra));
  }
}

export async function exerciseGoogle(send, googleServer, db, kv) {
  const { device, action, upload, read, stop, begin, link, client } = fixture(send, googleServer);
  const key = secret();
  const alice = 'google-sub-alice';
  const bob = 'google-sub-bob';
  assert.deepEqual(await (await device(key, '/google', 'GET')).json(), { required: true, linked: false });
  for (const response of [await upload(key, 'blocked'), await device(key, '/token'), await device(key, '')]) {
    assert.equal(response.status, 403);
    assert.equal((await response.json()).error, 'google_required');
  }
  const pending = await begin(key, alice);
  const attempt = pending.attempt;
  assert.equal((await action(key, 'check', attempt)).status, 202);
  assert.equal((await pending.finish(pending.callback, '')).status, 400);
  assert.equal((await pending.finish('/google/callback?code=x')).status, 400);
  assert.equal((await pending.finish(pending.callback.replace('state=', 'state=x'))).status, 400);
  assert.equal((await pending.finish()).status, 200);
  assert.equal((await pending.finish()).status, 400);
  assert.equal((await upload(key, 'not confirmed')).status, 403);
  assert.equal((await action(secret(), 'check', attempt)).status, 410);
  assert.deepEqual(await (await action(key, 'check', attempt)).json(), { email: 'person@example.org' });
  assert.deepEqual((await Promise.all([pending.confirm(), pending.confirm()])).map(r => r.status).sort(), [204, 410]);
  assert.equal((await pending.confirm()).status, 410);
  assert.equal((await upload(key, '課題A')).status, 204);
  assert.equal((await device(key, '')).status, 403);
  const key2 = secret();
  const second = await link(key2, alice);
  assert.equal((await upload(key2, '課題B')).status, 204);
  const other = secret();
  const third = await link(other, bob);
  assert.equal((await upload(other, '別人')).status, 204);
  const { authorize, consent, exchange, refresh } = await client();
  await checkMcpCancellation(send, authorize);
  assert.equal(await db.prepare('SELECT count(*) AS n FROM google_consents').first('n'), 0);
  assert.equal((await kv.list({ prefix: 'grant:' })).keys.length, 0);
  const empty = await consent('google-sub-other');
  assert.doesNotMatch(empty.html, /value="allow"/);
  assert.match((await empty.submit('', 'deny')).headers.get('location'), /access_denied/);
  const foreign = await consent(bob);
  assert.deepEqual(Object.keys(foreign.options), [third]);
  assert.match(foreign.html, /required checked/);
  const tamper = await consent(alice);
  assert.equal((await tamper.submit(foreign.options[third])).status, 400);
  const own = await consent(alice);
  assert.deepEqual(Object.keys(own.options).sort(), [pending.label, second].sort());
  assert.doesNotMatch(own.html, / checked|課題A|課題B|別人/);
  const approve = () => own.submit(own.options[pending.label]);
  const replies = await Promise.all([approve(), approve()]);
  assert.deepEqual(replies.map(r => r.status).sort(), [303, 400]);
  const tokens = await (await exchange(replies.find(r => r.status === 303))).json();
  assert.ok(tokens.access_token && tokens.refresh_token);
  assertPrivate(JSON.stringify(tokens));
  const data = await (await read(tokens.access_token)).text();
  assert.match(data, /課題A/);
  assert.doesNotMatch(data, /課題B|別人/);
  assertPrivate(data);
  const renewed = await (await refresh(tokens.refresh_token)).json();
  assert.ok(renewed.access_token && renewed.refresh_token !== tokens.refresh_token);
  const mcp = new Client({ name: 'test', version: '1' });
  await mcp.connect(new StreamableHTTPClientTransport(new URL(origin + '/mcp'), {
    requestInit: { headers: bearer(renewed.access_token) },
    fetch: (url, init) => send(new URL(url).pathname, init),
  }));
  const [tool] = (await mcp.listTools()).tools;
  assert.equal(tool.annotations.readOnlyHint, true);
  const call = () => mcp.callTool({ name: tool.name, arguments: {} });
  const result = await call();
  assert.deepEqual(result.structuredContent, snapshot('課題A'));
  assertPrivate(JSON.stringify(result));
  const otherPage = await consent(alice);
  const next = await (await exchange(await otherPage.submit(otherPage.options[second]))).json();
  const connections = await (await device(key, '/connections', 'GET')).json();
  assertPrivate(JSON.stringify(connections));
  assert.equal(connections.connections.length, 1);
  const grant = await db.prepare('SELECT grant_id FROM shares WHERE owner=?').bind(ownerId(key)).first('grant_id');
  assert.ok(await db.prepare('SELECT 1 FROM grant_cleanup WHERE grant_id=?').bind(grant).first());
  assert.equal((await stop(key)).status, 204);
  await assert.rejects(call, { status: 401 });
  await mcp.close();
  assert.equal((await refresh(renewed.refresh_token)).status, 400);
  assert.equal((await read(tokens.access_token)).status, 401);
  assert.equal((await read(next.access_token)).status, 200);
  assert.equal((await stop(key2)).status, 204);
  assert.equal((await read(next.access_token)).status, 401);
  for (const prefix of ['grant:', 'token:']) assert.equal((await kv.list({ prefix })).keys.length, 0);
}
