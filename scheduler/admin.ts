/**
 * ATLAS Scheduler - Admin Configuration
 * Handles policy 1 (meetings per week), policy 6 (JHS CRUD), policy 7 (SHS term-specific)
 * and other admin-controlled settings
 */
import { 
  Subject, SchoolLevel, Term, SubjectType, 
  SubjectCRUDConfig
} from "./models"

/**
 * Policy 1: Admin-configurable meetings per week
 * Not rigid 4x - Admin decides 4, 5, or other per subject
 */
export interface MeetingsConfig {
  // Per subject ID, the configured weekly meeting count
  [subjectId: string]: number
}

/**
 * Policy 6: JHS subjects - "as is" per term but CRUD operable
 * Admin can create, read, update, delete subjects per term/grade
 */
export interface JHSSubjectManagement {
  // CRUD operations per grade/term
  // Admin can edit any hours/week, weekly meetings, preferred days, etc.
  canEditSubject(subject: Subject): boolean
  canCreateSubject(gradeLevel: number, term: Term): boolean
  canDeleteSubject(subjectId: string): boolean
  canReorderSubjects(subjects: Subject[]): boolean
  
  // Policy 6: Subject list stays "as is" per grade/curriculum within term
  // But Admin can still edit individual subject details
  getEffectiveSubjects(gradeLevel: number, term: Term): Subject[]
}

/**
 * Policy 7: SHS subjects - term-specific, manually managed by Admin
 * Admin manually lays down subjects per term (not auto-copy from previous term)
 * UI and data model support term-specific subject list
 */
export interface SHSSubjectManagement {
  // Per term, Admin manually specifies subject list
  // Not auto-copied from previous term
  termSubjects: Map<Term, Subject[]> // term -> subject list for that term
  
  // Get subjects for a specific term
  getSubjectsForTerm(term: Term): Subject[]
  
  // Admin adds subject to specific term (not auto-copy)
  addSubjectToTerm(subject: Subject, term: Term): boolean
  
  // Admin removes subject from term
  removeSubjectFromTerm(subjectId: string, term: Term): boolean
  
  // Admin edits subject within term
  editSubjectInTerm(subject: Subject, term: Term): boolean
  
  // Policy 7: Check if subject exists in term
  subjectExistsInTerm(subjectId: string, term: Term): boolean
}

/**
 * Combined admin configuration for both JHS and SHS
 */
export interface AdminConfig {
  // Policy 1: Meetings per week configuration
  meetingsConfig: MeetingsConfig
  
  // Policy 6: JHS subject management
  jhsManagement: JHSSubjectManagement
  
  // Policy 7: SHS subject management
  shsManagement: SHSSubjectManagement
  
  // Policy 2-4: Scheduler configuration
  schedulerConfig: SchedulePatternConfig
  
  // Policy 5: HGP configuration
  hgpConfig: {
    enabled: boolean
    perGradeDurations: Record<number, number> // grade -> number of periods
    preferredAdvisers: Map<number, string> // grade -> adviser name
  }
}