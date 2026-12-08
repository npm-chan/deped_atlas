/**
 * ATLAS Scheduler - D1 Database Integration
 * Connects the Scheduler engine to Cloudflare D1 SQL database
 * Supports both online (D1) and offline (SQLite) modes
 */
import { Scheduler } from "./engine"
import { 
  Subject, Teacher, Classroom, SchedulePatternConfig,
  HGPSchedule, SchoolLevel, Term, Day, SubjectType
} from "./models"

/* ========== DATABASE INTERFACE ========== */

export interface D1Database {
  /** Get all subjects, optionally filtered by school level */
  getSubjects(schoolLevel?: SchoolLevel): Promise<Subject[]>
  
  /** Get subject by ID */
  getSubjectById(id: string): Promise<Subject | null>
  
  /** Save/upsert a subject */
  saveSubject(subject: Subject): Promise<void>
  
  /** Delete a subject */
  deleteSubject(id: string): Promise<void>
  
  /** Get all teachers */
  getTeachers(): Promise<Teacher[]>
  
  /** Get teacher by ID */
  getTeacherById(id: string): Promise<Teacher | null>
  
  /** Save/upsert a teacher */
  saveTeacher(teacher: Teacher): Promise<void>
  
  /** Get all classrooms */
  getClassrooms(): Promise<Classroom[]>
  
  /** Get classroom by ID */
  getClassroomById(id: string): Promise<Classroom | null>
  
  /** Save/upsert a classroom */
  saveClassroom(classroom: Classroom): Promise<void>
  
  /** Get HGP schedules */
  getHGPSchedules(): Promise<HGPSchedule[]>
  
  /** Save HGP schedule */
  saveHGPSchedule(schedule: HGPSchedule): Promise<void>
  
  /** Get schedule logs */
  getScheduleLogs(limit?: number): Promise<any[]>
  
  /** Log a generated schedule */
  logSchedule(generationData: {
    schoolLevel: SchoolLevel
    term: Term
    subjectCount: number
    conflictCount: number
    hgpSchedulesCount: number
    jsonSubjects: string
    jsonDaySchedules: string
    jsonHgpSchedules: string
  }): Promise<void>
}

/* ========== D1 IMPLEMENTATION ========== */

export class D1SchedulerIntegration implements D1Database {
  private db: any // D1 binding - injected from Worker env
  private scheduler: Scheduler

  constructor(db: any, schedulerConfig: SchedulePatternConfig, crudConfig: any,
              teacherPool: Teacher[], classroomPool: Classroom[]) {
    this.db = db
    this.scheduler = new Scheduler(schedulerConfig, crudConfig, teacherPool, classroomPool)
  }

  /** ========== SUBJECT CRUD (Policies 1, 6, 7) ========== */

  async getSubjects(schoolLevel?: SchoolLevel): Promise<Subject[]> {
    const query = schoolLevel
      ? `SELECT * FROM subjects WHERE school_level = ? AND status = 'active'`
      : `SELECT * FROM subjects WHERE status = 'active'`
    
    const { results }: any = await this.db.prepare(query)
      .bind(schoolLevel || 'JHS')
      .all()
    
    return results.map((r: any) => ({
      id: r.id,
      code: r.code,
      name: r.name,
      type: r.type as SubjectType,
      schoolLevel: r.school_level as SchoolLevel,
      gradeLevel: r.grade_level,
      term: r.term as Term,
      schoolYear: r.school_year,
      units: r.units,
      hoursPerWeek: r.hours_per_week,
      weeklyMeetings: r.weekly_meetings,
      preferredDays: JSON.parse(r.preferred_days || '[]'),
      isFridayOnly: r.is_friday_only === 1,
      isHGP: r.is_hgp === 1,
      hgpGradeLevel: r.hgp_grade_level,
      periodAssignments: JSON.parse(r.period_assignments || '{}'),
      splitAssignments: r.split_assignments ? JSON.parse(r.split_assignments) : undefined,
      status: r.status
    }))
  }

