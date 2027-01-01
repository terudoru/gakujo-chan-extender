import assert from 'node:assert/strict';
import { test } from 'node:test';
import { openStorage } from '../selfhost/storage.js';
import {
  connectionId, connectionResponse, publishGrant, registeredClientKey,
  requeueIssuedGrant, retryConnectionCleanup, revokeOAuthGrant,
} from '../src/connections.js';
import { active, exchangeState, readShare } from '../src/shares.js';

const origin = 'https://agenda.example.org';
const url = origin + '/share/connections';
const usage = { usedBytes: 1234, quotaBytes: 64 * 1024 * 1024 };
const userId = 'first-generation';
const grant = (id, fields) => ({ id, userId, createdAt: 1700000000, ...fields });

async function nextHour(db, api) {
  await db.prepare('UPDATE connection_cleanup SET due=due-3600').run();
  await retryConnectionCleanup(db, api);
}

async function setup(t, pages = [[]]) {
  const { DB: db, close } = openStorage(':memory:', origin);
  t.after(close);
  await db.prepare("INSERT INTO shares (owner, grant_id, snapshot, expires) VALUES ('a', ?, '{}', unixepoch()+3600)")
    .bind(userId).run();
  const current = () => db.prepare(`SELECT grant_id, read_token, token_expires, expires
    FROM shares WHERE owner='a'`).first();
  const records = async () => (await db.prepare('SELECT grant_id, connection_id FROM revoked_connections').all()).results;
  const revoked = [];
  const api = {
    async listUserGrants(user, { cursor }) {
      assert.equal(user, userId);
      const index = Number(cursor ?? 0);
      return { items: pages[index], cursor: index + 1 < pages.length ? String(index + 1) : undefined };
    },
    async revokeGrant(...args) { revoked.push(args); },
  };
  const get = async () => connectionResponse(new Request(url), db, api, await current(), usage);
  const list = async () => {
    const response = await get();
    assert.equal(response.status, 200);
    return response.json();
  };
  const remove = async (id, row) => {
    const request = new Request(url + '/' + id, { method: 'DELETE' });
    const response = await connectionResponse(request, db, api, row ?? await current(), usage);
    assert.equal(response.status, 204);
    assert.equal(response.body, null);
  };
  return { db, api, current, records, revoked, get, list, remove };
}

test('lists active grants across empty pages with stable, share-specific public IDs', async t => {
  const app = grant('private-grant', {
    metadata: { name: ' 手帳 ', host: 'app.example.org', extra: 'private' },
    expiresAt: Math.floor(Date.now() / 1000) + 3600,
  });
  const legacy = grant('legacy-grant', {
    clientId: 'private-client', metadata: {}, redirectUri: 'https://old.example.org/callback?key=private',
  });
  const { list } = await setup(t, [
    [app, grant('expired', { expiresAt: 1 })], [],
    [grant('foreign', { userId: 'other' }), app, legacy],
  ]);
  const id = await connectionId(userId, app.id);
  assert.match(id, /^[0-9a-f]{64}$/);
  assert.notEqual(id, await connectionId('other', app.id));
  const expected = { ...usage, connections: [
    { id, type: 'oauth', name: '手帳', host: 'app.example.org', createdAt: app.createdAt },
    { id: await connectionId(userId, legacy.id), type: 'oauth', name: 'OAuth',
      host: 'old.example.org', createdAt: legacy.createdAt },
  ] };
  assert.deepEqual(await list(), expected);
  assert.deepEqual(await list(), expected);
});

