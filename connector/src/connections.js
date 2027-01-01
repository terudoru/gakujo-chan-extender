const encoder = new TextEncoder();
const maxResponseBytes = 1024 * 1024;
const now = () => Math.floor(Date.now() / 1000);

// A token rotation or a new share must never reuse a previous management ID.
async function opaqueId(type, userId, key) {
  const input = encoder.encode(JSON.stringify([type, userId, key]));
  const hash = new Uint8Array(await crypto.subtle.digest('SHA-256', input));
  return Array.from(hash, byte => byte.toString(16).padStart(2, '0')).join('');
}

export async function connectionId(userId, grantId) {
  return opaqueId('oauth', userId, grantId);
}

export function registeredClientKey(userId, info) {
  // Multiple installations may use the same metadata document.
  return info.clientDomain ? null : opaqueId('client', userId, info.clientId);
}

// Legacy grants lack the server-issued marker. Use only the provider's
// authenticated client ID to check if a later consent replaced them.
export function legacyClientKey(userId, clientId, clientKey) {
  return clientKey === undefined && clientId ? opaqueId('client', userId, clientId) : null;
}

export async function publishGrant(db, api, userId, clientKey, grantId) {
  if (!validGrantId(grantId)) throw new TypeError('Invalid OAuth grant ID');
  const id = await connectionId(userId, grantId);
  // Read the exact predecessor in the same transaction as the guarded
  // replacement. KV may omit it or include another consent still in flight.
  const [before, write] = await db.batch([
    db.prepare('SELECT connection_id, provider_id FROM current_oauth_grants WHERE grant_id=? AND client_key=?')
      .bind(userId, clientKey),
    db.prepare(`INSERT INTO current_oauth_grants (grant_id, client_key, connection_id, provider_id)
      SELECT grant_id, ?2, ?3, ?4 FROM live_shares WHERE grant_id=?1 AND NOT EXISTS
        (SELECT 1 FROM revoked_connections WHERE grant_id=?1 AND connection_id=?3)
      ON CONFLICT(grant_id, client_key) DO UPDATE SET
        connection_id=excluded.connection_id, provider_id=excluded.provider_id RETURNING 1`)
      .bind(userId, clientKey, id, grantId),
  ]);
  if (!write.results.length) return false;
  const old = before.results[0];
  if (old?.connection_id) await cleanConnection(db, api, userId, old.connection_id, old.provider_id);
  return true;
}

function oauthDetails(id, { metadata, clientId, redirectUri, createdAt }) {
  // The client supplies its display name. Keep it to one line and drop
  // formatting controls and any unpaired surrogate at the length boundary.
  const name = typeof metadata?.name === 'string' && metadata.name !== clientId
    ? metadata.name.slice(0, 80).replace(/[\p{Cc}\p{Cf}\p{Cs}\p{Zl}\p{Zp}]/gu, ' ').trim() : '';
  let host = metadata?.host;
  if (!host && typeof redirectUri === 'string') {
    // Legacy grants have no display metadata. Never expose a full callback URL.
    try { host = new URL(redirectUri).hostname; } catch { host = ''; }
  }
  return {
    id, type: 'oauth', name: name && !name.includes('://') ? name : 'OAuth',
    host: typeof host === 'string' && host.length <= 253 && /^(?:[a-z0-9.-]+|\[[a-f0-9:]+\])$/i.test(host) ? host : '',
    createdAt: Number.isSafeInteger(createdAt) && createdAt >= 0 && createdAt <= now() ? createdAt : null,
  };
}

function validGrantId(id) {
  return typeof id === 'string' && id.length > 0 && !id.includes(':');
}

async function* grantPages(api, userId) {
  let cursor;
  do {
    const page = await api.listUserGrants(userId, { limit: 64, cursor });
    const time = now();
    const active = page.items.filter(grant => grant.userId === userId &&
      validGrantId(grant.id) &&
      (grant.expiresAt === undefined || (Number.isSafeInteger(grant.expiresAt) && grant.expiresAt > time)));
    if (active.length) {
      yield await Promise.all(active.map(async grant => ({ grant, id: await connectionId(userId, grant.id) })));
    }
    cursor = page.cursor;
  } while (cursor);
}

