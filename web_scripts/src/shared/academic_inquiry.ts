// Table extraction shared by the displayed-page capture and the background
// fetch. Only the way a document is observed differs between them: a live
// document is read through layout and computed style, a parsed document
// only through its markup.

export type Table = { heading: string; rows: string[][] };
type Meeting = {code: string; title: string; status: string; day: number; period: number};
export type TimetableSnapshot = {year: string; semester: "first" | "second"; meetings: Meeting[]};

export type View = {
  /** The page address; a parsed document does not carry its own. */
  url(doc: Document): string;
  visible(el: Element): boolean;
  /** Rendered text, before normalization. */
  text(el: Element): string;
  /** Whether the timetable entry is shown in the manual's blue. */
  blue(el: Element): boolean;
};

export const origin = "https://gakujo.iess.niigata-u.ac.jp";
export const names = {
  grades: "単位修得状況照会",
  registration: "履修登録・登録状況照会",
  balances: "履修科目確認表",
};
const rejected = "不許可となった科目";
const codePattern = /^(\d{3}[A-Z][A-Z0-9]{4,5})(?:\s*\(T[\d,\s～~-]+\))?$/;
const columns: Record<string, string> = {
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
  開講年度: "年度",
  修得年度: "年度",
  履修年度: "年度",
  年度: "年度",
  学期: "学期",
  履修学期: "学期",
  修得学期: "学期",
  ターム: "学期",
  許可状況: "登録状況",
  登録状況: "登録状況",
  履修状況: "登録状況",
  申請状況: "登録状況",
};
const allowed = ["開講番号", "科目名", "単位数", "登録状況", "年度"];

export function normalized(value: string | null | undefined) {
  return (value || "").normalize("NFKC").replace(/\s+/g, " ").trim();
}
export function safeText(value: string) {
  return value.length <= 140 &&
    !/https?:|[@<>]|学籍番号|在籍番号|学生番号|氏名|メールアドレス|電話番号|\b\d{2}[A-Za-z]\d{4}[A-Za-z]\b|\d{7,}/i.test(
      value,
    )
    ? value
    : "";
}
function academicValue(header: string, value: string) {
  switch (header) {
    case "開講番号":
      return value.match(codePattern)?.[1] || "";
    case "年度":
      return value.match(/^((?:19|20)\d\d)(?:年度)?$/)?.[1] || "";
    case "単位数":
      return (
        value
          .match(/^([*]?\s*\d{1,3}(?:\.\d{1,2})?)(?:\s*単位)?$/)?.[1]
          .replace(/\s/g, "") || ""
      );
    case "登録状況":
      return /^(申請中|許可|不許可|要確認|許可済|履修許可)$/.test(value)
        ? value
        : "要確認";
    default:
      return safeText(value);
  }
}

/** The displayed page, observed through layout and computed style. */
export const liveView: View = {
  url: (doc) => doc.URL,
  visible(el) {
    if (
      !el.getClientRects().length ||
      el.closest('[hidden],[inert],[aria-hidden="true"]')
    )
      return false;
    const view = el.ownerDocument.defaultView;
    if (!view) return false;
    for (let parent: Element | null = el; parent; parent = parent.parentElement) {
      const style = view.getComputedStyle(parent);
      if (
        style.display === "none" ||
        style.visibility !== "visible" ||
        style.opacity === "0"
      )
        return false;
    }
    return true;
  },
  text: (el) => (el as HTMLElement).innerText,
  blue(el) {
    const view = el.ownerDocument.defaultView;
    if (!view) return false;
    const color = view.getComputedStyle(el).color;
    return color === "rgb(0, 0, 255)" || color === "rgb(0, 0, 238)";
  },
};

function inlineStyle(el: Element) {
  return (el as HTMLElement).style as CSSStyleDeclaration | undefined;
}
function staticallyHidden(el: Element) {
  if (/^(SCRIPT|STYLE|TEMPLATE|NOSCRIPT)$/.test(el.tagName)) return true;
  const style = inlineStyle(el);
  return (
    !!style &&
    (style.display === "none" ||
      style.visibility === "hidden" ||
      style.visibility === "collapse" ||
      style.opacity === "0")
  );
}
const blockTags =
  /^(ADDRESS|ARTICLE|ASIDE|BLOCKQUOTE|CAPTION|DD|DIV|DL|DT|FIELDSET|FIGCAPTION|FIGURE|FOOTER|FORM|H[1-6]|HEADER|HR|LEGEND|LI|MAIN|NAV|OL|P|PRE|SECTION|TABLE|TBODY|TD|TFOOT|TH|THEAD|TR|UL)$/;