test('restricts client metadata and tolerates missing legacy fields', async t => {
  const { list } = await setup(t, [[
    grant('a', { metadata: { name: 'A\nB\u202eC' + '字'.repeat(74) + '😀', host: 'name@host/path' }, createdAt: 1.2 }),
    grant('b', { metadata: { name: {}, host: 'a'.repeat(254) }, createdAt: undefined }),
    grant('c', { redirectUri: 'not a URL', createdAt: -1 }),
    grant('d', { metadata: { name: 'https://example.org/?private' }, createdAt: null }),
    grant('e', { clientId: 'client-id', metadata: { name: 'client-id' }, createdAt: null }),
  ]]);
  const { connections } = await list();
  assert.deepEqual(connections.map(c => c.name), ['A B C' + '字'.repeat(74), 'OAuth', 'OAuth', 'OAuth', 'OAuth']);
  assert.ok(connections.every(c => c.host === '' && c.createdAt === null));
});

test('token IDs rotate independently and stale DELETE cannot clear the replacement or another share', async t => {
  const { db, api, current, records, revoked, list, remove } = await setup(t);
  const hash = 'a'.repeat(64);
  await db.prepare('UPDATE shares SET read_token=?, token_expires=expires').bind(hash).run();
  const old = await current();
  const [token] = (await list()).connections;
  assert.match(token.id, /^[0-9a-f]{64}$/);
  assert.notEqual(token.id, hash);
  assert.notEqual(token.id, await connectionId(userId, hash));
  assert.deepEqual(token, { id: token.id, type: 'token', name: '読み取り専用トークン', host: '', createdAt: null });
  await db.prepare("UPDATE shares SET read_token='replacement'").run();
  await db.prepare(`INSERT INTO shares (owner, grant_id, snapshot, expires, read_token, token_expires)
    VALUES ('b', 'other', '{}', unixepoch()+3600, ?, unixepoch()+3600)`).bind(hash).run();
  await remove(token.id, old);
  await remove(token.id);
  assert.equal((await current()).read_token, 'replacement');
  assert.equal(await db.prepare("SELECT read_token FROM shares WHERE owner='b'").first('read_token'), hash);
  const [replacement] = (await list()).connections;
  assert.notEqual(replacement.id, token.id);
  await db.prepare("UPDATE shares SET token_expires=unixepoch() WHERE owner='a'").run();
  assert.deepEqual((await list()).connections, []);
  await remove(replacement.id);
  assert.equal((await current()).read_token, 'replacement');
  await db.prepare("UPDATE shares SET token_expires=expires WHERE owner='a'").run();
  api.listUserGrants = () => assert.fail('token removal must work without KV');
  await remove(replacement.id);
  const row = await current();
  assert.equal(row.read_token, null);
  assert.equal(row.token_expires, null);
  assert.deepEqual(await records(), []);
  assert.deepEqual(revoked, []);
});

test('records only the selected grant before KV cleanup and hides stale results even on failure', async t => {
  const { api, db, list, remove, records, revoked } = await setup(t, [
    [grant('keep'), grant('expired', { expiresAt: 0 })], [],
    [grant('foreign', { userId: 'other' }), grant('target')],
  ]);
  await db.prepare("UPDATE shares SET read_token='keep-token', token_expires=expires").run();
  const id = await connectionId(userId, 'target');
  const before = (await list()).connections;
  assert.equal(before.length, 3);
  const remaining = before.filter(item => item.id !== id);
  const revoke = api.revokeGrant;
  const calls = [];
  const warnings = t.mock.method(console, 'warn', () => {});
  api.revokeGrant = async (...args) => {
    calls.push({ args, records: await records(), visible: (await list()).connections });
    throw new Error('private cleanup details');
  };
  await remove(await connectionId('other', 'foreign'));
  await remove(await connectionId(userId, 'foreign'));
  await remove(await connectionId(userId, 'expired'));
  await remove('0'.repeat(64));
  assert.deepEqual(await records(), []);
  await remove(id);
  assert.deepEqual((await list()).connections, remaining);
  api.listUserGrants = () => assert.fail('retry must use the D1 record');
  await remove(id);
  const expected = [{ grant_id: userId, connection_id: id }];
  assert.deepEqual(calls, [{ args: ['target', userId], records: expected, visible: remaining }]);
  assert.deepEqual(await records(), expected);
  assert.deepEqual(warnings.mock.calls.map(call => call.arguments), [[{ event: 'connection_cleanup_failed' }]]);
  api.revokeGrant = revoke;
  await nextHour(db, api);
  await nextHour(db, api);
  assert.deepEqual(revoked, [['target', userId]]);
  assert.deepEqual(await records(), expected);
});

