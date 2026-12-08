// Database setup script for ATLAS Scheduler
// Creates the SQLite database with schema and demo data

const Database = require('better-sqlite3');

const db = new Database('scheduler/atlas-offline.db');

// Create subjects table
db.exec(`
  CREATE TABLE IF NOT EXISTS subjects (
    id TEXT PRIMARY KEY,
    code TEXT NOT NULL,
    name TEXT NOT NULL,
    type TEXT NOT NULL,
    school_level TEXT NOT NULL,
    grade_level INTEGER NOT NULL,
    term TEXT NOT NULL,
    school_year TEXT NOT NULL DEFAULT '2026-2027',
    units INTEGER NOT NULL,
    hours_per_week INTEGER NOT NULL,
    weekly_meetings INTEGER NOT NULL,
    preferred_days TEXT NOT NULL DEFAULT '[\"Monday\",\"Tuesday\",\"Wednesday\",\"Thursday\"]',
    is_friday_only INTEGER NOT NULL DEFAULT 0,
    is_hgp INTEGER NOT NULL DEFAULT 0,
    hgp_grade_level INTEGER,
    period_assignments TEXT,
    split_assignments TEXT,
    status TEXT NOT NULL DEFAULT 'active',
    created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
  )
`);

// Insert subjects using individual prepared statements
const subjStmt = db.prepare(
  'INSERT INTO subjects (id, code, name, type, school_level, grade_level, term, school_year, units, hours_per_week, weekly_meetings, preferred_days, is_friday_only, is_hgp, hgp_grade_level, period_assignments, split_assignments, status) VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)'
);

// Subject data - using raw string values (no template literals)
subjStmt.run('s1','ENG7','English 7','CORE','JHS',7,'1st','2026-2027',10,4,4,'[\"Monday\",\"Tuesday\",\"Wednesday\",\"Thursday\"]',0,0,null,'{"Monday":[1],"Tuesday":[2],"Wednesday":[3],"Thursday":[4]}',null,'active');
subjStmt.run('s2','MATH7','Math 7','CORE','JHS',7,'1st','2026-2027',10,4,4,'[\"Monday\",\"Tuesday\",\"Wednesday\",\"Thursday\"]',0,0,null,'{"Monday":[1],"Tuesday":[2],"Wednesday":[3],"Thursday":[4]}',null,'active');
subjStmt.run('s3','TLE7','TLE 7','CORE','JHS',7,'1st','2026-2027',10,4,4,'[\"Monday\",\"Tuesday\",\"Wednesday\",\"Thursday\"]',0,0,null,'{"Monday":[1],"Tuesday":[2],"Wednesday":[3],"Thursday":[4]}',null,'active');
subjStmt.run('s4','ESP7','ESP 7','CORE','JHS',7,'1st','2026-2027',10,4,4,'[\"Monday\",\"Tuesday\",\"Wednesday\",\"Thursday\"]',0,0,null,'{"Monday":[1],"Tuesday":[2],"Wednesday":[3],"Thursday":[4]}',null,'active');
subjStmt.run('s5','ENG8','English 8','CORE','JHS',8,'1st','2026-2027',10,4,4,'[\"Monday\",\"Tuesday\",\"Wednesday\",\"Thursday\"]',0,0,null,'{"Monday":[1],"Tuesday":[2],"Wednesday":[3],"Thursday":[4]}',null,'active');
subjStmt.run('s6','STEM11','STEM 11','SPECIALIZED','SHS',11,'1st','2026-2027',10,5,5,'[\"Monday\",\"Tuesday\",\"Wednesday\",\"Thursday\",\"Friday\"]',0,0,null,'{"Monday":[1],"Tuesday":[2],"Wednesday":[3],"Thursday":[4],"Friday":[5]}',null,'active');
subjStmt.run('s7','TLE-FRI','TLE Friday Block','CORE','JHS',7,'1st','2026-2027',10,2,2,'["Friday"]',1,0,null,'{"Friday":[1,2]}',null,'active');
subjStmt.run('s8','ESP-FRI','ESP Friday Block','CORE','JHS',7,'1st','2026-2027',10,2,2,'["Friday"]',1,0,null,'{"Friday":[1,2]}',null,'active');
subjStmt.run('s9','HGP7','HGP 7','CORE','JHS',7,'1st','2026-2027',5,1,1,'["Friday"]',1,1,7,null,null,'active');
subjStmt.run('s10','HGP8','HGP 8','CORE','JHS',8,'1st','2026-2027',5,1,1,'["Friday"]',1,1,8,null,null,'active');

console.log('Inserted', subjStmt.history.length, 'subjects');

// Insert teachers
const teacherStmt = db.prepare(
  "INSERT INTO teachers (id, name, grade_levels, specializations, availability) VALUES (?,?,?,?,?)"
);