async function listConnections(db, api, share, tokenId, { usedBytes, quotaBytes }) {
  const connections = [];
  const result = { usedBytes, quotaBytes, connections };
  let bytes = encoder.encode(JSON.stringify(result)).length;
  function add(connection) {
    bytes += encoder.encode(JSON.stringify(connection)).length + (connections.length ? 1 : 0);
    connections.push(connection);
  }
  if (tokenId && share.token_expires > now()) {
    add({ id: tokenId, type: 'token', name: '読み取り専用トークン', host: '', createdAt: null });
  }
  const seen = new Map();
  for await (const page of grantPages(api, share.grant_id)) {
    // Bound the D1 lookup to this page even for a long-lived share with
    // many previous revocations. KV can still list revoked grants.
    const clients = Object.fromEntries(page.map(({ id, grant }) => [id, grant.metadata?.clientKey ?? null]));
    const legacy = Object.fromEntries(await Promise.all(page.map(async ({ id, grant }) =>
      [id, await legacyClientKey(share.grant_id, grant.clientId, grant.metadata?.clientKey)])));
    const { results } = await db.prepare(`SELECT r.connection_id, c.connection_id IS NULL AS missing
      FROM revoked_connections r LEFT JOIN connection_cleanup c USING(grant_id, connection_id)
      WHERE r.grant_id=?1 AND r.connection_id IN (SELECT key FROM json_each(?2))
      UNION ALL SELECT j.key, 0 FROM json_each(?2) j WHERE j.value IS NOT NULL AND NOT EXISTS
        (SELECT 1 FROM current_oauth_grants WHERE grant_id=?1 AND client_key=j.value AND connection_id=j.key)
      UNION ALL SELECT j.key, 0 FROM json_each(?3) j WHERE j.value IS NOT NULL AND EXISTS
        (SELECT 1 FROM current_oauth_grants WHERE grant_id=?1 AND client_key=j.value)`)
      .bind(share.grant_id, JSON.stringify(clients), JSON.stringify(legacy)).all();
    const hidden = new Set(results.map(row => row.connection_id));
    // Older denials have no job. Requeue only grants still seen in KV and
    // recheck the generation in the write without rescheduling active jobs.
    const unqueued = new Set(results.filter(row => row.missing).map(row => row.connection_id));
    const missing = page.filter(item => unqueued.has(item.id));
    if (missing.length) {
      const ids = Object.fromEntries(missing.map(({ id, grant }) => [id, grant.id]));
      await db.prepare(`INSERT INTO connection_cleanup (grant_id, connection_id, provider_id)
        SELECT ?1, j.key, j.value FROM json_each(?2) j
        WHERE EXISTS (SELECT 1 FROM shares WHERE grant_id=?1 AND expires>unixepoch())
          AND EXISTS (SELECT 1 FROM revoked_connections WHERE grant_id=?1 AND connection_id=j.key)
        ON CONFLICT(grant_id, connection_id) DO NOTHING`).bind(share.grant_id, JSON.stringify(ids)).run();
    }
    for (const { grant, id } of page) {
      if (hidden.has(id) || seen.has(id)) continue;
      seen.set(id, legacy[id]);
      add(oauthDetails(id, grant));
      // A partial list would make omitted services appear disconnected.
      if (bytes > maxResponseBytes) return new Response(null, { status: 503 });
    }
  }
  if (seen.size) {
    // An earlier page may have contained a grant replaced while fetching
    // a later one. Recheck the bounded result in a single D1 snapshot.
    const ids = JSON.stringify(Object.fromEntries(seen));
    const [, stale] = await db.batch([
      db.prepare(`INSERT OR IGNORE INTO listed_connections (grant_id, connection_id)
        SELECT s.grant_id, j.key FROM shares s, json_each(?1) j
        WHERE s.grant_id=?2 AND s.expires>unixepoch()`).bind(ids, share.grant_id),
      db.prepare(`SELECT j.key AS id FROM json_each(?1) j WHERE NOT EXISTS
        (SELECT 1 FROM shares WHERE grant_id=?2 AND expires>unixepoch()) OR EXISTS
        (SELECT 1 FROM revoked_connections WHERE grant_id=?2 AND connection_id=j.key) OR EXISTS
        (SELECT 1 FROM current_oauth_grants WHERE grant_id=?2 AND client_key=j.value)`).bind(ids, share.grant_id),
    ]);
    const removed = new Set(stale.results.map(row => row.id));
    if (removed.size) result.connections = connections.filter(item => !removed.has(item.id));
  }
  return Response.json(result);
}

async function findGrantId(api, userId, id) {
  for await (const page of grantPages(api, userId)) {
    const match = page.find(item => item.id === id);
    if (match) return match.grant.id;
  }
}

