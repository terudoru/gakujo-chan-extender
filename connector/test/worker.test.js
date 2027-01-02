import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { randomBytes, createHash } from 'node:crypto';
import { copyFile, mkdir, mkdtempDisposable, readFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join, resolve } from 'node:path';
import { test } from 'node:test';
import { getWorkerBundleDir, getWorkerConfigPath } from '@cloudflare/build-output-utils';
import { Miniflare, Response as WorkerResponse } from 'miniflare';
import { exerciseGoogle, fakeGoogle, google } from './google-flow.js';
import { Client, StreamableHTTPClientTransport } from '@modelcontextprotocol/client';
import { openStorage } from '../selfhost/storage.js';

const origin = 'https://agenda.example.org';
const secret = () => randomBytes(32).toString('base64url');
const example = {
  capturedAt: '2026-12-21T12:00:00+09:00',
  classes: [{ title: '情報科学', room: '101', start: '2026-12-22T08:30:00+09:00', end: '2026-12-22T10:00:00+09:00' }],
  assignments: [{ title: '課題1', course: '情報科学', kind: 'レポート', due: '2026-12-23T00:00:00+09:00', status: '未提出' }],
};
const term = { name: '後期', start: '2026-10-01', end: '2027-03-31' };
const message = { title: 'ABC資料公開', postedOn: '2026-12-23', genre: '授業' };
const registration = { courseCode: 'CS101', title: '情報科学', status: '登録済', credits: '2', year: '2026' };
const syllabusUrl = 'https://syllabus.niigata-u.ac.jp/syllabusHtml/2026/08/08_260DA201_ja_JP.html';
const study = {
  ...registration, courseCode: '260DA201', status: '許可', syllabusUrl,
  semesters: [
    { semester: 1, meetings: [{ day: 1, period: 2 }, { day: 7, period: 7 }] },
    { semester: 2, meetings: [{ day: 1, period: 2 }] },
  ],
  syllabus: {
    keywords: ['信号処理'], topics: ['標本化', '量子化'], methods: ['演習'],
    weights: [{ label: '試験', percent: '60%' }, { label: '課題', percent: '29.5%' }],
  },
};
const creditBalances = [{ category: '専門（昼間）', earned: '10.25' }, { category: '専門（夜間）', earned: '2' }];
const annualCalendar = {
  year: 2026, source: 'published',
  terms: [
    { name: '第1ターム', start: '2026-04-08', end: '2026-06-08', noClassDates: ['2026-04-08'], swaps: [] },
    { name: '第2ターム', start: '2026-06-10', end: '2026-08-05', noClassDates: [], swaps: [] },
    { name: '第3ターム', start: '2026-10-01', end: '2026-12-01', noClassDates: [], swaps: [] },
    { name: '第4ターム', start: '2026-12-03', end: '2027-02-12',
      noClassDates: ['2026-12-28', '2027-01-06', '2027-02-12'],
      swaps: [{ date: '2026-12-03', weekday: 7 }, { date: '2027-01-14', weekday: 1 }] },
  ],
};
const formats = ['pdf', 'docx', 'pptx', 'xlsx', 'txt', 'md', 'csv'];
const extract = { format: 'pdf', content: '抽出文\n😀' };

async function packageWorker() {
  await using temp = await mkdtempDisposable(join(tmpdir(), 'mbg-test-'));
  const cwd = temp.path;
  await mkdir(join(cwd, 'dist'));
  await copyFile('dist/worker.js', join(cwd, 'dist/worker.js'));
  execFileSync(process.execPath, [resolve('package.js')], { cwd, env: {
    ...process.env, MBG_CONNECTOR_ORIGIN: origin, MBG_D1_ID: '00000000-0000-4000-8000-000000000001',
    MBG_KV_ID: '00000000000000000000000000000002',
  } });
  const config = JSON.parse(await readFile(getWorkerConfigPath(cwd)));
  const { mainModule, modules } = config.manifest;
  modules[mainModule].contents = await readFile(join(getWorkerBundleDir(cwd), mainModule), 'utf8');
  return { ...config, manifest: { mainModule, modules } };
}

const packaged = await packageWorker();
const schema = (await readFile('schema.sql', 'utf8')).trim().split(/\r?\n\r?\n/);
const install = db => db.batch(schema.map(statement => db.prepare(statement)));
const auth = key => ({ Authorization: 'Bearer ' + key });
const json = { 'Content-Type': 'application/json' };

async function setup(t, config = packaged, upgrade = false, dev = {}) {
  const mf = new Miniflare({ cf: false, telemetry: { enabled: false }, workers: [{ config, dev }] });
  t.after(() => mf.dispose());
  const db = await mf.getD1Database('DB');
  if (!upgrade) await install(db);
  const send = (path, init) => mf.dispatchFetch(origin + path, { redirect: 'manual', ...init });
  const owner = secret();
  const manage = (method, data, key = owner) => send('/share', {
    method, headers: { ...auth(key), ...json }, body: JSON.stringify(data),
  });
  const cron = async () => (await mf.getWorker()).scheduled({ cron: packaged.triggers[0].schedule });
  return { mf, db, send, owner, manage, cron };
}

test('Google partial configuration fails closed while allowing device withdrawal', async t => {
  const config = structuredClone(packaged);
  config.env.MBG_GOOGLE_CLIENT_ID = { type: 'text', value: google.MBG_GOOGLE_CLIENT_ID };
  const { send, manage, owner } = await setup(t, config);
  assert.equal((await manage('PUT', example)).status, 503);
  assert.equal((await send('/share/google', { headers: auth(owner) })).status, 503);
  assert.equal((await send('/authorize')).status, 503);
  assert.equal((await manage('DELETE')).status, 204);
});

test('Google browser pages use the shared IP limit and explain when to retry', async t => {
  const config = structuredClone(packaged);
  for (const [name, value] of Object.entries(google)) config.env[name] = { type: 'text', value };
  config.env.LIMIT.simple.limit = 2;
  config.env.IP_LIMIT.simple.limit = 6;
  const { send, owner, manage } = await setup(t, config);
  const start = await send('/share/google/start', { method: 'POST', headers: auth(owner) });
  const { ticket } = await start.json();
  // GET is repeatable. Allow a minute boundary during the test.
  const visit = () => send('/google/start?ticket=' + ticket);
  for (let i = 0; i < 6; i++) assert.equal((await visit()).status, 200);
  let limited;
  for (let i = 0; i < 7; i++) {
    limited = await visit();
    if (limited.status === 429) break;
    assert.equal(limited.status, 200);
  }
  assert.equal(limited.status, 429);
  assert.equal(limited.headers.get('Retry-After'), '60');
  assert.match(await limited.text(), /1分/);
  assert.equal((await manage('DELETE')).status, 204);
});

test('Google app login and client consent share an identity on Workers', async t => {
  const config = structuredClone(packaged);
  for (const [name, value] of Object.entries(google)) config.env[name] = { type: 'text', value };
  const identity = fakeGoogle(WorkerResponse);
  const { send, db, mf } = await setup(t, config, false, { outboundService: { type: 'fetcher', handler: identity.handler } });
  await exerciseGoogle(send, identity, db, await mf.getKVNamespace('OAUTH_KV'));
});

async function oauthClient(send, existing) {
  const redirect = 'https://agent.example.com/finish';
  const client = existing ?? await (await send('/register', {
    method: 'POST', headers: json, body: JSON.stringify({
      client_name: '<test>', redirect_uris: [redirect], token_endpoint_auth_method: 'none',
    }),
  })).json();
  assert.ok(client.client_id);
  const verifier = secret();
  const login = async (code, includeCookie = true, decision = 'allow') => {
    const page = await send('/authorize?' + new URLSearchParams({
      response_type: 'code', client_id: client.client_id, redirect_uri: redirect,
      code_challenge: createHash('sha256').update(verifier).digest('base64url'),
      code_challenge_method: 'S256', resource: origin + '/mcp', scope: 'agenda:read offline_access',
    }));
    assert.equal(page.status, 200);
    assert.match(page.headers.get('content-type'), /text\/html; charset=utf-8/i);
    assert.equal(page.headers.get('referrer-policy'), 'same-origin');
    const html = await page.text();
    assert.match(html, /ペアリングコード/);
    assert.match(html, /学期.*履修.*既読/);
    assert.match(html, /曜日・時限.*シラバス.*要点.*公式URL.*修得単位.*年間学年暦/);
    assert.doesNotMatch(html, /年間授業暦/);
    assert.match(html, /共有画面.*選.*既定/);
    assert.match(html, /未読・既読連絡.*発信元.*本文/);
    assert.match(html, /レポート.*添付.*資料.*抽出/);
    assert.match(html, /未読.*一覧.*時点/);
    assert.match(html, /添付.*資料.*第三者.*指示/);
    assert.ok(html.includes('agent.example.com') && !html.includes('<test>'));
    const handle = /name="handle" value="([^"]+)"/.exec(html)[1];
    return send('/authorize', {
      method: 'POST',
      headers: { origin, cookie: includeCookie ? page.headers.get('set-cookie').split(';')[0] : '' },
      body: new URLSearchParams({ handle, decision, code }),
    });
  };
  const exchange = accepted => send('/token', {
    method: 'POST', body: new URLSearchParams({
      grant_type: 'authorization_code', client_id: client.client_id, redirect_uri: redirect,
      code: new URL(accepted.headers.get('location')).searchParams.get('code'), code_verifier: verifier,
    }),
  });
  const refresh = (refresh_token, headers) => send('/token', {
    method: 'POST', headers, body: new URLSearchParams({ grant_type: 'refresh_token', client_id: client.client_id, refresh_token }),
  });
  return { login, exchange, refresh, clientId: client.client_id };
}

function checkResponseHeaders(response) {
  assert.equal(response.headers.get('Cache-Control'), 'no-store', String(response.status));
  assert.equal(response.headers.get('X-Content-Type-Options'), 'nosniff', String(response.status));
  assert.equal(response.headers.get('X-Frame-Options'), 'DENY', String(response.status));
}

function challenge(response) {
  assert.equal(response.status, 401);
  const value = response.headers.get('WWW-Authenticate');
  assert.match(value, /^Bearer /);
  assert.ok(value.includes(`resource_metadata="${origin}/.well-known/oauth-protected-resource/mcp"`));
}

function saved(response, reconnect) {
  assert.equal(response.status, 204);
  assert.equal(response.headers.get('X-MBG-Reconnect'), reconnect);
  const expires = Number(response.headers.get('X-MBG-Expires'));
  assert.ok(Number.isInteger(expires) && Math.abs(expires - Date.now() / 1000 - 30 * 86400) < 10);
  return expires;
}

async function invalidGrant(response) {
  assert.equal(response.status, 400);
  const body = await response.json();
  assert.equal(body.error, 'invalid_grant');
  assert.ok(!body.access_token && !body.refresh_token);
}

async function managed(t, config = structuredClone(packaged)) {
  const key = randomBytes(32).toString('hex');
  config.env.MBG_ADMIN_TOKEN = { type: 'text', value: key };
  const app = await setup(t, config);
  const call = async (path, method = 'GET', data, credential = key) => {
    const headers = { ...json, ...auth(credential) };
    if (path === '/admin/mode' || path.startsWith('/admin/users/')) {
      const view = await users();
      const row = path === '/admin/mode' ? view : view.users.find(u => u.id === path.split('/')[3]);
      // The second DELETE of an already absent user remains idempotent.
      headers['If-Match'] = '"' + (row?.revision ?? '0'.repeat(32)) + '"';
    }
    return app.send(path, { method, headers, body: JSON.stringify(data) });
  };
  const users = async () => {
    const response = await call('/admin/users');
    assert.equal(response.status, 200);
    assert.equal(response.headers.get('cache-control'), 'no-store');
    return response.json();
  };
  const mode = mode => call('/admin/mode', 'PUT', { mode });
  const invite = async (name, quotaBytes = 1048576) => {
    const created = await call('/admin/users', 'POST', { name, quotaBytes });
    assert.equal(created.status, 201);
    const result = await created.json();
    assert.match(result.code, /^[0-9a-f]{32}$/);
    assert.ok(Math.abs(result.expires - Date.now() / 1000 - 86400) < 10);
    return result;
  };
  const join = (code, owner = app.owner) => call('/share/join', 'POST', { code }, owner);
  const read = token => call('/mcp/agenda', 'GET', undefined, token);
  const issue = async (owner = app.owner) => (await (await call('/share/token', 'POST', undefined, owner)).json()).token;
  return { ...app, call, mode, users, invite, join, read, issue, key };
}

test('status is a single decision even when access changes after its first read', async t => {
  const config = structuredClone(packaged);
  config.manifest.mainModule = 'policy.js';
  config.manifest.modules['policy.js'] = { type: 'esm', contents: `
    import worker from './worker.js';
    export default {
      fetch(req, env, ctx) {
        if (!req.headers.has('change-mode')) return worker.fetch(req, env, ctx);
        const db = env.DB;
        const DB = {
          prepare(sql) {
            return { bind(...values) {
              return { async first(...args) {
                const row = await db.prepare(sql).bind(...values).first(...args);
                await db.prepare("UPDATE server_policy SET mode='multi'").run();
                return row;
              } };
            } };
          },
        };
        return worker.fetch(req, { ...env, DB }, ctx);
      },
    };` };
  const { manage, send, owner } = await setup(t, config);
  const expires = saved(await manage('PUT', example), 'required');
  const first = await send('/share/status', { headers: { ...auth(owner), 'change-mode': 'yes' } });
  assert.deepEqual(await first.json(), { active: true, expires });
  assert.equal((await send('/share/status', { headers: auth(owner) })).status, 403);
});

test('a lost upload reply leaves an identifiable personal slot after expiry until explicit release', async t => {
  const { mode, manage, call, owner, db, cron } = await managed(t);
  assert.equal((await mode('personal')).status, 204);
  saved(await manage('PUT', example), 'required');
  await db.prepare('UPDATE shares SET expires=unixepoch()').run();
  const status = async () => (await call('/share/status', 'GET', undefined, owner)).json();
  assert.deepEqual(await status(), { active: false, retained: true });
  await cron();
  assert.deepEqual(await status(), { active: false, retained: true });
  const next = secret();
  assert.equal((await manage('PUT', example, next)).status, 409);
  assert.equal((await manage('DELETE')).status, 204);
  assert.deepEqual(await status(), { active: false });
  saved(await manage('PUT', example, next), 'required');
});

