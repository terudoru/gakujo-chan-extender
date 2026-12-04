export type CalendarNode = HTMLElement & { value?: string; name?: string; alt?: string };

export function textOf(node: CalendarNode | null) {
  if (!node) {
    return '';
  }
  return [
    node.innerText || node.textContent || '',
    node.value || '',
    node.name || '',
    node.id || '',
    node.className || '',
    node.title || '',
    node.alt || '',
    node.getAttribute && node.getAttribute('aria-label') || '',
    node.getAttribute && node.getAttribute('href') || '',
    node.getAttribute && node.getAttribute('onclick') || '',
    node.getAttribute && node.getAttribute('src') || '',
    node.getAttribute && node.getAttribute('data-url') || '',
    node.getAttribute && node.getAttribute('data-href') || '',
    node.getAttribute && node.getAttribute('formaction') || '',
    node.getAttribute && node.getAttribute('action') || ''
  ].join(' ').replace(/\s+/g, ' ').trim();
}
function normalize(text: string) {
  return String(text || '').replace(/\s+/g, '').toLowerCase();
}
export function isGoogleScheduleLabel(text: string) {
  var value = normalize(text);
  return value.indexOf('googleスケジュール連携') >= 0 ||
      value.indexOf('googleカレンダー連携') >= 0 ||
      value.indexOf('googlecalendar') >= 0 ||
      value.indexOf('googleカレンダー') >= 0;
}
export function isGoogleScheduleExportControl(node: CalendarNode) {
  var value = normalize([
    node && node.value || '',
    node && node.name || '',
    node && node.id || '',
    node && node.className || '',
    node && node.getAttribute && node.getAttribute('onclick') || '',
    node && node.getAttribute && node.getAttribute('aria-label') || '',
    node && node.getAttribute && node.getAttribute('title') || ''
  ].join(' '));
  if (value.indexOf('インポート') >= 0 ||
      value.indexOf('import') >= 0 ||
      value.indexOf('自分のスケジュール') >= 0 ||
      value.indexOf('教職員') >= 0) {
    return false;
  }
  return value.indexOf('エクスポート') >= 0 ||
      value.indexOf('export') >= 0 ||
      value.indexOf('doexport') >= 0;
}
export function actionableFor(node: CalendarNode) {
  if (!node) {
    return null;
  }
  function isActionable(candidate: Element | null) {
    if (!candidate || !candidate.tagName) {
      return false;
    }
    var tag = String(candidate.tagName || '').toLowerCase();
    if (tag === 'a' || tag === 'button') {
      return true;
    }
    if (tag === 'input') {
      var type = String(candidate.getAttribute('type') || '').toLowerCase();
      return !type ||
        type === 'button' ||
        type === 'submit' ||
        type === 'image';
    }
    return !!(
      candidate.getAttribute &&
      (candidate.getAttribute('onclick') ||
       candidate.getAttribute('data-url') ||
       candidate.getAttribute('data-href') ||
       candidate.getAttribute('formaction'))
    );
  }
  if (node.closest) {
    var candidate = node.closest(
      'a,button,input,[onclick],[data-url],[data-href],[formaction]'
    );
    return isActionable(candidate) ? candidate as CalendarNode : null;
  }
  return isActionable(node) ? node : null;
}