  async getSubjectById(id: string): Promise<Subject | null> {
    const { results }: any = await this.db.prepare(
      `SELECT * FROM subjects WHERE id = ?`
    ).bind(id).first()
    
    if (!results) return null
    
    return {
      id: results.id,
      code: results.code,
      name: results.name,
      type: results.type as SubjectType,
      schoolLevel: results.school_level as SchoolLevel,
      gradeLevel: results.grade_level,
      term: results.term as Term,
      schoolYear: results.school_year,
      units: results.units,
      hoursPerWeek: r.hours_per_week,
      weeklyMeetings: r.weekly_meetings,
      preferredDays: JSON.parse(r.preferred_days || '[]'),
      isFridayOnly: r.is_friday_only === 1,
      isHGP: r.is_hgp === 1,
      hgpGradeLevel: r.hgp_grade_level,
      periodAssignments: JSON.parse(r.period_assignments || '{}'),
      splitAssignments: r.split_assignments ? JSON.parse(r.split_assignments) : undefined,
      status: r.status
    }
  }

  async saveSubject(subject: Subject): Promise<void> {
    const jsonPeriodAssignments = JSON.stringify(subject.periodAssignments)
    const jsonPreferredDays = JSON.stringify(subject.preferredDays)
    const jsonSplitAssignments = subject.splitAssignments 
      ? JSON.stringify(subject.splitAssignments) 
      : null
    
    await this.db.prepare(`
      INSERT INTO subjects (id, code, name, type, school_level, grade_level, term, 
        school_year, units, hours_per_week, weekly_meetings, preferred_days, 
        is_friday_only, is_hgp, hgp_grade_level, period_assignments, split_assignments, status)
      VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
      ON CONFLICT(id) DO UPDATE SET
        code = EXCLUDED.code, name = EXCLUDED.name, type = EXCLUDED.type,
        school_level = EXCLUDED.school_level, grade_level = EXCLUDED.grade_level,
        term = EXCLUDED.term, school_year = EXCLUDED.school_year,
        units = EXCLUDED.units, hours_per_week = EXCLUDED.hours_per_week,
        weekly_meetings = EXCLUDED.weekly_meetings, preferred_days = EXCLUDED.preferred_days,
        is_friday_only = EXCLUDED.is_friday_only, is_hgp = EXCLUDED.is_hgp,
        hgp_grade_level = EXCLUDED.hgp_grade_level, period_assignments = EXCLUDED.period_assignments,
        split_assignments = EXCLUDED.split_assignments, updated_at = CURRENT_TIMESTAMP
    `).bind(
      subject.id,
      subject.code,
      subject.name,
      subject.type,
      subject.schoolLevel,
      subject.gradeLevel,
      subject.term,
      subject.schoolYear,
      subject.units,
      subject.hoursPerWeek,
      subject.weeklyMeetings,
      jsonPreferredDays,
      subject.isFridayOnly ? 1 : 0,
      subject.isHGP ? 1 : 0,
      subject.hgpGradeLevel,
      jsonPeriodAssignments,
      jsonSplitAssignments,
      subject.status
    ).run()
  }

  async deleteSubject(id: string): Promise<void> {
    await this.db.prepare(
      `DELETE FROM subjects WHERE id = ?`
    ).bind(id).run()
  }

  /** ========== TEACHER CRUD ========== */

  async getTeachers(): Promise<Teacher[]> {
    const { results }: any = await this.db.prepare(
      `SELECT * FROM teachers`
    ).all()
    
    return results.map((r: any) => ({
      id: r.id,
      name: r.name,
      gradeLevels: JSON.parse(r.grade_levels),
      specializations: JSON.parse(r.specializations),
      availability: JSON.parse(r.availability)
    }))
  }

