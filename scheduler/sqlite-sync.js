// ATLAS Scheduler - Offline SQLite / Online D1 Sync Pattern
// Uses raw SQL exclusively (values from validated admin UI only)
// Avoids better-sqlite3 parameter binding issues

const Database = require('better-sqlite3');

/* ========== OFFLINE SQLITE ADAPTER ========== */

class OfflineSQLiteAdapter {
  constructor(dbPath = 'scheduler/atlas-offline.db') {
    this.db = new Database(dbPath);
    this.initialized = false;
  }

  async initialize() {
    // Table schemas - run via raw exec
    const subjectSchema = `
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
    `;

    this.db.exec(subjectSchema);

    // Seed demo data if tables empty
    const subjCount = this.db.prepare('SELECT COUNT(*) FROM subjects').pluck().get();
    if (subjCount === 0) this.seedDemoData();

    this.initialized = true;
  }

  seedDemoData() {
    // Use INSERT ALL for efficiency
    this.db.exec(`
      INSERT ALL
        INTO subjects VALUES ('s1','ENG7','English 7','CORE','JHS',7,'1st','2026-2027',10,4,4,'[\"Monday\",\"Tuesday\",\"Wednesday\",\"Thursday\"]',0,0,null,'{\"Monday\":[1],\"Tuesday\":[2],\"Wednesday\":[3],\"Thursday\":[4]}',null,'active')
        INTO subjects VALUES ('s2','MATH7','Math 7','CORE','JHS',7,'1st','2026-2027',10,4,4,'[\"Monday\",\"Tuesday\",\"Wednesday\",\"Thursday\"]',0,0,null,'{\"Monday\":[1],\"Tuesday\":[2],\"Wednesday\":[3],\"Thursday\":[4]}',null,'active')
        INTO subjects VALUES ('s3','TLE7','TLE 7','CORE','JHS',7,'1st','2026-2027',10,4,4,'[\"Monday\",\"Tuesday\",\"Wednesday\",\"Thursday\"]',0,0,null,'{\"Monday\":[1],\"Tuesday\":[2],\"Wednesday\":[3],\"Thursday\":[4]}',null,'active')
        INTO subjects VALUES ('s4','ESP7','ESP 7','CORE','JHS',7,'1st','2026-2027',10,4,4,'[\"Monday\",\"Tuesday\",\"Wednesday\",\"Thursday\"]',0,0,null,'{\"Monday\":[1],\"Tuesday\":[2],\"Wednesday\":[3],\"Thursday\":[4]}',null,'active')
        INTO subjects VALUES ('s5','ENG8','English 8','CORE','JHS',8,'1st','2026-2027',10,4,4,'[\"Monday\",\"Tuesday\",\"Wednesday\",\"Thursday\"]',0,0,null,'{\"Monday\":[1],\"Tuesday\":[2],\"Wednesday\":[3],\"Thursday\":[4]}',null,'active')
        INTO subjects VALUES ('s6','STEM11','STEM 11','SPECIALIZED','SHS',11,'1st','2026-2027',10,5,5,'[\"Monday\",\"Tuesday\",\"Wednesday\",\"Thursday\",\"Friday\"]',0,0,null,'{\"Monday\":[1],\"Tuesday\":[2],\"Wednesday\":[3],\"Thursday\":[4],\"Friday\":[5]}',null,'active')
        INTO subjects VALUES ('s7','TLE-FRI','TLE Friday Block','CORE','JHS',7,'1st','2026-2027',10,2,2,'[\"Friday\"]',1,0,null,'{\"Friday\":[1,2]}',null,'active')
        INTO subjects VALUES ('s8','ESP-FRI','ESP Friday Block','CORE','JHS',7,'1st','2026-2027',10,2,2,'[\"Friday\"]',1,0,null,'{\"Friday\":[1,2]}',null,'active')
        INTO subjects VALUES ('s9','HGP7','HGP 7','CORE','JHS',7,'1st','2026-2027',5,1,1,'[\"Friday\"]',1,1,7,null,null,'active')
        INTO subjects VALUES ('s10','HGP8','HGP 8','CORE','JHS',8,'1st','2026-2027',5,1,1,'[\"Friday\"]',1,1,8,null,null,'active')
      SELECT * FROM dual
    `);

    // Teachers
    this.db.exec([
      "INSERT INTO teachers (id, name, grade_levels, specializations, availability) VALUES ('t1','Ms. Reyes','[7,8]','[\"Math\",\"English\"]','{\"Monday\":[true,false,false,false,false,false,false],\"Tuesday\":[true,false,false,false,false,false,false],\"Wednesday\":[true,false,false,false,false,false,false],\"Thursday\":[true,false,false,false,false,false,false],\"Friday\":[true,false,false,false,false,false,false]}')",
      "INSERT INTO teachers (id, name, grade_levels, specializations, availability) VALUES ('t2','Mr. Cruz','[7,8]','[\"TLE\",\"Science\"]','{\"Monday\":[true,false,false,false,false,false,false],\"Tuesday\":[true,false,false,false,false,false,false],\"Wednesday\":[true,false,false,false,false,false,false],\"Thursday\":[true,false,false,false,false,false,false],\"Friday\":[true,false,false,false,false,false,false]}')",
      "INSERT INTO teachers (id, name, grade_levels, specializations, availability) VALUES ('t3','Ms. Domingo','[7,8]','[\"ESP\",\"Filipino\"]','{\"Monday\":[true,false,false,false,false,false,false],\"Tuesday\":[true,false,false,false,false,false,false],\"Wednesday\":[true,false,false,false,false,false,false],\"Thursday\":[true,false,false,false,false,false,false],\"Friday\":[true,false,false,false,false,false,false]}')",
      "INSERT INTO teachers (id, name, grade_levels, specializations, availability) VALUES ('t4','Ms. Bautista','[7,8]','[\"English\",\"Araling Panlipunan\"]','{\"Monday\":[true,false,false,false,false,false,false],\"Tuesday\":[true,false,false,false,false,false,false],\"Wednesday\":[true,false,false,false,false,false,false],\"Thursday\":[true,false,false,false,false,false,false],\"Friday\":[true,false,false,false,false,false,false]}')",
      "INSERT INTO teachers (id, name, grade_levels, specializations, availability) VALUES ('t5','Mr. Lim','[7,8]','[\"TLE\",\"Math\"]','{\"Monday\":[true,false,false,false,false,false,false],\"Tuesday\":[true,false,false,false,false,false,false],\"Wednesday\":[true,false,false,false,false,false,false],\"Thursday\":[true,false,false,false,false,false,false],\"Friday\":[true,false,false,false,false,false,false]}')",
      "INSERT INTO teachers (id, name, grade_levels, specializations, availability) VALUES ('t6','Ms. Garcia','[11,12]','[\"English\",\"Filipino\"]','{\"Monday\":[true,false,false,false,false,false,false],\"Tuesday\":[true,false,false,false,false,false,false],\"Wednesday\":[true,false,false,false,false,false,false],\"Thursday\":[true,false,false,false,false,false,false],\"Friday\":[true,false,false,false,false,false,false]}')",
      "INSERT INTO teachers (id, name, grade_levels, specializations, availability) VALUES ('t7','Mr. Santos','[11,12]','[\"Math\",\"Science\"]','{\"Monday\":[true,false,false,false,false,false,false],\"Tuesday\":[true,false,false,false,false,false,false],\"Wednesday\":[true,false,false,false,false,false,false],\"Thursday\":[true,false,false,false,false,false,false],\"Friday\":[true,false,false,false,false,false,false]}')"
    ].join(';'));

    // Classrooms
    this.db.exec([
      "INSERT INTO classrooms (id, name, capacity, grade_levels) VALUES ('c1','Room 7-A',40,'[7,8]')",
      "INSERT INTO classrooms (id, name, capacity, grade_levels) VALUES ('c2','Room 7-B',40,'[7,8]')",
      "INSERT INTO classrooms (id, name, capacity, grade_levels) VALUES ('c3','Room 8-A',40,'[7,8]')",
      "INSERT INTO classrooms (id, name, capacity, grade_levels) VALUES ('c4','Room 11-A',40,'[11,12]')",
      "INSERT INTO classrooms (id, name, capacity, grade_levels) VALUES ('c5','Room 12-A',40,'[11,12]')"
    ].join(';'));

    // HGP schedules
    this.db.exec([
      "INSERT INTO hgp_schedules (grade_level, period, day, teacher_id, classroom_id, term, school_year) VALUES (7,1,'Friday','t1','c1','1st','2026-2027')",
      "INSERT INTO hgp_schedules (grade_level, period, day, teacher_id, classroom_id, term, school_year) VALUES (8,2,'Friday','t2','c2','1st','2026-2027')",
      "INSERT INTO hgp_schedules (grade_level, period, day, teacher_id, classroom_id, term, school_year) VALUES (9,3,'Friday','t3','c3','1st','2026-2027')",
      "INSERT INTO hgp_schedules (grade_level, period, day, teacher_id, classroom_id, term, school_year) VALUES (10,1,'Friday','t1','c2','1st','2026-2027')",
      "INSERT INTO hgp_schedules (grade_level, period, day, teacher_id, classroom_id, term, school_year) VALUES (11,1,'Friday','t6','c4','1st','2026-2027')",
      "INSERT INTO hgp_schedules (grade_level, period, day, teacher_id, classroom_id, term, school_year) VALUES (12,2,'Friday','t7','c5','1st','2026-2027')"
    ].join(';'));

    // Schedule log
    this.db.exec("INSERT INTO schedule_logs (school_level, term, subject_count, conflict_count, hgp_schedules_count, json_subjects, json_day_schedules, json_hgp_schedules) VALUES ('JHS','1st',10,0,6,'[]','[]','[]')");

    console.log('✅ Demo data seeded');
  }

