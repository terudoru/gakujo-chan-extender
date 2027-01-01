import assert from 'node:assert/strict';
import { mkdtempDisposable } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { DatabaseSync } from 'node:sqlite';
import { test } from 'node:test';
import { openStorage } from '../selfhost/storage.js';
import { active, maxBytes, readShare, saveShare } from '../src/shares.js';

const origin = 'https://agenda.example.org';
function setup(t) {
  const storage = openStorage(':memory:', origin);
  t.after(storage.close);
  return storage;
}

test('saveShare preserves live grants and retires expired grants with their read tokens', async t => {
  const { DB } = setup(t);
  const save = (snapshot, create) => saveShare(DB, 'owner', snapshot, create);
  const usage = () => DB.prepare('SELECT total, bytes FROM share_usage').first();
  assert.deepEqual(await save('{}', false), { needsCreation: true });
  const created = await save('{}', true);
  assert.equal(created.created, true);
  const id = await DB.prepare('SELECT grant_id FROM shares').first('grant_id');
  assert.ok(await active(DB, id));
  assert.equal(await DB.prepare('UPDATE shares SET read_token=?, token_expires=expires WHERE owner=? RETURNING expires')
    .bind('read', 'owner').first('expires'), created.expires);
  await DB.prepare('UPDATE shares SET pairing=?, pairing_expires=unixepoch()+600').bind('code').run();
  const consume = DB.prepare(`UPDATE shares SET pairing=NULL, pairing_expires=NULL
    WHERE pairing=? AND pairing_expires>unixepoch() AND expires>unixepoch() RETURNING grant_id`).bind('code');
  assert.deepEqual(await consume.first(), { grant_id: id });
  assert.equal(await consume.first(), null);

  const data = '{"title":"授業"}';
  assert.equal((await save(data, false)).created, false);
  assert.deepEqual(await usage(), { total: 1, bytes: Buffer.byteLength(data) });
  assert.equal(await DB.prepare('SELECT grant_id FROM shares WHERE read_token=?').bind('read').first('grant_id'), id);
  await DB.prepare('UPDATE shares SET expires=0').run();
  assert.equal(await active(DB, id), null);
  assert.deepEqual(await save('{}', false), { needsCreation: true });
  assert.equal((await save('{}', true)).retired, id);
  const pending = await DB.prepare('SELECT grant_id, confirm FROM grant_cleanup WHERE due<=unixepoch()').all();
  assert.deepEqual(pending.results, [{ grant_id: id, confirm: 0 }]);
  assert.deepEqual(await DB.prepare('SELECT read_token, token_expires FROM shares').first(),
    { read_token: null, token_expires: null });
  const revoke = DB.prepare('DELETE FROM shares WHERE owner=? RETURNING grant_id').bind('owner');
  const retired = await revoke.first('grant_id');
  assert.ok(retired && retired !== id);
  assert.equal(await active(DB, retired), null);
  assert.equal(await revoke.first('grant_id'), null);
  assert.deepEqual(await usage(), { total: 0, bytes: 0 });
});

test('split snapshots preserve Unicode and roll back on quota rejection or write failure', async t => {
  const { DB } = setup(t);
  const prefix = '{"body":"';
  const row = { body: 'a'.repeat(512 * 1024 - prefix.length - 1) + '😀後半' };
  const data = JSON.stringify(row);
  const save = text => saveShare(DB, 'owner', text, false);
  await saveShare(DB, 'owner', data, true);
  const id = await DB.prepare('SELECT grant_id FROM shares').first('grant_id');
  const bytes = Buffer.byteLength(data);
  const count = () => DB.prepare('SELECT count(*) AS n FROM share_parts').first('n');
  assert.equal(await count(), 2);
  assert.equal((await readShare(DB, id)).body === row.body, true);
  assert.equal(await DB.prepare('SELECT bytes FROM share_usage').first('bytes'), bytes);
  // Simulate a full database. Replacing a split version at equal size is OK.
  await DB.prepare('UPDATE share_usage SET bytes=?').bind(maxBytes).run();
  const updated = data.replace('後半', '変更');
  assert.equal((await save(updated)).created, false);
  assert.deepEqual(await save(data + ' '), { needsCreation: false });
  assert.equal(await count(), 2);
  await DB.prepare(`CREATE TRIGGER refuse_part BEFORE INSERT ON share_parts
    WHEN NEW.part=1 BEGIN SELECT RAISE(ABORT, 'write interrupted'); END`).run();
  await assert.rejects(save(data), /write interrupted/);
  assert.equal(await count(), 2);
  assert.equal((await readShare(DB, id)).body.endsWith('😀変更'), true);
  assert.equal(await DB.prepare('SELECT bytes FROM share_usage').first('bytes'), maxBytes);
  await DB.prepare('DELETE FROM share_parts WHERE part=1').run();
  await assert.rejects(readShare(DB, id), /unavailable/);
});

