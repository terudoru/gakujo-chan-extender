// GENERATED FILE - DO NOT EDIT.
// Source: web_scripts/src/report_instructions/main.ts
// Regenerate with: npm --prefix web_scripts run build

const String gakujoReportInstructionsJs = r'''
(function() {
"use strict";
(() => {
  // web_scripts/src/shared/assignment_rows.ts
  var assignmentCode = /^\d{3}[A-Z][A-Z0-9]{4,5}$/;

  // web_scripts/src/report_instructions/fields.ts
  var portal = "https://gakujo.iess.niigata-u.ac.jp";
  var excluded = 'input,textarea,select,button,form[hidden],script,style,template,noscript,iframe,object,[hidden],[aria-hidden="true"],[contenteditable],.answer,.response,.comment,.grade,.feedback,#mbg-report-draft-status';
  function hiddenStyle(el) {
    var _a, _b, _c;
    const style = (_c = (_b = (_a = el.ownerDocument.defaultView) == null ? void 0 : _a.getComputedStyle) == null ? void 0 : _b.call(_a, el)) != null ? _c : el.style;
    return style && (style.display === "none" || style.visibility === "hidden" || style.opacity === "0");
  }
  function visible(el) {
    for (let parent = el; parent; parent = parent.parentElement) {
      if (parent.matches(excluded) || hiddenStyle(parent)) return false;
    }
    return true;
  }
  function isReportDocument(doc) {
    var _a, _b, _c;
    if (!((_a = doc.URL) == null ? void 0 : _a.startsWith(portal + "/campusweb/")) || doc.querySelector("#enqListForm")) return false;
    const frame = (_b = doc.defaultView) == null ? void 0 : _b.frameElement;
    return !frame || !frame.matches('[hidden],[aria-hidden="true"]') && ((_c = frame.ownerDocument.defaultView) == null ? void 0 : _c.getComputedStyle(frame).display) !== "none" && (!frame.parentElement || visible(frame.parentElement));
  }
  function fieldText(el) {
    if (!visible(el)) return "";
    let result = "";
    function read(node) {
      if (node.nodeType === 3) result += node.textContent;
      if (node.nodeType !== 1) return;
      const child = node;
      if (child !== el && !visible(child)) return;
      if (/^(BR|P|DIV|LI)$/.test(child.tagName) && result && !result.endsWith("\n")) result += "\n";
      for (const sub of Array.from(child.childNodes)) read(sub);
      if (/^(P|DIV|LI)$/.test(child.tagName)) result += "\n";
    }
    read(el);
    return result.trim();
  }
  var contentLabel = /^(課題内容|課題の内容|課題文|課題の説明|出題内容|レポート課題|問題文|設問文)$/;
  function contentText(value, heading = false) {
    if (value.querySelector('table,form,dl,textarea,select,[contenteditable],input:not([type="hidden"])')) return "";
    const text = fieldText(value);
    if (!text || text.length > 1e4 || !heading && /解答/.test(text) || /回答内容|提出済み|採点結果|教員コメント|学生コメント|_flowExecutionKey|https?:\/\//i.test(text)) return "";
    return text;
  }
  function hasSubmissionForm(doc) {
    return !!doc.querySelector('form#enqueteAnsewerInputForm,#gakuComment,form[name="InputForm"] input[type="hidden"][name="questionSort"]');
  }
  function hasResponseControls(doc) {
    return !!doc.querySelector('#gakuComment,textarea,select,button,[contenteditable],input:not([type="hidden"]):not([type="button"][value="戻る"])');
  }
  var periodLabel = /^(提出期間|実施期間|受付期間)$/;
  function submissionFields(doc, view = "displayed") {
    const heading = doc.getElementById("main-portlet-title");
    if (!heading || heading.closest("form") || !/レポート\s*提出$/.test(fieldText(heading))) return null;
    const submission = doc.querySelector("form#enqueteAnsewerInputForm");
    const reference = view === "reference" || !(submission == null ? void 0 : submission.querySelector("textarea#gakuComment"));
    if (view === "pending" && (reference || doc.querySelectorAll("form#enqueteAnsewerInputForm").length !== 1)) return null;
    if (reference) {
      const inputs = doc.querySelectorAll('form[name="InputForm"]');
      if (inputs.length !== 1 || submission && inputs[0] !== submission || !inputs[0].querySelector('input[type="hidden"][name="questionSort"]') || doc.querySelectorAll('form[name="commandForm"]').length !== 1 || hasResponseControls(doc)) return null;
    }
    const labels = Array.from(doc.querySelectorAll("table tr > th:first-child")).filter((th) => !th.closest("form") && fieldText(th) === "見出し");
    if (labels.length !== 1) return null;
    const table = labels[0].closest("table");
    const fields = /* @__PURE__ */ new Map();
    for (const th of Array.from(table.querySelectorAll("tr > th:first-child"))) {
      if (th.closest("form") || th.closest("table") !== table) continue;
      const name = fieldText(th);
      const label = periodLabel.test(name.replace(/[\s：:]/g, "")) ? "提出期間" : name;
      if (!["科目名", "タイトル", "見出し", "提出期間"].includes(label)) continue;
      const td = th.nextElementSibling;
      if (fields.has(label) || !(td == null ? void 0 : td.matches("td")) || td.nextElementSibling || !visible(td) || td.querySelector("input,textarea,select,form,button,[contenteditable],table,iframe,object")) return null;
      fields.set(label, td);
    }
    if (!fields.has("科目名") || !fields.has("タイトル") || !fields.has("見出し")) return null;
    const value = fields.get("見出し");
    if ((reference || view === "pending") && (value.matches("[class],[style]") || value.querySelector(":not(br)"))) return null;
    return { course: fields.get("科目名"), title: fields.get("タイトル"), heading: value, period: fields.get("提出期間") };
  }
  function submissionHeading(doc, view = "displayed") {
    const fields = submissionFields(doc, view);
    if (!fields) return null;
    const code = fieldText(fields.course).split(/\s/, 1)[0];
    const title = fieldText(fields.title).replace(/\s+/g, " ");
    const period = fields.period && fieldText(fields.period).replace(/\s+/g, " ");
    if (fields.period && !period) return null;
    const content = contentText(fields.heading, true);
    return assignmentCode.test(code) && title && content ? { kind: "レポート", code, title, content, source: "heading", period } : null;
  }

  // web_scripts/src/shared/direct_frame_documents.ts
  function directFrameDocuments() {
    var docs = [document];
    var frames = document.querySelectorAll("iframe,frame");
    for (var i = 0; i < frames.length; i += 1) {
      try {
        if (frames[i].contentWindow && frames[i].contentWindow.document) {
          docs.push(frames[i].contentWindow.document);
        }
      } catch (e) {
      }
    }
    return docs;
  }

  // web_scripts/src/report_instructions/main.ts
  function report(doc) {
    if (!isReportDocument(doc)) return null;
    if (hasSubmissionForm(doc)) return submissionHeading(doc);
    const fields = /* @__PURE__ */ new Map();
    for (const label of Array.from(doc.querySelectorAll("tr > th:first-child,tr > td:first-child,dt,h3,h4"))) {
      const value = label.nextElementSibling;
      if (!value || label.querySelector("table,form") || value.querySelector("table,form,dl")) continue;
      if (label.matches("td,th") && (!value.matches("td") || value.nextElementSibling)) continue;
      if (label.matches("dt") && !value.matches("dd")) continue;
      if (label.matches("h3,h4") && !value.matches("div,p,section")) continue;
      const name = fieldText(label).replace(/[\s：:]/g, "");
      const key = /^(課題名|レポート名|レポートタイトル|題名|タイトル)$/.test(name) ? "title" : /^(種別|課題種別)$/.test(name) ? "kind" : /^(開講番号|科目コード|授業コード)$/.test(name) ? "code" : periodLabel.test(name) ? "period" : contentLabel.test(name) ? "content" : "";
      if (!key) continue;
      if (fields.has(key)) return null;
      const text = key === "content" ? contentText(value) : fieldText(value);
      if (!text) return null;
      fields.set(key, text);
    }
    if (fields.get("kind") !== "レポート" || fields.size !== 5) return null;
    return Object.fromEntries(fields);
  }
  function currentReport() {
    if (location.origin !== portal) return null;
    const candidates = directFrameDocuments().map(report).filter(Boolean);
    return candidates.length === 1 ? candidates[0] : null;
  }
  __mbgEntryResult = JSON.stringify(currentReport());
})();
var __mbgEntryResult;
return __mbgEntryResult;
})()
''';
