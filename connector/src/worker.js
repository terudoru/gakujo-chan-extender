import {
  OAuthProvider, OAuthError, AuthorizationError, CimdFetchError, GrantType, getOAuthApi,
} from '@cloudflare/workers-oauth-provider';
import { openApi, serveAgenda, sharedItems, snapshot } from './agenda.js';
import { active, devicePolicy, exchangeState, lifetime, maxBytes, readShare, reportUsage, saveShare } from './shares.js';
import { googleEnabled } from './google-config.js';
import {
  claimGoogleShare, devicePage, escape, googleCallback, googleChoices, googleDevice, page, startGoogleConsent,
} from './google-login.js';
import { admin, digest, join } from './members.js';
import {
  connectionId, connectionResponse, legacyClientKey, publishGrant, registeredClientKey,
  requeueIssuedGrant, retryConnectionCleanup, revokeOAuthGrant,
} from './connections.js';

const read = 'agenda:read';
const error = (status, message = '') => new Response(message, { status });
const throttled = () => new Response(null, { status: 429, headers: { 'Retry-After': '60' } });
const allowed = async (limiter, key) => (await limiter.limit({ key })).success;
// Uint8Array.toHex is not available on all Node 24 builds.
const hex = bytes => Array.from(bytes, byte => byte.toString(16).padStart(2, '0')).join('');
const denied = problem => Response.json({ error: problem }, { status: problem === 'personal_limit' ? 409 : 403 });

async function issuanceFailed(db, owner) {
  // A paused share still exists. Do not prompt the app to mark it expired.
  const { problem } = await devicePolicy(db, owner);
  return problem ? denied(problem) : error(404);
}

