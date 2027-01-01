import assert from 'node:assert/strict';
import { randomBytes } from 'node:crypto';
import { test } from 'node:test';
import { openStorage } from '../selfhost/storage.js';
import { admin, join } from '../src/members.js';
import { saveShare } from '../src/shares.js';

const origin = 'https://agenda.example.org';

function setup(t) {
  const storage = openStorage(':memory:', origin);
  t.after(storage.close);
  const { DB } = storage;
  const env = { DB, MBG_ADMIN_TOKEN: randomBytes(32).toString('hex') };
  const request = (path, method, data, revision) => new Request(origin + path, {
    method, body: JSON.stringify(data),
    headers: { authorization: 'Bearer ' + env.MBG_ADMIN_TOKEN, 'content-type': 'application/json',
      ...(revision && { 'if-match': '"' + revision + '"' }) },
  });
  const call = (path, method, data, revision) => admin(request(path, method, data, revision), env, path);
  const list = async () => (await call('/admin/users', 'GET')).json();
  const mode = async (mode, view) => call('/admin/mode', 'PUT', { mode }, (view ?? await list()).revision);
  const create = async (quotaBytes = 500) => {
    const result = await call('/admin/users', 'POST', { name: 'テスト', quotaBytes });
    assert.equal(result.status, 201);
    return result.json();
  };
  const change = (member, method, body, suffix = '') =>
    call('/admin/users/' + member.id + suffix, method, body, member.revision);
  const row = async () => (await list()).users[0];
  const invite = async () => change(await row(), 'POST', undefined, '/invite');
  const register = (code, owner) => join(request('/share/join', 'POST', { code }), DB, owner);
  return { DB, list, mode, create, change, row, invite, register, call };
}

async function stale(result) {
  assert.equal(result.status, 409);
  assert.deepEqual(await result.json(), { error: 'stale' });
}

test('deletion checks the displayed user even when device count and bytes are unchanged', async t => {
  const { DB, mode, create, row, change, register, invite } = setup(t);
  await mode('multi');
  const user = await create();
  const empty = await row();
  assert.equal((await register(user.code, 'old')).status, 204);
  await saveShare(DB, 'old', '{}', true);
  await stale(await change(empty, 'DELETE'));
  const first = await row();
  await saveShare(DB, 'old', '[]', false);
  await stale(await change(first, 'DELETE'));
  const second = await row();
  await DB.prepare("DELETE FROM shares WHERE owner='old'").run();
  await DB.prepare("DELETE FROM member_devices WHERE owner='old'").run();
  const next = await (await invite()).json();
  assert.equal((await register(next.code, 'new')).status, 204);
  await saveShare(DB, 'new', '[]', true);
  assert.equal((await row()).devices, second.devices);
  assert.equal((await row()).usedBytes, second.usedBytes);
  await stale(await change(second, 'DELETE'));
  assert.equal(await DB.prepare('SELECT owner FROM shares').first('owner'), 'new');
  assert.equal((await change(await row(), 'DELETE')).status, 204);
  assert.equal(await DB.prepare('SELECT owner FROM shares').first(), null);
});

test('a stale switch cannot silently open personal enrollment after deletion', async t => {
  const { mode, create, row, change, list } = setup(t);
  await mode('multi');
  await create();
  const view = await list();
  assert.equal((await change(await row(), 'DELETE')).status, 204);
  await stale(await mode('personal', view));
  assert.equal((await list()).mode, 'multi');
  assert.equal((await mode('personal')).status, 204);
});

test('an earlier invite cannot cancel or replace a newly issued code', async t => {
  const { mode, create, row, invite, change, register } = setup(t);
  await mode('multi');
  await create();
  const view = await row();
  const { code } = await (await invite()).json();
  await stale(await change(view, 'DELETE', undefined, '/invite'));
  await stale(await change(view, 'POST', undefined, '/invite'));
  assert.equal((await register(code, 'one')).status, 204);
  const current = await row();
  assert.match(current.revision, /^[0-9a-f]{32}$/);
  await stale(await change({ ...current, revision: undefined }, 'DELETE'));
  await create();
  // Unrelated users do not invalidate an individual confirmation.
  assert.equal((await change(current, 'PUT', { suspended: true })).status, 204);
  await stale(await change(current, 'PUT', { suspended: false }));
});

test('quota cuts allow non-growing updates but not renewal of an expired share before or after cleanup', async t => {
  const { DB, mode, create, row, change, register } = setup(t);
  await mode('multi');
  const { code } = await create();
  await register(code, 'one');
  await saveShare(DB, 'one', '123', true);
  assert.equal((await change(await row(), 'PUT', { quotaBytes: 1 })).status, 204);
  assert.equal((await saveShare(DB, 'one', '456', false)).created, false);
  await DB.prepare('UPDATE shares SET expires=unixepoch()').run();
  for (const create of [false, true]) {
    assert.deepEqual(await saveShare(DB, 'one', '12', create),
      { problem: 'quota', usedBytes: 3, requiredBytes: 2, quotaBytes: 1 });
  }
  assert.equal(await DB.prepare('SELECT snapshot FROM shares').first('snapshot'), '456');
  await DB.prepare('DELETE FROM shares').run();
  assert.equal((await saveShare(DB, 'one', '12', true)).problem, 'quota');
  assert.equal((await saveShare(DB, 'one', '1', true)).created, true);
});

