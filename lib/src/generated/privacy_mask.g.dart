// GENERATED FILE - DO NOT EDIT.
// Source: web_scripts/src/privacy_mask/main.ts
// Regenerate with: npm --prefix web_scripts run build

import 'dart:convert';

String gakujoPrivacyMaskJs(Map<String, Object?> config) =>
    _gakujoPrivacyMaskJsPrefix +
    jsonEncode(config) +
    _gakujoPrivacyMaskJsSuffix;

const String _gakujoPrivacyMaskJsPrefix = r'''(function(__mbgConfig) {
"use strict";
(() => {
  // web_scripts/src/shared/page_watch.ts
  function collectPageDocuments(win) {
    var docs = [];
    function collect(current) {
      try {
        var doc = current.document;
        if (!doc || docs.indexOf(doc) >= 0 || doc.defaultView === null) return;
        docs.push(doc);
        for (var i = 0; i < current.frames.length; i += 1) {
          try {
            collect(current.frames[i]);
          } catch (_) {
          }
        }
      } catch (_) {
      }
    }
    collect(win);
    return docs;
  }
  function watchPage(win, callback, options) {
    var Observer = win.MutationObserver;
    if (typeof Observer !== "function") {
      var legacyTimer = win.setInterval(callback, options.legacyIntervalMs);
      return function() {
        win.clearInterval(legacyTimer);
      };
    }
    var entries = /* @__PURE__ */ new Map();
    var state = win.__MBG_PAGE_WATCH_STATE || { running: 0, observers: [] };
    win.__MBG_PAGE_WATCH_STATE = state;
    var fallbacks = state.fallbacks || (state.fallbacks = {});
    var pending = state.pending || (state.pending = /* @__PURE__ */ new Set());
    var disposed = false;
    var running = false;
    function runBatch(runs) {
      var docs;
      runs.forEach(function(registeredRun) {
        if (!docs) docs = collectPageDocuments(win);
        if (registeredRun(docs)) docs = void 0;
      });
    }
    function schedule() {
      if (disposed || running || state.running) return;
      pending.add(run);
      if (state.timer !== void 0) return;
      state.timer = win.setTimeout(function() {
        state.timer = void 0;
        var runs = Array.from(pending);
        pending.clear();
        runBatch(runs);
      }, 100);
    }
    function unschedule() {
      pending.delete(run);
      if (!pending.size && state.timer !== void 0) {
        win.clearTimeout(state.timer);
        state.timer = void 0;
      }
    }
    function sync(docs) {
      const current = new Set(docs);
      entries.forEach(function(entry, doc) {
        if (!current.has(doc) || entry.root !== doc.documentElement) {
          remove(entry);
          entries.delete(doc);
        }
      });
      docs.forEach(function(doc) {
        if (!doc.documentElement || entries.has(doc)) return;
        try {
          var observer = new Observer(function() {
            if (options.onMutation) options.onMutation(doc);
            schedule();
          });
          observer.observe(doc.documentElement, { childList: true, subtree: true, characterData: true, attributes: true });
          doc.addEventListener("load", schedule, true);
          doc.addEventListener("input", schedule, true);
          doc.addEventListener("change", schedule, true);
          entries.set(doc, { doc, root: doc.documentElement, observer });
          state.observers.push(observer);
        } catch (_) {
        }
      });
    }
    function remove(entry) {
      entry.observer.disconnect();
      var index = state.observers.indexOf(entry.observer);
      if (index >= 0) state.observers.splice(index, 1);
      entry.doc.removeEventListener("load", schedule, true);
      entry.doc.removeEventListener("input", schedule, true);
      entry.doc.removeEventListener("change", schedule, true);
    }
    function run(docs) {
      if (disposed) return false;
      unschedule();
      sync(docs || collectPageDocuments(win));
      running = true;
      state.running += 1;
      var changed = false;
      try {
        callback();
      } catch (_) {
      } finally {
        state.observers.forEach(function(observer) {
          if (observer.takeRecords().length) changed = true;
        });
        state.running -= 1;
        running = false;
      }
      return changed;
    }
    sync(collectPageDocuments(win));
    var fallbackKey = String(options.fallbackMs);
    var fallback = fallbacks[fallbackKey];
    if (!fallback) {
      fallback = { timer: win.setInterval(function() {
        runBatch(fallback.runs.slice());
      }, options.fallbackMs), runs: [] };
      fallbacks[fallbackKey] = fallback;
    }
    fallback.runs.push(run);
    return function() {
      if (disposed) return;
      disposed = true;
      unschedule();
      var index = fallback.runs.indexOf(run);
      if (index >= 0) fallback.runs.splice(index, 1);
      if (!fallback.runs.length) {
        win.clearInterval(fallback.timer);
        delete fallbacks[fallbackKey];
      }
      entries.forEach(remove);
      entries.clear();
      if (!state.observers.length && !Object.keys(fallbacks).length) delete win.__MBG_PAGE_WATCH_STATE;
    };
  }

  // web_scripts/src/privacy_mask/main.ts
  var NAME = "mbg-privacy";
  var ATTRIBUTE = "data-mbg-privacy";
  var STYLE_ID = "mbg-privacy-style";
  var OWN_KEY = "__mbgPrivacyOwn";
  var COVER = "#8a9099";
  var LABEL = "(?:(?:学生|本人|保護者|保証人|漢字|カナ|英字|ローマ字)?(?:氏名|姓名|名前)(?:[（(]?(?:漢字|カナ|フリガナ|英字|ローマ字)[）)]?)?|フリガナ|ふりがな|(?:学籍|在籍|学生証?)番号|ログインID|ユーザー?ID|生年月日|(?:現|本人|帰省先|保護者)?住所|郵便番号|(?:携帯|自宅)?電話(?:番号)?|携帯番号|(?:E-?mail|メール)(?:アドレス)?)";
  var labelOnly = new RegExp("^" + LABEL + "[:：]?$", "i");
  var labelled = new RegExp(LABEL + "\\s*[:：]\\s*([^\\s、,，。|｜]+(?:[ \\u3000][^\\s\\d、,，。|｜:：]{1,10}(?![^\\s]*[:：]))?)", "gi");
  var patterns = [
    /[\w.+-]+@[\w-]+(?:\.[\w-]+)+/g,
    /\b[A-Za-z]?\d{2}[A-Za-z]\d{3,4}[A-Za-z]\b/g,
    /\b0\d{1,4}[-(]\d{1,4}[-)]\d{3,4}\b/g
  ];
  var greeting = /^\s*(?!皆|みな|学生の|保護者|各位)[^\s\d、。]{1,12}(?:[ \u3000][^\s\d、。]{1,12})?\s*(?:さん|様)\s*$/;
  function compact(text) {
    return text.replace(/[\s\u3000]+/g, "");
  }
  function wordPattern(words) {
    const parts = words.map(compact).filter((word) => word.length >= 2).sort((a, b) => b.length - a.length).map((word) => Array.from(word).map((ch) => ch.replace(/[\\^$.*+?()[\]{}|/-]/g, "\\$&")).join("[\\s\\u3000]*"));
    return parts.length ? new RegExp(parts.join("|"), "gi") : null;
  }
  function eachMatch(pattern, text, visit) {
    pattern.lastIndex = 0;
    let match;
    while (match = pattern.exec(text)) {
      if (!match[0]) {
        pattern.lastIndex += 1;
        continue;
      }
      const value = match[1] === void 0 ? match[0] : match[1];
      const end = match.index + match[0].length;
      visit(end - value.length, end);
    }
  }
  function labelledCells(doc) {
    const found = [];
    const add = (cell) => {
      if (cell && !labelOnly.test(compact(cell.textContent || ""))) found.push(cell);
    };
    doc.querySelectorAll("th,td,dt,label").forEach((cell) => {
      const text = cell.textContent || "";
      if (text.length > 60 || !labelOnly.test(compact(text))) return;
      if (cell.localName === "label") {
        const control = cell.control;
        if (control) add(control);
        return;
      }
      const next = cell.nextElementSibling;
      if (cell.localName === "dt") return add(next);
      const row = cell.parentElement;
      const heading = !next || next.localName === "th" && Array.from(row.children).every((item) => item.localName === "th") || labelOnly.test(compact(next.textContent || ""));
      if (!heading) return add(next);
      const column = cell.cellIndex;
      const table = row.closest("table");
      if (!table) return;
      Array.from(table.rows).forEach((other) => {
        if (other.rowIndex > row.rowIndex) add(other.cells[column]);
      });
    });
    return found;
  }
  function userArea(doc) {
    const logout = doc.getElementById("logout");
    let area = logout && logout.parentElement;
    while (area && area !== doc.body) {
      const rest = compact(area.textContent || "").replace(compact(logout.textContent || ""), "");
      if (rest.length > 60) return [];
      if (rest) {
        return Array.from(area.children).filter((child) => !child.contains(logout) && !!(child.textContent || "").trim());
      }
      area = area.parentElement;
    }
    return [];
  }
  function ownWords(cells, values) {
    let own = [];
    try {
      own = JSON.parse(sessionStorage.getItem(OWN_KEY) || "[]");
      const personal = cells.some((cell) => {
        const table = cell.closest("table");
        return !!table && /(?:学籍|在籍|学生証?)番号/.test(table.textContent || "") && table.rows.length < 40;
      });
      if (personal) {
        own = Array.from(new Set(own.concat(values))).slice(-20);
        sessionStorage.setItem(OWN_KEY, JSON.stringify(own));
      }
    } catch (_) {
    }
    return own;
  }
  function clearDocument(doc) {
    var _a, _b, _c, _d;
    try {
      (_c = (_b = (_a = doc.defaultView) == null ? void 0 : _a.CSS) == null ? void 0 : _b.highlights) == null ? void 0 : _c.delete(NAME);
      (_d = doc.getElementById(STYLE_ID)) == null ? void 0 : _d.remove();
      doc.querySelectorAll("[" + ATTRIBUTE + "]").forEach((element) => element.removeAttribute(ATTRIBUTE));
    } catch (_) {
    }
  }
  function maskDocument(doc, words, cells) {
    const view = doc.defaultView;
    if (!view || !doc.body) return;
    if (!doc.getElementById(STYLE_ID)) {
      const style = doc.createElement("style");
      style.id = STYLE_ID;
      style.textContent = "[" + ATTRIBUTE + "],[" + ATTRIBUTE + "] *{color:transparent!important;-webkit-text-fill-color:transparent!important;background:" + COVER + "!important;text-shadow:none!important}img[" + ATTRIBUTE + "]{filter:brightness(0) opacity(.5)!important}::highlight(" + NAME + "){color:transparent;-webkit-text-fill-color:transparent;background-color:" + COVER + ";text-shadow:none}";
      (doc.head || doc.documentElement).appendChild(style);
    }
    const covered = /* @__PURE__ */ new Set();
    const ranges = [];
    const registry = view.CSS && view.CSS.highlights;
    const Highlight = view.Highlight;
    const matchers = words ? [words, labelled].concat(patterns) : [labelled].concat(patterns);
    const cover = (node2, start, end) => {
      if (registry && Highlight) {
        const range = doc.createRange();
        range.setStart(node2, start);
        range.setEnd(node2, end);
        ranges.push(range);
      } else if (node2.parentElement) {
        covered.add(node2.parentElement);
      }
    };
    const walker = doc.createTreeWalker(
      doc.body,
      4
      /* text */
    );
    let node;
    while (node = walker.nextNode()) {
      const text = node.data;
      const parent = node.parentElement;
      if (!text.trim() || !parent || /^(?:script|style|noscript|textarea|option)$/.test(parent.localName)) continue;
      if (greeting.test(text) || cells.some((cell) => cell.contains(node))) {
        cover(node, 0, text.length);
        continue;
      }
      matchers.forEach((pattern) => eachMatch(pattern, text, (start, end) => cover(node, start, end)));
    }
    doc.querySelectorAll("input,textarea,select").forEach((control) => {
      var _a;
      if (/^(?:hidden|password|checkbox|radio|file|image)$/.test(control.type)) return;
      const value = control.localName === "select" ? ((_a = control.selectedOptions[0]) == null ? void 0 : _a.text) || "" : control.value;
      let hit = !!value.trim() && cells.some((cell) => cell.contains(control));
      matchers.forEach((pattern) => eachMatch(pattern, value, () => {
        hit = true;
      }));
      if (hit) covered.add(control);
    });
    cells.forEach((cell) => cell.querySelectorAll("img").forEach((image) => covered.add(image)));
    doc.querySelectorAll("[" + ATTRIBUTE + "]").forEach((element) => {
      if (!covered.has(element)) element.removeAttribute(ATTRIBUTE);
    });
    covered.forEach((element) => {
      if (!element.hasAttribute(ATTRIBUTE)) element.setAttribute(ATTRIBUTE, "");
    });
    if (registry && Highlight) {
      const highlight = new Highlight();
      ranges.forEach((range) => highlight.add(range));
      registry.set(NAME, highlight);
    }
  }
  function install() {
    if (window.__MBG_PRIVACY_MASK_DISPOSE) window.__MBG_PRIVACY_MASK_DISPOSE();
    delete window.__MBG_PRIVACY_MASK_DISPOSE;
    if (!__mbgConfig.enabled) return;
    const run = () => {
      const pages = [];
      const words = __mbgConfig.words.slice();
      collectPageDocuments(window).forEach((doc) => {
        try {
          const cells = labelledCells(doc);
          const values = cells.map((cell) => compact(cell.textContent || "")).filter((value) => value.length >= 3 && value.length <= 30 && !/^\d{1,4}$/.test(value));
          words.push(...values, ...ownWords(cells, values));
          pages.push({ doc, cells: cells.concat(userArea(doc)) });
        } catch (_) {
        }
      });
      const pattern = wordPattern(Array.from(new Set(words)));
      pages.forEach((page) => {
        try {
          maskDocument(page.doc, pattern, page.cells);
        } catch (_) {
        }
      });
    };
    run();
    const stop = watchPage(window, run, { fallbackMs: 2e3, legacyIntervalMs: 1e3 });
    window.__MBG_PRIVACY_MASK_DISPOSE = () => {
      stop();
      collectPageDocuments(window).forEach(clearDocument);
    };
  }
  install();
})();
})(''';
const String _gakujoPrivacyMaskJsSuffix = r''');
''';