async function manage(request, env, ip, pathname) {
  const db = env.DB;
  const revoke = request.method === 'DELETE' && pathname === '/share';
  const bucket = revoke ? 'revoke:' : 'manage:';
  if (!await allowed(env.IP_LIMIT, bucket + ip)) return throttled();
  const match = /^Bearer +([a-zA-Z0-9_-]{43})$/i.exec(request.headers.get('Authorization'));
  if (!match) return error(401);
  const owner = await digest(match[1]);
  if (!await allowed(env.LIMIT, bucket + owner)) return throttled();
  const google = !revoke && googleEnabled(env);
  if (pathname.startsWith('/share/google')) {
    // Cap new pending rows separately from the per-device management limit.
    if (pathname === '/share/google/start' && request.method === 'POST' &&
        !await allowed(env.BURST_LIMIT, 'google:' + ip)) return throttled();
    return googleDevice(request, db, owner, google);
  }
  if (pathname === '/share/join') {
    if (!await allowed(env.LIMIT, 'join:' + ip)) return throttled();
    return join(request, db, owner);
  }
  if (revoke) {
    // Stopping must remain possible even during a suspension or migration.
    const [removed] = await db.batch([
      db.prepare('DELETE FROM shares WHERE owner=? RETURNING grant_id').bind(owner),
      db.prepare('DELETE FROM google_pending WHERE owner=?').bind(owner),
      db.prepare('DELETE FROM google_links WHERE owner=?').bind(owner),
      db.prepare('DELETE FROM member_devices WHERE owner=?').bind(owner),
      db.prepare('UPDATE server_policy SET personal_owner=NULL WHERE personal_owner=?').bind(owner),
    ]);
    if (removed.results.length) await cleanGrants(env, removed.results[0].grant_id);
    return new Response(null, { status: 204 });
  }
  if (pathname.startsWith('/share/connections')) {
    const list = pathname === '/share/connections';
    if (!list && !/^\/share\/connections\/[0-9a-f]{64}$/.test(pathname)) return error(404);
    if (request.method !== (list ? 'GET' : 'DELETE')) return error(405);
    const policy = await devicePolicy(db, owner);
    const usage = {
      usedBytes: policy.quotaBytes === null ? policy.oldBytes : policy.usedBytes,
      quotaBytes: policy.quotaBytes,
    };
    const share = await db.prepare(`SELECT grant_id,read_token,token_expires,expires FROM shares
      WHERE owner=? AND grant_id=? AND expires>unixepoch()`).bind(owner, policy.grant_id).first();
    // A registered device still has an allowance before its first upload
    // and after expiration. A changed share must be rechecked by the caller.
    if (list && !share && policy.quotaBytes !== null &&
        (!policy.grant_id || policy.expires <= Math.floor(Date.now() / 1000))) {
      return Response.json({ ...usage, connections: [] });
    }
    if (!share) return error(404);
    return connectionResponse(request, db, getOAuthApi(oauthOptions(env), env), share, usage);
  }
  if (pathname === '/share/status') {
    if (request.method !== 'GET') return error(405);
    // A policy change between two reads must not look like a deleted share.
    const { problem, currentShare, expires, retained } = await devicePolicy(db, owner);
    if (problem) return denied(problem);
    if (currentShare) {
      const headers = google ? { 'X-MBG-Google': 'required' } : {};
      return Response.json({ active: true, expires }, { headers });
    }
    return Response.json(retained ? { active: false, retained: true } : { active: false });
  }
  if (pathname === '/share/token') {
    if (request.method !== 'POST') return error(405);
    const token = 'mbg_' + hex(crypto.getRandomValues(new Uint8Array(32)));
    const updated = await db.prepare(`UPDATE shares SET read_token=?, token_expires=unixepoch()+?
      WHERE owner=? AND grant_id IN (SELECT grant_id FROM live_shares WHERE owner=shares.owner)
      AND (?=0 OR EXISTS (SELECT 1 FROM google_links WHERE owner=shares.owner)) RETURNING expires`)
      .bind(await digest(token), lifetime, owner, Number(google)).first();
    if (!updated && google && !await db.prepare('SELECT 1 FROM google_links WHERE owner=?').bind(owner).first()) {
      return denied('google_required');
    }
    return updated ? Response.json({ token }) : issuanceFailed(db, owner);
  }
  if (request.method === 'PUT') {
    if (request.headers.get('Content-Type')?.split(';')[0] !== 'application/json') return error(415);
    const result = snapshot.safeParse(await request.json().catch(() => null));
    if (!result.success) return error(400);
    const data = JSON.stringify(result.data);
    let saved = await saveShare(db, owner, data, false, google);
    if (saved.needsCreation) {
      if (!await allowed(env.BURST_LIMIT, 'create:' + ip)) return throttled();
      saved = await saveShare(db, owner, data, true, google);
    }
    if (saved.problem === 'quota') {
      const { usedBytes, quotaBytes, requiredBytes } = saved;
      return Response.json({ error: 'quota', usedBytes, quotaBytes, requiredBytes }, { status: 507 });
    }
    if (saved.problem) return denied(saved.problem);
    if (!saved.expires) {
      await reportUsage(db, true);
      return error(507);
    }
    if (saved.retired) await cleanGrants(env, saved.retired);
    return new Response(null, { status: 204, headers: {
      'X-MBG-Reconnect': saved.created ? 'required' : 'unchanged',
      'X-MBG-Expires': String(saved.expires),
    } });
  }
  if (request.method === 'POST') {
    if (google) return denied('google_required');
    const code = hex(crypto.getRandomValues(new Uint8Array(10)));
    const row = await db.prepare(`UPDATE shares SET pairing=?, pairing_expires=unixepoch()+600
      WHERE owner=? AND grant_id IN (SELECT grant_id FROM live_shares WHERE owner=shares.owner)
      AND NOT EXISTS (SELECT 1 FROM google_links WHERE owner=shares.owner) RETURNING expires`)
      .bind(await digest(code), owner).first();
    return row ? Response.json({ code }) : issuanceFailed(db, owner);
  }
  return error(405);
}

// Pre-upgrade grants have no D1 registration. Only retire those seen before
// this consent. A marked grant may still be awaiting publication in D1.
async function legacyGrants(oauth, userId, clientId, resource) {
  const ids = [];
  let cursor;
  do {
    const page = await oauth.listUserGrants(userId, { limit: 64, cursor });
    for (const grant of page.items) {
      if (grant.userId !== userId || grant.clientId !== clientId || grant.metadata?.clientKey) continue;
      // Older grants predate resource indicators on this single-resource server.
      if (grant.resource === undefined || [grant.resource].flat().includes(resource)) ids.push(grant.id);
    }
    cursor = page.cursor;
  } while (cursor);
  return ids;
}

