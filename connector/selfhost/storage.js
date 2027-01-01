import { readFileSync } from 'node:fs';
import { DatabaseSync } from 'node:sqlite';

// Keep every statement, including COMMIT, in the same synchronous turn.
function transaction(db, work) {
  db.exec('BEGIN IMMEDIATE');
  try {
    const result = work();
    db.exec('COMMIT');
    return result;
  } catch (error) {
    if (db.isTransaction) db.exec('ROLLBACK');
    throw error;
  }
}

// The Worker uses plain positional placeholders, except for saveShare's
// numbered parameters. Bind those by name so repeated ?1 shares one value.
function shareDatabase(db) {
  function execute({ statement, args }) {
    const results = statement.all(...args).map(row => ({ ...row }));
    return { success: true, results };
  }

  return {
    prepare(sql) {
      const statement = db.prepare(sql);
      function bind(...values) {
        const args = /\?\d/.test(sql)
          ? [Object.fromEntries(values.map((value, i) => [`?${i + 1}`, value]))]
          : values;
        return {
          statement, args, bind,
          async first(column) {
            const row = statement.get(...args);
            if (!row) return null;
            return column === undefined ? { ...row } : row[column];
          },
          async all() { return execute(this); },
          async run() { return execute(this); },
        };
      }
      return bind();
    },
    async batch(statements) {
      return transaction(db, () => statements.map(execute));
    },
  };
}

const now = () => Math.floor(Date.now() / 1000);

function oauthKV(db) {
  const read = db.prepare(`SELECT value FROM oauth_kv
    WHERE name=? AND (expiration IS NULL OR expiration>?)`);
  const write = db.prepare(`INSERT OR REPLACE INTO oauth_kv (name, value, metadata, expiration)
    VALUES (?, ?, ?, ?)`);
  const remove = db.prepare('DELETE FROM oauth_kv WHERE name=?');
  // BINARY ordering: 0xff is above every UTF-8 byte, so the index covers
  // exactly this literal prefix, including any SQL wildcard characters.
  const page = db.prepare(`SELECT name, metadata, expiration FROM oauth_kv
    WHERE name>=? AND name<? || x'ff' AND name>?
      AND (expiration IS NULL OR expiration>?) ORDER BY name LIMIT ?`);

  return {
    async get(key, options = {}) {
      const type = typeof options === 'string' ? options : options.type ?? 'text';
      if (type !== 'text' && type !== 'json') throw new TypeError('Unsupported OAuth KV type');
      const row = read.get(key, now());
      if (!row) return null;
      return type === 'json' ? JSON.parse(row.value) : row.value;
    },
    async put(key, value, { metadata, expiration, expirationTtl } = {}) {
      if (typeof value !== 'string') throw new TypeError('OAuth KV requires string values');
      if (expirationTtl !== undefined) {
        if (expiration !== undefined || !Number.isSafeInteger(expirationTtl)) {
          throw new TypeError('Invalid OAuth KV expirationTtl');
        }
        expiration = now() + expirationTtl;
      }
      if (expiration !== undefined && !Number.isSafeInteger(expiration)) {
        throw new TypeError('Invalid OAuth KV expiration');
      }
      write.run(key, value, JSON.stringify(metadata) ?? null, expiration ?? null);
    },
    async delete(key) {
      remove.run(key);
    },
    async list({ prefix = '', cursor = '', limit = 1000 } = {}) {
      if (!Number.isInteger(limit) || limit < 1 || limit > 1000) throw new RangeError('Invalid OAuth KV limit');
      const rows = page.all(prefix, prefix, cursor, now(), limit + 1);
      const keys = rows.slice(0, limit).map(({ name, metadata, expiration }) => ({
        name,
        ...(metadata !== null && { metadata: JSON.parse(metadata) }),
        ...(expiration !== null && { expiration }),
      }));
      // revokeGrant deletes a page before asking for the next one.
      return rows.length > limit
        ? { keys, list_complete: false, cursor: keys.at(-1).name }
        : { keys, list_complete: true };
    },
  };
}

export function openStorage(filename, origin) {
  if (filename !== ':memory:' && !filename.endsWith('.sqlite')) throw new TypeError('Expected a .sqlite file');
  if (typeof origin !== 'string' || !origin) throw new TypeError('Missing origin');
  const db = new DatabaseSync(filename);
  try {
    transaction(db, () => {
      db.exec(`CREATE TABLE IF NOT EXISTS selfhost (
        id INTEGER PRIMARY KEY CHECK (id=1), origin TEXT NOT NULL
      )`);
      db.prepare('INSERT OR IGNORE INTO selfhost (id, origin) VALUES (1, ?)').run(origin);
      if (db.prepare('SELECT origin FROM selfhost WHERE id=1').get().origin !== origin) {
        throw new Error('Database belongs to a different origin');
      }
      db.exec(readFileSync(new URL('../schema.sql', import.meta.url), 'utf8'));
      db.exec(`CREATE TABLE IF NOT EXISTS oauth_kv (
        name TEXT PRIMARY KEY, value TEXT NOT NULL, metadata TEXT, expiration INTEGER
      ) WITHOUT ROWID;
      CREATE INDEX IF NOT EXISTS oauth_expiry ON oauth_kv(expiration) WHERE expiration IS NOT NULL;`);
    });
    const purge = db.prepare('DELETE FROM oauth_kv WHERE expiration<=?');
    return {
      DB: shareDatabase(db),
      OAUTH_KV: oauthKV(db),
      purgeExpired: () => purge.run(now()).changes,
      close: () => db.close(),
    };
  } catch (error) {
    db.close();
    throw error;
  }
}
