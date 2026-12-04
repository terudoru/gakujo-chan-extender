import { findInCalendarFrames } from '../shared/calendar_schedule_dom.js';

import { actionableFor, isGoogleScheduleExportControl, isGoogleScheduleLabel, textOf, type CalendarNode } from '../shared/calendar_google_controls.js';

declare const __mbgConfig: { shouldActivate: boolean };

function calendarOfficialGoogleScheduleIntegration() {
  var shouldActivate = __mbgConfig.shouldActivate;
  function hrefOf(doc: Document, node: Element | null) {
    var href = node && node.getAttribute && node.getAttribute('href');
    if (!href || /^javascript:/i.test(href)) {
      return '';
    }
    try {
      return new URL(href, doc.location.href).href;
    } catch (e) {
      return href;
    }
  }
  function googleCalendarUrlOf(doc: Document, raw: string) {
    var text = String(raw || '')
      .replace(/&amp;/g, '&')
      .replace(/\u0026/g, '&');
    var matches: string[] = text.match(/https?:\/\/[^'"<>\s)]+/g) || [];
    if (/calendar/i.test(text) && /^https?:\/\//i.test(text)) {
      matches.push(text);
    }
    for (var i = 0; i < matches.length; i += 1) {
      try {
        var url = new URL(matches[i], doc.location.href);
        var host = url.hostname.toLowerCase();
        var path = url.pathname.toLowerCase();
        if (url.protocol === 'https:' &&
            host === 'calendar.google.com' &&
            path.indexOf('/calendar') >= 0 &&
            (url.searchParams.has('text') ||
             url.searchParams.has('details') ||
             url.searchParams.has('dates'))) {
          return url.href;
        }
      } catch (e) {}
    }
    return '';
  }
  function sourcesOf(node: CalendarNode | null) {
    var values = [
      textOf(node),
      node && node.getAttribute && node.getAttribute('href') || '',
      node && node.getAttribute && node.getAttribute('onclick') || '',
      node && node.getAttribute && node.getAttribute('formaction') || '',
      node && node.getAttribute && node.getAttribute('action') || '',
      node && node.value || ''
    ];
    var attrs = node && node.attributes || [];
    for (var i = 0; i < attrs.length; i += 1) {
      if (/^data-/i.test(attrs[i].name)) {
        values.push(attrs[i].value || '');
      }
    }
    return values;
  }
  function directGoogleCalendarUrl(doc: Document, node: CalendarNode | null, parent: CalendarNode | null) {
    var sources = sourcesOf(node).concat(sourcesOf(parent));
    for (var i = 0; i < sources.length; i += 1) {
      var url = googleCalendarUrlOf(doc, sources[i]);
      if (url) {
        return url;
      }
    }
    return '';
  }
  function googleScheduleExportControl(node: CalendarNode) {
    var root = node && node.closest && node.closest('form,table,div');
    if (!root || !isGoogleScheduleLabel(textOf(root as CalendarNode))) {
      return null;
    }
    var controls = Array.prototype.slice.call(
      root.querySelectorAll('a,button,input,[onclick],[data-url],[data-href]')
    );
    for (var i = 0; i < controls.length; i += 1) {
      if (isGoogleScheduleExportControl(controls[i])) {
        return controls[i];
      }
    }
    return null;
  }
  function diagnosticsFor(doc: Document) {
    var nodes = Array.prototype.slice.call(
      doc.querySelectorAll('a,button,input,img,form,[onclick],[data-url],[data-href]')
    );
    var googleLabelCount = 0;
    var directCalendarUrlCount = 0;
    var sampleLabels = [];
    var googleControlSamples = [];
    function controlSample(node: CalendarNode) {
      var attrs = [
        node.getAttribute && node.getAttribute('type') || '',
        node.value || '',
        node.name || '',
        node.id || '',
        node.className || '',
        node.getAttribute && node.getAttribute('onclick') || '',
        node.getAttribute && node.getAttribute('href') || '',
        node.getAttribute && node.getAttribute('src') || '',
        node.getAttribute && node.getAttribute('alt') || '',
        node.getAttribute && node.getAttribute('title') || ''
      ].join(' ').replace(/[\r\n]+/g, ' ').replace(/\s+/g, ' ').trim();
      return String(node.tagName || '').toLowerCase() + ':' + attrs.slice(0, 120);
    }
    for (var i = 0; i < nodes.length; i += 1) {
      var node = nodes[i];
      var label = textOf(node);
      if (isGoogleScheduleLabel(label)) {
        googleLabelCount += 1;
        var root = node.closest && node.closest('form,table,div') || node;
        var controls = Array.prototype.slice.call(
          root.querySelectorAll('a,button,input,img,[onclick],[data-url],[data-href]')
        );
        for (var c = 0; c < controls.length && googleControlSamples.length < 24; c += 1) {
          googleControlSamples.push(controlSample(controls[c]));
        }
      }
      if (directGoogleCalendarUrl(doc, node, actionableFor(node))) {
        directCalendarUrlCount += 1;
      }
      if (sampleLabels.length < 16) {
        var compact = label.replace(/[\r\n]+/g, ' ').trim();
        if (compact) {
          sampleLabels.push(
            String(node.tagName || '').toLowerCase() +
            ':' + compact.slice(0, 80)
          );
        }
      }
    }
    return {
      url: String(doc.location.href || '').split('?')[0],
      title: doc.title || '',
      nodeCount: nodes.length,
      googleLabelCount: googleLabelCount,
      directCalendarUrlCount: directCalendarUrlCount,
      googleControls: googleControlSamples,
      samples: sampleLabels
    };
  }
  function inspectDocument(doc: Document) {
    var candidates = Array.prototype.slice.call(
      doc.querySelectorAll('a,button,input,img,span,div,td,li,form,[onclick],[data-url],[data-href]')
    );
    for (var i = 0; i < candidates.length; i += 1) {
      var node = candidates[i];
      var label = textOf(node);
      var parent = actionableFor(node);
      var combined = [label, textOf(parent)].join(' ');
      var directUrl = directGoogleCalendarUrl(doc, node, parent);
      if (directUrl) {
        return {
          status: shouldActivate ? 'url' : 'available',
          label: label || textOf(parent),
          url: directUrl,
          diagnostics: diagnosticsFor(doc)
        };
      }
      if (!isGoogleScheduleLabel(combined)) {
        continue;
      }
      var googleExportControl = googleScheduleExportControl(node);
      if (!parent && googleExportControl) {
        parent = googleExportControl;
        label = 'Googleスケジュール連携: ' + textOf(googleExportControl);
      }
      var href = hrefOf(doc, parent);
      if (!parent) {
        continue;
      }
      if (shouldActivate) {
        if (href) {
          return {
            status: 'url',
            label: label || textOf(parent),
            url: href,
            diagnostics: diagnosticsFor(doc)
          };
        }
        if (parent && parent.click) {
          parent.click();
          return {
            status: 'clicked',
            label: label || textOf(parent),
            url: '',
            diagnostics: diagnosticsFor(doc)
          };
        }
      }
      return {
        status: href ? 'available' : 'clickable',
        label: label || textOf(parent),
        url: href,
        diagnostics: diagnosticsFor(doc)
      };
    }
    return null;
  }
  function allDiagnostics() {
    var values: ReturnType<typeof diagnosticsFor>[] = [];
    function collectDiagnostics(win: Window) {
      try {
        if (!win || !win.document) {
          return;
        }
        values.push(diagnosticsFor(win.document));
        for (var i = 0; i < win.frames.length; i += 1) {
          collectDiagnostics(win.frames[i]);
        }
      } catch (e) {}
    }
    collectDiagnostics(window);
    return values;
  }
  return JSON.stringify(findInCalendarFrames(window, inspectDocument) || {
    status: 'not_found',
    label: '',
    url: '',
    diagnostics: {
      documents: allDiagnostics()
    }
  });
}

__mbgEntryResult = calendarOfficialGoogleScheduleIntegration();
