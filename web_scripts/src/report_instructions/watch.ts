import { watchPage } from '../shared/page_watch.js';
import { directFrameDocuments } from '../shared/direct_frame_documents.js';
import { contentLabel, hasSubmissionForm, isReportDocument, portal, submissionFields } from './fields.js';

declare const __mbgConfig: { revision: number };
declare global {
  interface Window { __MBG_REPORT_WATCH_DISPOSE?: () => void }
}

// Only notify the host of a visible detail. Never put student text in a
// channel message. The app reads the current document again after checking
// its login, page and privacy state.
function install() {
  if (location.origin !== portal) return;
  window.__MBG_REPORT_WATCH_DISPOSE?.();
  if (__mbgConfig.revision < 0) return;
  const seen = new WeakMap<Document, Element>();
  function update() {
    const channel = window.GakujoMessageStars;
    if (!channel?.postMessage) return;
    for (const doc of directFrameDocuments()) {
      if (!isReportDocument(doc)) continue;
      const previous = seen.get(doc);
      if (previous?.isConnected) continue;
      const label = hasSubmissionForm(doc)
        ? submissionFields(doc)?.heading
        : Array.from(doc.querySelectorAll('th:first-child,td:first-child,dt,h3,h4'))
          .find(el => el.nextElementSibling && !el.querySelector('table,form,input,textarea') &&
            contentLabel.test((el.textContent || '').replace(/[\s：:]/g, '')));
      if (!label) continue;
      seen.set(doc, label);
      channel.postMessage(JSON.stringify({ type: 'reportVisible', revision: __mbgConfig.revision }));
    }
  }
  window.__MBG_REPORT_WATCH_DISPOSE = watchPage(window, update, { fallbackMs: 5000, legacyIntervalMs: 1000 });
  update();
}
install();
