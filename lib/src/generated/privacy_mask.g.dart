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
  var ON_KEY = "__mbgPrivacyOn";
  var COVER = "#8a9099";
  var WHO = "(?:学生|本人|保護者|保証人|緊急連絡先|帰省先|父|母)?";
  var NAMES = "(?:" + WHO + "(?:漢字|カナ|英字|ローマ字)?(?:氏名|姓名|名前)(?:[(]?(?:漢字|カナ|かな|フリガナ|英字|英語|ローマ字)[)]?)?|フリガナ|ふりがな)";
  var LABEL = "(?:" + NAMES + "|(?:学籍|在籍|学生証?)番号|ログインID|ユーザー?ID|生年月日|" + WHO + "(?:現?住所|郵便番号|(?:携帯|自宅)?電話(?:番号)?|携帯番号|(?:E-?mail|メール)(?:アドレス)?))";
  var DETAIL = "(?:性別|続柄|国籍|都道府県|市区町村|町名(?:・?番地)?(?:など|等)?|番地|(?:アパート|建物|マンション)名?(?:など|等)?|住居区分)";
  var nameLabel = new RegExp("^" + NAMES + ":?$", "i");
  var learnable = new RegExp("^" + LABEL + ":?$", "i");
  var labelOnly = new RegExp("^(?:" + LABEL + "|" + DETAIL + "):?$", "i");
  var PUBLIC = "(?:科目名?|授業科目名?|開講番号|(?:学生)?所属|学年|成績|評価|評点|単位数?|年度|学期|提出期限|日付|GPA)";
  var publicLabel = new RegExp("^" + PUBLIC + ":?$", "i");
  var publicField = new RegExp("^" + PUBLIC, "i");
  var studentId = "[A-Za-z]?\\d{2}[A-Za-z]\\d{3,4}[A-Za-z]";
  var leadingId = new RegExp("^(?:" + studentId + "|\\d{6,12})\\s+");
  var PHOTO = 'img[src*="campussquare.do"],img[alt*="写真"],img[title*="写真"]';
  var FIELDS = "input:not([type=hidden]):not([type=button]):not([type=submit]):not([type=reset]),select,textarea";
  var titles = /* @__PURE__ */ new WeakMap();
  var patterns = [
    // Keep the next field visible even when several fields share a line.
    new RegExp(LABEL + "(?:\\s*:\\s*|\\s+)([^\\s、,。|:]+(?:[ \\t]+(?!" + LABEL + "|" + PUBLIC + "|\\d{4}[年/-])[^\\s、,。|:]+){0,5})", "gi"),
    // A bare 様 also ends 仕様, 同様 or 学生様, so only take what looks like a name.
    /(?:^|[\s、,。!:]|ようこそ)((?![一-龠々\s]*(?:[仕同模多一異有各]様|(?:[皆客者員方社]|学生|入生|生徒)\s*(?:さん|様)))(?:[一-龠々]{1,6}(?:\s+[一-龠々ぁ-んァ-ヶー]{1,8})?|[ァ-ヶー・]{2,16}(?:\s+[ァ-ヶー・]{1,16})?|[A-Za-z]{2,16}(?:\s+[A-Za-z]{1,16})?))(?=\s*(?:さん|様))/g,
    /[\w.+-]+@[\w-]+(?:\.[\w-]+)+/g,
    new RegExp("(?:^|[^A-Za-z0-9])(" + studentId + ")(?=$|[^A-Za-z0-9])", "g"),
    /\b0(?:\d{1,4}[-(]\d{1,4}[-)]\d{3,4}|\d{9,10})\b/g
  ];
  function compact(text) {
    return text.normalize("NFKC").replace(/\s+/g, "");
  }
  function wordPattern(words) {
    const parts = words.map(compact).filter((word) => word.length >= 2).sort((a, b) => b.length - a.length).map((word) => Array.from(word).map((ch) => ch.replace(/[\\^$.*+?()[\]{}|/-]/g, "\\$&")).join("[\\s\\u3000]*") + // A two-character name is easily the start of an ordinary word.
    (/^[一-龠々]{2}$/.test(word) ? "(?![一-龠々])" : ""));
    return parts.length ? new RegExp(parts.join("|"), "gi") : null;
  }
  function matches(raw, matchers, visit) {
    const contractions = [];
    const text = raw.replace(/[ｦ-ﾝ][ﾞﾟ]|[！-～｡-ﾟ　]/g, (part, index) => {
      const folded = part.normalize("NFKC");
      if (folded.length < part.length) contractions.push(index);
      return folded;
    });
    const original = (offset) => {
      for (const index of contractions) if (offset > index) offset++;
      return offset;
    };
    for (const pattern of matchers) {
      pattern.lastIndex = 0;
      if (!visit) {
        if (pattern.test(text)) return true;
        continue;
      }
      let match;
      while (match = pattern.exec(text)) {
        const value = match[1] || match[0];
        const end = match.index + match[0].length;
        visit(original(end - value.length), original(end));
      }
    }
    return false;
  }
  function columnValues(heading, add) {
    const table = heading.closest("table");
    if (!table) return;
    if (nameLabel.test(compact(heading.textContent || "")) && !Array.from(table.querySelectorAll("th,td")).some((cell) => cell !== heading && cell.closest("table") === table && labelOnly.test(compact(cell.textContent || "")))) return;
    const occupied = [];
    let start2 = -1;
    Array.from(table.rows).forEach((row, index) => {
      var _a;
      if (!row.sectionRowIndex) occupied.length = 0;
      let column = 0;
      for (const cell of Array.from(row.cells)) {
        while (occupied[column] > index) column++;
        const end = column + cell.colSpan;
        if (cell === heading) start2 = column;
        else if (start2 >= 0 && column >= start2 && end <= start2 + heading.colSpan && cell.localName === "td" && ((_a = row.parentElement) == null ? void 0 : _a.localName) === "tbody") add(cell);
        if (cell.rowSpan !== 1) {
          for (let i = column; i < end; i++) occupied[i] = cell.rowSpan ? index + cell.rowSpan : Infinity;
        }
        column = end;
      }
    });
  }
  function labelledCells(doc, words, own) {
    const found = /* @__PURE__ */ new Set();
    const add = (cell, label) => {
      if (!cell || cell.querySelector("table")) return;
      const value = compact(cell.textContent || "");
      if (labelOnly.test(value) || publicLabel.test(value)) return;
      const fields = cell.querySelectorAll(FIELDS);
      if (fields.length) {
        fields.forEach((field) => found.add(field));
        return;
      }
      found.add(cell);
      const name = compact((label == null ? void 0 : label.textContent) || "");
      if (!label || !learnable.test(name) || name.startsWith("生年月日") || cell.matches("input,select,textarea") || value.length < 2 || value.length > 30 || /^\d{1,4}$/.test(value)) return;
      words.push(value);
      const table = label.closest("table");
      if (table && table.rows.length < 40 && /(?:学籍|在籍|学生証?)番号/.test(compact(table.textContent || ""))) own.push(value);
    };
    doc.querySelectorAll("th,td,dt,label,div,span").forEach((cell) => {
      var _a;
      let text = cell.textContent || "";
      if (text.length > 2e3) return;
      const control = cell.localName === "label" ? cell.control : null;
      if (control && cell.contains(control)) text = text.replace(control.textContent || "", "");
      if (!labelOnly.test(compact(text))) return;
      const next = cell.nextElementSibling;
      if (cell.localName === "label") return add(control || next, cell);
      const field = cell.querySelector(FIELDS);
      if (field) return add(field);
      if (cell.querySelector("table")) return;
      if (!cell.matches("th,td")) {
        const second = next == null ? void 0 : next.nextElementSibling;
        const given = compact((second == null ? void 0 : second.textContent) || "");
        if ((next == null ? void 0 : next.localName) === "span" && (second == null ? void 0 : second.localName) === "span" && /氏名|名前|姓名/.test(text) && /^[一-龠々ぁ-んァ-ヶーA-Za-z]{1,12}$/.test(given) && !publicField.test(given) && !labelOnly.test(given)) {
          add(next);
          add(second);
          const name = compact(next.textContent || "") + given;
          if (name.length <= 30) words.push(name);
        } else add(next, cell);
        return;
      }
      const neighbour = next && compact(next.textContent || "");
      const row = cell.parentElement;
      if (!next || ((_a = row == null ? void 0 : row.parentElement) == null ? void 0 : _a.localName) === "thead" || next.localName === "th" && !(row == null ? void 0 : row.querySelector(":scope > td")) || neighbour && (labelOnly.test(neighbour) || publicLabel.test(neighbour))) {
        columnValues(cell, add);
      } else {
        add(next, cell);
      }
    });
    doc.querySelectorAll("th,td,dt,label").forEach((cell) => {
      var _a;
      if (/^(?:顔?写真|画像|プロフィール画像):?$/.test(compact(cell.textContent || ""))) {
        (_a = cell.nextElementSibling) == null ? void 0 : _a.querySelectorAll("img").forEach((image) => found.add(image));
      }
    });
    doc.querySelectorAll("td.gakuseki").forEach((cell) => {
      var _a;
      if (!cell.querySelector(".gakuseki-head") && ((_a = cell.closest("table")) == null ? void 0 : _a.querySelector(".gakuseki-head"))) add(cell);
    });
    return found;
  }
  function userArea(doc, cells, words, own) {
    var _a;
    const portal = compact(((_a = doc.querySelector("#portaluser span")) == null ? void 0 : _a.textContent) || "").replace(/(?:さん|様)$/, "");
    if (portal.length >= 2 && portal.length <= 30 && !/\d/.test(portal)) {
      words.push(portal);
      own.push(portal);
    }
    const nameText = (el) => (el.textContent || "").trim().normalize("NFKC").replace(leadingId, "");
    const addName = (el) => {
      const value = compact(nameText(el)).replace(/(?:さん|様)$/, "");
      if (value.length < 2 || value.length > 30 || publicField.test(value) || labelOnly.test(value)) return;
      cells.add(el);
      words.push(value);
    };
    doc.querySelectorAll("#userName,.userName,#user-name,.user-name,.username,.login-user,.student-name").forEach(addName);
    doc.querySelectorAll("header,#header,[role=banner]").forEach((header) => {
      header.querySelectorAll("a,span,p,div").forEach((el) => {
        if (/^[一-龠々ァ-ヶー]{1,8}\s+[一-龠々ぁ-んァ-ヶー]{1,8}$/.test(nameText(el))) addName(el);
      });
    });
    const logout = doc.getElementById("logout");
    let area = logout && logout.parentElement;
    while (area && area !== doc.body) {
      const rest = compact(area.textContent || "").replace(compact(logout.textContent || ""), "");
      if (rest.length > 60) return;
      if (rest) {
        for (const child of Array.from(area.children)) {
          const value = compact(nameText(child));
          if (!child.contains(logout) && !child.matches("nav,ul,table,button") && /^(?:[一-龠々ぁ-んァ-ヶーA-Za-z・]{2,24}|\d{6,12})$/.test(value)) addName(child);
        }
        return;
      }
      area = area.parentElement;
    }
  }
  function ownWords(values) {
    let own = [];
    try {
      own = JSON.parse(sessionStorage.getItem(OWN_KEY) || "[]");
      if (values.length) {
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
      doc.querySelectorAll('[title=""]').forEach((element) => {
        const title = titles.get(element);
        if (title) element.setAttribute("title", title);
      });
    } catch (_) {
    }
  }
  function maskDocument(doc, words, cells) {
    const view = doc.defaultView;
    if (!view || !doc.body) return;
    if (!doc.getElementById(STYLE_ID)) {
      const style = doc.createElement("style");
      style.id = STYLE_ID;
      style.textContent = "[" + ATTRIBUTE + "],[" + ATTRIBUTE + "] *{color:transparent!important;-webkit-text-fill-color:transparent!important;background:" + COVER + "!important;text-shadow:none!important}[" + ATTRIBUTE + "]::placeholder{color:transparent!important;-webkit-text-fill-color:transparent!important;text-shadow:none!important}img[" + ATTRIBUTE + "]," + PHOTO + "{filter:brightness(0) opacity(.5)!important}::highlight(" + NAME + "){color:transparent;-webkit-text-fill-color:transparent;background-color:" + COVER + ";text-shadow:none}";
      (doc.head || doc.documentElement).appendChild(style);
    }
    const covered = /* @__PURE__ */ new Set();
    const ranges = [];
    const registry = view.CSS && view.CSS.highlights;
    const Highlight = view.Highlight;
    const matchers = words ? [words, ...patterns] : patterns;
    const inCell = (element) => {
      for (let el = element; el; el = el.parentElement) if (cells.has(el)) return true;
      return false;
    };
    const cover = (node2, start2, end) => {
      if (registry && Highlight) {
        const range = doc.createRange();
        range.setStart(node2, start2);
        range.setEnd(node2, end);
        ranges.push(range);
      } else if (node2.parentElement) {
        covered.add(node2.parentElement);
      }
    };
    const line = [];
    const flush = () => {
      if (!line.length) return;
      const raw = line.map((node2) => node2.data).join("");
      const hidden = new Uint8Array(raw.length);
      matches(raw, matchers, (start2, end) => hidden.fill(1, start2, end));
      let offset = 0;
      for (const node2 of line) {
        for (let i = 0; i < node2.length; ) {
          if (!hidden[offset + i]) {
            i++;
            continue;
          }
          const start2 = i++;
          while (i < node2.length && hidden[offset + i]) i++;
          if (node2.data.slice(start2, i).trim()) cover(node2, start2, i);
        }
        offset += node2.length;
      }
      line.length = 0;
    };
    let block = null;
    const walker = doc.createTreeWalker(
      doc.body,
      4
      /* text */
    );
    let node;
    while (node = walker.nextNode()) {
      const text = node.data;
      const parent = node.parentElement;
      if (!parent || /^(?:script|style|noscript|textarea|option)$/.test(parent.localName)) continue;
      const container = parent.closest("td,th,div,p,li,dt,dd,header,section,button,label,body");
      if (container !== block) flush();
      block = container;
      if (inCell(parent)) {
        flush();
        if (text.trim()) cover(node, 0, text.length);
        continue;
      }
      line.push(node);
    }
    flush();
    doc.querySelectorAll("input,textarea,select").forEach((control) => {
      if (/^(?:hidden|password|checkbox|radio|file|image)$/.test(control.type)) return;
      const select = control;
      const values = control.localName === "select" ? Array.from(select.multiple || select.size > 1 ? select.options : select.selectedOptions, (option) => option.label) : [control.value || control.getAttribute("placeholder") || ""];
      if (inCell(control) || labelOnly.test(compact(control.getAttribute("aria-label") || "")) || labelOnly.test(compact(control.getAttribute("placeholder") || "")) || values.some((value) => matches(value, matchers))) covered.add(control);
    });
    doc.querySelectorAll("[title]").forEach((element) => {
      const title = element.getAttribute("title");
      if (title && (inCell(element) || matches(title, matchers))) {
        titles.set(element, title);
        element.setAttribute("title", "");
      }
    });
    cells.forEach((cell) => {
      if (!(registry && Highlight) && cell.localName === "a") covered.add(cell);
      if (cell.localName === "img") covered.add(cell);
      cell.querySelectorAll("img").forEach((image) => covered.add(image));
    });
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
    delete window.__MBG_PRIVACY_MASK_RUN;
    if (!__mbgConfig.enabled) return;
    const followed = /* @__PURE__ */ new Map();
    const follow = (doc) => {
      if (followed.has(doc) || typeof MutationObserver !== "function") return;
      const observer = new MutationObserver(run);
      observer.observe(doc, { childList: true, characterData: true, subtree: true });
      followed.set(doc, observer);
    };
    const run = () => {
      const pages = [];
      const words = __mbgConfig.words.slice();
      const own = [];
      const docs = collectPageDocuments(window);
      followed.forEach((observer, doc) => {
        if (docs.indexOf(doc) >= 0) return;
        observer.disconnect();
        followed.delete(doc);
      });
      docs.forEach((doc) => {
        try {
          follow(doc);
          const learned = doc.readyState === "loading" ? [] : own;
          const cells = labelledCells(doc, words, learned);
          userArea(doc, cells, words, learned);
          pages.push({ doc, cells });
        } catch (_) {
        }
      });
      const pattern = wordPattern(Array.from(new Set(words.concat(ownWords(own)))));
      pages.forEach((page) => {
        try {
          maskDocument(page.doc, pattern, page.cells);
        } catch (_) {
        }
      });
      followed.forEach((observer) => observer.takeRecords());
    };
    window.__MBG_PRIVACY_MASK_RUN = run;
    run();
    const stop = watchPage(window, run, { fallbackMs: 2e3, legacyIntervalMs: 1e3 });
    window.__MBG_PRIVACY_MASK_DISPOSE = () => {
      stop();
      followed.forEach((observer) => observer.disconnect());
      followed.clear();
      collectPageDocuments(window).forEach(clearDocument);
    };
  }
  function start() {
    var _a, _b;
    if (!__mbgConfig.early) {
      try {
        if (__mbgConfig.enabled) sessionStorage.setItem(ON_KEY, "1");
        else sessionStorage.removeItem(ON_KEY);
      } catch (_) {
      }
      install();
      return;
    }
    try {
      if (sessionStorage.getItem(ON_KEY) !== "1") return;
      if (window === window.top) install();
      else (_b = (_a = window.top).__MBG_PRIVACY_MASK_RUN) == null ? void 0 : _b.call(_a);
    } catch (_) {
    }
  }
  start();
})();
})(''';
const String _gakujoPrivacyMaskJsSuffix = r''');
''';