function staticText(node: Node): string {
  if (node.nodeType === 3) return node.textContent || "";
  if (node.nodeType !== 1) return "";
  const el = node as Element;
  if (staticallyHidden(el)) return "";
  if (el.tagName === "BR") return "\n";
  let text = "";
  for (const child of Array.from(el.childNodes)) text += staticText(child);
  const style = inlineStyle(el);
  const isBlock =
    blockTags.test(el.tagName) ||
    (!!style &&
      /^(block|flex|grid|list-item|table|table-row)$/.test(style.display));
  return isBlock ? "\n" + text + "\n" : text;
}
const blueColor = /^(blue|#00f|#0000ff|#0000ee|rgb\(0,0,(255|238)\))$/;
function explicitColor(el: Element) {
  const style = inlineStyle(el);
  if (style && style.color) return style.color;
  return el.tagName === "FONT" ? el.getAttribute("color") || "" : "";
}

/** A fetched page, observed only through its markup. */
export function staticView(href: string): View {
  return {
    url: () => href,
    visible(el) {
      if (el.closest('[hidden],[inert],[aria-hidden="true"]')) return false;
      for (let parent: Element | null = el; parent; parent = parent.parentElement)
        if (staticallyHidden(parent)) return false;
      return true;
    },
    text(el) {
      // Mirror innerText: a hidden descendant contributes nothing and a
      // line break or block boundary separates words.
      let text = "";
      for (const child of Array.from(el.childNodes)) text += staticText(child);
      return text;
    },
    blue(el) {
      // Without explicit markup on the entry itself there is no evidence of permission.
      for (
        let parent: Element | null = el;
        parent && !/^(TD|TH|TR|TABLE|BODY|HTML)$/.test(parent.tagName);
        parent = parent.parentElement
      ) {
        const color = explicitColor(parent);
        if (color) return blueColor.test(color.toLowerCase().replace(/\s/g, ""));
      }
      return false;
    },
  };
}

export function registrationLinks(doc: Document) {
  return Array.from(doc.querySelectorAll<HTMLAnchorElement>('table a[onclick*="CallDetail"]'))
    .filter(link => /\bCallDetail\s*\(/.test(link.getAttribute("onclick")!));
}

export function pendingMark(node: Node | null, view: View) {
  if (!node) return false;
  const text = node.nodeType === 1 && view.visible(node as Element)
    ? view.text(node as Element) : node.nodeType === 3 ? node.textContent : "";
  return normalized(text) === "?";
}

export function registrationScope(text: string) {
  const m = /^(?:((?:19|20)\d{2})年度)?第?([12一二])学期$/.exec(text.replace(/\s/g, ""));
  if (m) return { year: m[1], semester: m[2] === "1" || m[2] === "一" ? "first" : "second" } as const;
}

export function extractor(view: View, onSkippedRegistration?: () => void) {
  const visible = (el: Element) => view.visible(el);
  function leaf(el: Element | null) {
    if (
      !el ||
      el.querySelector(
        'table,form,input,textarea,select,iframe,script,style,[hidden],[aria-hidden="true"]',
      )
    )
      return "";
    return normalized(view.text(el));
  }
  function label(el: Element | null) {
    return leaf(el).replace(/\s/g, "");
  }
  function header(table: HTMLTableElement) {
    for (const row of Array.from(table.rows).slice(0, 5)) {
      const cells = Array.from(row.cells);
      const labels = cells.map((c) => columns[label(c)] || "");
      const has = (s: string) => labels.includes(s);
      const match = has("開講番号") &&
        (has("登録状況") || (has("科目名") && isRejected(table, row)));
      if (!match) continue;
      // Positional projection is valid only in a rectangular, single-header table.
      if (cells.some((c) => c.rowSpan !== 1)) {
        if (visible(row)) onSkippedRegistration?.();
        continue;
      }
      return { row, labels };
    }
    return null;
  }
  function isRejected(table: HTMLTableElement, headerRow: HTMLTableRowElement) {
    if (
      label(table.caption) === rejected ||
      label(table.previousElementSibling) === rejected
    )
      return true;
    return Array.from(table.rows)
      .slice(0, headerRow.rowIndex)
      .some((row) => row.cells.length === 1 && label(row.cells[0]) === rejected);
  }
  function tableData(table: HTMLTableElement): Table | null {
    if (!visible(table)) return null;
    const h = header(table);
    if (!h) return null;
    const denied = isRejected(table, h.row);
    const projection = h.labels
      .map((name, i) => ({ name, i }))
      .filter((c) => allowed.includes(c.name));
    if (new Set(projection.map((c) => c.name)).size !== projection.length) {
      onSkippedRegistration?.();
      return null;
    }
    // Report gaps at the point of rejection, before empty tables disappear.
    // Ignore repeated headers, blank separators and notes. Even a title alone
    // in a denied row can signal a missing course number.
    const skipped = (cells: HTMLTableCellElement[]) => {
      if (!onSkippedRegistration) return;
      const values = cells.map(c => visible(c) ? normalized(view.text(c)) : "");
      if (!values.some(Boolean)) return;
      const note = (cells.length === 1 && !denied) || /^(?:※|(?:注|注記|注意|備考)(?:$|:))/.test(values[0]);
      if (note && !values.some(v => codePattern.test(v.replace(/^\?\s*/, "")))) return;
      onSkippedRegistration();
    };
    const headers = projection.map((c) => c.name);
    const rows = [headers];
    const reportGap = onSkippedRegistration;
    const term = reportGap && h.labels.includes("学期") ? registrationTerm(table.ownerDocument) : undefined;
    for (const row of Array.from(table.rows).slice(h.row.rowIndex + 1)) {
      const cells = Array.from(row.cells);
      // Some layouts reuse the same physical table for a second section.
      // Its positions cease to be evidence of the academic column meanings.
      if (
        cells.some((c) =>
          /^(学生情報|個人情報|氏名|学生氏名|学籍番号|在籍番号|学生番号|メールアドレス)$/.test(
            label(c),
          ),
        )
      )
        break;
      if (!visible(row)) continue;
      if (reportGap) {
        const labels = cells.map(c => columns[label(c)] || "");
        if (labels.includes("開講番号") || (cells.length === 1 && label(cells[0]) === rejected)) {
          if (cells.length === h.labels.length && cells.every((c, i) => label(c) === label(h.row.cells[i]))) continue;
          // A new section may reorder the columns or describe rejected courses.
          reportGap();
          break;
        }
      }
      if (
        cells.length !== h.labels.length ||
        cells.some(
          (c, i) => c.colSpan !== h.row.cells[i].colSpan || c.rowSpan !== 1,
        )
      ) {
        skipped(cells);
        continue;
      }
      const vals = projection.map(({ name, i }) => {
        const cell = cells[i];
        return visible(cell) ? academicValue(name, leaf(cell)) : "";
      });
      const get = (k: string) => vals[headers.indexOf(k)];
      if (reportGap && get("開講番号")) {
        const year = cells[h.labels.indexOf("年度")];
        const scope = term && registrationScope(label(cells[h.labels.indexOf("学期")]));
        if ((year && year.textContent?.trim() && !get("年度")) ||
            (scope && (scope.semester !== term?.semester || (scope.year && scope.year !== term.year)))) {
          reportGap();
          continue;
        }
      }
      if (!get("開講番号")) {
        skipped(cells);
        continue;
      }
      rows.push(vals);
    }
    return rows.length > 1
      ? { heading: denied ? rejected : names.registration, rows }
      : null;
  }

  // The university's 履修科目の登録 manual, p.9, identifies undecided
  // entries by the red question mark and permitted entries by a blue number.
  // Timetable CELL backgrounds describe term length, never permission.
  function registrationMeetings(doc: Document) {
    const meetings: (Meeting & {year: string})[] = [];
    for (const link of registrationLinks(doc)) {
      if (!visible(link)) continue;
      const args = (link.getAttribute("onclick") || "").match(
        /\bCallDetail\s*\(\s*'(\d{4})'\s*,\s*'[A-Za-z0-9]+'\s*,\s*'(\d{3}[A-Z][A-Z0-9]{4,5})'\s*,\s*'([1-7])'\s*,\s*'([1-7])'\s*\)/,
      );
      if (!args) continue;
      let shown = leaf(link);
      if (!shown.startsWith("?") && pendingMark(link.previousSibling, view)) shown = "?" + shown;
      const displayed = shown.replace(/^\?\s*/, "").match(codePattern);
      if (!displayed || displayed[1] !== args[2]) {
        onSkippedRegistration?.();
        continue;
      }
      const blue = view.blue(link.querySelector("font,span") || link);
      const status = shown.startsWith("?")
        ? blue
          ? "要確認"
          : "申請中"
        : blue
          ? "許可"
          : "要確認";
      // Read only the course-name segment of the documented "title NBSP room NBSP credits" line.
      const br = link.nextElementSibling;
      const next = br?.nextSibling;
      const parts =
        br?.tagName === "BR" && next?.nodeType === 3
          ? (next.textContent || "").split("\u00a0")
          : [];
      const title =
        parts.length >= 3
          ? safeText(normalized(parts[0]).replace(/[◆◇]+$/, ""))
          : "";
      meetings.push({year:args[1], code:args[2], title, status, day:Number(args[3]), period:Number(args[4])});
    }
    return meetings;
  }

  function timetable(doc: Document): Table | null {
    const rows = [["年度", "開講番号", "科目名", "登録状況"]];
    const seen = new Set<string>();
    for (const {year, code, title, status} of registrationMeetings(doc)) {
      const row = [year, code, title, status];
      const key = JSON.stringify(row);
      if (!seen.has(key)) {
        seen.add(key);
        rows.push(row);
      }
    }
    return rows.length > 1 ? { heading: names.registration, rows } : null;
  }

  function registrationTerm(doc: Document) {
    const scopes = new Map<string, Pick<TimetableSnapshot, "year" | "semester">>();
    for (const cell of Array.from(doc.querySelectorAll("th,td"))) {
      if (label(cell) !== "年度・学期" || !visible(cell)) continue;
      const value = cell.nextElementSibling;
      if (!value || !visible(value)) continue;
      const scope = registrationScope(label(value));
      if (scope?.year) scopes.set(scope.year + scope.semester, scope);
    }
    return scopes.size === 1 ? scopes.values().next().value : undefined;
  }

  function timetableSnapshot(doc: Document): TimetableSnapshot | null {
    const term = registrationTerm(doc);
    if (!term) return null;
    const slots = new Map<string, Meeting>();
    const conflicts = new Set<string>();
    for (const {year, ...meeting} of registrationMeetings(doc)) {
      // Only the connector can explicitly flag a partial result. Other
      // callers still need the entire snapshot to be unambiguous.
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
    return slots.size ? {...term, meetings:[...slots.values()]} : null;
  }
  function academicTables(doc: Document) {
    return Array.from(doc.querySelectorAll("table")).filter(
      (table) => visible(table) && (header(table) ||
        Array.from(table.querySelectorAll('a[onclick*="CallDetail("]')).some(
          (a) => a.closest("table") === table,
        )),
    );
  }
  function registrationTables(doc: Document, current: HTMLTableElement[]) {
    const tables = current.map(tableData).filter((t): t is Table => !!t);
    const grid = timetable(doc);
    if (grid) tables.unshift(grid);
    if (!withinBounds(tables)) return [];
    // Scope denied rows to the official selected year when explicitly shown.
    const year = registrationTerm(doc)?.year;
    if (!year) return tables;
    return tables.map(({ heading, rows }) => {
      if (rows[0].includes("年度")) return { heading, rows };
      return { heading, rows: [["年度", ...rows[0]], ...rows.slice(1).map(row => [year, ...row])] };
    });
  }
  return { visible, academicTables, registrationTables, registrationTerm, timetableSnapshot };
}

export function withinBounds(tables: Table[]) {
  return (
    tables.length > 0 &&
    tables.length <= 50 &&
    tables.reduce((n, t) => n + t.rows.length, 0) <= 6000
  );
}
