import test from "node:test";
import assert from "node:assert/strict";
import {
  applyPlannerImport,
  confirmPlannerImport,
  reviewPlannerImport,
} from "../src/imports/review.mjs";
import { activeCourses, initialState } from "../src/study.mjs";
import catalog from "../src/catalog-2026.json" with { type: "json" };

const table = (rows, heading = "成績確認表") => ({
  v: 1,
  kind: "grades",
  tables: [{ heading, rows }],
});
const head = [
  "年度",
  "科目名",
  "単位数",
  "評価",
  "開講番号",
  "クラス",
  "開講所属",
  "認定区分",
];
const a = ["2020", "同名講義", "＊1", "優", "200G0105", "A", "84", ""];
const b = ["2020", "同名講義", "2", "認定", "200H0106", "B", "01", "専門"];
const c = ["2019", "選択しない科目", "3", "良", "190H0106", "C", "01", ""];
const profile = { faculty: "例学部", handbook: "2020" };
const opts = {
  profile,
  deferMatch: true,
  requirementRows: [{ key: "major", label: "専門", required: 20 }],
};
const makeReview = (rows = [a, b, c]) =>
  reviewPlannerImport(table([head, ...rows]), opts);
const choose = (r) => r.rows.map(({ id }) => ({ id }));
const newState = () => ({ ...initialState(), profile });
const commit = (state) => (update) => {
  update(state);
  return true;
};
function match(g, fields = ["70"]) {
  return {
    year: g.year,
    title: g.title,
    code: g.code,
    department: g.offeringDepartment || "84",
    fields,
    category: "専門",
    confirmed: true,
    sourceUrl: "https://syllabus.niigata-u.ac.jp/",
    sourceKind: "syllabus",
    fieldSource: "https://syllabus.niigata-u.ac.jp/campus-sy/",
    categorySource: "https://www.niigata-u.ac.jp/example.pdf#page=2",
  };
}
function deferred() {
  let resolve;
  const promise = new Promise((r) => {
    resolve = r;
  });
  return { resolve, promise };
}

test("only selected grades are prepared and source values survive a reordered result", async () => {
  const review = makeReview(),
    state = newState();
  const original = structuredClone(review);
  const selections = choose(review).slice(0, 2);
  const ok = await confirmPlannerImport({
    review,
    selections,
    mutate: commit(state),
    prepareGrades(grades, previous) {
      assert.equal(previous.length, 0);
      assert.deepEqual(
        grades.map((g) => [g.code, g.reviewRowId]),
        [
          [a[4], selections[0].id],
          [b[4], selections[1].id],
        ],
      );
      return grades.reverse().map((g) => ({
        ...g,
        title: "別表での名称",
        credits: 99,
        duplicate: false,
        counts: true,
        recognized: false,
        allocationKey: "override",
        matchedCourse: g.recognized ? null : match(g),
      }));
    },
  });
  assert.equal(ok, true);
  assert.deepEqual(review, original);
  assert.deepEqual(
    state.grades.map((g) => [
      g.title,
      g.credits,
      g.code,
      g.offeringDepartment,
      g.recognized,
      g.duplicate,
      g.counts,
    ]),
    [
      ["同名講義", 1, a[4], "84", false, true, false],
      ["同名講義", 2, b[4], "01", true, false, true],
    ],
  );
  assert.equal(state.grades[1].allocationKey, "major");
  assert.equal(state.grades[1].matchedCourse, null);
  assert.deepEqual(state.grades[0].matchedCourse, match(state.grades[0]));
  assert.equal(state.grades[0].fields[0], "70");
  assert.equal(state.grades[0].source, "成績確認表");
  assert.equal(
    state.grades.some((g) => "reviewRowId" in g),
    false,
  );
});

test("original transcript spelling stays separate from its normalized syllabus title on reimport", async () => {
  const review = makeReview([
    ["2020", "講義Ⅰ", "2", "優", "200G0105", "A", "84", ""],
  ]);
  const state = newState();
  const selections = [{ id: review.rows[0].id, excludeDuplicate: true }];
  const prepareGrades = (grades) => {
    assert.equal(grades[0].title, "講義Ⅰ");
    assert.equal(grades[0].counts, false);
    assert.equal(grades[0].duplicateReviewed, true);
    return grades.map((grade) => ({
      ...grade,
      matchedCourse: { ...match(grade), title: "講義I" },
    }));
  };
  for (let i = 0; i < 2; i++)
    await confirmPlannerImport({
      review,
      selections,
      previousGrades: structuredClone(state.grades),
      prepareGrades,
      mutate: commit(state),
    });
  assert.equal(state.grades.length, 1);
  assert.equal(state.grades[0].title, "講義Ⅰ");
  assert.equal(state.grades[0].matchedCourse.title, "講義I");
});