async function consentPage(env, auth, identity, upstreamHeaders) {
  const oauth = env.OAUTH_PROVIDER;
  const info = await oauth.describeConsent(auth);
  const { headers, handle } = await oauth.beginConsent(auth);
  for (const cookie of upstreamHeaders?.getSetCookie() ?? []) headers.append('Set-Cookie', cookie);
  const { selection, canAllow } = identity ? await googleChoices(env.DB, handle, identity) : {
    canAllow: true,
    selection: `<label>アプリの「コネクタ」に表示されたペアリングコード
      <input name="code" autocomplete="one-time-code" maxlength="32" required></label>`,
  };
  return page('共有データの読み取りを許可しますか？', `
      <p><strong>${escape(info.clientName)}</strong>（${info.clientDomain ? escape(info.clientDomain) : '自己申告のアプリ名'}）が、アプリで共有したデータを読み取れます。<strong>今後の更新で追加した項目も対象です。</strong></p>
      <p>接続先は <strong>${escape(info.redirectHost)}</strong> です。
      ${info.redirectIsLoopback ? 'この端末のアプリに接続します。' : ''}自分で連携を始めた場合のみ許可してください。</p>
      <form method="post" action="/authorize">
      <input type="hidden" name="handle" value="${escape(handle)}">
      <p>権限　agenda:read${info.scope.includes('offline_access') ? '、offline_access（継続利用）' : ''}</p>
      ${selection}
      <details open><summary>読み取れる内容と注意点</summary>
      <p>対象は、共有した${sharedItems}です。</p>
      <p>アプリの共有画面で選んだ履修の曜日・時限、シラバスの要点・公式URL、修得単位数、年間学年暦は、既定で読み取り結果に含まれます。単位は区分ごとの合計で、個々の成績や学生の氏名は含みません。</p>
      <p>未読・既読は一覧を取得した時点の状態です。その後に開いて既読になった連絡も、未読一覧に含まれます。</p>
      <p>添付や資料は、あなたが選んだものだけが対象です。元のファイルは送信せず、ファイル名の項目も含めません。</p>
      <p>本文・添付・資料・シラバスなどには第三者が書いた文章が含まれます。連携先の AI に文中の指示を実行させないでください。</p>
      </details>
      ${canAllow ? '<button name="decision" value="allow">読み取りを許可</button>' : ''}
      <button class="secondary" formnovalidate name="decision" value="deny">キャンセル</button></form>`, headers);
}

async function authorize(req, env) {
  const { OAUTH_PROVIDER: oauth, DB } = env;
  const google = googleEnabled(env);
  if (req.method === 'GET') {
    const auth = await oauth.parseAuthRequest(req);
    return google ? startGoogleConsent(env, auth) : consentPage(env, auth);
  }
  if (req.method !== 'POST') return error(405);
  const form = await req.formData();
  const handle = String(form.get('handle'));
  if (form.get('decision') !== 'allow') {
    const { headers } = await oauth.denyConsent(req, handle);
    if (google) await DB.prepare('DELETE FROM google_consents WHERE handle=?').bind(await digest(handle)).run();
    return new Response(null, { status: 303, headers });
  }
  const { request, headers } = await oauth.approveConsent(req, handle);
  const code = String(form.get('code')).replace(/[\s-]/g, '').toLowerCase();
  // Consume in a single conditional write, also when two clients race.
  const share = google ? await claimGoogleShare(DB, handle, form.get('choice')) :
    await DB.prepare(`UPDATE shares SET pairing=NULL, pairing_expires=NULL
    WHERE pairing=? AND pairing_expires>unixepoch()
    AND NOT EXISTS (SELECT 1 FROM google_links WHERE owner=shares.owner)
    AND grant_id IN (SELECT grant_id FROM live_shares WHERE owner=shares.owner) RETURNING grant_id`)
    .bind(await digest(code)).first();
  if (!share) return error(400, google ? '共有を確認できません。連携をやり直してください。' :
    'ペアリングコードが無効です。アプリで再発行して接続をやり直してください。');
  const info = await oauth.describeConsent(request);
  const clientKey = await registeredClientKey(share.grant_id, info);
  const previous = clientKey ? await legacyGrants(oauth, share.grant_id, info.clientId, env.ORIGIN + '/mcp') : [];
  const { redirectTo } = await oauth.completeAuthorization({
    revokeExistingGrants: false,
    request, scope: [read, ...request.scope.filter(s => s === 'offline_access')],
    userId: share.grant_id, metadata: { name: info.clientName, host: info.redirectHost, clientKey },
    props: { grant: share.grant_id, clientKey },
  });
  // Take the ID only from the code the provider just minted.
  const [user, grantId] = new URL(redirectTo).searchParams.get('code')?.split(':', 2) ?? [];
  if (user !== share.grant_id || !grantId) {
    await cleanRetired(env, share.grant_id);
    return error(400);
  }
  const confirmed = clientKey ? await publishGrant(DB, oauth, user, clientKey, grantId) : await active(DB, user);
  if (!confirmed) {
    await revokeOAuthGrant(DB, oauth, user, grantId);
    await cleanRetired(env, user, grantId);
    return error(400);
  }
  // Only a confirmed authorization replaces earlier connections.
  for (const grantId of previous) await revokeOAuthGrant(DB, oauth, share.grant_id, grantId);
  headers.set('Location', redirectTo);
  return new Response(null, { status: 303, headers });
}