test('a previously listed connection is denied even if a later KV listing is stale', async t => {
  const { api, db, list, remove, records, revoked } = await setup(t, [[grant('previously-visible')]]);
  const [entry] = (await list()).connections;
  const visible = api.listUserGrants;
  api.listUserGrants = async () => ({ items: [] });
  await remove(entry.id);
  assert.deepEqual(await records(), [{ grant_id: userId, connection_id: entry.id }]);
  await nextHour(db, api);
  assert.deepEqual(revoked, []);
  api.listUserGrants = visible;
  await nextHour(db, api);
  assert.deepEqual(revoked, [['previously-visible', userId]]);
  assert.deepEqual((await list()).connections, []);
});

test('a listed connection is denied immediately even if KV cannot be listed', async t => {
  const { api, db, list, remove, revoked } = await setup(t, [[grant('keep')], [], [grant('target')]]);
  const [keep, target] = (await list()).connections;
  const visible = api.listUserGrants;
  api.listUserGrants = async () => { throw new Error('private list details'); };
  const warnings = t.mock.method(console, 'warn', () => {});
  await remove(target.id);
  assert.equal(await active(db, userId, target.id), null);
  assert.equal(await readShare(db, userId, null, target.id), null);
  assert.deepEqual(await readShare(db, userId, null, keep.id), {});
  assert.deepEqual(warnings.mock.calls.map(call => call.arguments), [[{ event: 'connection_cleanup_failed' }]]);
  api.listUserGrants = visible;
  await nextHour(db, api);
  assert.deepEqual(revoked, [['target', userId]]);
});

test('listing requeues only visible legacy revocations and leaves existing jobs alone', async t => {
  const { db, api, list, revoked } = await setup(t, [
    [grant('keep')], [],
    [grant('legacy'), grant('foreign', { userId: 'other' }), grant('pending'), grant('legacy')],
  ]);
  const deny = async name => db.prepare('INSERT INTO revoked_connections VALUES (?, ?)')
    .bind(userId, await connectionId(userId, name)).run();
  for (const name of ['legacy', 'gone', 'foreign']) await deny(name);
  // Old versions recorded denials without a cleanup queue.
  await db.prepare('DELETE FROM connection_cleanup').run();
  await deny('pending');
  await db.prepare('UPDATE connection_cleanup SET due=123').run();
  const keep = await connectionId(userId, 'keep');
  const legacy = await connectionId(userId, 'legacy');
  const pending = await connectionId(userId, 'pending');
  for (const { connections } of await Promise.all([list(), list()])) {
    assert.deepEqual(connections.map(item => item.id), [keep]);
  }
  assert.deepEqual(revoked, []);
  const jobs = await db.prepare('SELECT connection_id, provider_id, due FROM connection_cleanup ORDER BY due').all();
  assert.equal(jobs.results.length, 2);
  assert.deepEqual(jobs.results[0], { connection_id: pending, provider_id: null, due: 123 });
  assert.equal(jobs.results[1].connection_id, legacy);
  assert.equal(jobs.results[1].provider_id, 'legacy');
  api.listUserGrants = async () => ({ items: [] });
  await nextHour(db, api);
  assert.deepEqual(revoked, [['legacy', userId]]);
  assert.equal(await active(db, userId, legacy), null);
});

