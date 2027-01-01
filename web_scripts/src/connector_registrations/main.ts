import { registrationKey } from "../shared/registration_inquiry.js";
import {
  extractor, names, normalized, origin, pendingMark, registrationLinks, registrationScope,
  safeText, staticView, withinBounds,
  type Table, type TimetableSnapshot, type View,
} from "../course_planner/extract.js";

declare const __mbgConfig: { attempt: string; schedule?: boolean };
type Term = Pick<TimetableSnapshot, "year" | "semester">;
type Row = { courseCode: string; title: string; status: string; credits?: string; year?: string };
type Semester = { semester: 1 | 2; meetings: { day: number; period: number }[] };
type Schedule = Map<Row, Semester[]>;
type Bridge = { take(owner: string): string | null; cancel(owner?: string): void };
const host = window as Window & { __mbgConnectorRegistrations?: Bridge };
const login = 'input[type="password"],input[name="ninshoCode"]';
const expired = new Error("session");
const root = origin + "/campusweb/campussquare.do?_flowId=RSW0001000-flow";
const maxBytes = 4 * 1024 * 1024;
const maxRows = 500;
const unsafeTitle = /[\x00-\x1f\x7f]|担当教員|教員名|担当者|アカウント|\/\/|(?:^|\s)\/|[?&]\w+=|gakujo\.|campusweb|\.do\b|_flow|_eventId|javascript:|mailto:/i;

function inquiryServlet(url: URL) {
  return url.origin === origin && !url.username && !url.password &&
    /^\/campusweb\/campussquare\.do(?:;jsessionid=[\w.-]+)?$/.test(url.pathname);
}

// Only the other semester of the displayed year. Never pass through arbitrary
// menu URLs, form actions or Spring events, even on the portal origin.
function otherSemester(doc: Document, href: string, term: Term) {
  const source = new URL(href);
  const current = registrationKey(source);
  const choices = new Set<string>();
  if (source.searchParams.has("_flowExecutionKey") && !current) return null;
  for (const link of Array.from(doc.querySelectorAll("a[href]"))) {
    let url: URL;
    try {
      url = new URL(link.getAttribute("href")!, href);
    } catch {
      continue;
    }
    const p = url.searchParams;
    const key = registrationKey(url);
    if (!inquiryServlet(url) || url.hash ||
        !Array.from(p.keys()).every(k =>
          /^(_flowId|_flowExecutionKey|_eventId|gakkiKbnCode|nendo|locale)$/.test(k) && p.getAll(k).length === 1) ||
        (!p.has("_flowExecutionKey") && !p.has("_flowId")) ||
        (p.has("_flowId") && p.get("_flowId") !== "RSW0001000-flow") ||
        (p.has("_flowExecutionKey") && (!key || (current ? key !== current : !/^e\d+s\d+$/.test(key)))) ||
        (p.has("nendo") && p.get("nendo") !== term.year) ||
        (p.has("locale") && !/^[a-z]{2}([_-][A-Z]{2})?$/.test(p.get("locale")!)) ||
        p.get("_eventId") !== "search" ||
        p.get("gakkiKbnCode") !== (term.semester === "first" ? "2" : "1")) continue;
    choices.add(url.href);
  }
  return choices.size === 1 ? choices.values().next().value : null;
}

async function load(target: string, signal: AbortSignal) {
  // Starting a Spring flow can redirect to its execution key. Keep every
  // hop same-origin and check the final servlet before reading any markup.
  const response = await fetch(target, {
    method: "GET", credentials: "same-origin", mode: "same-origin",
    cache: "no-store", redirect: "follow", signal,
  });
  if (response.status === 401 || response.status === 403 || !response.url) throw expired;
  const url = new URL(response.url);
  if (!inquiryServlet(url) ||
      url.searchParams.getAll("_flowId").some(id => id !== "RSW0001000-flow") ||
      url.searchParams.getAll("_eventId").some(event => event !== "search")) throw expired;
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
  // No browsing context: even image and frame URLs in the markup stay inert.
  const doc = document.implementation.createHTMLDocument("");
  doc.documentElement.innerHTML = html + decoder.decode();
  if (doc.querySelector(login)) throw expired;
  return { doc, href: url.href };
}