  async getTeacherById(id: string): Promise<Teacher | null> {
    const { results }: any = await this.db.prepare(
      `SELECT * FROM teachers WHERE id = ?`
    ).bind(id).first()
    
    if (!results) return null
    
    return {
      id: results.id,
      name: results.name,
      gradeLevels: JSON.parse(results.grade_levels),
      specializations: JSON.parse(results.specializations),
      availability: JSON.parse(results.availability)
    }
  }

  async saveTeacher(teacher: Teacher): Promise<void> {
    const jsonAvailability = JSON.stringify(teacher.availability)
    const jsonGradeLevels = JSON.stringify(teacher.gradeLevels)
    const jsonSpecializations = JSON.stringify(teacher.specializations)
    
    await this.db.prepare(`
      INSERT INTO teachers (id, name, grade_levels, specializations, availability)
      VALUES (?, ?, ?, ?, ?)
      ON CONFLICT(id) DO UPDATE SET
        name = EXCLUDED.name, grade_levels = EXCLUDED.grade_levels,
        specializations = EXCLUDED.specializations, availability = EXCLUDED.availability
    `).bind(
      teacher.id,
      teacher.name,
      jsonGradeLevels,
      jsonSpecializations,
      jsonAvailability
    ).run()
  }

  /** ========== CLASSROOM CRUD ========== */

  async getClassrooms(): Promise<Classroom[]> {
    const { results }: any = await this.db.prepare(
      `SELECT * FROM classrooms`
    ).all()
    
    return results.map((r: any) => ({
      id: r.id,
      name: r.name,
      capacity: r.capacity,
      gradeLevels: JSON.parse(r.grade_levels)
    }))
  }

  async getClassroomById(id: string): Promise<Classroom | null> {
    const { results }: any = await this.db.prepare(
      `SELECT * FROM classrooms WHERE id = ?`
    ).bind(id).first()
    
    if (!results) return null
    
    return {
      id: results.id,
      name: results.name,
      capacity: results.capacity,
      gradeLevels: JSON.parse(results.grade_levels)
    }
  }

  async saveClassroom(classroom: Classroom): Promise<void> {
    const jsonGradeLevels = JSON.stringify(classroom.gradeLevels)
    
    await this.db.prepare(`
      INSERT INTO classrooms (id, name, capacity, grade_levels)
      VALUES (?, ?, ?, ?)
      ON CONFLICT(id) DO UPDATE SET
        name = EXCLUDED.name, capacity = EXCLUDED.capacity,
        grade_levels = EXCLUDED.grade_levels
    `).bind(
      classroom.id,
      classroom.name,
      classroom.capacity,
      jsonGradeLevels
    ).run()
  }

  /** ========== HGP SCHEDULES (Policy 5) ========== */

  async getHGPSchedules(): Promise<HGPSchedule[]> {
    const { results }: any = await this.db.prepare(`
      SELECT h.*, t.name as teacher_name, c.name as classroom_name
      FROM hgp_schedules h
      LEFT JOIN teachers t ON h.teacher_id = t.id
      LEFT JOIN classrooms c ON h.classroom_id = c.id
    `).all()
    
    return results.map((r: any) => ({
      gradeLevel: r.grade_level,
      day: r.day as Day,
      period: r.period,
      duration: r.duration || 1,
      teacher: { id: r.teacher_id, name: r.teacher_name },
      classroom: { id: r.classroom_id, name: r.classroom_name }
    }))
  }

  async saveHGPSchedule(schedule: HGPSchedule): Promise<void> {
    await this.db.prepare(`
      INSERT INTO hgp_schedules (grade_level, day, period, duration, teacher_id, classroom_id, term, school_year)
      VALUES (?, ?, ?, ?, ?, ?, ?, ?)
      ON CONFLICT(grade_level, term) DO UPDATE SET
        period = EXCLUDED.period, duration = EXCLUDED.duration,
        teacher_id = EXCLUDED.teacher_id, classroom_id = EXCLUDED.classroom_id
    `).bind(
      schedule.gradeLevel,
      schedule.day,
      schedule.period,
      schedule.duration,
      schedule.teacher.id,
      schedule.classroom.id,
      schedule.term,
      schedule.schoolYear
    ).run()
  }