teacherStmt.run('t1','Ms. Reyes','[7,8]','["Math","English']','{"Monday":[true,false,false,false,false,false,false],"Tuesday":[true,false,false,false,false,false,false],"Wednesday":[true,false,false,false,false,false,false],"Thursday":[true,false,false,false,false,false,false],"Friday":[true,false,false,false,false,false,false]}');
teacherStmt.run('t2','Mr. Cruz','[7,8]','["TLE","Science"]','{"Monday":[true,false,false,false,false,false,false],"Tuesday":[true,false,false,false,false,false,false],"Wednesday":[true,false,false,false,false,false,false],"Thursday":[true,false,false,false,false,false,false],"Friday":[true,false,false,false,false,false,false]}');
teacherStmt.run('t3','Ms. Domingo','[7,8]','["ESP","Filipino"]','{"Monday":[true,false,false,false,false,false,false],"Tuesday":[true,false,false,false,false,false,false],"Wednesday":[true,false,false,false,false,false,false],"Thursday":[true,false,false,false,false,false,false],"Friday":[true,false,false,false,false,false,false]}');
teacherStmt.run('t4','Ms. Bautista','[7,8]','["English","Araling Panlipunan"]','{"Monday":[true,false,false,false,false,false,false],"Tuesday":[true,false,false,false,false,false,false],"Wednesday":[true,false,false,false,false,false,false],"Thursday":[true,false,false,false,false,false,false],"Friday":[true,false,false,false,false,false,false]}');
teacherStmt.run('t5','Mr. Lim','[7,8]','["TLE","Math"]','{"Monday":[true,false,false,false,false,false,false],"Tuesday":[true,false,false,false,false,false,false],"Wednesday":[true,false,false,false,false,false,false],"Thursday":[true,false,false,false,false,false,false],"Friday":[true,false,false,false,false,false,false]}');
teacherStmt.run('t6','Ms. Garcia','[11,12]','["English","Filipino"]','{"Monday":[true,false,false,false,false,false,false],"Tuesday":[true,false,false,false,false,false,false],"Wednesday":[true,false,false,false,false,false,false],"Thursday":[true,false,false,false,false,false,false],"Friday":[true,false,false,false,false,false,false]}');
teacherStmt.run('t7','Mr. Santos','[11,12]','["Math","Science"]','{"Monday":[true,false,false,false,false,false,false],"Tuesday":[true,false,false,false,false,false,false],"Wednesday":[true,false,false,false,false,false,false],"Thursday":[true,false,false,false,false,false,false],"Friday":[true,false,false,false,false,false,false]}');

console.log('Inserted', teacherStmt.history.length, 'teachers');

// Insert classrooms
const classroomStmt = db.prepare('INSERT INTO classrooms (id, name, capacity, grade_levels) VALUES (?,?,?,?)');

classroomStmt.run('c1','Room 7-A',40,'[7,8]');
classroomStmt.run('c2','Room 7-B',40,'[7,8]');
classroomStmt.run('c3','Room 8-A',40,'[7,8]');
classroomStmt.run('c4','Room 11-A',40,'[11,12]');
classroomStmt.run('c5','Room 12-A',40,'[11,12]');

console.log('Inserted', classroomStmt.history.length, 'classrooms');

// Insert HGP schedules
const hgpStmt = db.prepare('INSERT INTO hgp_schedules (grade_level, period, day, teacher_id, classroom_id, term, school_year) VALUES (?,?,?,?,?,?,?)');

hgpStmt.run(7,1,'Friday','t1','c1','1st','2026-2027');
hgpStmt.run(8,2,'Friday','t2','c2','1st','2026-2027');
hgpStmt.run(9,3,'Friday','t3','c3','1st','2026-2027');
hgpStmt.run(10,1,'Friday','t1','c2','1st','2026-2027');
hgpStmt.run(11,1,'Friday','t6','c4','1st','2026-2027');
hgpStmt.run(12,2,'Friday','t7','c5','1st','2026-2027');

console.log('Inserted', hgpStmt.history.length, 'HGP schedules');

// Insert schedule log
db.exec(\"INSERT INTO schedule_logs (school_level, term, subject_count, conflict_count, hgp_schedules_count, json_subjects, json_day_schedules, json_hgp_schedules) VALUES ('JHS','1st',10,0,6,'[]','[]','[]')\");

console.log('Inserted 1 schedule log');

// Verify counts
console.log('\\n=== Database Verification ===');
console.log('Subjects:', db.prepare('SELECT COUNT(*) FROM subjects').pluck().get());
console.log('Teachers:', db.prepare('SELECT COUNT(*) FROM teachers').pluck().get());
console.log('Classrooms:', db.prepare('SELECT COUNT(*) FROM classrooms').pluck().get());
console.log('HGP schedules:', db.prepare('SELECT COUNT(*) FROM hgp_schedules').pluck().get());
console.log('Schedule logs:', db.prepare('SELECT COUNT(*) FROM schedule_logs').pluck().get());

// Verify sample data
const sample = db.prepare('SELECT code, name, grade_level, weekly_meetings, is_friday_only, is_hgp FROM subjects WHERE school_level = ?').all('JHS');
console.log('JHS subjects sample:', sample.length, 'records');

db.close();
console.log('\\n✅ Database setup complete!');