const displayedCode = /^\??\s*(\d{3}[A-Z][A-Z0-9]{4,5})(?:\s*\(T[\d,\s～~-]+\))?$/;

function sibling(el: Element, side: "previousSibling" | "nextSibling") {
  let node = el[side];
  while (node && (node.nodeType === 8 || (node.nodeType === 3 && !normalized(node.textContent))))
    node = node[side];
  return node;
}

// The portal stylesheet renders these plain course links in blue. The detached
// HTML has no computed styles, so require both the legend and the entry shape.
function hasRegistrationLegend(doc: Document, view: View) {
  let found = false;
  for (const row of Array.from(doc.querySelectorAll("tr"))) {
    if (row.querySelector("a,table,form,button,input,textarea,select,[hidden],[inert],[aria-hidden=true]") ||
        !view.visible(row)) continue;
    const label = normalized(view.text(row)).replace(/\s/g, "");
    if (!label.startsWith("開講番号文字色")) continue;
    if (label !== "開講番号文字色青字:履修が許可された科目赤字:履修許可情報が未入力の科目") return false;
    found = true;
  }
  return found;
}

function standardNumber(link: Element, shown: string) {
  const term = /^\d{3}[A-Z][A-Z0-9]{4,5}\s*\(T[1-4](,\s*[1-4])?\)$/.exec(shown);
  if (!term || !link.matches('a[href="#"][onclick]') || link.attributes.length !== 2 || link.childElementCount ||
      link.parentElement?.tagName !== "DIV" ||
      link.parentElement.className !== (term[1] ? "tblDivSem" : "tblDivNml")) return false;
  const prev = sibling(link, "previousSibling");
  if ((prev && prev.nodeName !== "BR") || sibling(link, "nextSibling")?.nodeName !== "BR") return false;
  for (let parent: HTMLElement | null = link.parentElement; parent; parent = parent.parentElement) {
    if (parent.style?.color || parent.matches("font[color]")) return false;
  }
  return true;
}

// An unrelated colored span (e.g. the term suffix) cannot confirm the number.
function numberElement(link: Element, code: string, view: View) {
  return [link, ...Array.from(link.querySelectorAll("font,span"))].find(part =>
    view.visible(part) && Array.from(part.childNodes).some(node =>
      node.nodeType === 3 && normalized(node.textContent).includes(code)));
}