test('a multi-page read stops on token rotation, revocation or replacement', async t => {
  const { DB } = setup(t);
  const big = JSON.stringify({ body: 'a'.repeat(4 * 1024 * 1024) });
  for (const action of ['rotate', 'replace', 'revoke']) {
    await saveShare(DB, 'owner', big, true);
    const id = await DB.prepare("UPDATE shares SET read_token='old', token_expires=expires RETURNING grant_id")
      .first('grant_id');
    let pages = 0;
    const delayed = {
      prepare(sql) {
        const query = DB.prepare(sql);
        if (!sql.includes('FROM share_parts')) return query;
        return { bind: (...args) => ({ async all() {
          const result = await query.bind(...args).all();
          if (++pages === 1) {
            if (action === 'replace') await saveShare(DB, 'owner', '{}', false);
            if (action === 'revoke') await DB.prepare('DELETE FROM shares').run();
            if (action === 'rotate') await DB.prepare("UPDATE shares SET read_token='new'").run();
          }
          return result;
        } }) };
      },
    };
    assert.equal((await readShare(DB, id, 'old')).body.length, 4 * 1024 * 1024);
    const result = readShare(delayed, id, 'old');
    if (action === 'replace') await assert.rejects(result, /unavailable/);
    else assert.equal(await result, null);
    assert.equal(pages, 2);
  }
});

test('a failed batch rolls back earlier RETURNING writes and triggers, then releases the transaction', async t => {
  const { DB } = setup(t);
  await saveShare(DB, 'owner', '{}', true);
  const change = DB.prepare('UPDATE shares SET snapshot=?, pairing=? RETURNING snapshot').bind('new', 'code');
  await assert.rejects(DB.batch([
    change,
    DB.prepare("INSERT INTO shares (owner, grant_id, snapshot, expires) VALUES ('owner', 'other', '{}', 0)"),
  ]), /UNIQUE/);
  assert.deepEqual(await DB.prepare('SELECT snapshot, pairing FROM shares').first(), { snapshot: '{}', pairing: null });
  assert.equal(await DB.prepare('SELECT bytes FROM share_usage').first('bytes'), 2);
  assert.equal(await DB.prepare('SELECT 1 FROM grant_cleanup').first(), null);
  const [write, read] = await DB.batch([change, DB.prepare('SELECT bytes FROM share_usage')]);
  assert.deepEqual(write.results, [{ snapshot: 'new' }]);
  assert.deepEqual(read.results, [{ bytes: 3 }]);
});

test('split snapshot usage and per-page access include member and connection state', async t => {
  const { DB } = setup(t);
  await DB.prepare("UPDATE server_policy SET mode='multi'").run();
  const big = JSON.stringify({ body: 'あ'.repeat(5 * 1024 * 1024) });
  const size = Buffer.byteLength(big);
  await DB.prepare("INSERT INTO members(id,name,quota) VALUES ('member','fixture',?)").bind(size + 2).run();
  await DB.prepare("INSERT INTO member_devices VALUES('first','member'),('second','member')").run();
  await saveShare(DB, 'first', big, true);
  await saveShare(DB, 'second', '{}', true);
  const id = await DB.prepare("SELECT grant_id FROM shares WHERE owner='first'").first('grant_id');
  const usage = () => DB.prepare('SELECT used FROM member_usage').first('used');
  assert.equal(await usage(), size + 2);
  assert.equal((await saveShare(DB, 'second', '[] ', false)).problem, 'quota');
  assert.equal((await saveShare(DB, 'first', big + ' ', false)).problem, 'quota');
  assert.equal(await usage(), size + 2);
  const interrupt = fn => {
    let pages = 0;
    return {
      prepare(sql) {
        const query = DB.prepare(sql);
        if (!sql.includes('FROM share_parts')) return query;
        return { bind: (...args) => ({ async all() {
          const result = await query.bind(...args).all();
          if (++pages === 1) await fn();
          return result;
        } }) };
      },
    };
  };
  const suspended = interrupt(() => DB.prepare('UPDATE members SET suspended=1').run());
  assert.equal(await readShare(suspended, id), null);
  assert.equal(await active(DB, id), null);
  assert.equal((await saveShare(DB, 'first', '{}', false)).problem, 'suspended');
  await DB.prepare('UPDATE members SET suspended=0').run();
  const revoked = interrupt(() => DB.prepare("INSERT INTO revoked_connections VALUES(?,'denied')").bind(id).run());
  assert.equal(await readShare(revoked, id, null, 'denied'), null);
  assert.ok(await active(DB, id, 'allowed'));
  assert.equal((await readShare(DB, id, null, 'allowed')).body.length, 5 * 1024 * 1024);
  await DB.prepare("DELETE FROM members WHERE id='member'").run();
  for (const table of ['shares', 'share_parts', 'member_devices', 'revoked_connections']) {
    assert.equal(await DB.prepare('SELECT count(*) AS n FROM ' + table).first('n'), 0);
  }
  assert.deepEqual(await DB.prepare('SELECT total,bytes FROM share_usage').first(), { total: 0, bytes: 0 });
  assert.equal((await saveShare(DB, 'first', '{}', true)).problem, 'invite_required');
});

