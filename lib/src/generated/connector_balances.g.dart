// GENERATED FILE - DO NOT EDIT.
// Source: web_scripts/src/connector_balances/main.ts
// Regenerate with: npm --prefix web_scripts run build

import 'dart:convert';

String gakujoConnectorBalancesJs(Map<String, Object?> config) =>
    _gakujoConnectorBalancesJsPrefix +
    jsonEncode(config) +
    _gakujoConnectorBalancesJsSuffix;

const String _gakujoConnectorBalancesJsPrefix = r'''(function(__mbgConfig) {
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

  // web_scripts/src/course_planner/extract.ts
  var origin = "https://gakujo.iess.niigata-u.ac.jp";
  var names = {
    grades: "単位修得状況照会",
    registration: "履修登録・登録状況照会",
    balances: "履修科目確認表",
    profile: "学生所属"
  };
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
  var liveView = {
    url: (doc) => doc.URL,
    visible(el) {
      if (!el.getClientRects().length || el.closest('[hidden],[inert],[aria-hidden="true"]'))
        return false;
      const view = el.ownerDocument.defaultView;
      if (!view) return false;
      for (let parent = el; parent; parent = parent.parentElement) {
        const style = view.getComputedStyle(parent);
        if (style.display === "none" || style.visibility !== "visible" || style.opacity === "0")
          return false;
      }
      return true;
    },
    text: (el) => el.innerText,
    blue(el) {
      const view = el.ownerDocument.defaultView;
      if (!view) return false;
      const color = view.getComputedStyle(el).color;
      return color === "rgb(0, 0, 255)" || color === "rgb(0, 0, 238)";
    }
  };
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

  // web_scripts/src/shared/registration_inquiry.ts
  function registrationKey(url) {
    const keys = url.searchParams.getAll("_flowExecutionKey");
    return keys.length === 1 && keys[0].length <= 256 && /^(?:e\d+s\d+|_c[\w-]+_k[\w-]+)$/.test(keys[0]) ? keys[0] : null;
  }

  // web_scripts/src/connector_balances/table.ts
  var categoryHeader = /^(?:科目区分|単位区分|区分)$/;
  var earnedHeader = /^(?:既修得単位数?|修得済み?単位数|修得単位数)$/;
  var splitHeader = /^(.*?)(?:\((昼間|夜間)\)|(昼間|夜間))$/;
  var unrelated = /^(?:科目名称?|授業科目名?|授業名|講義名|開講番号|授業科目コード|科目コード|授業コード|成績評価|成績評語|成績|合否|評価|評価点|評価区分|評語|得点|点数|素点|GPA|GP|担当教員|登録状況)$/;
  var personal = /^(?:学生情報|個人情報|学生氏名|氏名|学籍番号|在籍番号|学生番号|メールアドレス)$/;
  var emptyMessage = /^(?:0件|(?:該当する)?データ(?:が|は)ありません[。.]?|該当なし)$/;
  var suffixes = ["（昼間）", "（夜間）"];
  function cellText(cell, view) {
    if (!view.visible(cell) || cell.querySelector("table,form,input,textarea,select,button,iframe,script,style,[hidden],[inert],[aria-hidden=true]"))
      return null;
    return normalized(view.text(cell));
  }
  function header(table, view) {
    const label = (c) => {
      var _a, _b;
      return (_b = (_a = cellText(c, view)) == null ? void 0 : _a.replace(/\s/g, "")) != null ? _b : "";
    };
    for (let index = 0; index < Math.min(5, table.rows.length); index++) {
      const row = table.rows[index];
      if (row.cells.length > 32 || !view.visible(row)) continue;
      const cells = Array.from(row.cells);
      const titles = cells.map(label);
      const category = titles.findIndex((t) => categoryHeader.test(t));
      if (titles.some((t) => unrelated.test(t) || personal.test(t))) return void 0;
      if (category < 0) continue;
      const totals = titles.filter((t) => earnedHeader.test(t));
      const split = titles.map((t) => {
        const m = t.match(splitHeader);
        return m && earnedHeader.test(m[1]) ? m[2] || m[3] : void 0;
      });
      if (!totals.length && !split.some(Boolean)) continue;
      if (titles.filter((t) => categoryHeader.test(t)).length !== 1) return null;
      const sub = table.rows[index + 1];
      const group = /^履修単位数?$/.test(titles[1]) ? 2 : 1;
      if (category === 0 && totals.length === 1 && !split.some(Boolean) && earnedHeader.test(titles[group]) && cells[0].rowSpan === 2 && cells[0].colSpan === 1 && cells.slice(1, group + 1).every((c) => c.rowSpan === 1 && c.colSpan === 2) && cells.slice(group + 1).every((c) => c.rowSpan === 2 && c.colSpan === 1) && sub && sub.cells.length === group * 2 && Array.from(sub.cells).every((c) => c.colSpan === 1 && c.rowSpan === 1)) {
        const periods = Array.from(sub.cells).map(label);
        for (let i = 0; i < periods.length; i += 2) {
          if (!/^(昼間\/夜間|夜間\/昼間)$/.test(periods.slice(i, i + 2).join("/"))) return null;
        }
        const day = group * 2 - 1;
        const columns2 = periods[day - 1] === "昼間" ? [day, day + 1] : [day + 1, day];
        return { start: index + 2, width: cells.length + group, category, columns: columns2 };
      }
      if (cells.some((c) => c.colSpan !== 1 || c.rowSpan !== 1)) return null;
      const width = cells.length, start2 = index + 1;
      if (totals.length === 1 && !split.some(Boolean))
        return { start: start2, width, category, titles, columns: [titles.indexOf(totals[0])] };
      if (!totals.length && split.filter(Boolean).length === 2 && split.includes("昼間") && split.includes("夜間"))
        return { start: start2, width, category, titles, columns: [split.indexOf("昼間"), split.indexOf("夜間")] };
      return null;
    }
    return void 0;
  }
  function readTable(doc, view, allowed3) {
    var _a, _b, _c;
    const tables = doc.querySelectorAll("table");
    if (tables.length > 200) throw new Error();
    const totals = [], byPeriod = [];
    let complete = true, empty = false, split;
    let scanned = 0;
    for (const table of Array.from(tables)) {
      if (!view.visible(table) || table.querySelector("table")) continue;
      const h = header(table, view);
      if (h === void 0) continue;
      if (!h) {
        complete = false;
        continue;
      }
      const divided = h.columns.length === 2;
      if (split !== void 0 && split !== divided) complete = false;
      split = divided;
      const rows2 = divided ? byPeriod : totals;
      let found = false;
      for (let index = h.start; index < table.rows.length; index++) {
        const row = table.rows[index];
        if (++scanned > 500) throw new Error();
        if (!view.visible(row)) continue;
        if (row.cells.length === 1 && emptyMessage.test((_a = cellText(row.cells[0], view)) != null ? _a : "")) {
          found = empty = true;
          continue;
        }
        if (row.cells.length !== h.width || Array.from(row.cells).some((c) => c.colSpan !== 1 || c.rowSpan !== 1)) {
          complete = false;
          break;
        }
        const category = cellText(row.cells[h.category], view);
        if (category && categoryHeader.test(category) && ((_b = h.titles) == null ? void 0 : _b.every((title, i) => {
          var _a2;
          return ((_a2 = cellText(row.cells[i], view)) == null ? void 0 : _a2.replace(/\s/g, "")) === title;
        }))) continue;
        if (category && (personal.test(category) || unrelated.test(category) || categoryHeader.test(category))) {
          complete = false;
          break;
        }
        if (!category || !safeText(category) || !allowed3.test(category) || divided && /\((昼間|夜間)\)$/.test(category)) {
          complete = false;
          continue;
        }
        const before = rows2.length;
        for (const [i, col] of h.columns.entries()) {
          const raw = cellText(row.cells[col], view);
          if (raw === "" || raw === "-" || raw === "—" || raw === "―") continue;
          const earned = (_c = raw == null ? void 0 : raw.match(/^(\d{1,3}(?:\.\d{1,2})?)(?:\s*単位)?$/)) == null ? void 0 : _c[1];
          const name = category + (divided ? suffixes[i] : "");
          if (!earned || name.length > 140) {
            complete = false;
            continue;
          }
          rows2.push({ category: name, earned });
          if (rows2.length > 200) throw new Error();
        }
        if (rows2.length === before) complete = false;
        else found = true;
      }
      if (!found) complete = false;
    }
    const rows = byPeriod.length ? byPeriod : totals;
    if (rows.length) return { rows, complete: complete && !empty };
    return empty && complete ? { rows, complete: true, empty: true } : null;
  }

  // web_scripts/src/connector_balances/main.ts
  var host = window;
  var registrationFlow = "RSW0001000-flow";
  var registration = origin + "/campusweb/campussquare.do?_flowId=" + registrationFlow;
  var servletPath = /^\/campusweb\/campussquare\.do(?:;jsessionid=[\w.-]+)?$/;
  var localePattern = /^[a-z]{2}([_-][A-Z]{2})?$/;
  var login = 'input[type="password"],input[name="ninshoCode"]';
  var official = /^\/campusweb\/(?:campusportal|campussquare|campussmart)\.do(?:;jsessionid=[\w.-]+)?$/;
  var expired = new Error();
  var allowed2 = new RegExp(__mbgConfig.categoryPattern);
  function portal(url) {
    return url.origin === origin && !url.username && !url.password && official.test(url.pathname);
  }
  function registrationResponse(url) {
    const p = url.searchParams;
    return portal(url) && servletPath.test(url.pathname) && !url.hash && (p.has("_flowId") || p.has("_flowExecutionKey")) && Array.from(p.keys()).every((k) => /^(?:_flowId|_flowExecutionKey|locale)$/.test(k) && p.getAll(k).length === 1) && (!p.has("_flowId") || p.get("_flowId") === registrationFlow) && (!p.has("_flowExecutionKey") || !!registrationKey(url)) && (!p.has("locale") || localePattern.test(p.get("locale")));
  }
  function displayed(doc, docs, depth = 0) {
    if (!portal(new URL(doc.URL))) return;
    if (docs.length >= 20 || doc.querySelector(login)) throw expired;
    docs.push(doc);
    if (depth >= 4) return;
    for (const frame of Array.from(doc.querySelectorAll("iframe,frame"))) {
      if (liveView.visible(frame) && frame.contentDocument) displayed(frame.contentDocument, docs, depth + 1);
    }
  }
  function menu(docs) {
    for (const doc of docs) {
      for (const link of Array.from(doc.querySelectorAll("a[href]"))) {
        if (normalized(link.textContent).replace(/\s/g, "") !== names.registration) continue;
        try {
          const url = new URL(link.getAttribute("href"), doc.URL);
          const locale = url.searchParams.get("locale");
          url.searchParams.delete("locale");
          if (url.href === registration && locale && localePattern.test(locale))
            return registration + "&locale=" + locale;
        } catch (e) {
        }
      }
    }
    return registration;
  }
  var outputButton = 'input[type="submit"][value="履修科目確認表"]';
  function outputReport(doc, href, view) {
    var _a;
    const key = registrationKey(new URL(href));
    const forms = doc.querySelectorAll('form[name="OutputPdfForm"]');
    if (!key || forms.length !== 1 || doc.querySelectorAll(outputButton).length !== 1) return;
    const form = forms[0];
    const action = form.getAttribute("action");
    if (!action || form.id !== "rishuReferForm" || ((_a = form.getAttribute("method")) == null ? void 0 : _a.toLowerCase()) !== "post" || form.hasAttribute("onsubmit") || form.querySelector("[form],[formaction],[formmethod],[formenctype],[formtarget],[onclick],:disabled,[disabled]") || doc.querySelector('[form="rishuReferForm"]')) return;
    const url = origin + "/campusweb/campussquare.do";
    if (new URL(action, href).href !== url) return;
    const fields = form.querySelectorAll("input,button,textarea,select,object");
    const button = form.querySelector(outputButton);
    if (fields.length !== 3 || !button || button.getAttribute("name") || !view.visible(button)) return;
    const hidden = (name) => {
      var _a2;
      return (_a2 = form.querySelector('input[type="hidden"][name="' + name + '"]')) == null ? void 0 : _a2.getAttribute("value");
    };
    if (hidden("_flowExecutionKey") !== key || hidden("_eventId") !== "outputPdf") return;
    return { url, key };
  }
  function canRequestReport(docs) {
    return docs.every((doc) => {
      if (doc.querySelector(login + ',form#enqueteAnsewerInputForm,#gakuComment,textarea:not([disabled]),input[type="file"],[contenteditable="true"],form[id*="rishu" i],form[name*="rishu" i],a[onclick*="CallDetail("],a[href*="_eventId=add"]')) return false;
      if (new URL(doc.URL).searchParams.get("_flowId") === registrationFlow) return false;
      for (const frame of Array.from(doc.querySelectorAll("iframe,frame"))) {
        if (liveView.visible(frame) && (!frame.contentDocument || !docs.includes(frame.contentDocument))) return false;
      }
      return true;
    });
  }
  function report(doc, href, view, fresh) {
    var _a;
    const urls = /* @__PURE__ */ new Set();
    for (const link of Array.from(doc.querySelectorAll("a[href]"))) {
      if (!view.visible(link)) continue;
      const labels = [
        link.textContent,
        link.getAttribute("title"),
        link.getAttribute("aria-label"),
        ...Array.from(link.querySelectorAll("img[alt]"), (image) => image.getAttribute("alt"))
      ];
      if (!labels.some((text) => normalized(text).replace(/\s/g, "") === names.balances)) continue;
      try {
        const url = new URL(link.getAttribute("href"), href);
        if (url.origin !== origin || url.username || url.password || url.hash) continue;
        const p = url.searchParams;
        const file = /^\/campusweb\/(?:[\w.-]+\/)*[\w.-]+\.pdf$/i.test(url.pathname) && Array.from(p.keys()).every((k) => /^(?:id|reportId|nendo|year|v|version)$/.test(k) && p.getAll(k).length === 1 && /^\d{1,12}$/.test(p.get(k)));
        const servlet = servletPath.test(url.pathname) && ((_a = link.getAttribute("type")) == null ? void 0 : _a.toLowerCase()) === "application/pdf" && Array.from(p.keys()).length === 1 && !!registrationKey(url) && registrationKey(url) === registrationKey(new URL(href));
        if (file || servlet) urls.add(url.href);
      } catch (e) {
      }
    }
    if (fresh && doc.querySelector(outputButton)) {
      return urls.size ? void 0 : outputReport(doc, href, view);
    }
    return urls.size === 1 ? { url: [...urls][0] } : void 0;
  }
  function project(doc, href, view, source = "displayed") {
    if (doc.querySelector(login)) throw expired;
    const headings = doc.querySelectorAll("h1,h2,h3,h4,caption,th:only-child,td:only-child,legend,.title,.pageTitle");
    const hasHeading = (name) => Array.from(headings).some((el) => !el.closest('nav,a,button,[role="menu"]') && !el.querySelector("a,button,th,td") && view.visible(el) && normalized(view.text(el)).replace(/\s/g, "") === name);
    const flow = new URL(href).searchParams.get("_flowId");
    const grades = hasHeading(names.grades) || !!doc.querySelector(
      source === "displayed" ? "form#taniReferListForm + table" : "form#taniReferListForm"
    );
    const marked = hasHeading(names.registration) || Array.from(doc.querySelectorAll('div.tblDivNml a[onclick*="CallDetail"]')).some((el) => view.visible(el) && /^\s*(?:return\s+)?CallDetail\s*\(/.test(el.getAttribute("onclick")));
    const isRegistration = !grades && (!flow || flow === registrationFlow) && (marked || source !== "redirected" && flow === registrationFlow);
    if (!isRegistration && (source !== "displayed" || !grades && !hasHeading(names.balances))) return null;
    const pdf = isRegistration ? report(doc, href, view, source !== "displayed") : void 0;
    const html = readTable(doc, view, allowed2);
    return html || pdf ? { html, pdf } : null;
  }
  async function download(target, pdf, signal, key) {
    var _a;
    const limit = (pdf ? 2 : 4) * 1024 * 1024;
    const response = await fetch(target, __spreadProps(__spreadValues({}, key ? {
      method: "POST",
      headers: { "Content-Type": "application/x-www-form-urlencoded" },
      body: "_flowExecutionKey=" + encodeURIComponent(key) + "&_eventId=outputPdf"
    } : { method: "GET" }), {
      mode: "same-origin",
      credentials: "same-origin",
      cache: "no-store",
      redirect: pdf ? "error" : "follow",
      signal
    }));
    if (response.status === 401 || response.status === 403 || !response.url) throw expired;
    const redirected = response.redirected || response.url !== target;
    if (pdf ? redirected : !registrationResponse(new URL(response.url))) throw expired;
    const type = (_a = response.headers.get("Content-Type")) == null ? void 0 : _a.split(";")[0].trim().toLowerCase();
    if (response.status !== 200 || !response.body || type !== (pdf ? "application/pdf" : "text/html") || Number(response.headers.get("Content-Length")) > limit) throw new Error();
    const reader = response.body.getReader();
    const decoder = new TextDecoder("utf-8", { fatal: true });
    let result = "", length = 0;
    for (; ; ) {
      const { done, value } = await reader.read();
      if (done) break;
      if ((length += value.length) > limit) throw new Error();
      if (pdf) {
        for (let i = 0; i < value.length; i += 16384)
          result += String.fromCharCode(...value.subarray(i, i + 16384));
      } else {
        result += decoder.decode(value, { stream: true });
      }
    }
    if (pdf && !result.startsWith("%PDF-")) throw new Error();
    return { body: pdf ? btoa(result) : result + decoder.decode(), href: response.url, redirected };
  }
  function start() {
    var _a;
    if (window !== window.top || location.origin !== origin || !official.test(location.pathname)) return null;
    (_a = host.__mbgConnectorBalances) == null ? void 0 : _a.cancel();
    const docs = [];
    displayed(document, docs);
    if (!docs.length) return null;
    const allowReport = canRequestReport(docs);
    const sources = docs.map((doc) => project(doc, doc.URL, liveView)).filter((source2) => source2 !== null);
    if (sources.length > 1) return null;
    const { attempt } = __mbgConfig;
    let result = "pending";
    let next;
    let cancelled = false;
    const controller = new AbortController();
    const leave = () => cancel();
    const lifetime = setTimeout(leave, 22e3);
    function cancel(owner) {
      if (cancelled || owner !== void 0 && owner !== attempt) return;
      cancelled = true;
      delete host.__mbgConnectorBalances;
      window.removeEventListener("pagehide", leave);
      clearTimeout(lifetime);
      controller.abort();
    }
    async function request(target, fallback) {
      const pdf = typeof target !== "string";
      const partial = () => (fallback == null ? void 0 : fallback.rows.length) ? JSON.stringify(__spreadProps(__spreadValues({}, fallback), { complete: false })) : null;
      const timeout = setTimeout(() => {
        if (cancelled) return;
        controller.abort();
        result = partial();
      }, 8e3);
      try {
        if (pdf && target.key && (!allowReport || !canRequestReport(docs))) {
          result = partial();
          return;
        }
        const { body, href, redirected } = await download(
          pdf ? target.url : target,
          pdf,
          controller.signal,
          pdf ? target.key : void 0
        );
        if (controller.signal.aborted) return;
        if (pdf) {
          result = JSON.stringify({ balancePdf: body, html: fallback });
        } else {
          const doc = document.implementation.createHTMLDocument("");
          doc.documentElement.innerHTML = body;
          const source2 = project(doc, href, staticView(href), redirected ? "redirected" : "direct");
          if (source2 == null ? void 0 : source2.pdf) {
            const report2 = source2.pdf;
            next = () => void request(report2, source2.html);
          } else result = (source2 == null ? void 0 : source2.html) ? JSON.stringify(source2.html) : null;
        }
      } catch (error) {
        if (!controller.signal.aborted) result = error === expired ? null : partial();
      } finally {
        clearTimeout(timeout);
      }
    }
    window.addEventListener("pagehide", leave, { once: true });
    host.__mbgConnectorBalances = {
      take(owner) {
        if (cancelled || owner !== attempt) return null;
        const resume = next;
        next = void 0;
        resume == null ? void 0 : resume();
        if (result !== "pending") cancel();
        return result;
      },
      cancel
    };
    const source = sources[0];
    if (source == null ? void 0 : source.pdf) void request(source.pdf, source.html);
    else if (source == null ? void 0 : source.html) {
      cancel();
      return JSON.stringify(source.html);
    } else void request(menu(docs));
    return result;
  }
  try {
    __mbgEntryResult = start();
  } catch (e) {
    __mbgEntryResult = null;
  }
})();
var __mbgEntryResult;
return __mbgEntryResult;
})(''';
const String _gakujoConnectorBalancesJsSuffix = r''')
''';
