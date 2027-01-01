// GENERATED FILE - DO NOT EDIT.
// Source: web_scripts/src/connector_registrations/main.ts
// Regenerate with: npm --prefix web_scripts run build

import 'dart:convert';

String gakujoConnectorRegistrationsJs(Map<String, Object?> config) =>
    _gakujoConnectorRegistrationsJsPrefix +
    jsonEncode(config) +
    _gakujoConnectorRegistrationsJsSuffix;

const String _gakujoConnectorRegistrationsJsPrefix =
    r'''(function(__mbgConfig) {
"use strict";
(() => {
  var __defProp = Object.defineProperty;
  var __defProps = Object.defineProperties;
  var __getOwnPropDescs = Object.getOwnPropertyDescriptors;
  var __getOwnPropSymbols = Object.getOwnPropertySymbols;
  var __hasOwnProp = Object.prototype.hasOwnProperty;
  var __propIsEnum = Object.prototype.propertyIsEnumerable;
  var __defNormalProp = (obj, key, value) => key in obj ? __defProp(obj, key, { enumerable: true, configurable: true, writable: true, value }) : obj[key] = value;
  var __spreadValues = (a, b) => {
    for (var prop in b || (b = {}))
      if (__hasOwnProp.call(b, prop))
        __defNormalProp(a, prop, b[prop]);
    if (__getOwnPropSymbols)
      for (var prop of __getOwnPropSymbols(b)) {
        if (__propIsEnum.call(b, prop))
          __defNormalProp(a, prop, b[prop]);
      }
    return a;
  };
  var __spreadProps = (a, b) => __defProps(a, __getOwnPropDescs(b));
  var __objRest = (source, exclude) => {
    var target = {};
    for (var prop in source)
      if (__hasOwnProp.call(source, prop) && exclude.indexOf(prop) < 0)
        target[prop] = source[prop];
    if (source != null && __getOwnPropSymbols)
      for (var prop of __getOwnPropSymbols(source)) {
        if (exclude.indexOf(prop) < 0 && __propIsEnum.call(source, prop))
          target[prop] = source[prop];
      }
    return target;
  };

  // web_scripts/src/shared/registration_inquiry.ts
  function registrationKey(url) {
    const keys = url.searchParams.getAll("_flowExecutionKey");
    return keys.length === 1 && keys[0].length <= 256 && /^(?:e\d+s\d+|_c[\w-]+_k[\w-]+)$/.test(keys[0]) ? keys[0] : null;
  }

  // web_scripts/src/course_planner/extract.ts
  var origin = "https://gakujo.iess.niigata-u.ac.jp";
  var names = {
    grades: "単位修得状況照会",
    registration: "履修登録・登録状況照会",
    balances: "履修科目確認表",
    profile: "学生所属"
  };
  var studentInquiryName = "学籍情報照会";
  var rejected = "不許可となった科目";
  var codePattern = /^(\d{3}[A-Z][A-Z0-9]{4,5})(?:\s*\(T[\d,\s～~-]+\))?$/;
  var offeringColumns = ["開講所属", "クラス", "学期"];
  var columns = {
    開講番号: "開講番号",
    授業コード: "開講番号",
    科目コード: "開講番号",
    科目名: "科目名",
    授業科目名: "科目名",
    授業科目: "科目名",
    授業名: "科目名",
    講義名: "科目名",
    単位: "単位数",
    単位数: "単位数",
    評価: "評価",
    評語: "評価",
    成績: "評価",
    合否: "合否",
    開講年度: "年度",
    修得年度: "年度",
    履修年度: "年度",
    年度: "年度",
    // Only the faculty offering this course can disambiguate its syllabus.
    // A generic 所属 or 学部 column can describe the student.
    開講所属: "開講所属",
    開講所属コード: "開講所属",
    開講学部: "開講所属",
    開設学部: "開講所属",
    クラス: "クラス",
    クラス名: "クラス",
    クラス番号: "クラス",
    組: "クラス",
    学期: "学期",
    履修学期: "学期",
    修得学期: "学期",
    ターム: "学期",
    許可状況: "登録状況",
    登録状況: "登録状況",
    履修状況: "登録状況",
    申請状況: "登録状況",
    科目区分: "科目区分",
    単位区分: "科目区分",
    区分: "科目区分",
    既修得単位: "既修得単位数",
    既修得単位数: "既修得単位数",
    修得済単位数: "既修得単位数",
    修得単位数: "既修得単位数",
    重複: "重複"
  };
  var gradeColumns = __spreadProps(__spreadValues({}, columns), {
    配当単位: "単位数",
    配当単位数: "単位数",
    修得単位: "修得単位数",
    修得単位数: "修得単位数",
    取得単位数: "修得単位数"
  });
  var allowed = {
    grades: [
      "開講番号",
      "科目名",
      "単位数",
      "修得単位数",
      "評価",
      "合否",
      "年度",
      ...offeringColumns,
      "科目区分",
      "重複"
    ],
    registration: ["開講番号", "科目名", "単位数", "登録状況", "年度"],
    balances: ["科目区分", "既修得単位数"]
  };
  function normalized(value) {
    return (value || "").normalize("NFKC").replace(/\s+/g, " ").trim();
  }
  function safeText(value) {
    return value.length <= 140 && !/https?:|[@<>]|学籍番号|在籍番号|学生番号|氏名|メールアドレス|電話番号|\b\d{2}[A-Za-z]\d{4}[A-Za-z]\b|\d{7,}/i.test(
      value
    ) ? value : "";
  }
  function academicValue(header, value) {
    var _a, _b, _c;
    switch (header) {
      case "開講番号":
        return ((_a = value.match(codePattern)) == null ? void 0 : _a[1]) || "";
      case "年度":
        return ((_b = value.match(/^((?:19|20)\d\d)(?:年度)?$/)) == null ? void 0 : _b[1]) || "";
      case "単位数":
      case "修得単位数":
      case "既修得単位数":
        return ((_c = value.match(/^([*]?\s*\d{1,3}(?:\.\d{1,2})?)(?:\s*単位)?$/)) == null ? void 0 : _c[1].replace(/\s/g, "")) || "";
      case "合否":
      case "評価":
        return /^(秀|優|良|可|不可|合|否|合格|不合格|認定|履修中|未修得|未確定|欠席|放棄|保留|取消|履修取消|[SABCPFD][+-]?)$/.test(
          value
        ) ? value : "";
      case "登録状況":
        return /^(申請中|許可|不許可|要確認|許可済|履修許可)$/.test(value) ? value : "要確認";
      case "重複":
        return /^(\*|重複)$/.test(value) ? value : "";
      default:
        return safeText(value);
    }
  }
  function inlineStyle(el) {
    return el.style;
  }
  function staticallyHidden(el) {
    if (/^(SCRIPT|STYLE|TEMPLATE|NOSCRIPT)$/.test(el.tagName)) return true;
    const style = inlineStyle(el);
    return !!style && (style.display === "none" || style.visibility === "hidden" || style.visibility === "collapse" || style.opacity === "0");
  }
  var blockTags = /^(ADDRESS|ARTICLE|ASIDE|BLOCKQUOTE|CAPTION|DD|DIV|DL|DT|FIELDSET|FIGCAPTION|FIGURE|FOOTER|FORM|H[1-6]|HEADER|HR|LEGEND|LI|MAIN|NAV|OL|P|PRE|SECTION|TABLE|TBODY|TD|TFOOT|TH|THEAD|TR|UL)$/;
  function staticText(node) {
    if (node.nodeType === 3) return node.textContent || "";
    if (node.nodeType !== 1) return "";
    const el = node;
    if (staticallyHidden(el)) return "";
    if (el.tagName === "BR") return "\n";
    let text = "";
    for (const child of Array.from(el.childNodes)) text += staticText(child);
    const style = inlineStyle(el);
    const isBlock = blockTags.test(el.tagName) || !!style && /^(block|flex|grid|list-item|table|table-row)$/.test(style.display);
    return isBlock ? "\n" + text + "\n" : text;
  }
  var blueColor = /^(blue|#00f|#0000ff|#0000ee|rgb\(0,0,(255|238)\))$/;
  function explicitColor(el) {
    const style = inlineStyle(el);
    if (style && style.color) return style.color;
    return el.tagName === "FONT" ? el.getAttribute("color") || "" : "";
  }
  function staticView(href) {
    return {
      url: () => href,
      visible(el) {
        if (el.closest('[hidden],[inert],[aria-hidden="true"]')) return false;
        for (let parent = el; parent; parent = parent.parentElement)
          if (staticallyHidden(parent)) return false;
        return true;
      },
      text(el) {
        let text = "";
        for (const child of Array.from(el.childNodes)) text += staticText(child);
        return text;
      },
      blue(el) {
        for (let parent = el; parent && !/^(TD|TH|TR|TABLE|BODY|HTML)$/.test(parent.tagName); parent = parent.parentElement) {
          const color = explicitColor(parent);
          if (color) return blueColor.test(color.toLowerCase().replace(/\s/g, ""));
        }
        return false;
      }
    };
  }
  function registrationLinks(doc) {
    return Array.from(doc.querySelectorAll('table a[onclick*="CallDetail"]')).filter((link) => /\bCallDetail\s*\(/.test(link.getAttribute("onclick")));
  }
  function pendingMark(node, view) {
    if (!node) return false;
    const text = node.nodeType === 1 && view.visible(node) ? view.text(node) : node.nodeType === 3 ? node.textContent : "";
    return normalized(text) === "?";
  }
  function registrationScope(text) {
    const m = /^(?:((?:19|20)\d{2})年度)?第?([12一二])学期$/.exec(text.replace(/\s/g, ""));
    if (m) return { year: m[1], semester: m[2] === "1" || m[2] === "一" ? "first" : "second" };
  }
  function extractor(view, onSkippedRegistration) {
    const visible = (el) => view.visible(el);
    function leaf(el) {
      if (!el || el.querySelector(
        'table,form,input,textarea,select,iframe,script,style,[hidden],[aria-hidden="true"]'
      ))
        return "";
      return normalized(view.text(el));
    }
    function label(el) {
      return leaf(el).replace(/\s/g, "");
    }
    function hasHeading(doc, title) {
      return Array.from(
        doc.querySelectorAll("h1,h2,h3,h4,caption,th,td,legend,.title,.pageTitle")
      ).some(
        (el) => !el.closest('nav,a,button,[role="menu"]') && !el.querySelector("a,button,th,td") && label(el) === title && visible(el)
      );
    }
    function pageKinds(doc) {
      var _a;
      const kinds = [];
      const page = new URL(view.url(doc));
      const servlet = (_a = page.pathname.split("/").pop()) == null ? void 0 : _a.split(";")[0];
      const officialView = servlet === "campussquare.do" || servlet === "campusportal.do" || servlet === "campussmart.do";
      if (!officialView) return kinds;
      const grade = !!doc.querySelector("form#taniReferListForm + table") || hasHeading(doc, names.grades);
      const registration = page.searchParams.get("_flowId") === "RSW0001000-flow" || hasHeading(doc, names.registration) || !!doc.querySelector('div.tblDivNml a[onclick*="CallDetail("]');
      if (grade && Array.from(doc.querySelectorAll("table")).some((t) => !!header(t, "grades")))
        kinds.push("grades");
      if (registration && academicTables(doc, "registration").length) {
        kinds.push("registration");
      }
      if ((grade || registration || hasHeading(doc, names.balances)) && Array.from(doc.querySelectorAll("table")).some(
        (t) => !!header(t, "balances")
      ))
        kinds.push("balances");
      if ((grade || registration || hasHeading(doc, studentInquiryName)) && profile(doc)) kinds.push("profile");
      return kinds;
    }
    function header(table, kind) {
      const names2 = kind === "grades" ? gradeColumns : columns;
      for (const row of Array.from(table.rows).slice(0, 5)) {
        const cells = Array.from(row.cells);
        const labels = cells.map((c) => names2[label(c)] || "");
        const has = (s) => labels.includes(s);
        const courseGrade = (has("科目名") || has("開講番号")) && (has("評価") || has("合否"));
        const match = kind === "balances" ? !courseGrade && has("科目区分") && has("既修得単位数") : kind === "registration" ? has("開講番号") && (has("登録状況") || has("科目名") && isRejected(table, row)) : courseGrade && (has("単位数") || has("修得単位数"));
        if (!match) continue;
        if (cells.some((c) => c.rowSpan !== 1)) {
          if (kind === "registration" && visible(row)) onSkippedRegistration == null ? void 0 : onSkippedRegistration();
          continue;
        }
        return { row, labels };
      }
      return null;
    }
    function isRejected(table, headerRow) {
      if (label(table.caption) === rejected || label(table.previousElementSibling) === rejected)
        return true;
      return Array.from(table.rows).slice(0, headerRow.rowIndex).some((row) => row.cells.length === 1 && label(row.cells[0]) === rejected);
    }
    function tableData(table, kind) {
      var _a;
      if (!visible(table)) return null;
      const h = header(table, kind);
      if (!h) return null;
      const denied = kind === "registration" && isRejected(table, h.row);
      const projection = h.labels.map((name, i) => ({ name, i })).filter((c) => allowed[kind].includes(c.name));
      if (new Set(projection.map((c) => c.name)).size !== projection.length) {
        if (kind === "registration") onSkippedRegistration == null ? void 0 : onSkippedRegistration();
        return null;
      }
      const skipped = (cells) => {
        if (kind !== "registration" || !onSkippedRegistration) return;
        const values = cells.map((c) => visible(c) ? normalized(view.text(c)) : "");
        if (!values.some(Boolean)) return;
        const note = cells.length === 1 && !denied || /^(?:※|(?:注|注記|注意|備考)(?:$|:))/.test(values[0]);
        if (note && !values.some((v) => codePattern.test(v.replace(/^\?\s*/, "")))) return;
        onSkippedRegistration();
      };
      const headers = projection.map((c) => c.name);
      const rows = [headers];
      const reportGap = kind === "registration" && onSkippedRegistration;
      const term = reportGap && h.labels.includes("学期") ? registrationTerm(table.ownerDocument) : void 0;
      for (const row of Array.from(table.rows).slice(h.row.rowIndex + 1)) {
        const cells = Array.from(row.cells);
        if (cells.some(
          (c) => /^(学生情報|個人情報|氏名|学生氏名|学籍番号|在籍番号|学生番号|メールアドレス)$/.test(
            label(c)
          )
        ))
          break;
        if (!visible(row)) continue;
        if (reportGap) {
          const labels = cells.map((c) => columns[label(c)] || "");
          if (labels.includes("開講番号") || cells.length === 1 && label(cells[0]) === rejected) {
            if (cells.length === h.labels.length && cells.every((c, i) => label(c) === label(h.row.cells[i]))) continue;
            reportGap();
            break;
          }
        }
        if (cells.length !== h.labels.length || cells.some(
          (c, i) => c.colSpan !== h.row.cells[i].colSpan || c.rowSpan !== 1
        )) {
          skipped(cells);
          continue;
        }
        const vals = projection.map(({ name, i }) => {
          var _a2;
          const cell = cells[i];
          const value = visible(cell) ? academicValue(name, leaf(cell)) : "";
          if (!value && offeringColumns.includes(name) && (cell.childElementCount || ((_a2 = cell.textContent) == null ? void 0 : _a2.trim())))
            return "要確認";
          return value;
        });
        const get = (k) => vals[headers.indexOf(k)];
        if (reportGap && get("開講番号")) {
          const year = cells[h.labels.indexOf("年度")];
          const scope = term && registrationScope(label(cells[h.labels.indexOf("学期")]));
          if (year && ((_a = year.textContent) == null ? void 0 : _a.trim()) && !get("年度") || scope && (scope.semester !== (term == null ? void 0 : term.semester) || scope.year && scope.year !== term.year)) {
            reportGap();
            continue;
          }
        }
        if (kind === "balances" ? !(get("科目区分") && get("既修得単位数")) : kind === "registration" ? !get("開講番号") : !((get("単位数") || get("修得単位数")) && (get("科目名") || get("開講番号")) && (get("開講番号") || get("評価") || get("合否")))) {
          skipped(cells);
          continue;
        }
        rows.push(vals);
      }
      return rows.length > 1 ? { heading: denied ? rejected : names[kind], rows } : null;
    }
    function registrationMeetings(doc) {
      const meetings = [];
      for (const link of registrationLinks(doc)) {
        if (!visible(link)) continue;
        const args = (link.getAttribute("onclick") || "").match(
          /\bCallDetail\s*\(\s*'(\d{4})'\s*,\s*'[A-Za-z0-9]+'\s*,\s*'(\d{3}[A-Z][A-Z0-9]{4,5})'\s*,\s*'([1-7])'\s*,\s*'([1-7])'\s*\)/
        );
        if (!args) continue;
        let shown = leaf(link);
        if (!shown.startsWith("?") && pendingMark(link.previousSibling, view)) shown = "?" + shown;
        const displayed = shown.replace(/^\?\s*/, "").match(codePattern);
        if (!displayed || displayed[1] !== args[2]) {
          onSkippedRegistration == null ? void 0 : onSkippedRegistration();
          continue;
        }
        const blue = view.blue(link.querySelector("font,span") || link);
        const status = shown.startsWith("?") ? blue ? "要確認" : "申請中" : blue ? "許可" : "要確認";
        const br = link.nextElementSibling;
        const next = br == null ? void 0 : br.nextSibling;
        const parts = (br == null ? void 0 : br.tagName) === "BR" && (next == null ? void 0 : next.nodeType) === 3 ? (next.textContent || "").split(" ") : [];
        const title = parts.length >= 3 ? safeText(normalized(parts[0]).replace(/[◆◇]+$/, "")) : "";
        meetings.push({ year: args[1], code: args[2], title, status, day: Number(args[3]), period: Number(args[4]) });
      }
      return meetings;
    }
    function timetable(doc) {
      const rows = [["年度", "開講番号", "科目名", "登録状況"]];
      const seen = /* @__PURE__ */ new Set();
      for (const { year, code, title, status } of registrationMeetings(doc)) {
        const row = [year, code, title, status];
        const key = JSON.stringify(row);
        if (!seen.has(key)) {
          seen.add(key);
          rows.push(row);
        }
      }
      return rows.length > 1 ? { heading: names.registration, rows } : null;
    }
    function registrationTerm(doc) {
      const scopes = /* @__PURE__ */ new Map();
      for (const cell of Array.from(doc.querySelectorAll("th,td"))) {
        if (label(cell) !== "年度・学期" || !visible(cell)) continue;
        const value = cell.nextElementSibling;
        if (!value || !visible(value)) continue;
        const scope = registrationScope(label(value));
        if (scope == null ? void 0 : scope.year) scopes.set(scope.year + scope.semester, scope);
      }
      return scopes.size === 1 ? scopes.values().next().value : void 0;
    }
    function timetableSnapshot(doc) {
      const term = registrationTerm(doc);
      if (!term) return null;
      const slots = /* @__PURE__ */ new Map();
      const conflicts = /* @__PURE__ */ new Set();
      for (const _a of registrationMeetings(doc)) {
        const _b = _a, { year } = _b, meeting = __objRest(_b, ["year"]);
        if (year !== term.year || !meeting.code.startsWith(year.slice(-2))) {
          if (!onSkippedRegistration) return null;
          onSkippedRegistration();
          continue;
        }
        const key = `${meeting.code}/${meeting.day}/${meeting.period}`;
        if (conflicts.has(key)) continue;
        const previous = slots.get(key);
        if (previous && (previous.status !== meeting.status || previous.title !== meeting.title)) {
          if (!onSkippedRegistration) return null;
          onSkippedRegistration();
          slots.delete(key);
          conflicts.add(key);
          continue;
        }
        slots.set(key, meeting);
      }
      return slots.size ? __spreadProps(__spreadValues({}, term), { meetings: [...slots.values()] }) : null;
    }
    function admissionYear(root2) {
      var _a, _b, _c, _d, _e;
      const years = /* @__PURE__ */ new Set();
      for (const cell of Array.from(root2.querySelectorAll("th,td,dt"))) {
        const name = label(cell);
        if (name !== "入学年度" && name !== "入学年月" && name !== "入学年月日") continue;
        const value = cell.nextElementSibling;
        if (!value || !visible(cell) || !visible(value)) continue;
        const printed = leaf(value).replace(/\s+/g, "");
        if (!printed) continue;
        if (name === "入学年度") {
          years.add(((_a = /^((?:19|20)\d{2})(?:年度)?$/.exec(printed)) == null ? void 0 : _a[1]) || "");
          continue;
        }
        const japanese = /^((?:19|20)\d{2})年(\d{1,2})月(?:(\d{1,2})日)?$/.exec(printed);
        const numeric = /^((?:19|20)\d{2})([-/.])(\d{1,2})(?:\2(\d{1,2}))?$/.exec(printed);
        const year = Number((_b = japanese == null ? void 0 : japanese[1]) != null ? _b : numeric == null ? void 0 : numeric[1]);
        const month = Number((_c = japanese == null ? void 0 : japanese[2]) != null ? _c : numeric == null ? void 0 : numeric[3]);
        const day = Number((_e = (_d = japanese == null ? void 0 : japanese[3]) != null ? _d : numeric == null ? void 0 : numeric[4]) != null ? _e : "1");
        const utc = new Date(Date.UTC(year, month - 1, day));
        const academicYear = month < 4 ? year - 1 : year;
        years.add(academicYear >= 1900 && utc.getUTCMonth() === month - 1 && utc.getUTCDate() === day ? String(academicYear) : "");
      }
      return years.size === 1 ? [...years][0] || void 0 : void 0;
    }
    function withStudentInquiryEnrollment(doc, base) {
      var _a, _b, _c;
      const entryNames = /* @__PURE__ */ new Map([
        ["1年次入学", "1年次入学"],
        ["新入学", "1年次入学"],
        ["編入", "編入"],
        ["編入学", "編入"],
        ["転部", "転部"],
        ["転学部", "転部"],
        ["再入学", "再入学"]
      ]);
      const fields = /* @__PURE__ */ new Map();
      for (const cell of Array.from(doc.querySelectorAll("th,td,dt"))) {
        const heading2 = label(cell);
        const name = heading2 === "入学種別" ? "入学区分" : heading2;
        if (!["入学区分", "入学年次", "適用便覧年度"].includes(name)) continue;
        const value = cell.nextElementSibling;
        if (!value || !visible(cell) || !visible(value)) continue;
        const printed = leaf(value).replace(/\s+/g, "");
        if (!printed) continue;
        const parsed = name === "入学区分" ? entryNames.get(printed) : name === "入学年次" ? (_a = /^(?:第)?([1-4])(?:年次)?$/.exec(printed)) == null ? void 0 : _a[1] : (_b = /^((?:19|20)\d{2})(?:年度)?$/.exec(printed)) == null ? void 0 : _b[1];
        const values = (_c = fields.get(name)) != null ? _c : /* @__PURE__ */ new Set();
        values.add(parsed || "");
        fields.set(name, values);
      }
      function read(name) {
        const values = fields.get(name);
        return (values == null ? void 0 : values.size) === 1 ? values.values().next().value : void 0;
      }
      const entry = read("入学区分"), grade = read("入学年次");
      const contradicts = entry === "1年次入学" && grade && grade !== "1";
      const facts = [
        ["入学区分", contradicts ? void 0 : entry],
        ["入学年次", contradicts ? void 0 : grade],
        ["適用便覧年度", read("適用便覧年度")]
      ].filter((fact) => Boolean(fact[1]));
      const { heading, rows } = base.tables[0];
      const year = admissionYear(doc);
      return __spreadValues({ v: 1, kind: "profile", tables: [{ heading, rows: [
        [...rows[0].slice(0, 2), ...facts.map((fact) => fact[0])],
        [...rows[1].slice(0, 2), ...facts.map((fact) => fact[1])]
      ] }] }, year && { year });
    }
    function profile(doc) {
      const matches = [];
      for (const table of Array.from(doc.querySelectorAll("table")).filter(visible)) {
        if (header(table, "grades") || header(table, "registration") || header(table, "balances") || table.querySelector("form,table")) continue;
        const cells = Array.from(table.rows).flatMap((row) => Array.from(row.cells)).filter(visible);
        const values = (key) => cells.filter((cell) => label(cell) === key && cell.nextElementSibling && visible(cell.nextElementSibling)).map((cell) => leaf(cell.nextElementSibling));
        const affiliations = values("所属");
        const grades = values("学年");
        if (affiliations.length !== 1 || grades.length > 1) continue;
        const affiliation = safeText(affiliations[0]);
        if (!affiliation) continue;
        const grade = grades[0] || "";
        matches.push({ table, data: {
          heading: names.profile,
          rows: [["所属", "学年"], [affiliation, /^[1-6]$/.test(grade) ? grade : ""]]
        } });
      }
      return matches.length === 1 ? matches[0] : null;
    }
    function academicTables(doc, kind) {
      if (kind === "profile") {
        const projected = profile(doc);
        return projected ? [projected.table] : [];
      }
      return Array.from(doc.querySelectorAll("table")).filter(
        (table) => visible(table) && (header(table, kind) || kind === "registration" && Array.from(table.querySelectorAll('a[onclick*="CallDetail("]')).some(
          (a) => a.closest("table") === table
        ))
      );
    }
    function packet(doc, kind, current = academicTables(doc, kind)) {
      var _a;
      if (kind === "profile") {
        const projected = profile(doc);
        if (!projected) return null;
        const year2 = admissionYear(projected.table);
        const base = __spreadValues({ v: 1, kind, tables: [projected.data] }, year2 ? { year: year2 } : {});
        return hasHeading(doc, studentInquiryName) ? withStudentInquiryEnrollment(doc, base) : base;
      }
      const tables = current.map((t) => tableData(t, kind)).filter((t) => !!t);
      const grid = kind === "registration" ? timetable(doc) : null;
      if (grid) tables.unshift(grid);
      if (!withinBounds(tables)) return null;
      const year = kind === "registration" ? (_a = registrationTerm(doc)) == null ? void 0 : _a.year : void 0;
      return __spreadValues({
        v: 1,
        kind,
        tables: kind === "registration" && year ? tables.map(({ heading, rows }) => {
          if (rows[0].includes("年度")) return { heading, rows };
          return { heading, rows: [["年度", ...rows[0]], ...rows.slice(1).map((row) => [year, ...row])] };
        }) : tables
      }, year ? { year } : {});
    }
    return { visible, pageKinds, academicTables, profile, withStudentInquiryEnrollment, packet, registrationTerm, timetableSnapshot };
  }
  function withinBounds(tables) {
    return tables.length > 0 && tables.length <= 50 && tables.reduce((n, t) => n + t.rows.length, 0) <= 6e3;
  }

  // web_scripts/src/connector_registrations/main.ts
  var host = window;
  var login = 'input[type="password"],input[name="ninshoCode"]';
  var expired = new Error("session");
  var root = origin + "/campusweb/campussquare.do?_flowId=RSW0001000-flow";
  var maxBytes = 4 * 1024 * 1024;
  var maxRows = 500;
  var unsafeTitle = /[\x00-\x1f\x7f]|担当教員|教員名|担当者|アカウント|\/\/|(?:^|\s)\/|[?&]\w+=|gakujo\.|campusweb|\.do\b|_flow|_eventId|javascript:|mailto:/i;
  function inquiryServlet(url) {
    return url.origin === origin && !url.username && !url.password && /^\/campusweb\/campussquare\.do(?:;jsessionid=[\w.-]+)?$/.test(url.pathname);
  }
  function otherSemester(doc, href, term) {
    const source = new URL(href);
    const current = registrationKey(source);
    const choices = /* @__PURE__ */ new Set();
    if (source.searchParams.has("_flowExecutionKey") && !current) return null;
    for (const link of Array.from(doc.querySelectorAll("a[href]"))) {
      let url;
      try {
        url = new URL(link.getAttribute("href"), href);
      } catch (e) {
        continue;
      }
      const p = url.searchParams;
      const key = registrationKey(url);
      if (!inquiryServlet(url) || url.hash || !Array.from(p.keys()).every((k) => /^(_flowId|_flowExecutionKey|_eventId|gakkiKbnCode|nendo|locale)$/.test(k) && p.getAll(k).length === 1) || !p.has("_flowExecutionKey") && !p.has("_flowId") || p.has("_flowId") && p.get("_flowId") !== "RSW0001000-flow" || p.has("_flowExecutionKey") && (!key || (current ? key !== current : !/^e\d+s\d+$/.test(key))) || p.has("nendo") && p.get("nendo") !== term.year || p.has("locale") && !/^[a-z]{2}([_-][A-Z]{2})?$/.test(p.get("locale")) || p.get("_eventId") !== "search" || p.get("gakkiKbnCode") !== (term.semester === "first" ? "2" : "1")) continue;
      choices.add(url.href);
    }
    return choices.size === 1 ? choices.values().next().value : null;
  }
  async function load(target, signal) {
    const response = await fetch(target, {
      method: "GET",
      credentials: "same-origin",
      mode: "same-origin",
      cache: "no-store",
      redirect: "follow",
      signal
    });
    if (response.status === 401 || response.status === 403 || !response.url) throw expired;
    const url = new URL(response.url);
    if (!inquiryServlet(url) || url.searchParams.getAll("_flowId").some((id) => id !== "RSW0001000-flow") || url.searchParams.getAll("_eventId").some((event) => event !== "search")) throw expired;
    if (!response.ok || !response.body || Number(response.headers.get("Content-Length")) > maxBytes)
      throw new Error();
    const reader = response.body.getReader();
    const decoder = new TextDecoder("utf-8", { fatal: true });
    let html = "", length = 0;
    while (true) {
      const { done, value } = await reader.read();
      if (done) break;
      if ((length += value.length) > maxBytes) throw new Error();
      html += decoder.decode(value, { stream: true });
    }
    const doc = document.implementation.createHTMLDocument("");
    doc.documentElement.innerHTML = html + decoder.decode();
    if (doc.querySelector(login)) throw expired;
    return { doc, href: url.href };
  }
  var displayedCode = /^\??\s*(\d{3}[A-Z][A-Z0-9]{4,5})(?:\s*\(T[\d,\s～~-]+\))?$/;
  function sibling(el, side) {
    let node = el[side];
    while (node && (node.nodeType === 8 || node.nodeType === 3 && !normalized(node.textContent)))
      node = node[side];
    return node;
  }
  function hasRegistrationLegend(doc, view) {
    let found = false;
    for (const row of Array.from(doc.querySelectorAll("tr"))) {
      if (row.querySelector("a,table,form,button,input,textarea,select,[hidden],[inert],[aria-hidden=true]") || !view.visible(row)) continue;
      const label = normalized(view.text(row)).replace(/\s/g, "");
      if (!label.startsWith("開講番号文字色")) continue;
      if (label !== "開講番号文字色青字:履修が許可された科目赤字:履修許可情報が未入力の科目") return false;
      found = true;
    }
    return found;
  }
  function standardNumber(link, shown) {
    var _a, _b, _c;
    const term = /^\d{3}[A-Z][A-Z0-9]{4,5}\s*\(T[1-4](,\s*[1-4])?\)$/.exec(shown);
    if (!term || !link.matches('a[href="#"][onclick]') || link.attributes.length !== 2 || link.childElementCount || ((_a = link.parentElement) == null ? void 0 : _a.tagName) !== "DIV" || link.parentElement.className !== (term[1] ? "tblDivSem" : "tblDivNml")) return false;
    const prev = sibling(link, "previousSibling");
    if (prev && prev.nodeName !== "BR" || ((_b = sibling(link, "nextSibling")) == null ? void 0 : _b.nodeName) !== "BR") return false;
    for (let parent = link.parentElement; parent; parent = parent.parentElement) {
      if (((_c = parent.style) == null ? void 0 : _c.color) || parent.matches("font[color]")) return false;
    }
    return true;
  }
  function numberElement(link, code, view) {
    return [link, ...Array.from(link.querySelectorAll("font,span"))].find((part) => view.visible(part) && Array.from(part.childNodes).some((node) => node.nodeType === 3 && normalized(node.textContent).includes(code)));
  }
  function registrationView(view, legendYear) {
    return __spreadProps(__spreadValues({}, view), {
      text(el) {
        var _a;
        const text = view.text(el);
        if (!el.matches('a[onclick*="CallDetail"]')) return text;
        const shown = normalized(text);
        if (shown.startsWith("?") || pendingMark(el.previousSibling, view)) return text;
        const prev = sibling(el, "previousSibling");
        if (prev !== el.previousSibling && pendingMark(prev, view)) return "?" + text;
        const code = (_a = shown.match(displayedCode)) == null ? void 0 : _a[1];
        if (legendYear && (code == null ? void 0 : code.startsWith(legendYear.slice(-2)))) {
          const part = numberElement(el, code, view);
          const color = (part == null ? void 0 : part.style.color) || (part == null ? void 0 : part.tagName) === "FONT" && part.getAttribute("color");
          if (color && /^(red|#f00|#ff0000|rgb\(255,0,0\))$/i.test(color.replace(/\s/g, ""))) return "?" + text;
        }
        return text;
      },
      blue(el) {
        var _a;
        const link = el.closest("a");
        if (!link) return false;
        const shown = normalized(view.text(link));
        const code = (_a = shown.match(displayedCode)) == null ? void 0 : _a[1];
        if (!code) return false;
        if (legendYear && code.startsWith(legendYear.slice(-2)) && standardNumber(link, shown)) return true;
        const part = numberElement(link, code, view);
        return !!part && view.blue(part);
      }
    });
  }
  function mergeCredits(a, b) {
    if (a === void 0) return b;
    if (b === void 0) return a;
    return a && b && Number(a) === Number(b) ? a : "";
  }
  function gridDays(table) {
    const header = table.rows[0];
    if (!header) return;
    const days = Array.from(header.cells).slice(1).map((c) => normalized(c.textContent).replace(/曜日$/, ""));
    if (/^月火水木金土日?$/.test(days.join("")) && days.every((d) => d.length === 1)) return days;
  }
  var periodLabel = /^([1-7]) ?限$/;
  function conflictsWithGrid(link, day, period) {
    var _a;
    const row = link.closest("tr"), table = link.closest("table");
    if (!row || !table) return false;
    const printed = normalized((_a = row.cells[0]) == null ? void 0 : _a.textContent).match(periodLabel);
    if (printed && printed[1] !== period) return true;
    const days = gridDays(table);
    if (!days || row.cells.length !== days.length + 1 || Array.from(row.cells).some((c) => c.colSpan !== 1 || c.rowSpan !== 1)) return false;
    const column = Array.from(row.cells).findIndex((cell) => cell.contains(link));
    return column > 0 && column !== Number(day);
  }
  function timetableDetails(doc, view) {
    var _a, _b, _c, _d, _e, _f, _g, _h, _i;
    const units = /* @__PURE__ */ new Map();
    const unplaced = { heading: names.registration, rows: [["年度", "開講番号", "科目名", "登録状況"]] };
    const nonWeekly = /* @__PURE__ */ new Set();
    let complete = true;
    for (const a of registrationLinks(doc)) {
      if (!view.visible(a)) continue;
      const br = a.nextElementSibling;
      const shown = normalized(view.text(a));
      const code = (_a = shown.match(displayedCode)) == null ? void 0 : _a[1];
      const parts = (br == null ? void 0 : br.tagName) === "BR" && ((_b = br.nextSibling) == null ? void 0 : _b.nodeType) === 3 ? (_c = br.nextSibling.textContent) == null ? void 0 : _c.split(" ") : void 0;
      const title = normalized(parts == null ? void 0 : parts[0]).replace(/[◆◇]+$/, "").trim();
      const args = (_d = a.getAttribute("onclick")) == null ? void 0 : _d.match(
        /\bCallDetail\s*\(\s*'(\d{4})'\s*,\s*'[A-Za-z0-9]+'\s*,\s*'(\d{3}[A-Z][A-Z0-9]{4,5})'(?:\s*,\s*'([^']*)'(?:\s*,\s*'([^']*)')?)?\s*\)/
      );
      if (!args || !code || args[2] !== code) {
        complete = false;
        continue;
      }
      if (!code.startsWith(args[1].slice(-2))) complete = false;
      const special = /^(?:HT|集中(?:講義|科目)?)$/;
      if (!/^[1-7]$/.test(args[3]) || !/^[1-7]$/.test(args[4])) {
        complete = false;
        if ((parts == null ? void 0 : parts.length) === 3 && safeText(title)) {
          const pending = shown.startsWith("?") || pendingMark(a.previousSibling, view);
          const blue = view.blue(a);
          const status = pending === blue ? "要確認" : pending ? "申請中" : "許可";
          unplaced.rows.push([args[1], code, title, status]);
        }
      } else if (special.test(normalized((_f = (_e = a.closest("tr")) == null ? void 0 : _e.cells[0]) == null ? void 0 : _f.textContent)) || special.test(normalized((_h = (_g = a.closest("table")) == null ? void 0 : _g.caption) == null ? void 0 : _h.textContent)) || conflictsWithGrid(a, args[3], args[4])) {
        nonWeekly.add(a);
        complete = false;
      }
      if ((parts == null ? void 0 : parts.length) !== 3) continue;
      const count = (_i = normalized(parts[2]).match(/^(\d{1,3}(?:\.\d{1,2})?)\s*単位$/)) == null ? void 0 : _i[1];
      if (!count) continue;
      const key = args[1] + "/" + code + "/" + title;
      units.set(key, mergeCredits(units.get(key), count));
    }
    return { units, unplaced, nonWeekly, complete };
  }
  function weeklySlots(doc, view, nonWeekly, reportGap) {
    var _a, _b, _c;
    const read = extractor(__spreadProps(__spreadValues({}, view), { visible: (el) => !nonWeekly.has(el) && view.visible(el) }), reportGap);
    const slots = /* @__PURE__ */ new Map();
    for (const { code, title, day, period } of (_b = (_a = read.timetableSnapshot(doc)) == null ? void 0 : _a.meetings) != null ? _b : []) {
      const key = code + "/" + title.trim();
      const meetings = (_c = slots.get(key)) != null ? _c : [];
      meetings.push({ day, period });
      slots.set(key, meetings);
    }
    return slots;
  }
  function readableGrid(table) {
    const periods = Array.from(table.rows).slice(1);
    return periods.length > 0 && periods.every((row) => {
      var _a;
      const label = normalized((_a = row.cells[0]) == null ? void 0 : _a.textContent);
      return row.cells.length === table.rows[0].cells.length && (label === "HT" || periodLabel.test(label)) && Array.from(row.cells).slice(1).every((c) => /^(?:追加)?$/.test(normalized(c.textContent)) || c.querySelector('a[onclick*="CallDetail"]'));
    });
  }
  function individualGrades(table) {
    for (const row of Array.from(table.rows).slice(0, 5)) {
      const labels = Array.from(row.cells, (c) => normalized(c.textContent).replace(/\s/g, ""));
      if (labels.some((t) => /^(?:開講番号|科目コード|授業コード|科目名|授業科目名?|授業名|講義名)$/.test(t)))
        return labels.some((t) => /^(?:成績|成績評価|成績評語|評価|評価点|合否|評語|得点|素点|GPA|GP)$/.test(t));
    }
    return false;
  }
  function otherTerm(table, term) {
    var _a, _b;
    const panel = table.closest('[role="tabpanel"]');
    const id = panel == null ? void 0 : panel.getAttribute("aria-labelledby");
    const labels = [
      (_a = table.caption) == null ? void 0 : _a.textContent,
      panel == null ? void 0 : panel.getAttribute("aria-label"),
      id && ((_b = table.ownerDocument.getElementById(id)) == null ? void 0 : _b.textContent)
    ];
    return labels.some((text) => {
      const scope = registrationScope(normalized(text));
      return scope && (scope.semester !== term.semester || scope.year && scope.year !== term.year);
    });
  }
  function explicitlyEmpty(doc, tables, visible) {
    if (doc.querySelector('a[onclick*="CallDetail"]')) return false;
    const grids = Array.from(doc.querySelectorAll("table")).filter((t) => visible(t) && gridDays(t));
    if (!grids.every(readableGrid)) return false;
    if (tables.length) return tables.every((table) => table.rows.length === 1 && /科目名|授業名|講義名/.test(normalized(table.rows[0].textContent)) && /許可状況|登録状況|履修状況|申請状況/.test(normalized(table.rows[0].textContent)));
    const heading = Array.from(doc.querySelectorAll("h1,h2,h3,h4,.title,.pageTitle")).some(
      (el) => visible(el) && normalized(el.textContent) === names.registration
    );
    if (!heading) return false;
    if (grids.length) return true;
    return Array.from(doc.querySelectorAll("p,div,td")).some((el) => visible(el) && !el.childElementCount && /^(?:履修登録科目|履修科目|登録科目|登録された科目|履修登録された科目)(?:は|が)ありません[。.]?$/.test(normalized(el.textContent)));
  }
  function project(doc, href, rows, schedule, previous) {
    var _a, _b, _c;
    const base = staticView(href);
    const term = extractor(base).registrationTerm(doc);
    if (previous && (!term || term.year !== previous.year || term.semester === previous.semester))
      throw new Error();
    let complete = !!term;
    const excluded = /* @__PURE__ */ new Set();
    for (const table of Array.from(doc.querySelectorAll("table"))) {
      if (!base.visible(table)) continue;
      if (individualGrades(table)) {
        excluded.add(table);
        continue;
      }
      if (term && otherTerm(table, term)) {
        excluded.add(table);
        complete = false;
      }
      if (gridDays(table) && !readableGrid(table)) complete = false;
    }
    const scoped = __spreadProps(__spreadValues({}, base), { visible: (el) => base.visible(el) && !excluded.has(el.closest("table")) });
    const view = registrationView(scoped, term && hasRegistrationLegend(doc, scoped) ? term.year : void 0);
    const { units, unplaced, nonWeekly, complete: allPlaced } = timetableDetails(doc, view);
    complete && (complete = allPlaced);
    const reportGap = () => {
      complete = false;
    };
    const read = extractor(view, reportGap);
    const tables = read.academicTables(doc, "registration");
    const packet = read.packet(doc, "registration", tables);
    const projected = (_a = packet == null ? void 0 : packet.tables) != null ? _a : [];
    if (unplaced.rows.length > 1) {
      projected.push(unplaced);
      if (!withinBounds(projected)) throw new Error();
    }
    if (!projected.length && !(term && explicitlyEmpty(doc, tables, read.visible))) throw new Error();
    const deniedThisTerm = /* @__PURE__ */ new Map();
    let valid = 0;
    for (const { heading, rows: [headers, ...data] } of projected) {
      for (const cells of data) {
        const field = (key2) => cells[headers.indexOf(key2)] || "";
        const courseCode = field("開講番号");
        const title = field("科目名").trim();
        const year = field("年度") || (term == null ? void 0 : term.year);
        if (!title || unsafeTitle.test(title) || term && year !== term.year) {
          complete = false;
          continue;
        }
        const credits = mergeCredits(
          field("単位数").replace(/^\*/, "") || void 0,
          units.get(year + "/" + courseCode + "/" + title)
        );
        const printed = field("登録状況");
        const status = heading === "不許可となった科目" ? !printed || printed === "不許可" ? "不許可" : "要確認" : printed === "許可済" || printed === "履修許可" ? "許可" : printed || "要確認";
        const denied = status === "不許可" || heading === "不許可となった科目";
        const key = (year || "") + "/" + courseCode;
        let row = rows.get(key);
        if (row) {
          if (row.status !== status || row.title !== title) row.status = "要確認";
          if (row.title !== title) {
            complete = false;
            if (denied && deniedThisTerm.has(row)) deniedThisTerm.set(row, true);
            continue;
          }
          row.credits = mergeCredits(row.credits, credits);
        } else {
          row = __spreadValues({ courseCode, title, status, credits }, year && { year });
          rows.set(key, row);
        }
        if (row.credits === "") complete = false;
        const prior = deniedThisTerm.get(row);
        if (prior !== void 0 && prior !== denied) complete = false;
        deniedThisTerm.set(row, denied || !!prior);
        valid++;
      }
    }
    if (projected.length && !valid || rows.size > maxRows) throw new Error();
    if (schedule && term) {
      const slots = weeklySlots(doc, view, nonWeekly, reportGap);
      for (const [row, denied] of deniedThisTerm) {
        const meetings = denied ? [] : (_b = slots.get(row.courseCode + "/" + row.title)) != null ? _b : [];
        if (!denied && !meetings.length) complete = false;
        const terms = (_c = schedule.get(row)) != null ? _c : [];
        if (term.semester === "first") terms.unshift({ semester: 1, meetings });
        else terms.push({ semester: 2, meetings });
        schedule.set(row, terms);
      }
    }
    return { term, complete };
  }
  function start() {
    var _a;
    if (window !== window.top || location.origin !== origin || !location.pathname.startsWith("/campusweb/") || document.querySelector(login)) return null;
    (_a = host.__mbgConnectorRegistrations) == null ? void 0 : _a.cancel();
    const { attempt } = __mbgConfig;
    const rows = /* @__PURE__ */ new Map();
    const schedule = __mbgConfig.schedule === true ? /* @__PURE__ */ new Map() : void 0;
    const controller = new AbortController();
    let result = "pending";
    let next;
    let cancelled = false;
    const leave = () => cancel();
    const lifetime = setTimeout(leave, 22e3);
    function cancel(owner) {
      if (cancelled || owner !== void 0 && owner !== attempt) return;
      cancelled = true;
      delete host.__mbgConnectorRegistrations;
      window.removeEventListener("pagehide", leave);
      clearTimeout(lifetime);
      controller.abort();
    }
    function finish(complete) {
      const list = [...rows.values()];
      for (const row of list) if (row.credits === "") delete row.credits;
      result = JSON.stringify(__spreadValues({
        rows: list,
        complete
      }, schedule && { semesters: list.map((row) => {
        var _a2;
        return (_a2 = schedule.get(row)) != null ? _a2 : [];
      }) }));
    }
    async function request(target, previous, firstComplete = false) {
      const timeout = setTimeout(() => controller.abort(), 8e3);
      try {
        const { doc, href } = await load(target, controller.signal);
        if (cancelled) return;
        const { term, complete } = project(doc, href, rows, schedule, previous);
        const other = !previous && term && otherSemester(doc, href, term);
        if (other) {
          next = () => void request(other, term, complete);
        } else {
          finish(firstComplete && complete);
        }
      } catch (error) {
        if (previous && error !== expired && rows.size <= maxRows) finish(false);
        else result = null;
      } finally {
        clearTimeout(timeout);
      }
    }
    window.addEventListener("pagehide", leave, { once: true });
    host.__mbgConnectorRegistrations = {
      take(owner) {
        if (cancelled || owner !== attempt) return null;
        next == null ? void 0 : next();
        next = void 0;
        if (result !== "pending") cancel();
        return result;
      },
      cancel
    };
    void request(root);
    return result;
  }
  __mbgEntryResult = start();
})();
var __mbgEntryResult;
return __mbgEntryResult;
})(''';
const String _gakujoConnectorRegistrationsJsSuffix = r''')
''';