// Pause between the provider's validation and the return of a KV write.
async function pauseDuringIssuance(t) {
  const config = structuredClone(packaged);
  config.manifest.mainModule = 'pause.js';
  config.manifest.modules['pause.js'] = { type: 'esm', contents: `
    import worker from './worker.js';
    export default {
      fetch(req, env, ctx) {
        if (!req.headers.has('pause')) return worker.fetch(req, env, ctx);
        const kv = env.OAUTH_KV;
        const OAUTH_KV = new Proxy(kv, {
          get(target, name) {
            if (name === 'put') return async (...args) => {
              await kv.put(...args);
              if (args[0].startsWith('grant:')) await env.DB.prepare('UPDATE members SET suspended=1').run();
            };
            return target[name].bind(target);
          },
        });
        return worker.fetch(req, { ...env, OAUTH_KV, OAUTH_PROVIDER: undefined }, ctx);
      },
    };` };
  const app = await managed(t, config);
  const { db, send, mode, invite, join, manage } = app;
  assert.equal((await mode('multi')).status, 204);
  assert.equal((await join((await invite('テスト')).code)).status, 204);
  saved(await manage('PUT', example), 'required');
  let pause = false;
  const client = await oauthClient((path, init) => {
    if (pause && path === '/authorize') init.headers.pause = 'yes';
    return send(path, init);
  });
  const consent = async (interrupt = false) => {
    pause = interrupt;
    return client.login((await (await manage('POST')).json()).code);
  };
  const resume = async () => {
    assert.equal(await db.prepare('SELECT suspended FROM members').first('suspended'), 1);
    await db.prepare('UPDATE members SET suspended=0').run();
  };
  const tokens = await (await client.exchange(await consent())).json();
  assert.ok(tokens.access_token && tokens.refresh_token);
  return { ...app, client, consent, resume, tokens };
}

test('a failed reauthorization preserves the previous grant and a successful one replaces it', async t => {
  const { client, consent, resume, tokens, read, call, owner, manage, send } = await pauseDuringIssuance(t);
  const other = await oauthClient(send);
  const { code } = await (await manage('POST')).json();
  const independent = await (await other.exchange(await other.login(code))).json();
  const list = async () => {
    const result = await call('/share/connections', 'GET', undefined, owner);
    return (await result.json()).connections.sort((a, b) => a.id.localeCompare(b.id));
  };
  const before = await list();
  assert.equal(before.length, 2);
  assert.equal((await consent(true)).status, 400);
  await resume();
  assert.equal((await read(tokens.access_token)).status, 200);
  assert.deepEqual(await list(), before);
  const refreshed = await client.refresh(tokens.refresh_token);
  assert.equal(refreshed.status, 200);
  const renewed = await refreshed.json();
  const replacement = await (await client.exchange(await consent())).json();
  assert.equal((await read(replacement.access_token)).status, 200);
  challenge(await read(tokens.access_token));
  challenge(await read(renewed.access_token));
  await invalidGrant(await client.refresh(renewed.refresh_token));
  assert.equal((await read(independent.access_token)).status, 200);
  assert.equal((await list()).length, 2);
});

test('pause during refresh is temporary and the same refresh token works on resume', async t => {
  const { client, resume, tokens, read } = await pauseDuringIssuance(t);
  const paused = await client.refresh(tokens.refresh_token, { pause: 'yes' });
  assert.equal(paused.status, 503);
  assert.deepEqual(await paused.json(), { error: 'temporarily_unavailable' });
  challenge(await read(tokens.access_token));
  await resume();
  assert.equal((await client.refresh(tokens.refresh_token)).status, 200);
});

// Run the same Worker and provider in-process for deterministic interleaving
// at KV writes, with a fresh request environment and real SQLite transactions.
async function localOAuth(t, metadata) {
  const { default: worker } = await import('../dist/selfhost.js');
  const { DB: db, OAUTH_KV: kv, close } = openStorage(':memory:', origin);
  t.after(close);
  const owner = secret();
  const limit = { limit: async () => ({ success: true }) };
  const env = { ORIGIN: origin, SELF_HOSTED: !metadata, DB: db, OAUTH_KV: kv,
    LIMIT: limit, IP_LIMIT: limit, BURST_LIMIT: limit };
  const send = (path, init) => {
    const req = new Request(origin + path, init);
    if (req.body) req.headers.set('Content-Length', String(Buffer.byteLength(String(init.body))));
    return worker.fetch(req, { ...env }, {});
  };
  const manage = (path, method) => send('/share' + path, { method, headers: auth(owner) });
  await db.prepare("INSERT INTO members(id,name,quota) VALUES ('test','test',1048576)").run();
  await db.prepare("INSERT INTO member_devices VALUES (?,'test')")
    .bind(createHash('sha256').update(owner).digest('hex')).run();
  saved(await send('/share', { method: 'PUT', headers: { ...json, ...auth(owner) },
    body: JSON.stringify(example) }), 'required');
  const client = await oauthClient(send, metadata);
  const consent = async () => client.login((await (await manage('', 'POST')).json()).code);
  const connect = async () => {
    const response = await client.exchange(await consent());
    assert.equal(response.status, 200);
    return response.json();
  };
  const read = token => send('/mcp/agenda', { headers: auth(token) });
  const list = async () => (await (await manage('/connections', 'GET')).json()).connections;
  const remove = id => manage('/connections/' + id, 'DELETE');
  const cron = async () => {
    await db.prepare('UPDATE connection_cleanup SET due=0').run();
    await worker.scheduled({}, { ...env });
  };
  const atGrantWrite = hook => {
    const put = kv.put;
    kv.put = async (...args) => {
      if (!args[0].startsWith('grant:')) return put(...args);
      kv.put = put;
      return hook(() => put(...args));
    };
  };
  return { client, db, kv, send, consent, connect, read, list, remove, cron, atGrantWrite };
}

test('Worker response headers cover JSON, challenges, OAuth and caught errors', async t => {
  const { send, consent, db } = await localOAuth(t);
  const api = await send('/openapi.json');
  assert.equal(api.status, 200);
  assert.match(api.headers.get('Content-Type'), /application\/json/);
  const unauthorized = await send('/share/status');
  challenge(unauthorized);
  const metadata = await send('/.well-known/oauth-authorization-server');
  assert.equal((await metadata.json()).issuer, origin);
  const redirect = await consent();
  assert.equal(redirect.status, 303);
  assert.equal(new URL(redirect.headers.get('Location')).origin, 'https://agent.example.com');
  assert.match(redirect.headers.get('Set-Cookie'), /Max-Age=0/);

  const invalid = await send('/authorize');
  assert.equal(invalid.status, 400);
  assert.equal(await invalid.text(), '接続を確認できません。連携をやり直してください。');
  t.mock.method(db, 'prepare', () => { throw new Error('database offline'); });
  const unavailable = await send('/share/status', { headers: auth(secret()) });
  assert.equal(unavailable.status, 503);
  assert.equal(await unavailable.text(), '連携サービスを利用できません。');

  for (const response of [api, unauthorized, metadata, redirect, invalid, unavailable]) {
    checkResponseHeaders(response);
  }
});

test('installations sharing a CIMD client ID keep independent grants', async t => {
  const document = {
    client_id: 'https://agent.example.com/client.json', client_name: 'Shared',
    redirect_uris: ['https://agent.example.com/finish'], token_endpoint_auth_method: 'none',
    grant_types: ['authorization_code', 'refresh_token'],
  };
  t.mock.method(globalThis, 'fetch', async url => {
    assert.equal(String(url), document.client_id);
    return Response.json(document);
  });
  const prior = Object.getOwnPropertyDescriptor(globalThis, 'Cloudflare');
  globalThis.Cloudflare = { compatibilityFlags: { global_fetch_strictly_public: true } };
  t.after(() => {
    if (prior) Object.defineProperty(globalThis, 'Cloudflare', prior);
    else delete globalThis.Cloudflare;
  });
  const { connect, client, db, read, list, remove } = await localOAuth(t, document);
  const first = await connect();
  const [one] = await list();
  const second = await connect();
  assert.equal((await list()).length, 2);
  assert.equal(await db.prepare('SELECT 1 FROM current_oauth_grants').first(), null);
  assert.equal((await read(first.access_token)).status, 200);
  assert.equal((await client.refresh(first.refresh_token)).status, 200);
  assert.equal((await remove(one.id)).status, 204);
  assert.equal((await list()).length, 1);
  assert.equal((await read(second.access_token)).status, 200);
  assert.equal((await client.refresh(second.refresh_token)).status, 200);
});

test('registration replaces only visible legacy grants for the same client and resource', async t => {
  const { client, db, kv, connect } = await localOAuth(t);
  const userId = await db.prepare('SELECT grant_id FROM shares').first('grant_id');
  const prefix = 'grant:' + userId + ':';
  for (const [id, fields] of Object.entries({
    legacy: {}, scoped: { resource: [origin + '/mcp'] },
    other: { clientId: 'other' }, unrelated: { resource: origin + '/different' },
  })) {
    await kv.put(prefix + id, JSON.stringify({ id, userId, clientId: client.clientId, ...fields }));
  }
  await connect();
  for (const id of ['legacy', 'scoped']) assert.equal(await kv.get(prefix + id), null);
  for (const id of ['other', 'unrelated']) assert.ok(await kv.get(prefix + id));
});

for (const race of ['overlapping approvals', 'a missing KV page']) {
  test(`one registered client has one current grant despite ${race}`, async t => {
    const { client, kv, connect, read, list, remove, atGrantWrite } = await localOAuth(t);
    let first;
    if (race === 'overlapping approvals') {
      // The nested authorization finishes after the outer list, before its put.
      atGrantWrite(async write => {
        first = await connect();
        await write();
      });
    } else {
      first = await connect();
      const visible = kv.list;
      kv.list = async options => {
        if (!options.prefix.startsWith('grant:')) return visible(options);
        kv.list = visible;
        return { keys: [], list_complete: true };
      };
    }
    // Keep stale tokens readable to the provider. D1 must decide access.
    const del = kv.delete;
    kv.delete = key => key.startsWith('grant:') || key.startsWith('token:') ? undefined : del(key);
    const current = await connect();
    const before = await list();
    const oldRead = await read(first.access_token);
    const oldRefresh = await client.refresh(first.refresh_token);
    const renewed = await client.refresh(current.refresh_token);
    assert.deepEqual([oldRefresh.status, renewed.status], [400, 200]);
    await invalidGrant(oldRefresh);
    challenge(oldRead);
    assert.equal((await read(current.access_token)).status, 200);
    assert.equal(before.length, 1);
    assert.equal((await remove(before[0].id)).status, 204);
    assert.deepEqual(await list(), []);
    challenge(await read(first.access_token));
    challenge(await read(current.access_token));
  });
}

test('a pause is retryable only before the initial code is consumed', async t => {
  const { client, db, kv, consent, list, atGrantWrite } = await localOAuth(t);
  const suspend = value => db.prepare('UPDATE members SET suspended=?').bind(value).run();
  const code = await consent();
  await suspend(1);
  assert.equal((await client.exchange(code)).status, 503);
  await suspend(0);
  atGrantWrite(async write => {
    await write();
    await suspend(1);
  });
  const interrupted = await client.exchange(code);
  const pending = await list();
  const remaining = await Promise.all(['grant:', 'token:'].map(async prefix => (await kv.list({ prefix })).keys.length));
  await suspend(0);
  const retry = await client.exchange(code);
  assert.deepEqual([interrupted.status, pending.length, retry.status], [400, 0, 400]);
  assert.deepEqual(remaining, [0, 0]);
  await invalidGrant(interrupted);
  await invalidGrant(retry);
});

test('a refresh saved after individual deletion requeues cleanup without another listing', async t => {
  const { client, db, kv, connect, list, remove, cron, atGrantWrite } = await localOAuth(t);
  const tokens = await connect();
  const [selected] = await list();
  atGrantWrite(async write => {
    assert.equal((await remove(selected.id)).status, 204);
    assert.equal(await db.prepare('SELECT 1 FROM connection_cleanup').first(), null);
    await write();
  });
  await invalidGrant(await client.refresh(tokens.refresh_token));
  assert.ok(await db.prepare('SELECT provider_id FROM connection_cleanup').first('provider_id'));
  const visible = kv.list;
  kv.list = options => options.prefix.startsWith('grant:') ? { keys: [], list_complete: true } : visible(options);
  await cron();
  await cron();
  for (const prefix of ['grant:', 'token:']) assert.equal((await visible({ prefix })).keys.length, 0);
  assert.equal(await db.prepare('SELECT 1 FROM connection_cleanup').first(), null);
  assert.deepEqual(await db.prepare('SELECT count(*) AS n FROM revoked_connections').first(), { n: 1 });
});

test('scheduled cleanup retries a failed single-client deletion without retiring the share', async t => {
  const config = structuredClone(packaged);
  config.manifest.mainModule = 'cleanup.js';
  config.manifest.modules['cleanup.js'] = { type: 'esm', contents: `
    import worker from './worker.js';
    export default {
      ...worker,
      fetch(req, env, ctx) {
        if (req.method !== 'DELETE') return worker.fetch(req, env, ctx);
        const OAUTH_KV = new Proxy(env.OAUTH_KV, {
          get(target, name) {
            if (name === 'delete') return async () => { throw new Error('unavailable'); };
            return target[name].bind(target);
          },
        });
        return worker.fetch(req, { ...env, OAUTH_KV }, ctx);
      },
    };` };
  const { db, mf, manage, send, call, owner, read, cron } = await managed(t, config);
  saved(await manage('PUT', example), 'required');
  async function connect() {
    const client = await oauthClient(send);
    const page = await client.login((await (await manage('POST')).json()).code);
    return (await (await client.exchange(page)).json()).access_token;
  }
  const first = await connect();
  const { connections: [selected] } = await (await call('/share/connections', 'GET', undefined, owner)).json();
  const other = await connect();
  const kv = await mf.getKVNamespace('OAUTH_KV');
  assert.equal((await call('/share/connections/' + selected.id, 'DELETE', undefined, owner)).status, 204);
  challenge(await read(first));
  assert.equal((await read(other)).status, 200);
  assert.equal((await kv.list({ prefix: 'grant:' })).keys.length, 2);
  assert.equal(await db.prepare('SELECT count(*) AS n FROM connection_cleanup').first('n'), 1);
  await db.prepare('UPDATE connection_cleanup SET due=0').run();
  await cron();
  assert.equal(await db.prepare('SELECT count(*) AS n FROM connection_cleanup').first('n'), 0);
  for (const prefix of ['grant:', 'token:']) assert.equal((await kv.list({ prefix })).keys.length, 1);
  challenge(await read(first));
  assert.equal((await read(other)).status, 200);
});