test("freshly confirmed manual correspondence takes priority over the in-flight archive and stale history", async () => {
  const review = makeReview([b]),
    selections = choose(review),
    state = newState();
  applyPlannerImport(state, review, selections);
  const first = match(state.grades[0], ["20"]),
    manual = {
      ...match(state.grades[0], ["31"]),
      sourceKind: "manual-record",
      sourceUrl: "https://www.niigata-u.ac.jp/example.pdf#page=3",
    };
  state.grades[0].matchedCourse = first;
  const result = deferred();
  const previousGrades = structuredClone(state.grades);
  const pending = confirmPlannerImport({
    review,
    selections,
    previousGrades,
    mutate: commit(state),
    async prepareGrades(grades, previous) {
      assert.deepEqual(previous[0].matchedCourse, first);
      await result.promise;
      return grades.map((g) => ({ ...g, matchedCourse: first }));
    },
  });
  state.grades[0].matchedCourse = manual;
  result.resolve();
  await pending;
  assert.equal(state.grades.length, 1);
  assert.deepEqual(state.grades[0].matchedCourse, manual);
  assert.deepEqual(state.grades[0].fields, ["31"]);
  assert.equal(state.grades[0].importId, review.rows[0].value.importId);
});

test("a reimport preserves course-specific decisions including a concurrent edit and an unset answer", async () => {
  const review = makeReview([b]),
    selections = choose(review),
    state = newState();
  applyPlannerImport(state, review, selections);
  const original = {
    studyYear: "3",
    legacyOffering: true,
    exchangeWithoutLeave: false,
    facultyApprovedFree: true,
    economicsOtherProgramSeminar: false,
    lawTrainingSection: true,
    languageOverlapApproved: false,
    openToAll: true,
    teacherTrainingOnly: false,
    museumQualificationOnly: true,
    holidayPracticum: false,
    partTimeInstructor: true,
    minorIntro: false,
    irregular: true,
  };
  Object.assign(state.grades[0], original);
  const gate = deferred();
  const pending = confirmPlannerImport({
    review,
    selections,
    previousGrades: state.grades,
    mutate: commit(state),
    async prepareGrades(grades) {
      await gate.promise;
      return grades.map((g) => ({ ...g, ...original, matchedCourse: null }));
    },
  });
  state.grades[0].studyYear = "4";
  state.grades[0].facultyApprovedFree = false;
  delete state.grades[0].irregular;
  gate.resolve();
  await pending;
  const expected = { ...original, studyYear: "4", facultyApprovedFree: false };
  delete expected.irregular;
  const [grade] = state.grades;
  assert.equal(state.grades.length, 1);
  for (const [key, value] of Object.entries(expected))
    assert.equal(grade[key], value);
  assert.ok(!Object.hasOwn(grade, "irregular"));
});

test("an offline or ambiguous archive leaves original evidence importable and duplicate decisions intact", async () => {
  const review = makeReview([b, c]),
    selections = choose(review);
  selections[1].excludeDuplicate = true;
  for (const prepareGrades of [
    () => {
      throw Error("offline");
    },
    (grades) => grades.map((g) => ({ ...g, matchedCourse: null })),
    (grades) =>
      [...grades, ...grades].map((g) => ({ ...g, matchedCourse: match(g) })),
    (grades) =>
      grades.map((g) => ({
        ...g,
        reviewRowId: "foreign",
        matchedCourse: match(g),
      })),
    (grades) =>
      grades.map((g) => ({
        ...g,
        matchedCourse: { ...match(g), year: "1900" },
      })),
  ]) {
    const state = newState();
    await confirmPlannerImport({
      review,
      selections,
      prepareGrades,
      mutate: commit(state),
    });
    assert.deepEqual(
      state.grades.map((g) => [g.year, g.credits, g.matchedCourse, g.counts]),
      [
        ["2020", 2, null, true],
        ["2019", 3, null, false],
      ],
    );
    assert.equal(state.grades[0].allocationLabel, "専門");
  }
  const weak = makeReview([
    ["2019", "同名", "2", "優", "", "", "", ""],
    ["2019", "同名", "2", "優", "", "", "", ""],
  ]);
  const state = newState();
  await confirmPlannerImport({
    review: weak,
    selections: choose(weak),
    mutate: commit(state),
    prepareGrades: (grades) =>
      grades.map((g) => ({ ...g, matchedCourse: match(g) })),
  });
  assert.ok(
    state.grades.every(
      (g) => g.identityUncertain && !g.counts && !g.matchedCourse,
    ),
  );
});

