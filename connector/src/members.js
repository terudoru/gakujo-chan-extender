import { timingSafeEqual } from 'node:crypto';
import { adminPage } from './admin-page.js';
import { maxBytes } from './shares.js';

const response = status => new Response(null, { status });
const jsonBody = async request => {
  if (request.headers.get('content-type')?.split(';')[0] !== 'application/json') return null;
  const data = await request.json().catch(() => null);
  return data && typeof data === 'object' && !Array.isArray(data) ? data : null;
};
const quota = value => Number.isSafeInteger(value) && value > 0 && value <= maxBytes;
const validName = value => typeof value === 'string' && value.trim() && value.length <= 50 &&
  !/[\p{Cc}\p{Cf}\p{Cs}]/u.test(value);

const unregistered = `SELECT owner FROM shares WHERE expires>unixepoch() AND NOT EXISTS
  (SELECT 1 FROM member_devices d WHERE d.owner=shares.owner)`;

// The clock can change a confirmation without firing a database trigger.
// Include the visible state in the opaque 32-hex versions (at most 1,000 shares).
const directoryRevision = `(SELECT substr(revision,1,29) || printf('%03x',(SELECT count(*) FROM (${unregistered})))
  FROM admin_revisions WHERE subject='')`;
const memberRevision = `substr(revision,1,31) || CASE WHEN invite_expires>unixepoch() THEN '1' ELSE '0' END`;

// Match the operator's confirmation in the mutation itself. The subsequent
// read only explains a rejected write, it never authorizes a retry.
const confirmed = `(SELECT subject FROM admin_revisions JOIN members ON id=subject
  WHERE subject=? AND ${memberRevision}=?)`;
const stale = () => Response.json({ error: 'stale' }, { status: 409 });
async function conflict(db, subject, revision) {
  const current = subject
    ? await db.prepare(`SELECT ${memberRevision} AS revision FROM admin_revisions JOIN members ON id=subject
        WHERE subject=?`).bind(subject).first()
    : await db.prepare(`SELECT ${directoryRevision} AS revision`).first();
  return current?.revision === revision ? response(409) : stale();
}

async function list(db) {
  const [settings, members] = await db.batch([
    db.prepare(`SELECT mode, ${directoryRevision} AS revision,
      CASE WHEN EXISTS (SELECT 1 FROM members) THEN 'member'
        WHEN personal_owner IS NULL THEN 'free'
        WHEN EXISTS (SELECT 1 FROM shares WHERE owner=personal_owner AND expires>unixepoch()) THEN 'active'
        ELSE 'retained' END AS personalSlot,
      (SELECT count(*) FROM (${unregistered})) AS unregistered
      FROM server_policy WHERE id=1`),
    db.prepare(`SELECT id, ${memberRevision} AS revision, name, created_at AS createdAt, quota AS quotaBytes, suspended,
      coalesce(used,0) AS usedBytes, coalesce(devices,0) AS devices,
      request_id AS requestId, CASE WHEN invite_expires>unixepoch() THEN invite_id END AS inviteId,
      CASE WHEN invite_expires>unixepoch() THEN invite_expires END AS inviteExpires
      FROM members JOIN admin_revisions ON subject=id
      LEFT JOIN member_receipts r ON id=r.member_id
      LEFT JOIN member_usage u ON id=u.member_id ORDER BY created_at DESC, id`),
  ]);
  const { personalSlot, ...policy } = settings.results[0];
  return Response.json({ ...policy, ...(policy.mode === 'personal' && { personalSlot }),
    users: members.results.map(user => ({ ...user, suspended: !!user.suspended })) });
}

async function changeMode(db, body, revision) {
  if (!body || Object.keys(body).length !== 1 || !['personal', 'multi'].includes(body.mode)) return response(400);
  // Selecting personal never merges identities. Hold the first slot even
  // when a previously selected device has temporarily expired.
  const result = await db.prepare(`UPDATE server_policy SET mode=?1,
    personal_owner=CASE WHEN ?1='personal' THEN coalesce(personal_owner,(${unregistered} LIMIT 1)) END
    WHERE id=1 AND ${directoryRevision}=?2 AND (?1='multi' OR
      (SELECT count(*) FROM members)+(SELECT count(*) FROM (${unregistered}))<=1)
    RETURNING mode`).bind(body.mode, revision).first();
  return result ? response(204) : conflict(db, '', revision);
}

async function invite(db, id, body, revision) {
  const requestId = id ? null : body?.requestId;
  if (!id && (!body || !quota(body.quotaBytes) || !validName(body.name) ||
      Object.keys(body).length !== (requestId === undefined ? 2 : 3) ||
      (requestId !== undefined && (typeof requestId !== 'string' || !/^[0-9a-f]{32}$/.test(requestId))))) {
    return response(400);
  }
  const memberId = id ?? crypto.randomUUID();
  const code = crypto.randomUUID().replaceAll('-', '');
  const hash = await digest(code);
  // Creation, claiming the request ID and reading the trigger-generated invite ID
  // must all observe the same write. A duplicate never rotates or replays the code.
  const write = id
    ? db.prepare(`UPDATE members SET invitation=?, invite_expires=unixepoch()+86400
      WHERE id=${confirmed} AND suspended=0 AND
        (SELECT count(*) FROM member_devices WHERE member_id=members.id)<100`).bind(hash, id, revision)
    : db.prepare(`INSERT INTO members(id,name,quota,invitation,invite_expires)
      SELECT ?,?,?,?,unixepoch()+86400 FROM server_policy
      WHERE id=1 AND mode='multi' AND (SELECT count(*) FROM members)<1000
        AND NOT EXISTS (SELECT 1 FROM member_receipts WHERE request_id=?)`)
      .bind(memberId, body.name.trim(), body.quotaBytes, hash, requestId ?? null);
  const statements = [write];
  if (requestId) {
    statements.push(db.prepare('UPDATE member_receipts SET request_id=? WHERE member_id=?')
      .bind(requestId, memberId));
  }
  statements.push(db.prepare(`SELECT id, invite_expires AS expires, invite_id AS inviteId
    FROM members JOIN member_receipts ON id=member_id
    WHERE (id=? AND invitation=?) OR request_id=?`).bind(memberId, hash, requestId ?? null));
  const [row] = (await db.batch(statements)).at(-1).results;
  if (row && row.id !== memberId) return Response.json({ error: 'already_created' }, { status: 409 });
  if (row) return Response.json({ ...row, code }, { status: 201 });
  return id ? conflict(db, id, revision) : response(409);
}