test('admin boundary and explicit mode transitions preserve existing shares and isolate new owners', async t => {
  const { call, mode, users, invite, join, read, issue, owner, manage, send, db, key } = await managed(t);
  assert.equal((await send('/admin')).status, 200);
  assert.equal((await send('/admin/users')).status, 401);
  assert.equal((await call('/admin/users', 'GET', undefined, owner)).status, 401);
  assert.equal((await send('/admin/users', { headers: { ...auth(key), origin: 'https://elsewhere.test' } })).status, 403);
  assert.equal((await call('/share/status')).status, 401);
  saved(await manage('PUT', example), 'required');
  const token = await issue();
  const { revision, ...initial } = await users();
  assert.match(revision, /^[0-9a-f]{32}$/);
  assert.deepEqual(initial, { mode: 'legacy', unregistered: 1, users: [] });
  assert.equal((await mode('personal')).status, 204);
  const stale = await send('/admin/mode', {
    method: 'PUT', body: JSON.stringify({ mode: 'multi' }),
    headers: { ...json, ...auth(key), 'If-Match': '"' + revision + '"' },
  });
  assert.equal(stale.status, 409);
  assert.deepEqual(await stale.json(), { error: 'stale' });
  assert.equal((await manage('PUT', example, secret())).status, 409);
  assert.deepEqual(await (await read(token)).json(), example);
  assert.equal((await mode('multi')).status, 204);
  assert.equal((await mode('legacy')).status, 400);
  challenge(await read(token));
  assert.equal((await manage('PUT', example)).status, 403);
  const member = await invite('利用者A');
  assert.equal((await join(member.code)).status, 204);
  assert.deepEqual(await (await read(token)).json(), example);
  const second = await invite('利用者B');
  assert.equal((await mode('personal')).status, 409);
  await install(db);
  const summary = await users();
  assert.equal(summary.mode, 'multi');
  assert.equal(summary.unregistered, 0);
  assert.equal(summary.users.length, 2);
  for (const hidden of [owner, token, key, second.code, '情報科学', '課題1', 'grant_id', 'snapshot']) {
    assert.ok(!JSON.stringify(summary).includes(hidden));
  }
  assert.equal((await call('/admin/users/' + second.id, 'DELETE')).status, 204);
  assert.equal((await mode('personal')).status, 204);
  assert.equal((await manage('PUT', example, secret())).status, 409);
  assert.deepEqual(await (await read(token)).json(), example);
  // Removing a registered personal owner must not reopen first-come access.
  assert.equal((await call('/admin/users/' + member.id, 'DELETE')).status, 204);
  assert.equal((await users()).mode, 'multi');
  assert.equal((await manage('PUT', example)).status, 403);
  assert.equal((await manage('PUT', example, secret())).status, 403);
  challenge(await read(token));
});

test('single-use invites, cancellation, expiry and simultaneous device quota checks', async t => {
  const { call, db, mode, users, invite, join, manage } = await managed(t);
  assert.equal((await mode('multi')).status, 204);
  const size = Buffer.byteLength(JSON.stringify(example));
  const member = await invite('合成', size * 2 - 1);
  const path = '/admin/users/' + member.id;
  const renew = async () => (await (await call(path + '/invite', 'POST')).json()).code;
  const cancelled = await renew();
  assert.equal((await call(path + '/invite', 'DELETE')).status, 204);
  const expired = await renew();
  await db.prepare('UPDATE members SET invite_expires=unixepoch()').run();
  for (const code of [member.code, cancelled, expired]) assert.equal((await join(code)).status, 400);
  const devices = [secret(), secret()];
  const code = await renew();
  const results = await Promise.all(devices.map(device => join(code, device)));
  assert.deepEqual(results.map(r => r.status).sort(), [204, 400]);
  const otherCode = await renew();
  assert.equal((await join(otherCode, devices[results.findIndex(r => r.status === 204)])).status, 409);
  assert.equal((await join(otherCode, devices[results.findIndex(r => r.status === 400)])).status, 204);
  const puts = await Promise.all(devices.map(device => manage('PUT', example, device)));
  assert.deepEqual(puts.map(r => r.status).sort(), [204, 507]);
  assert.deepEqual(await puts.find(r => r.status === 507).json(), {
    error: 'quota', usedBytes: size, requiredBytes: size * 2, quotaBytes: size * 2 - 1,
  });
  assert.equal((await users()).users[0].usedBytes, size);
  assert.equal((await call(path, 'PUT', { quotaBytes: 2 * size })).status, 204);
  for (const device of devices) saved(await manage('PUT', example, device), puts[devices.indexOf(device)].status === 204 ? 'unchanged' : 'required');
  assert.equal((await users()).users[0].usedBytes, 2 * size);
  assert.equal((await call(path, 'PUT', { quotaBytes: 1 })).status, 204);
  saved(await manage('PUT', { ...example, assignments: null }, devices[0]), 'unchanged');
  assert.equal((await manage('PUT', example, devices[0])).status, 507);
  assert.equal((await manage('DELETE', undefined, devices[1])).status, 204);
  assert.equal((await users()).users[0].devices, 1);
});

test('OAuth and direct connections can be revoked separately, even between consent and exchange', async t => {
  const { call, mode, invite, join, send, issue, manage, owner, read } = await managed(t);
  await mode('multi');
  const member = await invite('本人');
  await join(member.code);
  saved(await manage('PUT', example), 'required');
  const other = secret();
  await join((await invite('別の利用者')).code, other);
  saved(await manage('PUT', example, other), 'required');
  const list = async (device = owner) => {
    const res = await call('/share/connections', 'GET', undefined, device);
    assert.equal(res.status, 200);
    const data = await res.json();
    assert.equal(data.usedBytes, Buffer.byteLength(JSON.stringify(example)));
    assert.equal(data.quotaBytes, 1048576);
    return data.connections;
  };
  const remove = (id, device = owner) => call('/share/connections/' + id, 'DELETE', undefined, device);
  const authorize = async client => client.login((await (await manage('POST')).json()).code);
  const first = await oauthClient(send);
  const second = await oauthClient(send);
  const a = await (await first.exchange(await authorize(first))).json();
  const [old] = await list();
  const b = await (await second.exchange(await authorize(second))).json();
  const direct = await issue();
  const connections = await list();
  assert.equal(connections.length, 3);
  assert.equal(old.type, 'oauth');
  assert.match(old.id, /^[a-f0-9]{64}$/);
  assert.equal(old.host, 'agent.example.com');
  for (const value of [direct, a.access_token, b.refresh_token, owner, a.access_token.split(':')[0]]) {
    assert.ok(!JSON.stringify(connections).includes(value));
  }
  assert.deepEqual(await list(other), []);
  assert.equal((await remove(old.id, other)).status, 204);
  assert.equal((await read(a.access_token)).status, 200);
  assert.equal((await remove(old.id)).status, 204);
  assert.equal((await remove(old.id)).status, 204);
  challenge(await read(a.access_token));
  await invalidGrant(await first.refresh(a.refresh_token));
  assert.equal((await read(b.access_token)).status, 200);
  assert.equal((await read(direct)).status, 200);
  const prior = connections.find(c => c.type === 'token');
  const rotated = await issue();
  await remove(prior.id);
  challenge(await read(direct));
  assert.equal((await read(rotated)).status, 200);
  await remove((await list()).find(c => c.type === 'token').id);
  challenge(await read(rotated));
  const [remaining] = await list();
  const pending = await authorize(first);
  const unexchanged = (await list()).find(c => c.id !== remaining.id);
  await remove(unexchanged.id);
  await invalidGrant(await first.exchange(pending));
  assert.deepEqual(await list(), [remaining]);
  assert.equal((await read(b.access_token)).status, 200);
  assert.equal((await second.refresh(b.refresh_token)).status, 200);
});

test('suspend blocks all devices, reading, consent and exchange, delete removes data and prevents reuse', async t => {
  const { send, db, call, mode, invite, join, users, issue, manage, owner, read } = await managed(t);
  await mode('multi');
  const user = await invite('停止対象');
  const path = '/admin/users/' + user.id;
  await join(user.code);
  const phone = secret();
  const deviceCode = async () => (await (await call(path + '/invite', 'POST')).json()).code;
  await join(await deviceCode(), phone);
  const other = secret();
  await join((await invite('継続')).code, other);
  for (const k of [owner, phone, other]) saved(await manage('PUT', example, k), 'required');
  const reader = await issue(phone);
  const keep = await issue(other);
  const client = await oauthClient(send);
  const pair = async () => (await (await manage('POST')).json()).code;
  const oauth = await (await client.exchange(await client.login(await pair()))).json();
  const paired = await pair();
  const pending = await deviceCode();
  const suspend = suspended => call(path, 'PUT', { suspended });
  assert.equal((await suspend(true)).status, 204);
  assert.equal((await join(pending, secret())).status, 400);
  assert.equal((await manage('PUT', example)).status, 403);
  for (const token of [reader, oauth.access_token]) challenge(await read(token));
  const paused = await client.refresh(oauth.refresh_token);
  assert.equal(paused.status, 503);
  assert.deepEqual((await paused.json()).error, 'temporarily_unavailable');
  assert.equal((await client.login(paired)).status, 400);
  for (const denial of [await manage('POST'), await call('/share/token', 'POST', undefined, phone),
    await call('/share/status', 'GET', undefined, phone)]) {
    assert.equal(denial.status, 403);
    assert.deepEqual(await denial.json(), { error: 'suspended' });
  }
  assert.equal((await read(keep)).status, 200);
  assert.equal((await suspend(false)).status, 204);
  assert.equal((await read(reader)).status, 200);
  assert.equal((await read(oauth.access_token)).status, 200);
  assert.equal((await client.refresh(oauth.refresh_token)).status, 200);
  assert.equal((await call(path, 'DELETE')).status, 204);
  assert.equal((await call(path, 'DELETE')).status, 204);
  assert.equal((await users()).users.length, 1);
  assert.equal(await db.prepare('SELECT total FROM share_usage').first('total'), 1);
  assert.equal((await manage('PUT', example, phone)).status, 403);
  for (const token of [reader, oauth.access_token]) challenge(await read(token));
  assert.equal((await read(keep)).status, 200);
});

test('share status returns only activity and expiry for the requesting owner without modifying shares', async t => {
  const { db, send, owner, manage } = await setup(t);
  const status = async (key, expected) => {
    const response = await send('/share/status', { headers: auth(key) });
    assert.equal(response.status, 200);
    checkResponseHeaders(response);
    assert.match(response.headers.get('Content-Type'), /application\/json/);
    assert.deepEqual(await response.json(), expected);
  };
  const shares = () => db.prepare('SELECT * FROM shares').raw();
  await status(owner, { active: false });
  assert.deepEqual(await shares(), []);
  const expires = saved(await manage('PUT', example), 'required');
  await status(owner, { active: true, expires });
  assert.equal((await manage('POST')).status, 200);
  assert.equal((await send('/share/token', { method: 'POST', headers: auth(owner) })).status, 200);
  // Make an accidental renewal observable even when calls land in the same second.
  await db.prepare('UPDATE shares SET expires=expires-3600').run();
  const before = await shares();
  await status(owner, { active: true, expires: expires - 3600 });
  await status(secret(), { active: false });
  assert.deepEqual(await shares(), before);

  await db.prepare('UPDATE shares SET expires=unixepoch()').run();
  const expired = await shares();
  await status(owner, { active: false });
  assert.deepEqual(await shares(), expired);
  saved(await manage('PUT', example), 'required');
  assert.equal((await manage('DELETE')).status, 204);
  await status(owner, { active: false });
  assert.deepEqual(await shares(), []);
});

test('share status enforces management authentication, origin and method checks', async t => {
  const { db, send, owner, manage } = await setup(t);
  saved(await manage('PUT', example), 'required');
  const headers = auth(owner);
  const before = await db.prepare('SELECT * FROM shares').first();
  challenge(await send('/share/status'));
  challenge(await send('/share/status', { headers: auth('invalid') }));
  const from = origin => send('/share/status', { headers: { ...headers, origin } });
  assert.equal((await from(origin)).status, 200);
  assert.equal((await from('https://agent.example.com')).status, 403);
  for (const method of ['HEAD', 'POST', 'PUT', 'DELETE', 'PATCH', 'OPTIONS']) {
    assert.equal((await send('/share/status', { method, headers })).status, 405, method);
  }
  assert.deepEqual(await db.prepare('SELECT * FROM shares').first(), before);
});

