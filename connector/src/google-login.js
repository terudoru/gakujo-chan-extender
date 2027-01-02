import { authorizationErrorRedirect } from '@cloudflare/workers-oauth-provider';
import { digest } from './members.js';
import { googleAuthorization, googleIdentity, randomToken } from './google-oidc.js';
import { lifetime } from './shares.js';

const token = /^[A-Za-z0-9_-]{43}$/;
const empty = status => new Response(null, { status });
export const escape = text => text.replace(/[&<>"']/g, c => '&#' + c.charCodeAt(0) + ';');

export function page(title, body, headers = new Headers(), status = 200) {
  headers.set('Content-Type', 'text/html; charset=utf-8');
  // Keep Origin on form submissions without sending callback parameters
  // to third parties. There are no scripts, images or external styles.
  headers.set('Referrer-Policy', 'same-origin');
  headers.set('Content-Security-Policy', "default-src 'none'; style-src 'unsafe-inline'; base-uri 'none'; frame-ancestors 'none'");
  return new Response(`<!doctype html><html lang="ja"><meta charset="utf-8">
    <meta name="viewport" content="width=device-width, initial-scale=1">
    <title>${title} | More Better Gakujo</title>
    <style>
    *{box-sizing:border-box}body{margin:0;background:#f4f7f6;color:#18332c;font:1rem/1.65 system-ui,sans-serif;overflow-wrap:anywhere}
    main{max-width:34rem;margin:4vh auto;padding:1.5rem 1.7rem;background:white;border:1px solid #dde6e2;border-radius:16px}
    header{font-weight:650;color:#16644d}h1{font-size:1.35rem;line-height:1.45;margin:.65rem 0 1rem}
    p{margin:.8rem 0}details{font-size:.93rem}summary{cursor:pointer}
    .number{letter-spacing:.15em;font:700 1.7rem monospace;color:#16644d}
    button,input{font:inherit}button{width:100%;font-weight:600;border:0;border-radius:10px;color:white;background:#16644d;padding:.65rem;margin-top:.7rem;cursor:pointer}
    button+button,.secondary{color:#194d40;background:#eef4f1}
    input:not([type=radio]){width:100%;border:1px solid #83988d;padding:.6rem;border-radius:8px}
    label{display:block;margin:.65rem 0}fieldset{min-width:0;border:1px solid #b5c9c3;border-radius:10px;margin:1rem 0}
    @media(max-width:36rem){body{background:white}main{margin:0;padding:1.2rem;border:0}}
    </style><main><header>More Better Gakujo</header><h1>${title}</h1>${body}</main></html>`,
  { status, headers });
}

function redirect(location, headers) {
  headers.set('Location', location);
  headers.set('Referrer-Policy', 'no-referrer');
  return new Response(null, { status: 303, headers });
}

const invalid = () => page('ログインを確認できませんでした',
  '<p>有効期限が切れたか、操作が取り消されました。元のアプリからもう一度お試しください。</p>', new Headers(), 400);

export async function googleDevice(req, db, owner, enabled) {
  const path = new URL(req.url).pathname;
  if (path === '/share/google' && req.method === 'GET') {
    const link = await db.prepare('SELECT label FROM google_links WHERE owner=?').bind(owner).first();
    if (!enabled && link) return empty(503);
    return Response.json({ required: enabled, linked: !!link, ...link });
  }
  if (!enabled) return empty(404);
  if (path === '/share/google/start' && req.method === 'POST') {
    const ticket = randomToken();
    const attempt = randomToken();
    const comparison = String(crypto.getRandomValues(new Uint32Array(1))[0] % 1000000).padStart(6, '0');
    const label = '端末 ' + crypto.randomUUID().slice(0, 8).toUpperCase();
    const row = await db.prepare(`INSERT INTO google_pending(owner,attempt,ticket,label,comparison)
      VALUES (?1,?2,?3,coalesce((SELECT label FROM google_links WHERE owner=?1),?4),?5)
      ON CONFLICT(owner) DO UPDATE SET attempt=excluded.attempt, ticket=excluded.ticket,
        comparison=excluded.comparison,label=excluded.label,expires=excluded.expires,
        state=NULL,browser=NULL,subject=NULL,email=NULL RETURNING label`)
      .bind(owner, await digest(attempt), await digest(ticket), label, comparison).first();
    return Response.json({ ticket, attempt, label: row.label, comparison });
  }
  if (req.method !== 'POST' || !['/share/google/check', '/share/google/confirm', '/share/google/cancel'].includes(path)) {
    return empty(405);
  }
  const data = await req.json().catch(() => null);
  if (typeof data?.attempt !== 'string' || !token.test(data.attempt)) return empty(400);
  const hash = await digest(data.attempt);
  if (path === '/share/google/cancel') {
    await db.prepare('DELETE FROM google_pending WHERE owner=? AND attempt=?').bind(owner, hash).run();
    return empty(204);
  }
  if (path === '/share/google/check') {
    const row = await db.prepare(`SELECT email FROM google_pending WHERE owner=? AND attempt=? AND expires>unixepoch()`)
      .bind(owner, hash).first();
    return row ? row.email ? Response.json(row) : empty(202) : empty(410);
  }

  // A successful browser callback alone never links a device. Only a
  // confirmation from the original device may commit this exact attempt.
  const [linked, consumed] = await db.batch([
    db.prepare(`INSERT INTO google_links(owner,subject,label)
      SELECT owner,subject,label FROM google_pending p WHERE owner=? AND attempt=?
      AND expires>unixepoch() AND subject IS NOT NULL AND
      ((SELECT count(*) FROM google_links WHERE subject=p.subject)<20 OR
        EXISTS(SELECT 1 FROM google_links WHERE owner=p.owner AND subject=p.subject))
      ON CONFLICT(owner) DO UPDATE SET linked=unixepoch() WHERE subject=excluded.subject
      RETURNING label`).bind(owner, hash),
    db.prepare(`DELETE FROM google_pending WHERE owner=? AND attempt=? AND subject IS NOT NULL
      AND expires>unixepoch() RETURNING label`).bind(owner, hash),
  ]);
  if (linked.results.length) return empty(204);
  return empty(consumed.results.length ? 409 : 410);
}

function cookieName(hash) {
  return '__Host-mbg-google-' + hash.slice(0, 24);
}

export async function devicePage(req, env) {
  const db = env.DB;
  if (req.method === 'GET') {
    const ticket = new URL(req.url).searchParams.get('ticket');
    if (!token.test(ticket)) return invalid();
    const pending = await db.prepare(`SELECT label,comparison FROM google_pending
      WHERE ticket=? AND expires>unixepoch()`).bind(await digest(ticket)).first();
    if (!pending) return invalid();
    return page('アプリの番号と一致しますか？', `<p>${escape(pending.label)}</p>
      <p class="number">${escape(pending.comparison)}</p>
      <p>自分のアプリで操作を始め、同じ番号が表示されている場合だけ続けてください。他の人から届いたリンクなら閉じてください。</p>
      <form method="post" action="/google/start"><input type="hidden" name="ticket" value="${ticket}">
      <button>Google でログイン</button></form>`);
  }
  if (req.method !== 'POST' || req.headers.get('Origin') !== env.ORIGIN) return empty(403);
  const ticket = (await req.formData()).get('ticket');
  if (!token.test(ticket)) return invalid();
  const state = 'app.' + randomToken();
  const hash = await digest(state);
  const verifier = randomToken();
  const started = await db.prepare(`UPDATE google_pending SET ticket=NULL,state=?,browser=?
    WHERE ticket=? AND expires>unixepoch() RETURNING owner`)
    .bind(hash, await digest(verifier), await digest(ticket)).first();
  if (!started) return invalid();
  const headers = new Headers({
    'Set-Cookie': cookieName(hash) + '=' + verifier + '; Path=/; HttpOnly; Secure; SameSite=Lax; Max-Age=600',
  });
  return redirect(await googleAuthorization(env, state, await digest('nonce:' + verifier), verifier), headers);
}

export async function startGoogleConsent(env, auth) {
  const nonce = randomToken();
  const verifier = randomToken();
  const { state, headers } = await env.OAUTH_PROVIDER.beginUpstream(auth, { data: { nonce, verifier } });
  return redirect(await googleAuthorization(env, state, nonce, verifier), headers);
}

export async function googleCallback(req, env, consent) {
  if (req.method !== 'GET') return empty(405);
  const params = new URL(req.url).searchParams;
  const state = params.get('state');
  const code = params.get('code');
  if (!state || params.getAll('state').length !== 1 || params.getAll('code').length > 1) return invalid();
  try {
    if (state.startsWith('app.')) {
      const hash = await digest(state);
      const name = cookieName(hash);
      const verifier = req.headers.get('Cookie')?.split(/;\s*/).find(s => s.startsWith(name + '='))?.slice(name.length + 1);
      if (!token.test(verifier)) return invalid();
      const row = await env.DB.prepare(`UPDATE google_pending SET browser=NULL WHERE state=?
        AND browser=? AND expires>unixepoch() RETURNING owner`).bind(hash, await digest(verifier)).first();
      if (!row || !code || params.has('error')) return invalid();
      const { subject, email } = await googleIdentity(env, code, await digest('nonce:' + verifier), verifier);
      const saved = await env.DB.prepare(`UPDATE google_pending SET state=NULL,subject=?,email=?
        WHERE state=? AND owner=? AND expires>unixepoch() RETURNING label`)
        .bind(subject, email, hash, row.owner).first();
      if (!saved) return invalid();
      return page('アプリに戻ってください', `<p>${escape(saved.label)} のログインを確認しました。</p>
        <p>このページを閉じ、アプリでアカウントを確認してから連携してください。</p>`,
      new Headers({ 'Set-Cookie': name + '=; Path=/; HttpOnly; Secure; SameSite=Lax; Max-Age=0' }));
    }
    const upstream = await env.OAUTH_PROVIDER.finishUpstream(req);
    // Only the bound MCP request knows the client's redirect URI and state.
    // Do not forward Google's state, error text or any other callback fields.
    if (!params.has('code') && params.getAll('error').length === 1 && params.get('error') === 'access_denied') {
      return redirect(authorizationErrorRedirect(upstream.request, 'access_denied'), upstream.headers);
    }
    if (!code || params.has('error')) return invalid();
    const { nonce, verifier } = upstream.data;
    const identity = await googleIdentity(env, code, nonce, verifier);
    return await consent(upstream.request, identity, upstream.headers);
  } catch {
    // Never surface Google errors, client secrets, token claims or codes.
    return invalid();
  }
}

export async function googleChoices(db, handle, identity) {
  const { results } = await db.prepare(`SELECT label,grant_id,expires FROM google_links
    JOIN live_shares USING(owner) WHERE subject=? ORDER BY expires DESC,label`).bind(identity.subject).all();
  const choices = results.map(row => ({ ...row, key: randomToken() }));
  const heading = `<p>Google アカウント　<strong>${escape(identity.email)}</strong></p>`;
  if (!choices.length) return { canAllow: false, selection: heading + '<p>このアカウントで共有中のデータはありません。アプリで共有してから、同じ Google アカウントで接続してください。</p>' };
  await db.prepare('INSERT INTO google_consents(handle,subject,choices) VALUES (?,?,?)')
    .bind(await digest(handle), identity.subject, JSON.stringify(choices.map(c => [c.key, c.grant_id]))).run();
  const selection = heading + '<fieldset><legend>読み取りを許可する共有</legend>' + choices.map(row => {
    const date = new Date((row.expires - lifetime + 9 * 3600) * 1000).toISOString().slice(0, 16).replace('T', ' ');
    return `<label><input type="radio" name="choice" value="${row.key}" required${choices.length === 1 ? ' checked' : ''}>
      ${escape(row.label)}<br>更新　${date}（日本時間）</label>`;
  }).join('') + '</fieldset>';
  return { canAllow: true, selection };
}

export async function claimGoogleShare(db, handle, choice) {
  if (typeof choice !== 'string' || !token.test(choice)) return null;
  const hash = await digest(handle);
  // Resolve an opaque choice against the exact list the person saw. Queue
  // cleanup in the same transaction, before the provider can mint any grant.
  const [share] = await db.batch([
    db.prepare(`INSERT INTO grant_cleanup(grant_id)
      SELECT s.grant_id FROM google_consents c JOIN json_each(c.choices) j
      JOIN live_shares s ON s.grant_id=json_extract(j.value,'$[1]')
      JOIN google_links g ON g.owner=s.owner AND g.subject=c.subject
      WHERE c.handle=? AND c.expires>unixepoch() AND json_extract(j.value,'$[0]')=?
      ON CONFLICT(grant_id) DO UPDATE SET due=NULL RETURNING grant_id`).bind(hash, choice),
    db.prepare('DELETE FROM google_consents WHERE handle=?').bind(hash),
  ]);
  return share.results[0];
}