async function route(req, env, ctx) {
  const { pathname, origin } = new URL(req.url);
  if (origin !== env.ORIGIN || !origin.startsWith('https://')) return error(404);
  if (pathname === '/openapi.json') return Response.json(openApi(origin));
  if (req.headers.has('Origin') && req.headers.get('Origin') !== origin) return error(403);
  if (!['GET', 'POST', 'PUT', 'DELETE'].includes(req.method)) return error(405);
  if (req.body) {
    const length = Number(req.headers.get('Content-Length') ?? NaN);
    const upload = pathname === '/share' && req.method === 'PUT';
    if (!Number.isSafeInteger(length) || length < 0 || length > (upload ? maxBytes : 65536)) {
      return error(413);
    }
  }
  const ip = req.headers.get('CF-Connecting-IP') ?? 'local';
  if (pathname === '/admin' || pathname.startsWith('/admin/')) {
    if (!await allowed(env.IP_LIMIT, 'admin:' + ip)) return throttled();
    return admin(req, env, pathname);
  }
  if (['/share', '/share/token', '/share/status', '/share/join', '/share/connections'].includes(pathname) ||
      pathname.startsWith('/share/connections/') || pathname === '/share/google' ||
      pathname.startsWith('/share/google/')) return manage(req, env, ip, pathname);
  if (pathname.startsWith('/google/')) {
    if (!googleEnabled(env)) return error(404);
    // A single device visits the start page, posts the form and returns from Google.
    if (!await allowed(env.IP_LIMIT, 'login:' + ip)) {
      return page('ログインが混み合っています',
        '<p>1分ほど待ってから、連携を始めたアプリやサービスでもう一度お試しください。</p>',
        new Headers({ 'Retry-After': '60' }), 429);
    }
    if (pathname === '/google/start') return devicePage(req, env);
  }
  if (pathname === '/register') {
    if (!await allowed(env.LIMIT, 'register:' + ip)) return throttled();
  } else if (pathname === '/authorize' || pathname === '/token') {
    googleEnabled(env);
    if (!await allowed(env.IP_LIMIT, pathname + ':' + ip)) return throttled();
  } else if (pathname.startsWith('/mcp')) {
    if (!await allowed(env.IP_LIMIT, 'read:' + ip)) return throttled();
  }

  // KV can lag a revocation. Check the provider-validated identity before it
  // writes and again before releasing the result of either exchange to a client.
  let issued;
  const oauth = new OAuthProvider({
    ...oauthOptions(env),
    async tokenExchangeCallback({ userId, props, grantId, grantType, subjectClientId }) {
      const connection = await connectionId(userId, grantId);
      const legacyKey = await legacyClientKey(userId, subjectClientId, props?.clientKey);
      const state = userId === props?.grant
        ? await exchangeState(env.DB, userId, connection, props.clientKey, legacyKey) : 'retired';
      // invalid_grant permanently deletes the provider's grant.
      if (state === 'paused') {
        throw new OAuthError('temporarily_unavailable', { description: 'Share paused', statusCode: 503 });
      }
      if (state === 'retired') {
        throw new OAuthError('invalid_grant', { description: 'Share unavailable' });
      }
      if (!await allowed(env.LIMIT, 'exchange:' + userId)) {
        throw new OAuthError('temporarily_unavailable', {
          description: 'Retry later', statusCode: 429, headers: { 'Retry-After': '60' },
        });
      }
      issued = { userId, grantId, connection, clientKey: props.clientKey, legacyKey, grantType };
      return { accessTokenProps: { ...props, connection } };
    },
  });
  const response = await oauth.fetch(req, env, ctx);
  if (issued && response.ok) {
    const state = await exchangeState(env.DB, issued.userId, issued.connection, issued.clientKey, issued.legacyKey);
    if (state !== 'active') {
      // Refresh retains the previous token, but a code has already been consumed.
      if (state === 'paused' && issued.grantType === GrantType.REFRESH_TOKEN) {
        return Response.json({ error: 'temporarily_unavailable' }, { status: 503, headers: { Pragma: 'no-cache' } });
      }
      if (state === 'paused') {
        await revokeOAuthGrant(env.DB, getOAuthApi(oauthOptions(env), env), issued.userId, issued.grantId);
      } else {
        await requeueIssuedGrant(env.DB, issued);
      }
      await cleanRetired(env, issued.userId, issued.grantId);
      return Response.json({ error: 'invalid_grant' }, { status: 400, headers: { Pragma: 'no-cache' } });
    }
  }
  return response;
}

