# ATLAS Scheduler - Integration Guide

## Overview
The scheduler modules (`scheduler/models.ts`, `scheduler/engine.ts`, `scheduler/policies.ts`, `scheduler/admin.ts`) are framework-agnostic TypeScript modules designed to integrate with the ATLAS backend system.

## Integration Patterns

### 1. REST API Integration
Connect the scheduler engine to your ATLAS backend via REST endpoints:

```typescript
// Example: Fetch subjects from ATLAS API
async function fetchSubjectsFromATLAS(): Promise<Subject[]> {
  const response = await fetch('/api/subjects', {
    method: 'GET',
    headers: {
      'Authorization': `Bearer ${atlasAuthToken}`,
      'Content-Type': 'application/json'
    }
  })
  const data = await response.json()
  return data.subjects // Array of Subject model objects
}

// Example: Save generated schedule back to ATLAS
async function saveScheduleToATLAS(schedule: WeeklySchedule): Promise<void> {
  await fetch('/api/schedule', {
    method: 'POST',
    headers: {
      'Authorization': `Bearer ${atlasAuthToken}`,
      'Content-Type': 'application/json'
    },
    body: JSON.stringify({
      scheduleId: schedule.id,
      generatedAt: new Date().toISOString(),
      daySchedules: schedule.daySchedules,
      hgpSchedules: schedule.hgpSchedules,
      policyCompliance: schedule.policyCompliance
    })
  })
}
```

### 2. Direct Database Integration (D1/SQL)
If ATLAS uses Cloudflare D1:

```typescript
import { db } from './atlas-d1-client' // Your existing D1 client

async function loadSubjectsFromDB(): Promise<Subject[]> {
  const results = await db.prepare(
    'SELECT * FROM subjects WHERE school_year = ? AND term = ?'
  ).bind('2026-2027', '1st').all()
  
  return results.results.map(row => ({
    id: row.id,
    code: row.subject_code,
    name: row.subject_name,
    schoolLevel: row.school_level as SchoolLevel,
    gradeLevel: row.grade_level,
    term: row.term as Term,
    units: row.units,
    hoursPerWeek: row.hours_per_week,
    weeklyMeetings: row.weekly_meetings,
    preferredDays: JSON.parse(row.preferred_days || '[]'),
    isFridayOnly: row.is_friday_only === 1,
    isHGP: row.is_hgp === 1,
    periodAssignments: JSON.parse(row.period_assignments || '{}'),
    splitAssignments: JSON.parse(row.split_assignments || '{}'),
    status: row.status
  }))
}
```

### 3. Freebuff Sites Integration
For ATLAS running on Freebuff Sites, use the existing bindings:

```typescript
// In a Cloudflare Worker
export default {
  async fetch(request, env) {
    // Get subjects from D1 binding
    const subjects = await getSubjectsFromD1(env.DB)
    
    // Run scheduler
    const scheduler = new Scheduler(config, crudConfig, teachers, classrooms)
    const result = scheduler.generateWeeklySchedule(subjects)
    
    // Save back via R2 or D1
    await saveScheduleToD1(env.DB, result)
    
    return new Response(JSON.stringify(result), { headers: { 'Content-Type': 'application/json' } })
  }
}
```

### 4. Next.js Integration
If ATLAS uses Next.js:

```typescript
// pages/api/schedule.ts
import { generateWeeklySchedule } from '../../scheduler/engine'
import { fetchSubjects } from '../../scheduler/api'

export default async function handler(req, res) {
  if (req.method === 'POST') {
    const subjects = await fetchSubjects()
    const scheduler = new Scheduler(config, crudConfig, teachers, classrooms)
    const result = scheduler.generateWeeklySchedule(subjects)
    res.status(200).json(result)
  }
}
```

## Data Flow

```
ATLAS Backend Database
        │
        ▼
fetch Subjects (Subject[])

        │
        ▼
Scheduler Engine (new Scheduler(config, crudConfig, teachers, classrooms))

        │
        ├─ generateWeeklySchedule() → Day schedules, HGP schedules
        ├─ validateAllPolicies() → ScheduleConflict[]
        └─ getters for specific policy results

        │
        ▼
Save results back to ATLAS DB
        │
        ▼
UI/Admin displays schedule
        │
        └─ Admin controls for:
           - Policy 1: weeklyMeetings per subject
           - Policy 6: JHS CRUD per term/grade
           - Policy 7: SHS term-specific subjects
           - Policy 3: Split/rotation UI
           - Policy 5: HGP assignment per grade
```

## Policy Integration Points