test('a stale listing cannot restore jobs after expiry or deletion during the lookup', async t => {
  for (const retire of ['UPDATE shares SET expires=unixepoch()', 'DELETE FROM shares']) {
    const { db, list } = await setup(t, [[grant('old')]]);
    await db.prepare('INSERT INTO revoked_connections VALUES (?, ?)')
      .bind(userId, await connectionId(userId, 'old')).run();
    await db.prepare('DELETE FROM connection_cleanup').run();
    // Retire the share after D1 found the denial, before the queue write.
    const prepare = db.prepare.bind(db);
    t.mock.method(db, 'prepare', sql => {
      const query = prepare(sql);
      if (!sql.startsWith('SELECT') || !sql.includes('FROM revoked_connections')) return query;
      return { bind: (...args) => ({ async all() {
        const page = await query.bind(...args).all();
        await prepare(retire).run();
        return page;
      } }) };
    });
    assert.deepEqual((await list()).connections, []);
    assert.equal(await db.prepare('SELECT 1 FROM connection_cleanup').first(), null);
  }
});

test('reauthorization can revoke an old or failed new grant without listing any clients', async t => {
  const { db, api, records, revoked } = await setup(t);
  const warnings = t.mock.method(console, 'warn', () => {});
  const old = await connectionId(userId, 'old');
  const failed = await connectionId(userId, 'failed');
  const keep = await connectionId(userId, 'keep');
  const revoke = api.revokeGrant;
  api.listUserGrants = t.mock.fn(() => { throw new Error('no listing'); });
  const attempts = [];
  api.revokeGrant = async (id, user) => {
    attempts.push([id, user, await active(db, user, await connectionId(user, id))]);
    if (id === 'failed') throw new Error('private provider details');
  };
  await revokeOAuthGrant(db, api, userId, 'old');
  await revokeOAuthGrant(db, api, userId, 'failed');
  await revokeOAuthGrant(db, api, userId, 'old');
  await assert.rejects(revokeOAuthGrant(db, api, userId, 'bad:grant'), /Invalid OAuth grant ID/);
  await retryConnectionCleanup(db, api);
  assert.deepEqual(attempts, [['old', userId, null], ['failed', userId, null]]);
  const pending = await db.prepare('SELECT grant_id, connection_id, provider_id FROM connection_cleanup').all();
  assert.deepEqual(pending.results, [
    { grant_id: userId, connection_id: failed, provider_id: 'failed' },
  ]);
  assert.deepEqual(warnings.mock.calls.map(call => call.arguments), [[{ event: 'connection_cleanup_failed' }]]);
  api.revokeGrant = revoke;
  await nextHour(db, api);
  assert.equal(api.listUserGrants.mock.callCount(), 0);
  assert.deepEqual(revoked, [['failed', userId]]);
  assert.equal(await db.prepare('SELECT 1 FROM connection_cleanup').first(), null);
  assert.deepEqual((await records()).map(row => row.connection_id).sort(), [old, failed].sort());
  assert.deepEqual(await readShare(db, userId, null, keep), {});
});

