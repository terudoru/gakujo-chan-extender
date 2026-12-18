import test from "node:test";
import assert from "node:assert/strict";
import catalog from "../src/catalog-2026.json" with { type: "json" };
import { initialState } from "../src/study.mjs";
import {
  assessCourseConflicts,
  createConflictAssessor,
  filterAndRankCourses,
} from "../src/components/discovery-search.mjs";

const byCode = new Map(catalog.courses.map((c) => [c.code, c]));
const english = byCode.get("261G7011"); // 第1ターム 月2, 木2
const business = byCode.get("261E6002"); // 第1ターム 他
const data = byCode.get("261G3008"); // 第1ターム 月1, 月2 (collides with english on 月2)
const wed2 = byCode.get("260G0017"); // 第1,2ターム 水2 (proven clear against english)
const term3Course = catalog.courses.find(
  (c) => c.period === "第3ターム" && c.schedule !== "他",
);

assert.ok(english && business && data && wed2 && term3Course);

test("search only prepares each matching catalog row once across keystrokes", () => {
  let reads = 0;
  const row = { ...english, get title() { reads++; return english.title; } };
  const catalog = { courses: [row], departments: { [row.department]: "講義部局" } };
  const index = new WeakMap();
  const search = (filters) => filterAndRankCourses({ catalog, index, filters }).courses;
  assert.equal(search({}).length, 1);
  assert.equal(search({ query: "英語", department: "other" }).length, 0);
  assert.equal(reads, 0);
  for (const query of ["英", "英語", "講義部局", "２６１Ｇ７０１１", "no such title"]) {
    const results = search({ query });
    assert.equal(results.length, query === "no such title" ? 0 : 1);
  }
  assert.equal(reads, 1);
  const replaced = { ...english, title: "別の授業" };
  catalog.courses = [replaced];
  assert.deepEqual(search({ query: "別の授業" }), [replaced]);
});

test("result rows and comparisons share one active timetable per state", () => {
  const state = initialState();
  state.plan = catalog.courses.slice(0, 18).map((course) => course.code);
  let lookups = 0;
  const tracked = { get(code) { lookups++; return byCode.get(code); } };
  const assess = createConflictAssessor(state, tracked);
  const rows = catalog.courses.slice(0, 30);
  filterAndRankCourses({
    catalog: { courses: rows }, state, byCode: tracked, assess,
    filters: { free: true },
  });
  for (const course of [...rows, ...rows.slice(0, 3)]) {
    assert.deepEqual(assess(course), assessCourseConflicts(course, state, byCode));
  }
  assert.equal(lookups, 18);
  const changed = createConflictAssessor({ ...state, plan: [english.code] }, tracked);
  assert.equal(changed(data).status, "conflict");
  assert.equal(lookups, 19);
});

test("search checks conflicts only after matching the search text", () => {
  const state = initialState();
  state.plan = [english.code];
  let activeReads = 0;
  const tracked = new Map([[english.code, {
    ...english,
    get schedule() { activeReads++; return english.schedule; },
  }]]);
  const search = (filters) => filterAndRankCourses({
    catalog: { courses: [wed2, data] }, state, byCode: tracked, filters,
  }).courses;
  assert.deepEqual(search({ query: data.code }), [data]);
  assert.equal(activeReads, 0);
  assert.deepEqual(search({ query: "no such course", free: true }), []);
  assert.equal(activeReads, 0);
  assert.deepEqual(search({ query: data.code, free: true }), []);
  assert.ok(activeReads > 0);
  assert.deepEqual(search({ query: wed2.code, free: true }), [wed2]);
});

test("repro: active 月2・木2 第1ターム treats same-term 261E6002 (他) as uncertain and excludes it from free filter", () => {
  const state = initialState();
  state.plan = [english.code];

  const businessStatus = assessCourseConflicts(business, state, byCode);
  assert.equal(businessStatus.status, "uncertain");
  assert.equal(businessStatus.candidateUndetermined, true);
  assert.equal(businessStatus.definite.length, 0);

  const freeSearch = filterAndRankCourses({
    catalog,
    state,
    byCode,
    filters: { query: business.code, free: true },
  });
  assert.equal(freeSearch.courses.length, 0);

  const clearStatus = assessCourseConflicts(wed2, state, byCode);
  assert.equal(clearStatus.status, "clear");

  const clearFreeSearch = filterAndRankCourses({
    catalog,
    state,
    byCode,
    filters: { query: wed2.code, free: true },
  });
  assert.deepEqual(
    clearFreeSearch.courses.map((c) => c.code),
    [wed2.code],
  );
});