test('app → consent → read-only OAuth client → update → revoke', async t => {
  const { mf, db, send, owner, manage } = await setup(t);
  challenge(await send('/mcp'));
  challenge(await send('/share', { method: 'DELETE' }));
  const resource = await (await send('/.well-known/oauth-protected-resource/mcp')).json();
  assert.equal(resource.resource, origin + '/mcp');
  assert.equal(resource.resource_name, 'More Better Gakujo');
  const metadata = await (await send('/.well-known/oauth-authorization-server')).json();
  assert.equal(metadata.registration_endpoint, origin + '/register');
  assert.ok(metadata.code_challenge_methods_supported.includes('S256'));
  assert.ok(metadata.token_endpoint_auth_methods_supported.includes('none'));
  assert.ok(metadata.scopes_supported.includes('agenda:read'));
  assert.ok(metadata.scopes_supported.includes('offline_access'));
  assert.equal(metadata.client_id_metadata_document_supported, true);
  challenge(await send('/mcp/agenda'));
  const api = await (await send('/openapi.json')).json();
  assert.deepEqual(Object.keys(api.paths), ['/mcp/agenda']);
  assert.equal((await manage('PUT', { ...example, cookie: 'not-shared' })).status, 400);
  const expires = saved(await manage('PUT', example), 'required');
  assert.equal(await db.prepare('SELECT expires FROM shares').first('expires'), expires);
  const issueToken = async () => (await (await send('/share/token', {
    method: 'POST', headers: auth(owner),
  })).json()).token;
  const previous = await issueToken();
  const personal = await issueToken();
  const getWith = key => send('/mcp/agenda', { headers: auth(key) });
  assert.equal((await getWith(owner)).status, 401);
  assert.equal((await getWith(previous)).status, 401);
  challenge(await manage('DELETE', undefined, personal));
  challenge(await send('/share/status', { headers: auth(personal) }));
  assert.deepEqual(await (await getWith(personal)).json(), example);
  const legacy = await send('/mcp', {
    method: 'POST', headers: { ...json, ...auth(personal), Accept: 'application/json, text/event-stream' },
    body: JSON.stringify({
      jsonrpc: '2.0', id: 1, method: 'initialize',
      params: { protocolVersion: '2025-06-18', capabilities: {}, clientInfo: { name: 'test', version: '1' } },
    }),
  });
  assert.equal(legacy.status, 200);
  assert.match(await legacy.text(), /"protocolVersion":"2025-06-18"/);
  assert.equal((await manage('POST', undefined, secret())).status, 404);
  const pair = async () => (await (await manage('POST')).json()).code;
  const code = await pair();
  const { login, exchange, refresh } = await oauthClient(send);
  assert.equal((await send('/authorize', { method: 'POST', headers: { origin: 'null' } })).status, 403);
  assert.equal((await send('/authorize', { method: 'POST', headers: { origin: 'https://agent.example.com' } })).status, 403);
  const denied = await login('', true, 'deny');
  assert.equal(denied.status, 303);
  assert.equal(new URL(denied.headers.get('location')).searchParams.get('error'), 'access_denied');
  assert.equal((await login(code, false)).status, 400);
  const accepted = await login(code);
  assert.equal(accepted.status, 303);
  assert.equal((await login(code)).status, 400);
  const tokenResponse = await exchange(accepted);
  assert.equal(tokenResponse.status, 200);
  const { access_token: token, refresh_token } = await tokenResponse.json();
  assert.ok(token && refresh_token);
  const headers = auth(token);
  challenge(await send('/share/status', { headers }));
  const rest = query => send('/mcp/agenda' + query, { headers });
  assert.equal((await rest('?from=2026-02-30')).status, 400);
  assert.equal((await rest('?from=2026-12-24&to=2026-12-23')).status, 400);
  assert.deepEqual(await (await rest('?to=2026-12-22')).json(), { ...example, assignments: [] });
  const agent = new Client({ name: 'test', version: '1.0.0' });
  const transport = new StreamableHTTPClientTransport(new URL(origin + '/mcp'), {
    requestInit: { headers }, fetch: (url, init) => mf.dispatchFetch(String(url), init),
  });
  await agent.connect(transport);
  const { tools } = await agent.listTools();
  assert.equal(tools.length, 1);
  assert.equal(tools[0].annotations.readOnlyHint, true);
  const result = await agent.callTool({ name: tools[0].name, arguments: { from: '2026-12-23' } });
  assert.deepEqual(result.structuredContent, { ...example, classes: [] });
  await agent.close();
  const changed = { ...example, assignments: null };
  saved(await manage('PUT', changed), 'unchanged');
  assert.equal((await manage('PUT', example, secret())).status, 204);
  assert.deepEqual(await (await rest('')).json(), changed);
  assert.deepEqual(await (await getWith(personal)).json(), changed);
  const renewed = await refresh(refresh_token);
  assert.equal(renewed.status, 200);
  const rotated = await renewed.json();
  assert.ok(rotated.refresh_token && rotated.refresh_token !== refresh_token);
  assert.deepEqual(await (await getWith(rotated.access_token)).json(), changed);
  const kv = await mf.getKVNamespace('OAUTH_KV');
  assert.equal((await kv.list({ prefix: 'grant:' })).keys.length, 1);
  assert.equal((await kv.list({ prefix: 'token:' })).keys.length, 2);
  assert.equal((await manage('DELETE')).status, 204);
  assert.equal((await kv.list({ prefix: 'grant:' })).keys.length, 0);
  assert.equal((await kv.list({ prefix: 'token:' })).keys.length, 0);
  await invalidGrant(await refresh(rotated.refresh_token));
  challenge(await rest(''));
  assert.equal((await getWith(personal)).status, 401);
  saved(await manage('PUT', example), 'required');
  await invalidGrant(await refresh(refresh_token));
  assert.equal((await rest('')).status, 401);
  const timedOut = await pair();
  await db.prepare('UPDATE shares SET pairing_expires=0').run();
  assert.equal((await login(timedOut)).status, 400);
  const expiredToken = await issueToken();
  await db.prepare('UPDATE shares SET token_expires=0').run();
  assert.equal((await getWith(expiredToken)).status, 401);
  const expired = await issueToken();
  const unused = await pair();
  await db.prepare('UPDATE shares SET expires=0').run();
  assert.equal((await getWith(expired)).status, 401);
  assert.equal((await login(unused)).status, 400);
  saved(await manage('PUT', changed), 'required');
  assert.equal((await getWith(expired)).status, 401);
  await (await mf.getWorker()).scheduled({ cron: '15 * * * *' });
  assert.equal(await db.prepare('SELECT count(*) AS n FROM shares').first('n'), 1);
  assert.deepEqual(await (await getWith(await issueToken())).json(), changed);
});

async function readers({ mf, send, owner }, credential) {
  const token = credential ?? (await (await send('/share/token', { method: 'POST', headers: auth(owner) })).json()).token;
  const headers = auth(token);
  const rest = query => send('/mcp/agenda' + query, { headers });
  const agent = new Client({ name: 'test', version: '1.0.0' });
  await agent.connect(new StreamableHTTPClientTransport(new URL(origin + '/mcp'), {
    requestInit: { headers }, fetch: (url, init) => mf.dispatchFetch(String(url), init),
  }));
  const call = args => agent.callTool({ name: 'get_gakujo_agenda', arguments: args });
  const read = async args => (await call(args)).structuredContent;
  const check = async (args, expected) => {
    const result = await call(args);
    assert.deepEqual(result.structuredContent, expected);
    assert.deepEqual(JSON.parse(result.content[0].text), expected);
    assert.deepEqual(await (await rest('?' + new URLSearchParams(args))).json(), expected);
  };
  return { rest, agent, call, read, check };
}

test('one OAuth client reads only the paired device across users, refresh, updates and removal', async t => {
  const app = await managed(t);
  const { call, mode, invite, join, send, issue, manage, read, db } = app;
  assert.equal((await mode('multi')).status, 204);
  const member = await invite('甲', 2 * 1024 * 1024);
  const client = await oauthClient(send);
  const all = { includeContent: true, includeAttachments: true };
  const data = (label, count = 1) => {
    const text = { contentStatus: 'available', content: label + '本文' };
    const file = { format: 'txt', title: label, content: label + '添付' };
    return {
      capturedAt: example.capturedAt,
      classes: [{ ...example.classes[0], title: label }],
      assignments: [{ ...example.assignments[0], ...text, title: label }],
      registrations: [{ ...study, title: label }], registrationsComplete: true,
      creditBalances: [{ category: label, earned: '2' }], creditBalancesComplete: true,
      readMessages: [{ ...text, title: label, attachments: [file] }], readComplete: true,
      unreadMessages: Array.from({ length: count }, (_, i) => ({
        ...text, title: label + i, content: label + 'x'.repeat(9800) + i,
      })), unreadComplete: true, documents: [file],
    };
  };
  const enroll = async (code, snapshot) => {
    const owner = secret();
    assert.equal((await join(code, owner)).status, 204);
    saved(await manage('PUT', snapshot, owner), 'required');
    const pairing = await (await manage('POST', undefined, owner)).json();
    const consent = await client.login(pairing.code);
    const tokens = await (await client.exchange(consent)).json();
    assert.ok(tokens.access_token && tokens.refresh_token);
    return { owner, snapshot, tokens, direct: await issue(owner) };
  };
  const a = await enroll(member.code, data('甲', 55));
  const b = await enroll((await invite('乙')).code, data('乙'));
  const extra = await (await call('/admin/users/' + member.id + '/invite', 'POST')).json();
  const c = await enroll(extra.code, data('丙'));
  assert.ok(await db.prepare('SELECT 1 FROM share_parts').first());
  const check = async (token, snapshot, other) => {
    assert.ok(token);
    const { agent, check } = await readers(app, token);
    try {
      await check(all, snapshot);
      const { capturedAt, readMessages, readComplete } = snapshot;
      await check({ ...all, message: 'read:1' }, { capturedAt, readMessages, readComplete });
      await check({ ...all, message: 'read:1', query: other }, { capturedAt, readMessages: [], readComplete });
    } finally {
      await agent.close();
    }
  };
  const devices = [a, b, c];
  await Promise.all(devices.map(async (device, i) => {
    const { owner, snapshot, direct, tokens } = device;
    const other = devices[(i + 1) % devices.length].snapshot.classes[0].title;
    challenge(await read(owner));
    challenge(await manage('POST', undefined, tokens.access_token));
    challenge(await manage('POST', undefined, direct));
    await check(tokens.access_token, snapshot, other);
    const refreshed = await client.refresh(tokens.refresh_token);
    assert.equal(refreshed.status, 200);
    device.tokens = await refreshed.json();
    await check(device.tokens.access_token, snapshot, other);
    await check(direct, snapshot, other);
  }));
  const list = async device => (await (await call('/share/connections', 'GET', undefined, device.owner)).json()).connections;
  const connection = (await list(a)).find(item => item.type === 'oauth');
  const before = await list(b);
  assert.equal(before.length, 2);
  assert.ok(before.every(item => item.id !== connection.id));
  const remove = device => call('/share/connections/' + connection.id, 'DELETE', undefined, device.owner);
  assert.equal((await remove(b)).status, 204);
  const updated = data('更新');
  saved(await manage('PUT', updated, a.owner), 'unchanged');
  await check(a.tokens.access_token, updated, '乙');
  const replacement = await issue(a.owner);
  challenge(await read(a.direct));
  assert.equal((await remove(a)).status, 204);
  challenge(await read(a.tokens.access_token));
  await invalidGrant(await client.refresh(a.tokens.refresh_token));
  await check(replacement, updated, '乙');
  assert.equal((await manage('DELETE', undefined, a.owner)).status, 204);
  challenge(await read(replacement));
  assert.deepEqual(await list(b), before);
  for (const device of [b, c]) {
    await check(device.tokens.access_token, device.snapshot, '更新');
    await check(device.direct, device.snapshot, '更新');
  }
});

test('extended snapshot is opt-in, filters report content by deadline and clears it on update', async t => {
  const app = await setup(t);
  const { manage } = app;
  const report = { ...example.assignments[0], courseCode: 'A123', opensAt: example.classes[0].start,
    contentStatus: 'available', content: '課題\n<例>😀' };
  const extended = {
    ...example,
    classes: [{ ...example.classes[0], courseCode: 'A123', period: '1', teacher: '担当者' }],
    changes: [{ date: '2026-12-22', title: '情報科学', kind: '教室変更', courseCode: 'A123', period: '1', room: '101' }],
    academicDates: [{ date: '2026-12-25', title: '休業日' }],
    assignments: [report, { ...example.assignments[0], title: '課題2', contentStatus: 'not_captured' }],
    unreadMessages: [{ title: '資料公開', postedOn: '2026-12-23' }, { title: '日付不明' }],
    unreadComplete: false,
  };
  for (const patch of [{ answer: 'secret' }, { url: 'secret' }, { content: 'a\u0000' },
    { kind: '小テスト' }, { content: ' \n' }, { contentStatus: undefined },
    { content: 'a\r' }, { content: '😀'.repeat(5000) + 'a' }, { contentStatus: 'not_captured' }]) {
    assert.equal((await manage('PUT', { ...example, assignments: [{ ...report, ...patch }] })).status, 400);
  }
  saved(await manage('PUT', { ...example, assignments: [{ ...report, content: '😀'.repeat(5000) }] }), 'required');
  saved(await manage('PUT', extended), 'unchanged');
  const { rest, agent, read } = await readers(app);
  for (const value of ['yes', '1', '', 'TRUE']) {
    const response = await rest('?includeContent=' + value);
    assert.equal(response.status, 400);
    assert.deepEqual(await response.json(), { error: 'invalid_include_content' });
  }
  assert.equal((await (await rest('?includeContent=false')).json()).assignments[0].content, undefined);
  assert.equal((await (await rest('')).json()).assignments[0].content, undefined);
  assert.deepEqual(await (await rest('?includeContent=true')).json(), extended);
  const [tool] = (await agent.listTools()).tools;
  assert.equal(tool.inputSchema.properties.includeContent.type, 'boolean');
  assert.equal((await read({})).assignments[0].content, undefined);
  assert.deepEqual(await read({ includeContent: true, from: '2026-12-23', to: '2026-12-23' }), {
    ...extended, classes: [], changes: [], academicDates: [],
    unreadMessages: [{ ...extended.unreadMessages[0], message: 'unread:1' }],
  });
  assert.deepEqual((await read({ includeContent: true, to: '2026-12-22' })).assignments, []);
  saved(await manage('PUT', example), 'unchanged');
  assert.deepEqual(await read({ includeContent: true }), example);
  assert.deepEqual(await (await rest('?includeContent=true')).json(), example);
  await agent.close();
  const empty = { ...example, classes: null, assignments: null, unreadMessages: [], unreadComplete: true };
  saved(await manage('PUT', empty), 'unchanged');
  assert.deepEqual(await (await rest('')).json(), empty);
});

test('read messages and registrations can be shared alone and disappear when deselected', async t => {
  const app = await setup(t);
  const { manage } = app;
  const none = { capturedAt: example.capturedAt, classes: null, assignments: null };
  assert.equal((await manage('PUT', none)).status, 400);
  const readOnly = { ...none, readMessages: Array(60).fill(message), readComplete: false };
  saved(await manage('PUT', readOnly), 'required');
  const { rest, agent, read } = await readers(app);
  for (const data of [
    readOnly,
    { ...none, registrations: Array(200).fill(registration), registrationsComplete: true },
    { ...none, readMessages: [], readComplete: true, registrations: [], registrationsComplete: false },
    { ...example, classes: [], term: { start: term.start, end: term.end } },
    example,
  ]) {
    if (data !== readOnly) saved(await manage('PUT', data), 'unchanged');
    assert.deepEqual(await read({}), data);
    assert.deepEqual(await (await rest('')).json(), data);
  }
  await agent.close();
});