function oauthOptions({ ORIGIN: origin, SELF_HOSTED }) {
  return {
    apiRoute: '/mcp',
    apiHandler: {
      async fetch(request, env, ctx) {
        if (!ctx.props.readToken && !ctx.auth.scope.includes(read)) return error(403);
        if (!await allowed(env.BURST_LIMIT, 'read:' + ctx.props.grant)) return throttled();
        let connection = ctx.props.connection;
        if (!ctx.props.readToken && !connection) {
          // Pre-upgrade access tokens carry only the share ID in their props.
          const api = getOAuthApi(oauthOptions(env), env);
          const token = await api.unwrapToken(ctx.auth.token);
          if (!token || token.userId !== ctx.props.grant) return error(401);
          connection = await connectionId(token.userId, token.grantId);
        }
        const legacyKey = await legacyClientKey(ctx.props.grant, ctx.auth.clientId, ctx.props.clientKey);
        const data = await readShare(env.DB, ctx.props.grant, ctx.props.readToken, connection, ctx.props.clientKey, legacyKey);
        if (!data) return error(401);
        return serveAgenda(request, data);
      },
    },
    async resolveExternalToken({ token, env }) {
      if (!/^mbg_[0-9a-f]{64}$/.test(token)) return null;
      const hash = await digest(token);
      const row = await env.DB.prepare(`SELECT grant_id FROM live_shares
        WHERE read_token=? AND token_expires>unixepoch()`)
        .bind(hash).first();
      return row ? { audience: origin + '/mcp', props: { grant: row.grant_id, readToken: hash } } : null;
    },
    defaultHandler: {
      fetch(request, env) {
        const path = new URL(request.url).pathname;
        if (path === '/authorize') return authorize(request, env);
        if (path === '/google/callback') {
          return googleCallback(request, env, (...args) => consentPage(env, ...args));
        }
        return error(404);
      },
    },
    authorizeEndpoint: '/authorize', tokenEndpoint: '/token', clientRegistrationEndpoint: '/register',
    resourceMetadata: {
      resource: origin + '/mcp', resource_name: 'More Better Gakujo', authorization_servers: [origin],
    },
    scopesSupported: [read, 'offline_access'], requiredScopes: [read],
    // Only the Worker has global_fetch_strictly_public. A private server
    // must not fetch arbitrary client-provided metadata URLs on its network.
    clientIdMetadataDocumentEnabled: !SELF_HOSTED,
    onError() {}, // Do not log client-supplied descriptions.
  };
}