test("mixed known/他 and empty schedule handle explicit collisions first and never claim proven non-overlap", () => {
  const state = initialState();
  state.plan = [english.code]; // 月2, 木2 第1ターム

  const mixedClearSlot = {
    code: "261X0010",
    department: "84",
    title: "検証混在未重複",
    teacher: "検証 教員",
    semester: "第1学期",
    period: "第1ターム",
    schedule: "火3, 他",
    credits: 2,
    fields: ["10"],
    category: "自然科学",
    format: "講義",
  };
  const mixedCollidingSlot = {
    ...mixedClearSlot,
    code: "261X0011",
    title: "検証混在重複",
    schedule: "月2, 他",
  };
  const emptySchedule = {
    ...mixedClearSlot,
    code: "261X0012",
    title: "検証空欄時限",
    schedule: "",
  };

  const mixedUncertain = assessCourseConflicts(mixedClearSlot, state, byCode);
  assert.equal(mixedUncertain.status, "uncertain");
  assert.equal(mixedUncertain.candidateUndetermined, true);

  const mixedConflict = assessCourseConflicts(mixedCollidingSlot, state, byCode);
  assert.equal(mixedConflict.status, "conflict");
  assert.equal(mixedConflict.definite.length, 1);
  assert.equal(mixedConflict.definite[0].course.code, english.code);
  assert.deepEqual(mixedConflict.definite[0].slots, ["月2"]);
  assert.equal(mixedConflict.hasUndetermined, true);

  const emptyUncertain = assessCourseConflicts(emptySchedule, state, byCode);
  assert.equal(emptyUncertain.status, "uncertain");
});

test("undetermined active same-term course marks other same-term candidates uncertain while ignoring self and unrelated terms", () => {
  const state = initialState();
  state.plan = [business.code]; // 261E6002 第1ターム 他

  // Same-term known-slot candidate cannot be proven non-overlapping with 261E6002
  const sameTerm = assessCourseConflicts(wed2, state, byCode);
  assert.equal(sameTerm.status, "uncertain");
  assert.equal(sameTerm.candidateUndetermined, false);
  assert.deepEqual(
    sameTerm.undeterminedOthers.map((c) => c.code),
    [business.code],
  );

  // Course itself is ignored
  const selfStatus = assessCourseConflicts(business, state, byCode);
  assert.equal(selfStatus.status, "clear");

  // Unrelated term course (第3ターム) is unaffected by 第1ターム active course
  const unrelatedTerm = assessCourseConflicts(term3Course, state, byCode);
  assert.equal(unrelatedTerm.status, "clear");

  // Conversely, active 第3ターム course does not make 第1ターム 261E6002 uncertain
  const otherTermState = initialState();
  otherTermState.plan = [term3Course.code];
  assert.equal(
    assessCourseConflicts(business, otherTermState, byCode).status,
    "clear",
  );
});

test("requirement ranking orders proven clear -> uncertain -> definite conflict and free filter keeps only proven clear", () => {
  const state = initialState();
  state.plan = [english.code]; // 第1ターム 月2, 木2

  const ranked = filterAndRankCourses({
    catalog,
    state,
    byCode,
    context: {
      label: "第1ターム候補",
      eligibleCodes: [data.code, business.code, wed2.code],
    },
    filters: { term: "1", free: false },
  });
  assert.deepEqual(
    ranked.courses.map((c) => c.code),
    [wed2.code, business.code, data.code],
  );

  const freeOnly = filterAndRankCourses({
    catalog,
    state,
    byCode,
    context: {
      label: "第1ターム候補",
      eligibleCodes: [data.code, business.code, wed2.code],
    },
    filters: { term: "1", free: true },
  });
  assert.deepEqual(
    freeOnly.courses.map((c) => c.code),
    [wed2.code],
  );
});
