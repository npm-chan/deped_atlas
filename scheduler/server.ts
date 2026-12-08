/**
 * ATLAS Scheduler - Full-Stack Web Application
 * Express server with API endpoints for all 7 policies
 */
import express from "express"
import cors from "cors"
import { 
  SchoolLevel, Term, Day, SubjectType, 
  Subject, Teacher, Classroom, SchedulePatternConfig,
  HGPSchedule, ScheduleConflict
} from "./models"
import { Scheduler } from "./engine"
import { 
  validateAllPolicies, 
  validatePolicy1_MeetingsPerWeek,
  validatePolicy2_ConsistentPeriodMonThu,
  validatePolicy3_SplitSchedule,
  validatePolicy4_FridaySchedule,
  validatePolicy5_HGPPerGrade,
  validatePolicy6_JHSCRUD,
  validatePolicy7_SHSTermSpecific
} from "./policies"

// Initialize Express app
const app = express()
app.use(cors())
app.use(express.json())

// Teacher and classroom pools (in real app, these come from DB)
const teacherPool: Teacher[] = [
  { id: "t1", name: "Ms. Reyes", gradeLevels: [SchoolLevel.JHS], specializations: ["Math", "English"], availability: { [Day.MON]: [true,false,false,false,false,false,false], [Day.TUE]: [true,false,false,false,false,false,false], [Day.WED]: [true,false,false,false,false,false,false], [Day.THU]: [true,false,false,false,false,false,false], [Day.FRI]: [true,false,false,false,false,false,false] } },
  { id: "t2", name: "Mr. Cruz", gradeLevels: [SchoolLevel.JHS], specializations: ["TLE", "Science"], availability: { [Day.MON]: [true,false,false,false,false,false,false], [Day.TUE]: [true,false,false,false,false,false,false], [Day.WED]: [true,false,false,false,false,false,false], [Day.THU]: [true,false,false,false,false,false,false], [Day.FRI]: [true,false,false,false,false,false,false] } },
  { id: "t3", name: "Ms. Domingo", gradeLevels: [SchoolLevel.JHS], specializations: ["ESP", "Filipino"], availability: { [Day.MON]: [true,false,false,false,false,false,false], [Day.TUE]: [true,false,false,false,false,false,false], [Day.WED]: [true,false,false,false,false,false,false], [Day.THU]: [true,false,false,false,false,false,false], [Day.FRI]: [true,false,false,false,false,false,false] } },
  { id: "t4", name: "Ms. Bautista", gradeLevels: [SchoolLevel.JHS], specializations: ["English", "Araling Panlipunan"], availability: { [Day.MON]: [true,false,false,false,false,false,false], [Day.TUE]: [true,false,false,false,false,false,false], [Day.WED]: [true,false,false,false,false,false,false], [Day.THU]: [true,false,false,false,false,false,false], [Day.FRI]: [true,false,false,false,false,false,false] } },
  { id: "t5", name: "Mr. Lim", gradeLevels: [SchoolLevel.JHS], specializations: ["TLE", "Math"], availability: { [Day.MON]: [true,false,false,false,false,false,false], [Day.TUE]: [true,false,false,false,false,false,false], [Day.WED]: [true,false,false,false,false,false,false], [Day.THU]: [true,false,false,false,false,false,false], [Day.FRI]: [true,false,false,false,false,false,false] } },
  { id: "t6", name: "Ms. Garcia", gradeLevels: [SchoolLevel.SHS], specializations: ["English", "Filipino"], availability: { [Day.MON]: [true,false,false,false,false,false,false], [Day.TUE]: [true,false,false,false,false,false,false], [Day.WED]: [true,false,false,false,false,false,false], [Day.THU]: [true,false,false,false,false,false,false], [Day.FRI]: [true,false,false,false,false,false,false] } },
  { id: "t7", name: "Mr. Santos", gradeLevels: [SchoolLevel.SHS], specializations: ["Math", "Science"], availability: { [Day.MON]: [true,false,false,false,false,false,false], [Day.TUE]: [true,false,false,false,false,false,false], [Day.WED]: [true,false,false,false,false,false,false], [Day.THU]: [true,false,false,false,false,false,false], [Day.FRI]: [true,false,false,false,false,false,false] } },
]

const classroomPool: Classroom[] = [
  { id: "c1", name: "Room 7-A", capacity: 40, gradeLevels: [SchoolLevel.JHS] },
  { id: "c2", name: "Room 7-B", capacity: 40, gradeLevels: [SchoolLevel.JHS] },
  { id: "c3", name: "Room 8-A", capacity: 40, gradeLevels: [SchoolLevel.JHS] },
  { id: "c4", name: "Room 11-A", capacity: 40, gradeLevels: [SchoolLevel.SHS] },
  { id: "c5", name: "Room 12-A", capacity: 40, gradeLevels: [SchoolLevel.SHS] },
]

