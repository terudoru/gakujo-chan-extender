// GENERATED FILE - DO NOT EDIT.
// Source: web_scripts/src/calendar_settings_entry/main.ts
// Regenerate with: npm --prefix web_scripts run build

const String gakujoCalendarSettingsEntryJs = r'''
"use strict";
(() => {
  // web_scripts/src/shared/calendar_export_form.ts
  function textOf(node) {
    if (!node) return "";
    return [
      node.innerText || node.textContent || "",
      node.value || "",
      node.name || "",
      node.id || "",
      node.className || "",
      node.getAttribute && node.getAttribute("onclick") || "",
      node.getAttribute && node.getAttribute("href") || "",
      node.getAttribute && node.getAttribute("title") || ""
    ].join(" ").replace(/\s+/g, " ").trim();
  }
  function normalize(text) {
    return String(text || "").replace(/\s+/g, "").toLowerCase();
  }
  function isScheduleExportAction(control) {
    var label = normalize(textOf(control));
    var type = String(control.getAttribute && control.getAttribute("type") || "").toLowerCase();
    return type !== "hidden" && !/クリア|戻る|back|clear/.test(label) && (label.indexOf("エクスポート実行") >= 0 || label.indexOf("executeexport") >= 0 || label.indexOf("エクスポート") >= 0);
  }
  function isExportForm(form) {
    var value = normalize(textOf(form));
    return value.indexOf("scheduleexportform") >= 0 || value.indexOf("カテゴリ") >= 0 && value.indexOf("対象期間") >= 0 && value.indexOf("時間割コマ情報") >= 0;
  }

  // web_scripts/src/shared/calendar_google_controls.ts
  function textOf2(node) {
    if (!node) {
      return "";
    }
    return [
      node.innerText || node.textContent || "",
      node.value || "",
      node.name || "",
      node.id || "",
      node.className || "",
      node.title || "",
      node.alt || "",
      node.getAttribute && node.getAttribute("aria-label") || "",
      node.getAttribute && node.getAttribute("href") || "",
      node.getAttribute && node.getAttribute("onclick") || "",
      node.getAttribute && node.getAttribute("src") || "",
      node.getAttribute && node.getAttribute("data-url") || "",
      node.getAttribute && node.getAttribute("data-href") || "",
      node.getAttribute && node.getAttribute("formaction") || "",
      node.getAttribute && node.getAttribute("action") || ""
    ].join(" ").replace(/\s+/g, " ").trim();
  }
  function normalize2(text) {
    return String(text || "").replace(/\s+/g, "").toLowerCase();
  }
  function isGoogleScheduleExportControl(node) {
    var value = normalize2([
      node && node.value || "",
      node && node.name || "",
      node && node.id || "",
      node && node.className || "",
      node && node.getAttribute && node.getAttribute("onclick") || "",
      node && node.getAttribute && node.getAttribute("aria-label") || "",
      node && node.getAttribute && node.getAttribute("title") || ""
    ].join(" "));
    if (value.indexOf("インポート") >= 0 || value.indexOf("import") >= 0 || value.indexOf("自分のスケジュール") >= 0 || value.indexOf("教職員") >= 0) {
      return false;
    }
    return value.indexOf("エクスポート") >= 0 || value.indexOf("export") >= 0 || value.indexOf("doexport") >= 0;
  }
  function actionableFor(node) {
    if (!node) {
      return null;
    }
    function isActionable(candidate2) {
      if (!candidate2 || !candidate2.tagName) {
        return false;
      }
      var tag = String(candidate2.tagName || "").toLowerCase();
      if (tag === "a" || tag === "button") {
        return true;
      }
      if (tag === "input") {
        var type = String(candidate2.getAttribute("type") || "").toLowerCase();
        return !type || type === "button" || type === "submit" || type === "image";
      }
      return !!(candidate2.getAttribute && (candidate2.getAttribute("onclick") || candidate2.getAttribute("data-url") || candidate2.getAttribute("data-href") || candidate2.getAttribute("formaction")));
    }
    if (node.closest) {
      var candidate = node.closest(
        "a,button,input,[onclick],[data-url],[data-href],[formaction]"
      );
      return isActionable(candidate) ? candidate : null;
    }
    return isActionable(node) ? node : null;
  }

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

  // web_scripts/src/calendar_settings_entry/main.ts
  var gakujoOrigin = "https://gakujo.iess.niigata-u.ac.jp";
  var installed = /* @__PURE__ */ Symbol.for("mbg.calendar-settings-entry");
  function isScheduleTab(location) {
    return new URL(location.href).searchParams.get("tabId") === "sch";
  }
  function isOfficialClick(target, doc, win) {
    var _a, _b;
    const control = actionableFor(target);
    if (!control) return false;
    const form = control.closest("form");
    if (form !== null && isExportForm(form)) return isScheduleExportAction(control);
    const label = ((_a = control.innerText) == null ? void 0 : _a.trim()) || ((_b = control.textContent) == null ? void 0 : _b.trim()) || control.value || control.getAttribute("aria-label") || control.alt || control.title || "";
    const exportControl = isGoogleScheduleExportControl(control) || /^(エクスポート(?:実行)?|executeexport)$/i.test(
      (control.value || control.textContent || "").replace(/\s+/g, "")
    );
    const schedule = isScheduleTab(doc.location) || isScheduleTab(win.location) || doc.querySelector('[onclick*="changeCalUnit" i], [onclick*="loadNextMonth" i], [onclick*="loadBeforeMonth" i]') !== null;
    if (!schedule) return false;
    if (/^google(?:スケジュール|カレンダー)連携$/i.test(label.replace(/\s+/g, ""))) return true;
    const group = control.closest("form,table,div");
    return exportControl && group !== null && /google(?:スケジュール|カレンダー)連携/i.test(textOf2(group).replace(/\s+/g, ""));
  }
  function installCalendarSettingsEntry(win) {
    const channel = win.MbgCalendarSettings;
    if (win[installed] || win !== win.top || win.location.origin !== gakujoOrigin || !channel) return;
    const documents = /* @__PURE__ */ new Map();
    function update() {
      const current = collectPageDocuments(win).filter((doc) => {
        var _a;
        return ((_a = doc.location) == null ? void 0 : _a.origin) === gakujoOrigin;
      });
      for (const [doc, click] of documents) {
        if (current.includes(doc)) continue;
        doc.removeEventListener("click", click, true);
        documents.delete(doc);
      }
      for (const doc of current) {
        if (documents.has(doc)) continue;
        const click = (event) => {
          if (!event.isTrusted || !event.cancelable) return;
          const target = event.target;
          if (!(target == null ? void 0 : target.closest) || !isOfficialClick(target, doc, win)) return;
          event.preventDefault();
          event.stopImmediatePropagation();
          channel.postMessage("open");
        };
        documents.set(doc, click);
        doc.addEventListener("click", click, true);
      }
    }
    const disposeWatch = watchPage(win, update, { fallbackMs: 3e3, legacyIntervalMs: 3e3 });
    const dispose = () => {
      disposeWatch();
      for (const [doc, click] of documents) doc.removeEventListener("click", click, true);
      documents.clear();
      delete win[installed];
    };
    win[installed] = dispose;
    win.addEventListener("pagehide", (event) => {
      if (!event.persisted) dispose();
    });
    update();
  }
  if (typeof window !== "undefined") installCalendarSettingsEntry(window);
})();
''';