test('publication requires a live generation and atomically denies and queues its predecessor', async t => {
  const clientKey = await registeredClientKey(userId, { clientId: 'client' });
  const metadata = { clientKey };
  const { db, api, list, records, revoked } = await setup(t, [
    [grant('old', { metadata })], [grant('new', { metadata })],
  ]);
  const publish = id => publishGrant(db, api, userId, clientKey, id);
  const old = await connectionId(userId, 'old');
  const next = await connectionId(userId, 'new');
  assert.equal(await publish('old'), true);
  assert.deepEqual((await list()).connections.map(c => c.id), [old]);
  assert.equal(await readShare(db, userId, null, next, clientKey), null);
  assert.equal(await exchangeState(db, userId, next, clientKey), 'retired');

  await db.prepare("UPDATE server_policy SET mode='multi'").run();
  assert.equal(await publish('new'), false);
  assert.equal(await exchangeState(db, userId, old, clientKey), 'paused');
  await db.prepare("UPDATE server_policy SET mode='legacy'").run();
  await db.prepare(`CREATE TRIGGER fail_queue BEFORE INSERT ON connection_cleanup
    BEGIN SELECT RAISE(ABORT, 'queue unavailable'); END`).run();
  await assert.rejects(publish('new'), /queue unavailable/);
  assert.deepEqual(await records(), []);
  assert.deepEqual(revoked, []);
  assert.deepEqual(await readShare(db, userId, null, old, clientKey), {});
  await db.prepare('DROP TRIGGER fail_queue').run();

  const revoke = api.revokeGrant;
  api.revokeGrant = async () => { throw new Error('unavailable'); };
  const warnings = t.mock.method(console, 'warn', () => {});
  assert.equal(await publish('new'), true);
  assert.equal(warnings.mock.callCount(), 1);
  assert.equal(await publish('old'), false);
  assert.deepEqual(await records(), [{ grant_id: userId, connection_id: old }]);
  assert.deepEqual((await list()).connections.map(c => c.id), [next]);
  assert.equal(await exchangeState(db, userId, next, clientKey), 'active');
  api.listUserGrants = () => assert.fail('the preceding grant ID was known at commit');
  api.revokeGrant = revoke;
  await nextHour(db, api);
  assert.deepEqual(revoked, [['old', userId]]);

  await db.prepare("UPDATE shares SET grant_id='rotated'").run();
  assert.equal(await db.prepare('SELECT 1 FROM current_oauth_grants').first(), null);
  assert.equal(await publish('late'), false);
  assert.equal(await publishGrant(db, api, 'rotated', clientKey, 'replacement'), true);
  await db.prepare('DELETE FROM shares').run();
  assert.equal(await db.prepare('SELECT 1 FROM current_oauth_grants').first(), null);
});

test('late pre-upgrade grants stay superseded after the replacement is disconnected', async t => {
  const clientId = 'upgraded';
  const key = await registeredClientKey(userId, { clientId });
  const legacy = grant('legacy', { clientId });
  const current = grant('new', { clientId, metadata: { clientKey: key } });
  const other = grant('untouched', { clientId: 'other' });
  const { db, api, list, remove } = await setup(t, [[legacy], [current, other]]);
  const prior = await connectionId(userId, legacy.id);
  const next = await connectionId(userId, current.id);
  const keep = await connectionId(userId, other.id);
  const ids = async () => (await list()).connections.map(c => c.id);
  const read = () => readShare(db, userId, null, prior, null, key);
  const state = () => exchangeState(db, userId, prior, null, key);
  assert.deepEqual(await ids(), [prior, keep]);
  assert.deepEqual(await read(), {});
  assert.equal(await state(), 'active');
  // The legacy grant was missing from the initial KV scan. The new grant
  // is published while the settings screen is loading its second page.
  const original = api.listUserGrants;
  api.listUserGrants = async (user, options) => {
    if (options.cursor) {
      api.listUserGrants = original;
      assert.equal(await publishGrant(db, api, userId, key, current.id), true);
    }
    return original(user, options);
  };
  assert.deepEqual(await ids(), [next, keep]);
  assert.equal(await read(), null);
  assert.equal(await state(), 'retired');
  await remove(next);
  assert.deepEqual(await ids(), [keep]);
  assert.equal(await read(), null);
  assert.equal(await state(), 'retired');
  assert.equal(await publishGrant(db, api, userId, key, 'again'), true);
  assert.deepEqual(await readShare(db, userId, null, await connectionId(userId, 'again'), key), {});
});

test('a replacement between KV pages cannot list both grants for one client', async t => {
  const clientKey = await registeredClientKey(userId, { clientId: 'client' });
  const metadata = { clientKey };
  const { db, api, list } = await setup(t, [[grant('old', { metadata })], [grant('new', { metadata })]]);
  await publishGrant(db, api, userId, clientKey, 'old');
  const page = api.listUserGrants;
  api.listUserGrants = async (user, options) => {
    if (options.cursor) await publishGrant(db, api, userId, clientKey, 'new');
    return page(user, options);
  };
  const ids = (await list()).connections.map(c => c.id);
  assert.deepEqual(ids, [await connectionId(userId, 'new')]);
});

