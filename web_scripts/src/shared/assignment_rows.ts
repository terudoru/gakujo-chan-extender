// Same whole-code format as the registration list.
export const assignmentCode = /^\d{3}[A-Z][A-Z0-9]{4,5}$/;

const outsideMetadata = 'h3 + *,h4 + *,h3,h4,table,input,textarea,button,select,[contenteditable],' +
  '[hidden],[aria-hidden="true"],.answer,.response,.comment,.grade,.feedback';

/// JavaScript defining `readAssignmentRows(doc: Document)`, which reads the
/// レポート・小テスト・アンケート提出 list into rows for
/// [GakujoAssignment.fromReportRow]. Gakujo serves the list as a table in the
/// PC portal and as `ul.campussmart-list` groups for smartphones and for a
/// page fetched on its own.
export function readAssignmentRows(doc: Document, sources?: Element[], onSkippedRow?: () => void) {
  function text(node: Element | null) {
    return String(node && ((node as HTMLElement).innerText || node.textContent) || '')
      .replace(/\s+/g, ' ')
      .trim();
  }
  var rows = [];
  var table = doc.querySelector<HTMLTableElement>('#enqListForm table:nth-of-type(2)');
  if (table && table.rows) {
    for (var i = 1; i < table.rows.length; i += 1) {
      var cells = table.rows[i].cells;
      if (!cells || cells.length < 8) continue;
      if (!text(cells[1]) || !text(cells[7])) {
        onSkippedRow?.();
        continue;
      }
      sources?.push(table.rows[i]);
      rows.push({
        kind: text(cells[0]),
        title: text(cells[1]),
        status: text(cells[2]),
        code: text(cells[3]),
        course: text(cells[4]),
        period: text(cells[7])
      });
    }
  }
  var groups = doc.querySelectorAll('#enqListForm ul.campussmart-list');
  for (var g = 0; g < groups.length; g += 1) {
    var kind = text(groups[g].querySelector('li.header'));
    var titles = groups[g].querySelectorAll('span.h3');
    for (var t = 0; t < titles.length; t += 1) {
      var block = titles[t].closest('td') || titles[t].parentElement;
      const title = text(titles[t]);
      // A heading or answer following the row is not part of its metadata.
      let info: Element | null = block;
      if (block?.querySelector('dt,' + outsideMetadata)) {
        info = block.cloneNode(true) as Element;
        info.querySelectorAll('dt').forEach(label => {
          if (label.querySelector('span.h3') || /^(実施期間|状態)\s*[：:]$/.test(text(label))) return;
          const value = label.nextElementSibling;
          if (value?.matches('dd')) value.remove();
          label.remove();
        });
        info.querySelectorAll(outsideMetadata).forEach(node => node.remove());
      }
      const blockText = text(info);
      const start = blockText.indexOf(title);
      // Titles can contain examples of the same date and status labels.
      const metadata = start < 0 ? '' : blockText.slice(start + title.length);
      var beforePeriod = metadata.split(/実施期間\s*[：:]/)[0];
      var courses = beforePeriod.match(/\([^()]* \/ [^()]*\)/g) || [];
      var course = courses.length ? courses[courses.length - 1].slice(1, -1) :
        (beforePeriod.match(/\(([^()]*)\)\s*$/) || [])[1] || '';
      const fields = metadata.match(/実施期間\s*[：:](.*?)(?:状態\s*[：:]\s*(\S*)|$)/);
      var period = fields?.[1].trim() || '';
      var row = titles[t].closest('tr') || block;
      var action = row!.querySelector('[onclick*="callEnqInfoSearch"]');
      var code = (String(action && action.getAttribute('onclick') || '')
        .match(/'([A-Z0-9]+)'\s*\)\s*;?\s*$/) || [])[1] || '';
      if (!title || !period) {
        onSkippedRow?.();
        continue;
      }
      sources?.push(row!);
      rows.push({
        kind: kind,
        title,
        status: fields?.[2] || '',
        code: assignmentCode.test(code) ? code : '',
        course: course.split(' / ')[0].trim(),
        period: period
      });
    }
  }
  return rows;
}
