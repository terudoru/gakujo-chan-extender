import assert from 'node:assert/strict';
import { test } from 'node:test';
import { runInNewContext } from 'node:vm';
import { adminPage } from '../src/admin-page.js';

test('admin document permits only its own script, style and same-origin requests', async () => {
  const response = adminPage();
  const html = await response.text();
  const headers = response.headers;
  assert.equal(response.status, 200);
  assert.equal(headers.get('Content-Type'), 'text/html; charset=utf-8');
  assert.equal(headers.get('Cache-Control'), 'no-store');
  assert.equal(headers.get('X-Frame-Options'), 'DENY');
  assert.equal(headers.get('Referrer-Policy'), 'same-origin');
  const policy = headers.get('Content-Security-Policy');
  const nonce = html.match(/<script nonce="([a-f0-9]{32})">/)[1];
  assert.ok(html.includes('<style nonce="' + nonce + '">'));
  assert.ok(!(await adminPage().text()).includes(nonce));
  for (const rule of ["default-src 'none'", "base-uri 'none'", "frame-ancestors 'none'",
    "form-action 'none'", "connect-src 'self'", "script-src 'nonce-" + nonce + "'",
    "style-src 'nonce-" + nonce + "'"]) assert.ok(policy.split('; ').includes(rule));
  assert.doesNotMatch(html, /\b(?:innerHTML|outerHTML|insertAdjacentHTML|localStorage|sessionStorage|indexedDB|console)\b/);
  const key = html.match(/<input id="key"[^>]*>/)[0];
  assert.match(key, /type="password"/);
  assert.match(key, /autocomplete="off"/);
  assert.doesNotMatch(key, /\bname=/);
});

// Exercise the shipped script without browser or network dependencies.
function element() {
  const parts = new Map();
  return {
    value: '', children: [], open: false, classList: { add() {}, toggle() {} },
    focus() {}, reset() {}, setCustomValidity() {}, scrollIntoView() {},
    append(child) { this.children.push(child); },
    replaceChildren(...children) { this.children = children; },
    querySelector(selector) {
      if (this.children.length && ['details', 'summary'].includes(selector)) {
        return this.children[0].querySelector(selector);
      }
      if (!parts.has(selector)) parts.set(selector, element());
      return parts.get(selector);
    },
    showModal() { this.open = true; },
    close() { if (this.open) { this.open = false; this.onclose(); } },
  };
}