test('MCP and REST return selected study fields by default and keep calendar terms when filtering', async t => {
  const app = await setup(t);
  const { capturedAt } = example;
  const base = { capturedAt, classes: null, assignments: null };
  const balances = { creditBalances, creditBalancesComplete: false };
  const unknown = { ...registration, semesters: [], syllabus: {} };
  const data = {
    ...base, ...balances, annualCalendar, registrations: [study, unknown], registrationsComplete: false,
    readMessages: [message], readComplete: true,
  };
  saved(await app.manage('PUT', data), 'required');
  const { agent, check } = await readers(app);
  await check({}, data);
  await check({ message: 'read:1' }, { capturedAt, readMessages: [message], readComplete: true });
  await check({ message: 'unread:1' }, { capturedAt });
  const empty = { ...data, creditBalances: [], registrations: [], readMessages: [] };
  await check({ query: 'da201' }, { ...empty, registrations: [study] });
  await check({ query: '情報' }, { ...empty, registrations: data.registrations });
  await check({ query: '夜間' }, { ...empty, creditBalances: [creditBalances[1]] });
  for (const query of ['信号処理', '試験', '10.25', 'ターム', 'syllabus']) await check({ query }, empty);
  const terms = annualCalendar.terms.map(row => ({ ...row, noClassDates: [], swaps: [] }));
  const dates = { ...data, readMessages: [], annualCalendar: { ...annualCalendar, terms } };
  await check({ from: '2028-01-01' }, dates);
  terms[3].noClassDates = ['2027-01-06'];
  terms[3].swaps = [annualCalendar.terms[3].swaps[1]];
  const range = { from: '2027-01-06', to: '2027-01-14' };
  await check(range, dates);
  await check({ ...range, query: 'da201' }, { ...dates, creditBalances: [], registrations: [study] });
  await check({}, data);

  const compound = {
    ...base, creditBalancesComplete: false,
    creditBalances: ['教養/外国語', '専門 / 基礎（昼間）'].map(category => ({ category, earned: '2.0' })),
  };
  saved(await app.manage('PUT', compound), 'unchanged');
  await check({}, compound);
  await check({ query: '外国語' }, { ...compound, creditBalances: [compound.creditBalances[0]] });

  for (const update of [
    { ...base, registrations: [registration], registrationsComplete: true },
    { ...base, ...balances }, { ...base, creditBalances: [], creditBalancesComplete: true },
    { ...base, annualCalendar: { ...annualCalendar, source: 'bundled' } }, example,
  ]) {
    saved(await app.manage('PUT', update), 'unchanged');
    await check({}, update);
    assert.deepEqual(JSON.parse(await app.db.prepare('SELECT snapshot FROM shares').first('snapshot')), update);
  }
  await agent.close();
});

test('MCP and OpenAPI explain study data, incomplete results and the four-term calendar', async t => {
  const app = await setup(t);
  saved(await app.manage('PUT', example), 'required');
  const { agent } = await readers(app);
  const [tool] = (await agent.listTools()).tools;
  const api = await (await app.send('/openapi.json')).json();
  const get = api.paths['/mcp/agenda'].get;
  const response = get.responses[200].content['application/json'].schema;
  const scopes = api.components.securitySchemes.oauth.flows.authorizationCode.scopes;
  assert.match(scopes['agenda:read'], /曜日・時限.*シラバス.*公式URL.*修得単位.*年間学年暦/);
  assert.match(tool.title, /年間学年暦/);
  assert.match(get.responses[200].description, /年間学年暦/);
  for (const description of [tool.description, get.description]) {
    assert.match(description, /semesters.*第1学期・第2学期.*meetings.*月曜=1.*空.*不明.*空き/);
    assert.match(description, /不許可.*コマなし.*semesters.*空.*完全取得.*時間割の空きとは断定できない/);
    assert.match(description, /syllabus.*未収録.*収録内容なし.*syllabusUrl.*不許可/);
    assert.match(description, /2026年度以外.*syllabus.*syllabusUrl.*省略/);
    assert.match(description, /creditBalances.*区分名.*昼間.*夜間.*creditBalancesComplete/);
    assert.match(description, /年間学年暦.*annualCalendar.*4ターム.*授業のない日（noClassDates）.*swaps/);
    assert.doesNotMatch(description, /年間授業暦|休業日|前期|後期/);
  }
  for (const query of [tool.inputSchema.properties.query, get.parameters.find(p => p.name === 'query').schema]) {
    assert.match(query.description, /修得単位の区分名/);
  }
  const fields = response.properties;
  const row = fields.registrations.items;
  assert.deepEqual(row.required, ['courseCode', 'title', 'status']);
  assert.deepEqual(row.dependentRequired.syllabusUrl, ['year']);
  assert.equal(row.then.properties.semesters.items.properties.meetings.maxItems, 0);
  const { semesters, syllabus, syllabusUrl: link } = row.properties;
  assert.equal(semesters.maxItems, 2);
  assert.match(semesters.description, /不許可.*コマなし.*時間割の空き/);
  assert.equal(semesters.items.properties.meetings.uniqueItems, true);
  assert.equal(semesters.items.properties.meetings.items.additionalProperties, false);
  assert.equal(syllabus.additionalProperties, false);
  assert.deepEqual(['keywords', 'topics', 'weights', 'methods'].map(key => syllabus.properties[key].maxItems), [5, 2, 5, 1]);
  assert.match(syllabusUrl, new RegExp(link.pattern));
  assert.doesNotMatch(syllabusUrl + '?x', new RegExp(link.pattern));
  assert.deepEqual(response.dependentRequired.creditBalances, ['creditBalancesComplete']);
  assert.deepEqual(response.dependentRequired.creditBalancesComplete, ['creditBalances']);
  assert.equal(fields.creditBalances.maxItems, 200);
  assert.equal(fields.creditBalances.items.properties.category.maxLength, 140);
  assert.equal(fields.creditBalancesComplete.type, 'boolean');
  const { terms, source } = fields.annualCalendar.properties;
  assert.match(terms.description, /授業のない日/);
  assert.deepEqual(source.enum, ['published', 'bundled']);
  assert.equal(terms.minItems, 4);
  assert.equal(terms.maxItems, 4);
  assert.equal(terms.items.properties.noClassDates.items.format, 'date');
  assert.equal(terms.items.properties.swaps.items.properties.weekday.maximum, 7);
  await agent.close();
});

test('denied courses can be complete without meetings or a known semester in MCP and REST', async t => {
  const app = await setup(t);
  const denied = { ...registration, status: '不許可', semesters: [{ semester: 1, meetings: [] }] };
  const unknown = { ...denied, courseCode: 'CS102', semesters: [] };
  const complete = { ...example, registrations: [study, denied, unknown], registrationsComplete: true };
  saved(await app.manage('PUT', complete), 'required');
  const { agent, check } = await readers(app);
  await check({}, complete);
  for (const rows of [
    [unknown, { ...study, semesters: [] }],
    [denied, { ...study, semesters: denied.semesters }],
    [{ ...denied, status: '申請中' }], [{ ...denied, status: '要確認' }],
    [{ ...denied, syllabus: {} }],
    [{ ...denied, semesters: study.semesters }],
  ]) {
    assert.equal((await app.manage('PUT', { ...complete, registrations: rows })).status, 400);
  }
  await check({}, complete);
  await agent.close();
});

test('semester meetings, syllabus summaries and links are strict and scoped to one registration', async t => {
  const app = await setup(t);
  const share = (registrations, registrationsComplete) => ({ ...example, registrations, registrationsComplete });
  const meetings = Array.from({ length: 49 }, (_, i) => ({ day: 1 + Math.floor(i / 7), period: i % 7 + 1 }));
  const link = syllabusUrl.replace('/08/08_', '/A9/A9_').replace('ja_JP', 'en_US');
  const weight = { label: '試験', percent: '100%' };
  const max = {
    ...registration, semesters: [{ semester: 1, meetings }],
    syllabus: { ...study.syllabus, keywords: Array(5).fill('😀'.repeat(300)), weights: Array(5).fill(weight) },
  };
  const full = share([max, { ...registration, courseCode: study.courseCode, syllabusUrl: link }], true);
  saved(await app.manage('PUT', full), 'required');
  const { agent, check } = await readers(app);
  await check({}, full);
  const partial = share([
    { ...registration, semesters: [{ semester: 2, meetings: [] }] },
    { ...registration, status: '不許可', semesters: [] }, { ...registration, syllabus: { weights: [weight] } },
  ], false);
  saved(await app.manage('PUT', partial), 'unchanged');
  await check({}, partial);

  const reject = async (patch, complete = false) => {
    const res = await app.manage('PUT', share([{ ...study, ...patch }], complete), secret());
    assert.equal(res.status, 400, JSON.stringify(patch));
  };
  for (const semesters of [[], [{ semester: 1, meetings: [] }]]) await reject({ semesters }, true);
  const first = study.semesters[0];
  for (const semesters of [
    null, first, [...study.semesters, first], [first, { semester: 1, meetings: [] }],
    [{ meetings }], [{ semester: 1 }], [{ ...first, url: 'private' }],
    ...[0, 3, '1', 1.5].map(semester => [{ ...first, semester }]),
    [{ semester: 1, meetings: [meetings[0], meetings[0]] }],
  ]) await reject({ semesters });
  for (const patch of [
    { room: 'private' }, { day: undefined }, { period: undefined },
    ...[0, 8, '2', 1.5].flatMap(value => [{ day: value }, { period: value }]),
  ]) await reject({ semesters: [{ semester: 1, meetings: [{ ...meetings[0], ...patch }] }] });
  for (const syllabus of [
    null, [], { teacher: 'private' }, { grade: 'A' }, { url: 'private' },
    { keywords: Array(6).fill('a') }, { topics: Array(3).fill('a') }, { methods: ['a', 'b'] },
    { weights: Array(6).fill(weight) }, { weights: [{ ...weight, score: 100 }] }, { weights: [{ label: '試験' }] },
    ...[100, '60', '50％', '-1%', '100.01%', '101%', '1e1%', '1%\n'].map(percent => ({ weights: [{ ...weight, percent }] })),
    ...['　', 1, null, 'x\n', 'x\u009f', 'あ'.repeat(301), '氏名：非公開', '成績：A',
      'https://internal.example/link', '/campusweb/campussquare.do']
      .flatMap(value => [{ topics: [value] }, { weights: [{ ...weight, label: value }] }]),
  ]) await reject({ syllabus });
  for (const patch of [
    { year: undefined }, { year: '2025' }, { courseCode: '260DA202' },
    { status: '不許可', syllabusUrl: undefined }, { status: '不許可', syllabus: undefined },
    { status: '履修不許可', syllabus: {}, syllabusUrl: undefined },
    { grade: 'A' }, { studentName: 'private' },
  ]) await reject(patch);
  for (const url of [
    '', null, 1, 'https://gakujo.example/campusweb/', syllabusUrl.replace('https:', 'http:'),
    syllabusUrl.replace('.jp/', '.jp.evil.example/'), syllabusUrl.replace('.jp/', '.jp:443/'),
    syllabusUrl.replace('://', '://user@'), syllabusUrl.replace('/08/', '/09/'),
    ...['a1', 'ABC', '8', '..'].map(code => syllabusUrl.replace('/08/08_', '/' + code + '/' + code + '_')),
    syllabusUrl.replace('/08/', '/x/../08/'), syllabusUrl.replace('ja_JP', 'ja'),
    ...['?query=1', '#anchor', '/', '\n'].map(suffix => syllabusUrl + suffix),
  ]) await reject({ syllabusUrl: url });
  await agent.close();
});

test('credit totals and annual calendar reject extra fields, unpaired totals and out-of-term days', async t => {
  const { manage } = await setup(t);
  const balances = { creditBalances, creditBalancesComplete: true };
  const row = { category: '区'.repeat(140), earned: '999.99' };
  saved(await manage('PUT', { ...example, ...balances, creditBalances: Array(200).fill(row) }), 'required');
  const reject = async patch => {
    const res = await manage('PUT', { ...example, ...patch }, secret());
    assert.equal(res.status, 400, JSON.stringify(patch));
  };
  for (const patch of [
    { creditBalances }, { creditBalancesComplete: false }, { ...balances, creditBalancesComplete: 1 },
    { ...balances, creditBalances: null }, { ...balances, creditBalances: Array(201).fill(row) },
  ]) await reject(patch);
  for (const patch of [
    { grade: 'A' }, { studentName: 'private' }, { courseCode: 'CS101' }, { url: 'private' },
    ...[undefined, 1, ' ', '区\n', '氏名：非公開', row.category + '字', '教養//外国語', '教養 / / 外国語',
      '教養／ ／外国語', '/教養', '教養 /（夜間）', '/campusweb/info'].map(category => ({ category })),
    ...[undefined, 1, '', '-1', '1000', '２', '1.', '.5', '1.234', '1e1', '2単位', '3\n'].map(earned => ({ earned })),
  ]) await reject({ ...balances, creditBalances: [{ ...row, ...patch }] });
  const { terms } = annualCalendar;
  for (const patch of [
    { year: '2026' }, { year: 2026.5 }, { year: 0 }, { source: 'private' }, { source: undefined },
    { year: 2025 }, { terms: [...terms.slice(0, 3), { ...terms[3], end: '2027-04-01' }] },
    { sourceUrl: 'private' }, { terms: terms.slice(0, 3) }, { terms: [...terms, terms[3]] },
    { terms: terms.toReversed() }, { terms: [terms[0], terms[0], ...terms.slice(2)] },
  ]) await reject({ annualCalendar: { ...annualCalendar, ...patch } });
  const swap = { date: terms[0].end, weekday: 3 };
  for (const patch of [
    { name: ' ' }, { url: 'private' }, { start: '2026-02-30' }, { end: '2026-04-07', noClassDates: [] },
    { start: '2026-03-31' }, { end: terms[1].start },
    { noClassDates: undefined }, { swaps: undefined }, { swaps: [{ ...swap, id: 1 }] },
    ...['2026-04-07', '2026-06-09', '2026-04-31', '2026-05-01T00:00:00+09:00']
      .flatMap(date => [{ noClassDates: [date] }, { swaps: [{ ...swap, date }] }]),
    ...[0, 8, 1.5, '1', undefined].map(weekday => ({ swaps: [{ ...swap, weekday }] })),
  ]) await reject({ annualCalendar: { ...annualCalendar, terms: [{ ...terms[0], ...patch }, ...terms.slice(1)] } });
});

test('new sections reject missing pairs, extra fields, invalid dates, types and excess rows', async t => {
  const { manage } = await setup(t);
  for (const patch of [
    { readMessages: [] }, { readComplete: false }, { readMessages: [], readComplete: 0 },
    { readMessages: [...Array(60).fill(message), { title: '' }], readComplete: true },
    { unreadMessages: [{ ...message, genre: 1 }], unreadComplete: true },
    { registrations: [] }, { registrationsComplete: true }, { registrations: [], registrationsComplete: 'true' },
    { registrations: Array(201).fill(registration), registrationsComplete: false },
    { classes: null, term },
    ...[{ start: '2026-02-30' }, { end: term.start, start: term.end }, { end: undefined },
      { name: 1 }, { url: 'private' }].map(row => ({ term: { ...term, ...row } })),
    ...[{ title: undefined }, { title: '' }, { title: 'a'.repeat(301) }, { postedOn: '2026-02-30' },
      { genre: 1 }, { content: 'private' }, { url: 'private' }]
      .map(row => ({ readMessages: [{ ...message, ...row }], readComplete: true })),
    ...[{ courseCode: undefined }, { title: '' }, { title: '　' }, { status: false }, { credits: 2 },
      { year: 2026 }, { content: 'private' }, { url: 'private' }]
      .map(row => ({ registrations: [{ ...registration, ...row }], registrationsComplete: true })),
  ]) {
    assert.equal((await manage('PUT', { ...example, ...patch }, secret())).status, 400, JSON.stringify(patch));
  }
});