// Schedule pattern config
const schedulerConfig: SchedulePatternConfig = {
  consistentPeriods: true,
  allowSplitByDay: true,
  fridayPatternDifferent: true,
  fridayContiguousBlocks: true
}

// CRUD config
const crudConfig: SubjectCRUDConfig = {
  canCreate: true,
  canEdit: true,
  canDelete: true,
  canReorder: true
}

// Create scheduler instance
const scheduler = new Scheduler(schedulerConfig, crudConfig, teacherPool, classroomPool)

// ========== API ROUTES ==========

/**
 * GET /api/health - Health check
 */
app.get("/api/health", (req, res) => {
  res.json({ status: "ok", message: "ATLAS Scheduler API is running" })
})

/**
 * GET /api/policies/status - Get policy compliance status for all subjects
 */
app.get("/api/policies/status", (req, res) => {
  // Get subjects from query (in real app, fetch from DB)
  const { subjects } = req.query
  let subjectsList: Subject[]
  
  if (subjects) {
    try {
      subjectsList = JSON.parse(subjects as string)
    } catch {
      return res.status(400).json({ error: "Invalid subjects JSON" })
    }
  } else {
    // Return default demo subjects
    subjectsList = []
  }
  
  // Working term
  const workingTerm: Term = Term.FIRST
  
  // HGP schedules (mock - in real app, from DB)
  const gradeLevels = [7, 8, 9, 10, 11, 12]
  const hgpSchedules: HGPSchedule[] = []
  
  // Check HGP per grade
  for (const grade of gradeLevels) {
    hgpSchedules.push({ gradeLevel: grade, day: Day.FRI, period: 1, duration: 1, teacher: teacherPool[0], classroom: classroomPool[0] })
  }
  
  // Validate all policies
  const conflicts = validateAllPolicies(subjectsList, workingTerm, hgpSchedules, gradeLevels)
  
  // Count by severity
  const errorCount = conflicts.filter(c => c.severity === "ERROR").length
  const warningCount = conflicts.filter(c => c.severity === "WARNING").length
  const infoCount = conflicts.filter(c => c.severity === "INFO").length
  
  res.json({
    totalConflicts: conflicts.length,
    errors: errorCount,
    warnings: warningCount,
    info: infoCount,
    policyCompliance: {
      policy1: validatePolicy1_MeetingsPerWeek(subjectsList).length === 0,
      policy2: validatePolicy2_ConsistentPeriodMonThu(subjectsList).length === 0,
      policy3: validatePolicy3_SplitSchedule(subjectsList).length === 0,
      policy4: validatePolicy4_FridaySchedule(subjectsList).length === 0,
      policy5: validatePolicy5_HGPPerGrade(hgpSchedules, gradeLevels).length === 0,
      policy6: validatePolicy6_JHSCRUD(subjectsList).valid,
      policy7: validatePolicy7_SHSTermSpecific(subjectsList, workingTerm).valid
    }
  })
})

/**
 * POST /api/schedule/generate - Generate weekly schedule
 */
app.post("/api/schedule/generate", (req, res) => {
  const { subjects } = req.body
  
  if (!subjects || !Array.isArray(subjects)) {
    return res.status(400).json({ error: "Subjects array is required" })
  }
  
  try {
    // Generate schedule
    const result = scheduler.generateWeeklySchedule(subjects)
    
    // Validate policies
    const conflicts = validateAllPolicies(
      subjects, 
      Term.FIRST, 
      result.hgpSchedules,
      [7, 8, 9, 10, 11, 12]
    )
    
    res.json({
      success: true,
      schedule: result,
      policyValidation: {
        conflicts,
        isValid: conflicts.length === 0,
        conflictCount: conflicts.length
      }
    })
  } catch (error) {
    console.error("Schedule generation error:", error)
    res.status(500).json({ error: "Failed to generate schedule", details: error.message })
  }
})

/**
 * POST /api/subjects/validate - Validate subjects against all policies
 */