  /** ========== SCHEDULE LOGGING ========== */

  async getScheduleLogs(limit = 50): Promise<any[]> {
    const { results }: any = await this.db.prepare(`
      SELECT * FROM schedule_logs 
      ORDER BY generated_at DESC
      LIMIT ?
    `).bind(limit).all()
    
    return results.map((r: any) => ({
      id: r.id,
      generatedAt: r.generated_at,
      schoolLevel: r.school_level,
      term: r.term,
      subjectCount: r.subject_count,
      conflictCount: r.conflict_count,
      hgpSchedulesCount: r.hgp_schedules_count,
      jsonSubjects: r.json_subjects,
      jsonDaySchedules: r.json_day_schedules,
      jsonHgpSchedules: r.json_hgp_schedules
    }))
  }

  async logSchedule(generationData: {
    schoolLevel: SchoolLevel
    term: Term
    subjectCount: number
    conflictCount: number
    hgpSchedulesCount: number
    jsonSubjects: string
    jsonDaySchedules: string
    jsonHgpSchedules: string
  }): Promise<void> {
    await this.db.prepare(`
      INSERT INTO schedule_logs (school_level, term, subject_count, conflict_count, 
        hgp_schedules_count, json_subjects, json_day_schedules, json_hgp_schedules)
      VALUES (?, ?, ?, ?, ?, ?, ?, ?)
    `).bind(
      generationData.schoolLevel,
      generationData.term,
      generationData.subjectCount,
      generationData.conflictCount,
      generationData.hgpSchedulesCount,
      generationData.jsonSubjects,
      generationData.jsonDaySchedules,
      generationData.jsonHgpSchedules
    ).run()
  }

  /** ========== SCHEDULE GENERATION VIA DATABASE ========== */

  /** Generate full weekly schedule from database subjects */
  async generateWeeklySchedule(): Promise<{
    success: boolean
    schedule: any
    policyValidation: {
      conflicts: any[]
      isValid: boolean
      conflictCount: number
    }
  }> => {
    try {
      // 1. Fetch all subjects
      const subjects = await this.getSubjects()
      
      if (!subjects || subjects.length === 0) {
        return {
          success: false,
          schedule: { daySchedules: [], hgpSchedules: [], subjects: [] },
          policyValidation: {
            conflicts: [],
            isValid: true,
            conflictCount: 0
          }
        }
      }
      
      // 2. Generate schedule using engine
      const result = this.scheduler.generateWeeklySchedule(subjects)
      
      // 3. Validate all policies
      const gradeLevels = [7, 8, 9, 10, 11, 12]
      const hgpSchedules = result.hgpSchedules
      
      const allConflicts = this.validateAllPolicies(subjects, Term.FIRST, hgpSchedules, gradeLevels)
      
      // 4. Log the generation to database
      await this.logSchedule({
        schoolLevel: subjects[0]?.schoolLevel || SchoolLevel.JHS,
        term: Term.FIRST,
        subjectCount: subjects.length,
        conflictCount: allConflicts.length,
        hgpSchedulesCount: result.hgpSchedules.length,
        jsonSubjects: JSON.stringify(subjects),
        jsonDaySchedules: JSON.stringify(result.daySchedules),
        jsonHgpSchedules: JSON.stringify(result.hgpSchedules)
      })
      
      return {
        success: true,
        schedule: result,
        policyValidation: {
          conflicts: allConflicts,
          isValid: allConflicts.length === 0,
          conflictCount: allConflicts.length
        }
      }
    } catch (error) {
      console.error('Schedule generation error:', error)
      return {
        success: false,
        schedule: { daySchedules: [], hgpSchedules: [], subjects: [] },
        policyValidation: {
          conflicts: [{ id: 'gen-error', type: 'SYSTEM_ERROR', severity: 'ERROR',
            description: error.message, suggestedSolution: 'Check server logs' }],
          isValid: false,
          conflictCount: 1
        }
      }
    }
  }