async function cleanConnection(db, api, userId, id, grantId) {
  try {
    // A missing grant on this replica is not proof of deletion. Keep the
    // job until revokeGrant succeeds or the whole generation is retired.
    grantId ??= await findGrantId(api, userId, id);
    if (!grantId) return;
    // Recheck after pagination and remember the exact grant for retries
    // even if a subsequent list fails or KV cleanup only partially succeeds.
    const pending = await db.prepare(`UPDATE connection_cleanup SET provider_id=?3
      WHERE grant_id=?1 AND connection_id=?2 AND EXISTS
        (SELECT 1 FROM shares WHERE grant_id=?1 AND expires>unixepoch()) RETURNING due`)
      .bind(userId, id, grantId).first();
    if (!pending) return;
    await api.revokeGrant(grantId, userId);
    await db.prepare('DELETE FROM connection_cleanup WHERE grant_id=? AND connection_id=? AND due=?')
      .bind(userId, id, pending.due).run();
  } catch {
    console.warn({ event: 'connection_cleanup_failed' });
  }
}

// A provider write may have recreated credentials after the original cleanup.
// Give the new job a distinct due time so an in-flight cleanup cannot clear it.
export async function requeueIssuedGrant(db, { userId, connection, grantId }) {
  await db.prepare(`INSERT INTO connection_cleanup (grant_id, connection_id, provider_id)
    SELECT grant_id, connection_id, ?3 FROM revoked_connections
    WHERE grant_id=?1 AND connection_id=?2
    ON CONFLICT(grant_id, connection_id) DO UPDATE SET
      provider_id=excluded.provider_id, due=max(excluded.due, connection_cleanup.due+1)`)
    .bind(userId, connection, grantId).run();
}

export async function retryConnectionCleanup(db, api) {
  // Move each job behind the other due jobs before touching KV. Even a
  // persistent failure or interrupted run must let the next job advance.
  for (let i = 0; i < 16; i++) {
    const job = await db.prepare(`UPDATE connection_cleanup SET due=unixepoch()+120
      WHERE rowid=(SELECT rowid FROM connection_cleanup WHERE due<=unixepoch() ORDER BY due, rowid LIMIT 1)
      RETURNING grant_id, connection_id, provider_id`).first();
    if (!job) return;
    await cleanConnection(db, api, job.grant_id, job.connection_id, job.provider_id);
  }
}

// Authorization can have a provider grant ID before it is visible in a
// listing. Only the first revocation of an unexpired generation owns cleanup.
export async function revokeOAuthGrant(db, api, userId, grantId) {
  if (!validGrantId(grantId)) throw new TypeError('Invalid OAuth grant ID');
  const id = await connectionId(userId, grantId);
  const recorded = await db.prepare(`INSERT INTO revoked_connections (grant_id, connection_id)
    SELECT grant_id, ? FROM shares WHERE grant_id=? AND expires>unixepoch()
    ON CONFLICT(grant_id, connection_id) DO NOTHING RETURNING connection_id`)
    .bind(id, userId).first();
  if (recorded) await cleanConnection(db, api, userId, id, grantId);
}

async function revokeConnection(db, api, share, tokenId, id) {
  const userId = share.grant_id;
  if (id === tokenId) {
    await db.prepare(`UPDATE shares SET read_token=NULL, token_expires=NULL
      WHERE grant_id=? AND read_token=? AND expires>unixepoch() AND token_expires>unixepoch()`)
      .bind(userId, share.read_token).run();
    return;
  }
  // A listed ID is already verified. Deny it before any fallible KV call.
  const recorded = await db.prepare(`INSERT INTO revoked_connections (grant_id, connection_id)
    SELECT l.grant_id, l.connection_id FROM listed_connections l JOIN shares USING(grant_id)
    WHERE l.grant_id=? AND l.connection_id=? AND expires>unixepoch()
    ON CONFLICT(grant_id, connection_id) DO NOTHING RETURNING connection_id`)
    .bind(userId, id).first();
  if (recorded) return cleanConnection(db, api, userId, id);
  if (await db.prepare('SELECT 1 FROM revoked_connections WHERE grant_id=? AND connection_id=?')
    .bind(userId, id).first()) return;
  // Never enqueue arbitrary IDs supplied by a client.
  const grantId = await findGrantId(api, userId, id);
  if (grantId) await revokeOAuthGrant(db, api, userId, grantId);
}

// The caller has authenticated the owner and checked method, path and expiry.
export async function connectionResponse(request, db, api, share, usage) {
  const tokenId = share.read_token && await opaqueId('token', share.grant_id, share.read_token);
  if (request.method === 'GET') return listConnections(db, api, share, tokenId, usage);
  if (request.method !== 'DELETE') return new Response(null, { status: 405 });
  const id = new URL(request.url).pathname.split('/').at(-1);
  await revokeConnection(db, api, share, tokenId, id);
  return new Response(null, { status: 204 });
}