test('a share too large to migrate does not consume the invite or expose member usage', async t => {
  const { DB, mode, create, row, change, register } = setup(t);
  await saveShare(DB, 'one', '{}', true);
  await mode('multi');
  const { code } = await create(1);
  const result = await register(code, 'one');
  assert.equal(result.status, 507);
  assert.deepEqual(await result.json(), { error: 'quota' });
  assert.equal((await row()).devices, 0);
  assert.equal((await register('0'.repeat(32), 'one')).status, 400);
  assert.equal((await change(await row(), 'PUT', { quotaBytes: 2 })).status, 204);
  assert.equal((await register(code, 'one')).status, 204);
  assert.equal((await row()).usedBytes, 2);
});

test('a new device without a snapshot can join an over-quota account but cannot add bytes', async t => {
  const { DB, mode, create, row, change, register, invite } = setup(t);
  await mode('multi');
  await register((await create()).code, 'old');
  await saveShare(DB, 'old', '{}', true);
  await change(await row(), 'PUT', { quotaBytes: 1 });
  const { code } = await (await invite()).json();
  assert.equal((await register(code, 'new')).status, 204);
  assert.equal((await row()).devices, 2);
  assert.equal((await saveShare(DB, 'new', '{}', true)).problem, 'quota');
  assert.equal((await row()).usedBytes, 2);
});

test('the last device can register but no further invitation can be issued', async t => {
  const { DB, mode, create, register, invite } = setup(t);
  await mode('multi');
  const { id } = await create();
  await DB.batch(Array.from({ length: 99 }, (_, i) =>
    DB.prepare('INSERT INTO member_devices VALUES (?,?)').bind('device' + i, id)));
  const last = await invite();
  assert.equal(last.status, 201);
  assert.equal((await register((await last.json()).code, 'last')).status, 204);
  assert.equal((await invite()).status, 409);
  assert.equal(await DB.prepare('SELECT invitation FROM members').first('invitation'), null);
});

test('one creation per request, even with a lost response or concurrent retries', async t => {
  const { mode, call, list, register, change } = setup(t);
  await mode('multi');
  const input = { name: '同名', quotaBytes: 700, requestId: 'a'.repeat(32) };
  const send = body => call('/admin/users', 'POST', body);
  const results = await Promise.all([send(input), send(input)]);
  assert.deepEqual(results.map(r => r.status).sort(), [201, 409]);
  const original = await results.find(r => r.status === 201).json();
  const duplicate = { error: 'already_created' };
  assert.deepEqual(await results.find(r => r.status === 409).json(), duplicate);
  const repeat = await send({ ...input, name: '別名' });
  assert.equal(repeat.status, 409);
  assert.deepEqual(await repeat.json(), duplicate);
  const view = await list();
  assert.equal(view.users.length, 1);
  const [user] = view.users;
  assert.equal(user.requestId, input.requestId);
  assert.equal(user.id, original.id);
  assert.notEqual(user.id, input.requestId);
  assert.equal(user.name, input.name);
  assert.equal(user.inviteId, original.inviteId);
  assert.match(user.inviteId, /^[0-9a-f]{32}$/);
  assert.ok(!JSON.stringify(view).includes(original.code));
  assert.equal((await register(original.code, 'device')).status, 204);
  assert.equal((await send(input)).status, 409);
  const registered = (await list()).users[0];
  assert.equal(registered.requestId, input.requestId);
  assert.equal(registered.inviteId, null);
  assert.equal((await send({ ...input, requestId: 'b'.repeat(32) })).status, 201);
  assert.equal((await list()).users.length, 2);
  assert.equal((await change(registered, 'DELETE')).status, 204);
  assert.ok((await list()).users.every(u => u.requestId !== input.requestId));
  for (const requestId of [null, '', 'A'.repeat(32), 'a'.repeat(31), 1, ['a'.repeat(32)]]) {
    assert.equal((await send({ ...input, requestId })).status, 400);
  }
  assert.equal((await send({ ...input, extra: true })).status, 400);
});