### Policy 1: Meetings per Week (Admin-configurable)
- **UI**: Admin sets `weeklyMeetings` per subject (4, 5, or other)
- **Engine**: `scheduler.setWeeklyMeetings(subjectId, count)`
- **DB**: Store in `subjects.weeklyMeetings` column
- **Integration point**: `/api/subjects/:id` - PUT `{ weeklyMeetings: number }`

### Policy 2: Consistent Periods Mon–Thu
- **Config**: `schedulerConfig.consistentPeriods: boolean`
- **Engine**: `scheduler.assignConsistentPeriods()`
- **Validation**: `validatePolicy2_ConsistentPeriodMonThu()`
- **Integration**: Ensure `periodAssignments` has Mon–Thu period numbers

### Policy 3: Split/Rotation Schedules
- **UI**: Per-day period assignments within same time slot
- **Engine**: `scheduler.assignSplitSchedule(subjectId, splitAssignments)`
- **Data shape**: `subject.splitAssignments: { [day: string]: string[] }`
- **Example**: `{ MON: ['TLE'], TUE: ['TLE'], WED: ['ESP'], THU: ['ESP'] }`

### Policy 4: Friday Schedule with Contiguous Blocks
- **Config**: `schedulerConfig.fridayContiguousBlocks: boolean`
- **Engine**: `scheduler.assignFridaySchedule()`, `scheduler.calculateFridayPeriods()`
- **HGP**: Automatically included in Friday schedule
- **Pattern**: 4 meetings → [1,2,4,5] (two 2-period blocks); 5 meetings → [1,2,3,5,6]
- **Integration**: `periodAssignments[Day.FRI]` with contiguous period numbers

### Policy 5: HGP per Grade Level (Flexible, not fixed)
- **Engine**: `scheduler.generateHGPSchedule()`
- **Logic**: Checks `teacher.availability[Day.FRI][period]` per grade level
- **Validation**: `validatePolicy5_HGPPerGrade()` ensures NOT all same period
- **Data**: `HGPSchedule { gradeLevel: number, period: number, teacher: Teacher }`
- **Integration**: Separate HGP table or `subjects` with `isHGP: true` and `hgpGradeLevel`

### Policy 6: JHS Subjects CRUD per Term
- **Admin**: `admin.jhsManagement` controls CRUD operations
- **Validation**: `validatePolicy6_JHSCRUD()` checks grade 7-10, weeklyMeetings configured
- **UI**: Admin can create/edit/delete subjects per grade/term
- **Data**: `subjects` table with `school_level = 'JHS'` and `grade_level 7-10`

### Policy 7: SHS Subjects Term-Specific/Manual
- **Admin**: `admin.shsManagement.termSubjects` Map<Term, Subject[]>
- **Validation**: `validatePolicy7_SHSTermSpecific()` checks term matches working term
- **UI**: Admin manually adds subjects to specific term (NOT auto-copied from previous term)
- **Data**: `subjects.term` must be specified and match `workingTerm`
- **Integration**: UI term selector that sets `subject.term` explicitly

## Recommended Integration Steps

1. **Phase 1**: Connect `scheduler/models.ts` data models to ATLAS subject/teacher/classroom tables
2. **Phase 2**: Implement `setWeeklyMeetings()` UI for Policy 1 (Admin config)
3. **Phase 3**: Wire `generateWeeklySchedule()` to API endpoint
4. **Phase 4**: Add Policy 2-4 validations in schedule generation flow
5. **Phase 5**: Implement HGP assignment UI (Policy 5)
6. **Phase 6**: Add JHS CRUD controls (Policy 6) via `admin.jhsManagement`
7. **Phase 7**: Add SHS term-specific subject manager (Policy 7) via `admin.shsManagement`
8. **Phase 8**: Run `validateAllPolicies()` on schedule save and show conflicts

## Sample API Endpoints

```
POST   /api/schedule/generate    → Generate schedule from current subjects
POST   /api/schedule/validate    → Validate all 7 policies
POST   /api/subjects/:id         → Update subject (weeklyMeetings, term, etc.)
GET    /api/schedule/policies/status → Return policy compliance summary
GET    /api/admin/config         → Get admin configuration (meetings, CRUD settings)
```

## Adapting to Your Tech Stack

The scheduler modules use plain TypeScript interfaces. To adapt:

- **If using Express/Koa**: Wrap engine functions in route handlers
- **If using Fastify**: Same pattern, different framework
- **If using tRPC**: Create tRPC procedures for each engine method
- **If using GraphQL**: Define resolvers for schedule generation/validation
- **If using Prisma/Drizzle/Orm**: Map model interfaces to schema types

The core logic (all 7 policies) is isolated in `scheduler/engine.ts` and `scheduler/policies.ts` and can be imported directly regardless of frontend/backend framework.