test('the original cleanup cannot acknowledge a new job for a later token write', async t => {
  const { api, db, revoked } = await setup(t);
  const grantId = 'renewed';
  const connection = await connectionId(userId, grantId);
  const requeue = () => requeueIssuedGrant(db, { userId, connection, grantId });
  await requeue();
  assert.equal(await db.prepare('SELECT 1 FROM connection_cleanup').first(), null);
  const revoke = api.revokeGrant;
  api.revokeGrant = async (...args) => {
    await revoke(...args);
    await requeue();
  };
  await revokeOAuthGrant(db, api, userId, grantId);
  assert.equal(await db.prepare('SELECT provider_id FROM connection_cleanup').first('provider_id'), grantId);
  api.revokeGrant = revoke;
  await nextHour(db, api);
  assert.deepEqual(revoked, [[grantId, userId], [grantId, userId]]);
  assert.equal(await db.prepare('SELECT 1 FROM connection_cleanup').first(), null);
});

test('permanent failures move behind pending work, including jobs beyond the batch limit', async t => {
  const { db, api, revoked } = await setup(t);
  t.mock.method(console, 'warn', () => {});
  const revoke = api.revokeGrant;
  const attempts = [];
  let available = false;
  api.revokeGrant = async (id, user) => {
    attempts.push(id);
    if (available && id === 'last') return revoke(id, user);
    throw new Error('unavailable');
  };
  for (let i = 0; i < 16; i++) await revokeOAuthGrant(db, api, userId, 'stuck-' + i);
  await revokeOAuthGrant(db, api, userId, 'last');
  available = true;
  attempts.length = 0;
  await nextHour(db, api);
  assert.equal(attempts.length, 16);
  assert.equal(new Set(attempts).size, 16);
  assert.deepEqual(revoked, []);
  attempts.length = 0;
  await nextHour(db, api);
  assert.equal(attempts[0], 'last');
  assert.deepEqual(revoked, [['last', userId]]);
  assert.equal(await db.prepare('SELECT count(*) AS n FROM connection_cleanup').first('n'), 16);
});

test('rotating or deleting a share hands cleanup to the whole-generation queue', async t => {
  const { db, api, records } = await setup(t);
  t.mock.method(console, 'warn', () => {});
  const calls = [];
  api.revokeGrant = async (...args) => { calls.push(args); throw new Error('unavailable'); };
  for (const generation of [userId, 'replacement']) {
    await db.prepare("UPDATE shares SET pairing='pending'").run();
    await revokeOAuthGrant(db, api, generation, 'same');
    if (generation === userId) await db.prepare("UPDATE shares SET grant_id='replacement'").run();
    else await db.prepare('DELETE FROM shares').run();
    await revokeOAuthGrant(db, api, generation, 'late');
    assert.deepEqual(await records(), []);
    assert.equal(await db.prepare('SELECT 1 FROM connection_cleanup').first(), null);
    assert.ok(await db.prepare('SELECT 1 FROM grant_cleanup WHERE grant_id=? AND due<=unixepoch()')
      .bind(generation).first());
    await nextHour(db, api);
  }
  assert.deepEqual(calls, [['same', userId], ['same', 'replacement']]);
});

test('a share retired during a retry listing is not cleaned individually', async t => {
  const { db, api, list, remove, revoked } = await setup(t, [[grant('target')]]);
  const [entry] = (await list()).connections;
  api.listUserGrants = async () => ({ items: [] });
  await remove(entry.id);
  api.listUserGrants = async () => {
    await db.prepare("UPDATE shares SET grant_id='replacement'").run();
    return { items: [grant('target')] };
  };
  await nextHour(db, api);
  assert.ok(await active(db, 'replacement', await connectionId('replacement', 'target')));
  assert.deepEqual(revoked, []);
});