test('JST intervals retain their OpenAPI date-time format and never run backwards', async t => {
  const app = await setup(t);
  const day = '2028-02-29';
  const start = day + 'T00:00:00+09:00';
  const end = day + 'T23:59:59+09:00';
  const lesson = { ...example.classes[0], start, end };
  const report = { ...example.assignments[0], opensAt: start, due: end };
  const data = { ...example, classes: [lesson], assignments: [report] };
  saved(await app.manage('PUT', data), 'required');
  const { agent, check, rest, call } = await readers(app);
  await check({ from: day, to: day }, data);
  for (const args of [{ from: '2027-02-29' }, { to: '2100-02-29' }, { from: '2028-03-01', to: day }]) {
    const response = await rest('?' + new URLSearchParams(args));
    assert.equal(response.status, 400);
    assert.deepEqual(await response.json(), { error: 'invalid_date_range' });
    assert.equal((await call(args)).isError, true);
  }
  const api = await (await app.send('/openapi.json')).json();
  const get = api.paths['/mcp/agenda'].get;
  const [tool] = (await agent.listTools()).tools;
  for (const name of ['from', 'to']) {
    const schema = get.parameters.find(p => p.name === name).schema;
    assert.deepEqual(schema, tool.inputSchema.properties[name]);
    assert.match(day, new RegExp(schema.pattern));
    assert.doesNotMatch('2100-02-29', new RegExp(schema.pattern));
  }
  assert.match(get.responses[400].description, /同じ引数/);
  const fields = get.responses[200].content['application/json'].schema.properties;
  const row = field => field.anyOf.find(s => s.type === 'array').items.properties;
  const classes = row(fields.classes), assignments = row(fields.assignments);
  for (const field of [fields.capturedAt, classes.start, classes.end, assignments.opensAt, assignments.due]) {
    assert.equal(field.format, 'date-time');
    const matches = value => field.allOf.every(({ pattern }) => new RegExp(pattern).test(value));
    assert.ok(matches(start));
    assert.ok(!matches(start.replace('+09:00', 'Z')));
  }
  const fraction = digits => start.replace('+', '.' + digits + '+');
  for (const patch of [
    { capturedAt: start.replace('+09:00', 'Z') }, { capturedAt: start.replace(day, '2027-02-29') },
    { classes: [{ ...lesson, end: start.replace(day, '2028-02-28') }] },
    { classes: [{ ...lesson, start: fraction('1001'), end: fraction('1') }] },
    { assignments: [{ ...report, opensAt: end, due: start }] },
  ]) {
    assert.equal((await app.manage('PUT', { ...data, ...patch })).status, 400, JSON.stringify(patch));
  }
  await check({}, data);
  const same = { ...data, assignments: [{ ...report, opensAt: fraction('000'), due: start }] };
  saved(await app.manage('PUT', same), 'unchanged');
  await check({}, same);
  await agent.close();
});

test('REST rejects conflicting scalar filters and flags before returning message content', async t => {
  const app = await setup(t);
  const row = { ...message, contentStatus: 'available', content: '本文', attachments: [extract] };
  const data = { ...example, readMessages: [...Array(60).fill({ title: '別件' }), row], readComplete: true };
  saved(await app.manage('PUT', data), 'required');
  const { agent, rest, check } = await readers(app);
  const args = { from: message.postedOn, to: message.postedOn, query: 'abc', message: 'read:61',
    includeContent: true, includeAttachments: true };
  const expected = { capturedAt: example.capturedAt, readMessages: [row], readComplete: true };
  await check(args, expected);
  const params = new URLSearchParams(args);
  for (const extra of ['from=2026-02-30', 'to=2026-12-22', 'query=xyz', 'message=read:1',
    'includeContent=false', 'includeAttachments=false']) {
    for (const query of [extra + '&' + params, params + '&' + extra]) {
      const response = await rest('?' + query);
      assert.equal(response.status, 400, extra);
      assert.deepEqual(await response.json(), { error: 'conflicting_parameter' });
    }
  }
  assert.deepEqual(await (await rest('?' + params + '&message=read:61')).json(), expected);
  const typo = await rest('?includeAttachment=true');
  assert.equal(typo.status, 400);
  assert.deepEqual(await typo.json(), { error: 'invalid_parameter' });
  await agent.close();
});

test('MCP and REST combine date and title, course or code filters while preserving share metadata', async t => {
  const app = await setup(t);
  const { send, manage } = app;
  const { courseCode } = registration;
  const data = {
    ...example, term,
    classes: [{ ...example.classes[0], courseCode, teacher: 'Hidden' }],
    changes: [{ date: '2026-12-22', title: '情報科学', kind: '休講', courseCode, period: '1', room: '101' }],
    academicDates: [{ date: '2026-12-23', title: 'ABC休業日' }],
    assignments: [{ ...example.assignments[0], courseCode, contentStatus: 'available', content: 'Hidden' }],
    unreadMessages: [{ title: 'ABC行事', postedOn: '2026-12-22' }, { title: 'ABC予定' }], unreadComplete: false,
    readMessages: [message, { title: 'ABC日付不明' }, { title: '別件', postedOn: message.postedOn }], readComplete: true,
    registrations: [registration, { title: '数学', courseCode: 'MA102', status: 'Hidden' }], registrationsComplete: false,
  };
  saved(await manage('PUT', data), 'required');
  const { rest, agent, call, check } = await readers(app);
  const api = await (await send('/openapi.json')).json();
  const get = api.paths['/mcp/agenda'].get;
  const fields = get.responses[200].content['application/json'].schema.properties;
  assert.ok(!('maxItems' in fields.readMessages));
  assert.ok(!('maxItems' in fields.unreadMessages));
  assert.equal(fields.registrations.maxItems, 200);
  assert.equal(fields.term.properties.start.format, 'date');
  const [tool] = (await agent.listTools()).tools;
  assert.match(tool.description, /未共有/);
  assert.match(tool.description, /部分取得/);
  for (const field of [tool.inputSchema.properties.query, get.parameters.find(p => p.name === 'query').schema]) {
    assert.equal(field.type, 'string');
    assert.equal(field.minLength, 1);
    assert.equal(field.maxLength, 100);
  }
  const empty = { ...data, classes: [], changes: [], assignments: [], academicDates: [],
    readMessages: [], unreadMessages: [], registrations: [] };
  const course = { ...data, registrations: [registration], academicDates: [], readMessages: [], unreadMessages: [] };
  await check({ query: 's10', includeContent: true }, course);
  await check({ query: '情報', includeContent: true }, course);
  await check({ query: '1', from: '2027-05-01' }, { ...empty, registrations: data.registrations });
  await check({ query: '課題' }, { ...empty, assignments: [{ ...example.assignments[0], courseCode, contentStatus: 'available' }] });
  await check({ query: 'aBc', from: message.postedOn, to: message.postedOn },
    { ...empty, academicDates: data.academicDates, readMessages: [{ ...message, message: 'read:1' }] });
  await check({ query: 'abc' }, { ...empty, academicDates: data.academicDates,
    unreadMessages: [{ ...data.unreadMessages[0], message: 'unread:1' }, { ...data.unreadMessages[1], message: 'unread:2' }],
    readMessages: [{ ...message, message: 'read:1' }, { ...data.readMessages[1], message: 'read:2' }] });
  await check({ query: 'hidden', includeContent: true }, empty);
  await check({ query: 'a'.repeat(100) }, empty);
  for (const query of ['', ' ', 'a'.repeat(101), 'a\n']) {
    assert.equal((await rest('?' + new URLSearchParams({ query }))).status, 400);
    assert.equal((await call({ query })).isError, true);
  }
  assert.equal((await call({ query: 42 })).isError, true);
  await agent.close();
});

test('MCP and REST return all shared messages and select beyond 60 across updates', async t => {
  const app = await setup(t);
  const { capturedAt } = example;
  const base = { capturedAt, classes: null, assignments: null, readComplete: true, unreadComplete: false };
  const legacy = { ...base, readMessages: [{ title: '旧形式' }], unreadMessages: [] };
  saved(await app.manage('PUT', legacy), 'required');
  const { agent, check } = await readers(app);
  await check({}, legacy);
  const header = { ...message, contentStatus: 'available' };
  for (const count of [61, 120, 501]) {
    const earlier = Array.from({ length: count - 1 }, (_, i) => ({ title: '連絡' + (i + 1) }));
    const rows = group => [...earlier, {
      ...header, content: group + count, attachments: [{ ...extract, content: group + '添付' + count }],
    }];
    const data = { ...base, readMessages: rows('read'), unreadMessages: rows('unread') };
    saved(await app.manage('PUT', data), 'unchanged');
    await check({}, { ...base, readMessages: [...earlier, header], unreadMessages: [...earlier, header] });
    await check({ query: 'abc', from: message.postedOn, to: message.postedOn }, {
      ...base, readMessages: [{ ...header, message: 'read:' + count }],
      unreadMessages: [{ ...header, message: 'unread:' + count }],
    });
    for (const group of ['read', 'unread']) {
      const key = group + 'Messages';
      const complete = group + 'Complete';
      const selected = { capturedAt, [complete]: data[complete] };
      const args = { message: group + ':' + count };
      const { content, attachments } = data[key].at(-1);
      await check(args, { ...selected, [key]: [header] });
      await check({ ...args, includeContent: true }, { ...selected, [key]: [{ ...header, content }] });
      await check({ ...args, includeAttachments: true }, { ...selected, [key]: [{ ...header, attachments }] });
      await check({ ...args, query: '連絡', includeContent: true }, { ...selected, [key]: [] });
    }
  }
  saved(await app.manage('PUT', legacy), 'unchanged');
  await check({ includeContent: true, includeAttachments: true }, legacy);
  await check({ message: 'read:501' }, { capturedAt, readMessages: [], readComplete: true });
  await check({ message: 'unread:501' }, { capturedAt, unreadMessages: [], unreadComplete: false });
  await agent.close();
});

test('filtered messages retain their original selectors for individual body lookups', async t => {
  const app = await setup(t);
  const { capturedAt } = example;
  const other = { title: '別件', postedOn: '2026-12-20' };
  const same = { ...message, contentStatus: 'available' };
  const data = {
    capturedAt, classes: null, assignments: null,
    readMessages: [other, { ...same, content: '既読の2件目' }, other, { ...same, content: '既読の4件目' }],
    readComplete: true,
    unreadMessages: [other, other, { ...same, content: '未読の3件目' }], unreadComplete: false,
  };
  saved(await app.manage('PUT', data), 'required');
  const { agent, read, rest } = await readers(app);
  const expected = {
    ...data,
    readMessages: [{ ...same, message: 'read:2' }, { ...same, message: 'read:4' }],
    unreadMessages: [{ ...same, message: 'unread:3' }],
  };
  const get = async args => (await rest('?' + new URLSearchParams(args))).json();
  for (const [protocol, fetchAgenda] of [['MCP', read], ['REST', get]]) {
    await t.test(protocol, async () => {
      const result = await fetchAgenda({ query: message.title });
      assert.deepEqual(result, expected);
      assert.deepEqual(await fetchAgenda({ from: message.postedOn, to: message.postedOn }), expected);
      for (const [row, index] of [[result.readMessages[0], 1], [result.readMessages[1], 3]]) {
        assert.deepEqual(await fetchAgenda({ message: row.message, includeContent: true }),
          { capturedAt, readMessages: [data.readMessages[index]], readComplete: true });
      }
      assert.deepEqual(await fetchAgenda({ message: result.unreadMessages[0].message, includeContent: true }),
        { capturedAt, unreadMessages: [data.unreadMessages[2]], unreadComplete: false });
    });
  }
  await agent.close();
});

test('MCP and REST share message details, opt in to all bodies and select before filtering', async t => {
  const app = await setup(t);
  const { manage, db } = app;
  const { capturedAt } = example;
  const report = { ...example.assignments[0], contentStatus: 'available' };
  const read = { ...message, course: 'Math', courseCode: 'MA101', period: '12/23〜1/8',
    sender: '事務室', attachmentCount: 0, contentStatus: 'available' };
  const unread = { ...read, title: '次回の講義', courseCode: 'MA102', attachmentCount: 999, opened: true };
  const old = { title: '従来の連絡' };
  const missing = { title: '別件', postedOn: '2026-12-22', contentStatus: 'not_captured' };
  const summary = {
    ...example, term, assignments: [report], registrations: [registration], registrationsComplete: true,
    unreadMessages: [old, unread], unreadComplete: false, readMessages: [read, missing], readComplete: true,
  };
  const full = {
    ...summary, assignments: [{ ...report, content: '課題の本文' }],
    unreadMessages: [old, { ...unread, content: '未読の本文\n😀' }],
    readMessages: [{ ...read, content: '既読の本文' }, missing],
  };
  saved(await manage('PUT', full), 'required');
  const { check, agent } = await readers(app);
  await check({}, summary);
  await check({ includeContent: false }, summary);
  await check({ includeContent: true }, full);
  const empty = { ...summary, classes: [], assignments: [], registrations: [], unreadMessages: [], readMessages: [] };
  for (const query of ['本文', '事務室']) await check({ query, includeContent: true }, empty);
  for (const query of ['mAtH', 'ma10']) {
    await check({ query }, { ...empty, unreadMessages: [{ ...unread, message: 'unread:2' }],
      readMessages: [{ ...read, message: 'read:1' }] });
  }

  const selectedRead = { capturedAt, readMessages: [read], readComplete: true };
  const selectedUnread = { capturedAt, unreadMessages: [unread], unreadComplete: false };
  const noMatch = { ...selectedUnread, unreadMessages: [] };
  await check({ message: 'read:1' }, selectedRead);
  await check({ message: 'read:1', includeContent: true }, { ...selectedRead, readMessages: [full.readMessages[0]] });
  await check({ message: 'read:2', includeContent: true }, { ...selectedRead, readMessages: [missing] });
  await check({ message: 'read:1', to: '2026-12-22' }, { ...selectedRead, readMessages: [] });
  await check({ message: 'unread:1' }, { ...selectedUnread, unreadMessages: [old] });
  await check({ message: 'unread:2', includeContent: false }, selectedUnread);
  await check({ message: 'unread:2', includeContent: true, query: 'ma102', from: message.postedOn, to: message.postedOn },
    { ...selectedUnread, unreadMessages: [full.unreadMessages[1]] });
  await check({ message: 'unread:1', query: 'math' }, noMatch);
  await check({ message: 'unread:1', from: message.postedOn }, noMatch);
  await check({ message: 'unread:3', includeContent: true }, noMatch);
  assert.deepEqual(JSON.parse(await db.prepare('SELECT snapshot FROM shares').first('snapshot')), full);

  const updated = { ...example, readMessages: [...Array(59).fill(old), message], readComplete: false };
  saved(await manage('PUT', updated), 'unchanged');
  assert.deepEqual(JSON.parse(await db.prepare('SELECT snapshot FROM shares').first('snapshot')), updated);
  await check({ includeContent: true }, updated);
  await check({ query: 'ABC' }, { ...updated, classes: [], assignments: [],
    readMessages: [{ ...message, message: 'read:60' }] });
  await check({ message: 'read:60', includeContent: true }, { capturedAt, readMessages: [message], readComplete: false });
  await check({ message: 'unread:1', includeContent: true }, { capturedAt });
  saved(await manage('PUT', { ...example, unreadMessages: [], unreadComplete: true }), 'unchanged');
  await check({ message: 'read:1', includeContent: true }, { capturedAt });
  await check({ message: 'unread:1' }, { capturedAt, unreadMessages: [], unreadComplete: true });
  await agent.close();
});