test("261K0501 loses only its explicitly disproved prior association at commit", async () => {
  const offering = catalog.courses.find((c) => c.code === "261K0501");
  assert.deepEqual(
    [offering.title, offering.period, offering.credits, offering.fields],
    ["情報通信技術教育論I", "第1ターム", 1, ["10"]],
  );
  const source =
    "https://syllabus.niigata-u.ac.jp/syllabusHtml/2026/03/03_261K0501_ja_JP.html";
  const prior = {
    confirmed: true,
    year: "2026",
    code: offering.code,
    title: offering.title,
    fields: offering.fields,
    category: offering.category,
    department: offering.department,
    sourceUrl: source,
  };
  for (const code of [offering.code, ""]) {
    const review = reviewPlannerImport(
      table([
        ["開講番号", "科目名", "単位数", "履修年度", "学期", "評価"],
        [code, offering.title, "3", "2026", "第4ターム", "優"],
      ]),
      opts,
    );
    const selections = choose(review);
    for (const scenario of [
      "negative",
      "offline",
      "still-current",
      "manual",
      "removed",
      "canceled",
    ]) {
      const state = newState();
      applyPlannerImport(state, review, selections);
      Object.assign(state.grades[0], {
        matchedCourse: structuredClone(prior),
        fields: ["10"],
        department: prior.department,
        category: prior.category,
      });
      const controller = new AbortController(),
        gate = deferred();
      const pending = confirmPlannerImport({
        review,
        selections,
        previousGrades: state.grades,
        signal: controller.signal,
        mutate: commit(state),
        async prepareGrades(grades) {
          await gate.promise;
          if (scenario === "offline") throw Error("offline");
          return grades.map((g) =>
            scenario === "still-current" || scenario === "removed"
              ? { ...g, matchedCourse: prior }
              : { ...g, matchedCourse: null, matchInvalidated: true },
          );
        },
      });
      if (scenario === "manual") {
        state.grades[0].matchedCourse.fields.push("11");
        state.grades[0].matchedCourse.fieldSource =
          "https://www.niigata-u.ac.jp/example.pdf#page=4";
      }
      if (scenario === "removed") state.grades[0].matchedCourse = null;
      if (scenario === "canceled") controller.abort();
      gate.resolve();
      assert.equal(await pending, scenario !== "canceled");
      const [saved] = state.grades;
      assert.deepEqual(
        [
          state.grades.length,
          saved.title,
          saved.code,
          saved.term,
          saved.credits,
          saved.grade,
        ],
        [1, offering.title, code, "第4ターム", 3, "優"],
      );
      if (scenario === "negative" || scenario === "removed") {
        assert.deepEqual(
          [saved.matchedCourse, saved.fields, saved.department, saved.category],
          [null, [], "", ""],
        );
      } else if (scenario === "manual") {
        assert.deepEqual(saved.fields, ["10", "11"]);
        assert.equal(
          saved.matchedCourse.fieldSource,
          "https://www.niigata-u.ac.jp/example.pdf#page=4",
        );
      } else {
        assert.deepEqual(saved.matchedCourse, prior);
      }
      assert.ok(!("matchInvalidated" in saved));
    }
  }
});