async function changeUser(db, id, data, revision) {
  if (!data || Object.keys(data).length !== 1) return response(400);
  let result;
  if (typeof data.suspended === 'boolean') {
    result = await db.prepare(`UPDATE members SET suspended=? WHERE id=${confirmed} RETURNING id`)
      .bind(Number(data.suspended), id, revision).first();
  } else if (quota(data.quotaBytes)) {
    result = await db.prepare(`UPDATE members SET quota=? WHERE id=${confirmed} RETURNING id`)
      .bind(data.quotaBytes, id, revision).first();
  } else return response(400);
  return result ? response(204) : stale();
}

export async function admin(request, env, path) {
  const key = env.MBG_ADMIN_TOKEN;
  if (typeof key !== 'string' || !/^[0-9a-f]{64}$/.test(key)) return response(404);
  const { method } = request;
  if (path === '/admin') return method === 'GET' ? adminPage() : response(405);
  const credential = /^Bearer ([0-9a-f]{64})$/.exec(request.headers.get('authorization'));
  const encoder = new TextEncoder();
  if (!credential || !timingSafeEqual(encoder.encode(credential[1]), encoder.encode(key))) return response(401);
  const db = env.DB;
  if (path === '/admin/users') {
    if (method === 'GET') return list(db);
    if (method === 'POST') return invite(db, null, await jsonBody(request));
    return response(405);
  }
  const revision = /^"([0-9a-f]{32})"$/.exec(request.headers.get('If-Match'))?.[1];
  if (path === '/admin/mode') {
    if (method !== 'PUT') return response(405);
    return revision ? changeMode(db, await jsonBody(request), revision) : stale();
  }
  const match = /^\/admin\/users\/([0-9a-f-]{36})(\/invite)?$/.exec(path);
  if (!match) return response(404);
  const [, id, invitation] = match;
  if (method !== 'DELETE' && method !== (invitation ? 'POST' : 'PUT')) return response(405);
  if (!revision) return stale();
  if (method === 'POST') return invite(db, id, null, revision);
  if (method === 'PUT') return changeUser(db, id, await jsonBody(request), revision);
  // remove_member deletes all devices and snapshots and queues all grants.
  const sql = invitation ? 'UPDATE members SET invitation=NULL,invite_expires=NULL' : 'DELETE FROM members';
  const changed = await db.prepare(`${sql} WHERE id=${confirmed} RETURNING id`).bind(id, revision).first();
  if (!changed && await db.prepare('SELECT 1 FROM members WHERE id=?').bind(id).first()) return stale();
  return response(204);
}

export const digest = async value => {
  const bytes = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(value));
  return Array.from(new Uint8Array(bytes), b => b.toString(16).padStart(2, '0')).join('');
};

export async function join(request, db, owner) {
  if (request.method !== 'POST') return response(405);
  const data = await jsonBody(request);
  if (!data || Object.keys(data).length !== 1 || typeof data.code !== 'string' ||
      !/^[0-9a-f]{32}$/.test(data.code)) return response(400);
  const code = await digest(data.code);
  // The trigger erases the invitation only after this device is accepted.
  // Never attach an existing device to another member, or move a snapshot
  // exceeding the recipient's remaining budget.
  const [before, attached, over] = await db.batch([
    db.prepare(`SELECT mode, m.suspended FROM server_policy p LEFT JOIN member_devices d ON d.owner=?
      LEFT JOIN members m ON m.id=d.member_id WHERE p.id=1`).bind(owner),
    db.prepare(`INSERT INTO member_devices(owner,member_id)
      SELECT ?1,m.id FROM members m
      WHERE m.invitation=?2 AND m.invite_expires>unixepoch() AND m.suspended=0
        AND NOT EXISTS (SELECT 1 FROM member_devices WHERE owner=?1)
        AND (SELECT count(*) FROM member_devices WHERE member_id=m.id)<100
        AND NOT EXISTS (SELECT 1 FROM share_sizes WHERE owner=?1 AND bytes>0 AND
          bytes+coalesce((SELECT used FROM member_usage WHERE member_id=m.id),0)>m.quota)
      RETURNING member_id`).bind(owner, code),
    db.prepare(`SELECT m.suspended=0 AND coalesce(u.devices,0)<100 AND z.bytes>0 AND
        coalesce(u.used,0)+z.bytes>m.quota AS overQuota
      FROM members m LEFT JOIN member_usage u ON m.id=u.member_id LEFT JOIN share_sizes z ON z.owner=?
      WHERE m.invitation=? AND m.invite_expires>unixepoch()`).bind(owner, code),
  ]);
  if (attached.results.length) return response(204);
  const { suspended, mode } = before.results[0];
  if (suspended) return Response.json({ error: 'suspended' }, { status: 403 });
  if (suspended === 0 || mode === 'legacy') return response(409);
  if (over.results[0]?.overQuota) return Response.json({ error: 'quota' }, { status: 507 });
  if (over.results.length) return response(409);
  return response(400);
}
