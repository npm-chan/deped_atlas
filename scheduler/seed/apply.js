// Build an ATLAS snapshot from the database.sql records and import it.
const teachers = require('./teachers');
const sections = require('./sections');
const subjects = require('./subjects');

const ROOMS = {
  RM1: 'Main Building',
  RM2: 'Grade 7 - Building',
  RM3: 'SHS Building',
  RM4: 'JHS Building',
  RM5: 'Grade 8 - Building',
  RM6: 'Grade 9 - Building',
  RM7: 'Grade 10 - Building'
};
const TERMS = { TM1: '1st', TM2: '2nd', TM3: '3rd' };
const DAYS = {
  'mon-thu': ['Monday', 'Tuesday', 'Wednesday', 'Thursday'],
  'mon-fri': ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday'],
  'friday-only': ['Friday']
};

const teacherRecords = teachers.map(([id, name, employeeId, specs, weeklyHours, role]) => ({
  id,
  name,
  employeeId,
  department: /^SHS|senior/i.test(role) ? 'Senior High School' : 'Junior High School',
  role,
  learningArea: specs[0] || 'Unspecified',
  specializations: specs,
  weeklyHours,
  gradeLevels: [],
  status: 'Full-time'
}));

const sectionRecords = sections.map(([id, name, grade, roomId, sectionType, program, shift, strand]) => ({
  id,
  name,
  grade,
  schoolLevel: grade >= 11 ? 'SHS' : 'JHS',
  adviserName: 'Unassigned',
  room: ROOMS[roomId] || roomId,
  shift: shift === 'PM' ? 'Afternoon' : 'Morning',
  strand: strand || null,
  program: program === 'RFS' ? 'RFS' : sectionType === 'Special Program' ? 'ESPS/STEP' : 'Regular'
}));

const subjectRecords = subjects.map(([id, code, name, grade, term, hours, type, program, area, days, strand]) => {
  const preferredDays = DAYS[days] || DAYS['mon-thu'];
  return {
    id,
    code,
    name,
    type,
    schoolLevel: grade >= 11 ? 'SHS' : 'JHS',
    gradeLevel: grade,
    term: TERMS[term] || '1st',
    schoolYear: '2026-2027',
    units: 1,
    hoursPerWeek: hours,
    weeklyMeetings: preferredDays.length,
    preferredDays,
    isFridayOnly: days === 'friday-only',
    strand: strand || null,
    program,
    learningArea: area || null
  };
});

const snapshot = {
  schoolName: 'ATLAS National High School',
  schoolYear: '2026–2027',
  term: '3rd',
  source: 'database.sql',
  teachers: teacherRecords,
  sections: sectionRecords,
  subjects: subjectRecords
};

const url = process.argv[2] || 'https://atlas-scheduler-lwjdft-preview.freebuff.site/api/admin/import';
fetch(url, {
  method: 'POST',
  headers: { 'Content-Type': 'application/json' },
  body: JSON.stringify({ snapshot, fileName: 'database.sql' })
})
  .then(async response => {
    const text = await response.text();
    console.log('status', response.status);
    console.log(text.slice(0, 800));
    if (!response.ok) process.exitCode = 1;
  })
  .catch(error => {
    console.error(error.message);
    process.exitCode = 1;
  });