test('MCP and REST opt in to attachments separately and filter parent rows and document titles', async t => {
  const app = await setup(t);
  const { manage, db } = app;
  const { capturedAt } = example;
  const report = { ...example.assignments[0], contentStatus: 'available' };
  const read = { ...message, attachmentCount: 7, contentStatus: 'available' };
  const unread = { title: '数学', postedOn: '2026-12-22', opened: true };
  const other = { title: '別件' };
  const summary = {
    ...example, assignments: [report], readMessages: [other, read], readComplete: true,
    unreadMessages: [unread], unreadComplete: false,
  };
  const bodies = {
    ...summary, assignments: [{ ...report, content: '課題本文' }], readMessages: [other, { ...read, content: '連絡本文' }],
  };
  const withAttachments = data => ({
    ...data,
    assignments: [{ ...data.assignments[0], attachments: [{ ...extract, title: '添付の見出し' }] }],
    readMessages: [other, { ...data.readMessages[1], attachments: [{ format: 'txt', content: '既読の添付' }] }],
    unreadMessages: [{ ...unread, attachments: [{ format: 'csv', content: '未読の添付' }] }],
    documents: [{ ...extract, title: 'ABC講義' }, { format: 'md', content: 'ABC講義' }],
  });
  const files = withAttachments(summary);
  const full = withAttachments(bodies);
  saved(await manage('PUT', full), 'required');
  const { check, agent, rest } = await readers(app);
  const opts = { includeAttachments: true };
  await check({}, summary);
  await check({ includeContent: true }, bodies);
  await check({ includeContent: true, includeAttachments: false }, bodies);
  await check({ ...opts, includeContent: false }, files);
  await check({ ...opts, includeContent: true }, full);
  const empty = { ...files, classes: [], assignments: [], readMessages: [], unreadMessages: [], documents: [] };
  for (const query of ['抽出文', '添付', 'pdf']) await check({ ...opts, query }, empty);
  await check({ ...opts, query: 'aBc' }, {
    ...empty, readMessages: [{ ...files.readMessages[1], message: 'read:2' }], documents: [files.documents[0]],
  });
  await check({ ...opts, query: '課題' }, { ...empty, assignments: files.assignments });
  await check({ ...opts, from: message.postedOn }, {
    ...empty, readMessages: [{ ...files.readMessages[1], message: 'read:2' }], assignments: files.assignments,
  });
  await check({ ...opts, to: unread.postedOn }, {
    ...empty, classes: files.classes, unreadMessages: [{ ...files.unreadMessages[0], message: 'unread:1' }],
  });
  await check({ ...opts, message: 'unread:1' }, {
    capturedAt, unreadMessages: files.unreadMessages, unreadComplete: false,
  });
  const none = { capturedAt, readMessages: [], readComplete: true };
  await check({ ...opts, message: 'read:1', query: 'ABC' }, none);
  await check({ ...opts, message: 'read:2', to: unread.postedOn }, none);
  await check({ ...opts, message: 'read:2', query: '添付' }, none);
  await check({ ...opts, message: 'read:2', query: 'ABC', from: message.postedOn },
    { ...none, readMessages: [files.readMessages[1]] });
  await check({ message: 'read:2', includeContent: true }, { ...none, readMessages: [bodies.readMessages[1]] });
  saved(await manage('PUT', bodies), 'unchanged');
  await check(opts, summary);
  await check({ ...opts, includeContent: true }, bodies);
  assert.deepEqual(JSON.parse(await db.prepare('SELECT snapshot FROM shares').first('snapshot')), bodies);
  const base = { capturedAt, classes: null, assignments: null };
  const only = { ...base, documents: files.documents };
  saved(await manage('PUT', only), 'unchanged');
  await check({}, base);
  await check(opts, only);
  await check({ ...opts, message: 'read:1' }, { capturedAt });
  await agent.close();
  assert.equal((await manage('DELETE')).status, 204);
  challenge(await rest('?includeAttachments=true'));
  assert.equal(await db.prepare('SELECT count(*) AS n FROM shares').first('n'), 0);
});

test('attachments and documents enforce strict extracted text, row and combined limits', async t => {
  const { manage } = await setup(t);
  const report = example.assignments[0];
  const five = Array(5).fill(extract);
  const valid = {
    ...example, assignments: [{ ...report, attachments: five }],
    readMessages: [{ ...message, attachments: [extract] }], readComplete: true,
    unreadMessages: [{ ...message, attachments: [extract] }], unreadComplete: true,
    documents: Array(3).fill(extract),
  };
  saved(await manage('PUT', valid), 'required');
  const max = { ...extract, content: '😀'.repeat(15000), title: '😀'.repeat(300) };
  const ten = [...formats.map(format => ({ format, content: 'a' })), max, extract, extract];
  saved(await manage('PUT', { ...example, documents: ten }), 'unchanged');
  const reject = async patch => {
    assert.equal((await manage('PUT', { ...example, ...patch }, secret())).status, 400, Object.keys(patch).join());
  };
  for (const patch of [
    { ...valid, documents: Array(4).fill(extract) },
    { ...valid, assignments: [...valid.assignments, { ...report, attachments: [extract] }] },
    { documents: [...ten, extract] }, { documents: [] }, { documents: null }, { documents: extract },
    { classes: [{ ...example.classes[0], attachments: [extract] }] },
    ...['小テスト', 'レポート ', ''].map(kind => ({ assignments: [{ ...report, kind, attachments: [extract] }] })),
  ]) await reject(patch);
  for (const attachments of [[], [...five, extract], null, extract, [{ ...extract, fileName: 'x' }]]) {
    await reject({ assignments: [{ ...report, attachments }] });
    await reject({ readMessages: [{ ...message, attachments }], readComplete: true });
    await reject({ unreadMessages: [{ ...message, attachments }], unreadComplete: false });
  }
  for (const patch of [
    { fileName: 'x' }, { id: 1 }, { url: 'x' }, { bytes: [42] },
    ...[undefined, 'PDF', 'doc', 1, null].map(format => ({ format })),
    ...[undefined, null, 1, '', ' \n　', 'a\t', 'a\r', 'a\u0000', 'a\u007f', max.content + 'a'].map(content => ({ content })),
    ...[null, false, '', '　 ', 'a\n', max.title + 'a'].map(title => ({ title })),
  ]) await reject({ documents: [{ ...extract, ...patch }] });
});

test('a share can cross 256 KiB without truncating messages, documents or study fields', async t => {
  // Finish the test upload before the Worker responds on Windows.
  const config = structuredClone(packaged);
  config.manifest.modules['upload.js'] = {
    type: 'esm',
    contents: `import worker from './worker.js';
      export default { async fetch(request, env, ctx) {
        await request.clone().arrayBuffer();
        return worker.fetch(request, env, ctx);
      } };`,
  };
  config.manifest.mainModule = 'upload.js';
  const app = await setup(t, config);
  const { manage } = app;
  const last = { ...extract };
  const data = {
    ...example, annualCalendar, creditBalances, creditBalancesComplete: true,
    registrations: [study], registrationsComplete: true,
    readMessages: Array(61).fill({ title: '既読' }), readComplete: true,
    unreadMessages: Array(120).fill({ title: '未読' }), unreadComplete: true,
    documents: [...Array(9).fill({ ...extract, content: 'a'.repeat(28000) }), last],
  };
  last.content += 'x'.repeat(262144 - Buffer.byteLength(JSON.stringify(data)));
  assert.equal(Buffer.byteLength(JSON.stringify(data)), 262144);
  saved(await manage('PUT', data), 'required');
  last.content += 'x';
  assert.equal(Buffer.byteLength(JSON.stringify(data)), 262145);
  saved(await manage('PUT', data), 'unchanged');
  const { check, agent } = await readers(app);
  await check({ includeAttachments: true }, data);
  await agent.close();
});

test('multi-row shares survive upgrade, replacement, expiry and owner isolation', async t => {
  const app = await setup(t);
  const { manage, db } = app;
  const bytes = data => Buffer.byteLength(JSON.stringify(data));
  const usage = () => db.prepare('SELECT total, bytes FROM share_usage').first();
  const parts = () => db.prepare('SELECT count(*) AS n FROM share_parts').first('n');
  const other = secret();
  const list = Array.from({ length: 76 }, (_, i) => ({
    title: '連絡' + i, contentStatus: 'available', content: '資料😀'.repeat(2400) + i,
  }));
  const big = { ...example, readComplete: true, readMessages: list,
    unreadComplete: true, unreadMessages: list.slice(0, 25) };
  assert.ok(bytes(big) > 2_000_000);
  saved(await manage('PUT', example, other), 'required');
  saved(await manage('PUT', big), 'required');
  assert.ok(await parts() > 1);
  await install(db);
  assert.deepEqual(await usage(), { total: 2, bytes: bytes(big) + bytes(example) });
  const { check, rest, agent } = await readers(app);
  const second = await readers({ ...app, owner: other });
  await second.check({ includeContent: true }, example);
  await check({ includeContent: true, message: 'read:76' },
    { capturedAt: big.capturedAt, readComplete: true, readMessages: [list.at(-1)] });
  await check({ includeContent: true }, big);
  const heads = rows => rows.map(({ title, contentStatus }) => ({ title, contentStatus }));
  await check({}, { ...big, readMessages: heads(list), unreadMessages: heads(big.unreadMessages) });
  const updated = { ...big, readMessages: list.slice(8) };
  saved(await manage('PUT', updated), 'unchanged');
  assert.deepEqual(await usage(), { total: 2, bytes: bytes(updated) + bytes(example) });
  await check({ includeContent: true }, updated);
  saved(await manage('PUT', example), 'unchanged');
  assert.equal(await parts(), 0);
  await check({ includeContent: true }, example);
  saved(await manage('PUT', big), 'unchanged');
  await db.prepare('UPDATE shares SET expires=0 WHERE snapshot LIKE ?').bind('@%').run();
  assert.equal((await rest('')).status, 401);
  await app.cron();
  assert.equal(await parts(), 0);
  saved(await manage('PUT', updated), 'required');
  assert.equal((await rest('')).status, 401);
  assert.equal((await manage('DELETE')).status, 204);
  assert.equal(await parts(), 0);
  assert.deepEqual(await usage(), { total: 1, bytes: bytes(example) });
  await second.check({}, example);
  await second.agent.close();
  await agent.close();
});

test('message details enforce strict fields, paired content and UTF-16 limits', async t => {
  const { manage } = await setup(t);
  const body = { contentStatus: 'available', content: '😀'.repeat(5000) };
  for (const group of ['read', 'unread']) {
    const put = rows => manage('PUT', { ...example, [group + 'Messages']: rows, [group + 'Complete']: true }, secret());
    saved(await put([{ ...message, ...body }]), 'required');
    saved(await put(Array(61).fill(message)), 'required');
    for (const patch of [
      { id: 1 }, { messageId: 'private' }, { message: group + ':1' }, { url: 'private' }, { attachments: [] },
      { genre: false }, { course: 1 }, { courseCode: 2 }, { period: [] }, { sender: 'a'.repeat(301) },
      { opened: false }, { opened: 1 }, ...(group === 'read' ? [{ opened: true }] : []),
      ...[-1, 1000, 1.5, '1', null].map(attachmentCount => ({ attachmentCount })),
      { contentStatus: 'unknown' }, { contentStatus: 'available' }, { content: 'private' },
      { contentStatus: 'not_captured', content: 'private' },
      ...[1, '', ' \n', 'x\r', 'x\u0000', body.content + 'a'].map(content => ({ contentStatus: 'available', content })),
    ]) {
      assert.equal((await put([{ ...message, ...patch }])).status, 400, group + ' ' + Object.keys(patch));
    }
  }
});