  /** Validate all 7 policies from database data */
  private validateAllPolicies(
    subjects: Subject[],
    workingTerm: Term,
    hgpSchedules: HGPSchedule[],
    gradeLevels: number[]
  ): any[] {
    const conflicts: any[] = []
    
    // Policy 1: Meetings per week
    const p1 = this.validatePolicy1_MeetingsPerWeek(subjects)
    conflicts.push(...p1)
    
    // Policy 2: Consistent periods Mon-Thu
    const p2 = this.validatePolicy2_ConsistentPeriodMonThu(subjects)
    conflicts.push(...p2)
    
    // Policy 3: Split/rotation
    const p3 = this.validatePolicy3_SplitSchedule(subjects)
    conflicts.push(...p3)
    
    // Policy 4: Friday schedule
    const p4 = this.validatePolicy4_FridaySchedule(subjects)
    conflicts.push(...p4)
    
    // Policy 5: HGP per grade
    const p5 = this.validatePolicy5_HGPPerGrade(hgpSchedules, gradeLevels)
    conflicts.push(...p5)
    
    // Policy 6: JHS CRUD
    const p6 = this.validatePolicy6_JHSCRUD(subjects)
    // p6 is { valid, errors } - convert to conflicts
    if (!p6.valid) {
      p6.errors.forEach((e: string) => {
        conflicts.push({
          id: `policy6-${e.replace(/\s+/, '-').toLowerCase()}`,
          type: 'POLICY_VIOLATION',
          severity: 'ERROR',
          description: e,
          suggestedSolution: 'Configure subject per Policy 6 requirements'
        })
      })
    }
    
    // Policy 7: SHS term-specific
    const p7 = this.validatePolicy7_SHSTermSpecific(subjects, workingTerm)
    if (!p7.valid) {
      p7.errors.forEach((e: string) => {
        conflicts.push({
          id: `policy7-${e.replace(/\s+/, '-').toLowerCase()}`,
          type: 'POLICY_VIOLATION',
          severity: 'ERROR',
          description: e,
          suggestedSolution: 'Set term per Policy 7: manual per term'
        })
      })
    }
    
    return conflicts
  }

  /* ========== POLICY VALIDATION HELPERS (adapted from policies.ts) == */

  private validatePolicy1_MeetingsPerWeek(subjects: Subject[]): any[] {
    const conflicts: any[] = []
    for (const subject of subjects) {
      if (subject.weeklyMeetings === undefined) {
        conflicts.push({
          id: `conflict-${subject.id}-001`,
          type: 'POLICY_VIOLATION',
          severity: 'ERROR',
          description: `Subject ${subject.code}: weeklyMeetings not configured. Policy 1 requires Admin to decide meetings per week (4, 5, or other).`,
          suggestedSolution: 'Admin should configure weeklyMeetings per subject based on curriculum requirements.'
        })
      }
    }
    return conflicts
  }

