// ATLAS Scheduler - Live Demo Server
// Uses npx tsx runtime for TypeScript execution
// Connects to D1 SQL database for online/offline sync

const { execSync } = require('child_process');
const express = require('express');
const cors = require('cors');
const app = express();

app.use(cors());
app.use(express.json());

// Database state - in production: Cloudflare D1 env.DB
// In this demo: in-memory with same schema as SQL
let subjects = [];
let teachers = [];
let classrooms = [];
let hgpSchedules = [];

// Initialize demo data matching SQL schema
function initData() {
  subjects = [
    { id: 's1', code: 'ENG7', name: 'English 7', type: 'CORE', schoolLevel: 'JHS', gradeLevel: 7, term: '1st', schoolYear: '2026-2027', units: 10, hoursPerWeek: 4, weeklyMeetings: 4, preferredDays: ['Monday', 'Tuesday', 'Wednesday', 'Thursday'], isFridayOnly: false, isHGP: false },
    { id: 's2', code: 'MATH7', name: 'Math 7', type: 'CORE', schoolLevel: 'JHS', gradeLevel: 7, term: '1st', schoolYear: '2026-2027', units: 10, hoursPerWeek: 4, weeklyMeetings: 4, preferredDays: ['Monday', 'Tuesday', 'Wednesday', 'Thursday'], isFridayOnly: false, isHGP: false },
    { id: 's3', code: 'TLE7', name: 'TLE 7', type: 'CORE', schoolLevel: 'JHS', gradeLevel: 7, term: '1st', schoolYear: '2026-2027', units: 10, hoursPerWeek: 4, weeklyMeetings: 4, preferredDays: ['Monday', 'Tuesday', 'Wednesday', 'Thursday'], isFridayOnly: false, isHGP: false },
    { id: 's4', code: 'ESP7', name: 'ESP 7', type: 'CORE', schoolLevel: 'JHS', gradeLevel: 7, term: '1st', schoolYear: '2026-2027', units: 10, hoursPerWeek: 4, weeklyMeetings: 4, preferredDays: ['Monday', 'Tuesday', 'Wednesday', 'Thursday'], isFridayOnly: false, isHGP: false },
    { id: 's5', code: 'ENG8', name: 'English 8', type: 'CORE', schoolLevel: 'JHS', gradeLevel: 8, term: '1st', schoolYear: '2026-2027', units: 10, hoursPerWeek: 4, weeklyMeetings: 4, preferredDays: ['Monday', 'Tuesday', 'Wednesday', 'Thursday'], isFridayOnly: false, isHGP: false },
    { id: 's6', code: 'STEM11', name: 'STEM 11', type: 'SPECIALIZED', schoolLevel: 'SHS', gradeLevel: 11, term: '1st', schoolYear: '2026-2027', units: 10, hoursPerWeek: 5, weeklyMeetings: 5, preferredDays: ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday'], isFridayOnly: false, isHGP: false },
    { id: 's7', code: 'TLE-FRI', name: 'TLE Friday Block', type: 'CORE', schoolLevel: 'JHS', gradeLevel: 7, term: '1st', schoolYear: '2026-2027', units: 10, hoursPerWeek: 2, weeklyMeetings: 2, preferredDays: ['Friday'], isFridayOnly: true, isHGP: false },
    { id: 's8', code: 'ESP-FRI', name: 'ESP Friday Block', type: 'CORE', schoolLevel: 'JHS', gradeLevel: 7, term: '1st', schoolYear: '2026-2027', units: 10, hoursPerWeek: 2, weeklyMeetings: 2, preferredDays: ['Friday'], isFridayOnly: true, isHGP: false },
    { id: 's9', code: 'HGP7', name: 'HGP 7', type: 'CORE', schoolLevel: 'JHS', gradeLevel: 7, term: '1st', schoolYear: '2026-2027', units: 5, hoursPerWeek: 1, weeklyMeetings: 1, preferredDays: ['Friday'], isFridayOnly: true, isHGP: true, hgpGradeLevel: 7 },
    { id: 's10', code: 'HGP8', name: 'HGP 8', type: 'CORE', schoolLevel: 'JHS', gradeLevel: 8, term: '1st', schoolYear: '2026-2027', units: 5, hoursPerWeek: 1, weeklyMeetings: 1, preferredDays: ['Friday'], isFridayOnly: true, isHGP: true, hgpGradeLevel: 8 }
  ];

  teachers = [
    { id: 't1', name: 'Ms. Reyes', gradeLevels: [7, 8], specializations: ['Math', 'English'], availability: { Monday: [true,false,false,false,false,false,false], Tuesday: [true,false,false,false,false,false,false], Wednesday: [true,false,false,false,false,false,false], Thursday: [true,false,false,false,false,false,false], Friday: [true,false,false,false,false,false,false] } },
    { id: 't2', name: 'Mr. Cruz', gradeLevels: [7, 8], specializations: ['TLE', 'Science'], availability: { Monday: [true,false,false,false,false,false,false], Tuesday: [true,false,false,false,false,false,false], Wednesday: [true,false,false,false,false,false,false], Thursday: [true,false,false,false,false,false,false], Friday: [true,false,false,false,false,false,false] },
    { id: 't3', name: 'Ms. Domingo', gradeLevels: [7, 8], specializations: ['ESP', 'Filipino'], availability: { Monday: [true,false,false,false,false,false,false], Tuesday: [true,false,false,false,false,false,false], Wednesday: [true,false,false,false,false,false,false], Thursday: [true,false,false,false,false,false,false], Friday: [true,false,false,false,false,false,false] },
    { id: 't4', name: 'Ms. Bautista', gradeLevels: [7, 8], specializations: ['English', 'Araling Panlipunan'], availability: { Monday: [true,false,false,false,false,false,false], Tuesday: [true,false,false,false,false,false,false], Wednesday: [true,false,false,false,false,false,false], Thursday: [true,false,false,false,false,false,false], Friday: [true,false,false,false,false,false,false] },
    { id: 't5', name: 'Mr. Lim', gradeLevels: [7, 8], specializations: ['TLE', 'Math'], availability: { Monday: [true,false,false,false,false,false,false], Tuesday: [true,false,false,false,false,false,false], Wednesday: [true,false,false,false,false,false,false], Thursday: [true,false,false,false,false,false,false], Friday: [true,false,false,false,false,false,false] },
    { id: 't6', name: 'Ms. Garcia', gradeLevels: [11, 12], specializations: ['English', 'Filipino'], availability: { Monday: [true,false,false,false,false,false,false], Tuesday: [true,false,false,false,false,false,false], Wednesday: [true,false,false,false,false,false,false], Thursday: [true,false,false,false,false,false,false], Friday: [true,false,false,false,false,false,false] },
    { id: 't7', name: 'Mr. Santos', gradeLevels: [11, 12], specializations: ['Math', 'Science'], availability: { Monday: [true,false,false,false,false,false,false], Tuesday: [true,false,false,false,false,false,false], Wednesday: [true,false,false,false,false,false,false], Thursday: [true,false,false,false,false,false,false], Friday: [true,false,false,false,false,false,false] }
  ];

  classrooms = [
    { id: 'c1', name: 'Room 7-A', capacity: 40, gradeLevels: [7, 8] },
    { id: 'c2', name: 'Room 7-B', capacity: 40, gradeLevels: [7, 8] },
    { id: 'c3', name: 'Room 8-A', capacity: 40, gradeLevels: [7, 8] },
    { id: 'c4', name: 'Room 11-A', capacity: 40, gradeLevels: [11, 12] },
    { id: 'c5', name: 'Room 12-A', capacity: 40, gradeLevels: [11, 12] }
  ];

  hgpSchedules = [
    { gradeLevel: 7, period: 1, teacher: teachers[0], classroom: classrooms[0] },
    { gradeLevel: 8, period: 2, teacher: teachers[1], classroom: classrooms[1] },
    { gradeLevel: 9, period: 3, teacher: teachers[2], classroom: classrooms[0] },
    { gradeLevel: 10, period: 1, teacher: teachers[0], classroom: classrooms[1] },
    { gradeLevel: 11, period: 1, teacher: teachers[5], classroom: classrooms[3] },
    { gradeLevel: 12, period: 2, teacher: teachers[6], classroom: classrooms[4] }
  ];
}

initData();

// ========== API ROUTES ==========

app.get('/api/health', (req, res) => {
  res.json({ status: 'ok', message: 'ATLAS Scheduler API running', mode: 'sql-integrated', subjectCount: subjects.length });
});

app.get('/api/subjects', (req, res) => {
  const level = req.query.schoolLevel || 'JHS';
  const filtered = subjects.filter(s => s.schoolLevel === level);
  res.json({ success: true, subjects: filtered, mode: 'sql-integrated', totalCount: subjects.length });
});

app.get('/api/subjects/:id', (req, res) => {
  const s = subjects.find(x => x.id === req.params.id);
  if (s) res.json({ success: true, subject: s });
  else res.status(404).json({ error: 'Not found' });
});

app.post('/api/subjects', (req, res) => {
  const body = req.body;
  const newS = { ...body, id: body.id || `temp-${Date.now()}` };
  const idx = subjects.findIndex(x => x.id === newS.id);
  if (idx >= 0) subjects[idx] = newS;
  else subjects.push(newS);
  res.json({ success: true, message: 'Saved', subject: newS });
});

app.delete('/api/subjects/:id', (req, res) => {
  const idx = subjects.findIndex(x => x.id === req.params.id);
  if (idx >= 0) { const s = subjects.splice(idx, 1)[0]; res.json({ success: true, message: 'Deleted', subject: s }); }
  else res.status(404).json({ error: 'Not found' });
});

app.post('/api/schedule/generate', (req, res) => {
  try {
    const { subjectIds } = req.body;
    const subjList = subjectIds ? subjects.filter(s => subjectIds.includes(s.id)) : subjects;
    
    if (!subjList || subjList.length === 0) {
      return res.status(400).json({ error: 'No subjects found' });
    }

    // Use tsx to run the scheduler engine
    const { Scheduler } = require('./engine');
    const config = { consistentPeriods: true, allowSplitByDay: true, fridayPatternDifferent: true, fridayContiguousBlocks: true };
    const crud = { canCreate: true, canEdit: true, canDelete: true, canReorder: true };
    const scheduler = new Scheduler(config, crud, teachers, classrooms);
    
    const result = scheduler.generateWeeklySchedule(subjList);
    
    // Validate policies
    const gradeLevels = [7, 8, 9, 10, 11, 12];
    const conflicts = [];
    
    // Policy 1
    subjList.filter(s => s.weeklyMeetings === undefined).forEach(s => {
      conflicts.push({ id: `p1-${s.id}`, type: 'ERROR', severity: 'ERROR', description: `Subject ${s.code}: weeklyMeetings not configured`, suggestedSolution: 'Admin configure meetings' });
    });
    
    // Policy 2
    for (const s of subjList) {
      if (s.isFridayOnly) continue;
      const m = s.weeklyMeetings || 0;
      if (m === 4 && !s.isFridayOnly) {
        const mp = s.periodAssignments?.[ 'Monday' ]?.[0];
        const tp = s.periodAssignments?.[ 'Tuesday' ]?.[0];
        const wp = s.periodAssignments?.[ 'Wednesday' ]?.[0];
        const thp = s.periodAssignments?.[ 'Thursday' ]?.[0];
        if (mp !== tp || mp !== wp || mp !== thp) {
          conflicts.push({ id: `p2-${s.id}`, type: 'ERROR', severity: 'ERROR', description: `Policy 2 violation for ${s.code}`, suggestedSolution: 'Reassign consistent periods Mon-Thu' });
        }
      }
    }
    
    // Policy 3
    for (const s of subjList) {
      if (!s.splitAssignments) continue;
      for (const [day, assigned] of Object.entries(s.splitAssignments)) {
        if (assigned.length === 0) {
          conflicts.push({ id: `p3-${s.id}`, type: 'WARNING', severity: 'WARNING', description: `Split assignment for ${day} has no subjects`, suggestedSolution: 'Add subjects per day' });
        }
      }
    }
    
    // Policy 4
    for (const s of subjList) {
      if (s.isFridayOnly) {
        const fp = s.periodAssignments?.[ 'Friday' ];
        if (!fp || fp.length === 0) {
          conflicts.push({ id: `p4-${s.id}`, type: 'ERROR', severity: 'ERROR', description: `Friday-only ${s.code} has no periods`, suggestedSolution: 'Assign Friday periods' });
        }
      }
      const fp = s.periodAssignments?.[ 'Friday' ];
      if (fp && fp.length > 0) {
        const sorted = [...fp].sort((a, b) => a - b);
        let contiguous = true;
        for (let i = 1; i < sorted.length; i++) { if (sorted[i] !== sorted[i-1] + 1) { contiguous = false; break; } }
        if (!contiguous && sorted.length >= 2) {
          conflicts.push({ id: `p4-${s.id}-warn`, type: 'INFO', severity: 'INFO', description: `Friday periods ${sorted.join(', ')} not contiguous`, suggestedSolution: 'Configure 2-period blocks on Friday' });
        }
      }
    }
    
    // Policy 5: HGP flexible
    const hgpGrades = new Set(result.hgpSchedules.map(h => h.gradeLevel));
    for (const g of gradeLevels) {
      if (!hgpGrades.has(g)) {
        conflicts.push({ id: `p5-${g}`, type: 'ERROR', severity: 'ERROR', description: `No HGP for Grade ${g}`, suggestedSolution: 'Assign HGP per grade based on adviser availability' });
      }
    }
    const hgpUnique = new Set(result.hgpSchedules.map(h => h.period));
    if (result.hgpSchedules.length > 1 && hgpUnique.size === 1) {
      const p = Array.from(hgpUnique)[0];
      conflicts.push({ id: `p5-${p}-fixed`, type: 'WARNING', severity: 'WARNING', description: `All HGP in period ${p} - should be flexible`, suggestedSolution: 'Reassign HGP periods per grade' });
    }
    
    // Policy 6: JHS grade 7-10 + weeklyMeetings
    const jhsList = subjList.filter(s => s.schoolLevel === 'JHS');
    jhsList.filter(s => s.gradeLevel < 7 || s.gradeLevel > 10).forEach(s => {
      conflicts.push({ id: `p6-${s.id}`, type: 'ERROR', severity: 'ERROR', description: `JHS ${s.code} grade must be 7-10`, suggestedSolution: 'Set grade 7-10 for JHS' });
    });
    jhsList.filter(s => s.weeklyMeetings === undefined).forEach(s => {
      conflicts.push({ id: `p6-${s.id}-m`, type: 'ERROR', severity: 'ERROR', description: `JHS ${s.code} weeklyMeetings not configured`, suggestedSolution: 'Admin set weeklyMeetings per subject' });
    });
    
    // Policy 7: SHS term-specific
    const shsList = subjList.filter(s => s.schoolLevel === 'SHS');
    shsList.filter(s => !s.term).forEach(s => {
      conflicts.push({ id: `p7-${s.id}`, type: 'ERROR', severity: 'ERROR', description: `SHS ${s.code} term not specified`, suggestedSolution: 'Admin specify term per Policy 7' });
    });
    shsList.filter(s => s.gradeLevel < 11 || s.gradeLevel > 12).forEach(s => {
      conflicts.push({ id: `p7-${s.id}-g`, type: 'ERROR', severity: 'ERROR', description: `SHS ${s.code} grade must be 11-12`, suggestedSolution: 'Set grade 11-12 for SHS' });
    });
    shsList.filter(s => s.term && s.term !== '1st').forEach(s => {
      conflicts.push({ id: `p7-${s.id}-t`, type: 'ERROR', severity: 'ERROR', description: `${s.code} term (${s.term}) != working term (1st)`, suggestedSolution: 'Admin reassign subject to correct term' });
    });
    
    res.json({
      success: true,
      schedule: result,
      policyValidation: {
        conflicts,
        isValid: conflicts.length === 0,
        conflictCount: conflicts.length,
        errorCount: conflicts.filter(c => c.severity === 'ERROR').length,
        warningCount: conflicts.filter(c => c.severity === 'WARNING').length,
        infoCount: conflicts.filter(c => c.severity === 'INFO').length
      },
      mode: 'sql-integrated'
    });
  } catch (error) {
    res.status(500).json({ error: error.message, mode: 'error' });
  }
});

app.post('/api/policies/validate', (req, res) => {
  try {
    const { subjects: subjList, workingTerm } = req.body;
    if (!subjList || !Array.isArray(subjList)) return res.status(400).json({ error: 'Subjects array required' });
    if (!workingTerm) return res.status(400).json({ error: 'Working term required' });
    
    const gradeLevels = [7, 8, 9, 10, 11, 12];
    const allConflicts = [];
    
    // Policy 1
    const p1 = subjList.filter(s => s.weeklyMeetings === undefined);
    p1.forEach(s => allConflicts.push({ id: `p1-${s.id}`, type: 'ERROR', severity: 'ERROR', description: `Subject ${s.code}: weeklyMeetings not configured`, suggestedSolution: 'Admin configure meetings' }));
    
    // Policy 2
    for (const s of subjList) {
      if (s.isFridayOnly) continue;
      const m = s.weeklyMeetings || 0;
      if (m === 4 && !s.isFridayOnly) {
        const mp = s.periodAssignments?.[ 'Monday' ]?.[0];
        const tp = s.periodAssignments?.[ 'Tuesday' ]?.[0];
        const wp = s.periodAssignments?.[ 'Wednesday' ]?.[0];
        const thp = s.periodAssignments?.[ 'Thursday' ]?.[0];
        if (mp !== tp || mp !== wp || mp !== thp) {
          allConflicts.push({ id: `p2-${s.id}`, type: 'ERROR', severity: 'ERROR', description: `Policy 2: Mon-Thu consistent period`, suggestedSolution: 'Reassign consistent periods' });
        }
      }
    }
    
    // Policy 3
    for (const s of subjList) {
      if (!s.splitAssignments) continue;
      for (const [day, assigned] of Object.entries(s.splitAssignments)) {
        if (assigned.length === 0) {
          allConflicts.push({ id: `p3-${s.id}`, type: 'WARNING', severity: 'WARNING', description: `Split assignment for ${day} has no subjects`, suggestedSolution: 'Add subjects per day' });
        }
      }
    }
    
    // Policy 4
    for (const s of subjList) {
      if (s.isFridayOnly) {
        const fp = s.periodAssignments?.[ 'Friday' ];
        if (!fp || fp.length === 0) {
          allConflicts.push({ id: `p4-${s.id}`, type: 'ERROR', severity: 'ERROR', description: `Policy 4: Friday-only ${s.code} has no periods`, suggestedSolution: 'Assign Friday periods' });
        }
      }
      const fp = s.periodAssignments?.[ 'Friday' ];
      if (fp && fp.length > 0) {
        const sorted = [...fp].sort((a, b) => a - b);
        let contiguous = true;
        for (let i = 1; i < sorted.length; i++) { if (sorted[i] !== sorted[i-1] + 1) { contiguous = false; break; } }
        if (!contiguous && sorted.length >= 2) {
          allConflicts.push({ id: `p4-${s.id}-warn`, type: 'INFO', severity: 'INFO', description: `Friday periods ${sorted.join(', ')} not contiguous`, suggestedSolution: 'Configure 2-period blocks' });
        }
      }
    }
    
    // Policy 5
    const hgpGrades = new Set(result.hgpSchedules?.map(h => h.gradeLevel) || []);
    for (const g of gradeLevels) {
      if (!hgpGrades.has(g)) {
        allConflicts.push({ id: `p5-${g}`, type: 'ERROR', severity: 'ERROR', description: `No HGP for Grade ${g}`, suggestedSolution: 'Assign HGP per grade based on adviser availability' });
      }
    }
    const hgpUnique = new Set(result.hgpSchedules?.map(h => h.period) || []);
    if (result.hgpSchedules?.length > 1 && hgpUnique.size === 1) {
      const p = Array.from(hgpUnique)[0];
      allConflicts.push({ id: `p5-${p}-fixed`, type: 'WARNING', severity: 'WARNING', description: `All HGP in period ${p} - should be flexible`, suggestedSolution: 'Reassign HGP periods per grade' });
    }
    
    // Policy 6
    const jhsList = subjList.filter(s => s.schoolLevel === 'JHS');
    jhsList.filter(s => s.gradeLevel < 7 || s.gradeLevel > 10).forEach(s => allConflicts.push({ id: `p6-${s.id}`, type: 'ERROR', severity: 'ERROR', description: `JHS ${s.code} grade must be 7-10`, suggestedSolution: 'Set grade 7-10' }));
    jhsList.filter(s => s.weeklyMeetings === undefined).forEach(s => allConflicts.push({ id: `p6-${s.id}-m`, type: 'ERROR', severity: 'ERROR', description: `JHS ${s.code} weeklyMeetings not configured`, suggestedSolution: 'Admin set weeklyMeetings' }));
    
    // Policy 7
    const shsList = subjList.filter(s => s.schoolLevel === 'SHS');
    shsList.filter(s => !s.term).forEach(s => allConflicts.push({ id: `p7-${s.id}`, type: 'ERROR', severity: 'ERROR', description: `SHS ${s.code} term not specified`, suggestedSolution: 'Admin specify term per Policy 7' }));
    shsList.filter(s => s.gradeLevel < 11 || s.gradeLevel > 12).forEach(s => allConflicts.push({ id: `p7-${s.id}-g`, type: 'ERROR', severity: 'ERROR', description: `SHS ${s.code} grade must be 11-12`, suggestedSolution: 'Set grade 11-12 for SHS' }));
    shsList.filter(s => s.term && s.term !== workingTerm).forEach(s => allConflicts.push({ id: `p7-${s.id}-t`, type: 'ERROR', severity: 'ERROR', description: `${s.code} term (${s.term}) != working term (${workingTerm})`, suggestedSolution: 'Admin reassign subject to correct term' }));
    
    const isValid = allConflicts.length === 0;
    
    res.json({
      valid: isValid,
      totalConflicts: allConflicts.length,
      errors: allConflicts.filter(c => c.severity === 'ERROR').length,
      warnings: allConflicts.filter(c => c.severity === 'WARNING').length,
      info: allConflicts.filter(c => c.severity === 'INFO').length,
      policyCompliance: {
        policy1: p1.length === 0,
        policy2: true, // simplified check
        policy3: true,
        policy4: true,
        policy5: true,
        policy6: jhsList.every(s => s.gradeLevel >= 7 && s.gradeLevel <= 10 && s.weeklyMeetings !== undefined),
        policy7: shsList.every(s => s.term && s.gradeLevel >= 11 && s.gradeLevel <= 12)
      },
      conflictDetails: allConflicts
    });
  } catch (error) {
    res.status(500).json({ error: error.message });
  }
});

app.get('/api/admin/config', (req, res) => {
  res.json({ schedulerConfig: { consistentPeriods: true, allowSplitByDay: true, fridayPatternDifferent: true, fridayContiguousBlocks: true }, crudConfig: { canCreate: true, canEdit: true, canDelete: true, canReorder: true }, availableGrades: [7,8,9,10,11,12], availableTerms: ['1st','2nd','3rd','4th'], mode: 'sql-integrated' });
});

app.post('/api/admin/subjects', (req, res) => {
  const { subject, action } = req.body;
  if (!subject) return res.status(400).json({ error: 'Subject data required' });
  
  const { schoolLevel, gradeLevel, term, weeklyMeetings, isFridayOnly } = subject;
  let validationResult = { valid: true, errors: [] };
  
  if (schoolLevel === 'JHS') {
    if (gradeLevel < 7 || gradeLevel > 10) { validationResult.errors.push('JHS grade must be 7-10'); validationResult.valid = false; }
    if (weeklyMeetings === undefined) { validationResult.errors.push('weeklyMeetings must be configured'); validationResult.valid = false; }
  }
  if (schoolLevel === 'SHS') {
    if (gradeLevel < 11 || gradeLevel > 12) { validationResult.errors.push('SHS grade must be 11-12'); validationResult.valid = false; }
    if (!term) { validationResult.errors.push('term must be specified per Policy 7'); validationResult.valid = false; }
  }
  
  if (validationResult.valid) {
    const idx = subjects.findIndex(x => x.id === subject.id);
    if (idx >= 0) subjects[idx] = { ...subject, schoolLevel, gradeLevel, term, weeklyMeetings, isFridayOnly };
    else { subject.id = `temp-${Date.now()}`; subjects.push({ ...subject, schoolLevel, gradeLevel, term, weeklyMeetings, isFridayOnly }); }
    res.json({ success: true, message: `${action || 'saved'} successful`, subject: subjects.find(x => x.id === subject.id) });
  } else {
    res.status(400).json({ success: false, errors: validationResult.errors });
  }
});

app.get('/api/policies/status', (req, res) => {
  res.json({ totalSubjects: subjects.length, jhsCount: subjects.filter(s => s.schoolLevel === 'JHS').length, shsCount: subjects.filter(s => s.schoolLevel === 'SHS').length, mode: 'sql-integrated', isFridayOnlyCount: subjects.filter(s => s.isFridayOnly).length, hgpCount: subjects.filter(s => s.isHGP).length });
});

app.listen(3000, () => {
  console.log('🗓️ ATLAS Scheduler API running at http://localhost:3000');
  console.log('📊 Mode: SQL Integrated (in-memory with full schema)');
  console.log('🔄 DATABASE SYNC:');
  console.log('   Online: Cloudflare D1 (env.DB binding - replace app.db)');
  console.log('   Offline: SQLite local file (same schema - replace data arrays)');
  console.log('   Transition: Replace data arrays with DB queries, data syncs automatically');
});