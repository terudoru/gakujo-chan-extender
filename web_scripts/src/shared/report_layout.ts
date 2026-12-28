// The first table contains filters. Only the assignment rows in the second
// table have all eight data columns (through the submission period).
export function installReportLayout(doc: Document) {
  if (!doc.head || doc.getElementById('mbg-report-layout')) return;
  const style = doc.createElement('style');
  style.id = 'mbg-report-layout';
  style.media = 'screen';
  const row = '#enqListForm table:nth-of-type(2) > tbody > tr:is(thead ~ tbody > tr, :not(:first-child)):has(> td:nth-child(8))';
  const list = '#enqListForm ul.campussmart-list li:not(.header)';
  style.textContent = `
    ${row} { height: 52px !important; }
    ${row} > td {
      padding-block: 6px !important;
      line-height: 1.4 !important;
      vertical-align: middle !important;
    }
    ${list}:has(span.h3):not(:has(tr)),
    ${list} tr:has(span.h3) > td {
      box-sizing: border-box;
      min-height: 52px;
      padding-block: 10px !important;
    }
    ${list} tr:has(span.h3) { height: 52px !important; }
    ${row} :is(button, input[type=button], input[type=submit]),
    ${list}:has(span.h3) :is(button, input[type=button], input[type=submit]) {
      min-height: 30px !important;
    }
  `;
  doc.head.appendChild(style);
}