// Use the same evidence for the shared weekly reader and for unplaced courses.
function registrationView(view: View, legendYear?: string): View {
  return {
    ...view,
    text(el) {
      const text = view.text(el);
      if (!el.matches('a[onclick*="CallDetail"]')) return text;
      const shown = normalized(text);
      // The shared reader already handles a marker immediately before the link.
      if (shown.startsWith("?") || pendingMark(el.previousSibling, view)) return text;
      const prev = sibling(el, "previousSibling");
      if (prev !== el.previousSibling && pendingMark(prev, view)) return "?" + text;
      // The legend calls red numbers undecided. Expose the same pending mark
      // as the manual's question mark, never a rejection.
      const code = shown.match(displayedCode)?.[1];
      if (legendYear && code?.startsWith(legendYear.slice(-2))) {
        const part = numberElement(el, code, view) as HTMLElement | undefined;
        const color = part?.style.color || (part?.tagName === "FONT" && part.getAttribute("color"));
        if (color && /^(red|#f00|#ff0000|rgb\(255,0,0\))$/i.test(color.replace(/\s/g, ""))) return "?" + text;
      }
      return text;
    },
    blue(el) {
      const link = el.closest("a");
      if (!link) return false;
      const shown = normalized(view.text(link));
      const code = shown.match(displayedCode)?.[1];
      if (!code) return false;
      if (legendYear && code.startsWith(legendYear.slice(-2)) && standardNumber(link, shown)) return true;
      const part = numberElement(link, code, view);
      return !!part && view.blue(part);
    },
  };
}

// An empty string remembers a conflict so a later repeat cannot restore it.
function mergeCredits(a?: string, b?: string) {
  if (a === undefined) return b;
  if (b === undefined) return a;
  return a && b && Number(a) === Number(b) ? a : "";
}

function gridDays(table: HTMLTableElement) {
  const header = table.rows[0];
  if (!header) return;
  const days = Array.from(header.cells).slice(1).map(c => normalized(c.textContent).replace(/曜日$/, ""));
  if (/^月火水木金土日?$/.test(days.join("")) && days.every(d => d.length === 1)) return days;
}

// CampusSquare can separate the number from 限 with whitespace. normalized()
// folds full-width digits and collapses spaces before either grid check.
const periodLabel = /^([1-7]) ?限$/;

// Only compare column positions on a rectangular weekday grid. A conflicting
// detail link is still a registration, but cannot establish a weekly slot.
function conflictsWithGrid(link: Element, day: string, period: string) {
  const row = link.closest("tr"), table = link.closest("table");
  if (!row || !table) return false;
  const printed = normalized(row.cells[0]?.textContent).match(periodLabel);
  if (printed && printed[1] !== period) return true;
  const days = gridDays(table);
  if (!days || row.cells.length !== days.length + 1 ||
      Array.from(row.cells).some(c => c.colSpan !== 1 || c.rowSpan !== 1)) return false;
  const column = Array.from(row.cells).findIndex(cell => cell.contains(link));
  return column > 0 && column !== Number(day);
}

// The planner omits units and skips CallDetail links without a weekly slot.
// Both readers must flag those gaps, even when no schedule was requested.
// Keep the course only when the printed code and the link agree.
function timetableDetails(doc: Document, view: View) {
  const units = new Map<string, string>();
  const unplaced: Table = { heading: names.registration, rows: [["年度", "開講番号", "科目名", "登録状況"]] };
  const nonWeekly = new Set<Element>();
  let complete = true;
  for (const a of registrationLinks(doc)) {
    if (!view.visible(a)) continue;
    const br = a.nextElementSibling;
    const shown = normalized(view.text(a));
    const code = shown.match(displayedCode)?.[1];
    const parts = br?.tagName === "BR" && br.nextSibling?.nodeType === 3
      ? br.nextSibling.textContent?.split("\u00a0") : undefined;
    const title = normalized(parts?.[0]).replace(/[◆◇]+$/, "").trim();
    const args = a.getAttribute("onclick")?.match(
      /\bCallDetail\s*\(\s*'(\d{4})'\s*,\s*'[A-Za-z0-9]+'\s*,\s*'(\d{3}[A-Z][A-Z0-9]{4,5})'(?:\s*,\s*'([^']*)'(?:\s*,\s*'([^']*)')?)?\s*\)/,
    );
    if (!args || !code || args[2] !== code) {
      complete = false;
      continue;
    }
    if (!code.startsWith(args[1].slice(-2))) complete = false;
    const special = /^(?:HT|集中(?:講義|科目)?)$/;
    if (!/^[1-7]$/.test(args[3]) || !/^[1-7]$/.test(args[4])) {
      complete = false;
      if (parts?.length === 3 && safeText(title)) {
        const pending = shown.startsWith("?") || pendingMark(a.previousSibling, view);
        const blue = view.blue(a);
        const status = pending === blue ? "要確認" : pending ? "申請中" : "許可";
        unplaced.rows.push([args[1], code, title, status]);
      }
    } else if (special.test(normalized(a.closest("tr")?.cells[0]?.textContent)) ||
               special.test(normalized(a.closest("table")?.caption?.textContent)) ||
               conflictsWithGrid(a, args[3], args[4])) {
      nonWeekly.add(a);
      complete = false;
    }
    if (parts?.length !== 3) continue;
    const count = normalized(parts[2]).match(/^(\d{1,3}(?:\.\d{1,2})?)\s*単位$/)?.[1];
    if (!count) continue;
    const key = args[1] + "/" + code + "/" + title;
    units.set(key, mergeCredits(units.get(key), count)!);
  }
  return { units, unplaced, nonWeekly, complete };
}

function weeklySlots(doc: Document, view: View, nonWeekly: Set<Element>, reportGap: () => void) {
  const read = extractor({ ...view, visible: el => !nonWeekly.has(el) && view.visible(el) }, reportGap);
  const slots = new Map<string, Semester["meetings"]>();
  for (const { code, title, day, period } of read.timetableSnapshot(doc)?.meetings ?? []) {
    const key = code + "/" + title.trim();
    const meetings = slots.get(key) ?? [];
    meetings.push({ day, period });
    slots.set(key, meetings);
  }
  return slots;
}

function readableGrid(table: HTMLTableElement) {
  const periods = Array.from(table.rows).slice(1);
  return periods.length > 0 && periods.every(row => {
    const label = normalized(row.cells[0]?.textContent);
    return row.cells.length === table.rows[0].cells.length && (label === "HT" || periodLabel.test(label)) &&
      Array.from(row.cells).slice(1).every(c => /^(?:追加)?$/.test(normalized(c.textContent)) ||
        c.querySelector('a[onclick*="CallDetail"]'));
  });
}

function individualGrades(table: HTMLTableElement) {
  for (const row of Array.from(table.rows).slice(0, 5)) {
    const labels = Array.from(row.cells, c => normalized(c.textContent).replace(/\s/g, ""));
    if (labels.some(t => /^(?:開講番号|科目コード|授業コード|科目名|授業科目名?|授業名|講義名)$/.test(t)))
      return labels.some(t => /^(?:成績|成績評価|成績評語|評価|評価点|合否|評語|得点|素点|GPA|GP)$/.test(t));
  }
  return false;
}

function otherTerm(table: HTMLTableElement, term: Term) {
  const panel = table.closest('[role="tabpanel"]');
  const id = panel?.getAttribute("aria-labelledby");
  const labels = [table.caption?.textContent, panel?.getAttribute("aria-label"),
    id && table.ownerDocument.getElementById(id)?.textContent];
  return labels.some(text => {
    const scope = registrationScope(normalized(text));
    return scope && (scope.semester !== term.semester || (scope.year && scope.year !== term.year));
  });
}

// An unreadable table, a login page or the term label alone is not a zero.
function explicitlyEmpty(doc: Document, tables: HTMLTableElement[], visible: (el: Element) => boolean) {
  if (doc.querySelector('a[onclick*="CallDetail"]')) return false;
  const grids = Array.from(doc.querySelectorAll("table")).filter(t => visible(t) && gridDays(t));
  if (!grids.every(readableGrid)) return false;
  if (tables.length) return tables.every(table =>
    table.rows.length === 1 && /科目名|授業名|講義名/.test(normalized(table.rows[0].textContent)) &&
    /許可状況|登録状況|履修状況|申請状況/.test(normalized(table.rows[0].textContent)));
  const heading = Array.from(doc.querySelectorAll("h1,h2,h3,h4,.title,.pageTitle")).some(
    el => visible(el) && normalized(el.textContent) === names.registration);
  if (!heading) return false;
  if (grids.length) return true;
  return Array.from(doc.querySelectorAll("p,div,td")).some(el =>
    visible(el) && !el.childElementCount &&
    /^(?:履修登録科目|履修科目|登録科目|登録された科目|履修登録された科目)(?:は|が)ありません[。.]?$/.test(normalized(el.textContent)));
}

function project(doc: Document, href: string, rows: Map<string, Row>, schedule?: Schedule, previous?: Term) {
  const base = staticView(href);
  const term = extractor(base).registrationTerm(doc);
  if (previous && (!term || term.year !== previous.year || term.semester === previous.semester))
    throw new Error();
  let complete = !!term;
  // A page may show more than one semester or a separate individual-grade
  // table. Keep both the row projection and the weekly reader in the same scope.
  const excluded = new Set<HTMLTableElement>();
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
  const scoped = { ...base, visible: (el: Element) => base.visible(el) && !excluded.has(el.closest("table")!) };
  const view = registrationView(scoped, term && hasRegistrationLegend(doc, scoped) ? term.year : undefined);
  const { units, unplaced, nonWeekly, complete: allPlaced } = timetableDetails(doc, view);
  complete &&= allPlaced;
  const reportGap = () => { complete = false; };
  const read = extractor(view, reportGap);
  const tables = read.academicTables(doc, "registration");
  const packet = read.packet(doc, "registration", tables);
  const projected = packet?.tables ?? [];
  if (unplaced.rows.length > 1) {
    projected.push(unplaced);
    if (!withinBounds(projected)) throw new Error();
  }
  if (!projected.length && !(term && explicitlyEmpty(doc, tables, read.visible))) throw new Error();
  const deniedThisTerm = new Map<Row, boolean>();
  let valid = 0;
  for (const { heading, rows: [headers, ...data] } of projected) {
    for (const cells of data) {
      const field = (key: string) => cells[headers.indexOf(key)] || "";
      const courseCode = field("開講番号");
      const title = field("科目名").trim();
      const year = field("年度") || term?.year;
      if (!title || unsafeTitle.test(title) || (term && year !== term.year)) {
        complete = false;
        continue;
      }
      const credits = mergeCredits(field("単位数").replace(/^\*/, "") || undefined,
        units.get(year + "/" + courseCode + "/" + title));
      const printed = field("登録状況");
      const status = heading === "不許可となった科目"
        ? (!printed || printed === "不許可" ? "不許可" : "要確認")
        : printed === "許可済" || printed === "履修許可" ? "許可" : printed || "要確認";
      const denied = status === "不許可" || heading === "不許可となった科目";
      // Weekly meetings and the rejected section can repeat across tabs.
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
        row = { courseCode, title, status, credits, ...(year && { year }) };
        rows.set(key, row);
      }
      if (row.credits === "") complete = false;
      const prior = deniedThisTerm.get(row);
      if (prior !== undefined && prior !== denied) complete = false;
      deniedThisTerm.set(row, denied || !!prior);
      valid++;
    }
  }
  if ((projected.length && !valid) || rows.size > maxRows) throw new Error();
  if (schedule && term) {
    const slots = weeklySlots(doc, view, nonWeekly, reportGap);
    for (const [row, denied] of deniedThisTerm) {
      const meetings = denied ? [] : slots.get(row.courseCode + "/" + row.title) ?? [];
      if (!denied && !meetings.length) complete = false;
      const terms = schedule.get(row) ?? [];
      if (term.semester === "first") terms.unshift({ semester: 1, meetings });
      else terms.push({ semester: 2, meetings });
      schedule.set(row, terms);
    }
  }
  return { term, complete };
}

