/**
 * ATLAS Scheduler - SQL Database Schema (D1 / SQLite)
 * Defines tables for all scheduler data models
 * Supports both Cloudflare D1 (online) and SQLite (offline)
 */

/* ========== CORE TABLES ========== */

/* Subject Table - Policy 1, 6, 7 core data */
CREATE TABLE IF NOT EXISTS subjects (
  id TEXT PRIMARY KEY,
  code TEXT NOT NULL,
  name TEXT NOT NULL,
  type TEXT NOT NULL, -- 'CORE', 'SPECIALIZED', 'ELECTIVE'
  school_level TEXT NOT NULL, -- 'JHS', 'SHS'
  grade_level INTEGER NOT NULL, -- 7-10 for JHS, 11-12 for SHS
  term TEXT NOT NULL, -- '1st', '2nd', '3rd', '4th'
  school_year TEXT NOT NULL DEFAULT '2026-2027',
  units INTEGER NOT NULL,
  hours_per_week INTEGER NOT NULL,
  weekly_meetings INTEGER NOT NULL, -- Policy 1: Admin configurable (4, 5, or other)
  preferred_days TEXT NOT NULL DEFAULT '["Monday","Tuesday","Wednesday","Thursday"]', -- JSON array
  is_friday_only INTEGER NOT NULL DEFAULT 0, -- Policy 4: boolean
  is_hgp INTEGER NOT NULL DEFAULT 0, -- Policy 5: boolean
  hgp_grade_level INTEGER, -- Policy 5: which grade level
  period_assignments TEXT, -- JSON: { "Monday": [1,2], "Tuesday": [3] }
  split_assignments TEXT, -- Policy 3: JSON split/rotation data
  status TEXT NOT NULL DEFAULT 'active',
  created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
  updated_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
);

/* Teacher Table - used by engine for assignments */
CREATE TABLE IF NOT EXISTS teachers (
  id TEXT PRIMARY KEY,
  name TEXT NOT NULL,
  grade_levels TEXT NOT NULL, -- JSON array: [7,8,9,10,11,12]
  specializations TEXT NOT NULL, -- JSON array: ["Math","English"]
  availability TEXT NOT NULL, -- JSON: { "Monday": [true,false,false,false,false,false,false], ... }
  created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
);

/* Classroom Table - used by engine for assignments */
CREATE TABLE IF NOT EXISTS classrooms (
  id TEXT PRIMARY KEY,
  name TEXT NOT NULL,
  capacity INTEGER NOT NULL,
  grade_levels TEXT NOT NULL, -- JSON array: [7,8] or [11,12]
  created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
);

/* HGP Schedule Table - Policy 5: per grade, flexible */
CREATE TABLE IF NOT EXISTS hgp_schedules (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  grade_level INTEGER NOT NULL, -- 7-12
  period INTEGER NOT NULL, -- period 1-7 (Period 8 = admin)
  day TEXT NOT NULL DEFAULT 'Friday',
  teacher_id TEXT NOT NULL,
  classroom_id TEXT NOT NULL,
  term TEXT NOT NULL,
  school_year TEXT NOT NULL DEFAULT '2026-2027',
  assigned_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
  UNIQUE(grade_level, term) -- One HGP schedule per grade per term
);

/* Schedule Log Table - history of generated schedules */
CREATE TABLE IF NOT EXISTS schedule_logs (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  generated_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
  school_level TEXT NOT NULL,
  term TEXT NOT NULL,
  subject_count INTEGER NOT NULL,
  conflict_count INTEGER NOT NULL DEFAULT 0,
  hgp_schedules_count INTEGER NOT NULL DEFAULT 0,
  json_subjects TEXT, -- Full subjects payload for audit
  json_day_schedules TEXT, -- Generated day schedules
  json_hgp_schedules TEXT -- Generated HGP schedules
);

/* ========== INDEXES FOR PERFORMANCE ========== */

CREATE INDEX IF NOT EXISTS idx_subjects_school_level ON subjects(school_level);
CREATE INDEX IF NOT EXISTS idx_subjects_grade_level ON subjects(grade_level);
CREATE INDEX IF NOT EXISTS idx_subjects_term ON subjects(term);
CREATE INDEX IF NOT EXISTS idx_subjects_is_friday_only ON subjects(is_friday_only);
CREATE INDEX IF NOT EXISTS idx_subjects_weekly_meetings ON subjects(weekly_meetings);
CREATE INDEX IF NOT EXISTS idx_hgp_grade ON hgp_schedules(grade_level);
CREATE INDEX IF NOT EXISTS idx_schedule_logs_term ON schedule_logs(term);

/* ========== VIEWS ========== */

/* View: All active subjects with policy flags */
CREATE VIEW IF NOT EXISTS vw_active_subjects AS
SELECT 
  id, code, name, type, school_level, grade_level, term,
  weekly_meetings, is_friday_only, is_hgp, hgp_grade_level,
  status,
  CASE 
    WHEN weekly_meetings IS NULL THEN 'NOT_CONFIGURED'
    ELSE CAST(weekly_meetings AS TEXT)
  END AS meetings_status
FROM subjects 
WHERE status = 'active';

/* View: JHS subjects only (Policy 6) */
CREATE VIEW IF NOT EXISTS vw_jhs_subjects AS
SELECT * FROM subjects 
WHERE school_level = 'JHS' AND status = 'active';

/* View: SHS subjects only (Policy 7) */
CREATE VIEW IF NOT EXISTS vw_shs_subjects AS
SELECT * FROM subjects 
WHERE school_level = 'SHS' AND status = 'active';

/* ========== OFFLINE / ONLINE SYNC PATTERN ========== */

/* 
 * OFFLINE (SQLite - local device):
 * - Use this schema with better-sqlmite or similar
 * - All data stored locally
 * - Works without internet
 * - Syncs to D1 when online
 *
 * ONLINE (Cloudflare D1):
 * - Same schema, deployed to D1 binding `DB`
 * - Global access across all instances
 * - Automatic backups and scaling
 * - Sync from local SQLite on connect
 *
 * SYNC DIRECTION:
 * 1. Local SQLite → D1 (on app startup/sync button)
 * 2. D1 → Local SQLite (on first load if no local data)
 * 3. Conflict resolution: timestamp-based (updated_at)
 */

-- Sample offline SQLite init (better-sqlite3):
/*
const db = new Database('atlas-scheduler.db');
db.exec(`
  CREATE TABLE IF NOT EXISTS subjects (...); -- schema above
  CREATE TABLE IF NOT EXISTS teachers (...);
  CREATE TABLE IF NOT EXISTS classrooms (...);
  CREATE TABLE IF NOT EXISTS hgp_schedules (...);
  CREATE TABLE IF NOT EXISTS schedule_logs (...);
`);
*/

-- Sample D1 Remote setup (workerd/cloudflare):
/*
export default {
  async fetch(request, env) {
    // env.DB is the D1 binding
    // All queries use parameterized statements
    const { results } = await env.DB.prepare(`
      SELECT * FROM subjects WHERE school_level = ?
    `).bind('JHS').all();
    
    // Return JSON response
    return new Response(JSON.stringify(results), {
      headers: { 'Content-Type': 'application/json' }
    });
  }
};
*/