// A fresh nonce keeps the page self-contained without allowing inline event handlers.
export function adminPage() {
  const nonce = crypto.randomUUID().replaceAll('-', '');
  const headers = {
    'Content-Type': 'text/html; charset=utf-8',
    'Cache-Control': 'no-store',
    'Content-Security-Policy': [
      "default-src 'none'", "base-uri 'none'", "frame-ancestors 'none'", "form-action 'none'",
      "connect-src 'self'", "script-src 'nonce-" + nonce + "'", "style-src 'nonce-" + nonce + "'",
    ].join('; '),
    'Referrer-Policy': 'same-origin',
    'X-Frame-Options': 'DENY',
    'X-Content-Type-Options': 'nosniff',
  };
  return new Response(String.raw`<!doctype html>
<html lang="ja">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>MCP サーバー管理 | More Better Gakujo</title>
<style nonce="${nonce}">
*{box-sizing:border-box}
[hidden]{display:none!important}
body{margin:0;background:#f4f7f6;color:#18332c;font:1rem/1.65 system-ui,sans-serif;overflow-wrap:anywhere}
header{background:white;border-bottom:1px solid #d9e3de}
.wrap{width:min(64rem,92%);margin:auto}
header .wrap{padding:.9rem 0}
.brand{font-weight:700;letter-spacing:.015em}
svg{color:#16644d;flex:none}
h1,h2,p{margin:0}
h1{font-size:clamp(1.4rem,4vw,1.85rem);margin-bottom:1.1rem}
h2{font-size:1.2rem}
small,.hint,#range{display:block;font-size:.89rem;color:#4d655c}
input,select,button,textarea{font:inherit;min-height:2.7rem;border:1px solid #8da69b;border-radius:.5rem;
  padding:.45rem .8rem;background:white;color:inherit;max-width:100%}
input{min-width:0;width:100%}
button,summary,select{cursor:pointer}
button{font-weight:600;font-size:.94rem;line-height:1.45}
button:hover,summary:hover{background:#edf6f1}
button.primary{background:#16644d;border-color:#16644d;color:white}
button.primary:hover{background:#104c3a}
button.danger{color:#a32323;border-color:#cd9494}
button.primary.danger{background:#a32323;color:white}
button:disabled{opacity:.55;cursor:default}
:focus-visible{outline:3px solid #246bac;outline-offset:3px}
.row{display:flex;gap:.65rem;align-items:center;flex-wrap:wrap}
.split{justify-content:space-between}
.card,dialog{border:1px solid #d7e3dc;background:white;border-radius:1rem;padding:clamp(1rem,3vw,1.6rem)}
.stack>*+*{margin-top:1rem}
#login{width:min(26rem,100%);margin:clamp(2rem,12vh,8rem) auto 0}
#login button{width:100%}
label{display:block;font-weight:600;margin-bottom:.3rem}
#dashboard{padding:2rem 0 3rem}
#status:not(:empty),#problem:not(:empty){width:min(64rem,92%);margin:1rem auto 0}
#status{color:#16644d}
#problem{color:#a32323}
#mode{border-left:5px solid #28755c}
#mode p{margin-top:.5rem}
#mode small{margin-top:.4rem}
#directory{margin-top:2rem}
#search{max-width:21rem}
#users{list-style:none;padding:0;margin:.8rem 0}
li+li{border-top:1px solid #d7e3dc}
summary{display:grid;grid-template-columns:minmax(0,1fr) 5.5rem minmax(0,1fr) 1rem;
  align-items:center;gap:1rem;padding:1rem .35rem;list-style:none}
summary::-webkit-details-marker{display:none}
summary:after{content:"";width:.5rem;height:.5rem;border:solid #426759;border-width:0 2px 2px 0;
  transform:rotate(45deg);justify-self:center}
details[open] summary:after{transform:rotate(225deg)}
.tag{justify-self:start;background:#e2f3ea;color:#18593f;padding:.18rem .65rem;border-radius:1rem;font-size:.86rem}
.pending{background:#fcf1d8;color:#79500b}
.stopped{background:#fae7e7;color:#972c2c}
.usage{font-variant-numeric:tabular-nums;font-size:.92rem}
meter{display:block;width:100%;height:.9rem;accent-color:#16644d}
.info{background:#f4f7f6;border-radius:.6rem;padding:1rem;margin:0 0 1rem}
.info .row{margin-top:.85rem}
#empty{padding:1.8rem 0;text-align:center}
dialog{color:inherit;width:min(29rem,92%);max-height:90dvh}
dialog::backdrop{background:#112a2480}
dialog .actions{justify-content:flex-end}
#quantity{flex:1}
#code{font-family:ui-monospace,monospace;background:#f4f7f6;width:100%;resize:vertical}
#impact{white-space:pre-line}
@media(max-width:42rem){
  #search{max-width:none}
  summary{grid-template-columns:minmax(0,1fr) auto 1rem;gap:.6rem}
  summary:after{grid-area:1/3}
  .usage{grid-column:1/-1}
  #tools{width:100%;justify-content:flex-end}
  .info .row button{flex:auto}
}
</style>
</head>
<body>
<header>
  <div class="wrap row split">
    <div class="brand row">
      <svg width="30" height="30" viewBox="0 0 32 32" fill="none" aria-hidden="true">
        <rect width="32" height="32" rx="8" fill="currentColor"/>
        <path d="M6 9q5-1 10 2 5-3 10-2v13q-5-1-10 2-5-3-10-2zM16 11v13" stroke="white" stroke-width="2" stroke-linejoin="round"/>
      </svg>
      More Better Gakujo
    </div>
    <div class="row" id="tools" hidden>
      <button id="refresh">一覧を更新</button>
      <button id="logout">ログアウト</button>
    </div>
  </div>
</header>
<div role="status" id="status"></div>
<div role="alert" id="problem"></div>
<main class="wrap">
  <form class="card stack" id="login" method="post" autocomplete="off">
    <small>MCP サーバー管理</small>
    <h1>管理者ログイン</h1>
    <div>
      <label for="key">管理者キー</label>
      <input id="key" type="password" autocomplete="off" spellcheck="false" required
        pattern="[0-9a-fA-F]{64}" title="64桁の16進数" aria-describedby="key-hint">
    </div>
    <p class="hint" id="key-hint">64桁の16進数を入力してください。キーは保存されず、ページを再読み込みするとログアウトします。</p>
    <button class="primary" id="enter">ログイン</button>
    <noscript>管理画面を使うには JavaScript を有効にしてください。</noscript>
  </form>
  <div id="dashboard" hidden>
    <h1 tabindex="-1" id="heading">MCP サーバー管理</h1>
    <section class="card" id="mode" aria-labelledby="mode-title">
      <div class="row split">
        <h2 id="mode-title"></h2>
        <div class="row">
          <button id="personal">個人用に切替</button>
          <button id="multi">招待制に切替</button>
        </div>
      </div>
      <p id="policy"></p>
      <small id="unregistered"></small>
      <small id="restriction" hidden>ユーザーと有効な未登録共有の合計が2件以上のため、個人用に切り替えられません。</small>
    </section>
    <section class="card stack" id="directory" aria-labelledby="list-title">
      <div class="row split">
        <h2 id="list-title" tabindex="-1">ユーザー <span id="count"></span></h2>
        <button class="primary" id="create">ユーザーを招待</button>
      </div>
      <div class="row split">
        <input type="search" id="search" aria-label="名前またはIDで検索" placeholder="名前またはIDで検索" autocomplete="off">
        <span id="range" role="status"></span>
      </div>
      <ul id="users"></ul>
      <p id="empty" class="hint"></p>
      <nav aria-label="ユーザー一覧のページ" class="row split" id="pages">
        <button id="prev">前のページ</button>
        <span id="page"></span>
        <button id="next">次のページ</button>
      </nav>
    </section>
  </div>
</main>
<template id="user">
  <li>
    <details>
      <summary>
        <span><strong><bdi></bdi></strong><small class="devices"></small></span>
        <span class="tag"></span>
        <span class="usage"><span></span><meter aria-label="容量の使用率"></meter><small></small></span>
      </summary>
      <div class="info">
        <small class="identity"></small>
        <small class="expiry"></small>
        <div class="row"></div>
      </div>
    </details>
  </li>
</template>
<dialog id="edit" aria-labelledby="title" aria-describedby="target impact">
  <form id="action" class="stack" method="post" autocomplete="off">
    <h2 id="title"></h2>
    <div id="target"><strong><bdi></bdi></strong><small></small></div>
    <p id="impact"></p>
    <div id="naming">
      <label for="name">名前（1〜50文字）</label>
      <input id="name" required maxlength="50">
    </div>
    <div id="capacity">
      <label for="quantity">容量の上限</label>
      <div class="row">
        <input id="quantity" type="number" min="1" step="1" required aria-describedby="limits">
        <select id="unit" aria-label="容量の単位">
          <option value="1048576">MiB</option>
          <option value="1">バイト</option>
        </select>
      </div>
      <small id="limits">1〜64 MiB または 1〜67,108,864 バイトの整数</small>
    </div>
    <div class="row actions">
      <button id="cancel" type="button" autofocus>キャンセル</button>
      <button class="primary" id="apply"></button>
    </div>
  </form>
</dialog>
<dialog id="issued" class="stack" aria-labelledby="issued-title" aria-describedby="once expires">
  <h2 id="issued-title">招待コードを発行しました</h2>
  <p id="once">コードを表示できるのは今回だけです。招待する本人にだけ渡してください。</p>
  <textarea id="code" aria-label="招待コード" rows="3" readonly autocomplete="off" spellcheck="false"></textarea>
  <small id="expires"></small>
  <p role="status" id="copied"></p>
  <div class="row actions">
    <button id="close">閉じる</button>
    <button id="copy" class="primary">コピー</button>
  </div>
</dialog>
<script nonce="${nonce}">
'use strict';
(() => {
  const byId = id => document.getElementById(id);
  const text = (id, value) => { byId(id).textContent = value; };
  const usersPath = '/admin/users';
  const pageSize = 20;
  const deviceLimit = 100;
  const modes = { legacy: '互換', personal: '個人用', multi: '招待制' };
  const date = seconds => new Date(seconds * 1000).toLocaleString('ja-JP');
  const number = value => value.toLocaleString('ja-JP');
  const bytes = value => {
    if (value < 1024) return value + ' B';
    return value < 1048576 ? number(value / 1024) + ' KiB' : number(value / 1048576) + ' MiB';
  };
  const normalize = value => value.normalize('NFKC').toLowerCase();
  const edit = byId('edit');
  const issued = byId('issued');
  const quantity = byId('quantity');
  const unit = byId('unit');
  let session, data, pending, page = 0;

  function policy(mode) {
    if (mode === 'legacy') return '利用する端末を制限しません。';
    if (mode === 'personal') {
      if (data.personalSlot === 'member' || data.users.length === 1) return '既存ユーザーの登録端末だけが共有できます。';
      if (data.mode !== 'personal') return data.unregistered
        ? '現在共有している1台だけが利用できます。'
        : '最初に共有した1台だけが利用できます。';
      if (data.personalSlot === 'free') return '個人用の枠は空いています。最初に共有した1台だけが利用できます。';
      const release = 'その端末で「接続を解除」を選ぶと枠が空きます。端末を紛失した場合は、招待制に切り替えてください。';
      if (data.personalSlot === 'active') return '最初に共有した1台が枠を使用中です。' + release;
      if (data.personalSlot === 'retained') return '共有の期限が切れた後も、最初に共有した1台が枠を保持しています。' + release;
      return '個人用の枠の状態を確認できません。';
    }
    return '招待コードで登録した端末だけが利用できます。未登録の共有は、登録するまで読み書きできません。';
  }

  function changeMode(mode) {
    const warning = data.mode === 'legacy' ? '\n一度切り替えると互換モードには戻せません。' :
      ['active', 'retained'].includes(data.personalSlot) ? '\n個人用の枠は解除されます。' : '';
    confirmAction(modes[mode] + 'に切り替えますか？', modes[mode] + 'に切り替える',
      policy(mode) + '\n有効な未登録共有は' + data.unregistered + '件です。期限切れの共有は含みません。' + warning,
      { path: '/admin/mode', method: 'PUT', body: { mode }, revision: data.revision });
  }

  function confirmAction(title, label, impact, change, user, danger = false) {
    pending = change;
    text('title', title);
    text('impact', impact);
    text('apply', label);
    byId('apply').classList.toggle('danger', danger);
    byId('target').hidden = !user;
    if (user) {
      byId('target').querySelector('bdi').textContent = user.name;
      byId('target').querySelector('small').textContent = 'ID ' + user.id + ' ／ 端末 ' + user.devices + '台';
    }
    const create = change.path === usersPath;
    byId('naming').hidden = byId('name').disabled = !create;
    byId('capacity').hidden = quantity.disabled = !create && !change.quota;
    unit.value = user && user.quotaBytes % 1048576 ? '1' : '1048576';
    quantity.max = 67108864 / unit.value;
    quantity.value = user ? user.quotaBytes / unit.value : '';
    edit.showModal();
    if (create) byId('name').focus();
    else if (change.quota) quantity.focus();
  }

  unit.onchange = () => {
    quantity.max = 67108864 / unit.value;
    quantity.value = '';
    quantity.focus();
  };
  byId('name').oninput = event => {
    event.target.setCustomValidity(event.target.value.trim() ? '' : '名前を入力してください。');
  };
  byId('cancel').onclick = () => edit.close();
  edit.onclose = () => {
    pending = null;
    byId('action').reset();
    byId('name').setCustomValidity('');
    byId('target').querySelector('bdi').textContent = '';
    byId('target').querySelector('small').textContent = '';
  };
  byId('action').onsubmit = event => {
    event.preventDefault();
    if (!quantity.disabled) {
      pending.body = { quotaBytes: quantity.valueAsNumber * Number(unit.value) };
      if (!byId('name').disabled) {
        pending.body.name = byId('name').value.trim();
        pending.createKey = JSON.stringify(pending.body);
        const previous = session.creates.get(pending.createKey);
        pending.body.requestId = previous?.requestId ?? crypto.randomUUID().replaceAll('-', '');
      }
    }
    const change = pending;
    edit.close();
    return update(change);
  };
  byId('personal').onclick = () => changeMode('personal');
  byId('multi').onclick = () => changeMode('multi');
  byId('create').onclick = () => confirmAction('ユーザーを招待', '登録して招待コードを発行',
    'ユーザーを作成し、24時間有効な招待コードを発行します。', { path: usersPath, method: 'POST' });

  function userRow(user) {
    const row = byId('user').content.firstElementChild.cloneNode(true);
    const find = selector => row.querySelector(selector);
    const remaining = Math.max(0, user.quotaBytes - user.usedBytes);
    const activeInvite = user.inviteExpires * 1000 > Date.now();
    const atLimit = user.devices >= deviceLimit;
    find('bdi').textContent = user.name;
    find('.devices').textContent = '端末 ' + user.devices + '台' + (activeInvite ? ' ／ 招待中' : '');
    const tag = find('.tag');
    tag.textContent = user.suspended ? '停止中' : user.devices ? '利用中' : '未登録';
    if (user.suspended) tag.classList.add('stopped');
    else if (!user.devices) tag.classList.add('pending');
    find('.usage span').textContent = '残り ' + bytes(remaining);
    find('meter').max = user.quotaBytes;
    find('meter').value = user.usedBytes;
    find('.usage small').textContent = '使用量 ' + bytes(user.usedBytes) + ' / ' + bytes(user.quotaBytes);
    find('.identity').textContent = 'ID ' + user.id + ' ／ 作成 ' + date(user.createdAt);
    find('.expiry').textContent = (activeInvite ? '招待期限 ' + date(user.inviteExpires) : '有効な招待はありません') +
      (atLimit ? '。登録端末が上限の' + deviceLimit + '台に達したため、招待コードを発行できません。' : '');
    const path = usersPath + '/' + encodeURIComponent(user.id);
    const invite = path + '/invite';
    function button(label, title, submit, impact, change, danger = false) {
      const button = document.createElement('button');
      button.textContent = label;
      if (danger) button.className = 'danger';
      button.onclick = () => confirmAction(title, submit, impact,
        { path, ...change, revision: user.revision }, user, danger);
      find('.row').append(button);
    }
    if (!user.suspended && !atLimit) {
      button(activeInvite ? '招待を再発行' : user.devices ? '端末を追加' : '招待コードを発行',
        '招待コードを発行しますか？', '発行する',
        'このユーザーの端末登録に使えるコードを発行します。以前の招待コードは無効になります。有効期間は24時間です。',
        { path: invite, method: 'POST', userId: user.id });
    }
    if (activeInvite && !user.suspended) button('招待を取り消す', '招待を取り消しますか？', '取り消す',
      '発行済みのコードで端末を登録できなくなります。', { path: invite, method: 'DELETE' });
    button('上限を変更', '容量の上限を変更', '上限を保存',
      '現在の使用量は ' + number(user.usedBytes) + ' バイトです。', { method: 'PUT', quota: true });
    if (user.suspended) {
      button('再開', '利用を再開しますか？', '再開する', '共有データの読み書きを再開します。',
        { method: 'PUT', body: { suspended: false } });
    } else {
      button('停止', '利用を停止しますか？', '停止する',
        'このユーザーの全端末で共有データの読み書きができなくなります。\n' +
        '未使用の招待コードとペアリングコードは失効します。再開後も使えないため、必要なコードは再発行してください。',
        { method: 'PUT', body: { suspended: true } }, true);
    }
    button('削除', 'ユーザーを削除しますか？', 'すべて削除する',
      'このユーザーと全端末の登録、共有データをすべて削除します。この操作は元に戻せません。' +
      (data.mode === 'personal' ? '削除後は招待制に切り替わり、新しい端末には招待が必要です。' : ''),
      { method: 'DELETE' }, true);
    return row;
  }

  function renderList() {
    const term = normalize(byId('search').value.trim());
    const exact = data.users.find(user => user.id === term);
    const matches = exact ? [exact] : data.users.filter(user =>
      normalize(user.name).includes(term) || user.id.toLowerCase().includes(term));
    const pages = Math.ceil(matches.length / pageSize);
    page = Math.max(0, Math.min(page, pages - 1));
    const start = page * pageSize;
    const end = Math.min(matches.length, start + pageSize);
    byId('users').replaceChildren(...matches.slice(start, end).map(userRow));
    byId('empty').hidden = matches.length > 0;
    text('empty', term ? '該当するユーザーはいません。' : 'ユーザーはいません。');
    text('range', number(matches.length) + '件' + (matches.length ? '中 ' + (start + 1) + '〜' + end + '件' : ''));
    byId('pages').hidden = pages <= 1;
    text('page', (page + 1) + ' / ' + pages);
    byId('prev').disabled = page === 0;
    byId('next').disabled = page + 1 >= pages;
  }

  function render() {
    const { mode, unregistered, users } = data;
    text('mode-title', '運用モード　' + modes[mode]);
    text('policy', policy(mode));
    text('unregistered', '有効な未登録共有 ' + number(unregistered) + '件');
    byId('personal').hidden = mode === 'personal';
    byId('multi').hidden = mode === 'multi';
    byId('create').hidden = mode !== 'multi';
    byId('create').disabled = users.length >= 1000;
    const blocked = users.length + unregistered >= 2;
    byId('personal').disabled = blocked;
    byId('restriction').hidden = !blocked || mode === 'personal';
    text('count', number(users.length) + (users.length >= 1000 ? '人（上限）' : '人'));
    renderList();
  }

  byId('search').oninput = () => { page = 0; renderList(); };
  function turnPage(step) {
    page += step;
    renderList();
    byId('users').querySelector('summary').focus();
  }
  byId('prev').onclick = () => turnPage(-1);
  byId('next').onclick = () => turnPage(1);

  let invitation, expiryTimer;
  function validInvitation({ id, inviteId, expires }) {
    const user = data.users.find(user => user.id === id);
    return typeof id === 'string' && id.length > 0 && user && !user.suspended &&
      typeof inviteId === 'string' && /^[a-f0-9]{32}$/.test(inviteId) && user.inviteId === inviteId &&
      user.inviteExpires === expires && Number.isSafeInteger(expires) && expires * 1000 > Date.now();
  }

  function clearInvitation() {
    invitation = null;
    clearTimeout(expiryTimer);
    byId('code').value = '';
    text('expires', '');
    text('copied', '');
    if (issued.open) issued.close();
  }
  function invalidInvitation() {
    clearInvitation();
    text('problem', '招待コードの有効性を確認できません。一覧を確認し、必要に応じて再発行してください。');
    byId('problem').scrollIntoView();
  }
  function showInvitation({ id, inviteId, expires, code }) {
    if (expires * 1000 <= Date.now()) return invalidInvitation();
    invitation = { id, inviteId, expires };
    byId('code').value = code;
    byId('copy').disabled = false;
    text('expires', '有効期限 ' + date(expires));
    issued.showModal();
    expiryTimer = setTimeout(invalidInvitation, expires * 1000 - Date.now());
  }
  byId('close').onclick = clearInvitation;
  issued.onclose = () => { if (!issued.open) clearInvitation(); };
  byId('copy').onclick = copyInvitation;
  byId('code').oncopy = event => {
    event.preventDefault();
    return copyInvitation();
  };
  async function copyInvitation() {
    const shown = invitation;
    if (!shown || !issued.open || byId('copy').disabled) return;
    byId('copy').disabled = true;
    text('copied', '招待コードを確認中…');
    await update();
    // The dialog may have closed, including on logout, while the list was in flight.
    if (!issued.open || invitation !== shown) return;
    if (!validInvitation(shown)) return invalidInvitation();
    try {
      await navigator.clipboard.writeText(byId('code').value);
      if (issued.open && invitation === shown) text('copied', 'コピーしました。');
    } catch {
      if (!issued.open || invitation !== shown) return;
      if (!validInvitation(shown)) return invalidInvitation();
      text('copied', 'コピーできませんでした。ブラウザーのクリップボードへの書き込み権限を確認してください。');
    } finally {
      if (invitation === shown) byId('copy').disabled = false;
    }
  }

  function logout(message = '') {
    session?.controller.abort();
    session = data = pending = null;
    page = 0;
    edit.close();
    clearInvitation();
    byId('search').value = byId('key').value = '';
    byId('users').replaceChildren();
    byId('dashboard').hidden = byId('tools').hidden = true;
    byId('login').hidden = byId('enter').disabled = byId('key').disabled = false;
    text('status', '');
    text('problem', message);
    byId('key').focus();
  }
  window.addEventListener('pagehide', () => logout());
  byId('logout').onclick = () => logout();
  byId('login').onsubmit = event => {
    event.preventDefault();
    session = { key: byId('key').value, controller: new AbortController(), creates: new Map() };
    byId('key').value = '';
    return update();
  };
  byId('refresh').onclick = () => update();

  async function request({ path = usersPath, method = 'GET', body, revision } = {}) {
    const headers = { Authorization: 'Bearer ' + session.key };
    if (path !== usersPath) {
      if (typeof revision !== 'string' || !/^[a-f0-9]{32}$/.test(revision)) throw 409;
      headers['If-Match'] = '"' + revision + '"';
    }
    if (body) headers['Content-Type'] = 'application/json';
    const response = await fetch(path, {
      method, headers, body: JSON.stringify(body), signal: session.controller.signal,
      mode: 'same-origin', credentials: 'omit', redirect: 'error', cache: 'no-store',
    });
    if (response.status === 409 && method !== 'GET') {
      const conflict = await response.json().catch(() => null);
      if (conflict?.error === 'stale' || (path === usersPath && conflict?.error === 'already_created')) return conflict;
    }
    if (!response.ok) throw response.status;
    if (method === 'POST' && response.status !== 201) throw new Error('Unexpected invitation response');
    return response.status === 204 ? null : response.json();
  }

  const staleMessage = '表示内容が古いため、変更しませんでした。';
  const errors = {
    400: '入力内容を確認してください。',
    401: '管理者キーを確認してください。',
    403: 'アクセスが拒否されました。',
    404: '対象が見つかりません。',
    409: '現在の状態では変更できません。',
    429: '操作が多すぎます。しばらく待ってからお試しください。',
    503: '現在サービスを利用できません。しばらく待ってからお試しください。',
  };

  // A failed response or read can leave multiple independent creates unresolved.
  // Only the server's request ID identifies a row, even when names and quotas match.
  function findCreation(change) {
    let created;
    for (const [key, attempt] of session.creates) {
      const user = data.users.find(user => user.requestId === attempt.requestId);
      // Keep a lost code's request ID through a manual resubmit, until the
      // invitation is replaced or revoked, or the user is removed.
      if (attempt.found && (!user || user.inviteId !== attempt.inviteId)) {
        session.creates.delete(key);
      } else if (user && !created && !issued.open && (change ? key === change.createKey : !attempt.found)) {
        created = user;
        attempt.found = true;
        attempt.inviteId = user.inviteId;
      }
    }
    return created;
  }

  async function update(change) {
    const current = session;
    const login = !data;
    const issuing = change?.method === 'POST';
    let result;
    let saved = false;
    let stale = false;
    let duplicate = false;
    byId('key').disabled = true;
    byId('enter').disabled = byId('refresh').disabled = byId('dashboard').inert = true;
    text('problem', '');
    text('status', change ? '変更を送信中…' : '一覧を取得中…');
    try {
      if (change) {
        result = await request(change);
        if (session !== current) return;
        stale = result?.error === 'stale';
        duplicate = result?.error === 'already_created';
        saved = !stale && !duplicate;
        if (change.createKey && !stale) current.creates.set(change.createKey, { requestId: change.body.requestId });
      }
      const latest = await request();
      if (session !== current) return;
      data = latest;
      const created = findCreation(change);
      const showCode = saved && issuing && typeof result?.code === 'string' && result.code &&
        result.id === (created?.id ?? change.userId) && validInvitation(result);
      if (created && !showCode) {
        byId('search').value = created.id;
        page = 0;
      }
      render();
      byId('login').hidden = true;
      byId('dashboard').hidden = byId('tools').hidden = false;
      byId('dashboard').inert = false;
      text('status', saved ? '変更を反映しました。' : login ? '' : '一覧を更新しました。');
      if (invitation && !validInvitation(invitation)) invalidInvitation();
      else if (showCode) {
        if (change.createKey) current.creates.delete(change.createKey);
        showInvitation(result);
      } else if (created) {
        byId('users').querySelector('details').open = true;
        text('problem', 'このユーザーは作成済みです。新規作成せず、表示中のユーザーの招待コードを再発行してください。');
        byId('problem').scrollIntoView();
      } else if (duplicate || (!change && !issued.open && [...current.creates.values()].some(item => !item.found))) {
        text('problem', '作成結果を一覧で確認できません。再度招待する場合は、この画面で同じ名前と容量を入力してください。');
      } else if (saved && issuing) invalidInvitation();
      else if (stale) {
        text('problem', staleMessage + '最新の一覧でもう一度確認してください。');
        byId('problem').scrollIntoView();
      } else if (login || change?.path === '/admin/mode') byId('heading').focus();
      else if (saved && !issued.open) byId('list-title').focus({ preventScroll: true });
    } catch (status) {
      if (session !== current) return;
      const message = errors[status] || '通信に失敗しました。接続を確認してください。';
      if (login || status === 401 || status === 403) return logout(message);
      if (invitation) clearInvitation();
      text('status', '');
      // After a failed read, don't enable mutations against a stale list on a failed retry.
      const uncertain = typeof status !== 'number' || status >= 500;
      if (change?.createKey && uncertain) current.creates.set(change.createKey, { requestId: change.body.requestId });
      const retry = saved || stale || duplicate || !change || uncertain || status === 404 || status === 409;
      const outcome = saved ? '変更は完了しました。' : stale ? staleMessage :
        change && uncertain ? '変更結果を確認できません。' : '';
      const hint = issuing && (saved || duplicate || uncertain)
        ? '作成済みの場合は、同じユーザーの招待コードを再発行してください。' : '';
      text('problem', outcome + message + (retry ? '「一覧を更新」で最新の状態を取得してください。' : '') + hint);
      byId('dashboard').inert = retry;
      byId('problem').scrollIntoView();
    } finally {
      if (session === current) byId('enter').disabled = byId('refresh').disabled = false;
    }
  }
})();
</script>
</body>
</html>`, { headers });
}