app.post("/api/subjects/validate", (req, res) => {
  const { subjects, workingTerm } = req.body
  
  if (!subjects || !Array.isArray(subjects)) {
    return res.status(400).json({ error: "Subjects array is required" })
  }
  
  if (!workingTerm) {
    return res.status(400).json({ error: "Working term is required" })
  }
  
  try {
    // HGP schedules (empty - will be generated by engine)
    const hgpSchedules: HGPSchedule[] = []
    const gradeLevels = [7, 8, 9, 10, 11, 12]
    
    const conflicts = validateAllPolicies(subjects, workingTerm, hgpSchedules, gradeLevels)
    
    // Group conflicts by policy
    const byPolicy: Record<string, ScheduleConflict[]> = {
      policy1: [],
      policy2: [],
      policy3: [],
      policy4: [],
      policy5: [],
      policy6: [],
      policy7: []
    }
    
    for (const conflict of conflicts) {
      // Map conflict type to policy
      if (conflict.description.includes("weeklyMeetings not configured")) {
        byPolicy.policy1.push(conflict)
      } else if (conflict.description.includes("consistent-period")) {
        byPolicy.policy2.push(conflict)
      } else if (conflict.description.includes("Split assignment")) {
        byPolicy.policy3.push(conflict)
      } else if (conflict.description.includes("Friday")) {
        byPolicy.policy4.push(conflict)
      } else if (conflict.description.includes("HGP")) {
        byPolicy.policy5.push(conflict)
      } else if (conflict.description.includes("JHS")) {
        byPolicy.policy6.push(conflict)
      } else if (conflict.description.includes("SHS") || conflict.description.includes("term")) {
        byPolicy.policy7.push(conflict)
      } else {
        // Default categorization
        byPolicy.policy1.push(conflict)
      }
    }
    
    res.json({
      valid: conflicts.length === 0,
      totalConflicts: conflicts.length,
      byPolicy,
      conflictDetails: conflicts.map(c => ({
        id: c.id,
        type: c.type,
        severity: c.severity,
        description: c.description,
        suggestedSolution: c.suggestedSolution
      }))
    })
  } catch (error) {
    console.error("Validation error:", error)
    res.status(500).json({ error: "Failed to validate subjects", details: error.message })
  }
})

/**
 * POST /api/admin/meetings - Policy 1: Set weekly meetings per subject
 */
app.post("/api/admin/meetings", (req, res) => {
  const { subjectId, meetingCount } = req.body
  
  if (!subjectId || meetingCount === undefined) {
    return res.status(400).json({ error: "subjectId and meetingCount are required" })
  }
  
  try {
    // Find subject and set meetings
    const subject = scheduler["setWeeklyMeetings"]({ ...subjectsMap[subjectId] }, meetingCount)
    
    res.json({
      success: true,
      subjectId,
      weeklyMeetings: meetingCount,
      message: `Weekly meetings set to ${meetingCount} for subject ${subjectId}`
    })
  } catch (error) {
    res.status(500).json({ error: "Failed to set weekly meetings", details: error.message })
  }
})

/**
 * GET /api/admin/config - Get admin configuration
 */
app.get("/api/admin/config", (req, res) => {
  res.json({
    schedulerConfig,
    crudConfig,
    availableGrades: [7, 8, 9, 10, 11, 12],
    availableTerms: [Term.FIRST, Term.SECOND, Term.THIRD, Term.FOURTH]
  })
})

/**
 * POST /api/admin/subjects - Create/update subject (Policy 6 & 7)
 */
app.post("/api/admin/subjects", (req, res) => {
  const { subject, action } = req.body // action: "create", "update", "delete"
  
  if (!subject) {
    return res.status(400).json({ error: "Subject data is required" })
  }
  
  try {
    // In a real app, this would save to DB
    // For now, validate based on policies
    const { schoolLevel, gradeLevel, term, weeklyMeetings, isFridayOnly } = subject
    
    let validationResult: any = { valid: true, errors: [] as string[] }
    
    // Policy 6: JHS validation
    if (schoolLevel === SchoolLevel.JHS) {
      if (gradeLevel < 7 || gradeLevel > 10) {
        validationResult.errors.push("JHS grade level must be 7-10")
        validationResult.valid = false
      }
      if (weeklyMeetings === undefined) {
        validationResult.errors.push("weeklyMeetings must be configured (Policy 1)")
        validationResult.valid = false
      }
    }
    
    // Policy 7: SHS validation
    if (schoolLevel === SchoolLevel.SHS) {
      if (gradeLevel < 11 || gradeLevel > 12) {
        validationResult.errors.push("SHS grade level must be 11-12")
        validationResult.valid = false
      }
      if (!term) {
        validationResult.errors.push("term must be specified (Policy 7: manual per term)")
        validationResult.valid = false
      }
    }
    
    if (validationResult.valid) {
      res.json({
        success: true,
        message: `${action || 'saved'} successful`,
        subject
      })
    } else {
      res.status(400).json({
        success: false,
        errors: validationResult.errors
      })
    }
  } catch (error) {
    res.status(500).json({ error: "Failed to process subject", details: error.message })
  }
}

// In-memory subject map for demo (in real app, use database)
const subjectsMap: Map<string, Subject> = new Map()

// Start server
const PORT = process.env.PORT || 3000
app.listen(PORT, () => {
  console.log(`🗓️  ATLAS Scheduler API running at http://localhost:${PORT}`)
  console.log(`📚 Available endpoints:`)
  console.log(`   GET  /api/health`)
  console.log(`   GET  /api/policies/status`)
  console.log(`   POST /api/schedule/generate`)
  console.log(`   POST /api/subjects/validate`)
  console.log(`   POST /api/admin/meetings`)
  console.log(`   GET  /api/admin/config`)
  console.log(`   POST /api/admin/subjects`)
})

export { app, scheduler, subjectsMap }