test("a canceled lookup and a canceled queued transaction cannot write, and a retry has its own results", async () => {
  const review = makeReview([a]),
    selections = choose(review),
    state = newState();
  const first = deferred(),
    controller = new AbortController();
  const canceled = confirmPlannerImport({
    review,
    selections,
    signal: controller.signal,
    async prepareGrades(grades) {
      await first.promise;
      return grades.map((g) => ({ ...g, matchedCourse: match(g, ["12"]) }));
    },
    mutate() {
      assert.fail("canceled lookup reached storage");
    },
  });
  controller.abort();
  const save = async (fields, mutate) =>
    confirmPlannerImport({
      review,
      selections,
      mutate,
      prepareGrades: (grades) =>
        grades.map((g) => ({ ...g, matchedCourse: match(g, fields) })),
    });
  assert.equal(await save(["11"], () => false), false);
  assert.equal(await save(["21"], commit(state)), true);
  first.resolve();
  assert.equal(await canceled, false);
  assert.deepEqual(state.grades[0].fields, ["21"]);

  const lock = deferred(),
    entered = deferred(),
    second = new AbortController();
  const queued = confirmPlannerImport({
    review,
    selections,
    signal: second.signal,
    prepareGrades: (grades) => grades,
    async mutate(update) {
      entered.resolve();
      await lock.promise;
      update(state);
      return true;
    },
  });
  await entered.promise;
  second.abort();
  const before = structuredClone(state);
  lock.resolve();
  assert.equal(await queued, false);
  assert.deepEqual(state, before);
});

test("an explicit registration cancellation removes the offering from the active timetable", () => {
  const code = "261G7011";
  const course = catalog.courses.find((item) => item.code === code);
  const byCode = new Map([[code, course]]);
  const state = newState();
  state.plan.push(code);
  state.lists[0].codes.push(code);
  const apply = (status) => {
    const review = reviewPlannerImport(
      {
        v: 1,
        kind: "registration",
        tables: [{ heading: "", rows: [["開講番号", "登録状況"], [code, status]] }],
      },
      { byCode, catalogYear: catalog.year },
    );
    applyPlannerImport(state, review, choose(review));
    return review.rows[0].value.status;
  };

  apply("許可");
  assert.equal(state.status[code], "許可");
  for (const ambiguous of ["", "許可・履修取消"]) {
    assert.equal(apply(ambiguous), "要確認");
    assert.equal(state.status[code], "許可");
  }
  assert.deepEqual(activeCourses(state, byCode).map((item) => item.code), [code]);

  apply("履修取消");
  assert.deepEqual(activeCourses(state, byCode), []);
  assert.equal(state.status[code], undefined);
  assert.deepEqual(state.plan, []);
  assert.deepEqual(state.lists[0].codes, [code]);
});

test("an explicit registration cancellation preserves a manual timetable choice", () => {
  const code = "261G7011";
  const course = catalog.courses.find((item) => item.code === code);
  const byCode = new Map([[code, course]]);
  const state = newState();
  state.plan.push(code);
  const before = structuredClone(state);
  const review = reviewPlannerImport(
    {
      v: 1,
      kind: "registration",
      tables: [{ heading: "", rows: [["開講番号", "登録状況"], [code, "履修取消"]] }],
    },
    { byCode, catalogYear: catalog.year },
  );

  assert.equal(review.rows[0].value.status, "履修取消");
  applyPlannerImport(state, review, choose(review));
  assert.deepEqual(state, before);
});

test("a cancellation heading leaves registration outcomes to the row status", () => {
  const codes = ["261G7011", "261G7012", "261G7013"];
  const byCode = new Map(
    catalog.courses
      .filter((course) => codes.includes(course.code))
      .map((course) => [course.code, course]),
  );
  const rows = [
    ["開講番号", "登録結果"],
    [codes[0], ""],
    [codes[1], "許可"],
    [codes[2], "履修取消"],
  ];

  for (const table of [
    { heading: "履修取消", rows },
    { heading: "許可", rows: [rows[0], ["履修取消"], ...rows.slice(1)] },
  ]) {
    const review = reviewPlannerImport(
      { v: 1, kind: "registration", tables: [table] },
      { byCode, catalogYear: catalog.year },
    );
    assert.deepEqual(review.rows.map(({ value }) => value?.status), [
      "要確認", "許可", "履修取消",
    ]);
  }
});

test("registration and balances never invoke grade preparation", async () => {
  for (const [kind, rows] of [
    [
      "registration",
      [
        ["開講番号", "登録状況"],
        ["201G0105", "許可"],
      ],
    ],
    [
      "balances",
      [
        ["区分", "既修得単位"],
        ["専門", "3"],
      ],
    ],
  ]) {
    const review = reviewPlannerImport(
      { v: 1, kind, tables: [{ heading: "", rows }] },
      { ...opts, byCode: new Map([["201G0105", { title: "講義" }]]) },
    );
    await confirmPlannerImport({
      review,
      selections: choose(review),
      prepareGrades() {
        assert.fail("non-grade data sent to archive");
      },
      mutate: commit(newState()),
    });
  }
});
