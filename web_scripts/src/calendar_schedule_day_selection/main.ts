import { calendarControls, findInCalendarFrames, monthInDocument } from '../shared/calendar_schedule_dom.js';

declare const __mbgConfig: { targetDate: string };

function calendarScheduleDaySelection() {
  var targetDate = __mbgConfig.targetDate;
  var parts = targetDate.split('/');
  var targetYear = Number(parts[0]);
  var targetMonth = Number(parts[1]);
  var targetDay = Number(parts[2]);
  function clickDay(doc: Document) {
    var month = monthInDocument(doc);
    if (!month || month.year !== targetYear || month.month !== targetMonth) {
      return null;
    }
    var controls = calendarControls(doc);
    for (var i = 0; i < controls.length; i += 1) {
      var control = controls[i];
      var label = (control.innerText || control.textContent ||
        (control as HTMLInputElement).value || '').trim();
      var onclick = String(
        control.getAttribute && control.getAttribute('onclick') || ''
      );
      var href = String(
        control.getAttribute && control.getAttribute('href') || ''
      );
      var datePattern = /(?:^|[^0-9])([0-9]{4})[^0-9]+([0-9]{1,2})[^0-9]+([0-9]{1,2})(?![0-9])/;
      var date = onclick.match(datePattern) || href.match(datePattern);
      var reloadDay = onclick.match(/\bMySchListReload\(\s*(['"]?)([0-9]{1,2})\1\s*\)/i);
      var dayLabel = label.replace(/\s+/g, '').replace(/\([0-9]+件\)$/, '');
      var dayToken = new RegExp('(?:^|[^0-9])0?' + targetDay + '(?![0-9])');
      var matchesDay = date
        ? Number(date[1]) === targetYear &&
          Number(date[2]) === targetMonth &&
          Number(date[3]) === targetDay
        : (/^[0-9]{1,2}$/.test(label) && Number(label) === targetDay) ||
          (Number(reloadDay?.[2]) === targetDay && dayToken.test(dayLabel));
      if (matchesDay) {
        control.click();
        return {
          status: 'clicked',
          label: label,
          date: targetDate
        };
      }
    }
    return null;
  }
  return JSON.stringify(findInCalendarFrames(window, clickDay) || {
    status: 'not_found',
    date: targetDate,
    label: ''
  });
}

__mbgEntryResult = calendarScheduleDaySelection();
