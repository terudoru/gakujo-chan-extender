import { contentLabel, contentText, fieldText, hasSubmissionForm, isReportDocument, periodLabel, portal, submissionHeading } from './fields.js';
import { directFrameDocuments } from '../shared/direct_frame_documents.js';

// Only inspect the report the student has opened. Never follow links, submit
// forms, or use page text as a fallback for a missing labelled field.
function report(doc: Document) {
  if (!isReportDocument(doc)) return null;
  if (hasSubmissionForm(doc)) return submissionHeading(doc);
  const fields = new Map<string, string>();
  for (const label of Array.from(doc.querySelectorAll('tr > th:first-child,tr > td:first-child,dt,h3,h4'))) {
    const value = label.nextElementSibling;
    if (!value || label.querySelector('table,form') || value.querySelector('table,form,dl')) continue;
    if (label.matches('td,th') && (!value.matches('td') || value.nextElementSibling)) continue;
    if (label.matches('dt') && !value.matches('dd')) continue;
    if (label.matches('h3,h4') && !value.matches('div,p,section')) continue;
    const name = fieldText(label).replace(/[\s：:]/g, '');
    const key =
      /^(課題名|レポート名|レポートタイトル|題名|タイトル)$/.test(name) ? 'title' :
      /^(種別|課題種別)$/.test(name) ? 'kind' :
      /^(開講番号|科目コード|授業コード)$/.test(name) ? 'code' :
      periodLabel.test(name) ? 'period' :
      contentLabel.test(name) ? 'content' : '';
    if (!key) continue;
    if (fields.has(key)) return null;
    const text = key === 'content' ? contentText(value) : fieldText(value);
    if (!text) return null;
    fields.set(key, text);
  }
  if (fields.get('kind') !== 'レポート' || fields.size !== 5) return null;
  return Object.fromEntries(fields);
}

function currentReport() {
  if (location.origin !== portal) return null;
  const candidates = directFrameDocuments().map(report).filter(Boolean);
  return candidates.length === 1 ? candidates[0] : null;
}

__mbgEntryResult = JSON.stringify(currentReport());