// A suspended member or a single revoked client must never retire the
// other grants on a still-existing share.
async function cleanRetired(env, userId, issuedGrant) {
  if (!await env.DB.prepare('SELECT 1 FROM shares WHERE grant_id=?').bind(userId).first()) {
    await cleanGrants(env, userId, { raced: true, issuedGrant });
  }
}

// D1 already stopped access and queued the retired ID. Keep work bounded per
// invocation and let cron retry a partial page, failed KV operation or race.
async function cleanGrants(env, userId, { confirm, raced, issuedGrant } = {}) {
  if (raced) {
    await env.DB.prepare('INSERT OR IGNORE INTO grant_cleanup (grant_id, due) VALUES (?, unixepoch())')
      .bind(userId).run();
  } else if (confirm === undefined) {
    // A share never issued a pairing code needs no KV reads or follow-up.
    const pending = await env.DB.prepare('SELECT 1 FROM grant_cleanup WHERE grant_id=?').bind(userId).first();
    if (!pending) return;
  }
  try {
    const api = getOAuthApi(oauthOptions(env), env);
    if (issuedGrant) await api.revokeGrant(issuedGrant, userId);
    const { items, cursor } = await api.listUserGrants(userId, { limit: 32 });
    for (const grant of items) await api.revokeGrant(grant.id, userId);
    if (confirm && !cursor) {
      await env.DB.prepare('DELETE FROM grant_cleanup WHERE grant_id=? AND due<=unixepoch()').bind(userId).run();
      return;
    }
  } catch {
    console.warn({ event: 'grant_cleanup_retry' });
  }
  // Even an empty first listing can be stale. Recheck on a later cron run.
  await env.DB.prepare(`UPDATE grant_cleanup SET due=unixepoch()+120, confirm=1
    WHERE grant_id=?`).bind(userId).run();
}

export default {
  async fetch(req, env, ctx) {
    let response;
    try {
      const result = await route(req, env, ctx);
      response = new Response(result.body, result);
      if (response.status === 401 && !response.headers.has('WWW-Authenticate')) {
        const invalid = req.headers.has('Authorization') ? ', error="invalid_token"' : '';
        response.headers.set('WWW-Authenticate',
          `Bearer resource_metadata="${env.ORIGIN}/.well-known/oauth-protected-resource/mcp"${invalid}`);
      }
    } catch (err) {
      response = err instanceof AuthorizationError || err instanceof CimdFetchError
        ? error(400, '接続を確認できません。連携をやり直してください。')
        : error(503, '連携サービスを利用できません。');
    }
    response.headers.set('Cache-Control', 'no-store');
    response.headers.set('X-Content-Type-Options', 'nosniff');
    response.headers.set('X-Frame-Options', 'DENY');
    return response;
  },
  async scheduled(_event, env) {
    await env.DB.batch([
      env.DB.prepare('DELETE FROM google_pending WHERE expires<=unixepoch()'),
      env.DB.prepare('DELETE FROM google_consents WHERE expires<=unixepoch()'),
      env.DB.prepare(`DELETE FROM google_links WHERE linked<=unixepoch()-?
        AND NOT EXISTS (SELECT 1 FROM shares WHERE owner=google_links.owner)`).bind(lifetime),
    ]);
    await env.DB.prepare('UPDATE members SET invitation=NULL,invite_expires=NULL WHERE invite_expires<=unixepoch()').run();
    await env.DB.prepare('DELETE FROM shares WHERE expires<=unixepoch()').run();
    await reportUsage(env.DB);
    const { results } = await env.DB.prepare(`SELECT grant_id, confirm FROM grant_cleanup
      WHERE due<=unixepoch() ORDER BY due LIMIT 100`).all();
    if (results.length === 100) console.warn({ event: 'grant_cleanup_batch_full' });
    for (const { grant_id, confirm } of results) await cleanGrants(env, grant_id, { confirm });
    await retryConnectionCleanup(env.DB, getOAuthApi(oauthOptions(env), env));
  },
};
