export const lifetime = 30 * 86400;
const maxShares = 1000;
export const maxBytes = 64 * 1024 * 1024;

// Even three UTF-8 bytes per code unit leave room for D1 row metadata.
// Never send half a surrogate pair through the database text bindings.
const partUnits = 512 * 1024;
function splitSnapshot(data) {
  const parts = [];
  if (data.length <= partUnits) return parts;
  for (let start = 0; start < data.length;) {
    let end = Math.min(data.length, start + partUnits);
    const last = data.charCodeAt(end - 1);
    if (end < data.length && last >= 0xd800 && last <= 0xdbff) end--;
    parts.push(data.slice(start, end));
    start = end;
  }
  return parts;
}

// Recheck the current grant, version and (for direct access) token for every
// page. An interrupted read must never mix two generations or return a prefix.
const permitted = `grant_id=?1 AND NOT EXISTS
  (SELECT 1 FROM revoked_connections WHERE grant_id=?1 AND connection_id=?2)
  AND (?3 IS NULL OR EXISTS
    (SELECT 1 FROM current_oauth_grants WHERE grant_id=?1 AND client_key=?3 AND connection_id=?2))
  AND (?4 IS NULL OR NOT EXISTS
    (SELECT 1 FROM current_oauth_grants WHERE grant_id=?1 AND client_key=?4))`;
const authorized = `${permitted} AND (?5 IS NULL OR (read_token=?5 AND token_expires>unixepoch()))`;
export async function readShare(db, grant, tokenHash = null, connection = null, clientKey = null, legacyKey = null) {
  const credentials = [grant, connection, clientKey, legacyKey, tokenHash];
  const version = await db.prepare(`SELECT snapshot FROM live_shares WHERE ${authorized}`)
    .bind(...credentials).first('snapshot');
  if (!version) return null;
  if (!version.startsWith('@')) return JSON.parse(version);
  const count = Number(/^@[0-9a-f-]{36}:(\d+)$/.exec(version)?.[1]);
  if (!Number.isSafeInteger(count) || count < 2) throw new Error('Invalid snapshot version');
  const parts = [];
  while (parts.length < count) {
    const { results } = await db.prepare(`SELECT part, payload FROM share_parts
      WHERE version=?6 AND part>=?7 AND EXISTS
        (SELECT 1 FROM live_shares WHERE ${authorized} AND snapshot=?6)
      ORDER BY part LIMIT 8`).bind(...credentials, version, parts.length).all();
    if (!results.length) {
      if (!await db.prepare(`SELECT 1 FROM live_shares WHERE ${authorized}`).bind(...credentials).first()) return null;
      throw new Error('Snapshot unavailable');
    }
    for (const { part, payload } of results) {
      if (part !== parts.length || part >= count) throw new Error('Incomplete snapshot');
      parts.push(payload);
    }
  }
  return JSON.parse(parts.join(''));
}

export async function active(db, id, connection = null, clientKey = null) {
  return db.prepare(`SELECT 1 FROM live_shares WHERE ${permitted}`).bind(id, connection, clientKey, null).first();
}

// Distinguish a paused member from a retired or individually revoked grant
// using one snapshot, both before and after the provider's KV writes.
export async function exchangeState(db, id, connection, clientKey = null, legacyKey = null) {
  const live = await db.prepare(`SELECT EXISTS(SELECT 1 FROM live_shares WHERE grant_id=?1) AS live
    FROM shares WHERE ${permitted} AND expires>unixepoch()`).bind(id, connection, clientKey, legacyKey).first('live');
  return live === null ? 'retired' : live ? 'active' : 'paused';
}

// A policy decision is evaluated in the same transaction as the write. Never
// infer membership from the number of shares (a device can have an expired one).
const policy = `SELECT s.grant_id, s.expires, s.expires>unixepoch() AS currentShare,
  p.mode='personal' AND p.personal_owner=?1 AS retained, coalesce(z.bytes,0) AS oldBytes,
  coalesce((SELECT sum(sz.bytes) FROM member_devices md JOIN share_sizes sz USING(owner)
    WHERE md.member_id=m.id),0) AS usedBytes, m.quota AS quotaBytes,
  CASE WHEN m.suspended=1 THEN 'suspended'
    WHEN m.id IS NOT NULL OR p.mode='legacy' THEN NULL
    WHEN p.mode='multi' THEN 'invite_required'
    WHEN p.personal_owner=?1 OR (p.personal_owner IS NULL AND NOT EXISTS (SELECT 1 FROM members))
      THEN NULL ELSE 'personal_limit' END AS problem
  FROM server_policy p LEFT JOIN member_devices d ON d.owner=?1 LEFT JOIN members m ON m.id=d.member_id
    LEFT JOIN shares s ON s.owner=?1 LEFT JOIN share_sizes z ON z.owner=?1 WHERE p.id=1`;