function start() {
  if (window !== window.top || location.origin !== origin ||
      !location.pathname.startsWith("/campusweb/") || document.querySelector(login)) return null;
  host.__mbgConnectorRegistrations?.cancel();
  const { attempt } = __mbgConfig;
  const rows = new Map<string, Row>();
  const schedule: Schedule | undefined = __mbgConfig.schedule === true ? new Map() : undefined;
  const controller = new AbortController();
  let result: string | null = "pending";
  let next: (() => void) | undefined;
  let cancelled = false;
  const leave = () => cancel();
  const lifetime = setTimeout(leave, 22000);
  function cancel(owner?: string) {
    if (cancelled || (owner !== undefined && owner !== attempt)) return;
    cancelled = true;
    delete host.__mbgConnectorRegistrations;
    window.removeEventListener("pagehide", leave);
    clearTimeout(lifetime);
    controller.abort();
  }
  function finish(complete: boolean) {
    const list = [...rows.values()];
    for (const row of list) if (row.credits === "") delete row.credits;
    result = JSON.stringify({
      rows: list, complete,
      ...(schedule && { semesters: list.map(row => schedule.get(row) ?? []) }),
    });
  }
  async function request(target: string, previous?: Term, firstComplete = false) {
    const timeout = setTimeout(() => controller.abort(), 8000);
    try {
      const { doc, href } = await load(target, controller.signal);
      if (cancelled) return;
      const { term, complete } = project(doc, href, rows, schedule, previous);
      const other = !previous && term && otherSemester(doc, href, term);
      if (other) {
        // Wait for Flutter to recheck the account and page before the next GET.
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
      next?.();
      next = undefined;
      if (result !== "pending") cancel();
      return result;
    },
    cancel,
  };
  void request(root);
  return result;
}

__mbgEntryResult = start();
