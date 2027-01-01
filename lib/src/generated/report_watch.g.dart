// GENERATED FILE - DO NOT EDIT.
// Source: web_scripts/src/report_instructions/watch.ts
// Regenerate with: npm --prefix web_scripts run build

import 'dart:convert';

String gakujoReportWatchJs(Map<String, Object?> config) =>
    _gakujoReportWatchJsPrefix +
    jsonEncode(config) +
    _gakujoReportWatchJsSuffix;

const String _gakujoReportWatchJsPrefix = r'''(function(__mbgConfig) {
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

  // web_scripts/src/shared/direct_frame_documents.ts
  function directFrameDocuments() {
    var docs = [document];
    var frames = document.querySelectorAll("iframe,frame");
    for (var i = 0; i < frames.length; i += 1) {
      try {
        if (frames[i].contentWindow && frames[i].contentWindow.document) {
          docs.push(frames[i].contentWindow.document);
        }
      } catch (e) {
      }
    }
    return docs;
  }

  // web_scripts/src/report_instructions/fields.ts
  var portal = "https://gakujo.iess.niigata-u.ac.jp";
  var excluded = 'input,textarea,select,button,form[hidden],script,style,template,noscript,iframe,object,[hidden],[aria-hidden="true"],[contenteditable],.answer,.response,.comment,.grade,.feedback,#mbg-report-draft-status';
  function hiddenStyle(el) {
    var _a, _b, _c;
    const style = (_c = (_b = (_a = el.ownerDocument.defaultView) == null ? void 0 : _a.getComputedStyle) == null ? void 0 : _b.call(_a, el)) != null ? _c : el.style;
    return style && (style.display === "none" || style.visibility === "hidden" || style.opacity === "0");
  }
  function visible(el) {
    for (let parent = el; parent; parent = parent.parentElement) {
      if (parent.matches(excluded) || hiddenStyle(parent)) return false;
    }
    return true;
  }
  function isReportDocument(doc) {
    var _a, _b, _c;
    if (!((_a = doc.URL) == null ? void 0 : _a.startsWith(portal + "/campusweb/")) || doc.querySelector("#enqListForm")) return false;
    const frame = (_b = doc.defaultView) == null ? void 0 : _b.frameElement;
    return !frame || !frame.matches('[hidden],[aria-hidden="true"]') && ((_c = frame.ownerDocument.defaultView) == null ? void 0 : _c.getComputedStyle(frame).display) !== "none" && (!frame.parentElement || visible(frame.parentElement));
  }
  function fieldText(el) {
    if (!visible(el)) return "";
    let result = "";
    function read(node) {
      if (node.nodeType === 3) result += node.textContent;
      if (node.nodeType !== 1) return;
      const child = node;
      if (child !== el && !visible(child)) return;
      if (/^(BR|P|DIV|LI)$/.test(child.tagName) && result && !result.endsWith("\n")) result += "\n";
      for (const sub of Array.from(child.childNodes)) read(sub);
      if (/^(P|DIV|LI)$/.test(child.tagName)) result += "\n";
    }
    read(el);
    return result.trim();
  }
  var contentLabel = /^(課題内容|課題の内容|課題文|課題の説明|出題内容|レポート課題|問題文|設問文)$/;
  function hasSubmissionForm(doc) {
    return !!doc.querySelector('form#enqueteAnsewerInputForm,#gakuComment,form[name="InputForm"] input[type="hidden"][name="questionSort"]');
  }
  function hasResponseControls(doc) {
    return !!doc.querySelector('#gakuComment,textarea,select,button,[contenteditable],input:not([type="hidden"]):not([type="button"][value="戻る"])');
  }
  var periodLabel = /^(提出期間|実施期間|受付期間)$/;
  function submissionFields(doc, view = "displayed") {
    const heading = doc.getElementById("main-portlet-title");
    if (!heading || heading.closest("form") || !/レポート\s*提出$/.test(fieldText(heading))) return null;
    const submission = doc.querySelector("form#enqueteAnsewerInputForm");
    const reference = view === "reference" || !(submission == null ? void 0 : submission.querySelector("textarea#gakuComment"));
    if (view === "pending" && (reference || doc.querySelectorAll("form#enqueteAnsewerInputForm").length !== 1)) return null;
    if (reference) {
      const inputs = doc.querySelectorAll('form[name="InputForm"]');
      if (inputs.length !== 1 || submission && inputs[0] !== submission || !inputs[0].querySelector('input[type="hidden"][name="questionSort"]') || doc.querySelectorAll('form[name="commandForm"]').length !== 1 || hasResponseControls(doc)) return null;
    }
    const labels = Array.from(doc.querySelectorAll("table tr > th:first-child")).filter((th) => !th.closest("form") && fieldText(th) === "見出し");
    if (labels.length !== 1) return null;
    const table = labels[0].closest("table");
    const fields = /* @__PURE__ */ new Map();
    for (const th of Array.from(table.querySelectorAll("tr > th:first-child"))) {
      if (th.closest("form") || th.closest("table") !== table) continue;
      const name = fieldText(th);
      const label = periodLabel.test(name.replace(/[\s：:]/g, "")) ? "提出期間" : name;
      if (!["科目名", "タイトル", "見出し", "提出期間"].includes(label)) continue;
      const td = th.nextElementSibling;
      if (fields.has(label) || !(td == null ? void 0 : td.matches("td")) || td.nextElementSibling || !visible(td) || td.querySelector("input,textarea,select,form,button,[contenteditable],table,iframe,object")) return null;
      fields.set(label, td);
    }
    if (!fields.has("科目名") || !fields.has("タイトル") || !fields.has("見出し")) return null;
    const value = fields.get("見出し");
    if ((reference || view === "pending") && (value.matches("[class],[style]") || value.querySelector(":not(br)"))) return null;
    return { course: fields.get("科目名"), title: fields.get("タイトル"), heading: value, period: fields.get("提出期間") };
  }

  // web_scripts/src/report_instructions/watch.ts
  function install() {
    var _a;
    if (location.origin !== portal) return;
    (_a = window.__MBG_REPORT_WATCH_DISPOSE) == null ? void 0 : _a.call(window);
    if (__mbgConfig.revision < 0) return;
    const seen = /* @__PURE__ */ new WeakMap();
    function update() {
      var _a2;
      const channel = window.GakujoMessageStars;
      if (!(channel == null ? void 0 : channel.postMessage)) return;
      for (const doc of directFrameDocuments()) {
        if (!isReportDocument(doc)) continue;
        const previous = seen.get(doc);
        if (previous == null ? void 0 : previous.isConnected) continue;
        const label = hasSubmissionForm(doc) ? (_a2 = submissionFields(doc)) == null ? void 0 : _a2.heading : Array.from(doc.querySelectorAll("th:first-child,td:first-child,dt,h3,h4")).find((el) => el.nextElementSibling && !el.querySelector("table,form,input,textarea") && contentLabel.test((el.textContent || "").replace(/[\s：:]/g, "")));
        if (!label) continue;
        seen.set(doc, label);
        channel.postMessage(JSON.stringify({ type: "reportVisible", revision: __mbgConfig.revision }));
      }
    }
    window.__MBG_REPORT_WATCH_DISPOSE = watchPage(window, update, { fallbackMs: 5e3, legacyIntervalMs: 1e3 });
    update();
  }
  install();
})();
})(''';
const String _gakujoReportWatchJsSuffix = r''');
''';
