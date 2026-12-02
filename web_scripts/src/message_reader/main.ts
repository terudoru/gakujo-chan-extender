import { watchPage } from '../shared/page_watch.js';
import { injectedButton, styleInjected } from '../shared/design.js';
import { mainFrameDocument, mainFrameFirstDocuments } from '../shared/main_frame_document.js';
function messageReader() {
  var version = 9;
  if (window.__MBG_MESSAGE_READER_VERSION === version) {
    if (window.__MBG_MESSAGE_READER_UPDATE) {
      window.__MBG_MESSAGE_READER_UPDATE();
    }
    return;
  }
  if (window.__MBG_MESSAGE_READER_DISPOSE) {
    window.__MBG_MESSAGE_READER_DISPOSE();
  }
  window.__MBG_MESSAGE_READER_VERSION = version;
  var disposed = false;
  var reading = false;
  var reloadTimeout: number | undefined | null;
  var cancelPendingFrame: (() => void) | null | undefined;
  var controlsDocument = document;
  var boundButtons = new WeakSet<HTMLButtonElement>();

  window.__MBG_MESSAGE_READER_DISPOSE = function() {
    disposed = true;
    window.clearTimeout(reloadTimeout!);
    window.clearTimeout(confirmTimer!);
    if (cancelPendingFrame) {
      cancelPendingFrame();
    }
  };

  function messageTable(doc?: Document) {
    doc = doc || mainFrameDocument() || document;
    return doc.querySelector<HTMLTableElement>('table.normal:nth-child(9)');
  }

  function smartphoneUnreadList() {
    var docs = mainFrameFirstDocuments();
    for (var i = 0; i < docs.length; i += 1) {
      var doc = docs[i];
      var text = doc.body && (doc.body.innerText || doc.body.textContent) || '';
      if (text.indexOf('未読一覧') < 0) continue;
      var items = doc.querySelectorAll<HTMLElement>('div.button[onclick*="seqNo="]');
      var table = items.length && items[0].closest('table');
      // Skip the message's own inner table, including for a single-item list.
      table = table && table.parentNode && (table.parentNode as Element).closest('table');
      while (table) {
        var containsAll = true;
        for (var j = 0; j < items.length; j += 1) {
          if (!table.contains(items[j])) {
            containsAll = false;
            break;
          }
        }
        if (containsAll) break;
        table = table.parentNode && (table.parentNode as Element).closest('table');
      }
      if (table && table.parentNode) {
        return {document: doc, table: table, items: items};
      }
    }
    return null;
  }

  function absoluteCampusUrl(url: string | null, doc: Document) {
    var value = String(url || '').trim();
    if (!value || value.charAt(0) === '#') {
      return '';
    }
    var bases = [];
    try {
      bases.push(doc && doc.baseURI);
    } catch (e) {}
    try {
      bases.push(doc && doc.location && doc.location.href);
    } catch (e) {}
    bases.push('https://gakujo.iess.niigata-u.ac.jp/campusweb/');
    var parsed;
    for (var i = 0; i < bases.length; i += 1) {
      if (!bases[i]) {
        continue;
      }
      try {
        parsed = new URL(value, bases[i]);
        break;
      } catch (e) {
        // Try the next owning-document base or the fixed fallback.
      }
    }
    if (!parsed || parsed.protocol !== 'https:' ||
        parsed.hostname !== 'gakujo.iess.niigata-u.ac.jp' ||
        (parsed.port !== '' && parsed.port !== '443') ||
        parsed.username !== '' || parsed.password !== '') {
      return '';
    }
    return parsed.href;
  }

  function isHiddenMessageItem(item: HTMLElement) {
    var owningWindow = item.ownerDocument.defaultView || window;
    for (var node: HTMLElement | null = item; node; node = node.parentElement) {
      if (node.getAttribute('data-mbg-message-filtered') === 'true' ||
          node.style.display === 'none' ||
          owningWindow.getComputedStyle(node).display === 'none') {
        return true;
      }
    }
    return false;
  }

  function unreadUrls(limit: number) {
    var doc = mainFrameDocument() || document;
    var table = messageTable(doc);
    if (!table) {
      var list = smartphoneUnreadList();
      var mobileUrls = [];
      if (list) {
        for (var m = 0; m < list.items.length && mobileUrls.length < limit; m += 1) {
          var item = list.items[m];
          if (isHiddenMessageItem(item)) continue;
          var match = String(item.getAttribute('onclick') || '')
            .match(/\blocation\.href\s*=\s*(['"])(.*?)\1/);
          var mobileUrl = match && absoluteCampusUrl(
            match[2].replace(/&amp;/g, '&'), item.ownerDocument || list.document
          );
          if (mobileUrl) mobileUrls.push(mobileUrl);
        }
      }
      return mobileUrls;
    }
    var owningDocument = table.ownerDocument || doc;
    var owningWindow = owningDocument.defaultView || window;
    var urls = [];
    for (var i = 1; i < table.rows.length && urls.length < limit; i += 1) {
      var row = table.rows[i];
      if (row.getAttribute('data-mbg-message-filtered') === 'true' ||
          row.style.display === 'none' ||
          owningWindow.getComputedStyle(row).display === 'none') {
        continue;
      }
      var link = row.querySelector('a[href]');
      if (link) {
        var url = absoluteCampusUrl(link.getAttribute('href'), owningDocument);
        if (url) {
          urls.push(url);
        }
      }
    }
    return urls;
  }

  function inputValue() {
    var input = controlsDocument.getElementById('mbg-read-num-input') as HTMLInputElement | null;
    var value = input ? Number(input.value) : 0;
    return isFinite(value) && value > 0 ? Math.floor(value) : 0;
  }

  function markReadWithFrame(url: string) {
    return new Promise<boolean>(function(resolve) {
      var frame = document.createElement('iframe');
      var settled = false;
      var timeoutId: number | undefined;

      function finish(success: boolean) {
        if (settled) {
          return;
        }
        settled = true;
        cancelPendingFrame = null;
        window.clearTimeout(timeoutId);
        frame.remove();
        resolve(success);
      }

      frame.setAttribute('data-mbg-message-reader-owned', 'true');
      cancelPendingFrame = function() { finish(false); };
      frame.style.display = 'none';
      frame.onload = function() {
        var html = '';
        try {
          html = frame.contentDocument!.documentElement.outerHTML;
        } catch (e) {
          finish(false);
          return;
        }
        finish(!isSessionLostPage(html));
      };
      frame.onerror = function() {
        finish(false);
      };
      timeoutId = window.setTimeout(function() {
        finish(false);
      }, 5000);
      frame.src = url;
      document.body.appendChild(frame);
    });
  }

  // A 200 answer can still be Gakujo's expired-page or login page, in which
  // case the message was not opened and is still unread.
  function isSessionLostPage(text: string) {
    return /ページの有効期限|有効期限が過ぎています|type=["']?password|name=["']?password/i
      .test(String(text || ''));
  }

  async function markRead(url: string) {
    var controller = typeof AbortController === 'function'
      ? new AbortController() : null;
    var timeoutId: number | undefined;
    try {
      return await Promise.race([
        (async function() {
          var response = await fetch(url, {
            credentials: 'include',
            signal: controller ? controller.signal : undefined
          });
          if (response.ok) {
            return !isSessionLostPage(await response.text());
          }
          return false;
        })(),
        new Promise<boolean>(function(resolve) {
          timeoutId = window.setTimeout(function() {
            resolve(false);
            if (controller) controller.abort();
          }, 15000);
        })
      ]);
    } catch (e) {
      // Fall through to the iframe request.
    } finally {
      window.clearTimeout(timeoutId);
    }
    if (disposed) {
      return false;
    }
    try {
      return await markReadWithFrame(url);
    } catch (e) {
      return false;
    }
  }

  function statusElement(target?: HTMLElement | null) {
    var status = controlsDocument.getElementById('mbg-read-status');
    if (status) {
      return status;
    }
    target = target || controlsDocument.getElementById('tabmenutable');
    if (!target) {
      return null;
    }
    status = controlsDocument.createElement('span');
    status.id = 'mbg-read-status';
    status.setAttribute('data-mbg-message-reader-owned', 'true');
    status.setAttribute('aria-live', 'polite');
    styleInjected(status, controlsDocument, 'text');
    status.style.marginInlineStart = '6px';
    target.appendChild(status);
    return status;
  }

  function showStatus(successCount: number, failureCount: number) {
    var status = statusElement();
    if (status) {
      status.textContent = successCount + '件を既読にしました（失敗' +
        failureCount + '件）';
    }
  }

  var confirmTimer: number | null = null;
  var confirmUrls: string[] | null = null;

  function disarm(button: HTMLElement | null) {
    window.clearTimeout(confirmTimer!);
    confirmTimer = null;
    confirmUrls = null;
    if (button) {
      button.textContent = '既読にする';
    }
  }

  async function readerCall() {
    if (disposed || reading || reloadTimeout) {
      return;
    }
    var urls = unreadUrls(inputValue());
    if (!urls.length) {
      return;
    }
    var confirmButton = controlsDocument.getElementById('mbg-read-button');
    // Gakujo cannot mark a message unread again, so a stray tap must not
    // read messages the student has not seen: the first tap only asks.
    if (!confirmTimer || !confirmUrls || confirmUrls.length !== urls.length ||
        confirmUrls.some(function(url, index) { return url !== urls[index]; })) {
      disarm(confirmButton);
      confirmUrls = urls;
      if (confirmButton) {
        confirmButton.textContent =
          urls.length + '件を既読（もう一度押す）';
      }
      confirmTimer = window.setTimeout(function() {
        disarm(controlsDocument.getElementById('mbg-read-button'));
      }, 5000);
      return;
    }
    disarm(confirmButton);
    var table = messageTable();
    var list = table ? null : smartphoneUnreadList();
    var listTable = table || list && list.table;
    var listDocument = listTable && listTable.ownerDocument;
    reading = true;
    var button = controlsDocument.getElementById('mbg-read-button') as HTMLButtonElement | null;
    if (button) {
      button.disabled = true;
    }
    var successCount = 0;
    var failureCount = 0;
    try {
      for (var i = 0; i < urls.length && !disposed; i += 1) {
        if (await markRead(urls[i])) {
          successCount += 1;
        } else {
          failureCount += 1;
        }
      }
      if (disposed) {
        return;
      }
      showStatus(successCount, failureCount);
      if (failureCount > 0) {
        return;
      }
      reloadTimeout = window.setTimeout(function() {
        reloadTimeout = null;
        // The main frame may now contain an editor with unsaved inputs.
        if (!disposed && listTable && listTable.isConnected &&
            (listDocument === document || mainFrameDocument() === listDocument)) {
          location.reload();
        } else if (button && !disposed) {
          button.disabled = false;
        }
      }, 1000);
    } finally {
      reading = false;
      if (button && !disposed && !reloadTimeout) {
        button.disabled = false;
      }
    }
  }

  function addControls() {
    if (disposed) {
      return false;
    }
    var table = messageTable();
    var list = table ? null : smartphoneUnreadList();
    if (!table && !list) {
      return false;
    }
    controlsDocument = list ? list.document : document;
    var target = controlsDocument.getElementById(
      list ? 'mbg-read-controls' : 'tabmenutable'
    );
    if (list && !target) {
      target = controlsDocument.createElement('div');
      target.id = 'mbg-read-controls';
      target.setAttribute('data-mbg-message-reader-owned', 'true');
      list.table.parentNode!.insertBefore(target, list.table);
    }
    if (!target) {
      return false;
    }
    if (!controlsDocument.getElementById('mbg-read-button')) {
      var button = injectedButton(controlsDocument, '既読にする', { primary: true });
      button.id = 'mbg-read-button';
      button.setAttribute('data-mbg-message-reader-owned', 'true');
      button.style.margin = '2px 6px 2px 2px';
      target.appendChild(button);
    }
    // A disposed version may leave its owned button disabled by an old batch.
    // Adopt once so polling never re-enables a batch owned by this instance.
    var readButton = controlsDocument.getElementById('mbg-read-button') as HTMLButtonElement | null;
    if (readButton && readButton.getAttribute('data-mbg-message-reader-owned') === 'true' &&
        !boundButtons.has(readButton)) {
      boundButtons.add(readButton);
      readButton.disabled = false;
      readButton.addEventListener('click', readerCall);
    }
    if (!controlsDocument.getElementById('mbg-read-num-input')) {
      var input = controlsDocument.createElement('input');
      input.id = 'mbg-read-num-input';
      input.type = 'number';
      input.setAttribute('data-mbg-message-reader-owned', 'true');
      input.defaultValue = '5';
      input.pattern = '\\d*';
      input.placeholder = '既読にする数(半角数字)';
      input.setAttribute('aria-label', '既読にする件数');
      styleInjected(input, controlsDocument, 'field');
      input.style.width = '5em';
      target.appendChild(input);
    }
    statusElement(target);
    return true;
  }

  window.__MBG_MESSAGE_READER_UPDATE = addControls;
  addControls();
  window.clearInterval(window.__MBG_MESSAGE_READER_INTERVAL);
  if (window.__MBG_MESSAGE_READER_WATCH_DISPOSE) window.__MBG_MESSAGE_READER_WATCH_DISPOSE();
  window.__MBG_MESSAGE_READER_WATCH_DISPOSE = watchPage(window, addControls, { fallbackMs: 5000, legacyIntervalMs: 500 });
}

messageReader();