  private validatePolicy2_ConsistentPeriodMonThu(subjects: Subject[]): any[] {
    const conflicts: any[] = []
    for (const subject of subjects) {
      if (subject.isFridayOnly) continue
      
      const meetings = subject.weeklyMeetings || 0
      if (meetings === 4 && !subject.isFridayOnly) {
        const monPeriods = subject.periodAssignments?.[ 'Monday' ]
        const tuePeriods = subject.periodAssignments?.[ 'Tuesday' ]
        const wedPeriods = subject.periodAssignments?.[ 'Wednesday' ]
        const thuPeriods = subject.periodAssignments?.[ 'Thursday' ]
        
        if (monPeriods && tuePeriods && wedPeriods && thuPeriods) {
          const monPeriod = typeof monPeriods[0] === 'number' ? monPeriods[0] : null
          const tuePeriod = typeof tuePeriods[0] === 'number' ? tuePeriods[0] : null
          const wedPeriod = typeof wedPeriods[0] === 'number' ? wedPeriods[0] : null
          const thuPeriod = typeof thuPeriods[0] === 'number' ? thuPeriods[0] : null
          
          if (monPeriod !== tuePeriod || monPeriod !== wedPeriod || monPeriod !== thuPeriod) {
            conflicts.push({
              id: `conflict-${subject.id}-004`,
              type: 'POLICY_VIOLATION',
              severity: 'ERROR',
              description: `Subject ${subject.code}: Policy 2 violated - same-period pattern Mon-Thu not maintained. Mon=${monPeriod}, Tue=${tuePeriod}, Wed=${wedPeriod}, Thu=${thuPeriod}`,
              suggestedSolution: 'Reassign subject to consistent period numbers across Monday-Thursday.'
            })
          }
        }
      }
    }
    return conflicts
  }

  private validatePolicy3_SplitSchedule(subjects: Subject[]): any[] {
    const conflicts: any[] = []
    for (const subject of subjects) {
      if (!subject.splitAssignments) continue
      
      for (const [day, assignedSubjects] of Object.entries(subject.splitAssignments)) {
        if (assignedSubjects.length === 0) {
          conflicts.push({
            id: `conflict-${subject.id}-005`,
            type: 'POLICY_VIOLATION',
            severity: 'WARNING',
            description: `Subject ${subject.code}: Split assignment for ${day} has no subjects listed.`,
            suggestedSolution: 'Configure split assignments with subjects for each day.'
          })
        }
      }
    }
    return conflicts
  }

  private validatePolicy4_FridaySchedule(subjects: Subject[]): any[] {
    const conflicts: any[] = []
    for (const subject of subjects) {
      if (subject.isFridayOnly) {
        const fridayPeriods = subject.periodAssignments?.[ 'Friday' ]
        if (!fridayPeriods || fridayPeriods.length === 0) {
          conflicts.push({
            id: `conflict-${subject.id}-006`,
            type: 'POLICY_VIOLATION',
            severity: 'ERROR',
            description: `Subject ${subject.code}: isFridayOnly=true but no Friday periods assigned.`,
            suggestedSolution: 'Assign Friday periods for this Friday-only subject.'
          })
        }
      }
      
      const fridayPeriods = subject.periodAssignments?.[ 'Friday' ]
      if (fridayPeriods && fridayPeriods.length > 0) {
        const sorted = [...fridayPeriods].sort((a, b) => a - b)
        let isContiguous = true
        for (let i = 1; i < sorted.length; i++) {
          if (sorted[i] !== sorted[i-1] + 1) {
            isContiguous = false
            break
          }
        }
        
        if (!isContiguous && sorted.length >= 2) {
          conflicts.push({
            id: `conflict-${subject.id}-007`,
            type: 'WARNING',
            severity: 'INFO',
            description: `Subject ${subject.code}: Friday periods ${sorted.join(', ')} are not contiguous. Policy 4 allows contiguous 2-period blocks on Friday.`,
            suggestedSolution: 'Consider configuring contiguous 2-period blocks on Friday if desired.'
          })
        }
      }
    }
    return conflicts
  }

