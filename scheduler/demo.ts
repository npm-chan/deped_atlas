/**
 * ATLAS Scheduler - Demonstration
 * Shows how all policies are implemented together
 */

import { 
  SchoolLevel, Term, Day, SubjectType, Subject,
  Teacher, Classroom, SchedulePatternConfig
} from "./models"
import { Scheduler } from "./engine"
import { 
  validateAllPolicies, 
  HGPSchedule 
} from "./policies"

// === SETUP: Teachers, Classrooms, Config ===

// Teachers with specializations and availability
const teachers: Teacher[] = [
  // Grade 7 advisers
  { id: "t1", name: "Ms. Reyes", gradeLevels: [SchoolLevel.JHS], specializations: ["Math", "English"], availability: { [Day.MON]: [true,false,false,false,false,false,false], [Day.TUE]: [true,false,false,false,false,false,false], [Day.WED]: [true,false,false,false,false,false,false], [Day.THU]: [true,false,false,false,false,false,false], [Day.FRI]: [true,false,false,false,false,false,false] } },
  { id: "t2", name: "Mr. Cruz", gradeLevels: [SchoolLevel.JHS], specializations: ["TLE", "Science"], availability: { [Day.MON]: [true,false,false,false,false,false,false], [Day.TUE]: [true,false,false,false,false,false,false], [Day.WED]: [true,false,false,false,false,false,false], [Day.THU]: [true,false,false,false,false,false,false], [Day.FRI]: [true,false,false,false,false,false,false] } },
  { id: "t3", name: "Ms. Domingo", gradeLevels: [SchoolLevel.JHS], specializations: ["ESP", "Filipino"], availability: { [Day.MON]: [true,false,false,false,false,false,false], [Day.TUE]: [true,false,false,false,false,false,false], [Day.WED]: [true,false,false,false,false,false,false], [Day.THU]: [true,false,false,false,false,false,false], [Day.FRI]: [true,false,false,false,false,false,false] } },
  
  // Grade 8 advisers
  { id: "t4", name: "Ms. Bautista", gradeLevels: [SchoolLevel.JHS], specializations: ["English", "Araling Panlipunan"], availability: { [Day.MON]: [true,false,false,false,false,false,false], [Day.TUE]: [true,false,false,false,false,false,false], [Day.WED]: [true,false,false,false,false,false,false], [Day.THU]: [true,false,false,false,false,false,false], [Day.FRI]: [true,false,false,false,false,false,false] } },
  { id: "t5", name: "Mr. Lim", gradeLevels: [SchoolLevel.JHS], specializations: ["TLE", "Math"], availability: { [Day.MON]: [true,false,false,false,false,false,false], [Day.TUE]: [true,false,false,false,false,false,false], [Day.WED]: [true,false,false,false,false,false,false], [Day.THU]: [true,false,false,false,false,false,false], [Day.FRI]: [true,false,false,false,false,false,false] } },
  
  // SHS teachers
  { id: "t6", name: "Ms. Garcia", gradeLevels: [SchoolLevel.SHS], specializations: ["English", "Filipino"], availability: { [Day.MON]: [true,false,false,false,false,false,false], [Day.TUE]: [true,false,false,false,false,false,false], [Day.WED]: [true,false,false,false,false,false,false], [Day.THU]: [true,false,false,false,false,false,false], [Day.FRI]: [true,false,false,false,false,false,false] } },
  { id: "t7", name: "Mr. Santos", gradeLevels: [SchoolLevel.SHS], specializations: ["Math", "Science"], availability: { [Day.MON]: [true,false,false,false,false,false,false], [Day.TUE]: [true,false,false,false,false,false,false], [Day.WED]: [true,false,false,false,false,false,false], [Day.THU]: [true,false,false,false,false,false,false], [Day.FRI]: [true,false,false,false,false,false,false] } },
]

// Classrooms
const classrooms: Classroom[] = [
  { id: "c1", name: "Room 7-A", capacity: 40, gradeLevels: [SchoolLevel.JHS] },
  { id: "c2", name: "Room 7-B", capacity: 40, gradeLevel: [SchoolLevel.JHS] },
  { id: "c3", name: "Room 8-A", capacity: 40, gradeLevels: [SchoolLevel.JHS] },
  { id: "c4", name: "Room 11-A", capacity: 40, gradeLevels: [SchoolLevel.SHS] },
  { id: "c5", name: "Room 12-A", capacity: 40, gradeLevels: [SchoolLevel.SHS] },
]

// Schedule pattern config (policies 2-4)
const schedulerConfig: SchedulePatternConfig = {
  consistentPeriods: true,       // Policy 2: enforce consistent Mon-Thu periods
  allowSplitByDay: true,         // Policy 3: allow split/rotation schedules
  fridayPatternDifferent: true,  // Policy 4: Friday pattern can differ from Mon-Thu
  fridayContiguousBlocks: true   // Policy 4: enable 2-period blocks on Friday
}

