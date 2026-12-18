// GENERATED FILE - DO NOT EDIT.
// Source: web_scripts/src/report_draft/list.ts
// Regenerate with: npm --prefix web_scripts run build

const String gakujoReportDraftListJs = r'''
(function() {
"use strict";
(() => {
  // web_scripts/src/report_draft/storage_helpers.ts
  var retentionMs = 14 * 24 * 60 * 60 * 1e3;
  function readStoredDraft(store, key) {
    var raw = store.getItem(key);
    if (raw === null) return void 0;
    try {
      return JSON.parse(raw);
    } catch (_) {
      return null;
    }
  }
  function isRetainedDraft(draft, now) {
    return !!draft && typeof draft === "object" && !Array.isArray(draft) && typeof draft.savedAt === "number" && isFinite(draft.savedAt) && !!draft.savedAt && Array.isArray(draft.fields) && now - draft.savedAt <= retentionMs;
  }
  function isDraftKey(key) {
    return typeof key === "string" && /^mbg-report-draft:v[12]:/.test(key);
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

  // web_scripts/src/report_draft/list.ts
  function reportDraftList() {
    var entries = /* @__PURE__ */ Object.create(null);
    var now = Date.now();
    var failed = false;
    draftDocuments().forEach(function(doc) {
      try {
        var store = doc.defaultView.localStorage;
        for (var i = store.length - 1; i >= 0; i -= 1) {
          var key = store.key(i);
          if (!isDraftKey(key)) continue;
          var draft;
          try {
            draft = readStoredDraft(store, key);
          } catch (_) {
            failed = true;
            continue;
          }
          if (draft === void 0) continue;
          if (!isRetainedDraft(draft, now)) {
            store.removeItem(key);
            continue;
          }
          if (!Number.isFinite(new Date(draft.savedAt).getTime())) {
            failed = true;
            continue;
          }
          var version = key.indexOf("mbg-report-draft:v2:") === 0 ? 2 : 1;
          var text = draft.fields.filter(function(item) {
            return item && (version === 1 || item.kind === "text") && typeof item.value === "string";
          }).map(function(item) {
            return item.value;
          }).join("\n\n");
          var entry = {
            key,
            version,
            savedAt: draft.savedAt,
            heading: String((version === 1 ? draft.title : draft.heading) || draft.title || ""),
            preview: text.substring(0, 120),
            text
          };
          if (!entries[key] || entries[key].savedAt < entry.savedAt) entries[key] = entry;
        }
      } catch (e) {
        failed = true;
      }
    });
    var keys = Object.keys(entries);
    if (failed && !keys.length) return "null";
    var sorted = keys.map(function(key) {
      return entries[key];
    }).sort(function(a, b) {
      return b.savedAt - a.savedAt;
    });
    return JSON.stringify(failed ? { partial: true, entries: sorted } : sorted);
  }
  __mbgEntryResult = reportDraftList();
})();
var __mbgEntryResult;
return __mbgEntryResult;
})()
''';