  private validatePolicy5_HGPPerGrade(
    hgpSchedules: HGPSchedule[],
    gradeLevels: number[]
  ): any[] {
    const conflicts: any[] = []
    const scheduledGrades = new Set(hgpSchedules.map(s => s.gradeLevel))
    
    for (const grade of gradeLevels) {
      if (!scheduledGrades.has(grade)) {
        conflicts.push({
          id: `conflict-hgp-${grade}-001`,
          type: 'POLICY_VIOLATION',
          severity: 'ERROR',
          description: `HGP: No schedule found for Grade ${grade}. Policy 5 requires HGP per grade level on Friday.`,
          suggestedSolution: `Assign HGP schedule for Grade ${grade} with teacher/adviser availability-based period.`
        })
      }
    }
    
    // Check if all grade levels have the same period (should be flexible)
    const periodsUsed = hgpSchedules.map(s => s.period)
    const uniquePeriods = new Set(periodsUsed)
    
    if (hgpSchedules.length > 1 && uniquePeriods.size === 1) {
      const singlePeriod = Array.from(uniquePeriods)[0]
      conflicts.push({
        id: `conflict-hgp-${singlePeriod}-002`,
        type: 'POLICY_VIOLATION',
        severity: 'WARNING',
        description: `HGP: All grade levels assigned to period ${singlePeriod}. Policy 5 requires flexible assignment per grade based on teacher/adviser availability, not fixed time slot.`,
        suggestedSolution: 'Reassign HGP periods per grade based on individual adviser availability, not fixed slot.'
      })
    }
    
    return conflicts
  }

  private validatePolicy6_JHSCRUD(subjects: Subject[]): { valid: boolean; errors: string[] } {
    const errors: string[] = []
    
    for (const subject of subjects) {
      if (subject.schoolLevel === 'JHS') {
        if (subject.gradeLevel < 7 || subject.gradeLevel > 10) {
          errors.push(`Subject ${subject.code}: JHS grade level must be 7-10.`)
        }
        if (subject.weeklyMeetings === undefined) {
          errors.push(`Subject ${subject.code}: weeklyMeetings not configured. Policy 1: Admin sets this.`)
        }
      }
    }
    
    return { valid: errors.length === 0, errors }
  }

  private validatePolicy7_SHSTermSpecific(
    subjects: Subject[],
    workingTerm: Term
  ): { valid: boolean; errors: string[] } {
    const errors: string[] = []
    
    for (const subject of subjects) {
      if (subject.schoolLevel === 'SHS') {
        if (subject.gradeLevel < 11 || subject.gradeLevel > 12) {
          errors.push(`Subject ${subject.code}: SHS grade level must be 11-12.`)
        }
        if (!subject.term) {
          errors.push(`Subject ${subject.code}: term not specified. Policy 7 requires SHS subjects to be term-specific.`)
        } else if (subject.term !== workingTerm) {
          errors.push(`Subject ${subject.code}: term (${subject.term}) doesn't match working term (${workingTerm}). Policy 7: SHS subjects are manually managed per term.`)
        }
      }
    }
    
    return { valid: errors.length === 0, errors }
  }
}

/* ========== FACTORY FUNCTION ========== */

export function createD1Integration(
  db: any,
  schedulerConfig: SchedulePatternConfig = {
    consistentPeriods: true,
    allowSplitByDay: true,
    fridayPatternDifferent: true,
    fridayContiguousBlocks: true
  },
  crudConfig: any = {
    canCreate: true,
    canEdit: true,
    canDelete: true,
    canReorder: true
  },
  teacherPool: Teacher[] = [],
  classroomPool: Classroom[] = []
): D1SchedulerIntegration {
  return new D1SchedulerIntegration(db, schedulerConfig, crudConfig, teacherPool, classroomPool)
}

/* ========== USAGE EXAMPLE (Cloudflare Worker) ========== */

/*
 * In your Cloudflare Worker:
 */
 /*
export default {
  async fetch(request, env) {
    // 1. Create integration with D1 binding
    const integration = createD1Integration(env.DB)
    
    // 2. Fetch subjects from DB
    const subjects = await integration.getSubjects()
    
    // 3. Generate schedule
    const result = await integration.generateWeeklySchedule()
    
    // 4. Return JSON response
    return new Response(JSON.stringify({
      success: result.success,
      schedule: result.schedule,
      policyValidation: result.policyValidation
    }), {
      headers: { 'Content-Type': 'application/json' }
    })
  }
}
 */