// GENERATED FILE - DO NOT EDIT.
// Source: web_scripts/src/calendar_schedule_day_selection/main.ts
// Regenerate with: npm --prefix web_scripts run build

import 'dart:convert';

String gakujoCalendarScheduleDaySelectionJs(Map<String, Object?> config) =>
    _gakujoCalendarScheduleDaySelectionJsPrefix +
    jsonEncode(config) +
    _gakujoCalendarScheduleDaySelectionJsSuffix;

const String _gakujoCalendarScheduleDaySelectionJsPrefix =
    r'''(function(__mbgConfig) {
"use strict";
(() => {
  // web_scripts/src/shared/calendar_schedule_dom.ts
  function textOf(node) {
    if (!node) {
      return "";
    }
    return [
      node.innerText || node.textContent || "",
      node.value || "",
      node.getAttribute && node.getAttribute("title") || "",
      node.getAttribute && node.getAttribute("onclick") || "",
      node.getAttribute && node.getAttribute("href") || ""
    ].join(" ").replace(/\s+/g, " ").trim();
  }
  function monthInDocument(doc) {
    const text = textOf(doc.body || doc);
    const match = text.match(/(20[0-9]{2})\s*年\s*([0-9]{1,2})\s*月/);
    return match ? { year: Number(match[1]), month: Number(match[2]) } : null;
  }
  function calendarControls(doc) {
    return Array.prototype.slice.call(doc.querySelectorAll("a,button,input,[onclick]"));
  }
  function findInCalendarFrames(win, inspect) {
    try {
      if (!win || !win.document) {
        return null;
      }
      const result = inspect(win.document);
      if (result) {
        return result;
      }
      for (let i = 0; i < win.frames.length; i += 1) {
        const found = findInCalendarFrames(win.frames[i], inspect);
        if (found) {
          return found;
        }
      }
    } catch (e) {
    }
    return null;
  }

  // web_scripts/src/calendar_schedule_day_selection/main.ts
  function calendarScheduleDaySelection() {
    var targetDate = __mbgConfig.targetDate;
    var parts = targetDate.split("/");
    var targetYear = Number(parts[0]);
    var targetMonth = Number(parts[1]);
    var targetDay = Number(parts[2]);
    function clickDay(doc) {
      var month = monthInDocument(doc);
      if (!month || month.year !== targetYear || month.month !== targetMonth) {
        return null;
      }
      var controls = calendarControls(doc);
      for (var i = 0; i < controls.length; i += 1) {
        var control = controls[i];
        var label = (control.innerText || control.textContent || control.value || "").trim();
        var onclick = String(
          control.getAttribute && control.getAttribute("onclick") || ""
        );
        var href = String(
          control.getAttribute && control.getAttribute("href") || ""
        );
        var datePattern = /(?:^|[^0-9])([0-9]{4})[^0-9]+([0-9]{1,2})[^0-9]+([0-9]{1,2})(?![0-9])/;
        var date = onclick.match(datePattern) || href.match(datePattern);
        var reloadDay = onclick.match(/\bMySchListReload\(\s*(['"]?)([0-9]{1,2})\1\s*\)/i);
        var dayLabel = label.replace(/\s+/g, "").replace(/\([0-9]+件\)$/, "");
        var dayToken = new RegExp("(?:^|[^0-9])0?" + targetDay + "(?![0-9])");
        var matchesDay = date ? Number(date[1]) === targetYear && Number(date[2]) === targetMonth && Number(date[3]) === targetDay : /^[0-9]{1,2}$/.test(label) && Number(label) === targetDay || Number(reloadDay == null ? void 0 : reloadDay[2]) === targetDay && dayToken.test(dayLabel);
        if (matchesDay) {
          control.click();
          return {
            status: "clicked",
            label,
            date: targetDate
          };
        }
      }
      return null;
    }
    return JSON.stringify(findInCalendarFrames(window, clickDay) || {
      status: "not_found",
      date: targetDate,
      label: ""
    });
  }
  __mbgEntryResult = calendarScheduleDaySelection();
})();
var __mbgEntryResult;
return __mbgEntryResult;
})(''';
const String _gakujoCalendarScheduleDaySelectionJsSuffix = r''')
''';
