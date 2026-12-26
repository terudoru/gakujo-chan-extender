import { X } from 'lucide';
import { injectedButton, styleInjected } from '../shared/design.js';

function timeoutPopup() {
  function postExpired(message: 'auto' | 'manual') {
    try { window.MbgSessionExpired?.postMessage(message); } catch (e) {}
  }

  // Reloading would discard user input, which the expired session cannot submit.
  function hasUnsavedInput(doc: Document = document): boolean {
    if (window.__MBG_ACTIVE_UPLOAD_PREVIEW?.requestDiscard) return true;
    if (doc.designMode === 'on' && doc.body?.textContent?.trim()) return true;
    for (const element of Array.from(doc.querySelectorAll('input, textarea, select, [contenteditable]'))) {
      if (element.closest('[id^="mbg-"],[class*="mbg-"]')) continue;
      if (element.hasAttribute('contenteditable') &&
          element.getAttribute('contenteditable')?.toLowerCase() !== 'false' &&
          element.textContent?.trim()) return true;
      const tag = element.tagName.toLowerCase();
      if (tag === 'select') {
        const select = element as HTMLSelectElement;
        const options = Array.from(select.options);
        if (!select.multiple && !options.some(option => option.defaultSelected)) {
          if (select.selectedIndex > 0) return true;
        } else if (options.some(option => option.selected !== option.defaultSelected)) {
          return true;
        }
      } else if (tag === 'input' || tag === 'textarea') {
        const input = element as HTMLInputElement;
        if (input.type === 'file' && input.files?.length) return true;
        if (/^(checkbox|radio)$/.test(input.type) && input.checked !== input.defaultChecked) return true;
        if (/^(textarea|text|search|email|url|tel|number)$/.test(input.type) &&
            !input.matches(':disabled') && !input.readOnly && input.getClientRects().length &&
            input.value !== input.defaultValue) return true;
      }
    }
    for (const frame of Array.from(doc.querySelectorAll('iframe, frame'))) {
      try {
        const child = (frame as HTMLIFrameElement).contentWindow?.document;
        if (child && hasUnsavedInput(child)) return true;
      } catch (e) {}
    }
    return false;
  }

  function stopAutoReopen() {
    window.clearInterval(window.__MBG_TIMEOUT_REOPEN_INTERVAL);
    window.__MBG_TIMEOUT_REOPEN_INTERVAL = undefined;
  }

  function addButton(banner: HTMLElement, label: string, action: EventListener, primary: boolean) {
    var button = injectedButton(document, label, primary ? { primary } : { icon: X });
    button.addEventListener('click', action);
    banner.appendChild(button);
  }

  function showBanner(isWarning: boolean, sourceWindow: Window) {
    var banner = document.getElementById('mbg-timeout-banner') as (HTMLElement & {__MBG_TIMEOUT_TOKEN?: object}) | null;
    if (!banner) {
      banner = document.createElement('div');
      banner.id = 'mbg-timeout-banner';
      banner.setAttribute('role', 'status');
      banner.className = 'mbg-design-popup';
      styleInjected(banner, document, 'glass');
      banner.style.cssText = 'position:fixed;top:0;left:0;right:0;' +
        'z-index:2147483647;box-sizing:border-box;padding:12px 16px;' +
        'display:flex;align-items:center;flex-wrap:wrap;gap:8px 12px;' +
        'max-height:100vh;overflow:auto;';
      (document.body || document.documentElement).appendChild(banner);
    }
    banner.textContent = '';
    var message = document.createElement('span');
    message.style.cssText = 'flex:1 1 240px;min-width:0;overflow-wrap:anywhere;';
    message.textContent = isWarning
      ? '学情のログイン期限まで約5分'
      : '学情のログイン期限切れ。レポートを開き直すと下書きを復元';
    banner.appendChild(message);
    if (isWarning) {
      addButton(banner, '延長する', function() {
        function extend(target: Window | null) {
          if (target && typeof target.extendSession === 'function') {
            target.extendSession();
            banner!.remove();
            return true;
          }
          return false;
        }
        try { if (extend(sourceWindow)) return; } catch (e) {}
        try { if (extend(window.top)) return; } catch (e) {}
        try { if (extend(window.parent)) return; } catch (e) {}
        if (typeof window.extendSession === 'function') {
          window.extendSession();
          banner!.remove();
        }
      }, true);
    } else {
      addButton(banner, 'ログインし直す', function() { postExpired('manual'); }, true);
    }
    addButton(banner, '閉じる', function() {
      banner!.remove();
      stopAutoReopen();
    }, false);
    return banner;
  }

  function showMessage(isWarning: boolean, sourceWindow: Window, token: object) {
    stopAutoReopen();
    const banner = showBanner(isWarning, sourceWindow);
    // The banner element is reused; only close the message this call showed.
    banner.__MBG_TIMEOUT_TOKEN = token;
    if (!isWarning) {
      const tryReopen = function() {
        if (window.__MBG_TIMEOUT_REOPEN_INTERVAL !== interval) return;
        if (!document.contains(banner) || banner.__MBG_TIMEOUT_TOKEN !== token) {
          stopAutoReopen();
        } else if (!hasUnsavedInput()) {
          postExpired('auto');
        }
      };
      const interval = window.setInterval(tryReopen, 2000);
      window.__MBG_TIMEOUT_REOPEN_INTERVAL = interval;
      tryReopen();
    }
    return banner;
  }

  function wrapWindow(target: Window | null) {
    try {
      if (!target || !target.document || target.__MBG_TIMEOUT_POPUP_WRAPPED) {
        return;
      }
      var originalOpen = target.open;
      target.open = function(this: Window, url?: string | URL) {
        var candidate = String(url);
        try {
          var base = target.location.href;
          if (!/^https?:\/\//i.test(base)) base = window.location.href;
          candidate = new URL(url!, base).href;
        } catch (e) {}
        var match = candidate.match(
          /\/theme\/default\/(TimeoutAlert|Timeout)\.html(?:[?#]|$)/
        );
        if (!match) {
          return originalOpen.apply(this, arguments as unknown as [string?, string?, string?]);
        }
        var token = {};
        var banner = showMessage(match[1] === 'TimeoutAlert', target, token);
        return {
          closed: false,
          focus: function() {},
          blur: function() {},
          close: function(this: {closed: boolean}) {
            this.closed = true;
            if (banner.__MBG_TIMEOUT_TOKEN === token && document.contains(banner)) {
              banner!.remove();
              stopAutoReopen();
            }
          },
          document: null,
          location: null
        };
      } as typeof target.open;
      // The portal alerts just before opening Timeout.html, and nothing can
      // continue until that dialog is dismissed.
      var originalAlert = target.alert;
      target.alert = function(this: Window, message?: unknown) {
        if (String(message).trim() !== 'タイムアウトしました。') {
          return originalAlert.apply(this, arguments as unknown as [unknown?]);
        }
        showMessage(false, target!, {});
      };
      target.__MBG_TIMEOUT_POPUP_WRAPPED = true;
    } catch (e) {}
  }

  wrapWindow(window);
  try {
    var frame = document.getElementById('main-frame-if') as (HTMLIFrameElement & {__MBG_TIMEOUT_POPUP_ATTACHED?: boolean}) | null;
    if (frame) {
      if (!frame.__MBG_TIMEOUT_POPUP_ATTACHED) {
        frame.addEventListener('load', function() {
          wrapWindow(frame!.contentWindow);
        });
        frame.__MBG_TIMEOUT_POPUP_ATTACHED = true;
      }
      wrapWindow(frame.contentWindow);
    }
  } catch (e) {}
}

timeoutPopup();
