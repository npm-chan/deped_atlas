/**
 * ATLAS Scheduler - Core Models
 * Based on specifications from live app + user policy requirements
 */

export enum SchoolLevel { JHS, SHS }
export enum Term { FIRST = "1st", SECOND = "2nd", THIRD = "3rd", FOURTH = "4th" }
export enum Day { MON = "Monday", TUE = "Tuesday", WED = "Wednesday", THU = "Thursday", FRI = "Friday" }
export enum SubjectType { CORE, SPECIALIZED, ELECTIVE }
export enum SchedulePattern { REGULAR, SPLIT, FRIDAY_ONLY, HGP }

export interface Teacher {
  id: string
  name: string
  gradeLevels: SchoolLevel[] // which grade levels they can teach
  specializations: string[] // learning areas
  availability: Record<Day, boolean[]> // per period availability per day
}

export interface Classroom {
  id: string
  name: string
  capacity: number
  gradeLevels: SchoolLevel[]
}

export interface Subject {
  id: string
  code: string
  name: string
  type: SubjectType
  schoolLevel: SchoolLevel
  gradeLevel: number // 7-10 for JHS, 11-12 for SHS
  term: Term
  schoolYear: string
  units: number
  hoursPerWeek: number
  // Policy 1: Admin-configurable meetings per week (not hardcoded 4/5)
  // Stored per subject; Admin sets this value
  weeklyMeetings: number // decided by Admin (4, 5, or other)
  // Policy 1b: Preferred days for stable placement
  preferredDays: Day[] // e.g. [Day.MON, Day.TUE, Day.WED, Day.THU] or [Day.FRI]
  // Policy 4: Friday-only subjects meet only on Friday
  isFridayOnly: boolean
  // Policy 5: HGP association (optional, for Homeroom Guidance)
  isHGP: boolean
  hgpGradeLevel?: number // if isHGP=true, which grade level
  // Policy 2/3: Period assignment per day
  periodAssignments: Record<Day, number[]> // day -> list of period numbers assigned
  // Policy 3: Split/rotation - same period slot but different subject per day
  // e.g. { "7": ["TLE", "ESP"] } means period 7 has different subjects on different days
  splitAssignments?: Record<Day, string[]> // period -> subjects assigned that day
  status: "active" | "archived"
}

export interface SchedulePatternConfig {
  // Policy 2: Same period number for same pattern Mon-Thu
  // If subject has 4 meetings Mon-Thu, all 4 should have consistent period numbers
  // across Monday-Thursday if the pattern is the same
  consistentPeriods: boolean // enforced when pattern is "regular" Mon-Thu
  
  // Policy 3: Split/rotation within same time slot
  // e.g. period 7: TLE Mon-Tue, ESP Wed-Thu
  allowSplitByDay: boolean
  
  // Policy 4: Friday can have different pattern
  fridayPatternDifferent: boolean // Friday blocks can differ Mon-Thu pattern
  
  // Policy 4: Friday contiguous blocks (2 consecutive periods)
  fridayContiguousBlocks: boolean // enable 2-period blocks on Friday
}

export interface DaySchedule {
  day: Day
  periods: Map<number, { subject: Subject, teacher: Teacher, classroom: Classroom }>
  // Map of period number -> assigned resources
}

export interface WeeklySchedule {
  schoolLevel: SchoolLevel
  term: Term
  schoolYear: string
  subjects: Subject[]
  daySchedules: DaySchedule[]
  conflicts: ScheduleConflict[]
  hgpSchedules: HGPSchedule[]
}

export interface ScheduleConflict {
  id: string
  type: "TIME_CLASH" | "TEACHER_UNAVAILABLE" | "ROOM_UNAVAILABLE" | "POLICY_VIOLATION"
  severity: "ERROR" | "WARNING"
  description: string
  suggestedSolution?: string
}

export interface HGPSchedule {
  gradeLevel: number
  day: Day
  period: number
  duration: number // usually 1 period, but configurable
  teacher: Teacher // assigned adviser
  classroom: Classroom
}

// Policy 5: HGP time assignment is per grade level, flexible based on teacher/adviser availability
// Not fixed/hardcoded time slot for all grade levels
export interface HGPConfig {
  // HGP is Friday-only
  day: Day.FRI
  // Per grade level assignment - flexible, constraint-based
  // Key: grade level, Value: assigned period (based on teacher availability)
  gradePeriodAssignments: Record<number, number[]> // grade -> [period numbers]
  // Policy 5: HGP duration per grade level (could vary)
  gradeDurations: Record<number, number> // grade -> number of periods (e.g. {7: 1, 8: 1, 9: 1, 10: 1, 11: 2, 12: 2})
}

// Policy 6: JHS subjects - "as is" per term but CRUD operable
// Policy 7: SHS subjects - term-specific, manually managed by Admin (not auto-copy from previous term)
export interface TermSubjects {
  schoolLevel: SchoolLevel
  term: Term
  subjects: Subject[] // manually listed per term, not auto-copied
  // For SHS: each term has its own subject list
  // For JHS: same subjects across terms but still CRUD-able
}

// Policy 6/7: Subject CRUD operations are admin-controlled
export interface SubjectCRUDConfig {
  canCreate: boolean // Admin enables
  canEdit: boolean // Admin enables
  canDelete: boolean // Admin enables
  canReorder: boolean // Admin enables (for meeting order)
}