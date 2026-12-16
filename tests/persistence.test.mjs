import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const BASE = process.env.BASE_URL || "https://atlas-scheduler-lwjdft-preview.freebuff.site";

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

test("copy-subjects: empty source returns zero", async () => {
  const res = await api("/api/admin/copy-subjects", {
    method: "POST",
    body: { fromTerm: "__NO_SUCH_TERM__", fromSchoolYear: "__NO_SUCH_YEAR__", toTerm: "2nd", toSchoolYear: "2099-2100" },
  });
  assert.equal(res.success, true);
  assert.equal(res.copied, 0);
  assert.equal(res.total, 0);
});

test("copy-subjects: copies a subject into target term/year", async () => {
  const code = "TSTCOPY" + Date.now();
  const srcTerm = "1st";
  const srcYear = "2099-2100";
  const dstTerm = "2nd";
  const dstYear = "2099-2100";
  const subject = {
    id: "subj-" + Date.now(),
    code,
    name: "Test Copy Subject",
    type: "CORE",
    schoolLevel: "JHS",
    gradeLevel: 7,
    term: srcTerm,
    schoolYear: srcYear,
    units: 10,
    hoursPerWeek: 4,
    weeklyMeetings: 4,
    preferredDays: ["Monday", "Tuesday", "Wednesday", "Thursday"],
    isFridayOnly: false,
    isHGP: false,
  };
  await api("/api/subjects", { method: "POST", body: subject });
  try {
    const res = await api("/api/admin/copy-subjects", {
      method: "POST",
      body: { fromTerm: srcTerm, fromSchoolYear: srcYear, toTerm: dstTerm, toSchoolYear: dstYear },
    });
    assert.equal(res.success, true);
    assert.ok(res.total >= 1, `expected total >= 1, got ${res.total}`);
    assert.ok(res.copied >= 1, `expected copied >= 1, got ${res.copied}`);

    const afterPayload = await api("/api/subjects");
    const afterList = Array.isArray(afterPayload) ? afterPayload : (afterPayload.subjects || []);
    const copies = afterList.filter((s) => s.code === code && s.term === dstTerm && s.schoolYear === dstYear);
    assert.ok(copies.length >= 1, "copied subject not found in target term/year");
  } finally {
    const payload = await api("/api/subjects");
    const list = Array.isArray(payload) ? payload : (payload.subjects || []);
    for (const s of list.filter((x) => x.code === code)) {
      try { await api("/api/subjects/" + s.id, { method: "DELETE" }); } catch { /* ignore */ }
    }
  }
});

test("admin settings: persists years, active term, active school year", async () => {
  const before = await api("/api/admin/settings");
  const original = before.settings;
  const years = [{ year: "2099-2100", active: true, terms: [] }];
  try {
    const save = await api("/api/admin/settings", {
      method: "POST",
      body: { settings: { ...original, years, activeTerm: "2nd", activeSchoolYear: "2099-2100" } },
    });
    assert.equal(save.success, true);
    const after = await api("/api/admin/settings");
    const s = after.settings;
    assert.ok(s.years.some((year) => year && year.year === "2099-2100"));
    assert.equal(s.activeTerm, "2nd");
    assert.equal(s.activeSchoolYear, "2099-2100");
  } finally {
    await api("/api/admin/settings", { method: "POST", body: { settings: original } });
  }
});

test("localStorage fallback: present in index.html for offline refresh", () => {
  const html = readFileSync("public/index.html", "utf8");
  assert.ok(html.includes('localStorage.getItem("atlas.years")'), "loadData localStorage read missing");
  assert.ok(html.includes('localStorage.setItem("atlas.years"'), "saveYearState localStorage write missing");
  assert.ok(html.includes('state.schoolYear === "No school year"'), "school-year fallback condition missing");
  assert.ok(html.includes('state.term === "1st"'), "term fallback condition missing");
  assert.ok(html.includes('!(state.settings && state.settings.activeTerm)'), "settings guard missing");
});

test("copy-subjects: en-dash school year is normalized and failed count reported", async () => {
  const code = "ENDASH" + Date.now();
  const srcTerm = "1st";
  const srcYear = "2026–2027"; // en dash
  const dstTerm = "2nd";
  const dstYear = "2099-2100";
  const subject = {
    id: "subj-" + Date.now(),
    code,
    name: "En dash copy subject",
    type: "CORE",
    schoolLevel: "JHS",
    gradeLevel: 7,
    term: srcTerm,
    schoolYear: srcYear,
    units: 10,
    hoursPerWeek: 4,
    weeklyMeetings: 4,
    preferredDays: ["Monday", "Tuesday", "Wednesday", "Thursday"],
    isFridayOnly: false,
    isHGP: false,
  };
  await api("/api/subjects", { method: "POST", body: subject });
  try {
    const res = await api("/api/admin/copy-subjects", {
      method: "POST",
      body: { fromTerm: srcTerm, fromSchoolYear: srcYear, toTerm: dstTerm, toSchoolYear: dstYear },
    });
    assert.equal(res.success, true);
    assert.ok(typeof res.failed === "number", "failed count missing");
    assert.equal(res.failed, 0);
    const afterPayload = await api("/api/subjects");
    const afterList = Array.isArray(afterPayload) ? afterPayload : (afterPayload.subjects || []);
    const copies = afterList.filter((s) => s.code === code && s.term === dstTerm && String(s.schoolYear).replace(/[–—]/g, "-") === dstYear);
    assert.ok(copies.length >= 1, "en-dash source not copied to target");
  } finally {
    const payload = await api("/api/subjects");
    const list = Array.isArray(payload) ? payload : (payload.subjects || []);
    for (const s of list.filter((x) => x.code === code)) {
      try { await api("/api/subjects/" + s.id, { method: "DELETE" }); } catch { /* ignore */ }
    }
    // clean copied
    const payload2 = await api("/api/subjects");
    const list2 = Array.isArray(payload2) ? payload2 : (payload2.subjects || []);
    for (const s of list2.filter((x) => x.code === code)) {
      try { await api("/api/subjects/" + s.id, { method: "DELETE" }); } catch { /* ignore */ }
    }
  }
});