// CRUD config (policies 6-7)
const crudConfig: SubjectCRUDConfig = {
  canCreate: true,
  canEdit: true,
  canDelete: true,
  canReorder: true
}

// === CREATE SCHEDULER ===
const scheduler = new Scheduler(schedulerConfig, crudConfig, teachers, classrooms)

// === CREATE SUBJECTS (per specification) ===

// JHS Subjects - Grades 7-10, meet 4x/week Mon-Thu (Policy 1: Admin configurable, not hardcoded)
const jhsSubjects: Subject[] = [
  // Grade 7
  {
    id: "s1", code: "ENG7", name: "English 7", type: SubjectType.CORE,
    schoolLevel: SchoolLevel.JHS, gradeLevel: 7, term: Term.FIRST, schoolYear: "2026-2027",
    units: 10, hoursPerWeek: 4, weeklyMeetings: 4, // Policy 1: Admin set to 4 (could be 5 too)
    preferredDays: [Day.MON, Day.TUE, Day.WED, Day.THU],
    isFridayOnly: false, isHGP: false,
    periodAssignments: {},
    status: "active"
  },
  {
    id: "s2", code: "MATH7", name: "Math 7", type: SubjectType.CORE,
    schoolLevel: SchoolLevel.JHS, gradeLevel: 7, term: Term.FIRST, schoolYear: "2026-2027",
    units: 10, hoursPerWeek: 4, weeklyMeetings: 4,
    preferredDays: [Day.MON, Day.TUE, Day.WED, Day.THU],
    isFridayOnly: false, isHGP: false,
    periodAssignments: {},
    status: "active"
  },
  {
    id: "s3", code: "TLE7", name: "Technology and Livelihood Education 7", type: SubjectType.CORE,
    schoolLevel: SchoolLevel.JHS, gradeLevel: 7, term: Term.FIRST, schoolYear: "2026-2027",
    units: 10, hoursPerWeek: 4, weeklyMeetings: 4,
    preferredDays: [Day.MON, Day.TUE, Day.WED, Day.THU],
    isFridayOnly: false, isHGP: false,
    periodAssignments: {},
    status: "active"
  },
  {
    id: "s4", code: "ESP7", name: "Edukasyon sa Pagpapakatao 7", type: SubjectType.CORE,
    schoolLevel: SchoolLevel.JHS, gradeLevel: 7, term: Term.FIRST, schoolYear: "2026-2027",
    units: 10, hoursPerWeek: 4, weeklyMeetings: 4,
    preferredDays: [Day.MON, Day.TUE, Day.WED, Day.THU],
    isFridayOnly: false, isHGP: false,
    periodAssignments: {},
    status: "active"
  },
  
  // Grade 8
  {
    id: "s5", code: "ENG8", name: "English 8", type: SubjectType.CORE,
    schoolLevel: SchoolLevel.JHS, gradeLevel: 8, term: Term.FIRST, schoolYear: "2026-2027",
    units: 10, hoursPerWeek: 4, weeklyMeetings: 4,
    preferredDays: [Day.MON, Day.TUE, Day.WED, Day.THU],
    isFridayOnly: false, isHGP: false,
    periodAssignments: {},
    status: "active"
  },
  {
    id: "s6", code: "MATH8", name: "Math 8", type: SubjectType.CORE,
    schoolLevel: SchoolLevel.JHS, gradeLevel: 8, term: Term.FIRST, schoolYear: "2026-2027",
    units: 10, hoursPerWeek: 4, weeklyMeetings: 4,
    preferredDays: [Day.MON, Day.TUE, Day.WED, Day.THU],
    isFridayOnly: false, isHGP: false,
    periodAssignments: {},
    status: "active"
  },
  
  // Grade 9
  {
    id: "s7", code: "ESP9", name: "Edukasyon sa Pagpapakatao 9", type: SubjectType.CORE,
    schoolLevel: SchoolLevel.JHS, gradeLevel: 9, term: Term.FIRST, schoolYear: "2026-2027",
    units: 10, hoursPerWeek: 4, weeklyMeetings: 4,
    preferredDays: [Day.MON, Day.TUE, Day.WED, Day.THU],
    isFridayOnly: false, isHGP: false,
    periodAssignments: {},
    status: "active"
  },
  {
    id: "s8", code: "TLE9", name: "Technology and Livelihood Education 9", type: SubjectType.CORE,
    schoolLevel: SchoolLevel.JHS, gradeLevel: 9, term: Term.FIRST, schoolYear: "2026-2027",
    units: 10, hoursPerWeek: 4, weeklyMeetings: 4,
    preferredDays: [Day.MON, Day.TUE, Day.WED, Day.THU],
    isFridayOnly: false, isHGP: false,
    periodAssignments: {},
    status: "active"
  },
  
  // Grade 10
  {
    id: "s9", code: "MATH10", name: "Math 10", type: SubjectType.CORE,
    schoolLevel: SchoolLevel.JHS, gradeLevel: 10, term: Term.FIRST, schoolYear: "2026-2027",
    units: 10, hoursPerWeek: 4, weeklyMeetings: 4,
    preferredDays: [Day.MON, Day.TUE, Day.WED, Day.THU],
    isFridayOnly: false, isHGP: false,
    periodAssignments: {},
    status: "active"
  },
  {
    id: "s10", code: "SCI10", name: "Science 10", type: SubjectType.CORE,
    schoolLevel: SchoolLevel.JHS, gradeLevel: 10, term: Term.FIRST, schoolYear: "2026-2027",
    units: 10, hoursPerWeek: 4, weeklyMeetings: 4,
    preferredDays: [Day.MON, Day.TUE, Day.WED, Day.THU],
    isFridayOnly: false, isHGP: false,
    periodAssignments: {},
    status: "active"
  }
]

