import { normalized, safeText, type View } from "../course_planner/extract.js";

type Row = { category: string; earned: string };
export type Balances = { rows: Row[]; complete: boolean; empty?: true };
const categoryHeader = /^(?:科目区分|単位区分|区分)$/;
const earnedHeader = /^(?:既修得単位数?|修得済み?単位数|修得単位数)$/;
const splitHeader = /^(.*?)(?:\((昼間|夜間)\)|(昼間|夜間))$/;
const unrelated = /^(?:科目名称?|授業科目名?|授業名|講義名|開講番号|授業科目コード|科目コード|授業コード|成績評価|成績評語|成績|合否|評価|評価点|評価区分|評語|得点|点数|素点|GPA|GP|担当教員|登録状況)$/;
const personal = /^(?:学生情報|個人情報|学生氏名|氏名|学籍番号|在籍番号|学生番号|メールアドレス)$/;
const emptyMessage = /^(?:0件|(?:該当する)?データ(?:が|は)ありません[。.]?|該当なし)$/;
const suffixes = ["（昼間）", "（夜間）"];

function cellText(cell: Element, view: View) {
  if (!view.visible(cell) ||
      cell.querySelector("table,form,input,textarea,select,button,iframe,script,style,[hidden],[inert],[aria-hidden=true]"))
    return null;
  return normalized(view.text(cell));
}

function header(table: HTMLTableElement, view: View) {
  const label = (c: Element) => cellText(c, view)?.replace(/\s/g, "") ?? "";
  for (let index = 0; index < Math.min(5, table.rows.length); index++) {
    const row = table.rows[index];
    if (row.cells.length > 32 || !view.visible(row)) continue;
    const cells = Array.from(row.cells);
    const titles = cells.map(label);
    const category = titles.findIndex(t => categoryHeader.test(t));
    if (titles.some(t => unrelated.test(t) || personal.test(t))) return undefined;
    if (category < 0) continue;
    const totals = titles.filter(t => earnedHeader.test(t));
    const split = titles.map(t => {
      const m = t.match(splitHeader);
      return m && earnedHeader.test(m[1]) ? m[2] || m[3] : undefined;
    });
    if (!totals.length && !split.some(Boolean)) continue;
    if (titles.filter(t => categoryHeader.test(t)).length !== 1) return null;
    // The report can group 履修単位 and 既修得単位 over two pairs of identically
    // named columns. Require the complete grouping before indexing the latter.
    const sub = table.rows[index + 1];
    const group = /^履修単位数?$/.test(titles[1]) ? 2 : 1;
    if (category === 0 && totals.length === 1 && !split.some(Boolean) && earnedHeader.test(titles[group]) &&
        cells[0].rowSpan === 2 && cells[0].colSpan === 1 &&
        cells.slice(1, group + 1).every(c => c.rowSpan === 1 && c.colSpan === 2) &&
        cells.slice(group + 1).every(c => c.rowSpan === 2 && c.colSpan === 1) &&
        sub && sub.cells.length === group * 2 && Array.from(sub.cells).every(c => c.colSpan === 1 && c.rowSpan === 1)) {
      const periods = Array.from(sub.cells).map(label);
      for (let i = 0; i < periods.length; i += 2) {
        if (!/^(昼間\/夜間|夜間\/昼間)$/.test(periods.slice(i, i + 2).join("/"))) return null;
      }
      const day = group * 2 - 1;
      const columns = periods[day - 1] === "昼間" ? [day, day + 1] : [day + 1, day];
      return { start: index + 2, width: cells.length + group, category, columns };
    }
    if (cells.some(c => c.colSpan !== 1 || c.rowSpan !== 1)) return null;
    const width = cells.length, start = index + 1;
    if (totals.length === 1 && !split.some(Boolean))
      return { start, width, category, titles, columns: [titles.indexOf(totals[0])] };
    if (!totals.length && split.filter(Boolean).length === 2 && split.includes("昼間") && split.includes("夜間"))
      return { start, width, category, titles, columns: [split.indexOf("昼間"), split.indexOf("夜間")] };
    return null;
  }
  return undefined;
}

// Never call pageKinds or the whole planner capture here. They also inspect
// profile and course data, and silently drop malformed balance cells.
export function readTable(doc: Document, view: View, allowed: RegExp): Balances | null {
  const tables = doc.querySelectorAll("table");
  if (tables.length > 200) throw new Error();
  const totals: Row[] = [], byPeriod: Row[] = [];
  let complete = true, empty = false, split: boolean | undefined;
  let scanned = 0;
  for (const table of Array.from(tables)) {
    if (!view.visible(table) || table.querySelector("table")) continue;
    const h = header(table, view);
    if (h === undefined) continue;
    if (!h) { complete = false; continue; }
    const divided = h.columns.length === 2;
    if (split !== undefined && split !== divided) complete = false;
    split = divided;
    const rows = divided ? byPeriod : totals;
    let found = false;
    for (let index = h.start; index < table.rows.length; index++) {
      const row = table.rows[index];
      if (++scanned > 500) throw new Error();
      if (!view.visible(row)) continue;
      if (row.cells.length === 1 && emptyMessage.test(cellText(row.cells[0], view) ?? "")) {
        found = empty = true;
        continue;
      }
      if (row.cells.length !== h.width || Array.from(row.cells).some(c => c.colSpan !== 1 || c.rowSpan !== 1)) {
        complete = false;
        break; // A spanning cell or another section invalidates the positions.
      }
      const category = cellText(row.cells[h.category], view);
      if (category && categoryHeader.test(category) &&
          h.titles?.every((title, i) => cellText(row.cells[i], view)?.replace(/\s/g, "") === title)) continue;
      if (category && (personal.test(category) || unrelated.test(category) || categoryHeader.test(category))) {
        complete = false;
        break;
      }
      if (!category || !safeText(category) || !allowed.test(category) ||
          (divided && /\((昼間|夜間)\)$/.test(category))) {
        complete = false;
        continue;
      }
      const before = rows.length;
      for (const [i, col] of h.columns.entries()) {
        const raw = cellText(row.cells[col], view);
        if (raw === "" || raw === "-" || raw === "—" || raw === "―") continue;
        const earned = raw?.match(/^(\d{1,3}(?:\.\d{1,2})?)(?:\s*単位)?$/)?.[1];
        const name = category + (divided ? suffixes[i] : "");
        if (!earned || name.length > 140) { complete = false; continue; }
        rows.push({ category: name, earned });
        if (rows.length > 200) throw new Error();
      }
      if (rows.length === before) complete = false;
      else found = true;
    }
    if (!found) complete = false;
  }
  // Prefer an actual day/night breakdown. An unreadable split table must
  // neither erase a usable total nor turn a different table's 0件 into proof.
  const rows = byPeriod.length ? byPeriod : totals;
  if (rows.length) return { rows, complete: complete && !empty };
  return empty && complete ? { rows, complete: true, empty: true } : null;
}
