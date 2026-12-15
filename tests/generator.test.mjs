import { test } from "node:test";
import assert from "node:assert/strict";

const BASE = process.env.BASE_URL || "https://atlas-scheduler-lwjdft-preview.freebuff.site";
const TERM = process.env.TERM || "3rd";

async function api(path, opts = {}) {
  const res = await fetch(BASE + path, {
    method: opts.method || "GET",
    headers: { "Content-Type": "application/json", ...(opts.headers || {}) },
    body: opts.body ? JSON.stringify(opts.body) : undefined,
  });
  const text = await res.text();
  let data;
  try { data = JSON.parse(text); } catch { data = text; }
  if (!res.ok) throw new Error(`${opts.method || "GET"} ${path} -> ${res.status}: ${text.slice(0, 200)}`);
  return data;
}

async function savedWhenReady(minSections = 1, attempts = 10) {
  for (let i = 0; i < attempts; i++) {
    const s = await api(`/api/schedule/saved?term=${TERM}`);
    if ((s.sectionSchedules || []).length >= minSections) return s;
    await new Promise((r) => setTimeout(r, 500));
  }
  return await api(`/api/schedule/saved?term=${TERM}`);
}

test("generator: JHS (7-10) has zero vacant periods 1-7 Mon-Thu", async () => {
  let last = null;
  for (let g = 7; g <= 10; g++) {
    last = await api("/api/schedule/generate", { method: "POST", body: { gradeLevel: g } });
  }
  await api("/api/schedule/autofix", { method: "POST", body: {} });
  const secs = (last.sectionSchedules || []).filter((s) => Number(s.section.grade) >= 7 && Number(s.section.grade) <= 10);
  assert.ok(secs.length > 0, "no JHS sections found");
  let gaps = 0;
  for (const s of secs) {
    for (const day of ["Monday", "Tuesday", "Wednesday", "Thursday"]) {
      const dd = s.days.find((d) => d.day === day);
      const used = new Set((dd?.periods || []).map((p) => p.period));
      for (let p = 1; p <= 7; p++) if (!used.has(p)) gaps++;
    }
  }
  assert.equal(gaps, 0, `JHS has ${gaps} vacant Mon-Thu periods`);
});

test("generator: SHS (11-12) has zero unplaced subjects", async () => {
  for (let g = 11; g <= 12; g++) {
    await api("/api/schedule/generate", { method: "POST", body: { gradeLevel: g } });
  }
  await api("/api/schedule/autofix", { method: "POST", body: {} });
  const saved = await savedWhenReady(40);
  const issues = (saved.issues || []).filter((i) => i.grade >= 11 && i.grade <= 12);
  assert.equal(issues.length, 0, `SHS has ${issues.length} unplaced subjects: ${issues.map((i) => i.subjectCode).join(", ")}`);
});

test("generator: JHS and SHS share no teacher at the same day and period", async () => {
  const saved = await savedWhenReady(40);
  const secs = saved.sectionSchedules;
  const slots = new Map();
  for (const s of secs) {
    const g = s.section.grade;
    const level = g <= 10 ? "JHS" : "SHS";
    for (const day of s.days) {
      for (const p of day.periods) {
        if (!p.teacherId || !p.subject) continue;
        const key = `${p.teacherId}|${day.day}|${p.period}`;
        if (!slots.has(key)) slots.set(key, new Set());
        slots.get(key).add(level);
      }
    }
  }
  const conflicts = [...slots.entries()].filter(([, levels]) => levels.size > 1);
  assert.equal(conflicts.length, 0, `${conflicts.length} teacher slots shared between JHS and SHS`);
});

const codesInPeriod = (s, day, period) =>
  (s.days.find((d) => d.day === day)?.periods || [])
    .filter((p) => p.period === period)
    .map((p) => p.subject?.code);
const fridayPeriodsOf = (s, code) =>
  (s.days.find((d) => d.day === "Friday")?.periods || [])
    .filter((p) => p.subject?.code === code)
    .map((p) => p.period)
    .sort((a, b) => a - b);
const hasConsecutivePair = (periods) => {
  for (let i = 0; i + 1 < periods.length; i++) {
    if (periods[i + 1] === periods[i] + 1) return true;
  }
  return false;
};