async function page(...replies) {
  const html = await adminPage().text();
  const elements = Object.fromEntries(Array.from(html.matchAll(/\bid="([^"]+)"/g), ([, id]) => [id, element()]));
  elements.user.content = { firstElementChild: { cloneNode: element } };
  const requests = [];
  const events = {};
  const clipboard = [];
  const timers = new Map();
  let now = 1700000000000;
  function advance(ms) {
    now += ms;
    for (const [fn, at] of timers) {
      if (at <= now) { timers.delete(fn); fn(); }
    }
  }
  runInNewContext(html.match(/<script [^>]*>([\s\S]+)<\/script>/)[1], {
    AbortController, crypto,
    Date: class extends Date { static now() { return now; } },
    setTimeout: (fn, ms) => { timers.set(fn, now + ms); return fn; },
    clearTimeout: fn => timers.delete(fn),
    navigator: { clipboard: { writeText: async code => { clipboard.push(code); } } },
    document: { getElementById: id => elements[id], createElement: element },
    window: { addEventListener: (event, handler) => { events[event] = handler; } },
    fetch: (path, options) => {
      requests.push({ path, ...options });
      const reply = replies.shift();
      return typeof reply === 'function' ? reply(requests) : reply;
    },
  });
  const submit = id => elements[id].onsubmit({ preventDefault() {} });
  elements.key.value = 'ab'.repeat(32);
  await submit('login');
  function create(name = '招待先', mib = 4) {
    elements.create.onclick();
    elements.name.value = name;
    elements.quantity.valueAsNumber = mib;
    return submit('action');
  }
  return { elements, requests, events, submit, create, clipboard, advance };
}

const directoryRevision = 'a'.repeat(32);
const directory = (users = [], revision = directoryRevision) =>
  Response.json({ mode: 'multi', unregistered: 0, users, revision });
const member = (overrides = {}) => ({
  id: crypto.randomUUID(), name: 'テスト', devices: 2, suspended: false, createdAt: 1700000000,
  requestId: null, inviteId: null, inviteExpires: null,
  quotaBytes: 1048576, usedBytes: 512, revision: 'b'.repeat(32), ...overrides,
});
const activeInvite = 1700000000 + 86400;
const invitedMember = (overrides = {}) => member({
  inviteId: 'c'.repeat(32), inviteExpires: activeInvite, ...overrides,
});
const issued = user => Response.json({
  id: user.id, inviteId: user.inviteId, code: 'one-time', expires: user.inviteExpires,
}, { status: 201 });
const requestId = request => JSON.parse(request.body).requestId;
const unavailable = () => new Response(null, { status: 503 });
const button = (row, label) => row.querySelector('.row').children.find(child => child.textContent === label);
const stale = () => Response.json({ error: 'stale' }, { status: 409 });

test('invitation uses a bearer header and the displayed code is cleared on dismissal', async () => {
  const user = invitedMember({ name: '招待先', devices: 0, quotaBytes: 4194304 });
  const { elements, requests, submit, events } = await page(directory(), issued(user),
    calls => directory([{ ...user, requestId: requestId(calls[1]) }]));
  assert.equal(elements.key.value, '');
  elements.create.onclick();
  assert.equal(requests.length, 1);
  elements.name.value = '招待先';
  elements.quantity.valueAsNumber = 4;
  await submit('action');
  assert.deepEqual(requests.map(r => r.method), ['GET', 'POST', 'GET']);
  const id = requestId(requests[1]);
  assert.match(id, /^[0-9a-f]{32}$/);
  assert.deepEqual(JSON.parse(requests[1].body), { name: '招待先', quotaBytes: 4194304, requestId: id });
  for (const request of requests) {
    assert.equal(request.path, '/admin/users');
    assert.equal(request.headers['If-Match'], undefined);
    assert.equal(request.headers.Authorization, 'Bearer ' + 'ab'.repeat(32));
    assert.equal(request.credentials, 'omit');
    assert.equal(request.redirect, 'error');
    assert.equal(request.mode, 'same-origin');
    assert.equal(request.cache, 'no-store');
  }
  assert.equal(elements.code.value, 'one-time');
  elements.close.onclick();
  assert.equal(elements.code.value, '');
  events.pagehide();
  assert.ok(requests[0].signal.aborted);
  assert.equal(elements.dashboard.hidden, true);
});

test('a lost create response is reconciled by request ID outside the search, page and namesakes', async () => {
  const existing = Array.from({ length: 22 }, () => member({ name: '別名' }));
  const namesake = invitedMember({ devices: 0, name: '招待先', quotaBytes: 4194304 });
  const users = [namesake, ...existing];
  const createAndDisconnect = calls => {
    const id = requestId(calls.at(-1));
    if (id && users.some(user => user.requestId === id)) {
      return Response.json({ error: 'already_created' }, { status: 409 });
    }
    users.push({ ...namesake, id: crypto.randomUUID(), requestId: id });
    throw new TypeError('response lost');
  };
  const { elements, requests, create } = await page(directory(users), createAndDisconnect,
    unavailable(), () => directory(users), createAndDisconnect, () => directory(users));
  elements.search.value = '別名';
  elements.search.oninput();
  elements.next.onclick();
  assert.equal(elements.page.textContent, '2 / 2');
  await create();
  assert.equal(elements.dashboard.inert, true);
  await elements.refresh.onclick();
  assert.equal(elements.dashboard.inert, true);
  await elements.refresh.onclick();
  assert.equal(elements.dashboard.inert, false);
  assert.deepEqual(requests.map(r => r.method), ['GET', 'POST', 'GET', 'GET']);
  const recovered = elements.users.children;
  const target = users.at(-1).id;
  const guidance = elements.problem.textContent;
  await create();
  assert.equal(users.length, 24);
  assert.equal(requestId(requests[1]), requestId(requests[4]));
  assert.equal(recovered.length, 1);
  const [row] = recovered;
  assert.ok(row.querySelector('.identity').textContent.includes(target));
  assert.equal(elements.search.value, target);
  assert.equal(elements.page.textContent, '1 / 1');
  assert.equal(row.querySelector('details').open, true);
  assert.ok(button(row, '招待を再発行'));
  assert.match(guidance, /作成済み.*再発行/);
  assert.match(elements.problem.textContent, /作成済み.*再発行/);
  assert.equal(elements.code.value, '');
});

test('after reissuing a lost code, a separate namesake can be created with the same quota', async () => {
  const user = invitedMember({ name: '招待先', quotaBytes: 4194304 });
  const replacement = { ...user, inviteId: 'e'.repeat(32) };
  const other = invitedMember({ name: user.name, quotaBytes: user.quotaBytes });
  const { elements, requests, create, submit } = await page(directory(), unavailable(),
    calls => directory([{ ...user, requestId: requestId(calls[1]) }]), issued(replacement),
    calls => directory([{ ...replacement, requestId: requestId(calls[1]) }]), issued(other),
    calls => directory([
      { ...other, requestId: requestId(calls[5]) }, { ...replacement, requestId: requestId(calls[1]) },
    ]));
  await create();
  await elements.refresh.onclick();
  button(elements.users.children[0], '招待を再発行').onclick();
  await submit('action');
  assert.equal(elements.issued.open, true);
  elements.close.onclick();
  await create();
  assert.notEqual(requestId(requests[1]), requestId(requests[5]));
  assert.equal(elements.issued.open, true);
  assert.equal(elements.count.textContent, '2人');
});

test('an inconclusive read preserves the request ID across other creates and an already_created response', async () => {
  const other = invitedMember({ name: '別人' });
  const target = invitedMember({ name: '招待先' });
  const { elements, requests, create } = await page(directory(), unavailable(), directory([member()]),
    issued(other), calls => directory([{ ...other, requestId: requestId(calls[3]) }]),
    Response.json({ error: 'already_created' }, { status: 409 }),
    calls => directory([other, { ...target, requestId: requestId(calls[1]) }]));
  await create(' 招待先 ');
  await elements.refresh.onclick();
  assert.equal(elements.dashboard.inert, false);
  await create('別人');
  elements.close.onclick();
  await create();
  assert.deepEqual(requests.map(r => r.method), ['GET', 'POST', 'GET', 'POST', 'GET', 'POST', 'GET']);
  assert.match(requestId(requests[1]), /^[0-9a-f]{32}$/);
  assert.notEqual(requestId(requests[1]), requestId(requests[3]));
  assert.equal(requestId(requests[1]), requestId(requests[5]));
  assert.equal(elements.search.value, target.id);
  assert.equal(elements.issued.open, false);
  assert.match(elements.problem.textContent, /作成済み.*再発行/);
});

test('a failed read after creation never reveals the code and a later refresh finds the exact user', async () => {
  const user = invitedMember();
  const { elements, create } = await page(directory(), issued(user), unavailable(),
    calls => directory([{ ...user, requestId: requestId(calls[1]) }]));
  await create(user.name);
  assert.equal(elements.issued.open, false);
  assert.equal(elements.code.value, '');
  assert.equal(elements.dashboard.inert, true);
  await elements.refresh.onclick();
  assert.equal(elements.search.value, user.id);
  assert.match(elements.problem.textContent, /再発行/);
});

test('a new session does not reuse an uncertain request ID', async () => {
  const { elements, requests, submit, create } = await page(directory(), unavailable(), directory(), unavailable());
  await create();
  elements.logout.onclick();
  await submit('login');
  await create();
  assert.notEqual(requestId(requests[1]), requestId(requests[3]));
});

test('a reissued code stays hidden until the matching list arrives, then copy reads it again', async () => {
  const user = invitedMember();
  const latest = Promise.withResolvers();
  const reading = Promise.withResolvers();
  const { elements, submit, clipboard, requests } = await page(directory([user]), issued(user),
    () => { reading.resolve(); return latest.promise; }, directory([user]));
  button(elements.users.children[0], '招待を再発行').onclick();
  const saving = submit('action');
  await reading.promise;
  assert.equal(elements.issued.open, false);
  assert.equal(elements.code.value, '');
  latest.resolve(directory([user]));
  await saving;
  assert.equal(elements.issued.open, true);
  assert.equal(elements.code.value, 'one-time');
  await elements.copy.onclick();
  assert.deepEqual(clipboard, ['one-time']);
  assert.deepEqual(requests.map(r => r.method), ['GET', 'POST', 'GET', 'GET']);
  assert.equal(requests.at(-1).path, '/admin/users');
  assert.equal(requests[1].body, undefined);
  assert.match(elements.copied.textContent, /コピーしました/);
});

test('a delayed list from an earlier session cannot open the code dialog after login', async () => {
  const user = invitedMember();
  const latest = Promise.withResolvers();
  const reading = Promise.withResolvers();
  const { elements, submit, events } = await page(directory([user]), issued(user),
    () => { reading.resolve(); return latest.promise; }, directory());
  button(elements.users.children[0], '招待を再発行').onclick();
  const saving = submit('action');
  await reading.promise;
  events.pagehide();
  await submit('login');
  latest.resolve(directory([user]));
  await saving;
  assert.equal(elements.issued.open, false);
  assert.equal(elements.code.value, '');
  assert.equal(elements.count.textContent, '0人');
});

for (const [reason, changed] of [
  ['cancelled', { inviteExpires: null, inviteId: null }],
  ['reissued in the same second', { inviteId: 'd'.repeat(32) }],
  ['different user', { id: crypto.randomUUID() }],
  ['different expiry', { inviteExpires: activeInvite + 1 }],
  ['suspended', { suspended: true }],
  ['unavailable', null],
]) {
  test('a code is not displayed if the invitation is ' + reason, async () => {
    const user = invitedMember();
    const latest = changed ? directory([{ ...user, ...changed }]) : unavailable();
    const { elements, submit } = await page(directory([user]), issued(user), latest);
    button(elements.users.children[0], '招待を再発行').onclick();
    await submit('action');
    assert.equal(elements.code.value, '');
    assert.equal(elements.issued.open, false);
    assert.match(elements.problem.textContent, /再発行/);
  });

  test('copy erases the code without writing if the invitation is ' + reason, async () => {
    const user = invitedMember();
    const latest = changed ? directory([{ ...user, ...changed }]) : unavailable();
    const { elements, submit, clipboard } = await page(directory([user]), issued(user), directory([user]), latest);
    button(elements.users.children[0], '招待を再発行').onclick();
    await submit('action');
    assert.equal(elements.code.value, 'one-time');
    await elements.copy.onclick();
    assert.deepEqual(clipboard, []);
    assert.equal(elements.code.value, '');
    assert.equal(elements.issued.open, false);
  });
}

test('expiry prevents display even for a matching response and clears an open dialog', async () => {
  for (const seconds of [0, 2]) {
    const user = invitedMember({ inviteExpires: 1700000000 + seconds });
    const { elements, submit, advance } = await page(directory([member({ id: user.id })]),
      issued(user), directory([user]));
    button(elements.users.children[0], '端末を追加').onclick();
    await submit('action');
    if (seconds) {
      assert.equal(elements.code.value, 'one-time');
      advance(seconds * 1000);
    }
    assert.equal(elements.code.value, '');
    assert.equal(elements.issued.open, false);
  }
});

test('copying from the text area also checks the current invitation and handles session expiry', async () => {
  const user = invitedMember();
  const { elements, submit, requests, clipboard } = await page(directory([user]), issued(user),
    directory([user]), new Response(null, { status: 401 }));
  button(elements.users.children[0], '招待を再発行').onclick();
  await submit('action');
  assert.equal(elements.issued.open, true);
  let prevented = false;
  await elements.code.oncopy({ preventDefault() { prevented = true; } });
  assert.ok(prevented);
  assert.equal(elements.code.value, '');
  assert.deepEqual(clipboard, []);
  assert.equal(elements.login.hidden, false);
  assert.ok(requests.at(-1).signal.aborted);
});

test('matching missing or malformed invitation IDs cannot authorize a code', async () => {
  for (const inviteId of [null, undefined, 'bad-id']) {
    const user = invitedMember({ inviteId });
    const { elements, submit } = await page(directory([user]), issued(user), directory([user]));
    button(elements.users.children[0], '招待を再発行').onclick();
    await submit('action');
    assert.equal(elements.issued.open, false);
    assert.equal(elements.code.value, '');
  }
});

test('logout, dismissal or expiry during a copy check prevents a late clipboard write', async () => {
  for (const action of ['logout', 'close', 'expire']) {
    const user = invitedMember();
    const latest = Promise.withResolvers();
    const { elements, submit, advance, clipboard } = await page(directory([user]), issued(user),
      directory([user]), latest.promise, directory());
    button(elements.users.children[0], '招待を再発行').onclick();
    await submit('action');
    const copying = elements.copy.onclick();
    if (action === 'expire') advance(86400000);
    else elements[action].onclick();
    const login = action === 'logout' ? submit('login') : null;
    latest.resolve(directory([user]));
    await Promise.all([copying, login]);
    assert.deepEqual(clipboard, [], action);
    assert.equal(elements.code.value, '');
    if (action === 'logout') assert.equal(elements.count.textContent, '0人');
  }
});

test('personal mode distinguishes a free slot, a current share, a retained slot and a registered member', async () => {
  for (const [personalSlot, label] of [
    ['free', /空い.*最初に共有した1台/], ['active', /使用中/],
    ['retained', /期限.*保持/], ['member', /既存ユーザーの登録端末/],
  ]) {
    const users = personalSlot === 'member' ? [member()] : [];
    const unregistered = personalSlot === 'active' ? 1 : 0;
    const { elements } = await page(Response.json({ mode: 'personal', users, unregistered, personalSlot }));
    assert.match(elements.policy.textContent, label, personalSlot);
    if (['active', 'retained'].includes(personalSlot)) {
      assert.match(elements.policy.textContent, /接続を解除.*招待制/);
      assert.doesNotMatch(elements.policy.textContent, /空いて/);
    }
    assert.match(elements.unregistered.textContent, new RegExp('有効な未登録共有 ' + unregistered + '件'));
    elements.multi.onclick();
    assert.match(elements.impact.textContent, /有効な未登録共有.*期限切れ/);
    if (['active', 'retained'].includes(personalSlot)) assert.match(elements.impact.textContent, /枠は解除/);
  }
});

test('the suspension confirmation warns about both codes before sending the change', async () => {
  const { elements, requests } = await page(directory([member()]));
  button(elements.users.children[0], '停止').onclick();
  assert.match(elements.impact.textContent, /全端末.*未使用の招待.*ペアリングコード.*失効.*再開後.*再発行/s);
  assert.equal(requests.length, 1);
});

test('the personal mode preview counts active unregistered shares alongside members', async () => {
  for (const [users, unregistered, blocked] of [[[], 1, false], [[member()], 0, false], [[member()], 1, true]]) {
    const { elements } = await page(Response.json({ mode: 'multi', users, unregistered }));
    assert.equal(elements.personal.disabled, blocked);
    assert.equal(elements.restriction.hidden, !blocked);
    if (!blocked) {
      elements.personal.onclick();
      assert.match(elements.impact.textContent, new RegExp('有効な未登録共有は' + unregistered + '件.*期限切れ'));
      assert.match(elements.impact.textContent, unregistered ? /現在共有している1台/ : /既存ユーザー/);
    }
  }
});

test('failed refresh after a mode change keeps stale controls locked until a successful read', async () => {
  const { elements, submit, requests } = await page(directory(), new Response(null, { status: 204 }),
    unavailable(), unavailable(), directory(), new Response(null, { status: 401 }));
  elements.personal.onclick();
  assert.equal(requests.length, 1);
  await submit('action');
  assert.equal(requests[1].method, 'PUT');
  assert.equal(requests[1].path, '/admin/mode');
  assert.equal(requests[1].headers['If-Match'], '"' + directoryRevision + '"');
  assert.deepEqual(JSON.parse(requests[1].body), { mode: 'personal' });
  assert.match(elements.problem.textContent, /変更は完了/);
  assert.equal(elements.dashboard.inert, true);
  await elements.refresh.onclick();
  assert.equal(elements.dashboard.inert, true);
  await elements.refresh.onclick();
  assert.equal(elements.dashboard.inert, false);
  await elements.refresh.onclick();
  assert.ok(requests[0].signal.aborted);
  assert.equal(elements.login.hidden, false);
  assert.equal(elements.dashboard.hidden, true);
});

for (const devices of [1, 2, 3]) {
  test('stale deletion refreshes without retry (2 devices at confirmation, ' + devices + ' now)', async () => {
    const user = member();
    // A device replacement or a share update can leave all displayed fields unchanged.
    const latest = { ...user, devices, revision: 'c'.repeat(32) };
    const { elements, requests, submit } = await page(directory([user]), stale(), directory([latest]));
    button(elements.users.children[0], '削除').onclick();
    assert.match(elements.target.querySelector('small').textContent, /端末 2台/);
    assert.equal(requests.length, 1);
    await submit('action');
    assert.equal(requests[1].path, '/admin/users/' + user.id);
    assert.equal(requests[1].headers['If-Match'], '"' + user.revision + '"');
    assert.deepEqual(requests.map(r => r.method), ['GET', 'DELETE', 'GET']);
    assert.equal(elements.edit.open, false);
    assert.equal(elements.dashboard.inert, false);
    assert.match(elements.problem.textContent, /もう一度確認/);
    assert.equal(elements.users.children[0].querySelector('.devices').textContent, '端末 ' + devices + '台');
  });
}

test('personal mode requires a new confirmation if another tab removes the only member', async () => {
  const { elements, requests, submit } = await page(directory([member()]), stale(), directory([], 'd'.repeat(32)));
  elements.personal.onclick();
  assert.match(elements.impact.textContent, /既存ユーザー/);
  await submit('action');
  assert.equal(requests[1].headers['If-Match'], '"' + directoryRevision + '"');
  assert.deepEqual(requests.map(r => r.method), ['GET', 'PUT', 'GET']);
  assert.match(elements.problem.textContent, /もう一度確認/);
  assert.equal(elements.count.textContent, '0人');
  elements.personal.onclick();
  assert.match(elements.impact.textContent, /最初に共有した1台/);
});

test('a list refresh cannot replace the revision captured by an open confirmation', async () => {
  const latest = () => directory([], 'c'.repeat(32));
  const { elements, requests, submit } = await page(directory([member()]), latest(), stale(), latest());
  elements.personal.onclick();
  await elements.refresh.onclick();
  assert.equal(elements.count.textContent, '0人');
  await submit('action');
  assert.equal(requests[2].headers['If-Match'], '"' + directoryRevision + '"');
  assert.deepEqual(requests.map(r => r.method), ['GET', 'GET', 'PUT', 'GET']);
});

test('missing or malformed revisions never permit an unconditional change', async () => {
  const { elements, requests, submit } = await page(directory([member({ revision: undefined })]), directory([], '*'));
  button(elements.users.children[0], '削除').onclick();
  await submit('action');
  assert.equal(elements.dashboard.inert, true);
  await elements.refresh.onclick();
  elements.personal.onclick();
  await submit('action');
  assert.deepEqual(requests.map(r => r.method), ['GET', 'GET']);
  assert.equal(elements.dashboard.inert, true);
});

test('cancelling a replaced invitation uses the new revision only after reconfirmation', async () => {
  const user = member({ inviteExpires: activeInvite });
  const latest = { ...user, revision: 'c'.repeat(32) };
  const { elements, requests, submit } = await page(directory([user]), stale(), directory([latest]),
    new Response(null, { status: 204 }), directory([{ ...latest, inviteExpires: null }]));
  button(elements.users.children[0], '招待を取り消す').onclick();
  await submit('action');
  assert.deepEqual(requests.map(r => r.method), ['GET', 'DELETE', 'GET']);
  assert.equal(requests[1].path, '/admin/users/' + user.id + '/invite');
  assert.equal(requests[1].headers['If-Match'], '"' + user.revision + '"');
  assert.match(elements.problem.textContent, /もう一度確認/);
  button(elements.users.children[0], '招待を取り消す').onclick();
  await submit('action');
  assert.equal(requests[3].headers['If-Match'], '"' + latest.revision + '"');
  assert.equal(button(elements.users.children[0], '招待を取り消す'), undefined);
});

test('other member changes use the selected row revision', async () => {
  for (const [label, method, overrides, suffix = ''] of [
    ['上限を変更', 'PUT'], ['停止', 'PUT'], ['再開', 'PUT', { suspended: true }],
    ['端末を追加', 'POST', {}, '/invite'], ['招待を再発行', 'POST', { inviteExpires: activeInvite }, '/invite'],
  ]) {
    const user = member(overrides);
    const latest = method === 'POST' ? invitedMember({ id: user.id }) : user;
    const { elements, requests, submit } = await page(directory([member({ revision: 'e'.repeat(32) }), user]),
      method === 'POST' ? issued(latest) : new Response(null, { status: 204 }), directory([latest]));
    button(elements.users.children[1], label).onclick();
    elements.quantity.valueAsNumber = 2;
    await submit('action');
    assert.equal(requests[1].path, '/admin/users/' + user.id + suffix, label);
    assert.equal(requests[1].method, method, label);
    assert.equal(requests[1].headers['If-Match'], '"' + user.revision + '"', label);
    assert.equal(elements.issued.open, method === 'POST', label);
  }
});

test('100 devices blocks issuing and reissuing invitations but allows cancellation', async () => {
  const full = member({ devices: 100 });
  const invited = member({ devices: 100, inviteExpires: activeInvite });
  const { elements, requests, submit } = await page(directory([member({ devices: 99 }), full, invited]),
    new Response(null, { status: 204 }), directory([full]));
  const [below, atLimit, pending] = elements.users.children;
  assert.ok(button(below, '端末を追加'));
  assert.equal(button(atLimit, '端末を追加'), undefined);
  assert.equal(button(pending, '招待を再発行'), undefined);
  for (const row of [atLimit, pending]) {
    assert.match(row.querySelector('.expiry').textContent, /上限.*100台.*発行できません/);
  }
  button(pending, '招待を取り消す').onclick();
  await submit('action');
  assert.equal(requests[1].method, 'DELETE');
  assert.equal(requests[1].path, '/admin/users/' + invited.id + '/invite');
});

test('a failed refresh after a stale change locks controls, while other conflicts keep their message', async () => {
  const { elements, submit, requests } = await page(directory(), stale(), new Response(null, { status: 503 }),
    directory(), new Response(null, { status: 409 }));
  elements.personal.onclick();
  await submit('action');
  assert.deepEqual(requests.map(r => r.method), ['GET', 'PUT', 'GET']);
  assert.equal(elements.dashboard.inert, true);
  assert.match(elements.problem.textContent, /一覧を更新/);
  assert.doesNotMatch(elements.problem.textContent, /変更は完了|変更結果を確認できません/);
  await elements.refresh.onclick();
  assert.equal(elements.dashboard.inert, false);
  elements.personal.onclick();
  await submit('action');
  assert.equal(requests.length, 5);
  assert.match(elements.problem.textContent, /現在の状態では変更できません/);
});
