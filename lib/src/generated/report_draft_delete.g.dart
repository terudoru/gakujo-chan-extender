// GENERATED FILE - DO NOT EDIT.
// Source: web_scripts/src/report_draft/delete.ts
// Regenerate with: npm --prefix web_scripts run build

import 'dart:convert';

String gakujoReportDraftDeleteJs(Map<String, Object?> config) =>
    _gakujoReportDraftDeleteJsPrefix +
    jsonEncode(config) +
    _gakujoReportDraftDeleteJsSuffix;

const String _gakujoReportDraftDeleteJsPrefix = r'''(function(__mbgConfig) {
"use strict";
(() => {
  // web_scripts/src/report_draft/storage_helpers.ts
  var retentionMs = 14 * 24 * 60 * 60 * 1e3;
  function isDraftKey(key) {
    return typeof key === "string" && /^mbg-report-draft:v[12]:/.test(key);
  }
  var migrationPrefix = "mbg-report-draft:migration:";
  function migrationSources(store, key) {
    var raw = store.getItem(migrationPrefix + key);
    if (!raw) return [];
    var sources = JSON.parse(raw);
    return Array.isArray(sources) ? sources.filter(function(source) {
      return isDraftKey(source) && source !== key;
    }) : [];
  }
  function cleanupMigrationSources(store, key) {
    migrationSources(store, key).forEach(function(source) {
      store.removeItem(source);
    });
    store.removeItem(migrationPrefix + key);
  }
  function draftDocuments() {
    var docs = [document];
    var frames = [];
    if (typeof document.querySelectorAll === "function") {
      frames = document.querySelectorAll("iframe,frame");
    } else if (typeof document.querySelector === "function") {
      var main = document.querySelector("iframe#main-frame-if");
      if (main) frames = [main];
    }
    for (var i = 0; i < frames.length; i += 1) {
      try {
        if (frames[i].contentWindow && frames[i].contentWindow.document && docs.indexOf(frames[i].contentWindow.document) < 0) {
          docs.push(frames[i].contentWindow.document);
        }
      } catch (e) {
      }
    }
    return docs;
  }

  // web_scripts/src/report_draft/delete.ts
  function reportDraftDelete() {
    var _a;
    var key = __mbgConfig.key;
    if (!isDraftKey(key)) return false;
    var docs = draftDocuments();
    if (__mbgConfig.expectedSavedAt !== void 0) {
      var found = false;
      for (var doc of docs) {
        try {
          var win = doc.defaultView;
          if ((_a = win.__MBG_REPORT_DRAFT_PENDING_CONTEXTS) == null ? void 0 : _a[key]) return false;
          var raw = win.localStorage.getItem(key);
          if (raw === null) continue;
          if (JSON.parse(raw).savedAt !== __mbgConfig.expectedSavedAt) return false;
          found = true;
        } catch (_) {
          return false;
        }
      }
      if (!found) return false;
    }
    var removed = false;
    var failed = false;
    docs.forEach(function(doc2) {
      try {
        cleanupMigrationSources(doc2.defaultView.localStorage, key);
        doc2.defaultView.localStorage.removeItem(key);
        var win2 = doc2.defaultView;
        var suppressed = win2.__MBG_REPORT_DRAFT_DELETED_KEYS || (win2.__MBG_REPORT_DRAFT_DELETED_KEYS = /* @__PURE__ */ Object.create(null));
        suppressed[key] = true;
        var pending = win2.__MBG_REPORT_DRAFT_PENDING_CONTEXTS;
        if (pending) {
          delete pending[key];
          if (!Object.keys(pending).length) {
            win2.clearTimeout(win2.__MBG_REPORT_DRAFT_SAVE_TIMER);
            delete win2.__MBG_REPORT_DRAFT_PENDING_CONTEXTS;
          }
        }
        var status = doc2.getElementById("mbg-report-draft-status");
        if (status && status.__MBG_REPORT_DRAFT_KEY === key) {
          Array.prototype.forEach.call(
            doc2.querySelectorAll("textarea,input,select,[contenteditable]"),
            function(field) {
              delete field.__MBG_REPORT_DRAFT_CONFLICT;
            }
          );
          var label = doc2.getElementById("mbg-report-draft-status-label");
          if (label) label.textContent = "下書きを削除しました";
          ["mbg-report-draft-retry", "mbg-report-draft-replace"].forEach(function(id) {
            var button = doc2.getElementById(id);
            if (button) button.style.display = "none";
          });
          status.__MBG_REPORT_DRAFT_RETRY = null;
          status.__MBG_REPORT_DRAFT_REPLACE = null;
        }
        removed = true;
      } catch (e) {
        failed = true;
      }
    });
    return removed && !failed;
  }
  __mbgEntryResult = reportDraftDelete();
})();
var __mbgEntryResult;
return __mbgEntryResult;
})(''';
const String _gakujoReportDraftDeleteJsSuffix = r''')
''';