// SHS Subjects - Grades 11-12, term-specific, manually managed by Admin (Policy 7)
const shsSubjects: Subject[] = [
  // Grade 11, 1st Term
  {
    id: "s11", code: "STEM11", name: "STEM Strand 11", type: SubjectType.SPECIALIZED,
    schoolLevel: SchoolLevel.SHS, gradeLevel: 11, term: Term.FIRST, schoolYear: "2026-2027",
    units: 10, hoursPerWeek: 5, weeklyMeetings: 5, // Policy 1: Admin set 5 for SHS
    preferredDays: [Day.MON, Day.TUE, Day.WED, Day.THU, Day.FRI],
    isFridayOnly: false, isHGP: false,
    periodAssignments: {},
    status: "active"
  },
  {
    id: "s12", code: "HUMSS11", name: "HUMSS Strand 11", type: SubjectType.SPECIALIZED,
    schoolLevel: SchoolLevel.SHS, gradeLevel: 11, term: Term.FIRST, schoolYear: "2026-2027",
    units: 10, hoursPerWeek: 5, weeklyMeetings: 5,
    preferredDays: [Day.MON, Day.TUE, Day.WED, Day.THU, Day.FRI],
    isFridayOnly: false, isHGP: false,
    periodAssignments: {},
    status: "active"
  },
  // Grade 12, 1st Term - different subjects (Policy 7: per term, not auto-copy)
  {
    id: "s13", code: "STEM12", name: "STEM Strand 12", type: SubjectType.SPECIALIZED,
    schoolLevel: SchoolLevel.SHS, gradeLevel: 12, term: Term.FIRST, schoolYear: "2026-2027",
    units: 10, hoursPerWeek: 5, weeklyMeetings: 5,
    preferredDays: [Day.MON, Day.TUE, Day.WED, Day.THU, Day.FRI],
    isFridayOnly: false, isHGP: false,
    periodAssignments: {},
    status: "active"
  },
  {
    id: "s14", code: "ABM12", name: "Accountancy, Business and Management 12", type: SubjectType.SPECIALIZED,
    schoolLevel: SchoolLevel.SHS, gradeLevel: 12, term: Term.FIRST, schoolYear: "2026-2027",
    units: 10, hoursPerWeek: 5, weeklyMeetings: 5,
    preferredDays: [Day.MON, Day.TUE, Day.WED, Day.THU, Day.FRI],
    isFridayOnly: false, isHGP: false,
    periodAssignments: {},
    status: "active"
  }
]

// Friday-only subjects (Policy 4)
const fridayOnlySubjects: Subject[] = [
  {
    id: "s15", code: "TLE-FRI", name: "Technology and Livelihood Education (Friday Block)", type: SubjectType.CORE,
    schoolLevel: SchoolLevel.JHS, gradeLevel: 7, term: Term.FIRST, schoolYear: "2026-2027",
    units: 10, hoursPerWeek: 2, weeklyMeetings: 2,
    preferredDays: [Day.FRI],
    isFridayOnly: true, isHGP: false,
    periodAssignments: {},
    status: "active"
  },
  {
    id: "s16", code: "ESP-FRI", name: "Edukasyon sa Pagpapakatao (Friday Block)", type: SubjectType.CORE,
    schoolLevel: SchoolLevel.JHS, gradeLevel: 7, term: Term.FIRST, schoolYear: "2026-2027",
    units: 10, hoursPerWeek: 2, weeklyMeetings: 2,
    preferredDays: [Day.FRI],
    isFridayOnly: true, isHGP: false,
    periodAssignments: {},
    status: "active"
  }
]

