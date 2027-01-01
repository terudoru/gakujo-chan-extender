// Run with Node 24, optionally with --check. All inputs are tracked public data.
import assert from "node:assert/strict";
import { readFileSync, readdirSync, writeFileSync } from "node:fs";
import { gzipSync, gunzipSync } from "node:zlib";

const year = "2026";
const source = new URL("../course_planner/src/", import.meta.url);
const directory = new URL("archive/content/packs/", source);
const asset = new URL("../assets/connector_syllabus_2026.json.gz", import.meta.url);
const read = url => JSON.parse(readFileSync(url, "utf8"));

// A registration has no department. Never pick a winner for a repeated code,
// even when the titles are the same or only one department has content.
function uniqueByCode(rows) {
  const index = new Map();
  for (const row of rows) index.set(row.code, index.has(row.code) ? null : row);
  return index;
}

// The WebView already applies NFKC. For direct Dart callers, also support
// width, kana, Roman numeral and other compatibility variants. Decomposed
// keys let halfwidth kana + dakuten compare equal without a Unicode library.
function titleFolds(titles) {
  const alphabet = new Set(titles.join(""));
  const folds = {};
  for (const [start, end] of [[0xa0, 0x33ff], [0xf900, 0xffef]]) {
    for (let i = start; i <= end; i++) {
      const ch = String.fromCharCode(i);
      const key = ch.normalize("NFKD");
      if (key !== ch && [...key].every(c => alphabet.has(c))) folds[ch] = key;
    }
  }
  return folds;
}

export function buildIndex(catalog, packs) {
  assert.equal(catalog.year, Number(year));
  const records = uniqueByCode(packs.flatMap(pack => {
    assert.equal(pack.year, year);
    assert.ok(pack.courses && typeof pack.courses === "object" && !Array.isArray(pack.courses));
    return Object.entries(pack.courses).map(([code, record]) =>
      ({ code, department: pack.department, record }));
  }));
  const courses = {};
  for (const entry of uniqueByCode(catalog.courses).values()) {
    if (!entry) continue;
    const { code, department, title, teacher } = entry;
    const match = records.get(code);
    if (!match || match.department !== department || entry.sourceKind === "public-index") continue;
    assert.match(department, /^[A-Z0-9]{2}$/);
    assert.match(code, /^26\d[A-Z][A-Z0-9]{4,5}$/);
    assert.equal(String(entry.year ?? year), year);
    const key = title.normalize("NFKD").replace(/\s+/gu, "").replace(/[◆◇]+$/u, "");
    assert.ok(key);
    assert.ok(typeof teacher === "string" && teacher.trim() && teacher.length <= 300 &&
      !/[\x00-\x1f\x7f-\x9f]/u.test(teacher));
    assert.ok(match.record && typeof match.record === "object" && !Array.isArray(match.record));
    const { en, keywords, topics, weights, methods } = match.record;
    assert.ok(en === undefined || en === true);
    const summary = { keywords, topics, methods };
    if (weights !== undefined) {
      summary.weights = weights.map(pair => {
        assert.ok(Array.isArray(pair) && pair.length === 2);
        return { label: pair[0], percent: pair[1] };
      });
    }
    // Teachers are only for class events, never part of a syllabus summary.
    courses[code] = [department, key, en === true, summary, teacher];
  }
  assert.ok(Object.keys(courses).length);
  return { year, folds: titleFolds(Object.values(courses).map(row => row[1])), courses };
}

if (import.meta.main) {
  const catalog = read(new URL("catalog-2026.json", source));
  const packs = readdirSync(directory)
    .filter(name => name.startsWith(year + "-") && name.endsWith(".json"))
    .sort().map(name => {
      const pack = read(new URL(name, directory));
      assert.equal(name, year + "-" + pack.department + ".json");
      return pack;
    });
  const index = buildIndex(catalog, packs);
  const data = Buffer.from(JSON.stringify(index));
  if (process.argv.includes("--check")) {
    // Compression can vary across zlib versions. Check the exact payload.
    assert.ok(gunzipSync(readFileSync(asset)).equals(data),
      "Stale syllabus asset. Run node tool/generate_connector_syllabus.mjs");
  } else {
    writeFileSync(asset, gzipSync(data, { level: 9 }));
  }
}
