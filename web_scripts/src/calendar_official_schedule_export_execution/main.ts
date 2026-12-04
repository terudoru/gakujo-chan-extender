import { configureInputs, diagnosticsFor, isExportForm, isScheduleExportAction, textOf } from '../shared/calendar_export_form.js';
import { findInCalendarFrames } from '../shared/calendar_schedule_dom.js';

declare const __mbgConfig: { shouldActivate: boolean; startDate: string; endDate: string };

function calendarOfficialScheduleExportExecution() {
  var shouldActivate = __mbgConfig.shouldActivate;
  var startDate = __mbgConfig.startDate;
  var endDate = __mbgConfig.endDate;
  function exportButton(form: HTMLFormElement) {
    var controls = Array.prototype.slice.call(
      form.querySelectorAll('button,input,a,[onclick]')
    );
    for (var i = 0; i < controls.length; i += 1) {
      var control = controls[i];
      if (!isScheduleExportAction(control)) {
        continue;
      }
      return control;
    }
    return null;
  }
  function inspectDocument(doc: Document) {
    var forms = Array.prototype.slice.call(doc.querySelectorAll('form'));
    var missingCandidate = null;
    for (var f = 0; f < forms.length; f += 1) {
      var form = forms[f];
      if (!isExportForm(form)) {
        continue;
      }
      configureInputs(form, startDate, endDate, true);
      var eventId = form.querySelector('input[name="_eventId"]');
      if (eventId && !eventId.value) {
        eventId.value = 'executeExport';
      }
      var button = exportButton(form);
      if (!button) {
        missingCandidate = missingCandidate || {
          status: 'not_found',
          label: '',
          url: '',
          diagnostics: diagnosticsFor(doc, form)
        };
        continue;
      }
      if (shouldActivate) {
        button.click();
        return {
          status: 'clicked',
          label: textOf(button),
          url: '',
          diagnostics: diagnosticsFor(doc, form)
        };
      }
      return {
        status: 'clickable',
        label: textOf(button),
        url: '',
        diagnostics: diagnosticsFor(doc, form)
      };
    }
    return missingCandidate;
  }
  function formCounts() {
    var values: { url: string; title: string; formCount: number }[] = [];
    function collectCounts(win: Window) {
      try {
        if (!win || !win.document) {
          return;
        }
        values.push({
          url: String(win.document.location.href || '').split('?')[0],
          title: win.document.title || '',
          formCount: win.document.querySelectorAll('form').length
        });
        for (var i = 0; i < win.frames.length; i += 1) {
          collectCounts(win.frames[i]);
        }
      } catch (e) {}
    }
    collectCounts(window);
    return values;
  }
  return JSON.stringify(findInCalendarFrames(window, inspectDocument) || {
    status: 'not_found',
    label: '',
    url: '',
    diagnostics: {
      documents: formCounts()
    }
  });
}

__mbgEntryResult = calendarOfficialScheduleExportExecution();