export function devicePolicy(db, owner) {
  return db.prepare(policy).bind(owner).first();
}

// Check capacity and apply the replacement in one statement. An active share
// keeps its identity. A concurrent delete must never turn an update into an
// unmetered creation. The batch also captures the exact ID retired by this PUT.
export async function saveShare(db, owner, data, allowCreate, requireGoogle = false) {
  // Avoid sending a new large snapshot to D1 twice. The UPSERT below is
  // still authoritative if an active share disappears after this check.
  if (!allowCreate && data.length > partUnits &&
      !await db.prepare('SELECT 1 FROM shares WHERE owner=? AND expires>unixepoch()').bind(owner).first()) {
    return { needsCreation: true };
  }
  const id = crypto.randomUUID();
  const parts = splitSnapshot(data);
  const snapshot = parts.length ? `@${id}:${parts.length}` : data;
  const encoder = new TextEncoder();
  const bytes = (parts.length ? parts : [data]).reduce((n, piece) => n + encoder.encode(piece).length, 0);
  const [before, write] = await db.batch([
    db.prepare(`SELECT *, EXISTS(SELECT 1 FROM google_links WHERE owner=?1) AS linked
      FROM (${policy})`).bind(owner),
    db.prepare(`INSERT INTO shares (owner, grant_id, snapshot, expires)
      SELECT ?1, ?2, ?3, unixepoch()+?4
      FROM share_usage u CROSS JOIN (${policy}) s
      WHERE u.id=1 AND s.problem IS NULL AND (?5 OR s.expires>unixepoch())
        AND (?9=0 OR EXISTS (SELECT 1 FROM google_links WHERE owner=?1))
        AND (s.grant_id IS NOT NULL OR u.total<?6)
        AND u.bytes-s.oldBytes+?8<=?7
        AND (s.quotaBytes IS NULL OR (s.currentShare AND ?8<=s.oldBytes)
          OR s.usedBytes-s.oldBytes+?8<=s.quotaBytes)
      ON CONFLICT(owner) DO UPDATE SET
        grant_id=CASE WHEN expires<=unixepoch() THEN excluded.grant_id ELSE grant_id END,
        read_token=CASE WHEN expires<=unixepoch() THEN NULL ELSE read_token END,
        token_expires=CASE WHEN expires<=unixepoch() THEN NULL ELSE token_expires END,
        snapshot=excluded.snapshot, expires=excluded.expires, pairing=NULL, pairing_expires=NULL
      RETURNING grant_id, expires`)
      .bind(owner, id, snapshot, lifetime, Number(allowCreate), maxShares, maxBytes, bytes, Number(requireGoogle)),
    // The marker is fresh even on update. A failed capacity check leaves no
    // matching version, and a failed insert rolls back the entire batch.
    ...parts.map((piece, index) => db.prepare(`INSERT INTO share_parts (version, part, payload)
      SELECT ?1, ?2, ?3 WHERE EXISTS (SELECT 1 FROM shares WHERE owner=?4 AND snapshot=?1)`)
      .bind(snapshot, index, piece, owner)),
  ]);
  const previous = before.results[0];
  const saved = write.results[0];
  if (!saved) {
    const { problem, usedBytes, oldBytes, quotaBytes } = previous;
    if (requireGoogle && !previous.linked) return { problem: 'google_required' };
    if (problem) return { problem };
    const requiredBytes = usedBytes - oldBytes + bytes;
    if (quotaBytes !== null && (!previous.currentShare || bytes > oldBytes) && requiredBytes > quotaBytes) {
      return { problem: 'quota', usedBytes, quotaBytes, requiredBytes };
    }
    // The old generation might have expired while the batch was executing.
    const needsCreation = !allowCreate && (!previous.grant_id || !await active(db, previous.grant_id));
    return { needsCreation };
  }
  const created = saved.grant_id === id;
  return { expires: saved.expires, created, retired: created && previous?.grant_id };
}

export async function reportUsage(db, rejected = false) {
  const { total, bytes } = await db.prepare('SELECT total, bytes FROM share_usage WHERE id=1').first();
  const high = total >= maxShares * 0.8 || bytes >= maxBytes * 0.8;
  const usage = { event: 'share_usage', total, bytes, maxShares, maxBytes, high, rejected };
  if (high || rejected) console.warn(usage);
  else console.log(usage);
}