test('a restart retains shares, KV and the initial origin, even after a refused open', async t => {
  await using dir = await mkdtempDisposable(join(tmpdir(), 'mbg-storage-'));
  const file = join(dir.path, 'connector.sqlite');
  const first = openStorage(file, origin);
  const metadata = { clientId: 'client', resource: [origin + '/mcp'] };
  try {
    await saveShare(first.DB, 'owner', '{}', true);
    await first.OAUTH_KV.put('grant:u:g', '{"id":"g"}', { metadata });
  } finally {
    first.close();
  }
  const close = t.mock.method(DatabaseSync.prototype, 'close');
  assert.throws(() => openStorage(file, 'https://other.example.org'), /origin/);
  assert.equal(close.mock.callCount(), 1);
  const second = openStorage(file, origin);
  try {
    assert.equal(await second.DB.prepare('SELECT snapshot FROM shares').first('snapshot'), '{}');
    assert.deepEqual(await second.DB.prepare('SELECT total, bytes FROM share_usage').first(), { total: 1, bytes: 2 });
    assert.equal(await second.OAUTH_KV.get('grant:u:g'), '{"id":"g"}');
    assert.deepEqual(await second.OAUTH_KV.get('grant:u:g', { type: 'json' }), { id: 'g' });
    assert.deepEqual((await second.OAUTH_KV.list()).keys, [{ name: 'grant:u:g', metadata }]);
  } finally {
    second.close();
  }
});

test('KV hides both kinds of expiry at the deadline and purges only expired KV rows', async t => {
  const { DB, OAUTH_KV: kv, purgeExpired } = setup(t);
  let time = 1000;
  t.mock.method(Date, 'now', () => time * 1000);
  await saveShare(DB, 'owner', '{}', true);
  await DB.prepare('UPDATE shares SET expires=0').run();
  await kv.put('absolute', '1', { expiration: 1060 });
  await kv.put('relative', '2', { expirationTtl: 61 });
  await kv.put('replaced', '3', { expirationTtl: 60, metadata: { old: true } });
  await kv.put('replaced', '4');
  assert.equal(await kv.get('absolute', 'json'), 1);
  time = 1060;
  assert.equal(await kv.get('absolute'), null);
  assert.deepEqual((await kv.list()).keys, [{ name: 'relative', expiration: 1061 }, { name: 'replaced' }]);
  assert.equal(purgeExpired(), 1);
  time++;
  assert.equal(await kv.get('relative', { type: 'json' }), null);
  assert.equal(purgeExpired(), 1);
  assert.equal(purgeExpired(), 0);
  assert.equal(await kv.get('replaced'), '4');
  assert.equal(await DB.prepare('SELECT count(*) AS n FROM shares').first('n'), 1);
});

test('revoking tokens can delete each sorted page without skipping keys or matching another prefix', async t => {
  const { OAUTH_KV: kv } = setup(t);
  const prefix = 'token:u_%:g:';
  for (const suffix of ['😀', 'a', 'あ', 'Z']) await kv.put(prefix + suffix, '{}');
  await kv.put(prefix + 'A', '{}', { expiration: 1 });
  const others = ['Token:u_%:g:Z', 'token:u12:g:a', 'token:u_%:gg:a'];
  for (const name of others) await kv.put(name, '{}');
  const first = await kv.list({ prefix, limit: 2 });
  assert.equal(first.list_complete, false);
  assert.ok(first.cursor);
  assert.deepEqual(first.keys.map(k => k.name), [prefix + 'Z', prefix + 'a']);
  await Promise.all(first.keys.map(k => kv.delete(k.name)));
  const last = await kv.list({ prefix, limit: 2, cursor: first.cursor });
  assert.equal(last.list_complete, true);
  assert.deepEqual(last.keys.map(k => k.name), [prefix + 'あ', prefix + '😀']);
  await Promise.all(last.keys.map(k => kv.delete(k.name)));
  assert.deepEqual((await kv.list()).keys.map(k => k.name), others);
  assert.equal(await kv.get(prefix + 'Z'), null);
});