test('invitation identity follows issuance, not expiry time or unrelated user changes', async t => {
  const { mode, create, row, change, invite, register } = setup(t);
  await mode('multi');
  const first = await create();
  assert.match(first.inviteId, /^[0-9a-f]{32}$/);
  assert.equal((await row()).requestId, null);
  await change(await row(), 'PUT', { quotaBytes: 701 });
  assert.equal((await row()).inviteId, first.inviteId);
  const second = await (await invite()).json();
  assert.notEqual(second.inviteId, first.inviteId);
  assert.equal((await row()).inviteId, second.inviteId);
  assert.equal((await register(first.code, 'one')).status, 400);
  await change(await row(), 'DELETE', undefined, '/invite');
  assert.equal((await row()).inviteId, null);
  assert.equal((await register(second.code, 'one')).status, 400);
  await invite();
  await change(await row(), 'PUT', { suspended: true });
  assert.equal((await row()).inviteId, null);
});

test('only live snapshots claim a new personal slot, existing reservations survive expiry', async t => {
  for (const cleaned of [false, true]) {
    const { DB, list, mode } = setup(t);
    await saveShare(DB, 'one', '{}', true);
    await mode('multi');
    await DB.prepare('UPDATE shares SET expires=unixepoch()').run();
    if (cleaned) await DB.prepare('DELETE FROM shares').run();
    assert.equal((await list()).unregistered, 0);
    assert.equal((await mode('personal')).status, 204);
    assert.equal((await list()).personalSlot, 'free');
    assert.equal((await saveShare(DB, 'two', '{}', true)).created, true);
    assert.equal((await list()).personalSlot, 'active');
    await DB.prepare('UPDATE shares SET expires=unixepoch()').run();
    assert.equal((await list()).personalSlot, 'retained');
    await DB.prepare('DELETE FROM shares').run();
    assert.equal((await list()).personalSlot, 'retained');
    assert.equal((await saveShare(DB, 'one', '{}', true)).problem, 'personal_limit');
    assert.equal((await saveShare(DB, 'two', '{}', true)).created, true);
  }
  const { mode, create, list } = setup(t);
  await mode('multi');
  await create();
  assert.equal((await mode('personal')).status, 204);
  assert.equal((await list()).personalSlot, 'member');
});

test('a returning device can claim an empty personal slot by replacing its own expired snapshot', async t => {
  const { DB, list, mode } = setup(t);
  await saveShare(DB, 'one', '{}', true);
  await DB.prepare('UPDATE shares SET expires=unixepoch()').run();
  assert.equal((await mode('personal')).status, 204);
  assert.equal((await list()).personalSlot, 'free');
  assert.equal((await saveShare(DB, 'one', '{}', true)).created, true);
  assert.equal((await list()).personalSlot, 'active');
  assert.equal((await saveShare(DB, 'two', '{}', true)).problem, 'personal_limit');
});

test('a confirmation cannot outlive the visible invitation or the selected personal owner', async t => {
  const { DB, mode, create, row, change, list } = setup(t);
  await saveShare(DB, 'one', '{}', true);
  const old = await list();
  await DB.prepare('UPDATE shares SET expires=unixepoch()').run();
  await stale(await mode('personal', old));
  await mode('multi');
  await create();
  const member = await row();
  // Advance the SQL clock without writing the member or changing its stored revision.
  const prepare = DB.prepare;
  DB.prepare = sql => prepare(sql.replaceAll('unixepoch()', '(unixepoch()+86401)'));
  const expired = await row();
  assert.equal(expired.inviteExpires, null);
  assert.equal(expired.inviteId, null);
  assert.notEqual(expired.revision, member.revision);
  await stale(await change(member, 'PUT', { quotaBytes: 21 }));
  await stale(await change(member, 'DELETE'));
  await stale(await change(member, 'POST', undefined, '/invite'));
  await prepare('UPDATE members SET invitation=NULL, invite_expires=NULL').run();
  await stale(await change(member, 'PUT', { quotaBytes: 21 }));
  assert.equal((await change(await row(), 'PUT', { quotaBytes: 21 })).status, 204);
});

test('cleaning an already expired invite leaves an up-to-date confirmation usable', async t => {
  const { DB, mode, create, change, row } = setup(t);
  await mode('multi');
  await create();
  await DB.prepare('UPDATE members SET invite_expires=unixepoch()-1').run();
  const expired = await row();
  assert.equal(expired.inviteExpires, null);
  await DB.prepare('UPDATE members SET invitation=NULL,invite_expires=NULL WHERE invite_expires<=unixepoch()').run();
  assert.deepEqual(await row(), expired);
  assert.equal((await change(expired, 'PUT', { quotaBytes: 21 })).status, 204);
  await stale(await change(expired, 'DELETE'));
});

test('only an absent member accepts repeat deletion with a stale valid revision', async t => {
  const { mode, create, row, change, list } = setup(t);
  await mode('multi');
  await create();
  const current = await row();
  await stale(await change({ ...current, revision: 'a'.repeat(32) }, 'DELETE'));
  assert.equal((await change(current, 'DELETE')).status, 204);
  assert.equal((await change(current, 'DELETE')).status, 204);
  assert.equal((await change(current, 'DELETE', undefined, '/invite')).status, 204);
  await stale(await change({ ...current, revision: undefined }, 'DELETE'));
  assert.equal((await list()).users.length, 0);
});
