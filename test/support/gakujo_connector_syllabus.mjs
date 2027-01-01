import assert from "node:assert/strict";
import { buildIndex } from "../../tool/generate_connector_syllabus.mjs";

const course = (code, department = "08") => ({ code, department, title: "同名科目", teacher: "教員A" });
const catalog = {
  year: 2026,
  courses: [
    course("260DA201"),
    course("260DA202"), course("260DA202", "84"), // Ambiguous catalog.
    course("260DA203"), // Ambiguous packs.
    course("260DA204"), // Wrong department.
    course("260DA205"), // No verified page.
    { ...course("260DA206"), sourceKind: "public-index" },
  ],
};
const packs = [
  { year: "2026", department: "08", courses: { "260DA201": {}, "260DA202": {}, "260DA203": {}, "260DA206": {} } },
  { year: "2026", department: "84", courses: { "260DA203": {}, "260DA204": {} } },
];
assert.deepEqual(JSON.parse(JSON.stringify(buildIndex(catalog, packs).courses)), {
  "260DA201": ["08", "同名科目", false, {}, "教員A"],
});
for (const teacher of ["", "教員\nB", ["教員C"]]) {
  assert.throws(() => buildIndex({ ...catalog, courses: [{ ...course("260DA201"), teacher }] }, packs));
}
assert.throws(() => buildIndex({ ...catalog, year: 2025 }, packs));
assert.throws(() => buildIndex(catalog, [{ ...packs[0], year: "2025" }]));
assert.throws(() => buildIndex(catalog, [{ ...packs[0], courses: { "260DA201": [] } }]));