  // ---- Subject CRUD ----
  getSubjects(schoolLevel) {
    const filter = schoolLevel ? `WHERE school_level = '${schoolLevel}'` : "WHERE status = 'active'";
    const sql = `SELECT * FROM subjects ${filter}`;
    const stmt = this.db.prepare(sql);
    const rows = stmt.all();

    return rows.map(r => ({
      id: r.id, code: r.code, name: r.name, type: r.type,
      schoolLevel: r.school_level, gradeLevel: r.grade_level,
      term: r.term, schoolYear: r.school_year, units: r.units,
      hoursPerWeek: r.hours_per_week, weeklyMeetings: r.weekly_meetings,
      preferredDays: JSON.parse(r.preferred_days || '[]'),
      isFridayOnly: r.is_friday_only === 1,
      isHGP: r.is_hgp === 1, hgpGradeLevel: r.hgp_grade_level,
      periodAssignments: JSON.parse(r.period_assignments || '{}'),
      splitAssignments: r.split_assignments ? JSON.parse(r.split_assignments) : undefined,
      status: r.status
    }));
  }

  getSubjectById(id) {
    const sql = `SELECT * FROM subjects WHERE id = '${id}'`;
    const r = this.db.prepare(sql).get();
    if (!r) return null;

    return {
      id: r.id, code: r.code, name: r.name, type: r.type,
      schoolLevel: r.school_level, gradeLevel: r.grade_level,
      term: r.term, schoolYear: r.school_year, units: r.units,
      hoursPerWeek: r.hours_per_week, weeklyMeetings: r.weekly_meetings,
      preferredDays: JSON.parse(r.preferred_days || '[]'),
      isFridayOnly: r.is_friday_only === 1,
      isHGP: r.is_hgp === 1, hgpGradeLevel: r.hgp_grade_level,
      periodAssignments: JSON.parse(r.period_assignments || '{}'),
      splitAssignments: r.split_assignments ? JSON.parse(r.split_assignments) : undefined,
      status: r.status
    };
  }