test('concurrent revocations of one grant perform only one KV cleanup', async t => {
  const { remove, revoked, records, list } = await setup(t, [[grant('selected')]]);
  const id = await connectionId(userId, 'selected');
  await Promise.all([remove(id), remove(id)]);
  assert.deepEqual(revoked, [['selected', userId]]);
  assert.deepEqual(await records(), [{ grant_id: userId, connection_id: id }]);
  assert.deepEqual((await list()).connections, []);
});

test('a failed queue write rolls back the denial and never starts KV cleanup', async t => {
  const { db, list, remove, records, revoked } = await setup(t, [[grant('target')]]);
  const [entry] = (await list()).connections;
  await db.prepare(`CREATE TRIGGER refuse_job BEFORE INSERT ON connection_cleanup
    BEGIN SELECT RAISE(ABORT, 'queue unavailable'); END`).run();
  await assert.rejects(remove(entry.id), /queue unavailable/);
  assert.deepEqual(await records(), []);
  assert.deepEqual(revoked, []);
});

test('expiry, share replacement or a failed D1 write prevents KV revocation', async t => {
  const { db, current, remove, records, revoked } = await setup(t, [[grant('selected')]]);
  const row = await current();
  const id = await connectionId(userId, 'selected');
  await db.prepare('UPDATE shares SET expires=unixepoch()').run();
  await remove(id, row);
  await db.prepare("UPDATE shares SET expires=unixepoch()+3600, grant_id='replacement'").run();
  await remove(id, row);
  await db.prepare('UPDATE shares SET grant_id=?').bind(userId).run();
  await db.prepare(`CREATE TRIGGER refuse BEFORE INSERT ON revoked_connections
    BEGIN SELECT RAISE(ABORT, 'refused'); END`).run();
  await assert.rejects(remove(id), /refused/);
  assert.deepEqual(await records(), []);
  assert.deepEqual(revoked, []);
});

test('a failed later KV page cannot produce a partial list or confirm an unknown deletion', async t => {
  const { api, get, remove, revoked, records } = await setup(t);
  api.listUserGrants = async (_, { cursor }) => {
    if (cursor) throw new Error('unavailable');
    return { items: [grant('visible')], cursor: 'next' };
  };
  await assert.rejects(get(), /unavailable/);
  await assert.rejects(remove(await connectionId(userId, 'unknown')), /unavailable/);
  assert.deepEqual(await records(), []);
  assert.deepEqual(revoked, []);
});

test('accepts exactly 1 MiB of UTF-8 JSON and refuses an extra byte without truncating', async t => {
  const metadata = { name: '授'.repeat(75) + '"\\', host: 'app.test' };
  const { api, list, get } = await setup(t, [[grant('probe', { metadata })]]);
  const [sample] = (await list()).connections;
  const count = 2500;
  const max = 1024 * 1024;
  const spare = max - Buffer.byteLength(JSON.stringify({ ...usage, connections: Array(count).fill(sample) }));
  const items = Array.from({ length: count }, (_, i) => {
    const extra = Math.floor(spare / count) + Number(i < spare % count);
    return grant(String(i), { metadata: { ...metadata, host: 'x'.repeat(extra) + metadata.host } });
  });
  api.listUserGrants = async (_, { cursor = 0, limit }) => {
    const end = Number(cursor) + limit;
    return { items: items.slice(Number(cursor), end), cursor: end < count ? String(end) : undefined };
  };
  const response = await get();
  assert.equal(response.status, 200);
  const body = await response.text();
  assert.equal(Buffer.byteLength(body), max);
  assert.equal(JSON.parse(body).connections.length, count);
  items.at(-1).metadata.name += 'x';
  const oversized = await get();
  assert.equal(oversized.status, 503);
  assert.equal(await oversized.text(), '');
});