// HGP subjects (Policy 5)
const hgpSubjects: Subject[] = [
  {
    id: "s17", code: "HGP7", name: "Homeroom Guidance 7", type: SubjectType.CORE,
    schoolLevel: SchoolLevel.JHS, gradeLevel: 7, term: Term.FIRST, schoolYear: "2026-2027",
    units: 5, hoursPerWeek: 1, weeklyMeetings: 1,
    preferredDays: [Day.FRI],
    isFridayOnly: true, isHGP: true,
    hgpGradeLevel: 7,
    periodAssignments: {},
    status: "active"
  },
  {
    id: "s18", code: "HGP8", name: "Homeroom Guidance 8", type: SubjectType.CORE,
    schoolLevel: SchoolLevel.JHS, gradeLevel: 8, term: Term.FIRST, schoolYear: "2026-2027",
    units: 5, hoursPerWeek: 1, weeklyMeetings: 1,
    preferredDays: [Day.FRI],
    isFridayOnly: true, isHGP: true,
    hgpGradeLevel: 8,
    periodAssignments: {},
    status: "active"
  },
  {
    id: "s19", code: "HGP11", name: "Homeroom Guidance 11", type: SubjectType.CORE,
    schoolLevel: SchoolLevel.SHS, gradeLevel: 11, term: Term.FIRST, schoolYear: "2026-2027",
    units: 5, hoursPerWeek: 1, weeklyMeetings: 1,
    preferredDays: [Day.FRI],
    isFridayOnly: true, isHGP: true,
    hgpGradeLevel: 11,
    periodAssignments: {},
    status: "active"
  }
]

// Combine all subjects
const allSubjects: Subject[] = [...jhsSubjects, ...shsSubjects, ...fridayOnlySubjects, ...hgpSubjects]

// === GENERATE SCHEDULE ===
console.log("=== Generating Weekly Schedule ===\n")

const weeklySchedule = scheduler.generateWeeklySchedule(allSubjects)

// Print day schedules
for (const daySchedule of weeklySchedule.daySchedules) {
  const dayName = daySchedule.day
  const periods: any[] = []
  
  for (const [period, assigned] of Array.from(daySchedule.periods.entries()).sort((a, b) => a[0] - b[0])) {
    periods.push(`P${period}: ${assigned.subject.code} (${assigned.subject.name}) - ${assigned.teacher.name}`)
  }
  
  console.log(`${dayName}: ${periods.length > 0 ? periods.join(" | ") : "No periods assigned"}`)
}

// Print HGP schedules
console.log("\n=== HGP Schedules (Policy 5) ===")
for (const hgp of weeklySchedule.hgpSchedules) {
  console.log(`Grade ${hgp.gradeLevel}: Friday Period ${hgp.period} - Teacher: ${hgp.teacher.name}`)
}

// Validate all policies
console.log("\n=== Policy Validation ===")
const conflicts = validateAllPolicies(allSubjects, Term.FIRST, weeklySchedule.hgpSchedules, [7, 8, 9, 10, 11, 12])

if (conflicts.length === 0) {
  console.log("All policies validated successfully! ✓")
} else {
  console.log(`Found ${conflicts.length} policy violations:`)
  for (const conflict of conflicts) {
    console.log(`[${conflict.severity}] ${conflict.description}`)
    if (conflict.suggestedSolution) {
      console.log(`   → Solution: ${conflict.suggestedSolution}`)
    }
  }
}

// Show subject meeting configs (Policy 1)
console.log("\n=== Subject Weekly Meetings Config (Policy 1) ===")
for (const subj of allSubjects) {
  const level = subj.schoolLevel === SchoolLevel.JHS ? "JHS" : "SHS"
  console.log(`${subj.code} ${subj.name} [${level} Grade ${subj.gradeLevel}]: ${subj.weeklyMeetings || 'NOT CONFIGURED'} meetings/week`)
}

// Show Friday schedule details (Policy 4)
console.log("\n=== Friday Schedule Details (Policy 4) ===")
const friSchedule = weeklySchedule.daySchedules.find(d => d.day === Day.FRI)
if (friSchedule) {
  for (const [period, assigned] of Array.from(friSchedule.periods.entries()).sort((a, b) => a[0] - b[0])) {
    console.log(`Friday P${period}: ${assigned.subject.code} - ${assigned.subject.name} (${assigned.subject.isFridayOnly ? "Friday-only" : "Regular"})`)
  }
}

// Show split/rotation assignments (Policy 3)
console.log("\n=== Split/Rotation Assignments (Policy 3) ===")
for (const subj of allSubjects) {
  if (subj.splitAssignments) {
    console.log(`${subj.code}: ${JSON.stringify(subj.splitAssignments)}`)
  }
}