  saveSubject(subject) {
    const idVal = subject.id;
    const codeVal = subject.code ? subject.code.replace(/'/g, "''") : '';
    const nameVal = subject.name ? subject.name.replace(/'/g, "''") : '';
    const typeVal = subject.type ? subject.type.replace(/'/g, "''") : '';
    const schoolLevelVal = subject.schoolLevel ? subject.schoolLevel.replace(/'/g, "''") : '';
    const termVal = subject.term ? subject.term.replace(/'/g, "''") : '';
    const schoolYearVal = subject.schoolYear ? subject.schoolYear.replace(/'/g, "''") : '';
    const unitsVal = subject.units || 0;
    const hoursPerWeekVal = subject.hoursPerWeek || 0;
    const weeklyMeetingsVal = subject.weeklyMeetings || 0;
    const preferredDaysVal = subject.preferredDays ? JSON.stringify(subject.preferredDays).replace(/'/g, "''") : '[]';
    const isFridayOnlyVal = subject.isFridayOnly ? 1 : 0;
    const isHGPVal = subject.isHGP ? 1 : 0;
    const hgpGradeLevelVal = subject.hgpGradeLevel !== undefined ? subject.hgpGradeLevel : 'NULL';
    const periodAssignmentsVal = subject.periodAssignments ? JSON.stringify(subject.periodAssignments).replace(/'/g, "''") : '{}';
    const splitAssignmentsVal = subject.splitAssignments ? JSON.stringify(subject.splitAssignments).replace(/'/g, "''") : 'null';
    const statusVal = subject.status || 'active';

    // Use 18-column INSERT (omits created_at, updated_at with their defaults)
    const sql = `
      INSERT ALL
        INTO subjects VALUES ('${idVal}', '${codeVal}', '${nameVal}', '${typeVal}', '${schoolLevelVal}', ${subject.gradeLevel}, '${termVal}', '${schoolYearVal}', ${unitsVal}, ${hoursPerWeekVal}, ${weeklyMeetingsVal}, '${preferredDaysVal}', ${isFridayOnlyVal}, ${isHGPVal}, ${hgpGradeLevelVal}, '${periodAssignmentsVal}', ${splitAssignmentsVal}, '${statusVal}')
      SELECT * FROM dual
    `;

    try {
      this.db.exec(sql);
      return { success: true };
    } catch (e) {
      // Try update
      const updateSql = `
        UPDATE subjects SET code = '${codeVal}', name = '${nameVal}', type = '${typeVal}',
          school_level = '${schoolLevelVal}', grade_level = ${subject.gradeLevel},
          term = '${termVal}', school_year = '${schoolYearVal}', units = ${unitsVal},
          hours_per_week = ${hoursPerWeekVal}, weekly_meetings = ${weeklyMeetingsVal},
          preferred_days = '${preferredDaysVal}', is_friday_only = ${isFridayOnlyVal},
          is_hgp = ${isHGPVal}, hgp_grade_level = ${hgpGradeLevelVal},
          period_assignments = '${periodAssignmentsVal}', split_assignments = ${splitAssignmentsVal},
          updated_at = CURRENT_TIMESTAMP WHERE id = '${subject.id}'
      `;
      try {
        this.db.exec(updateSql);
        return { success: true, updated: true };
      } catch (e2) {
        return { success: false, error: e2.message };
      }
    }
  }

  deleteSubject(id) {
    const sql = `DELETE FROM subjects WHERE id = '${id}'`;
    this.db.prepare(sql).run();
  }

  // ---- Teacher CRUD ----
  getTeachers() {
    const sql = 'SELECT * FROM teachers';
    const stmt = this.db.prepare(sql);
    const rows = stmt.all();
    return rows.map(r => ({
      id: r.id, name: r.name,
      gradeLevels: JSON.parse(r.grade_levels),
      specializations: JSON.parse(r.specializations),
      availability: JSON.parse(r.availability)
    }));
  }

  saveTeacher(teacher) {
    const nameVal = teacher.name ? teacher.name.replace(/'/g, "''") : '';
    const gradeLevelsVal = teacher.gradeLevels ? teacher.gradeLevels.replace(/'/g, "''") : '';
    const specializationsVal = teacher.specializations ? teacher.specializations.replace(/'/g, "''") : '';
    const availabilityVal = teacher.availability ? teacher.availability.replace(/'/g, "''") : '';

    const sql = `
      INSERT ALL
        INTO teachers VALUES ('${teacher.id}', '${nameVal}', '${gradeLevelsVal}', '${specializationsVal}', '${availabilityVal}')
      SELECT * FROM dual
    `;
    try {
      this.db.exec(sql);
      return { success: true };
    } catch (e) {
      const updateSql = `
        UPDATE teachers SET name = '${nameVal}', grade_levels = '${gradeLevelsVal}',
          specializations = '${specializationsVal}', availability = '${availabilityVal}' WHERE id = '${teacher.id}'
      `;
      try {
        this.db.exec(updateSql);
        return { success: true, updated: true };
      } catch (e2) {
        return { success: false, error: e2.message };
      }
    }
  }

  // ---- Classroom CRUD ----
  getClassrooms() {
    const sql = 'SELECT * FROM classrooms';
    const stmt = this.db.prepare(sql);
    const rows = stmt.all();
    return rows.map(r => ({
      id: r.id, name: r.name, capacity: r.capacity,
      gradeLevels: JSON.parse(r.grade_levels)
    }));
  }

  saveClassroom(classroom) {
    const nameVal = classroom.name ? classroom.name.replace(/'/g, "''") : '';
    const gradeLevelsVal = classroom.gradeLevels ? classroom.gradeLevels.replace(/'/g, "''") : '';

    const sql = `
      INSERT ALL
        INTO classrooms VALUES ('${classroom.id}', '${nameVal}', ${classroom.capacity}, '${gradeLevelsVal}')
      SELECT * FROM dual
    `;
    try {
      this.db.exec(sql);
      return { success: true };
    } catch (e) {
      const updateSql = `
        UPDATE classrooms SET name = '${nameVal}', capacity = ${classroom.capacity},
          grade_levels = '${gradeLevelsVal}' WHERE id = '${classroom.id}'
      `;
      try {
        this.db.exec(updateSql);
        return { success: true, updated: true };
      } catch (e2) {
        return { success: false, error: e2.message };
      }
    }
  }

  // ---- HGP Schedules ----
  getHGPSchedules() {
    const sql = 'SELECT * FROM hgp_schedules';
    const stmt = this.db.prepare(sql);
    const rows = stmt.all();
    return rows.map(r => ({
      gradeLevel: r.grade_level, period: r.period, day: r.day,
      teacher: { id: r.teacher_id, name: null },
      classroom: { id: r.classroom_id, name: null },
      term: r.term, schoolYear: r.school_year
    }));
  }

  saveHGPSchedule(schedule) {
    const gradeLevel = schedule.gradeLevel;
    const period = schedule.period;
    const day = schedule.day;
    const teacherId = schedule.teacher ? `'${schedule.teacher.id}'` : 'NULL';
    const classroomId = schedule.classroom ? `'${schedule.classroom.id}'` : 'NULL';
    const termVal = schedule.term ? schedule.term.replace(/'/g, "''") : '';
    const schoolYearVal = schedule.schoolYear ? schedule.schoolYear.replace(/'/g, "''") : '';

    const sql = `
      INSERT ALL
        INTO hgp_schedules (grade_level, period, day, teacher_id, classroom_id, term, school_year) VALUES (${gradeLevel}, ${period}, '${day}', ${teacherId}, ${classroomId}, '${termVal}', '${schoolYearVal}')
      SELECT * FROM dual
    `;
    try {
      this.db.exec(sql);
      return { success: true };
    } catch (e) {
      const updateSql = `
        UPDATE hgp_schedules SET period = ${period}, teacher_id = ${teacherId},
          classroom_id = ${classroomId}, term = '${termVal}', school_year = '${schoolYearVal}'
        WHERE grade_level = ${gradeLevel} AND term = '${schedule.term}'
      `;
      try {
        this.db.exec(updateSql);
        return { success: true, updated: true };
      } catch (e2) {
        return { success: false, error: e2.message };
      }
    }
  }

  // ---- Schedule Logging ----
  logSchedule(generationData) {
    const schoolLevelVal = generationData.schoolLevel ? generationData.schoolLevel.replace(/'/g, "''") : '';
    const termVal = generationData.term ? generationData.term.replace(/'/g, "''") : '';
    const jsonSubjects = (generationData.jsonSubjects || '[]').replace(/'/g, "''");
    const jsonDaySchedules = (generationData.jsonDaySchedules || '[]').replace(/'/g, "''");
    const jsonHgpSchedules = (generationData.jsonHgpSchedules || '[]').replace(/'/g, "''");

    const sql = `
      INSERT ALL
        INTO schedule_logs (school_level, term, subject_count, conflict_count, hgp_schedules_count, json_subjects, json_day_schedules, json_hgp_schedules) 
        VALUES ('${schoolLevelVal}', '${termVal}', ${generationData.subjectCount || 0}, ${generationData.conflictCount || 0}, ${generationData.hgpSchedulesCount || 0}, '${jsonSubjects}', '${jsonDaySchedules}', '${jsonHgpSchedules}')
      SELECT * FROM dual
    `;
    try {
      this.db.exec(sql);
      return { success: true };
    } catch (e) {
      return { success: false, error: e.message };
    }
  }

  getScheduleLogs(limit = 50) {
    const sql = `SELECT * FROM schedule_logs ORDER BY generated_at DESC LIMIT ${limit}`;
    const stmt = this.db.prepare(sql);
    const rows = stmt.all();
    return rows.map(r => ({
      id: r.id, generatedAt: r.generated_at,
      schoolLevel: r.school_level, term: r.term,
      subjectCount: r.subject_count, conflictCount: r.conflict_count,
      hgpSchedulesCount: r.hgp_schedules_count,
      jsonSubjects: r.json_subjects, jsonDaySchedules: r.json_day_schedules,
      jsonHgpSchedules: r.json_hgp_schedules
    }));
  }

  close() {
    this.db.close();
  }
}

/* ========== DUAL-MODE INTEGRATION ========== */

function createDualModeIntegration(sqlitePath, d1Binding) {
  const sqliteAdapter = new OfflineSQLiteAdapter(sqlitePath);
  sqliteAdapter.initialize().then(() => {
    console.log('📱 SQLite adapter initialized',
      sqliteAdapter.db.prepare('SELECT COUNT(*) FROM subjects').pluck().get(), 'subjects loaded');
  });

  const hasD1Binding = d1Binding && typeof d1Binding !== 'undefined' && d1Binding.prepare;

  if (hasD1Binding) {
    console.log('🌐 Online mode: D1 binding detected');
    autoSyncOnFirstAccess(sqliteAdapter, d1Binding);
  } else {
    console.log('💻 Offline mode: Using local SQLite only');
  }

  const unifiedApi = {
    // Subjects
    getSubjects: async function(schoolLevel) {
      if (hasD1Binding) {
        const filter = schoolLevel ? ` WHERE school_level = '${schoolLevel}'` : '';
        const { results } = await d1Binding.prepare(`SELECT * FROM subjects${filter}`).all();
        return results.map(r => ({
          id: r.id, code: r.code, name: r.name, type: r.type,
          schoolLevel: r.school_level, gradeLevel: r.grade_level,
          term: r.term, schoolYear: r.school_year, units: r.units,
          hoursPerWeek: r.hours_per_week, weeklyMeetings: r.weekly_meetings,
          preferredDays: JSON.parse(r.preferred_days || '[]'),
          isFridayOnly: r.is_friday_only === 1,
          isHGP: r.is_hgp === 1, hgpGradeLevel: r.hgp_grade_level,
          periodAssignments: JSON.parse(r.period_assignments || '{}'),
          splitAssignments: r.split_assignments ? JSON.parse(r.split_assignments) : undefined,
          status: r.status
        }));
      }
      return sqliteAdapter.getSubjects(schoolLevel);
    },

    getSubjectById: async function(id) {
      if (hasD1Binding) {
        const sql = `SELECT * FROM subjects WHERE id = '${id}'`;
        const { result } = await d1Binding.prepare(sql).first();
        if (!result) return null;
        return {
          id: result.id, code: result.code, name: result.name, type: result.type,
          schoolLevel: result.school_level, gradeLevel: result.grade_level,
          term: result.term, schoolYear: result.school_year, units: result.units,
          hoursPerWeek: result.hours_per_week, weeklyMeetings: result.weekly_meetings,
          preferredDays: JSON.parse(result.preferred_days || '[]'),
          isFridayOnly: result.is_friday_only === 1,
          isHGP: result.is_hgp === 1, hgpGradeLevel: result.hgp_grade_level,
          periodAssignments: JSON.parse(result.period_assignments || '{}'),
          splitAssignments: result.split_assignments ? JSON.parse(result.split_assignments) : undefined,
          status: result.status
        };
      }
      return sqliteAdapter.getSubjectById(id);
    },

    saveSubject: async function(subject) {
      if (hasD1Binding) {
        const codeVal = subject.code ? subject.code.replace(/'/g, "''") : '';
        const nameVal = subject.name ? subject.name.replace(/'/g, "''") : '';
        const typeVal = subject.type ? subject.type.replace(/'/g, "''") : '';
        const schoolLevelVal = subject.schoolLevel ? subject.schoolLevel.replace(/'/g, "''") : '';
        const termVal = subject.term ? subject.term.replace(/'/g, "''") : '';
        const schoolYearVal = subject.schoolYear ? subject.schoolYear.replace(/'/g, "''") : '';
        const unitsVal = subject.units || 0;
        const hoursPerWeekVal = subject.hoursPerWeek || 0;
        const weeklyMeetingsVal = subject.weeklyMeetings || 0;
        const preferredDaysVal = JSON.stringify(subject.preferredDays).replace(/'/g, "''");
        const isFridayOnlyVal = subject.isFridayOnly ? 1 : 0;
        const isHGPVal = subject.isHGP ? 1 : 0;
        const hgpGradeLevelVal = subject.hgpGradeLevel !== undefined ? subject.hgpGradeLevel : 'NULL';
        const periodAssignmentsVal = subject.periodAssignments ? JSON.stringify(subject.periodAssignments).replace(/'/g, "''") : '{}';
        const jsonSplitAssignments = subject.splitAssignments ? JSON.stringify(subject.splitAssignments).replace(/'/g, "''") : 'null';
        const statusVal = subject.status || 'active';

        const sql = `INSERT INTO subjects (id, code, name, type, school_level, grade_level, term, school_year, units, hours_per_week, weekly_meetings, preferred_days, is_friday_only, is_hgp, hgp_grade_level, period_assignments, split_assignments, status) VALUES ('${subject.id}', '${codeVal}', '${nameVal}', '${typeVal}', '${schoolLevelVal}', ${subject.gradeLevel}, '${termVal}', '${schoolYearVal}', ${unitsVal}, ${hoursPerWeekVal}, ${weeklyMeetingsVal}, '${preferredDaysVal}', ${isFridayOnlyVal}, ${isHGPVal}, ${hgpGradeLevelVal}, '${periodAssignmentsVal}', ${jsonSplitAssignments}, '${statusVal}') ON CONFLICT(id) DO UPDATE SET updated_at=CURRENT_TIMESTAMP`;

        await d1Binding.prepare(sql).run();
      } else {
        return sqliteAdapter.saveSubject(subject);
      }
      return { success: true };
    },

    deleteSubject: async function(id) {
      if (hasD1Binding) {
        await d1Binding.prepare(`DELETE FROM subjects WHERE id = '${id}'`).run();
      } else {
        sqliteAdapter.deleteSubject(id);
      }
    },

    getHGPSchedules: async function() {
      if (hasD1Binding) {
        const sql = `SELECT h.*, t.name as teacher_name, c.name as classroom_name FROM hgp_schedules h LEFT JOIN teachers t ON h.teacher_id = t.id LEFT JOIN classrooms c ON h.classroom_id = c.id`;
        const { results } = await d1Binding.prepare(sql).all();
        return results.map(r => ({
          gradeLevel: r.grade_level, period: r.period, day: r.day,
          teacher: { id: r.teacher_id, name: r.teacher_name },
          classroom: { id: r.classroom_id, name: r.classroom_name }
        }));
      }
      return sqliteAdapter.getHGPSchedules();
    },

    saveHGPSchedule: async function(schedule) {
      if (hasD1Binding) {
        const gradeLevel = schedule.gradeLevel;
        const period = schedule.period;
        const day = schedule.day;
        const teacherId = schedule.teacher ? `'${schedule.teacher.id}'` : 'NULL';
        const classroomId = schedule.classroom ? `'${schedule.classroom.id}'` : 'NULL';
        const termVal = schedule.term ? schedule.term.replace(/'/g, "''") : '';
        const schoolYearVal = schedule.schoolYear ? schedule.schoolYear.replace(/'/g, "''") : '';

        const sql = `INSERT INTO hgp_schedules (grade_level, period, day, teacher_id, classroom_id, term, school_year) VALUES (${gradeLevel}, ${period}, '${day}', ${teacherId}, ${classroomId}, '${termVal}', '${schoolYearVal}') ON CONFLICT(grade_level, term) DO UPDATE SET period=?, teacher_id=?, classroom_id=?`
          .replace('?', schedule.period).replace('?', schedule.teacher ? schedule.teacher.id : null).replace('?', schedule.classroom ? schedule.classroom.id : null);

        await d1Binding.prepare(sql).run();
      } else {
        return sqliteAdapter.saveHGPSchedule(schedule);
      }
      return { success: true };
    },

    validateAllPolicies: async function(subjects, workingTerm, hgpSchedules, gradeLevels) {
      const conflicts = [];

      // Policy 1: Meetings per week
      for (const s of subjects) {
        if (s.weeklyMeetings === undefined) {
          conflicts.push({ id: `p1-${s.id}`, type: 'ERROR', severity: 'ERROR',
            description: `Subject ${s.code}: weeklyMeetings not configured`, suggestedSolution: 'Admin configure meetings' });
        }
      }

      // Policy 2: Consistent periods Mon-Thu
      for (const s of subjects) {
        if (s.isFridayOnly) continue;
        const m = s.weeklyMeetings || 0;
        if (m === 4 && !s.isFridayOnly) {
          const mon = s.periodAssignments?.[ 'Monday' ]?.[0];
          const tue = s.periodAssignments?.[ 'Tuesday' ]?.[0];
          const wed = s.periodAssignments?.[ 'Wednesday' ]?.[0];
          const thu = s.periodAssignments?.[ 'Thursday' ]?.[0];
          if (mon !== tue || mon !== wed || mon !== thu) {
            conflicts.push({ id: `p2-${s.id}`, type: 'ERROR', severity: 'ERROR',
              description: 'Policy 2: Mon-Thu consistent period violation', suggestedSolution: 'Reassign consistent periods' });
          }
        }
      }

      // Policy 4: Friday contiguous blocks
      for (const s of subjects) {
        if (s.isFridayOnly) {
          const fp = s.periodAssignments?.[ 'Friday' ];
          if (!fp || fp.length === 0) {
            conflicts.push({ id: `p4-${s.id}`, type: 'ERROR', severity: 'ERROR',
              description: `Policy 4: Friday-only ${s.code} has no periods`, suggestedSolution: 'Assign Friday periods' });
          }
        }
        const fp = s.periodAssignments?.[ 'Friday' ];
        if (fp && fp.length > 0) {
          const sorted = [...fp].sort((a, b) => a - b);
          let contiguous = true;
          for (let i = 1; i < sorted.length; i++) {
            if (sorted[i] !== sorted[i-1] + 1) { contiguous = false; break; }
          }
          if (!contiguous && sorted.length >= 2) {
            conflicts.push({ id: `p4-${s.id}-warn`, type: 'INFO', severity: 'INFO',
              description: `Policy 4: Friday periods ${sorted.join(', ')} not contiguous`, suggestedSolution: 'Configure 2-period blocks' });
          }
        }
      }

      // Policy 5: HGP per grade
      const scheduledGrades = new Set(hgpSchedules.map(s => s.gradeLevel));
      for (const g of gradeLevels) {
        if (!scheduledGrades.has(g)) {
          conflicts.push({ id: `p5-${g}`, type: 'ERROR', severity: 'ERROR',
            description: `No HGP for Grade ${g}`, suggestedSolution: 'Assign HGP per grade' });
        }
      }
      const hgpUnique = new Set(hgpSchedules.map(h => h.period));
      if (hgpSchedules.length > 1 && hgpUnique.size === 1) {
        const p = Array.from(hgpUnique)[0];
        conflicts.push({ id: `p5-${p}-fixed`, type: 'WARNING', severity: 'WARNING',
          description: `All HGP in period ${p} - should be flexible`, suggestedSolution: 'Reassign HGP periods' });
      }

      // Policy 6: JHS grade 7-10 + weeklyMeetings
      const jhsList = subjects.filter(s => s.schoolLevel === 'JHS');
      jhsList.filter(s => s.gradeLevel < 7 || s.gradeLevel > 10).forEach(s => {
        conflicts.push({ id: `p6-${s.id}`, type: 'ERROR', severity: 'ERROR',
          description: `JHS ${s.code} grade must be 7-10`, suggestedSolution: 'Set grade 7-10 for JHS' });
      });
      jhsList.filter(s => s.weeklyMeetings === undefined).forEach(s => {
        conflicts.push({ id: `p6-${s.id}-m`, type: 'ERROR', severity: 'ERROR',
          description: `JHS ${s.code} weeklyMeetings not configured`, suggestedSolution: 'Admin set weeklyMeetings' });
      });

      // Policy 7: SHS term-specific
      const shsList = subjects.filter(s => s.schoolLevel === 'SHS');
      shsList.filter(s => !s.term).forEach(s => {
        conflicts.push({ id: `p7-${s.id}`, type: 'ERROR', severity: 'ERROR',
          description: `SHS ${s.code} term not specified`, suggestedSolution: 'Admin specify term per Policy 7' });
      });
      shsList.filter(s => s.gradeLevel < 11 || s.gradeLevel > 12).forEach(s => {
        conflicts.push({ id: `p7-${s.id}-g`, type: 'ERROR', severity: 'ERROR',
          description: `SHS ${s.code} grade must be 11-12`, suggestedSolution: 'Set grade 11-12 for SHS' });
      });
      shsList.filter(s => s.term && s.term !== workingTerm).forEach(s => {
        conflicts.push({ id: `p7-${s.id}-t`, type: 'ERROR', severity: 'ERROR',
          description: `${s.code} term (${s.term}) != working term (${workingTerm})`, suggestedSolution: 'Admin reassign subject to correct term' });
      });

      return {
        valid: conflicts.length === 0,
        totalConflicts: conflicts.length,
        errors: conflicts.filter(c => c.severity === 'ERROR').length,
        warnings: conflicts.filter(c => c.severity === 'WARNING').length,
        info: conflicts.filter(c => c.severity === 'INFO').length,
        conflictDetails: conflicts
      };
    }
  };

  async function autoSyncOnFirstAccess(adapter, d1Binding) {
    try {
      // Check D1 data count
      const d1CountResult = await d1Binding.prepare('SELECT COUNT(*) FROM subjects').all();
      const d1Count = d1CountResult.length > 0 ? parseInt(d1CountResult[0]['COUNT(*)']) : 0;

      const sqliteCount = adapter.db.prepare('SELECT COUNT(*) FROM subjects').pluck().get();

      if (d1Count === 0 && sqliteCount > 0) {
        console.log('🔄 Auto-syncing SQLite → D1 (first access)');
        const tables = ['subjects', 'teachers', 'classrooms', 'hgp_schedules'];
        tables.forEach(table => {
          const records = adapter.db.prepare(`SELECT * FROM ${table}`).all();
          records.forEach(record => {
            const values = Object.values(record).map(v =>
              v === null ? 'NULL' : typeof v === 'object' ? 'JSON_' + encodeURIComponent(JSON.stringify(v)) : String(v).replace(/\\'/g, "''"));
            try {
              const cols = Object.keys(record).join(', ');
              d1Binding.prepare(
                `INSERT INTO ${table} (${cols}) VALUES (${cols.replace(/[^a-zA-Z_]/g, '')}) ON CONFLICT(id) DO UPDATE SET updated_at=CURRENT_TIMESTAMP`
              ).run(...values);
            } catch (e) {
              console.warn('Sync error:', e.message);
            }
          });
        });
        console.log('✅ Auto-sync complete');
      }
    } catch (e) {
      console.warn('Auto-sync check failed:', e.message);
    }
  }

  function detectMode(d1Binding) {
    return (d1Binding && d1Binding.prepare) ? 'online' : 'offline';
  }

  return unifiedApi;
}

/* ========== QUICK START ========== */

// Offline-only mode:
// const integration = createDualModeIntegration();
// await integration.initialize();
// All operations work offline via the SQLite adapter.

// Online mode with D1:
// const integration = createDualModeIntegration('scheduler/atlas-offline.db', env.DB);
// Auto-syncs SQLite → D1 on first access.

module.exports = {
  OfflineSQLiteAdapter,
  createDualModeIntegration,
  createD1Integration: function(db) {
    return {
      getSubjects: async () => {
        const { results } = db.prepare("SELECT * FROM subjects WHERE status = 'active'").all();
        return results;
      },
      getSubjectById: async (id) => {
        const r = db.prepare('SELECT * FROM subjects WHERE id = ?').get(id);
        return r ? { id: r.id, code: r.code, name: r.name, type: r.type, schoolLevel: r.school_level, gradeLevel: r.grade_level, term: r.term, schoolYear: r.school_year, units: r.units, hoursPerWeek: r.hours_per_week, weeklyMeetings: r.weekly_meetings, preferredDays: JSON.parse(r.preferred_days || '[]'), isFridayOnly: r.is_friday_only === 1, isHGP: r.is_hgp === 1, hgpGradeLevel: r.hgp_grade_level, periodAssignments: JSON.parse(r.period_assignments || '{}'), splitAssignments: r.split_assignments ? JSON.parse(r.split_assignments) : undefined, status: r.status } : null;
      },
      saveSubject: async (subject) => {
        const codeVal = subject.code ? subject.code.replace(/'/g, "''") : '';
        const nameVal = subject.name ? subject.name.replace(/'/g, "''") : '';
        const typeVal = subject.type ? subject.type.replace(/'/g, "''") : '';
        const schoolLevelVal = subject.schoolLevel ? subject.schoolLevel.replace(/'/g, "''") : '';
        const termVal = subject.term ? subject.term.replace(/'/g, "''") : '';
        const schoolYearVal = subject.schoolYear ? subject.schoolYear.replace(/'/g, "''") : '';
        const jsonPreferredDays = JSON.stringify(subject.preferredDays).replace(/'/g, "''");
        const jsonPeriodAssignments = JSON.stringify(subject.periodAssignments).replace(/'/g, "''");
        const jsonSplitAssignments = subject.splitAssignments ? JSON.stringify(subject.splitAssignments).replace(/'/g, "''") : 'null';

        db.prepare(`INSERT INTO subjects VALUES ('${subject.id}', '${codeVal}', '${nameVal}', '${typeVal}', '${schoolLevelVal}', ${subject.gradeLevel}, '${termVal}', '${schoolYearVal}', ${subject.units}, ${subject.hoursPerWeek}, ${subject.weeklyMeetings}, '${jsonPreferredDays}', ${subject.isFridayOnly ? 1 : 0}, ${subject.isHGP ? 1 : 0}, ${subject.hgpGradeLevel || 'null'}, '${jsonPeriodAssignments}', ${jsonSplitAssignments}, '${subject.status}')`).run();
        return { success: true };
      }
    };
  }
};