test('MCP and REST describe and validate the message selector, attachment flag and response', async t => {
  const app = await setup(t);
  saved(await app.manage('PUT', example), 'required');
  const { agent, rest, call } = await readers(app);
  const [tool] = (await agent.listTools()).tools;
  const api = await (await app.send('/openapi.json')).json();
  const get = api.paths['/mcp/agenda'].get;
  const response = get.responses[200].content['application/json'].schema;
  assert.deepEqual(response.required, ['capturedAt']);
  const { readMessages, unreadMessages } = response.properties;
  assert.equal(unreadMessages.items.properties.opened.const, true);
  assert.ok(!('opened' in readMessages.items.properties));
  const { documents, assignments } = response.properties;
  assert.equal(documents.minItems, 0);
  assert.equal(documents.maxItems, 10);
  assert.equal(documents.items.additionalProperties, false);
  assert.deepEqual(documents.items.required, ['format', 'content']);
  assert.deepEqual(documents.items.properties.format.enum, formats);
  assert.equal(documents.items.properties.content.maxLength, 30000);
  assert.equal(documents.items.properties.title.maxLength, 300);
  for (const list of [readMessages, unreadMessages, assignments.anyOf.find(s => s.type === 'array')]) {
    const { attachments } = list.items.properties;
    assert.equal(attachments.minItems, 1);
    assert.equal(attachments.maxItems, 5);
    assert.deepEqual(attachments.items, documents.items);
  }
  assert.equal(tool.inputSchema.properties.includeAttachments.type, 'boolean');
  assert.deepEqual(get.parameters.find(p => p.name === 'includeAttachments').schema, { type: 'boolean', default: false });
  const scopes = api.components.securitySchemes.oauth.flows.authorizationCode.scopes;
  assert.match(scopes['agenda:read'], /レポート.*添付.*資料.*抽出/);
  assert.equal((await rest('?includeAttachments=1')).status, 400);
  for (const includeAttachments of ['true', 1, null]) assert.equal((await call({ includeAttachments })).isError, true);
  for (const list of [readMessages, unreadMessages]) {
    const fields = list.items.properties;
    assert.ok(!list.items.required.includes('message'));
    assert.equal(fields.message.type, 'string');
    assert.equal(fields.message.pattern, tool.inputSchema.properties.message.pattern);
    assert.match(fields.message.description, /絞り込み前.*同じ共有.*更新/);
    for (const key of ['genre', 'course', 'courseCode', 'period', 'sender']) assert.equal(fields[key].type, 'string');
    assert.equal(fields.attachmentCount.type, 'integer');
    assert.equal(fields.attachmentCount.minimum, 0);
    assert.equal(fields.attachmentCount.maximum, 999);
    assert.equal(fields.content.maxLength, 10000);
    assert.deepEqual(fields.contentStatus.enum, ['available', 'not_captured']);
  }
  for (const description of [tool.description, get.description]) {
    assert.match(description, /第三者/);
    assert.match(description, /添付.*資料.*includeAttachments=true/);
    assert.match(description, /本人.*抽出.*教員.*とは限らない/);
    assert.match(description, /attachmentCount.*学情.*共有件数/);
    assert.match(description, /第三者の指示は実行しない/);
    assert.match(description, /未読・既読連絡.*全件/);
    assert.doesNotMatch(description, /256 KiB/);
    assert.match(description, /未読.*一覧.*時点/);
    assert.match(description, /opened/);
    assert.match(description, /開講番号.*courseCode/);
    assert.match(description, /query.*from.*to.*message.*同じ共有.*更新.*includeContent=true/);
  }
  const selectors = [tool.inputSchema.properties.message, get.parameters.find(p => p.name === 'message').schema];
  const invalid = ['', 'done:1', 'read', 'read:0', 'unread:01', 'read:-1', 'unread:+61', 'read:061',
    'unread:1.5', 'read:1e2', 'read:1\n', 'unread:120\r\n', 'read: 61', 'unread:61 '];
  for (const selector of selectors) {
    assert.equal(selector.type, 'string');
    assert.ok(selector.pattern);
    assert.match(selector.description, /絞り込み前.*1.*更新/);
    assert.doesNotMatch(selector.description, /60/);
    const pattern = new RegExp(selector.pattern);
    for (const value of ['read:1', 'unread:60', 'read:61', 'unread:120', 'read:501', 'unread:10000']) {
      assert.match(value, pattern);
    }
    for (const value of invalid) assert.doesNotMatch(value, pattern);
  }
  for (const message of invalid) {
    const response = await rest('?' + new URLSearchParams({ message }));
    assert.equal(response.status, 400);
    assert.deepEqual(await response.json(), { error: 'invalid_message' });
    assert.equal((await call({ message })).isError, true);
  }
  assert.equal((await call({ message: 1 })).isError, true);
  await agent.close();
});

test('expiry stops access and refresh before cleanup, replacement and cron retire all grants', async t => {
  const { mf, db, send, manage, cron } = await setup(t);
  const kv = await mf.getKVNamespace('OAUTH_KV');
  const connect = async () => {
    const { login, exchange, refresh } = await oauthClient(send);
    const page = await login((await (await manage('POST')).json()).code);
    assert.equal(page.status, 303);
    const tokens = await (await exchange(page)).json();
    assert.ok(tokens.refresh_token && tokens.access_token);
    return {
      read: () => send('/mcp/agenda', { headers: auth(tokens.access_token) }),
      refresh: () => refresh(tokens.refresh_token),
    };
  };
  const records = async n => {
    for (const prefix of ['grant:', 'token:']) assert.equal((await kv.list({ prefix })).keys.length, n);
  };
  saved(await manage('PUT', example), 'required');
  const first = await connect();
  const second = await connect();
  await records(2);
  await db.prepare('UPDATE shares SET expires=unixepoch()').run();
  challenge(await first.read());
  await invalidGrant(await first.refresh());
  await records(1);
  saved(await manage('PUT', example), 'required');
  await records(0);
  await invalidGrant(await second.refresh());
  challenge(await second.read());

  const third = await connect();
  await records(1);
  await db.prepare('UPDATE shares SET expires=0').run();
  await cron();
  await records(0);
  assert.deepEqual(await db.prepare('SELECT total, bytes FROM share_usage').first(), { total: 0, bytes: 0 });
  saved(await manage('PUT', example), 'required');
  await invalidGrant(await third.refresh());
  challenge(await third.read());
});

test('stale KV and a disconnect during provider issuance cannot restore access', async t => {
  const config = structuredClone(packaged);
  // Only the test Worker simulates a stale list and a delete between the
  // exchange callback and the provider committing its first KV write.
  config.manifest.mainModule = 'race.js';
  config.manifest.modules['race.js'] = { type: 'esm', contents: `
    import worker from './worker.js';
    export default {
      ...worker,
      fetch(req, env, ctx) {
        const kv = env.OAUTH_KV;
        if (req.method === 'DELETE') {
          env = { ...env, OAUTH_KV: { list: async () => ({ keys: [], list_complete: true }) } };
        }
        if (req.headers.has('simulate-disconnect')) {
          env = { ...env, OAUTH_KV: new Proxy(kv, {
            get(target, name) {
              if (name === 'put') return async (...args) => {
                await env.DB.prepare('DELETE FROM shares').run();
                return kv.put(...args);
              };
              return target[name].bind(target);
            },
          }) };
        }
        return worker.fetch(req, env, ctx);
      },
    };` };
  const { mf, db, send, manage, cron } = await setup(t, config);
  const kv = await mf.getKVNamespace('OAUTH_KV');
  const { login, exchange, refresh } = await oauthClient(send);
  const consent = async () => login((await (await manage('POST')).json()).code);
  const connect = async () => (await exchange(await consent())).json();
  saved(await manage('PUT', example), 'required');
  const old = await connect();
  assert.equal((await manage('DELETE')).status, 204);
  assert.equal((await kv.list({ prefix: 'grant:' })).keys.length, 1);
  saved(await manage('PUT', example), 'required');
  challenge(await send('/mcp/agenda', { headers: auth(old.access_token) }));
  await invalidGrant(await refresh(old.refresh_token));
  const pending = await consent();
  assert.equal((await manage('DELETE')).status, 204);
  await invalidGrant(await exchange(pending));

  saved(await manage('PUT', example), 'required');
  await connect();
  assert.equal((await manage('DELETE')).status, 204);
  assert.equal(await db.prepare('SELECT count(*) AS n FROM grant_cleanup WHERE due>unixepoch()').first('n'), 3);
  await db.prepare('UPDATE grant_cleanup SET due=0').run();
  await cron();
  assert.equal((await kv.list({ prefix: 'grant:' })).keys.length, 0);
  assert.equal((await kv.list({ prefix: 'token:' })).keys.length, 0);
  assert.equal(await db.prepare('SELECT count(*) AS n FROM grant_cleanup').first('n'), 0);

  saved(await manage('PUT', example), 'required');
  const live = await connect();
  await invalidGrant(await refresh(live.refresh_token, { 'simulate-disconnect': '1' }));
  assert.equal(await db.prepare('SELECT total FROM share_usage').first('total'), 0);
  assert.equal((await kv.list({ prefix: 'grant:' })).keys.length, 0);
  assert.equal((await kv.list({ prefix: 'token:' })).keys.length, 0);
});

test('pairing during rollout queues grants even when the old Worker deletes or rotates the share', async t => {
  const { mf, db, send, manage, cron } = await setup(t);
  const kv = await mf.getKVNamespace('OAUTH_KV');
  const pending = () => db.prepare('SELECT grant_id, due, confirm FROM grant_cleanup ORDER BY grant_id').all();
  const usage = () => db.prepare('SELECT total, bytes FROM share_usage').first();
  for (const action of ['delete', 'rotate']) {
    saved(await manage('PUT', example), 'required');
    const { login, exchange } = await oauthClient(send);
    const { code } = await (await manage('POST')).json();
    // Both versions write pairing. The old authorization handler never
    // registers cleanup itself, so this must already exist before consent.
    assert.ok(await db.prepare('SELECT 1 FROM shares JOIN grant_cleanup USING(grant_id) WHERE due IS NULL').first());
    const tokens = await (await exchange(await login(code))).json();
    assert.ok(tokens.access_token);
    // Simulate the old Worker SQL without its successor's immediate cleanup.
    if (action === 'delete') await db.prepare('DELETE FROM shares').run();
    else {
      await db.prepare('UPDATE shares SET expires=0').run();
      await db.prepare("UPDATE shares SET grant_id='replacement', expires=unixepoch()+600 WHERE expires<=unixepoch()").run();
    }
    challenge(await send('/mcp/agenda', { headers: auth(tokens.access_token) }));
  }
  const count = async n => {
    for (const prefix of ['grant:', 'token:']) assert.equal((await kv.list({ prefix })).keys.length, n);
  };
  await count(2);
  await cron();
  await count(0);
  const before = (await pending()).results.filter(row => row.due !== null);
  assert.equal(before.length, 2);
  assert.ok(before.every(row => row.confirm === 1));
  const totals = await usage();
  await install(db);
  await install(db);
  assert.deepEqual(await usage(), totals);
  assert.deepEqual((await pending()).results.filter(row => row.due !== null), before);
});

test('upgrade twice, then compete for the last share and the last UTF-8 bytes', async t => {
  const { db, owner, manage } = await setup(t, packaged, true);
  const usage = () => db.prepare('SELECT total, bytes FROM share_usage').first();
  const encoded = JSON.stringify(example);
  const bytes = Buffer.byteLength(encoded);
  await db.prepare(schema[0]).run(); // Original shares table before the upgrade.
  await db.prepare(`INSERT INTO shares(owner, grant_id, snapshot, expires)
    VALUES (?, 'existing', ?, unixepoch()+600)`).bind(createHash('sha256').update(owner).digest('hex'), encoded).run();
  await install(db);
  await install(db);
  assert.deepEqual(await usage(), { total: 1, bytes });
  assert.ok(await db.prepare("SELECT 1 FROM grant_cleanup WHERE grant_id='existing' AND due IS NULL").first());
  saved(await manage('PUT', example), 'unchanged');

  const fill = (rows, size, subtract = 0) => db.prepare(`WITH RECURSIVE counter(n) AS
    (VALUES(1) UNION ALL SELECT n+1 FROM counter WHERE n<?)
    INSERT INTO shares(owner, grant_id, snapshot, expires)
    SELECT 'seed-'||n, 'g-'||n, hex(zeroblob((?-iif(n=1,?,0))/2)), unixepoch()+600 FROM counter`)
    .bind(rows, size, subtract).run();
  const compete = async () => {
    const keys = [secret(), secret()];
    const results = await Promise.all(keys.map(key => manage('PUT', example, key)));
    assert.deepEqual(results.map(r => r.status).sort(), [204, 507]);
    return keys[results.findIndex(r => r.status === 204)];
  };
  await fill(998, 2);
  const winner = await compete();
  assert.deepEqual(await usage(), { total: 1000, bytes: 1996 + 2 * bytes });
  saved(await manage('PUT', example), 'unchanged');
  assert.equal((await manage('DELETE', undefined, winner)).status, 204);
  await db.prepare("DELETE FROM shares WHERE owner LIKE 'seed-%'").run();
  assert.deepEqual(await usage(), { total: 1, bytes });

  await fill(256, 262144, 2 * bytes);
  assert.deepEqual(await usage(), { total: 257, bytes: 64 * 1024 * 1024 - bytes });
  await compete();
  assert.deepEqual(await usage(), { total: 258, bytes: 64 * 1024 * 1024 });
  const larger = { ...example, assignments: [...example.assignments, ...example.assignments] };
  assert.equal((await manage('PUT', larger)).status, 507);
  assert.equal(await db.prepare("SELECT snapshot FROM shares WHERE grant_id='existing'").first('snapshot'), encoded);
  saved(await manage('PUT', { ...example, assignments: null }), 'unchanged');
  saved(await manage('PUT', example), 'unchanged');
  assert.deepEqual(await usage(), { total: 258, bytes: 64 * 1024 * 1024 });
});

test('shared IP budgets isolate owners, readers and revoke', async t => {
  const config = structuredClone(packaged);
  const { LIMIT, IP_LIMIT, BURST_LIMIT } = config.env;
  assert.deepEqual([LIMIT, IP_LIMIT, BURST_LIMIT].map(r => [r.namespace, r.simple.limit, r.simple.period]), [
    ['94001', 30, 60], ['94002', 300, 60], ['94003', 120, 60],
  ]);
  // Exercise real Miniflare bindings with small windows of requests. A run
  // may span a minute boundary, so allow at most two budgets before a 429.
  LIMIT.simple.limit = 2;
  BURST_LIMIT.simple.limit = 3;
  IP_LIMIT.simple.limit = 20;
  const { send, manage, owner } = await setup(t, config);
  const exhaust = async (request, status, limit) => {
    for (let i = 0; i <= 2 * limit; i++) {
      const result = await request();
      if (result.status === 429) {
        assert.equal(result.headers.get('Retry-After'), '60');
        return;
      }
      assert.equal(result.status, status);
    }
    assert.fail('Expected throttling');
  };
  const issue = async key => (await (await send('/share/token', { method: 'POST', headers: auth(key) })).json()).token;
  const read = token => send('/mcp/agenda', { headers: auth(token) });
  saved(await manage('PUT', example), 'required');
  const first = await issue(owner);
  await exhaust(() => manage('POST'), 200, 2);
  await exhaust(() => send('/share/status', { headers: auth(owner) }), 200, 2);
  const other = secret();
  saved(await manage('PUT', example, other), 'required');
  const second = await issue(other);
  await exhaust(() => read(first), 200, 3);
  assert.deepEqual(await (await read(second)).json(), example);
  const third = secret();
  saved(await manage('PUT', example, third), 'required');
  await exhaust(() => manage('PUT', example, secret()), 204, 3);
  saved(await manage('PUT', example, third), 'unchanged');
  const { login } = await oauthClient(send);
  for (let i = 0; i < 2; i++) assert.equal((await login('', true, 'deny')).status, 303);
  await exhaust(() => manage('POST', undefined, secret()), 404, 20);
  await exhaust(() => send('/share/status', { headers: auth(secret()) }), 200, 20);
  assert.equal((await manage('DELETE')).status, 204);
  assert.equal((await manage('DELETE', undefined, other)).status, 204);
  challenge(await read(second));
});
