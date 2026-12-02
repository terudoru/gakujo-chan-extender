import { watchPage } from '../shared/page_watch.js';
import { allDocuments, sessionValue, setSessionValue } from '../shared/autofill_page.js';

type LoginTarget = { doc: Document; form: HTMLFormElement | null; username: HTMLInputElement; password: HTMLInputElement };
type LogWindow = Window & typeof globalThis & Record<string, { postMessage?: (message: string) => void }>;

declare const __mbgConfig: { debugLogging: boolean; savedUsername: string | null; savedPassword: string | null; savedCredentialRevision: string | null; logChannelName: string };

function loginAutofillAssist() {
  if (location.protocol !== 'https:' ||
      location.origin !== 'https://gakujo.iess.niigata-u.ac.jp') {
    return;
  }
  var assistVersion = 9;
  var debugLogging = __mbgConfig.debugLogging;
  var savedUsername = __mbgConfig.savedUsername;
  var savedPassword = __mbgConfig.savedPassword;
  var savedCredentialRevision = __mbgConfig.savedCredentialRevision;
  var logChannelName = __mbgConfig.logChannelName;
  window.__MBG_LOGIN_AUTOFILL_ASSIST_VERSION = assistVersion;
  window.__MBG_LOGIN_AUTOFILL_DISABLED = false;
  window.clearTimeout(window.__MBG_LOGIN_AUTOFILL_TIMER);
  window.clearTimeout(window.__MBG_LOGIN_AUTOFILL_SUBMIT_TIMER);
  if (window.__MBG_LOGIN_AUTOFILL_WATCH_DISPOSE) window.__MBG_LOGIN_AUTOFILL_WATCH_DISPOSE();
  window.clearInterval(window.__MBG_LOGIN_AUTOFILL_MONITOR);
  removeLegacyCredentialDigests();
  var pendingTarget: LoginTarget | null = null;

  function clearPendingSubmit() {
    if (!pendingTarget) return;
    window.clearTimeout(window.__MBG_LOGIN_AUTOFILL_SUBMIT_TIMER);
    pendingTarget.doc.removeEventListener('input', onFieldEdit, true);
    pendingTarget.doc.removeEventListener('change', onFieldEdit, true);
    pendingTarget = null;
  }

  function stopForUserEdit() {
    window.__MBG_LOGIN_AUTOFILL_USER_EDITED = true;
    clearPendingSubmit();
  }

  function onFieldEdit(event: Event) {
    if (event.isTrusted && pendingTarget &&
        (event.target === pendingTarget.username || event.target === pendingTarget.password)) {
      valuesStillMatch(pendingTarget);
    }
  }

  function valuesStillMatch(target: LoginTarget) {
    if (target.username.value === savedUsername && target.password.value === savedPassword) {
      return true;
    }
    stopForUserEdit();
    return false;
  }

  function report(event: string, detail: string) {
    var payload = {
      event: event,
      detail: detail || '',
      hasCredentials: !!(savedUsername && savedPassword),
      url: location.origin + location.pathname.replace(/;jsessionid=[^;/]*/gi, '')
    };
    try {
      if ((window as LogWindow)[logChannelName] && (window as LogWindow)[logChannelName].postMessage) {
        (window as LogWindow)[logChannelName].postMessage!(JSON.stringify(payload));
      }
    } catch (_) {
    }
    if (debugLogging) {
      try {
        console.log('MBG_LOGIN_AUTOFILL ' + JSON.stringify(payload));
      } catch (_) {
      }
    }
  }

  function reportState(event: string, detail: string) {
    var state = event + ':' + (detail || '');
    if (window.__MBG_LOGIN_AUTOFILL_LAST_REPORT === state) {
      return;
    }
    window.__MBG_LOGIN_AUTOFILL_LAST_REPORT = state;
    report(event, detail);
  }

  report('start', 'version=' + assistVersion);

  function pageSessionKey(suffix: string) {
    var normalizedUrl = location.origin + location.pathname.replace(/;[^/]*/g, '');
    return 'MBG_LOGIN_AUTOFILL_' + suffix + ':' + normalizedUrl;
  }

  function sessionKey(suffix: string) {
    return pageSessionKey(suffix) + ':' +
      (savedCredentialRevision || 'no-credentials');
  }

  function removeSessionValue(key: string) {
    try {
      if (window.sessionStorage) {
        window.sessionStorage.removeItem(key);
      }
    } catch (_) {
    }
  }

  function removeLegacyCredentialDigests() {
    var digest = /^[a-f0-9]{64}$/;
    if (digest.test(window.__MBG_LOGIN_AUTOFILL_SUBMITTED_KEY || '')) {
      delete window.__MBG_LOGIN_AUTOFILL_SUBMITTED_KEY;
    }
    try {
      var storage = window.sessionStorage;
      for (var i = storage.length - 1; i >= 0; i -= 1) {
        var key = storage.key(i);
        if (key && (
          /^MBG_LOGIN_AUTOFILL_(SUBMIT_COUNT|ERROR):.*:[a-f0-9]{64}$/.test(key) ||
          (key.indexOf('MBG_LOGIN_AUTOFILL_LAST_CREDENTIAL:') === 0 &&
            digest.test(storage.getItem(key) || ''))
        )) {
          removeSessionValue(key);
        }
      }
    } catch (_) {}
  }

  function hasLoginMessage(pattern: RegExp) {
    var documents = allDocuments();
    for (var i = 0; i < documents.length; i += 1) {
      var text = '';
      try {
        text = (documents[i].body &&
          (documents[i].body.innerText || documents[i].body.textContent) || '')
          .replace(/\s+/g, ' ')
          .toLowerCase();
      } catch (_) {
        continue;
      }
      if (pattern.test(text)) {
        return true;
      }
    }
    return false;
  }

  function hasLoginError() {
    return hasLoginMessage(/認証失敗|認証に失敗|ログイン失敗|ログインに失敗|ユーザーidまたはパスワード|ユーザidまたはパスワード|idまたはパスワード|パスワード.*違|invalid.*password|authentication.*failed|login.*failed/);
  }

  function hasLoginLockout() {
    // Scoped to the account or password: login pages also carry unrelated
    // notices about certificates or deadlines that expire.
    return hasLoginMessage(/(アカウント|ユーザー?id|ユーザ|ログインid|ログイン|id).{0,20}(ロックされ|ロック中)|ロックされています|パスワード.{0,20}(有効期限が切れ|期限切れ|期限が過ぎ)|パスワードを変更してください|パスワード.{0,10}変更が必要/);
  }

  function shouldBlockAutoSubmit() {
    if (window.__MBG_LOGIN_AUTOFILL_SUBMITTED_KEY ===
        (savedCredentialRevision || 'no-credentials')) {
      return true;
    }
    if (sessionValue(sessionKey('ERROR')) === '1') {
      return true;
    }
    var attempts = parseInt(sessionValue(sessionKey('SUBMIT_COUNT')) || '0', 10);
    if (attempts >= 1) {
      if (hasLoginError()) {
        setSessionValue(sessionKey('ERROR'), '1');
      }
      return true;
    }
    var currentCredentialKey = savedCredentialRevision || 'no-credentials';
    var previousCredentialKey = sessionValue(pageSessionKey('LAST_CREDENTIAL'));
    var credentialsChanged = previousCredentialKey &&
      previousCredentialKey !== currentCredentialKey;
    if (hasLoginLockout() || (hasLoginError() && !credentialsChanged)) {
      setSessionValue(sessionKey('ERROR'), '1');
      return true;
    }
    return false;
  }

  function markAutoSubmitAttempted() {
    window.__MBG_LOGIN_AUTOFILL_SUBMITTED_KEY =
      savedCredentialRevision || 'no-credentials';
    setSessionValue(
      pageSessionKey('LAST_CREDENTIAL'),
      savedCredentialRevision || 'no-credentials'
    );
    var key = sessionKey('SUBMIT_COUNT');
    var attempts = parseInt(sessionValue(key) || '0', 10);
    if (!isFinite(attempts) || attempts < 0) {
      attempts = 0;
    }
    setSessionValue(key, String(attempts + 1));
  }

  // A field or logout control can have layout inside a hidden frame. Keep
  // frame visibility out of allDocuments so hidden error text is still read.
  function hasVisibleFrameChain(doc: Document) {
    try {
      while (doc !== document) {
        var view = doc.defaultView;
        if (!view || view.document !== doc) return false;
        var frame = view.frameElement;
        if (!frame || !frame.getClientRects().length) return false;
        doc = frame.ownerDocument;
        var style = doc.defaultView?.getComputedStyle(frame);
        if (style?.visibility !== 'visible' || style.opacity === '0' ||
            frame.checkVisibility?.({checkOpacity: true}) === false) return false;
      }
      return doc.defaultView?.document === doc;
    } catch (_) {
      return false;
    }
  }

  function visible(element: Element | null) {
    if (!element || !hasVisibleFrameChain(element.ownerDocument)) {
      return false;
    }
    var pageWindow = element.ownerDocument.defaultView || window;
    var style = pageWindow.getComputedStyle(element);
    return style.display !== 'none' &&
      style.visibility !== 'hidden' &&
      style.opacity !== '0' &&
      element.getClientRects().length > 0;
  }

  function hasAuthenticatedMarker() {
    var documents = allDocuments();
    for (var d = 0; d < documents.length; d += 1) {
      var controls = Array.prototype.slice.call(
        documents[d].querySelectorAll('a, button, input, [role="button"], img, #logout')
      );
      for (var i = 0; i < controls.length; i += 1) {
        if (!visible(controls[i])) {
          continue;
        }
        var text = [
          controls[i].innerText,
          controls[i].textContent,
          controls[i].value,
          controls[i].getAttribute('alt'),
          controls[i].getAttribute('aria-label'),
          controls[i].getAttribute('title')
        ].filter(Boolean).join(' ').replace(/\s+/g, ' ').toLowerCase();
        if (/ログアウト|ログオフ|sign\s*out|log\s*out/.test(text)) {
          return true;
        }
      }
    }
    return false;
  }

  function hasAttemptToReset() {
    var attempts = parseInt(
      sessionValue(sessionKey('SUBMIT_COUNT')) || '0',
      10
    );
    return !!window.__MBG_LOGIN_AUTOFILL_SUBMITTED_KEY ||
      (isFinite(attempts) && attempts >= 1);
  }

  function resetAttemptAfterAuthentication() {
    if (!hasAttemptToReset()) {
      return;
    }
    delete window.__MBG_LOGIN_AUTOFILL_SUBMITTED_KEY;
    removeSessionValue(sessionKey('ERROR'));
    removeSessionValue(sessionKey('SUBMIT_COUNT'));
    removeSessionValue(pageSessionKey('LAST_CREDENTIAL'));
    reportState('authenticated', 'attempt-reset');
  }

  function fieldLabelText(input: HTMLInputElement) {
    var pieces = [
      input.getAttribute('name'),
      input.getAttribute('id'),
      input.getAttribute('placeholder'),
      input.getAttribute('aria-label'),
      input.getAttribute('title')
    ];

    var ownerDocument = input.ownerDocument || document;
    var pageWindow = ownerDocument.defaultView || window;
    if (input.id && pageWindow.CSS && pageWindow.CSS.escape) {
      var label = ownerDocument.querySelector<HTMLElement>('label[for="' + pageWindow.CSS.escape(input.id) + '"]');
      if (label) {
        pieces.push(label.innerText || label.textContent);
      }
    }

    var wrappingLabel = input.closest('label');
    if (wrappingLabel) {
      pieces.push(wrappingLabel.innerText || wrappingLabel.textContent);
    }
    return pieces.filter(Boolean).join(' ').replace(/\s+/g, ' ').trim().toLowerCase();
  }

  function isKnownUsernameField(input: HTMLInputElement) {
    var type = (input.getAttribute('type') || 'text').toLowerCase();
    if (type !== 'text' && type !== 'email' && type !== 'tel' && type !== '') {
      return false;
    }

    var identifiers = [
      input.getAttribute('name'),
      input.getAttribute('id')
    ].filter(Boolean);
    var knownIdentifiers = ['userid', 'loginid', 'username', 'jusername'];
    for (var i = 0; i < identifiers.length; i += 1) {
      var normalized = identifiers[i]!.toLowerCase().replace(/[\s_-]+/g, '');
      if (knownIdentifiers.indexOf(normalized) !== -1) {
        return true;
      }
    }
    return false;
  }

  function isPasswordInput(input: HTMLInputElement) {
    return (input.getAttribute('type') || '').toLowerCase() === 'password' &&
      (input.getAttribute('name') || '').toLowerCase() !== 'ninshocode' &&
      (input.getAttribute('id') || '').toLowerCase() !== 'ninshocode';
  }

  function isPasswordChangeField(input: HTMLInputElement) {
    var identifier = [
      input.getAttribute('name'),
      input.getAttribute('id')
    ].filter(Boolean).join(' ').toLowerCase().replace(/[\s_-]+/g, '');
    if (/(?:new|confirm|confirmation|old|current)(?:password|passwd|pwd)|(?:password|passwd|pwd)(?:new|confirm|confirmation|old|current)/.test(identifier)) {
      return true;
    }

    var autocomplete = (input.getAttribute('autocomplete') || '').toLowerCase();
    if (autocomplete === 'new-password') {
      return true;
    }

    var text = fieldLabelText(input);
    return /パスワード.{0,8}(?:変更|確認|再入力)|(?:新しい|新規|現在|現行|旧|確認用|再入力).{0,8}パスワード|再入力/.test(text);
  }

  function firstVisible<T extends HTMLElement>(inputs: T[], predicate: (input: T) => boolean): T | null {
    for (var i = 0; i < inputs.length; i += 1) {
      if (visible(inputs[i]) && predicate(inputs[i])) {
        return inputs[i];
      }
    }
    return null;
  }

  function findLoginFields(doc: Document): LoginTarget | null {
    var inputs: HTMLInputElement[] = Array.prototype.slice.call(doc.querySelectorAll('input'));
    var password = firstVisible(inputs, isPasswordInput);
    if (!password) {
      return null;
    }

    var form = password.form;
    var formInputs: HTMLInputElement[] = form ?
      Array.prototype.slice.call(form.querySelectorAll('input')) :
      inputs;
    var visiblePasswordInputs = formInputs.filter(function(input) {
      return visible(input) && isPasswordInput(input);
    });
    if (visiblePasswordInputs.length >= 2 ||
        visiblePasswordInputs.some(isPasswordChangeField)) {
      return null;
    }

    var username = firstVisible(formInputs, function(input) {
      return input.form === form && isKnownUsernameField(input);
    });

    if (!username) {
      return null;
    }

    return {
      doc: doc,
      form: form,
      username: username,
      password: password
    };
  }

  function findLoginTarget() {
    var documents = allDocuments();
    for (var i = 0; i < documents.length; i += 1) {
      var target = findLoginFields(documents[i]);
      if (target) {
        return target;
      }
    }
    return null;
  }

  function sameLoginTarget(a: LoginTarget, b: LoginTarget | null) {
    return b !== null && a.doc === b.doc && a.form === b.form &&
      a.username === b.username && a.password === b.password;
  }

  function setInputValue(input: HTMLInputElement, value: string) {
    var pageWindow = input.ownerDocument.defaultView || window;
    var descriptor = pageWindow.HTMLInputElement &&
      Object.getOwnPropertyDescriptor(pageWindow.HTMLInputElement.prototype, 'value');
    input.focus();
    try {
      input.dispatchEvent(new pageWindow.InputEvent('beforeinput', {
        bubbles: true,
        cancelable: true,
        inputType: 'insertReplacementText',
        data: value
      }));
    } catch (_) {
    }
    if (descriptor && descriptor.set) {
      descriptor.set.call(input, value);
    } else {
      input.value = value;
    }
    input.dispatchEvent(new pageWindow.InputEvent('input', {
      bubbles: true,
      inputType: 'insertReplacementText',
      data: value
    }));
    input.dispatchEvent(new pageWindow.Event('change', { bubbles: true }));
    input.blur();
  }

  function setIfMissing(element: Element, name: string, value: string) {
    if (!element.getAttribute(name)) {
      element.setAttribute(name, value);
    }
  }

  function enableCredentialAutofill(target: LoginTarget) {
    if (target.form) {
      target.form.setAttribute('autocomplete', 'on');
    }

    target.username.setAttribute('autocomplete', 'username');
    target.username.setAttribute('autocapitalize', 'none');
    target.username.setAttribute('autocorrect', 'off');
    target.username.setAttribute('spellcheck', 'false');
    target.username.setAttribute('enterkeyhint', 'next');
    setIfMissing(target.username, 'name', 'username');
    setIfMissing(target.username, 'id', 'username');
    setIfMissing(target.username, 'aria-label', 'ログインID');

    target.password.setAttribute('autocomplete', 'current-password');
    target.password.setAttribute('autocapitalize', 'none');
    target.password.setAttribute('autocorrect', 'off');
    target.password.setAttribute('spellcheck', 'false');
    target.password.setAttribute('enterkeyhint', 'done');
    setIfMissing(target.password, 'name', 'password');
    setIfMissing(target.password, 'id', 'password');
    setIfMissing(target.password, 'aria-label', 'パスワード');
  }

  function findSubmitControl(target: LoginTarget) {
    var scope = target.form || target.doc;
    var candidates: HTMLInputElement[] = Array.prototype.slice.call(
      scope.querySelectorAll('button, input, a, [role="button"]')
    );
    return firstVisible(candidates, function(element) {
      var type = (element.getAttribute('type') || '').toLowerCase();
      if (element === target.username || element === target.password ||
          type === 'hidden' || type === 'password' || type === 'text') {
        return false;
      }
      var text = [
        element.innerText,
        element.textContent,
        element.value,
        element.getAttribute('aria-label'),
        element.getAttribute('title')
      ].filter(Boolean).join(' ').toLowerCase();
      var idText = [
        element.getAttribute('id'),
        element.getAttribute('name'),
        element.getAttribute('class')
      ].filter(Boolean).join(' ').toLowerCase();
      return type === 'submit' ||
        type === 'image' ||
        /login|log in|sign in|submit|ログイン|サインイン|送信|認証|次へ/.test(text) ||
        /login|submit|auth/.test(idText);
    });
  }

  function hasAllowedAction(target: LoginTarget, submitter: HTMLElement | null) {
    if (!target.form) {
      return false;
    }
    try {
      var actions = [target.form.getAttribute('action') || target.doc.URL];
      if (submitter && submitter.getAttribute('formaction') !== null) {
        actions.push(submitter.getAttribute('formaction') || target.doc.URL);
      }
      for (var i = 0; i < actions.length; i += 1) {
        var action = new URL(actions[i], target.doc.URL);
        var effectiveAction = new URL(actions[i], target.doc.baseURI || target.doc.URL);
        if (action.protocol !== 'https:' || action.origin !== location.origin ||
            effectiveAction.origin !== location.origin ||
            action.origin !== 'https://gakujo.iess.niigata-u.ac.jp') {
          return false;
        }
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  function submitForm(target: LoginTarget) {
    if (window.__MBG_LOGIN_AUTOFILL_DISABLED || !sameLoginTarget(target, findLoginTarget())) {
      return;
    }
    var submitter = findSubmitControl(target);
    if (!hasAllowedAction(target, submitter)) {
      reportState('skip', 'foreign-action');
      return;
    }
    if (shouldBlockAutoSubmit()) {
      report('submit-blocked', 'session-limit-or-error');
      return;
    }
    if (!valuesStillMatch(target)) return;
    markAutoSubmitAttempted();

    var form = target.form;
    var doc = target.doc;
    var pageWindow = doc.defaultView || window;
    var password = target.password;

    if (form &&
        form.id === 'wf_PTW0000011_20120827233559-form' &&
        typeof pageWindow.send === 'function') {
      report('submit', 'campus-square-send');
      pageWindow.send();
      return;
    }

    if (submitter) {
      report('submit', 'click');
      submitter.click();
      return;
    }
    if (form && form.requestSubmit) {
      report('submit', 'requestSubmit');
      form.requestSubmit();
      return;
    }
    if (form && form.submit) {
      report('submit', 'formSubmit');
      form.submit();
      return;
    }
    report('submit', 'enter-key');
    password.focus();
    password.dispatchEvent(new pageWindow.KeyboardEvent('keydown', {
      key: 'Enter',
      code: 'Enter',
      keyCode: 13,
      which: 13,
      bubbles: true
    }));
  }

  function assist() {
    if (window.__MBG_LOGIN_AUTOFILL_DISABLED || window.__MBG_LOGIN_AUTOFILL_USER_EDITED) {
      return;
    }
    if (pendingTarget && !valuesStillMatch(pendingTarget)) return;
    var target = findLoginTarget();
    if (pendingTarget) {
      if (sameLoginTarget(pendingTarget, target)) return;
      clearPendingSubmit();
    }
    if (!target) {
      window.__MBG_LOGIN_AUTOFILL_CHALLENGE_VISIBLE = false;
      if (hasAttemptToReset() && hasAuthenticatedMarker()) {
        resetAttemptAfterAuthentication();
      }
      reportState('skip', 'not-login-form');
      return;
    }

    if (!hasAllowedAction(target, findSubmitControl(target))) {
      reportState('skip', 'foreign-action');
      return;
    }
    if (!window.__MBG_LOGIN_AUTOFILL_CHALLENGE_VISIBLE) {
      window.__MBG_LOGIN_AUTOFILL_CHALLENGE_VISIBLE = true;
      report('challenge', 'target-found');
    }
    enableCredentialAutofill(target);

    if (!savedUsername || !savedPassword || shouldBlockAutoSubmit()) {
      reportState('ready-no-submit', 'target-found');
      if (debugLogging) {
        console.log('MBG_LOGIN_AUTOFILL_ASSIST_READY');
      }
      return;
    }

    report('fill', 'target-found form=' + (target.form ? target.form.id : 'none'));
    setInputValue(target.username, savedUsername);
    setInputValue(target.password, savedPassword);
    if (!valuesStillMatch(target)) return;
    pendingTarget = target;
    target.doc.addEventListener('input', onFieldEdit, true);
    target.doc.addEventListener('change', onFieldEdit, true);
    window.__MBG_LOGIN_AUTOFILL_SUBMIT_TIMER = window.setTimeout(function() {
      if (pendingTarget !== target) return;
      if (!valuesStillMatch(target!)) return;
      clearPendingSubmit();
      submitForm(target!);
    }, 250);
  }

  assist();
  var disposeWatch = watchPage(window, assist, { fallbackMs: 5000, legacyIntervalMs: 1000 });
  window.__MBG_LOGIN_AUTOFILL_WATCH_DISPOSE = function() {
    if (pendingTarget) valuesStillMatch(pendingTarget);
    clearPendingSubmit();
    disposeWatch();
  };
}

loginAutofillAssist();