test("generator: split subject pattern (Mon-Tue/Wed-Thu period 7 + two Friday periods)", async () => {
  // Fetch original ESP-7 subject to restore later.
  const subjects = await api("/api/subjects");
  const list = Array.isArray(subjects) ? subjects : (subjects.subjects || []);
  const original = list.find((s) => s.code === "ESP-7");
  assert.ok(original, "ESP-7 subject not found");

  const revert = async () => {
    await api("/api/subjects", { method: "POST", body: { ...original } });
  };

  try {
    // Configure ESP-7 as a split subject via splitAssignments.
    await api("/api/subjects", { method: "POST", body: { ...original, splitAssignments: { Monday: ["ESP-7"], Tuesday: ["ESP-7"] } } });

    // Regenerate grade 7.
    const gen = await api("/api/schedule/generate", { method: "POST", body: { gradeLevel: 7 } });
    const secs = (gen.sectionSchedules || []).filter((s) => Number(s.section.grade) === 7);
    assert.ok(secs.length > 0, "no grade 7 sections");
    const s = secs[0];

    // Configured subject (ESP-7) is the first split subject: Mon-Tue period 7.
    const monP7 = codesInPeriod(s, "Monday", 7);
    const tueP7 = codesInPeriod(s, "Tuesday", 7);
    assert.ok(monP7.includes("ESP-7"), `ESP-7 not in Monday period 7: ${monP7}`);
    assert.ok(tueP7.includes("ESP-7"), `ESP-7 not in Tuesday period 7: ${tueP7}`);
    assert.equal(monP7[0], "ESP-7", `Monday period 7 should be ESP-7 only: ${monP7}`);
    assert.equal(tueP7[0], "ESP-7", `Tuesday period 7 should be ESP-7 only: ${tueP7}`);
    // ESP-7 must not also sit in Wed/Thu period 7.
    assert.ok(!codesInPeriod(s, "Wednesday", 7).includes("ESP-7"), "ESP-7 leaked into Wednesday period 7");
    assert.ok(!codesInPeriod(s, "Thursday", 7).includes("ESP-7"), "ESP-7 leaked into Thursday period 7");
    // ESP-7 gets two consecutive Friday periods.
    const espFriday = fridayPeriodsOf(s, "ESP-7");
    assert.ok(espFriday.length >= 2, `ESP-7 has only ${espFriday.length} Friday periods (expected >=2)`);
    assert.ok(hasConsecutivePair(espFriday), `ESP-7 Friday periods not consecutive: ${espFriday}`);

    // The paired (second) split subject owns Wed-Thu period 7.
    const wedP7 = codesInPeriod(s, "Wednesday", 7);
    const thuP7 = codesInPeriod(s, "Thursday", 7);
    assert.ok(wedP7.length > 0, `no subject in Wednesday period 7: ${wedP7}`);
    assert.ok(thuP7.length > 0, `no subject in Thursday period 7: ${thuP7}`);
    assert.equal(wedP7[0], thuP7[0], `Wed/Thu period 7 subjects differ: ${wedP7} vs ${thuP7}`);
    const paired = wedP7[0];
    assert.notEqual(paired, "ESP-7", "paired subject equals configured subject");
    assert.ok(!codesInPeriod(s, "Monday", 7).includes(paired), "paired subject leaked into Monday period 7");
    assert.ok(!codesInPeriod(s, "Tuesday", 7).includes(paired), "paired subject leaked into Tuesday period 7");
    // Paired subject also gets two consecutive Friday periods.
    const pairedFriday = fridayPeriodsOf(s, paired);
    assert.ok(pairedFriday.length >= 2, `${paired} has only ${pairedFriday.length} Friday periods (expected >=2)`);
    assert.ok(hasConsecutivePair(pairedFriday), `${paired} Friday periods not consecutive: ${pairedFriday}`);
  } finally {
    // Restore original ESP-7 (no split config) and regenerate grade 7.
    await revert();
    await api("/api/schedule/generate", { method: "POST", body: { gradeLevel: 7 } });
    await api("/api/schedule/autofix", { method: "POST", body: {} });
  }

  // Default behavior (no config): split subjects are picked per section. Assert
  // that for every section the split is internally consistent (stable subject
  // per section): Monday==Tuesday period 7 subject, Wednesday==Thursday period 7
  // subject, the two differ, and each carries two consecutive Friday periods.
  const gen2 = await api("/api/schedule/generate", { method: "POST", body: { gradeLevel: 7 } });
  const secs2 = (gen2.sectionSchedules || []).filter((s) => Number(s.section.grade) === 7);
  assert.ok(secs2.length > 0, "no grade 7 sections (default)");
  for (const s2 of secs2) {
    const mon = codesInPeriod(s2, "Monday", 7);
    const tue = codesInPeriod(s2, "Tuesday", 7);
    const wed = codesInPeriod(s2, "Wednesday", 7);
    const thu = codesInPeriod(s2, "Thursday", 7);
    assert.ok(mon.length > 0, `default: no subject in Monday period 7 (${s2.section.name})`);
    assert.ok(tue.length > 0, `default: no subject in Tuesday period 7 (${s2.section.name})`);
    assert.ok(wed.length > 0, `default: no subject in Wednesday period 7 (${s2.section.name})`);
    assert.ok(thu.length > 0, `default: no subject in Thursday period 7 (${s2.section.name})`);
    assert.equal(mon[0], tue[0], `default: Mon/Tue period 7 subjects differ in ${s2.section.name}: ${mon} vs ${tue}`);
    assert.equal(wed[0], thu[0], `default: Wed/Thu period 7 subjects differ in ${s2.section.name}: ${wed} vs ${thu}`);
    assert.notEqual(mon[0], wed[0], `default: both splits share one subject in ${s2.section.name}`);
    for (const code of [mon[0], wed[0]]) {
      const fp = fridayPeriodsOf(s2, code);
      assert.ok(fp.length >= 2, `default: ${code} has only ${fp.length} Friday periods in ${s2.section.name}`);
      assert.ok(hasConsecutivePair(fp), `default: ${code} Friday periods not consecutive in ${s2.section.name}: ${fp}`);
    }
  }
  // Total Friday periods should reflect two split blocks (>=4).
  const fridayCodes = secs2[0].days.find((d) => d.day === "Friday").periods.map((p) => p.subject.code);
  assert.ok(fridayCodes.length >= 4, `default: expected >=4 Friday periods, got ${fridayCodes.length}`);
});