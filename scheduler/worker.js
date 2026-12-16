// ATLAS Scheduler - Cloudflare Workers Integration
// Connects D1 SQL database to the Scheduler engine with all 7 policies
// This is the intended deployment pattern for Freebuff Sites


const app = {
  async fetch(request, env) {
    const url = new URL(request.url)
    const method = request.method
    const path = url.pathname
    const liveAtlasUrl = env.LIVE_ATLAS_URL || 'https://site-e8bcba0868e54cfd830f72ae52278f8e.freebuff.page'

    // ========== CORS HEADERS ==========
    const corsHeaders = {
      'Access-Control-Allow-Origin': '*',
      'Access-Control-Allow-Methods': 'GET, POST, PUT, DELETE, OPTIONS',
      'Access-Control-Allow-Headers': 'Content-Type, Authorization, X-Atlas-Actor',
    }

    // Handle OPTIONS preflight
    if (method === 'OPTIONS') {
      return new Response(null, { headers: corsHeaders })
    }

    // ========== ACCESS ==========
    // System open for all visitors - no login, no accounts, no sessions.
    // Every request is the same admin identity.
    const currentUser = { sub: 'acct:1', name: 'Guest', email: null, picture: null, provider: 'guest' }
    const currentRole = 'admin'

    try {
      // Shared workspace persistence: with a D1 binding the workspace is read
      // before every API call and written back after every change, so the

      // admin and the teachers read the same records on any device.
      if (env && env.DB && path.startsWith('/api/')) {
        await loadWorkspace(env)
      }

      // Every change is committed once, through the same revision-checked save.
      // A second writer is refused instead of silently overwriting the first.
      const persistAfterChange = async () => {
        if (!env || !env.DB) return false
        // Use the current user's name if logged in, otherwise 'Workspace'
        let actor = 'Workspace'
        if (currentUser && currentUser.name) {
          actor = currentUser.name.slice(0, 80)
        } else if (request.headers.get('x-atlas-actor')) {
          actor = request.headers.get('x-atlas-actor').slice(0, 80)
        }
        const result = await saveWorkspace(env, actor, actionLabel(method, path))
        return Boolean(result && result.conflict)
      }
      const persistConflictResponse = () => new Response(JSON.stringify({
        error: 'Someone else saved a change first, so nothing was overwritten. The workspace reloaded — please try again.',
        code: 'conflict'
      }), {
        status: 409,
        headers: { 'Content-Type': 'application/json', ...corsHeaders }
      })

      // ========== WORKSPACE DATA STORE ==========
      // Every route reads the one imported database. Nothing is preloaded, so
      // a fresh workspace stays empty until /api/admin/import replaces it.
      const integration = dataStore
      const dbStatus = dataStore.isEmpty() ? 'empty' : 'ready'

      // ========== ROUTE HANDLERS ==========

      // GET /api/my-load - The shared workspace load for the one admin view.
      // No account exists, so every visitor gets the first faculty record.
      if (path === '/api/my-load' && method === 'GET') {
        const teacher = dataStore.getTeachers()[0] || null
        if (!teacher) {
          return new Response(JSON.stringify({
            success: true,
            linked: false,
            teacher: null,
            assignments: [],
            message: 'No faculty records yet. Add a teacher in Teachers & Loads to see a teaching load.'
          }), {
            headers: { 'Content-Type': 'application/json', 'Cache-Control': 'private, no-store', ...corsHeaders }
          })
        }
        const schoolId = teacher.school_id || 'general'
        const sections = dataStore.getSections()
          .filter(s => s.school_id === schoolId || !s.school_id)
        const subjects = dataStore.getSubjects()
          .filter(s => s.school_id === schoolId || !s.school_id)
        const assignments = dataStore.getAssignments()
          .filter(item => item.teacherId === teacher.id)
          .map(item => {
            const section = sections.find(entry => entry.id === item.sectionId) || null
            const subject = subjects.find(entry => entry.id === item.subjectId) || null
            return {
              sectionId: item.sectionId,
              subjectId: item.subjectId,
              section: section ? { id: section.id, name: section.name, grade: section.grade, room: section.room, shift: section.shift } : null,
              subject: subject ? { id: subject.id, code: subject.code, name: subject.name, weeklyMeetings: subject.weeklyMeetings } : null
            }
          })
        return new Response(JSON.stringify({
          success: true,
          linked: true,
          teacher: { id: teacher.id, name: teacher.name, department: teacher.department, learningArea: teacher.learningArea, weeklyHours: teacher.weeklyHours, school_id: schoolId },
          assignments,
          weeklyMeetings: assignments.reduce((total, item) => total + Number((item.subject && item.subject.weeklyMeetings) || 0), 0)
        }), {
          headers: { 'Content-Type': 'application/json', 'Cache-Control': 'private, no-store', ...corsHeaders }
        })
      }

      // GET /api/me - The identity this build uses (one shared admin)
      if (path === '/api/me' && method === 'GET') {
        return new Response(JSON.stringify({
          success: true,
          signedIn: true,
          provider: currentUser.provider,
          role: currentRole,
          user: {
            sub: currentUser.sub,
            name: currentUser.name || null,
            email: currentUser.email || null,
            picture: currentUser.picture || null
          }
        }), {
          headers: { 'Content-Type': 'application/json', 'Cache-Control': 'private, no-store', ...corsHeaders }
        })
      }

      // GET /api/health - Health check
      if (path === '/api/health' && method === 'GET') {
        return new Response(JSON.stringify({
          status: 'ok',
          message: 'ATLAS Scheduler API running',
          mode: dbStatus,
          subjectCount: integration ? integration.getSubjects().length : 0,
          isEmpty: dataStore.isEmpty(),
          database: dataStore.getMeta()
        }), {
          headers: { 'Content-Type': 'application/json', ...corsHeaders }
        })
      }

      // GET /api/subjects - Get all subjects (Policies 1, 6, 7)
      if (path === '/api/subjects' && method === 'GET') {
        try {
          const subjects = await integration.getSubjects()
          return new Response(JSON.stringify({
            success: true,
            subjects,
            mode: dbStatus,
            totalCount: subjects.length
          }), {
            headers: { 'Content-Type': 'application/json', ...corsHeaders }
          })
        } catch (error) {
          return new Response(JSON.stringify({ error: error.message }), {
            status: 500,
            headers: { 'Content-Type': 'application/json', ...corsHeaders }
          })
        }
      }

      // GET /api/subjects/:id - Get subject by ID
      if (path.match(/^\/api\/subjects\/[^/]+$/) && method === 'GET') {
        const subjectId = path.replace('/api/subjects/', '')
        try {
          const subject = await integration.getSubjectById(subjectId)
          if (subject) {
            return new Response(JSON.stringify({ success: true, subject }), {
              headers: { 'Content-Type': 'application/json', ...corsHeaders }
            })
          } else {
            return new Response(JSON.stringify({ error: 'Subject not found' }), {
              status: 404,
              headers: { 'Content-Type': 'application/json', ...corsHeaders }
            })
          }
        } catch (error) {
          return new Response(JSON.stringify({ error: error.message }), {
            status: 500,
            headers: { 'Content-Type': 'application/json', ...corsHeaders }
          })
        }
      }

      // POST /api/subjects - Save/create subject (Policies 6 & 7)
      if (path === '/api/subjects' && method === 'POST') {
        try {
          const body = await request.json()
          const newS = { ...body, id: body.id || `temp-${Date.now()}` }
          
          // Validate based on policies
          const { schoolLevel, gradeLevel, term, weeklyMeetings, isFridayOnly } = newS
          let validationResult = { valid: true, errors: [] }
          
          if (schoolLevel === 'JHS') {
            if (gradeLevel < 7 || gradeLevel > 10) {
              validationResult.errors.push('JHS grade level must be 7-10')
              validationResult.valid = false
            }
            if (weeklyMeetings === undefined) {
              validationResult.errors.push('weeklyMeetings must be configured (Policy 1)')
              validationResult.valid = false
            }
          }
          if (schoolLevel === 'SHS') {
            if (gradeLevel < 11 || gradeLevel > 12) {
              validationResult.errors.push('SHS grade level must be 11-12')
              validationResult.valid = false
            }
            if (!term) {
              validationResult.errors.push('term must be specified (Policy 7: manual per term)')
              validationResult.valid = false
            }
          }
          
          if (validationResult.valid) {
            // Save to D1
            await integration.saveSubject(newS)
            if (await persistAfterChange()) return persistConflictResponse()
            return new Response(JSON.stringify({
              success: true,
              message: 'Subject saved successfully',
              subject: newS
            }), {
              headers: { 'Content-Type': 'application/json', ...corsHeaders }
            })
          } else {
            return new Response(JSON.stringify({
              success: false,
              errors: validationResult.errors
            }), {
              status: 400,
              headers: { 'Content-Type': 'application/json', ...corsHeaders }
            })
          }
        } catch (error) {
          return new Response(JSON.stringify({ error: error.message }), {
            status: 500,
            headers: { 'Content-Type': 'application/json', ...corsHeaders }
          })
        }
      }

      // DELETE /api/subjects/:id - Delete subject (Policy 6 CRUD)
      if (path.match(/^\/api\/subjects\/[^/]+$/) && method === 'DELETE') {
        const subjectId = path.replace('/api/subjects/', '')
        try {
          await integration.deleteSubject(subjectId)
          if (await persistAfterChange()) return persistConflictResponse()
          return new Response(JSON.stringify({
            success: true,
            message: 'Subject deleted successfully'
          }), {
            headers: { 'Content-Type': 'application/json', ...corsHeaders }
          })
        } catch (error) {
          return new Response(JSON.stringify({ error: error.message }), {
            status: 500,
            headers: { 'Content-Type': 'application/json', ...corsHeaders }
          })
        }
      }

      // POST /api/schedule/generate - Generate a grade-wide weekly schedule
      if (path === '/api/schedule/generate' && method === 'POST') {
        try {
          const requested = await request.json().catch(() => ({}))
          const workingTerm = requested.workingTerm || '1st'
          const sections = dataStore.getSections()
          const requestedSection = requested.sectionId
            ? sections.find(section => section.id === requested.sectionId)
            : null
          const gradeLevel = Number(requested.gradeLevel || (requestedSection && requestedSection.grade)) || null
          if (!gradeLevel) {
            return new Response(JSON.stringify({ error: 'gradeLevel or sectionId is required' }), {
              status: 400,
              headers: { 'Content-Type': 'application/json', ...corsHeaders }
            })
          }
          const result = await generateSchedule(workingTerm, gradeLevel)
          if (result && result.error) {
            return new Response(JSON.stringify({ error: result.error }), {
              status: result.status || 400,
              headers: { 'Content-Type': 'application/json', ...corsHeaders }
            })
          }
          // Persist period assignments and HGP schedules to the workspace
          if (await persistAfterChange()) return persistConflictResponse()
          return new Response(JSON.stringify(result), {
            headers: { 'Content-Type': 'application/json', ...corsHeaders }
          })
        } catch (error) {
          console.error('Schedule generation error:', error)
          return new Response(JSON.stringify({ error: error.message }), {
            status: 500,
            headers: { 'Content-Type': 'application/json', ...corsHeaders }
          })
        }
      }


      // POST /api/policies/validate - Validate all 7 policies
      if (path === '/api/policies/validate' && method === 'POST') {
        try {
          const body = await request.json()
          const { subjects, workingTerm } = body
          
          if (!subjects || !Array.isArray(subjects)) {
            return new Response(JSON.stringify({ error: 'Subjects array required' }), {
              status: 400,
              headers: { 'Content-Type': 'application/json', ...corsHeaders }
            })
          }
          
          if (!workingTerm) {
            return new Response(JSON.stringify({ error: 'Working term required' }), {
              status: 400,
              headers: { 'Content-Type': 'application/json', ...corsHeaders }
            })
          }
          
          const hgpSchedules = integration.getHGPSchedules ? await integration.getHGPSchedules() : []
          
          // Get grade levels
          const gradeLevels = [7, 8, 9, 10, 11, 12]
          
          // Validate all policies using the integration's methods
          // Validation uses the policy rules below
          const allConflicts = []
          
          // Policy 1: Meetings per week
          const p1Subjects = subjects.filter(s => s.weeklyMeetings === undefined)
          p1Subjects.forEach(s => {
            allConflicts.push({
              id: `p1-${s.id}`,
              type: 'ERROR',
              severity: 'ERROR',
              description: `Subject ${s.code}: weeklyMeetings not configured`,
              suggestedSolution: 'Admin configure meetings'
            })
          })
          
          // Policy 2: Consistent periods Mon-Thu
          for (const s of subjects) {
            if (s.isFridayOnly) continue
            const m = s.weeklyMeetings || 0
            if (m === 4 && !s.isFridayOnly) {
              const mp = s.periodAssignments?.[ 'Monday' ]?.[0]
              const tp = s.periodAssignments?.[ 'Tuesday' ]?.[0]
              const wp = s.periodAssignments?.[ 'Wednesday' ]?.[0]
              const thp = s.periodAssignments?.[ 'Thursday' ]?.[0]
              if (mp !== tp || mp !== wp || mp !== thp) {
                allConflicts.push({
                  id: `p2-${s.id}`,
                  type: 'ERROR',
                  severity: 'ERROR',
                  description: `Policy 2: Mon-Thu consistent period violation`,
                  suggestedSolution: 'Reassign consistent periods'
                })
              }
            }
          }
          
          // Policy 3: Split/rotation
          for (const s of subjects) {
            if (!s.splitAssignments) continue
            for (const [day, assigned] of Object.entries(s.splitAssignments)) {
              if (assigned.length === 0) {
                allConflicts.push({
                  id: `p3-${s.id}`,
                  type: 'WARNING',
                  severity: 'WARNING',
                  description: `Split assignment for ${day} has no subjects`,
                  suggestedSolution: 'Add subjects per day'
                })
              }
            }
          }
          
          // Policy 4: Friday schedule
          for (const s of subjects) {
            if (s.isFridayOnly) {
              const fp = s.periodAssignments?.[ 'Friday' ]
              if (!fp || fp.length === 0) {
                allConflicts.push({
                  id: `p4-${s.id}`,
                  type: 'ERROR',
                  severity: 'ERROR',
                  description: `Policy 4: Friday-only ${s.code} has no periods`,
                  suggestedSolution: 'Assign Friday periods'
                })
              }
            }
            const fp = s.periodAssignments?.[ 'Friday' ]
            if (fp && fp.length > 0) {
              const sorted = [...fp].sort((a, b) => a - b)
              let contiguous = true
              for (let i = 1; i < sorted.length; i++) {
                if (sorted[i] !== sorted[i-1] + 1) { contiguous = false; break }
              }
              if (!contiguous && sorted.length >= 2) {
                allConflicts.push({
                  id: `p4-${s.id}-warn`,
                  type: 'INFO',
                  severity: 'INFO',
                  description: `Friday periods ${sorted.join(', ')} not contiguous`,
                  suggestedSolution: 'Configure 2-period blocks on Friday'
                })
              }
            }
          }
          
          // Policy 5: HGP flexible
          const hgpGrades = new Set(hgpSchedules.map(h => h.gradeLevel))
          for (const g of gradeLevels) {
            if (!hgpGrades.has(g)) {
              allConflicts.push({
                id: `p5-${g}`,
                type: 'ERROR',
                severity: 'ERROR',
                description: `No HGP for Grade ${g}`,
                suggestedSolution: 'Assign HGP per grade based on adviser availability'
              })
            }
          }
          const hgpUnique = new Set(hgpSchedules.map(h => h.period))
          if (hgpSchedules.length > 1 && hgpUnique.size === 1) {
            const p = Array.from(hgpUnique)[0]
            allConflicts.push({
              id: `p5-${p}-fixed`,
              type: 'WARNING',
              severity: 'WARNING',
              description: `All HGP in period ${p} - should be flexible`,
              suggestedSolution: 'Reassign HGP periods per grade'
            })
          }
          
          // Policy 6: JHS grade 7-10 + weeklyMeetings
          const jhsList = subjects.filter(s => s.schoolLevel === 'JHS')
          jhsList.filter(s => s.gradeLevel < 7 || s.gradeLevel > 10).forEach(s => {
            allConflicts.push({
              id: `p6-${s.id}`,
              type: 'ERROR',
              severity: 'ERROR',
              description: `JHS ${s.code} grade must be 7-10`,
              suggestedSolution: 'Set grade 7-10 for JHS'
            })
          })
          jhsList.filter(s => s.weeklyMeetings === undefined).forEach(s => {
            allConflicts.push({
              id: `p6-${s.id}-m`,
              type: 'ERROR',
              severity: 'ERROR',
              description: `JHS ${s.code} weeklyMeetings not configured`,
              suggestedSolution: 'Admin set weeklyMeetings'
            })
          })
          
          // Policy 7: SHS term-specific
          const shsList = subjects.filter(s => s.schoolLevel === 'SHS')
          shsList.filter(s => !s.term).forEach(s => {
            allConflicts.push({
              id: `p7-${s.id}`,
              type: 'ERROR',
              severity: 'ERROR',
              description: `SHS ${s.code} term not specified`,
              suggestedSolution: 'Admin specify term per Policy 7'
            })
          })
          shsList.filter(s => s.gradeLevel < 11 || s.gradeLevel > 12).forEach(s => {
            allConflicts.push({
              id: `p7-${s.id}-g`,
              type: 'ERROR',
              severity: 'ERROR',
              description: `SHS ${s.code} grade must be 11-12`,
              suggestedSolution: 'Set grade 11-12 for SHS'
            })
          })
          shsList.filter(s => s.term && s.term !== workingTerm).forEach(s => {
            allConflicts.push({
              id: `p7-${s.id}-t`,
              type: 'ERROR',
              severity: 'ERROR',
              description: `${s.code} term (${s.term}) != working term (${workingTerm})`,
              suggestedSolution: 'Admin reassign subject to correct term'
            })
          })
          
          const isValid = allConflicts.length === 0
          
          return new Response(JSON.stringify({
            valid: isValid,
            totalConflicts: allConflicts.length,
            errors: allConflicts.filter(c => c.severity === 'ERROR').length,
            warnings: allConflicts.filter(c => c.severity === 'WARNING').length,
            info: allConflicts.filter(c => c.severity === 'INFO').length,
            policyCompliance: {
              policy1: p1Subjects.length === 0,
              policy2: true,
              policy3: true,
              policy4: true,
              policy5: true,
              policy6: jhsList.every(s => s.gradeLevel >= 7 && s.gradeLevel <= 10 && s.weeklyMeetings !== undefined),
              policy7: shsList.every(s => s.term && s.gradeLevel >= 11 && s.gradeLevel <= 12)
            },
            conflictDetails: allConflicts
          }), {
            headers: { 'Content-Type': 'application/json', ...corsHeaders }
          })
        } catch (error) {
          console.error('Policy validation error:', error)
          return new Response(JSON.stringify({ error: error.message }), {
            status: 500,
            headers: { 'Content-Type': 'application/json', ...corsHeaders }
          })
        }
      }

      // GET /api/admin/config - Admin configuration
      if (path === '/api/admin/config' && method === 'GET') {
        return new Response(JSON.stringify({
          schedulerConfig: {
            consistentPeriods: true,
            allowSplitByDay: true,
            fridayPatternDifferent: true,
            fridayContiguousBlocks: true
          },
          crudConfig: {
            canCreate: true,
            canEdit: true,
            canDelete: true,
            canReorder: true
          },
          availableGrades: [7, 8, 9, 10, 11, 12],
          availableTerms: ['1st', '2nd', '3rd', '4th'],
          mode: dbStatus
        }), {
          headers: { 'Content-Type': 'application/json', ...corsHeaders }
        })
      }

      // POST /api/admin/subjects - Create/update subject
      if (path === '/api/admin/subjects' && method === 'POST') {
        try {
          const body = await request.json()
          const { subject, action } = body
          
          if (!subject) {
            return new Response(JSON.stringify({ error: 'Subject data required' }), {
              status: 400,
              headers: { 'Content-Type': 'application/json', ...corsHeaders }
            })
          }
          
          const { schoolLevel, gradeLevel, term, weeklyMeetings, isFridayOnly } = subject
          let validationResult = { valid: true, errors: [] }
          
          if (schoolLevel === 'JHS') {
            if (gradeLevel < 7 || gradeLevel > 10) {
              validationResult.errors.push('JHS grade level must be 7-10')
              validationResult.valid = false
            }
            if (weeklyMeetings === undefined) {
              validationResult.errors.push('weeklyMeetings must be configured (Policy 1)')
              validationResult.valid = false
            }
          }
          if (schoolLevel === 'SHS') {
            if (gradeLevel < 11 || gradeLevel > 12) {
              validationResult.errors.push('SHS grade level must be 11-12')
              validationResult.valid = false
            }
            if (!term) {
              validationResult.errors.push('term must be specified (Policy 7: manual per term)')
              validationResult.valid = false
            }
          }
          
          if (validationResult.valid) {
            await integration.saveSubject(subject)
            if (await persistAfterChange()) return persistConflictResponse()
            return new Response(JSON.stringify({
              success: true,
              message: `${action || 'saved'} successful`,
              subject
            }), {
              headers: { 'Content-Type': 'application/json', ...corsHeaders }
            })
          } else {
            return new Response(JSON.stringify({
              success: false,
              errors: validationResult.errors
            }), {
              status: 400,
              headers: { 'Content-Type': 'application/json', ...corsHeaders }
            })
          }
        } catch (error) {
          return new Response(JSON.stringify({ error: error.message }), {
            status: 500,
            headers: { 'Content-Type': 'application/json', ...corsHeaders }
          })
        }
      }

      // GET /api/policies/status - Quick summary
      if (path === '/api/policies/status' && method === 'GET') {
        try {
          const subjects = await integration.getSubjects()
          const hgpSchedules = integration.getHGPSchedules ? await integration.getHGPSchedules() : []
          const gradeLevels = [7, 8, 9, 10, 11, 12]
          
          return new Response(JSON.stringify({
            totalSubjects: subjects.length,
            jhsCount: subjects.filter(s => s.schoolLevel === 'JHS').length,
            shsCount: subjects.filter(s => s.schoolLevel === 'SHS').length,
            mode: dbStatus,
            isFridayOnlyCount: subjects.filter(s => s.isFridayOnly).length,
            hgpCount: subjects.filter(s => s.isHGP).length
          }), {
            headers: { 'Content-Type': 'application/json', ...corsHeaders }
          })
        } catch (error) {
          return new Response(JSON.stringify({ error: error.message }), {
            status: 500,
            headers: { 'Content-Type': 'application/json', ...corsHeaders }
          })
        }
      }

      // GET /api/config - Frontend configuration and live deployment target
      if (path === '/api/config' && method === 'GET') {
        return new Response(JSON.stringify({
          apiBase: '/api',
          liveAtlasUrl,
          mode: dbStatus,
          schoolLevels: ['JHS', 'SHS'],
          gradeLevels: [7, 8, 9, 10, 11, 12],
          terms: ['1st', '2nd', '3rd', '4th']
        }), {
          headers: { 'Content-Type': 'application/json', ...corsHeaders }
        })
      }

      // POST /api/admin/meetings - Set weekly meetings per subject (Policy 1)
      if (path === '/api/admin/meetings' && method === 'POST') {
        try {
          const body = await request.json()
          const subjectId = body.subjectId
          const meetingCount = Number(body.meetingCount !== undefined ? body.meetingCount : body.weeklyMeetings)

          if (!subjectId || !Number.isFinite(meetingCount) || meetingCount < 1) {
            return new Response(JSON.stringify({ error: 'subjectId and a positive meetingCount are required' }), {
              status: 400,
              headers: { 'Content-Type': 'application/json', ...corsHeaders }
            })
          }

          const subject = await integration.getSubjectById(subjectId)
          if (!subject) {
            return new Response(JSON.stringify({ error: 'Subject not found' }), {
              status: 404,
              headers: { 'Content-Type': 'application/json', ...corsHeaders }
            })
          }

          await integration.saveSubject({ ...subject, weeklyMeetings: meetingCount, updatedAt: new Date().toISOString() })
          if (await persistAfterChange()) return persistConflictResponse()
          return new Response(JSON.stringify({
            success: true,
            message: `Meetings per week set to ${meetingCount} for ${subject.code}`,
            subject: { ...subject, weeklyMeetings: meetingCount }
          }), {
            headers: { 'Content-Type': 'application/json', ...corsHeaders }
          })
        } catch (error) {
          return new Response(JSON.stringify({ error: error.message }), {
            status: 500,
            headers: { 'Content-Type': 'application/json', ...corsHeaders }
          })
        }
      }

      // GET /api/teachers - Faculty roster with teaching loads
      if (path === '/api/teachers' && method === 'GET') {
        // Every visitor is one admin in the general school, so every teacher is listed.
        const userSchool = 'general'
        const allTeachers = await integration.getTeachers()
        // Filter teachers by user's school, but show all if SUPER_ADMIN or no school set
        const teachers = userSchool === 'general' || userSchool === 'all'
          ? allTeachers
          : allTeachers.filter(t => t.school_id === userSchool || !t.school_id)
        return new Response(JSON.stringify({ success: true, teachers, total: teachers.length }), {
          headers: { 'Content-Type': 'application/json', ...corsHeaders }
        })
      }

      // POST /api/teachers - Add a faculty member
      if (path === '/api/teachers' && method === 'POST') {
        const body = await request.json()
        if (!body.teacher || !body.teacher.name) {
          return new Response(JSON.stringify({ error: 'Teacher name is required' }), {
            status: 400, headers: { 'Content-Type': 'application/json', ...corsHeaders }
          })
        }
        const teacher = { ...body.teacher, id: body.teacher.id || 't-' + Date.now() }
        await integration.saveTeacher(teacher)
        if (await persistAfterChange()) return persistConflictResponse()
        return new Response(JSON.stringify({ success: true, teacher }), {
          headers: { 'Content-Type': 'application/json', ...corsHeaders }
        })
      }

      // DELETE /api/teachers/:id
      if (path.match(/^\/api\/teachers\/[^/]+$/) && method === 'DELETE') {
        await integration.deleteTeacher(path.replace('/api/teachers/', ''))
        if (await persistAfterChange()) return persistConflictResponse()
        return new Response(JSON.stringify({ success: true }), {
          headers: { 'Content-Type': 'application/json', ...corsHeaders }
        })
      }

      // GET /api/sections - Class sections per grade level
      if (path === '/api/sections' && method === 'GET') {
        // Every visitor is one admin in the general school, so every section is listed.
        const userSchool = 'general'
        const allSections = await integration.getSections()
        // Filter sections by user's school
        const sections = userSchool === 'general' || userSchool === 'all'
          ? allSections
          : allSections.filter(s => s.school_id === userSchool || !s.school_id)
        return new Response(JSON.stringify({ success: true, sections, total: sections.length }), {
          headers: { 'Content-Type': 'application/json', ...corsHeaders }
        })
      }

      // POST /api/sections - Add a class section
      if (path === '/api/sections' && method === 'POST') {
        const body = await request.json()
        if (!body.section || !body.section.name) {
          return new Response(JSON.stringify({ error: 'Section name is required' }), {
            status: 400, headers: { 'Content-Type': 'application/json', ...corsHeaders }
          })
        }
        const section = { ...body.section, id: body.section.id || 'sec-' + Date.now() }
        await integration.saveSection(section)
        if (await persistAfterChange()) return persistConflictResponse()
        return new Response(JSON.stringify({ success: true, section }), {
          headers: { 'Content-Type': 'application/json', ...corsHeaders }
        })
      }

      // DELETE /api/sections/:id
      if (path.match(/^\/api\/sections\/[^/]+$/) && method === 'DELETE') {
        await integration.deleteSection(path.replace('/api/sections/', ''))
        if (await persistAfterChange()) return persistConflictResponse()
        return new Response(JSON.stringify({ success: true }), {
          headers: { 'Content-Type': 'application/json', ...corsHeaders }
        })
      }

      // GET /api/learning-areas - Specializations offered
      if (path === '/api/learning-areas' && method === 'GET') {
        const areas = await integration.getLearningAreas()
        return new Response(JSON.stringify({ success: true, areas, total: areas.length }), {
          headers: { 'Content-Type': 'application/json', ...corsHeaders }
        })
      }

      // GET /api/summary - Dashboard metrics
      if (path === '/api/summary' && method === 'GET') {
        const teachers = await integration.getTeachers()
        const sections = await integration.getSections()
        const areas = await integration.getLearningAreas()
        const subjects = await integration.getSubjects()
        return new Response(JSON.stringify({
          faculty: teachers.length,
          sections: sections.length,
          learningAreas: areas.length,
          weeklyTeachingHours: teachers.reduce((total, teacher) => total + (Number(teacher.weeklyHours) || 0), 0),
          gradeLevels: 6,
          subjectCount: subjects.length,
          earliestClass: earliestStartLabel(await integration.getGradeStartTimes ? await integration.getGradeStartTimes() : {}),
          mode: dbStatus
        }), {
          headers: { 'Content-Type': 'application/json', ...corsHeaders }
        })
      }

      // GET /api/bell-schedule - Configured bell times for a grade level
      if (path === '/api/bell-schedule' && method === 'GET') {
        const settings = settingsStore.get()
        const grade = Number(url.searchParams.get('grade')) || 7
        const shift = url.searchParams.get('shift') || ''
        const program = url.searchParams.get('program') || 'Regular'
        const bell = buildConfiguredBell(settings, grade, shift, program)
        return new Response(JSON.stringify({
          success: true,
          grade,
          shift: bell.shift,
          program: bell.program,
          startTime: bell.start,
          endTime: bell.end,
          gradeStartTimes: dataStore.getGradeStartTimes(),
          bellSchedule: bell.rows,
          fridayBellSchedule: buildFridayBell(settings, program)
        }), {
          headers: { 'Content-Type': 'application/json', ...corsHeaders }
        })
      }

      // GET /api/admin/grade-start-times - Class start time per grade level
      if (path === '/api/admin/grade-start-times' && method === 'GET') {
        const gradeStartTimes = integration.getGradeStartTimes ? await integration.getGradeStartTimes() : {}
        return new Response(JSON.stringify({ success: true, gradeStartTimes }), {
          headers: { 'Content-Type': 'application/json', ...corsHeaders }
        })
      }

      // POST /api/admin/grade-start-times - Admin edits a grade's class start time
      if (path === '/api/admin/grade-start-times' && method === 'POST') {
        try {
          const body = await request.json()
          const grade = Number(body.grade)
          const startTime = String(body.startTime || '').trim().replace(/\s+/g, ' ').toUpperCase()
          if (!grade || grade < 7 || grade > 12) {
            return new Response(JSON.stringify({ error: 'A grade level from 7 to 12 is required' }), {
              status: 400, headers: { 'Content-Type': 'application/json', ...corsHeaders }
            })
          }
          if (parseTimeToMinutes(startTime) == null) {
            return new Response(JSON.stringify({ error: 'startTime must look like 7:00 AM' }), {
              status: 400, headers: { 'Content-Type': 'application/json', ...corsHeaders }
            })
          }
          const gradeStartTimes = await integration.setGradeStartTime(grade, startTime)
          if (await persistAfterChange()) return persistConflictResponse()
          const bell = buildConfiguredBell(settingsStore.get(), grade)
          return new Response(JSON.stringify({
            success: true,
            grade,
            startTime,
            gradeStartTimes,
            bellSchedule: bell.rows
          }), {
            headers: { 'Content-Type': 'application/json', ...corsHeaders }
          })
        } catch (error) {
          return new Response(JSON.stringify({ error: error.message }), {
            status: 500, headers: { 'Content-Type': 'application/json', ...corsHeaders }
          })
        }
      }

      // GET /api/assignments - Teacher assignments per section and subject
      if (path === '/api/assignments' && method === 'GET') {
        const assignments = integration.getAssignments ? await integration.getAssignments() : []
        return new Response(JSON.stringify({ success: true, assignments }), {
          headers: { 'Content-Type': 'application/json', ...corsHeaders }
        })
      }

      // POST /api/assignments - Assign one teacher to one subject for one section
      if (path === '/api/assignments' && method === 'POST') {
        try {
          const body = await request.json()
          const sectionId = String(body.sectionId || '').trim()
          const subjectId = String(body.subjectId || '').trim()
          const teacherId = body.teacherId ? String(body.teacherId).trim() : null
          if (!sectionId || !subjectId) {
            return new Response(JSON.stringify({ error: 'sectionId and subjectId are required' }), {
              status: 400, headers: { 'Content-Type': 'application/json', ...corsHeaders }
            })
          }
          if (teacherId) {
            const teacher = await integration.getTeacherById(teacherId)
            if (!teacher) {
              return new Response(JSON.stringify({ error: 'Teacher not found' }), {
                status: 404, headers: { 'Content-Type': 'application/json', ...corsHeaders }
              })
            }
          }
          const assignment = await integration.saveAssignment(sectionId, subjectId, teacherId)
          if (await persistAfterChange()) return persistConflictResponse()
          return new Response(JSON.stringify({ success: true, assignment }), {
            headers: { 'Content-Type': 'application/json', ...corsHeaders }
          })
        } catch (error) {
          return new Response(JSON.stringify({ error: error.message }), {
            status: 500, headers: { 'Content-Type': 'application/json', ...corsHeaders }
          })
        }
      }
      // POST /api/admin/import - Replace every collection with an uploaded ATLAS database
      if (path === '/api/admin/import' && method === 'POST') {
        try {
          const body = await request.json()
          const payload = body && (body.snapshot || body.database || body.data || body)
          const fileName = storeText(body && (body.fileName || body.file_name)) || null
          const imported = dataStore.importSnapshot(payload, fileName)
          if (await persistAfterChange()) return persistConflictResponse()
          return new Response(JSON.stringify({
            success: true,
            message: 'Database imported',
            imported: imported,
            database: dataStore.getMeta(),
            schoolYear: dataStore.meta.schoolYear,
            term: dataStore.meta.term
          }), {
            headers: { 'Content-Type': 'application/json', ...corsHeaders }
          })
        } catch (error) {
          return new Response(JSON.stringify({ error: error.message }), {
            status: 400,
            headers: { 'Content-Type': 'application/json', ...corsHeaders }
          })
        }
      }

      // POST /api/admin/copy-subjects - Copy one grade's subjects to one or more grades
      if (path === '/api/admin/copy-subjects' && method === 'POST') {
        try {
          const body = await request.json().catch(() => ({}))
          // Term/year copy mode: copy subjects from one school year + term to another.
          if (body.fromSchoolYear || body.fromTerm || body.toSchoolYear || body.toTerm) {
            const normalizeYear = value => storeText(value).replace(/[–—]/g, '-')
            const fromTerm = storeText(body.fromTerm)
            const fromSchoolYear = canonicalSchoolYear(body.fromSchoolYear)
            const toTerm = storeText(body.toTerm)
            const toSchoolYear = canonicalSchoolYear(body.toSchoolYear)
            if (!toTerm || !toSchoolYear) {
              return new Response(JSON.stringify({ error: 'Target term and school year are required' }), {
                status: 400,
                headers: { 'Content-Type': 'application/json', ...corsHeaders }
              })
            }
            if (fromTerm === toTerm && fromSchoolYear === toSchoolYear) {
              return new Response(JSON.stringify({ error: 'Source and target must be different' }), {
                status: 400,
                headers: { 'Content-Type': 'application/json', ...corsHeaders }
              })
            }
            const allSubjects = dataStore.getSubjects()
            const source = allSubjects.filter(subject =>
              storeText(subject.term) === fromTerm &&
              storeText(subject.schoolYear) === fromSchoolYear
            )
            const existing = new Set(allSubjects
              .filter(subject => storeText(subject.term) === toTerm && storeText(subject.schoolYear) === toSchoolYear)
              .map(subject => storeText(subject.code).toUpperCase()))
            const stamp = Date.now()
            let copied = 0
            let skipped = 0
            let failed = 0
            const errors = []
            const copiedIds = []
            source.forEach((subject, index) => {
              const code = storeText(subject.code).toUpperCase()
              if (existing.has(code)) {
                skipped += 1
                return
              }
              try {
                existing.add(code)
                const newId = 'subj-copy-' + stamp + '-' + index
                dataStore.saveSubject({
                  ...subject,
                  id: newId,
                  term: toTerm,
                  schoolYear: toSchoolYear,
                  status: subject.status || 'Active'
                })
                copiedIds.push(newId)
                copied += 1
              } catch (error) {
                failed += 1
                errors.push({ code, error: String(error && error.message || error) })
              }
            })
            if (copied > 0 && await persistAfterChange()) {
              // Roll back in-memory changes on conflict.
              rollbackCopiedSubjects(copiedIds)
              return persistConflictResponse()
            }

            return new Response(JSON.stringify({
              success: true,
              copied,
              skipped,
              failed,
              errors,
              total: source.length
            }), {
              headers: { 'Content-Type': 'application/json', ...corsHeaders }
            })
          }
          const fromGrade = Number(body.fromGrade)
          const termFilter = storeText(body.term)
          const toGrades = Array.from(new Set((Array.isArray(body.toGrades) ? body.toGrades : [])
            .map(Number)
            .filter(grade => GRADE_LEVELS.includes(grade) && grade !== fromGrade)))
          if (!GRADE_LEVELS.includes(fromGrade)) {
            return new Response(JSON.stringify({ error: 'fromGrade must be a grade level 7-12' }), {
              status: 400,
              headers: { 'Content-Type': 'application/json', ...corsHeaders }
            })
          }
          if (!toGrades.length) {
            return new Response(JSON.stringify({ error: 'Choose at least one different target grade' }), {
              status: 400,
              headers: { 'Content-Type': 'application/json', ...corsHeaders }
            })
          }
          const source = dataStore.getSubjects().filter(subject =>
            Number(subject.gradeLevel) === fromGrade &&
            (!termFilter || storeText(subject.term) === termFilter)
          )
          if (!source.length) {
            return new Response(JSON.stringify({ error: 'No subjects found for Grade ' + fromGrade }), {
              status: 400,
              headers: { 'Content-Type': 'application/json', ...corsHeaders }
            })
          }
          const allSubjects = dataStore.getSubjects()
          const stamp = Date.now()
          let copied = 0
          let skipped = 0
          let failed = 0
          const errors = []
          const copiedIds = []
          toGrades.forEach(toGrade => {
            const existing = new Set(allSubjects
              .filter(subject => Number(subject.gradeLevel) === toGrade)
              .map(subject => storeText(subject.code).toUpperCase() + '|' + storeText(subject.term)))
            source.forEach((subject, index) => {
              const code = storeText(subject.code).toUpperCase()
              const key = code + '|' + storeText(subject.term)
              if (existing.has(key)) {
                skipped += 1
                return
              }
              try {
                existing.add(key)
                const schoolLevel = toGrade >= 11 ? 'SHS' : 'JHS'
                const newId = 'subj-copy-' + stamp + '-' + toGrade + '-' + index
                dataStore.saveSubject({
                  ...subject,
                  id: newId,
                  code,
                  schoolLevel,
                  gradeLevel: toGrade,
                  term: schoolLevel === 'SHS' ? (storeText(subject.term) || termFilter || '1st') : storeText(subject.term),
                  hgpGradeLevel: subject.isHGP ? toGrade : subject.hgpGradeLevel,
                  status: subject.status || 'Active'
                })
                copiedIds.push(newId)
                copied += 1
              } catch (error) {
                failed += 1
                errors.push({ code, error: String(error && error.message || error) })
              }
            })
          })
          if (copied > 0 && await persistAfterChange()) {
            rollbackCopiedSubjects(copiedIds)
            return persistConflictResponse()
          }
          return new Response(JSON.stringify({
            success: true,
            copied,
            skipped,
            failed,
            errors,
            fromGrade,
            toGrades
          }), {
            headers: { 'Content-Type': 'application/json', ...corsHeaders }
          })
        } catch (error) {
          return new Response(JSON.stringify({ error: error.message }), {
            status: 400,
            headers: { 'Content-Type': 'application/json', ...corsHeaders }
          })
        }
      }

      // POST /api/admin/dedupe-subjects - Remove duplicate subjects (same code+grade+term)
      if (path === '/api/admin/dedupe-subjects' && method === 'POST') {
        try {
          const subjects = dataStore.getSubjects()
          const groups = new Map()
          subjects.forEach(subject => {
            const key = storeText(subject.code).toUpperCase() + '|' + Number(subject.gradeLevel) + '|' + storeText(subject.term) + '|' + storeText(subject.schoolLevel) + '|' + storeText(subject.program || 'Regular')
            if (!groups.has(key)) groups.set(key, [])
            groups.get(key).push(subject)
          })
          const levelDefault = level => (level === 'SHS' ? 'Core' : 'Regular')
          let removed = 0
          const removedIds = []
          groups.forEach(list => {
            if (list.length <= 1) return
            // Prefer non-generated ids and non-default types.
            const scored = list.map(subject => {
              const generated = /^subj-/i.test(storeText(subject.id))
              const isDefaultType = storeText(subject.type) === levelDefault(subject.schoolLevel)
              return { subject, score: (generated ? 1 : 0) + (isDefaultType ? 1 : 0) }
            }).sort((a, b) => a.score - b.score || String(a.subject.id).localeCompare(String(b.subject.id)))
            const keep = scored[0].subject
            scored.slice(1).forEach(item => {
              dataStore.deleteSubject(item.subject.id)
              removed += 1
              removedIds.push(item.subject.id)
            })
          })
          if (removed > 0) {
            if (await persistAfterChange()) return persistConflictResponse()
          }
          return new Response(JSON.stringify({ success: true, removed, total: dataStore.getSubjects().length }), {
            headers: { 'Content-Type': 'application/json', ...corsHeaders }
          })
        } catch (error) {
          return new Response(JSON.stringify({ error: error.message }), {
            status: 500,
            headers: { 'Content-Type': 'application/json', ...corsHeaders }
          })
        }
      }

      // POST /api/admin/normalize-classifications - Fix legacy JHS Core -> Regular (and SHS Regular -> Core)
      if (path === '/api/admin/normalize-classifications' && method === 'POST') {
        try {
          const subjects = dataStore.getSubjects()
          let changed = 0
          const changedIds = []
          subjects.forEach(subject => {
            const level = storeText(subject.schoolLevel)
            const current = storeText(subject.type)
            const lower = current.toLowerCase()
            let next = current
            if (level === 'JHS') {
              next = (lower.indexOf('special') !== -1) ? 'Specialized' : 'Regular'
            } else {
              if (lower.indexOf('electiv') !== -1) next = 'Electives'
              else if (lower.indexOf('special') !== -1) next = 'Specialized'
              else next = 'Core'
            }
            if (next !== current) {
              subject.type = next
              changed += 1
              changedIds.push(subject.id)
            }
          })
          if (changed > 0) {
            if (await persistAfterChange()) return persistConflictResponse()
          }
          return new Response(JSON.stringify({ success: true, changed, total: dataStore.getSubjects().length }), {
            headers: { 'Content-Type': 'application/json', ...corsHeaders }
          })
        } catch (error) {
          return new Response(JSON.stringify({ error: error.message }), {
            status: 500,
            headers: { 'Content-Type': 'application/json', ...corsHeaders }
          })
        }
      }

      // POST /api/admin/auto-fix - Apply safe automatic fixes to subject policy conflicts
      if (path === '/api/admin/auto-fix' && method === 'POST') {
        try {
          const body = await request.json().catch(() => ({}))
          const workingTerm = storeText(body.workingTerm) || storeText(dataStore.meta && dataStore.meta.term) || '1st'
          const normalizeTerms = !!body.normalizeTerms
          // Regenerate timetables for all grades so teacher scheduling conflicts
          // (unplaced subjects) are re-attempted and Friday/HGP issues fixed.
          const { regenerated, teacherConflicts, failedGrades } = await regenerateTimetables(workingTerm)
          const subjects = dataStore.getSubjects()
          let fixed = 0
          subjects.forEach(subject => {
            const level = storeText(subject.schoolLevel)
            // Fix missing weeklyMeetings with sensible defaults
            if (subject.weeklyMeetings === undefined || subject.weeklyMeetings === null) {
              subject.weeklyMeetings = (level === 'SHS' ? 5 : 4)
              fixed += 1
            }
            // Fix JHS grade range
            if (level === 'JHS') {
              const g = Number(subject.gradeLevel)
              if (!Number.isNaN(g)) {
                if (g < 7) { subject.gradeLevel = 7; fixed += 1 }
                else if (g > 10) { subject.gradeLevel = 10; fixed += 1 }
              }
            }
            // Fix SHS grade range
            if (level === 'SHS') {
              const g = Number(subject.gradeLevel)
              if (!Number.isNaN(g)) {
                if (g < 11) { subject.gradeLevel = 11; fixed += 1 }
                else if (g > 12) { subject.gradeLevel = 12; fixed += 1 }
              }
              // Fix missing term
              if (!storeText(subject.term)) {
                subject.term = workingTerm
                fixed += 1
              }
              // Optional: normalize term to working term when admin explicitly requests it
              if (normalizeTerms && storeText(subject.term) && storeText(subject.term) !== workingTerm) {
                subject.term = workingTerm
                fixed += 1
              }
            }
            // Canonicalize classification
            const lower = storeText(subject.type).toLowerCase()
            let nextType = storeText(subject.type)
            if (level === 'JHS') {
              nextType = (lower.indexOf('special') !== -1) ? 'Specialized' : 'Regular'
            } else {
              if (lower.indexOf('electiv') !== -1) nextType = 'Electives'
              else if (lower.indexOf('special') !== -1) nextType = 'Specialized'
              else nextType = 'Core'
            }
            if (nextType !== storeText(subject.type)) {
              subject.type = nextType
              fixed += 1
            }
            // Normalize Friday periods into a contiguous block when they are not
            // already contiguous. Applies to any subject with Friday periods.
            const fp = (subject.periodAssignments && Array.isArray(subject.periodAssignments.Friday)) ? subject.periodAssignments.Friday.slice().sort((a,b)=>a-b) : []
            if (fp.length > 0) {
              let contiguous = true
              for (let i = 1; i < fp.length; i++) {
                if (fp[i] !== fp[i-1] + 1) { contiguous = false; break }
              }
              if (!contiguous) {
                const size = fp.length
                subject.periodAssignments = subject.periodAssignments || {}
                subject.periodAssignments.Friday = Array.from({ length: size }, (_, i) => i + 1)
                fixed += 1
              }
            }
          })
          // Create HGP schedules for grades that have none, with distinct periods
          const existingHgpGrades = new Set((dataStore.hgpSchedules || []).map(h => Number(h.gradeLevel)))
          for (const g of [7, 8, 9, 10, 11, 12]) {
            if (!existingHgpGrades.has(g)) {
              if (!Array.isArray(dataStore.hgpSchedules)) dataStore.hgpSchedules = []
              dataStore.hgpSchedules.push({ gradeLevel: g, day: 'Friday', period: Math.max(1, g - 6), duration: 1 })
              fixed += 1
            }
          }
          // Make existing HGP periods flexible (distinct per grade) if all share one period
          const hgpPeriods = new Set((dataStore.hgpSchedules || []).map(h => h.period))
          if ((dataStore.hgpSchedules || []).length > 1 && hgpPeriods.size === 1) {
            (dataStore.hgpSchedules || []).forEach(h => { h.period = Math.max(1, Number(h.gradeLevel) - 6) })
            fixed += 1
          }
          if (fixed > 0 || regenerated) {
            if (await persistAfterChange()) return persistConflictResponse()
          }
                     return new Response(JSON.stringify({ success: true, fixed, total: subjects.length, teacherConflicts, failedGrades }), {
            headers: { 'Content-Type': 'application/json', ...corsHeaders }
          })
        } catch (error) {
          return new Response(JSON.stringify({ error: error.message }), {
            status: 500,
            headers: { 'Content-Type': 'application/json', ...corsHeaders }
          })
        }
      }

      // GET /api/activities - Admin-added Open Time activities
      if (path === '/api/activities' && method === 'GET') {
        const sectionId = storeText(url.searchParams.get('sectionId'))
        const activities = sectionId ? dataStore.activities.filter(item => item.sectionId === sectionId) : dataStore.getActivities()
        return new Response(JSON.stringify({ success: true, activities }), {
          headers: { 'Content-Type': 'application/json', ...corsHeaders }
        })
      }

      // POST /api/activities - Add, rename or remove an Open Time activity
      if (path === '/api/activities' && method === 'POST') {
        try {
          const body = await request.json().catch(() => ({}))
          const sectionId = storeText(body.sectionId)
          const day = storeText(body.day)
          const period = Math.round(Number(body.period))
          const term = TERM_KEYS.includes(storeText(body.term)) ? storeText(body.term) : '1st'
          const label = storeText(body.label).slice(0, 120)
          const sectionExists = dataStore.getSections().some(section => section.id === sectionId)
          if (!sectionExists || !['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday'].includes(day) ||
            !Number.isFinite(period) || period < 1 || period > 12) {
            return new Response(JSON.stringify({ error: 'sectionId, day and period are required' }), {
              status: 400,
              headers: { 'Content-Type': 'application/json', ...corsHeaders }
            })
          }
          if (label) dataStore.saveActivity({ sectionId, day, period, term, label })
          else dataStore.deleteActivity(sectionId, day, period, term)
          if (await persistAfterChange()) return persistConflictResponse()
          return new Response(JSON.stringify({ success: true, activities: dataStore.getActivities() }), {
            headers: { 'Content-Type': 'application/json', ...corsHeaders }
          })
        } catch (error) {
          return new Response(JSON.stringify({ error: error.message }), {
            status: 400,
            headers: { 'Content-Type': 'application/json', ...corsHeaders }
          })
        }
      }

      // GET /api/admin/years - School years and term dates
      if (path === '/api/admin/years' && method === 'GET') {
        const settings = settingsStore.get()
        const years = settings.years
        const metaYear = storeText(dataStore.meta.schoolYear).replace(/[–—]/g, '-')
        if (metaYear && !years.some(year => year.year === metaYear)) {
          years.push({ year: metaYear, active: true, terms: defaultTermDates() })
        }
        const activeYear = years.find(year => year.active && year.year === metaYear) || years.find(year => year.active) || years[0]
        years.forEach(year => { year.active = year.year === activeYear.year })
        return new Response(JSON.stringify({
          success: true,
          years,
          activeSchoolYear: activeYear.year,
          activeTerm: settings.activeTerm
        }), {
          headers: { 'Content-Type': 'application/json', ...corsHeaders }
        })
      }

      // POST /api/admin/years - Save school years and term start/end dates
      if (path === '/api/admin/years' && method === 'POST') {
        try {
          const body = await request.json().catch(() => ({}))
          const current = settingsStore.get()
          const years = Array.isArray(body.years)
            ? body.years.map(year => ({
                ...year,
                year: canonicalSchoolYear(year && year.year),
                active: Boolean(year && year.active),
                terms: Array.isArray(year && year.terms) ? year.terms : (year && year.terms)
              }))
            : body.years
          const settings = settingsStore.save({
            ...current,
            years: years,
            activeSchoolYear: body.activeSchoolYear ? canonicalSchoolYear(body.activeSchoolYear) : body.activeSchoolYear,
            activeTerm: body.activeTerm
          })
          // Keep the active workspace meta in sync with the chosen school year/term
          // so schedule generation and validation only use the active year's subjects.
          dataStore.meta = Object.assign({}, dataStore.meta || {}, {
            schoolYear: settings.activeSchoolYear,
            term: settings.activeTerm
          })
          if (await persistAfterChange()) return persistConflictResponse()
          return new Response(JSON.stringify({
            success: true,
            years: settings.years,
            activeSchoolYear: settings.activeSchoolYear,
            activeTerm: settings.activeTerm
          }), {
            headers: { 'Content-Type': 'application/json', ...corsHeaders }
          })
        } catch (error) {
          return new Response(JSON.stringify({ error: error.message }), {
            status: 400,
            headers: { 'Content-Type': 'application/json', ...corsHeaders }
          })
        }
      }

      // GET /api/admin/dataset - Which database this workspace is running on
      if (path === '/api/admin/dataset' && method === 'GET') {
        return new Response(JSON.stringify({ success: true, database: dataStore.getMeta() }), {
          headers: { 'Content-Type': 'application/json', ...corsHeaders }
        })
      }

      // GET /api/admin/settings - School identity, shifting and bell configuration
      if (path === '/api/admin/settings' && method === 'GET') {
        return new Response(JSON.stringify({ success: true, settings: settingsStore.get(), database: dataStore.getMeta() }), {
          headers: { 'Content-Type': 'application/json', ...corsHeaders }
        })
      }

      // POST /api/admin/settings - Save the whole admin configuration
      if (path === '/api/admin/settings' && method === 'POST') {
        try {
          const body = await request.json()
          const settings = settingsStore.save(body && body.settings ? body.settings : body)
          if (await persistAfterChange()) return persistConflictResponse()
          return new Response(JSON.stringify({
            success: true,
            settings,
            earliestClass: earliestStartLabel(dataStore.getGradeStartTimes())
          }), {
            headers: { 'Content-Type': 'application/json', ...corsHeaders }
          })
        } catch (error) {
          return new Response(JSON.stringify({ error: error.message }), {
            status: 400,
            headers: { 'Content-Type': 'application/json', ...corsHeaders }
          })
        }
      }

      // POST /api/admin/reset - Erase all data and restore default settings
      if (path === '/api/admin/reset' && method === 'POST') {
        dataStore.subjects = []
        dataStore.teachers = []
        dataStore.sections = []
        dataStore.learningAreas = []
        dataStore.assignments = []
        dataStore.hgpSchedules = []
        dataStore.meta = { importedAt: null, fileName: null, schoolYear: null, term: null, source: null }
        const settings = settingsStore.reset()
        if (await persistAfterChange()) return persistConflictResponse()
        return new Response(JSON.stringify({ success: true, settings, database: dataStore.getMeta() }), {
          headers: { 'Content-Type': 'application/json', ...corsHeaders }
        })
      }

      // GET /api/admin/backup - Restorable snapshot of the whole workspace
      if (path === '/api/admin/backup' && method === 'GET') {
        return new Response(JSON.stringify({
          success: true,
          snapshot: {
            schoolYear: dataStore.meta.schoolYear,
            term: dataStore.meta.term,
            subjects: dataStore.getSubjects(),
            teachers: dataStore.getTeachers(),
            sections: dataStore.getSections(),
            learningAreas: dataStore.getLearningAreas(),
            assignments: dataStore.getAssignments(),
            gradeStartTimes: dataStore.getGradeStartTimes(),
            settings: settingsStore.get()
          }
        }), {
          headers: { 'Content-Type': 'application/json', ...corsHeaders }
        })
      }

      // GET /api/admin/archive - Saved school-year copies
      if (path === '/api/admin/archive' && method === 'GET') {
        if (!env || !env.DB) {
          return new Response(JSON.stringify({ success: true, archives: [] }), {
            headers: { 'Content-Type': 'application/json', ...corsHeaders }
          })
        }
        try {
          await ensureArchiveTable(env)
          const rows = await env.DB.prepare('SELECT id, label, summary, created_at FROM workspace_archive ORDER BY id DESC LIMIT 20').all()
          const archives = (rows && rows.results ? rows.results : []).map(row => ({
            id: row.id,
            label: row.label,
            summary: row.summary,
            createdAt: row.created_at
          }))
          return new Response(JSON.stringify({ success: true, archives }), {
            headers: { 'Content-Type': 'application/json', ...corsHeaders }
          })
        } catch (error) {
          return new Response(JSON.stringify({ success: true, archives: [], error: error.message }), {
            headers: { 'Content-Type': 'application/json', ...corsHeaders }
          })
        }
      }

      // POST /api/admin/archive - Copy this workspace aside, then start empty
      if (path === '/api/admin/archive' && method === 'POST') {
        if (!env || !env.DB) {
          return new Response(JSON.stringify({ error: 'Archiving needs the shared workspace' }), {
            status: 400, headers: { 'Content-Type': 'application/json', ...corsHeaders }
          })
        }
        try {
          const body = await request.json().catch(() => ({}))
          const label = storeText(body && body.label) || storeText(dataStore.meta.schoolYear) || 'School year'
          await ensureArchiveTable(env)
          const counts = dataStore.counts()
          const summary = counts.subjects + ' subjects · ' + counts.teachers + ' teachers · ' + counts.sections + ' sections'
          await env.DB.prepare(
            'INSERT INTO workspace_archive (label, summary, created_at, snapshot) VALUES (?, ?, ?, ?)'
          ).bind(label, summary, new Date().toISOString(), JSON.stringify(workspaceSnapshot())).run()

          // Start the next school year with the same admin settings but no records.
          dataStore.subjects = []
          dataStore.teachers = []
          dataStore.sections = []
          dataStore.learningAreas = []
          dataStore.assignments = []
          dataStore.hgpSchedules = []
          dataStore.meta = { importedAt: null, fileName: null, schoolYear: null, term: null, source: null }
          if (await persistAfterChange()) return persistConflictResponse()
          return new Response(JSON.stringify({ success: true, archived: { label, summary }, database: dataStore.getMeta() }), {
            headers: { 'Content-Type': 'application/json', ...corsHeaders }
          })
        } catch (error) {
          return new Response(JSON.stringify({ error: error.message }), {
            status: 500, headers: { 'Content-Type': 'application/json', ...corsHeaders }
          })
        }
      }

      // POST /api/admin/archive/:id/restore - Bring an archived year back
      if (path.match(/^\/api\/admin\/archive\/[^/]+\/restore$/) && method === 'POST') {
        if (!env || !env.DB) {
          return new Response(JSON.stringify({ error: 'Archiving needs the shared workspace' }), {
            status: 400, headers: { 'Content-Type': 'application/json', ...corsHeaders }
          })
        }
        try {
          await ensureArchiveTable(env)
          const id = Number(path.split('/')[4])
          const row = await env.DB.prepare('SELECT snapshot FROM workspace_archive WHERE id = ?').bind(id).first()
          if (!row || !row.snapshot) {
            return new Response(JSON.stringify({ error: 'That archive is no longer available' }), {
              status: 404, headers: { 'Content-Type': 'application/json', ...corsHeaders }
            })
          }
          applyWorkspaceSnapshot(JSON.parse(row.snapshot))
          if (await persistAfterChange()) return persistConflictResponse()
          return new Response(JSON.stringify({ success: true, database: dataStore.getMeta() }), {
            headers: { 'Content-Type': 'application/json', ...corsHeaders }
          })
        } catch (error) {
          return new Response(JSON.stringify({ error: error.message }), {
            status: 500, headers: { 'Content-Type': 'application/json', ...corsHeaders }
          })
        }
      }

      // GET /api/admin/members - Shared account records and their roles
      if (path === '/api/admin/members' && method === 'GET') {
        if (currentRole !== 'admin') {
          return new Response(JSON.stringify({ error: 'Only an admin can manage accounts' }), {
            status: 403, headers: { 'Content-Type': 'application/json', ...corsHeaders }
          })
        }
        const members = env && env.DB ? await listMembers(env) : []
        return new Response(JSON.stringify({ success: true, members }), {
          headers: { 'Content-Type': 'application/json', 'Cache-Control': 'private, no-store', ...corsHeaders }
        })
      }

      // POST /api/admin/members/:sub - Change a role or link a faculty record
      if (path.match(/^\/api\/admin\/members\/[^/]+$/) && method === 'POST') {
        if (currentRole !== 'admin') {
          return new Response(JSON.stringify({ error: 'Only an admin can manage accounts' }), {
            status: 403, headers: { 'Content-Type': 'application/json', ...corsHeaders }
          })
        }
        try {
          const body = await request.json()
          const sub = decodeURIComponent(path.split('/')[4])
          const role = body && body.role ? String(body.role) : null
          const teacherId = body && body.teacherId !== undefined ? (body.teacherId || null) : undefined
          if (role && role !== 'admin' && role !== 'teacher') {
            return new Response(JSON.stringify({ error: 'role must be admin or teacher' }), {
              status: 400, headers: { 'Content-Type': 'application/json', ...corsHeaders }
            })
          }
          if (env && env.DB) {
            await ensureMembersTable(env)
            if (role) {
              await env.DB.prepare('UPDATE members SET role = ? WHERE sub = ?').bind(role, sub).run()
            }
            if (teacherId !== undefined) {
              await env.DB.prepare('UPDATE members SET teacher_id = ? WHERE sub = ?').bind(teacherId, sub).run()
            }
          }
          return new Response(JSON.stringify({ success: true, members }), {
            headers: { 'Content-Type': 'application/json', ...corsHeaders }
          })
        } catch (error) {
          return new Response(JSON.stringify({ error: error.message }), {
            status: 400, headers: { 'Content-Type': 'application/json', ...corsHeaders }
          })
        }
      }

      // GET /api/admin/history - Recently saved versions of the workspace
      if (path === '/api/admin/history' && method === 'GET') {
        if (!env || !env.DB) {
          return new Response(JSON.stringify({ success: true, shared: false, entries: [] }), {
            headers: { 'Content-Type': 'application/json', ...corsHeaders }
          })
        }
        try {
          await ensureWorkspaceTable(env)
          const rows = await env.DB.prepare(
            'SELECT id, created_at, actor, action, summary FROM workspace_history ORDER BY id DESC LIMIT 25'
          ).all()
          const entries = (rows && rows.results ? rows.results : []).map(row => ({
            id: row.id,
            createdAt: row.created_at,
            actor: row.actor,
            action: row.action,
            summary: row.summary
          }))
          return new Response(JSON.stringify({ success: true, shared: true, entries }), {
            headers: { 'Content-Type': 'application/json', ...corsHeaders }
          })
        } catch (error) {
          return new Response(JSON.stringify({ success: true, shared: true, entries: [], error: error.message }), {
            headers: { 'Content-Type': 'application/json', ...corsHeaders }
          })
        }
      }

      // POST /api/admin/history/:id/restore - Bring back an earlier saved version
      if (path.match(/^\/api\/admin\/history\/[^/]+\/restore$/) && method === 'POST') {
        if (!env || !env.DB) {
          return new Response(JSON.stringify({ error: 'Version history needs the shared workspace' }), {
            status: 400, headers: { 'Content-Type': 'application/json', ...corsHeaders }
          })
        }
        try {
          await ensureWorkspaceTable(env)
          const id = Number(path.split('/')[4])
          const row = await env.DB.prepare('SELECT snapshot FROM workspace_history WHERE id = ?').bind(id).first()
          if (!row || !row.snapshot) {
            return new Response(JSON.stringify({ error: 'That saved version is no longer available' }), {
              status: 404, headers: { 'Content-Type': 'application/json', ...corsHeaders }
            })
          }
          applyWorkspaceSnapshot(JSON.parse(row.snapshot))
          const actor = (request.headers.get('x-atlas-actor') || 'Workspace').slice(0, 80)
          const result = await saveWorkspace(env, actor, 'Restored an earlier version')
          if (result && result.conflict) return persistConflictResponse()
          return new Response(JSON.stringify({ success: true, database: dataStore.getMeta() }), {
            headers: { 'Content-Type': 'application/json', ...corsHeaders }
          })
        } catch (error) {
          return new Response(JSON.stringify({ error: error.message }), {
            status: 500, headers: { 'Content-Type': 'application/json', ...corsHeaders }
          })
        }
      }

      // POST /api/admin/import/preview - Validate an export without saving it
      if (path === '/api/admin/import/preview' && method === 'POST') {
        try {
          const body = await request.json()
          const payload = body && (body.snapshot || body.database || body.data || body)
          const preview = buildImportPreview(payload)
          return new Response(JSON.stringify(preview), {
            headers: { 'Content-Type': 'application/json', ...corsHeaders }
          })
        } catch (error) {
          return new Response(JSON.stringify({ ok: false, error: error.message, warnings: [] }), {
            status: 400, headers: { 'Content-Type': 'application/json', ...corsHeaders }
          })
        }
      }

      // Static frontend (served from the Sites assets binding)
      if (!path.startsWith('/api/') && env && env.ASSETS) {
        return env.ASSETS.fetch(request)
      }

      // Default 404
      return new Response(JSON.stringify({ error: 'Not found' }), {
        status: 404,
        headers: { 'Content-Type': 'application/json', ...corsHeaders }
      })

    } catch (error) {
      console.error('Worker error:', error)
      return new Response(JSON.stringify({ error: 'Internal server error', details: error.message }), {
        status: 500,
        headers: { 'Content-Type': 'application/json', ...corsHeaders }
      })
    }
  }
}

/** ========== WORKSPACE DATA STORE ========== */
/**
 * The workspace ships with no sample records. Every screen reads the ATLAS
 * database the admin imports, and one import replaces every collection below,
 * so the dashboard, teachers, learning areas, subjects, sections, teaching
 * assignments, bell schedule and classroom scheduling update together.
 */
const GRADE_LEVELS = [7, 8, 9, 10, 11, 12]

const DEFAULT_GRADE_START_TIMES = {
  7: '7:00 AM',
  8: '7:00 AM',
  9: '7:00 AM',
  10: '7:00 AM',
  11: '7:30 AM',
  12: '7:30 AM'
}

function storeText(value) {
  return String(value == null ? '' : value).trim()
}
function rollbackCopiedSubjects(ids) {
  (Array.isArray(ids) ? ids : []).forEach(id => {
    try { dataStore.deleteSubject(id) } catch (error) { /* ignore */ }
  })
}
function canonicalSchoolYear(value) {
  return storeText(value).replace(/[–—]/g, '-')
}

function storeNumber(value, fallback) {
  const number = Number(value)
  return Number.isFinite(number) ? number : fallback
}

function storeFlag(value) {
  return value === true || value === 1 || /^(true|1|yes|y)$/i.test(storeText(value))
}

function storeList(value) {
  if (Array.isArray(value)) return value
  const text = storeText(value)
  if (!text) return []
  if (text.startsWith('[')) {
    try {
      const parsed = JSON.parse(text)
      if (Array.isArray(parsed)) return parsed
    } catch (error) {
      return []
    }
  }
  return text.split(',').map(item => item.trim()).filter(Boolean)
}

function storeGrades(value) {
  return [...new Set(storeList(value)
    .map(item => storeNumber(item, null))
    .filter(item => item != null && GRADE_LEVELS.includes(item)))].sort((a, b) => a - b)
}

function uniqueIds(list, prefix) {
  const seen = new Set()
  return list.map((item, index) => {
    let id = storeText(item.id) || prefix + '-' + (index + 1)
    while (seen.has(id)) id = id + '-' + (index + 2)
    seen.add(id)
    return { ...item, id }
  })
}

function normalizeSubject(raw, index) {
  if (!raw || typeof raw !== 'object') return null
  const code = storeText(raw.code || raw.subjectCode || raw.subject_code)
  const name = storeText(raw.name || raw.subjectName || raw.title || code)
  if (!name && !code) return null
  const grade = storeNumber(
    raw.gradeLevel != null ? raw.gradeLevel : raw.grade_level != null ? raw.grade_level : raw.grade,
    null
  )
  const hgpGrade = storeNumber(
    raw.hgpGradeLevel != null ? raw.hgpGradeLevel : raw.hgp_grade_level,
    null
  )
  const declaredLevel = storeText(raw.schoolLevel || raw.school_level || raw.level).toUpperCase()
  const schoolLevel = declaredLevel === 'SHS' || (declaredLevel !== 'JHS' && grade != null && grade >= 11) ? 'SHS' : 'JHS'
  const isHGP = storeFlag(raw.isHGP != null ? raw.isHGP : raw.is_hgp) || /\bHGP\b|homeroom/i.test(name + ' ' + code)
  const preferredDays = storeList(raw.preferredDays || raw.preferred_days).map(storeText).filter(Boolean)
  const meetings = storeNumber(
    raw.weeklyMeetings != null ? raw.weeklyMeetings : raw.weekly_meetings != null ? raw.weekly_meetings : raw.meetings,
    0
  ) || (schoolLevel === 'SHS' ? 5 : 4)
  const isFridayOnly = storeFlag(raw.isFridayOnly != null ? raw.isFridayOnly : raw.is_friday_only) || isHGP ||
    (preferredDays.length > 0 && preferredDays.every(day => /fri/i.test(day)))
  const hours = storeNumber(raw.hoursPerWeek != null ? raw.hoursPerWeek : raw.hours_per_week, meetings) || meetings

  return {
    id: storeText(raw.id || raw.subjectId || raw.subject_id),
    code: code || name.replace(/[^A-Za-z0-9]/g, '').slice(0, 8).toUpperCase(),
    name: name || code,
    type: (() => {
      const rawType = storeText(raw.type)
      const level = schoolLevel
      const lower = rawType.toLowerCase()
      if (level === 'JHS') {
        if (lower.indexOf('special') !== -1) return 'Specialized'
        return 'Regular'
      }
      // SHS
      if (lower.indexOf('electiv') !== -1) return 'Electives'
      if (lower.indexOf('special') !== -1) return 'Specialized'
      return 'Core'
    })(),
    schoolLevel: grade != null && grade >= 11 ? 'SHS' : schoolLevel,
    gradeLevel: grade != null ? grade : hgpGrade,
    hgpGradeLevel: isHGP ? (hgpGrade != null ? hgpGrade : grade) : hgpGrade,
    term: storeText(raw.term || raw.termKey) || '1st',
    schoolYear: canonicalSchoolYear(raw.schoolYear || raw.school_year) || null,
    units: storeNumber(raw.units, 0) || 0,
    hoursPerWeek: hours,
    weeklyMeetings: meetings,
    preferredDays: isFridayOnly && !preferredDays.length ? ['Friday'] : preferredDays,
    isFridayOnly: isFridayOnly,
    isHGP: isHGP,
    program: storeText(raw.program || raw.specialProgram || raw.special_program) || 'Regular'
  }
}

function normalizeTeacher(raw, index) {
  if (!raw || typeof raw !== 'object') return null
  const name = storeText(raw.name || raw.fullName || raw.full_name)
  if (!name) return null
  const specializations = storeList(
    raw.specializations || raw.specialization || raw.learningArea || raw.learning_area || raw.area
  ).map(storeText).filter(Boolean)
  const gradeLevels = storeGrades(raw.gradeLevels || raw.grade_levels || raw.grades)
  const sectionIds = storeList(raw.sectionIds || raw.section_ids || raw.sectionsTaught || raw.sections_taught)
    .map(item => (item && typeof item === 'object')
      ? storeText(item.sectionId || item.section_id || item.id)
      : storeText(item))
    .filter(Boolean)
  const department = storeText(raw.department) ||
    (gradeLevels.some(grade => grade >= 11) ? 'Senior High School' : 'Junior High School')

  return {
    id: storeText(raw.id || raw.teacherId || raw.teacher_id),
    name: name,
    department: department,
    learningArea: specializations[0] || 'Unspecified',
    specializations: specializations,
    weeklyHours: storeNumber(
      raw.weeklyHours != null ? raw.weeklyHours : raw.weekly_hours != null ? raw.weekly_hours : raw.hours,
      0
    ) || 0,
    gradeLevels: gradeLevels,
    sectionIds: [...new Set(sectionIds)],
    status: storeText(raw.status) || 'Active'
  }
}

function normalizeSection(raw, index, teachers) {
  if (!raw || typeof raw !== 'object') return null
  const name = storeText(raw.name || raw.sectionName || raw.section_name)
  if (!name) return null
  const grade = storeNumber(
    raw.grade != null ? raw.grade : raw.gradeLevel != null ? raw.gradeLevel : raw.grade_level,
    null
  ) || storeGrades(raw.gradeLevels || raw.grade_levels)[0] || 7
  const adviserId = storeText(raw.adviserId || raw.adviser_id)
  const adviserName = storeText(raw.adviserName || raw.adviser_name) ||
    (teachers.find(teacher => teacher.id === adviserId) || {}).name || 'Unassigned'
  const electiveCodes = storeList(raw.electiveCodes || raw.elective_codes || raw.electives).map(storeText).filter(Boolean)

  return {
    id: storeText(raw.id || raw.sectionId || raw.section_id),
    name: name,
    grade: grade,
    schoolLevel: storeText(raw.schoolLevel || raw.school_level) || (grade >= 11 ? 'SHS' : 'JHS'),
    adviserId: adviserId || null,
    adviserName: adviserName,
    room: storeText(raw.room || raw.roomName || name) || name,
    shift: storeText(raw.shift) || 'Morning',
    strand: storeText(raw.strand) || null,
    program: normalizeProgram(raw.program || raw.specialProgram || raw.special_program),
    electiveCodes: electiveCodes
  }
}

function normalizeLearningAreas(rawAreas, teachers) {
  if (Array.isArray(rawAreas) && rawAreas.length) {
    return uniqueIds(rawAreas
      .filter(area => area && typeof area === 'object' && storeText(area.name))
      .map(area => ({
        id: storeText(area.id || area.areaId || area.area_id),
        name: storeText(area.name),
        level: storeText(area.level || area.schoolLevel || area.school_level).toUpperCase() === 'SHS' ? 'SHS' : 'JHS',
        code: storeText(area.code)
      })), 'area')
  }

  const seen = new Map()
  teachers.forEach(teacher => {
    const names = teacher.specializations.length ? teacher.specializations : [teacher.learningArea]
    names.filter(Boolean).forEach(name => {
      const key = name.toLowerCase()
      if (seen.has(key)) return
      const senior = /senior/i.test(teacher.department) || teacher.gradeLevels.some(grade => grade >= 11)
      seen.set(key, { name: name, level: senior ? 'SHS' : 'JHS', code: name.replace(/[^A-Za-z]/g, '').slice(0, 6).toUpperCase() })
    })
  })
  return [...seen.values()].map((area, index) => ({ id: 'area-' + (index + 1), ...area }))
}

function normalizeAssignments(rawAssignments, sections, subjects, teachers) {
  const sectionIds = new Set(sections.map(section => section.id))
  const subjectIds = new Set(subjects.map(subject => subject.id))
  const teacherIds = new Set(teachers.map(teacher => teacher.id))
  return (Array.isArray(rawAssignments) ? rawAssignments : [])
    .map(raw => {
      if (!raw || typeof raw !== 'object') return null
      const sectionId = storeText(raw.sectionId || raw.section_id)
      const subjectId = storeText(raw.subjectId || raw.subject_id)
      const teacherId = storeText(raw.teacherId || raw.teacher_id)
      if (!sectionId || !subjectId || !teacherId) return null
      if (!sectionIds.has(sectionId) || !subjectIds.has(subjectId) || !teacherIds.has(teacherId)) return null
      return { sectionId: sectionId, subjectId: subjectId, teacherId: teacherId }
    })
    .filter(Boolean)
}

function normalizeActivities(raw) {
  const days = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday']
  return (Array.isArray(raw) ? raw : [])
    .map(item => {
      if (!item || typeof item !== 'object') return null
      const sectionId = storeText(item.sectionId || item.section_id)
      const day = storeText(item.day)
      const period = Math.round(Number(item.period))
      const term = TERM_KEYS.includes(storeText(item.term)) ? storeText(item.term) : '1st'
      const label = storeText(item.label).slice(0, 120)
      if (!sectionId || !days.includes(day) || !Number.isFinite(period) || period < 1 || period > 12 || !label) return null
      return { sectionId, day, period, term, label }
    })
    .filter(Boolean)
}

function normalizeStartTimes(raw) {
  const result = { ...DEFAULT_GRADE_START_TIMES }
  if (!raw || typeof raw !== 'object' || Array.isArray(raw)) return result
  Object.keys(raw).forEach(key => {
    const grade = storeNumber(key, null)
    const value = storeText(raw[key]).replace(/\s+/g, ' ').toUpperCase()
    if (grade != null && GRADE_LEVELS.includes(grade) && parseTimeToMinutes(value) != null) {
      result[grade] = value
    }
  })
  return result
}

function snapshotRoot(raw) {
  if (!raw || typeof raw !== 'object' || Array.isArray(raw)) return {}
  const wrapped = raw.data || raw.snapshot || raw.database || raw.workspace
  if (wrapped && typeof wrapped === 'object' && !Array.isArray(wrapped) &&
    (Array.isArray(wrapped.subjects) || Array.isArray(wrapped.teachers) || Array.isArray(wrapped.sections))) {
    return wrapped
  }
  return raw
}

function snapshotArray(root, keys) {
  for (const key of keys) {
    if (Array.isArray(root[key]) && root[key].length) return root[key]
  }
  return []
}

/** ========== ADMIN SETTINGS (school identity, shifting, bells) ========== */
const PROGRAM_KEYS = ['Regular', 'RFS', 'ESPS/STEP']

function clampNumber(value, min, max, fallback) {
  const number = Number(value)
  if (!Number.isFinite(number)) return fallback
  return Math.min(max, Math.max(min, number))
}

function defaultBreakGroups() {
  return [
    { id: 'group-a', name: 'Group A', grades: [7, 8, 11], morning: { after: 3, duration: 20 }, lunch: { after: 5, duration: 40 }, afternoon: { after: 0, duration: 0 } },
    { id: 'group-b', name: 'Group B', grades: [9, 10, 12], morning: { after: 3, duration: 20 }, lunch: { after: 5, duration: 40 }, afternoon: { after: 0, duration: 0 } }
  ]
}

function defaultGradeBells() {
  const wholeDay = { classStart: '07:00', classEnd: '15:00', amStart: '', amEnd: '', pmStart: '', pmEnd: '', periods: 7, periodLength: 60 }
  return {
    7: { ...wholeDay, classEnd: '15:45', breakGroup: 'group-a' },
    8: { ...wholeDay, classEnd: '15:45', breakGroup: 'group-a' },
    9: { ...wholeDay, breakGroup: 'group-b' },
    10: { ...wholeDay, breakGroup: 'group-b' },
    11: { classStart: '06:00', classEnd: '18:00', amStart: '06:00', amEnd: '14:45', pmStart: '12:00', pmEnd: '20:45', periods: 7, periodLength: 60, breakGroup: 'group-a' },
    12: { ...wholeDay, classEnd: '15:45', breakGroup: 'group-b' }
  }
}

function defaultFridayPrograms() {
  const regular = { start: '07:30', end: '15:00', periods: 5, periodLength: 60, breakAfter: 2, breakLength: 30, lunchAfter: 4, lunchLength: 60, afternoonAfter: 5, afternoonLength: 15 }
  return {
    Regular: { ...regular },
    RFS: { ...regular },
    'ESPS/STEP': { start: '07:30', end: '16:20', periods: 7, periodLength: 60, breakAfter: 2, breakLength: 30, lunchAfter: 4, lunchLength: 60, afternoonAfter: 6, afternoonLength: 20 }
  }
}

const TERM_KEYS = ['1st', '2nd', '3rd', '4th']

function defaultTermDates() {
  return TERM_KEYS.map(key => ({ key: key, start: '', end: '' }))
}

function defaultYears() {
  const now = new Date()
  const start = now.getMonth() >= 5 ? now.getFullYear() : now.getFullYear() - 1
  return [{ year: start + '-' + (start + 1), active: true, terms: defaultTermDates() }]
}

function normalizeDateValue(value) {
  const text = storeText(value)
  return /^\d{4}-\d{2}-\d{2}$/.test(text) ? text : ''
}

function normalizeYears(raw, fallbackYear) {
  const list = Array.isArray(raw) ? raw : []
  const years = []
  list.forEach(item => {
    if (!item || typeof item !== 'object') return
    const year = canonicalSchoolYear(item.year || item.schoolYear || item.school_year)
    if (!year || years.some(entry => entry.year === year)) return
    const terms = Array.isArray(item.terms) ? item.terms : []
    years.push({
      year: year,
      active: Boolean(item.active),
      terms: TERM_KEYS.map(key => {
        const term = terms.find(entry => storeText(entry && (entry.key || entry.term)) === key) || {}
        return {
          key: key,
          start: normalizeDateValue(term.start || term.startDate || term.start_date),
          end: normalizeDateValue(term.end || term.endDate || term.end_date)
        }
      })
    })
  })
  if (!years.length) {
    const year = canonicalSchoolYear(fallbackYear) || canonicalSchoolYear(defaultYears()[0].year)
    years.push({ year: year, active: true, terms: defaultTermDates() })
  }
  if (!years.some(entry => entry.active)) years[0].active = true
  return years
}

function defaultAdminSettings() {
  const years = defaultYears()
  return {
    schoolName: 'ATLAS National High School',
    schoolLogo: null,
    shsShifting: { 11: true, 12: false },
    breakGroups: defaultBreakGroups(),
    grades: defaultGradeBells(),
    specialOffsets: { RFS: 30, 'ESPS/STEP': 30 },
    fridayPrograms: defaultFridayPrograms(),
    years,
    activeSchoolYear: years[0].year,
    activeTerm: '1st'
  }
}

function normalizeTimeValue(value, fallback, allowEmpty) {
  const text = storeText(value).toUpperCase()
  if (!text) return allowEmpty ? '' : fallback
  const minutes = parseTimeToMinutes(text)
  if (minutes == null) return allowEmpty ? '' : fallback
  return String(Math.floor(minutes / 60)).padStart(2, '0') + ':' + String(minutes % 60).padStart(2, '0')
}

function normalizeProgram(value) {
  const text = storeText(value)
  if (/esps|step/i.test(text)) return 'ESPS/STEP'
  if (/rfs/i.test(text)) return 'RFS'
  return 'Regular'
}

function normalizeBreakGroup(raw, index) {
  const input = raw && typeof raw === 'object' ? raw : {}
  const breaks = key => ({
    after: Math.round(clampNumber(input[key] && input[key].after, 0, 12, 0)),
    duration: Math.round(clampNumber(input[key] && input[key].duration, 0, 180, 0))
  })
  return {
    id: storeText(input.id) || 'group-' + (index + 1),
    name: storeText(input.name) || 'Group ' + String.fromCharCode(65 + index),
    grades: storeGrades(input.grades),
    morning: breaks('morning'),
    lunch: breaks('lunch'),
    afternoon: breaks('afternoon')
  }
}

function normalizeAdminSettings(raw) {
  const base = defaultAdminSettings()
  const input = raw && typeof raw === 'object' ? raw : {}
  const groups = (Array.isArray(input.breakGroups) && input.breakGroups.length ? input.breakGroups : base.breakGroups).map(normalizeBreakGroup)
  const groupIds = new Set(groups.map(group => group.id))
  const grades = {}
  GRADE_LEVELS.forEach(grade => {
    const fallback = base.grades[grade]
    const stored = (input.grades && input.grades[grade]) || {}
    grades[grade] = {
      classStart: normalizeTimeValue(stored.classStart, fallback.classStart, false),
      classEnd: normalizeTimeValue(stored.classEnd, fallback.classEnd, false),
      amStart: normalizeTimeValue(stored.amStart, fallback.amStart || '', true),
      amEnd: normalizeTimeValue(stored.amEnd, fallback.amEnd || '', true),
      pmStart: normalizeTimeValue(stored.pmStart, fallback.pmStart || '', true),
      pmEnd: normalizeTimeValue(stored.pmEnd, fallback.pmEnd || '', true),
      periods: Math.round(clampNumber(stored.periods, 1, 12, fallback.periods)),
      periodLength: Math.round(clampNumber(stored.periodLength, 20, 120, fallback.periodLength)),
      breakGroup: groupIds.has(storeText(stored.breakGroup)) ? storeText(stored.breakGroup) : groups[0].id
    }
  })
  const offsets = input.specialOffsets && typeof input.specialOffsets === 'object' ? input.specialOffsets : {}
  const fridayPrograms = {}
  PROGRAM_KEYS.forEach(key => {
    const fallback = base.fridayPrograms[key]
    const stored = (input.fridayPrograms && input.fridayPrograms[key]) || {}
    fridayPrograms[key] = {
      start: normalizeTimeValue(stored.start, fallback.start, false),
      end: normalizeTimeValue(stored.end, fallback.end, false),
      periods: Math.round(clampNumber(stored.periods, 1, 12, fallback.periods)),
      periodLength: Math.round(clampNumber(stored.periodLength, 20, 120, fallback.periodLength)),
      breakAfter: Math.round(clampNumber(stored.breakAfter, 0, 12, fallback.breakAfter)),
      breakLength: Math.round(clampNumber(stored.breakLength, 0, 180, fallback.breakLength)),
      lunchAfter: Math.round(clampNumber(stored.lunchAfter, 0, 12, fallback.lunchAfter)),
      lunchLength: Math.round(clampNumber(stored.lunchLength, 0, 180, fallback.lunchLength)),
      afternoonAfter: Math.round(clampNumber(stored.afternoonAfter, 0, 12, fallback.afternoonAfter)),
      afternoonLength: Math.round(clampNumber(stored.afternoonLength, 0, 180, fallback.afternoonLength))
    }
  })
  const shiftValue = grade => {
    if (!input.shsShifting || typeof input.shsShifting !== 'object') return base.shsShifting[grade]
    const value = input.shsShifting[grade]
    return value == null ? base.shsShifting[grade] : Boolean(value)
  }
  const years = normalizeYears(input.years, storeText(input.activeSchoolYear) || storeText(input.schoolYear))
  const activeYear = years.find(year => year.active) || years[0]
  years.forEach(year => { year.active = year.year === activeYear.year })
  return {
    schoolName: storeText(input.schoolName) || base.schoolName,
    schoolLogo: typeof input.schoolLogo === 'string' && /^data:image\//.test(input.schoolLogo) ? input.schoolLogo : null,
    shsShifting: { 11: shiftValue(11), 12: shiftValue(12) },
    breakGroups: groups,
    grades,
    specialOffsets: {
      RFS: Math.round(clampNumber(offsets.RFS, 0, 180, base.specialOffsets.RFS)),
      'ESPS/STEP': Math.round(clampNumber(offsets['ESPS/STEP'], 0, 180, base.specialOffsets['ESPS/STEP']))
    },
    fridayPrograms,
    years,
    activeSchoolYear: activeYear.year,
    activeTerm: TERM_KEYS.includes(storeText(input.activeTerm)) ? storeText(input.activeTerm) : '1st'
  }
}

function gradeStartTimesFromSettings(settings) {
  const result = {}
  GRADE_LEVELS.forEach(grade => {
    const config = settings && settings.grades && settings.grades[grade]
    const minutes = parseTimeToMinutes(config && config.classStart)
    result[grade] = formatMinutes(minutes == null ? 7 * 60 : minutes)
  })
  return result
}

function gradeShiftingOpen(settings, grade) {
  return Number(grade) >= 11 && Boolean(settings && settings.shsShifting && settings.shsShifting[grade])
}

function resolveGradeConfig(settings, grade) {
  const fallback = defaultGradeBells()[grade] || defaultGradeBells()[7]
  const stored = (settings && settings.grades && settings.grades[grade]) || {}
  return { ...fallback, ...stored }
}

function resolveBreakGroup(settings, groupId) {
  const groups = (settings && Array.isArray(settings.breakGroups) && settings.breakGroups.length) ? settings.breakGroups : defaultBreakGroups()
  return groups.find(group => group.id === groupId) || groups[0]
}

function breakRows(group) {
  if (!group) return []
  return [
    { after: Number(group.morning && group.morning.after), minutes: Number(group.morning && group.morning.duration), label: 'Morning Break' },
    { after: Number(group.lunch && group.lunch.after), minutes: Number(group.lunch && group.lunch.duration), label: 'Lunch Break' },
    { after: Number(group.afternoon && group.afternoon.after), minutes: Number(group.afternoon && group.afternoon.duration), label: 'Afternoon Break' }
  ].filter(item => item.after > 0 && item.minutes > 0 && item.after <= 12)
}

function shiftBellRows(rows, minutes) {
  if (!minutes) return rows
  return rows.map(row => {
    const start = parseTimeToMinutes(row.start)
    const end = parseTimeToMinutes(row.end)
    return {
      ...row,
      start: formatMinutes((start == null ? 0 : start) + minutes),
      end: formatMinutes((end == null ? 0 : end) + minutes)
    }
  })
}

function buildConfiguredBell(settings, grade, shift, program) {
  const config = resolveGradeConfig(settings, grade)
  const shifting = gradeShiftingOpen(settings, grade)
  const afternoon = shifting && /afternoon|pm/i.test(String(shift || ''))
  const startValue = afternoon ? config.pmStart : (config.amStart || config.classStart)
  const endValue = afternoon ? config.pmEnd : (config.amEnd || config.classEnd)
  const origin = parseTimeToMinutes(startValue)
  const finish = parseTimeToMinutes(endValue)
  const periodLength = Math.max(20, Math.min(120, Number(config.periodLength) || 60))
  const periods = Math.max(1, Math.min(12, Number(config.periods) || 7))
  const group = resolveBreakGroup(settings, config.breakGroup)
  const breaks = breakRows(group)
  const rows = []
  let cursor = origin == null ? 7 * 60 : origin
  for (let period = 1; period <= periods; period++) {
    // The scheduler fills Periods 1-7 only. Any later period is Open Time for
    // admin activities, even when the admin configured more periods per day.
    rows.push({ period: period, label: null, break: false, openTime: period > 7, start: formatMinutes(cursor), end: formatMinutes(cursor + periodLength), minutes: periodLength })
    cursor += periodLength
    breaks.filter(item => item.after === period).forEach(item => {
      // A break after the final teaching period must not consume the whole
      // Period 8 Open Time slot; skip it when no time would remain.
      if (period === periods && periods <= 7 && finish != null && cursor + item.minutes >= finish) return
      rows.push({ period: null, label: item.label, break: true, openTime: false, start: formatMinutes(cursor), end: formatMinutes(cursor + item.minutes), minutes: item.minutes })
      cursor += item.minutes
    })
  }
  let openEnd = finish == null ? cursor : Math.max(cursor, finish)
  if (periods <= 7) {
    // Period 8 is always the Open Time slot for admin activities on Mon-Thu.
    if (openEnd <= cursor) openEnd = cursor + periodLength
    rows.push({ period: periods + 1, label: null, break: false, openTime: true, start: formatMinutes(cursor), end: formatMinutes(openEnd), minutes: openEnd - cursor })
  } else if (openEnd > cursor) {
    rows.push({ period: periods + 1, label: null, break: false, openTime: true, start: formatMinutes(cursor), end: formatMinutes(openEnd), minutes: openEnd - cursor })
  }
  const programKey = normalizeProgram(program)
  const offsets = (settings && settings.specialOffsets) || {}
  const offset = programKey === 'Regular' ? 0 : Math.max(0, Number(offsets[programKey]) || 0)
  return {
    rows: shiftBellRows(rows, offset),
    start: formatMinutes((origin == null ? 7 * 60 : origin) + offset),
    end: formatMinutes(openEnd + offset),
    periods: periods,
    periodLength: periodLength,
    breakGroup: group ? group.id : null,
    shift: afternoon ? 'Afternoon' : null,
    program: programKey,
    offset: offset
  }
}

function buildFridayBell(settings, program) {
  const key = normalizeProgram(program)
  const base = defaultFridayPrograms()
  const stored = (settings && settings.fridayPrograms && settings.fridayPrograms[key]) || {}
  const config = { ...(base[key] || base.Regular), ...stored }
  const origin = parseTimeToMinutes(config.start)
  const finish = parseTimeToMinutes(config.end)
  const periodLength = Math.max(20, Math.min(120, Number(config.periodLength) || 60))
  const periods = Math.max(1, Math.min(12, Number(config.periods) || 5))
  const breaks = [
    { after: Number(config.breakAfter), minutes: Number(config.breakLength), label: 'Morning Break' },
    { after: Number(config.lunchAfter), minutes: Number(config.lunchLength), label: 'Lunch Break' },
    { after: Number(config.afternoonAfter), minutes: Number(config.afternoonLength), label: 'Afternoon Break' }
  ].filter(item => item.after > 0 && item.minutes > 0 && item.after <= 12)
  const rows = []
  let cursor = origin == null ? 7 * 60 + 30 : origin
  for (let period = 1; period <= periods; period++) {
    rows.push({ period: period, label: null, break: false, openTime: false, start: formatMinutes(cursor), end: formatMinutes(cursor + periodLength), minutes: periodLength })
    cursor += periodLength
    breaks.filter(item => item.after === period).forEach(item => {
      rows.push({ period: null, label: item.label, break: true, openTime: false, start: formatMinutes(cursor), end: formatMinutes(cursor + item.minutes), minutes: item.minutes })
      cursor += item.minutes
    })
  }
  const openEnd = finish == null ? cursor : Math.max(cursor, finish)
  if (openEnd > cursor) {
    rows.push({ period: periods + 1, label: null, break: false, openTime: true, start: formatMinutes(cursor), end: formatMinutes(openEnd), minutes: openEnd - cursor })
  }
  return rows
}

/** ========== SHARED WORKSPACE STORAGE (D1) ========== */
/**
 * One JSON row holds the whole workspace: imported subjects, teachers,
 * sections, learning areas, assignments, start times and admin settings.
 * Every deployment reads it before answering and writes it after a change, so
 * the admin and the teachers work on the same records.
 *
 * Writes compare-and-swap on `revision`: when two people save at the same
 * moment the second save is refused instead of silently replacing the first,
 * and the client reloads the newer workspace and retries. Each successful
 * save is also copied into workspace_history, which powers the restore list.
 */
const WORKSPACE_ROW_ID = 1
const HISTORY_LIMIT = 25
let workspaceSchemaReady = false
let workspaceRevision = 0

const ACTION_LABELS = {
  'POST /api/subjects': 'Subject saved',
  'DELETE /api/subjects': 'Subject deleted',
  'POST /api/admin/subjects': 'Subject saved',
  'POST /api/admin/meetings': 'Weekly meetings updated',
  'POST /api/teachers': 'Teacher saved',
  'DELETE /api/teachers': 'Teacher deleted',
  'POST /api/sections': 'Section saved',
  'DELETE /api/sections': 'Section deleted',
  'POST /api/admin/grade-start-times': 'Class start time updated',
  'POST /api/assignments': 'Teaching assignment saved',
  'POST /api/admin/import': 'Database imported',
  'POST /api/admin/settings': 'Admin settings saved',
  'POST /api/admin/reset': 'Workspace reset'
}

function actionLabel(method, path) {
  const exact = ACTION_LABELS[method + ' ' + path]
  if (exact) return exact
  const parent = path.replace(/\/[^/]+$/, '')
  return ACTION_LABELS[method + ' ' + parent] || method + ' ' + path
}

async function ensureWorkspaceTable(env) {
  if (workspaceSchemaReady) return
  await env.DB.prepare(
    'CREATE TABLE IF NOT EXISTS workspace (id INTEGER PRIMARY KEY, snapshot TEXT NOT NULL, updated_at TEXT NOT NULL, revision INTEGER NOT NULL DEFAULT 1)'
  ).run()
  try {
    await env.DB.prepare('ALTER TABLE workspace ADD COLUMN revision INTEGER NOT NULL DEFAULT 1').run()
  } catch (error) {
    // Already migrated.
  }
  await env.DB.prepare(
    'CREATE TABLE IF NOT EXISTS workspace_history (id INTEGER PRIMARY KEY AUTOINCREMENT, created_at TEXT NOT NULL, actor TEXT, action TEXT, summary TEXT, snapshot TEXT NOT NULL)'
  ).run()
  workspaceSchemaReady = true
}

function workspaceSnapshot() {
  return {
    meta: { ...dataStore.meta },
    subjects: dataStore.subjects,
    teachers: dataStore.teachers,
    sections: dataStore.sections,
    learningAreas: dataStore.learningAreas,
    assignments: dataStore.assignments,
    hgpSchedules: dataStore.hgpSchedules,
    activities: dataStore.activities,
    gradeStartTimes: dataStore.gradeStartTimes,
    settings: settingsStore.get()
  }
}

function applyWorkspaceSnapshot(snapshot) {
  const source = snapshot && typeof snapshot === 'object' ? snapshot : {}
  const list = value => (Array.isArray(value) ? value : [])
  dataStore.subjects = list(source.subjects)
  dataStore.teachers = list(source.teachers)
  dataStore.sections = list(source.sections)
  dataStore.learningAreas = list(source.learningAreas)
  dataStore.assignments = list(source.assignments)
  dataStore.hgpSchedules = list(source.hgpSchedules)
  dataStore.activities = normalizeActivities(source.activities)
  dataStore.meta = {
    importedAt: null,
    fileName: null,
    schoolYear: null,
    term: null,
    source: null,
    ...(source.meta && typeof source.meta === 'object' ? source.meta : {})
  }
  if (source.settings && typeof source.settings === 'object') {
    settingsStore.value = normalizeAdminSettings(source.settings)
  }
  dataStore.gradeStartTimes = source.gradeStartTimes && typeof source.gradeStartTimes === 'object'
    ? { ...source.gradeStartTimes }
    : gradeStartTimesFromSettings(settingsStore.value)
}

async function loadWorkspace(env) {
  try {
    await ensureWorkspaceTable(env)
    const row = await env.DB.prepare('SELECT snapshot, revision FROM workspace WHERE id = ?')
      .bind(WORKSPACE_ROW_ID)
      .first()
    workspaceRevision = row && row.revision != null ? Number(row.revision) || 0 : 0
    if (!row || !row.snapshot) return
    applyWorkspaceSnapshot(JSON.parse(row.snapshot))
  } catch (error) {
    console.error('Workspace load failed:', error.message)
  }
}

async function recordHistory(env, actor, action) {
  try {
    await env.DB.prepare(
      'INSERT INTO workspace_history (created_at, actor, action, summary, snapshot) VALUES (?, ?, ?, ?, ?)'
    ).bind(
      new Date().toISOString(),
      actor || 'Workspace',
      action || 'Update',
      JSON.stringify(dataStore.counts()),
      JSON.stringify(workspaceSnapshot())
    ).run()
    await env.DB.prepare(
      'DELETE FROM workspace_history WHERE id NOT IN (SELECT id FROM workspace_history ORDER BY id DESC LIMIT ?)'
    ).bind(HISTORY_LIMIT).run()
  } catch (error) {
    console.error('Workspace history failed:', error.message)
  }
}

async function saveWorkspace(env, actor, action) {
  await ensureWorkspaceTable(env)
  const snapshot = JSON.stringify(workspaceSnapshot())
  const now = new Date().toISOString()
  const nextRevision = workspaceRevision + 1
  const updated = await env.DB.prepare(
    'UPDATE workspace SET snapshot = ?, updated_at = ?, revision = ? WHERE id = ? AND revision = ?'
  ).bind(snapshot, now, nextRevision, WORKSPACE_ROW_ID, workspaceRevision).run()
  const changed = updated && updated.meta ? Number(updated.meta.changes) || 0 : 0

  if (!changed) {
    const current = await env.DB.prepare('SELECT revision FROM workspace WHERE id = ?')
      .bind(WORKSPACE_ROW_ID)
      .first()
    if (current) {
      workspaceRevision = Number(current.revision) || workspaceRevision
      return { conflict: true, revision: workspaceRevision }
    }
    await env.DB.prepare(
      'INSERT INTO workspace (id, snapshot, updated_at, revision) VALUES (?, ?, ?, ?)'
    ).bind(WORKSPACE_ROW_ID, snapshot, now, 1).run()
    workspaceRevision = 1
  } else {
    workspaceRevision = nextRevision
  }

  await recordHistory(env, actor, action)
  return { conflict: false, revision: workspaceRevision }
}

/**
 * Validates an exported database without writing it: counts what would be
 * imported and reports what would silently be dropped.
 */
function buildImportPreview(raw) {
  const before = workspaceSnapshot()
  const root = snapshotRoot(raw)
  let counts = null
  try {
    counts = dataStore.importSnapshot(raw, null)
  } catch (error) {
    applyWorkspaceSnapshot(before)
    return { ok: false, error: error.message, warnings: [] }
  }

  const warnings = []
  const rawAssignments = snapshotArray(root, ['assignments', 'teachingAssignments', 'teaching_assignments'])
  const rawSubjects = snapshotArray(root, ['subjects', 'subjectCatalog', 'catalog'])
  const rawTeachers = snapshotArray(root, ['teachers', 'faculty'])
  const rawSections = snapshotArray(root, ['sections', 'classSections', 'class_sections'])
  const rawRooms = snapshotArray(root, ['classrooms', 'rooms'])
  const startTimes = root.gradeStartTimes || root.grade_start_times || root.startTimes || {}

  const skippedAssignments = rawAssignments.length - counts.assignments
  if (skippedAssignments > 0) {
    warnings.push(skippedAssignments + ' teaching assignment(s) will be skipped because their section, subject or teacher id is not in this export')
  }
  if (rawSubjects.length > counts.subjects) {
    warnings.push((rawSubjects.length - counts.subjects) + ' subject row(s) will be skipped as duplicates or without a code/name')
  }
  if (!rawTeachers.length) warnings.push('The export has no teachers')
  if (!counts.sections) warnings.push('The export has no sections, so class programs cannot be generated')
  if (!counts.assignments && counts.subjects) warnings.push('The export has no teaching assignments, so schedules will show unassigned subjects')
  if (rawRooms.length && !rawSections.length) warnings.push('Sections will be built from the export classrooms')
  if (!Object.keys(startTimes).length) warnings.push('The export has no grade start times, so the current bell settings stay in use')

  applyWorkspaceSnapshot(before)
  return {
    ok: true,
    counts,
    warnings,
    schoolYear: storeText(root.schoolYear || root.school_year) || null,
    term: storeText(root.term || root.activeTerm || root.active_term) || null
  }
}

const settingsStore = {
  value: defaultAdminSettings(),
  get: function() {
    return JSON.parse(JSON.stringify(this.value))
  },
  save: function(raw) {
    this.value = normalizeAdminSettings(raw)
    dataStore.gradeStartTimes = gradeStartTimesFromSettings(this.value)
    return this.get()
  },
  reset: function() {
    this.value = defaultAdminSettings()
    dataStore.gradeStartTimes = gradeStartTimesFromSettings(this.value)
    return this.get()
  },
  applyStartTimes: function(map) {
    Object.keys(map || {}).forEach(key => {
      const grade = Number(key)
      if (!this.value.grades || !this.value.grades[grade]) return
      this.value.grades[grade].classStart = normalizeTimeValue(map[key], this.value.grades[grade].classStart, false)
    })
    dataStore.gradeStartTimes = gradeStartTimesFromSettings(this.value)
    return this.get()
  }
}

const dataStore = {
  subjects: [],
  teachers: [],
  sections: [],
  learningAreas: [],
  assignments: [],
  hgpSchedules: [],
  activities: [],
  gradeStartTimes: gradeStartTimesFromSettings(settingsStore.value),
  meta: { importedAt: null, fileName: null, schoolYear: null, term: null, source: null },

  isEmpty: function() {
    return !this.subjects.length && !this.teachers.length && !this.sections.length
  },

  counts: function() {
    return {
      subjects: this.subjects.length,
      teachers: this.teachers.length,
      sections: this.sections.length,
      learningAreas: this.learningAreas.length,
      assignments: this.assignments.length,
      gradeStartTimes: Object.keys(this.gradeStartTimes).length
    }
  },

  getMeta: function() {
    return { ...this.meta, isEmpty: this.isEmpty(), counts: this.counts() }
  },

  importSnapshot: function(raw, fileName) {
    const root = snapshotRoot(raw)
    const rawTeachers = snapshotArray(root, ['teachers', 'faculty'])
    const rawSections = snapshotArray(root, ['sections', 'classSections', 'class_sections'])
    const rawClassrooms = snapshotArray(root, ['classrooms', 'rooms'])
    const rawSubjects = snapshotArray(root, ['subjects', 'subjectCatalog', 'catalog'])

    const teachers = uniqueIds(rawTeachers.map(normalizeTeacher).filter(Boolean), 'teacher')
    const sections = uniqueIds(
      (rawSections.length ? rawSections : rawClassrooms)
        .map((section, index) => normalizeSection(section, index, teachers))
        .filter(Boolean),
      'section'
    )
    const normalizedSubjects = rawSubjects.map(normalizeSubject).filter(Boolean)
    const seenSubjectKeys = new Set()
    const subjects = uniqueIds(normalizedSubjects.filter(subject => {
      const key = storeText(subject.code).toUpperCase() + '|' + Number(subject.gradeLevel) + '|' + storeText(subject.term) + '|' + storeText(subject.schoolLevel) + '|' + storeText(subject.program || 'Regular')
      if (seenSubjectKeys.has(key)) return false
      seenSubjectKeys.add(key)
      return true
    }), 'subject')
    const learningAreas = normalizeLearningAreas(root.learningAreas || root.learning_areas || root.areas, teachers)
    const assignments = normalizeAssignments(
      snapshotArray(root, ['assignments', 'teachingAssignments', 'teaching_assignments']),
      sections, subjects, teachers
    )

    if (!subjects.length && !teachers.length && !sections.length) {
      throw new Error('The database export has no subjects, teachers or sections')
    }

    this.subjects = subjects
    this.teachers = teachers
    this.sections = sections
    this.learningAreas = learningAreas
    this.assignments = assignments
    this.hgpSchedules = snapshotArray(root, ['hgpSchedules', 'hgp_schedules'])
    this.activities = normalizeActivities(snapshotArray(root, ['activities', 'openActivities', 'open_activities']))
    const providedStartTimes = root.gradeStartTimes || root.grade_start_times || root.startTimes || {}
    settingsStore.applyStartTimes(providedStartTimes)
    this.gradeStartTimes = gradeStartTimesFromSettings(settingsStore.value)
    if (root.settings && typeof root.settings === 'object') settingsStore.save(root.settings)
    this.meta = {
      importedAt: new Date().toISOString(),
      fileName: fileName || null,
      schoolYear: canonicalSchoolYear(root.schoolYear || root.school_year) || (subjects[0] && canonicalSchoolYear(subjects[0].schoolYear)) || null,
      term: storeText(root.term || root.activeTerm || root.active_term) || (subjects[0] && subjects[0].term) || null,
      source: storeText(root.source) || 'upload'
    }

    return this.counts()
  },

  getSubjects: function(schoolLevel) {
    return schoolLevel ? this.subjects.filter(subject => subject.schoolLevel === schoolLevel) : [...this.subjects]
  },
  getSubjectById: function(id) {
    return this.subjects.find(subject => subject.id === id) || null
  },
  saveSubject: function(subject) {
    const normalized = { ...subject }
    if (subject && subject.schoolYear) normalized.schoolYear = canonicalSchoolYear(subject.schoolYear)
    const index = this.subjects.findIndex(item => item.id === subject.id)
    if (index >= 0) this.subjects[index] = { ...normalized }
    else this.subjects.push({ ...normalized })
  },
  deleteSubject: function(id) {
    this.subjects = this.subjects.filter(subject => subject.id !== id)
  },

  getTeachers: function() {
    return [...this.teachers]
  },
  getTeacherById: function(id) {
    return this.teachers.find(teacher => teacher.id === id) || null
  },
  saveTeacher: function(teacher) {
    const index = this.teachers.findIndex(item => item.id === teacher.id)
    if (index >= 0) this.teachers[index] = { ...teacher }
    else this.teachers.push({ ...teacher })
  },
  deleteTeacher: function(id) {
    this.teachers = this.teachers.filter(teacher => teacher.id !== id)
    this.assignments = this.assignments.filter(item => item.teacherId !== id)
  },

  getSections: function() {
    return [...this.sections]
  },
  saveSection: function(section) {
    const index = this.sections.findIndex(item => item.id === section.id)
    if (index >= 0) this.sections[index] = { ...section }
    else this.sections.push({ ...section })
  },
  deleteSection: function(id) {
    this.sections = this.sections.filter(section => section.id !== id)
    this.assignments = this.assignments.filter(item => item.sectionId !== id)
    this.activities = this.activities.filter(item => item.sectionId !== id)
  },

  getLearningAreas: function() {
    return [...this.learningAreas]
  },

  getGradeStartTimes: function() {
    return { ...this.gradeStartTimes }
  },
  setGradeStartTime: function(grade, startTime) {
    settingsStore.applyStartTimes({ [grade]: startTime })
    this.gradeStartTimes = gradeStartTimesFromSettings(settingsStore.value)
    return { ...this.gradeStartTimes }
  },

  getAssignments: function() {
    return [...this.assignments]
  },
  saveAssignment: function(sectionId, subjectId, teacherId) {
    const index = this.assignments.findIndex(item => item.sectionId === sectionId && item.subjectId === subjectId)
    if (!teacherId) {
      if (index >= 0) this.assignments.splice(index, 1)
      return null
    }
    const record = { sectionId: sectionId, subjectId: subjectId, teacherId: teacherId }
    if (index >= 0) this.assignments[index] = record
    else this.assignments.push(record)
    return record
  },

  getHGPSchedules: function() {
    return [...this.hgpSchedules]
  },

  getActivities: function() {
    return [...this.activities]
  },
  saveActivity: function(activity) {
    const index = this.activities.findIndex(item => item.sectionId === activity.sectionId &&
      item.day === activity.day && item.period === activity.period && item.term === activity.term)
    if (index >= 0) this.activities[index] = { ...activity }
    else this.activities.push({ ...activity })
  },
  deleteActivity: function(sectionId, day, period, term) {
    this.activities = this.activities.filter(item => !(item.sectionId === sectionId &&
      item.day === day && item.period === period && item.term === term))
  }
}


function buildHgpEntries(schedules, gradeLevel) {
  const entries = []
  const seen = new Set()
  schedules.forEach((record) => {
    const recDays = record.days || {}
    Object.keys(recDays).forEach(day => {
      (recDays[day] || []).forEach(entry => {
        if (entry && entry.subject && entry.subject.isHGP && !seen.has(Number(gradeLevel))) {
          seen.add(Number(gradeLevel))
          entries.push({ gradeLevel: Number(gradeLevel), day: 'Friday', period: Math.max(1, Number(gradeLevel) - 6), duration: 1 })
        }
      })
    })
  })
  return entries
}

function applyGeneratedPeriods(schedules, gradeLevel) {
  schedules.forEach((record) => {
    const recDays = record.days || {}
    Object.keys(recDays).forEach(day => {
      (recDays[day] || []).forEach(entry => {
        const subject = entry && entry.subject
        if (!subject) return
        if (!subject.periodAssignments) subject.periodAssignments = {}
        const list = Array.isArray(subject.periodAssignments[day]) ? subject.periodAssignments[day].slice() : []
        if (!list.includes(entry.period)) list.push(entry.period)
        subject.periodAssignments[day] = list.sort((a, b) => a - b)
      })
    })
  })
  const hgpEntries = buildHgpEntries(schedules, gradeLevel)
  if (hgpEntries.length) {
    if (!Array.isArray(dataStore.hgpSchedules)) dataStore.hgpSchedules = []
    dataStore.hgpSchedules = dataStore.hgpSchedules.filter(h => Number(h.gradeLevel) !== Number(gradeLevel))
    dataStore.hgpSchedules.push(...hgpEntries)
  }
}


function isSpecialProgramSection(program) {
  return program === 'RFS' || program === 'ESPS/STEP'
}
function isSpecialProgramSubject(subject) {
  if (!subject || subject.isHGP) return false
  if ((subject.program || 'Regular') === 'Special Program') return true
  const grade = Number(subject.gradeLevel)
  const isJHS = subject.schoolLevel === 'JHS' || (grade >= 7 && grade <= 10)
  if (!isJHS) return false
  return /research|rfs/i.test(String((subject.name || '') + ' ' + (subject.code || '')))
}
function isResearchSubject(subject) {
  return /research|rfs/i.test(String((subject && subject.name) || '') + ' ' + String((subject && subject.code) || ''))
}
function subjectAppliesToSection(subject, program) {
  if (isSpecialProgramSection(program)) return true
  if (isSpecialProgramSubject(subject)) return false
  return true
}
function isElectiveSubject(subject) {
  return /^elective/i.test(String((subject && subject.type) || ''))
}
function getSectionElectiveCodes(section) {
  const codes = section && (section.electiveCodes || section.elective_codes || section.electives)
  return new Set((Array.isArray(codes) ? codes : []).map(code => String(code || '').trim().toUpperCase()).filter(Boolean))
}
function buildSubjectLists(allSubjects, gradeOrSection, programArg, subjectsByGrade) {
  const section = (gradeOrSection && typeof gradeOrSection === 'object' && gradeOrSection.grade != null) ? gradeOrSection : null
  const grade = section ? section.grade : gradeOrSection
  const program = section ? (section.program || 'Regular') : (programArg || 'Regular')
  const key = Number(grade) + '|' + (program || 'Regular')
  if (!subjectsByGrade.has(key)) {
    const seenCodes = new Set()
    const gradeSubjects = allSubjects.filter(subject =>
      (Number(subject.gradeLevel) === Number(grade) || Number(subject.hgpGradeLevel) === Number(grade)) &&
      subjectAppliesToSection(subject, program)
    ).filter(subject => {
      const dedupeKey = String(subject.code || subject.name || '').trim().toUpperCase() + '|' + String(subject.program || 'Regular')
      if (!dedupeKey || seenCodes.has(dedupeKey)) return false
      seenCodes.add(dedupeKey)
      return true
    })
    const lists = {
      core: gradeSubjects.filter(subject => !subject.isFridayOnly && !subject.isHGP),
      friday: gradeSubjects.filter(subject => subject.isFridayOnly && !subject.isHGP),
      hgp: gradeSubjects.filter(subject => subject.isHGP)
    }
    subjectsByGrade.set(key, lists)
  }
  const base = subjectsByGrade.get(key)
  const codes = getSectionElectiveCodes(section)
  const filterElectives = list => (list || []).filter(subject => {
    if (!isElectiveSubject(subject)) return true
    if (!section) return true
    if (codes.size === 0) return false
    return codes.has(String(subject.code || '').trim().toUpperCase())
  })
  return {
    core: filterElectives(base.core),
    friday: filterElectives(base.friday),
    hgp: base.hgp
  }
}

/** Scheduling helpers that operate on the mutable scheduling state (ctx). */
function capacityOfTeacher(teacher) {
  return Math.max(1, Number(teacher && teacher.weeklyHours) || 0)
}
function loadOfState(ctx, teacher) {
  if (!teacher || !ctx || !ctx.teacherLoad) return 0
  return ctx.teacherLoad.get(teacher.id) || 0
}
function isTeacherFreeState(ctx, teacher, days, period) {
  if (!teacher) return true
  return (days || []).every(day => !ctx.busy.has(teacher.id + '|' + day + '|' + period))
}
function isSectionFreeState(ctx, section, days, period) {
  return (days || []).every(day => !ctx.sectionSlot.has(section.id + '|' + day + '|' + period))
}
function occupySlot(ctx, section, teacher, days, period) {
  (days || []).forEach(day => {
    ctx.sectionSlot.add(section.id + '|' + day + '|' + period)
    if (teacher) {
      ctx.busy.add(teacher.id + '|' + day + '|' + period)
      ctx.teacherLoad.set(teacher.id, (ctx.teacherLoad.get(teacher.id) || 0) + 1)
    }
  })
}
function selectTeacher(ctx, section, subject, sectionIndex, subjectIndex) {
  const teachers = ctx.teachers
  const assignmentsByKey = ctx.assignmentsByKey
  const teacherTeaches = ctx.teacherTeaches
  const teacherCoversSection = ctx.teacherCoversSection
  const explicitId = assignmentsByKey.get(section.id + '|' + subject.id)
  const explicit = explicitId ? teachers.find(teacher => teacher.id === explicitId) : null
  if (explicit) return explicit
  const cachedId = ctx.subjectTeacherIds.get(subject.id)
  const cached = cachedId ? teachers.find(teacher => teacher.id === cachedId) : null
  if (cached && teacherTeaches(cached, section.grade) && teacherCoversSection(cached, section.id) &&
    loadOfState(ctx, cached) < capacityOfTeacher(cached)) return cached
  const inGrade = teachers.filter(teacher => teacherTeaches(teacher, section.grade) && teacherCoversSection(teacher, section.id))
  const subjectArea = subjectAreaName(subject)
  const byArea = inGrade.filter(teacher => areaMatches(teacher.learningArea, subjectArea))
  const areaTeachers = teachers.filter(teacher => teacherCoversSection(teacher, section.id) && areaMatches(teacher.learningArea, subjectArea))
  const pool = byArea.length ? byArea : areaTeachers.length ? areaTeachers : inGrade
  if (!pool.length) return null
  const open = pool.filter(teacher => loadOfState(ctx, teacher) < capacityOfTeacher(teacher))
  const chosen = open.length
    ? open.slice().sort((a, b) => loadOfState(ctx, a) - loadOfState(ctx, b))[0]
    : pool[(sectionIndex + subjectIndex) % pool.length]
  ctx.subjectTeacherIds.set(subject.id, chosen.id)
  return chosen
}

async function regenerateTimetables(workingTerm) {
  const teacherConflicts = []
  let regenerated = false
  const failedGrades = []
  for (let g = 7; g <= 12; g++) {
    try {
      const result = await generateSchedule(workingTerm, g)
      regenerated = true
      if (Array.isArray(result && result.conflicts)) {
        teacherConflicts.push(...result.conflicts)
      }
      if (result && result.error) failedGrades.push({ grade: g, error: result.error })
    } catch (e) { failedGrades.push({ grade: g, error: String(e && e.message || e) }) }
  }
  return { regenerated, teacherConflicts, failedGrades }
}

async function generateSchedule(workingTerm, gradeLevel) {
let ctx = null
// copies from the other terms land in Friday and fill extra periods.
const adminSettingsForYear = settingsStore.get()
const activeSchoolYear = storeText(adminSettingsForYear.activeSchoolYear) || storeText(dataStore.meta && dataStore.meta.schoolYear) || ''
const allSubjects = (await dataStore.getSubjects())
  .filter(subject => (!subject.term || String(subject.term) === String(workingTerm)) &&
    (!activeSchoolYear || !subject.schoolYear || storeText(subject.schoolYear) === activeSchoolYear))
const teachers = await dataStore.getTeachers()
const sections = await dataStore.getSections()
const assignments = dataStore.getAssignments ? await dataStore.getAssignments() : []

const gradeSections = sections.filter(section => Number(section.grade) === gradeLevel)
const targetSection = gradeSections[0] || null
const subjectsByGrade = new Map()
const targetSubjects = buildSubjectLists(allSubjects, targetSection || gradeLevel, targetSection && targetSection.program, subjectsByGrade)

if (!targetSubjects.core.length && !targetSubjects.friday.length && !targetSubjects.hgp.length) {
  return { error: 'No subjects found for Grade ' + gradeLevel, status: 400 }
}

const adminSettings = settingsStore.get()
const bellConfig = buildConfiguredBell(adminSettings, gradeLevel, targetSection && targetSection.shift, targetSection && targetSection.program)
const bellSchedule = bellConfig.rows
const fridayBell = buildFridayBell(adminSettings, targetSection && targetSection.program)
const gradeStart = bellConfig.start
const assignmentsByKey = new Map(assignments.map(item => [item.sectionId + '|' + item.subjectId, item.teacherId]))
const CORE_DAYS = ['Monday', 'Tuesday', 'Wednesday', 'Thursday']
const FRIDAY_SLOTS = [1, 2, 4, 5]
const CORE_PERIODS = 7
const FRIDAY_PERIODS = fridayBell.reduce((max, row) => Math.max(max, Number(row.period) || 0), 0) || CORE_PERIODS

const teacherTeaches = (teacher, grade) => {
  const grades = (teacher.gradeLevels || []).map(Number)
  return grades.length === 0 || grades.includes(Number(grade))
}
// Faculty Roster: when the admin picked the sections a teacher handles,
// the scheduler may use that teacher only in those sections.
const teacherCoversSection = (teacher, sectionId) => {
  const ids = (teacher.sectionIds || []).map(String)
  return ids.length === 0 || ids.includes(String(sectionId))
}
// Keep one teacher on a subject for the whole grade when that teacher
// handles the sections. This gives each section a different period
// for the same subject instead of swapping teachers.
const subjectTeacherIds = new Map()
const busy = new Set()
const sectionSlot = new Set()
const teacherLoad = new Map()
const loadOf = teacher => loadOfState(ctx, teacher)
const teacherFor = (section, subject, sectionIndex, subjectIndex) => selectTeacher(ctx, section, subject, sectionIndex, subjectIndex)

const isTeacherFree = (teacher, days, period) => isTeacherFreeState(ctx, teacher, days, period)

const isSectionFree = (section, days, period) => isSectionFreeState(ctx, section, days, period)
const occupy = (section, teacher, days, period) => occupySlot(ctx, section, teacher, days, period)


const schedules = new Map()
const unplacedByGrade = new Map()
const unplacedBySection = new Map()
const unplacedDetails = []
const addUnplaced = (grade, detail) => {
  unplacedByGrade.set(Number(grade), (unplacedByGrade.get(Number(grade)) || 0) + 1)
  if (detail && detail.sectionId) unplacedBySection.set(detail.sectionId, (unplacedBySection.get(detail.sectionId) || 0) + 1)
  if (detail) unplacedDetails.push({ grade: Number(grade), sectionId: detail.sectionId, sectionName: detail.sectionName, subjectCode: detail.subjectCode, subjectName: detail.subjectName, reason: detail.reason, suggestion: detail.suggestion })
}
const sectionIndexByGrade = new Map()
ctx = {
  busy, sectionSlot, teacherLoad, subjectTeacherIds,
  teachers, assignmentsByKey, teacherTeaches, teacherCoversSection
}
// Build every grade in one pass so a teacher who handles more than one
// grade level is never booked in two sections at the same period.
const orderedSections = sections.slice().sort((a, b) =>
  Number(a.grade) - Number(b.grade) || String(a.name).localeCompare(String(b.name))
)

orderedSections.forEach(section => {
  const lists = buildSubjectLists(allSubjects, section, section.program, subjectsByGrade)
  if (!lists.core.length && !lists.friday.length && !lists.hgp.length) return
  const coreSubjects = lists.core
  const fridaySubjects = lists.friday
  const hgpSubjects = lists.hgp
  const sectionIndex = sectionIndexByGrade.get(Number(section.grade)) || 0
  sectionIndexByGrade.set(Number(section.grade), sectionIndex + 1)
  const days = { Monday: [], Tuesday: [], Wednesday: [], Thursday: [], Friday: [] }
  schedules.set(section.id, { section, days })

  // Research in RFS/ESPS sections shares the TLE period, so it does
  // not use a period of its own.
  const researchShared = []
  const schedulableSubjects = coreSubjects.filter(subject => {
    if (isSpecialProgramSection(section.program) && isResearchSubject(subject)) {
      researchShared.push({ subject, teacher: null })
      return false
    }
    return true
  })
  // Eight core subjects: six go Monday-Thursday, the 7th and 8th
  // split period 7 (Mon-Tue / Wed-Thu) plus two Friday periods.
  const splitMode = schedulableSubjects.length === 8
  const fullCount = splitMode ? 6 : schedulableSubjects.length
  const subjectTeachers = schedulableSubjects.map((subject, subjectIndex) => teacherFor(section, subject, sectionIndex, subjectIndex))
  const fridayOverflow = []
  const fullPeriods = staggerAssignment(ctx, section, subjectTeachers.slice(0, fullCount), sectionIndex, CORE_DAYS, splitMode ? fullCount : CORE_PERIODS)
  const corePeriods = schedulableSubjects.map((_, index) => index < fullCount ? (fullPeriods[index] || null) : null)
  if (!corePeriods.includes(1)) {
    for (let index = 0; index < fullCount; index++) {
      const oldPeriod = corePeriods[index]
      if (!oldPeriod || oldPeriod === 1) continue
      const alternative = teachers.find(teacher =>
        teacherTeaches(teacher, section.grade) && teacherCoversSection(teacher, section.id) &&
        areaMatches(teacher.learningArea, subjectAreaName(coreSubjects[index])) &&
        !subjectTeachers.some(chosen => chosen && chosen.id === teacher.id) &&
        CORE_DAYS.every(day => !busy.has(teacher.id + '|' + day + '|1'))
      )
      if (!alternative) continue
      const oldTeacher = subjectTeachers[index]
      if (oldTeacher) CORE_DAYS.forEach(day => {
        busy.delete(oldTeacher.id + '|' + day + '|' + oldPeriod)
        teacherLoad.set(oldTeacher.id, Math.max(0, loadOf(oldTeacher) - 1))
      })
      subjectTeachers[index] = alternative
      CORE_DAYS.forEach(day => {
        busy.add(alternative.id + '|' + day + '|1')
        teacherLoad.set(alternative.id, loadOf(alternative) + 1)
      })
      corePeriods[index] = 1
      break
    }
  }
  // Split subjects share Period 7 and the two Friday blocks. Randomize
  // which subject gets Mon-Tue and which Friday block.
  const splitPair = splitMode ? schedulableSubjects.slice(fullCount) : []
  if (splitPair.length === 2 && Math.random() < 0.5) splitPair.reverse()
  const fridayPairs = Math.random() < 0.5 ? [[1, 2], [3, 4]] : [[3, 4], [1, 2]]
  const splitPlan = new Map(splitPair.map((subject, index) => [subject.id, {
    coreDays: index === 0 ? ['Monday', 'Tuesday'] : ['Wednesday', 'Thursday'],
    fridayPair: fridayPairs[index]
  }]))

  schedulableSubjects.forEach((subject, subjectIndex) => {
    // A subject meets on only as many Mon-Thu days as its weeklyMeetings
    // ask for (4 by default, 2 for a two-meeting elective, ...). Split
    // subjects are handled separately below.
    const subjectMeetingCount = Math.min(4, Math.max(1, Number(subject.weeklyMeetings) || 4))
    const subjectDays = splitMode && subjectIndex >= fullCount ? ['Monday', 'Tuesday'] : CORE_DAYS.slice(0, subjectMeetingCount)
    // Split subjects (7th and 8th when there are 8 core subjects):
    // Mon-Tue or Wed-Thu in period 7 plus 2 consecutive Friday periods.
    if (splitMode && subjectIndex >= fullCount) {
      const plan = splitPlan.get(subject.id) || { coreDays: ['Monday', 'Tuesday'], fridayPair: [1, 2] }
      const coreDays = plan.coreDays
      let teacher = subjectTeachers[subjectIndex]
      const period = 7
      const areaName = subjectAreaName(subject)
      if (!(isSectionFree(section, coreDays, period) && isTeacherFree(teacher, coreDays, period))) {
        const candidates = teachers
          .filter(item => teacherCoversSection(item, section.id) && teacherTeaches(item, section.grade) && isTeacherFree(item, coreDays, period))
          .sort((a, b) => (areaMatches(b.learningArea, areaName) ? 1 : 0) - (areaMatches(a.learningArea, areaName) ? 1 : 0) || loadOf(a) - loadOf(b))
        if (candidates.length) {
          teacher = candidates[0]
          subjectTeachers[subjectIndex] = teacher
        }
      }
      if (isSectionFree(section, coreDays, period) && isTeacherFree(teacher, coreDays, period)) {
        occupy(section, teacher, coreDays, period)
        coreDays.forEach(day => days[day].push({ period: period, subject: subject, teacher: teacher }))
      } else {
        addUnplaced(section.grade, { sectionId: section.id, sectionName: section.name, subjectCode: subject.code, subjectName: subject.name, reason: 'No free period 7 for split subject', suggestion: 'Free period 7 or reduce subjects' })
      }
      const meetings = Number(subject.weeklyMeetings) || 4
      const fridayNeeded = Math.max(2, meetings - coreDays.length) // at least the two consecutive Friday periods
      const picks = []
      const pairFits = pair => pair.every(p =>
        p <= FRIDAY_PERIODS && isSectionFree(section, ['Friday'], p) && isTeacherFree(teacher, ['Friday'], p))
      const alternate = plan.fridayPair[0] === 1 ? [3, 4] : [1, 2]
      if (pairFits(plan.fridayPair)) picks.push(...plan.fridayPair)
      else if (pairFits(alternate)) picks.push(...alternate)
      for (let p = 1; p <= FRIDAY_PERIODS && picks.length < fridayNeeded; p++) {
        if (picks.includes(p)) continue
        if (isSectionFree(section, ['Friday'], p) && isTeacherFree(teacher, ['Friday'], p)) picks.push(p)
      }
      picks.sort((a, b) => a - b).forEach(p => {
        occupy(section, teacher, ['Friday'], p)
        days.Friday.push({ period: p, subject: subject, teacher: teacher })
      })
      if (picks.length < fridayNeeded) {
        addUnplaced(section.grade, { sectionId: section.id, sectionName: section.name, subjectCode: subject.code, subjectName: subject.name, reason: 'Not enough free Friday periods for split subject', suggestion: 'Free a Friday period' })
      }
      return
    }
    let teacher = subjectTeachers[subjectIndex]
    let period = corePeriods[subjectIndex]
    if (!period) {
      // No period fit the chosen teacher. Try another teacher who
      // handles this section and has a free period, so the subject
      // is still placed in the timetable.
      const areaName = subjectAreaName(subject)
      const takenPeriods = new Set(corePeriods.filter(Boolean))
      const candidates = teachers
        .filter(item => teacherCoversSection(item, section.id) && teacherTeaches(item, section.grade))
        .sort((a, b) => (areaMatches(b.learningArea, areaName) ? 1 : 0) - (areaMatches(a.learningArea, areaName) ? 1 : 0) || loadOf(a) - loadOf(b))
      for (const item of candidates) {
        for (let candidate = 1; candidate <= CORE_PERIODS; candidate++) {
          if (takenPeriods.has(candidate) || !isSectionFree(section, subjectDays, candidate) || !isTeacherFree(item, subjectDays, candidate)) continue
          teacher = item
          period = candidate
          subjectTeachers[subjectIndex] = item
          corePeriods[subjectIndex] = candidate
          break
        }
        if (period) break
      }
    }
    if (!period) {
      // No Monday–Thursday period left. Keep the subject for Friday
      // instead of dropping it from the class schedule.
      fridayOverflow.push({ subject, teacher })
      return
    }
    occupy(section, teacher, subjectDays, period)
    subjectDays.forEach(day => days[day].push({ period, subject, teacher }))
  })

  fridaySubjects.forEach((subject, subjectIndex) => {
    const explicitId = assignmentsByKey.get(section.id + '|' + subject.id)
    const explicitTeacher = explicitId ? teachers.find(teacher => teacher.id === explicitId) : null
    const areaPool = teachers.filter(teacher => teacherCoversSection(teacher, section.id) && areaMatches(teacher.learningArea, subjectAreaName(subject)))
    const teacher = explicitTeacher || (areaPool.length
      ? areaPool[(sectionIndex + subjectIndex) % areaPool.length]
      : teacherFor(section, subject, sectionIndex, subjectIndex))
    const meetings = Math.max(2, Number(subject.weeklyMeetings) || 2)
    const offset = sectionIndex % FRIDAY_SLOTS.length
    const rotation = FRIDAY_SLOTS.slice(offset).concat(FRIDAY_SLOTS.slice(0, offset))
    const picks = []
    for (let i = 0; i < rotation.length && picks.length < meetings; i += 2) {
      const first = rotation[i]
      const second = rotation[i + 1]
      const fits = second &&
        !picks.includes(first) && !picks.includes(second) &&
        isSectionFree(section, ['Friday'], first) && isSectionFree(section, ['Friday'], second) &&
        isTeacherFree(teacher, ['Friday'], first) && isTeacherFree(teacher, ['Friday'], second)
      if (fits) picks.push(first, second)
    }
    for (let period = 1; period <= FRIDAY_PERIODS && picks.length < meetings; period++) {
      if (picks.includes(period)) continue
      if (isSectionFree(section, ['Friday'], period) && isTeacherFree(teacher, ['Friday'], period)) picks.push(period)
    }
    if (picks.length < meetings) addUnplaced(section.grade, { sectionId: section.id, sectionName: section.name, subjectCode: subject.code, subjectName: subject.name, reason: 'Not enough free Friday periods for ' + meetings + ' meetings', suggestion: 'Free a Friday period or reduce weekly meetings' })
    picks.sort((a, b) => a - b).forEach(period => {
      occupy(section, teacher, ['Friday'], period)
      days.Friday.push({ period, subject, teacher })
    })
  })

  // The 8th and later subjects go to Friday's free periods.
  fridayOverflow.forEach(item => {
    const areaName = subjectAreaName(item.subject)
    let teacher = item.teacher
    let period = null
    for (let candidate = 1; candidate <= FRIDAY_PERIODS; candidate++) {
      if (isSectionFree(section, ['Friday'], candidate) && isTeacherFree(teacher, ['Friday'], candidate)) {
        period = candidate
        break
      }
    }
    if (!period) {
      for (let candidate = 1; candidate <= FRIDAY_PERIODS && !period; candidate++) {
        if (!isSectionFree(section, ['Friday'], candidate)) continue
        const candidatePool = teachers
          .filter(other => teacherCoversSection(other, section.id) && teacherTeaches(other, section.grade) && isTeacherFree(other, ['Friday'], candidate))
        const backup = candidatePool
          .sort((a, b) => (areaMatches(b.learningArea, areaName) ? 1 : 0) - (areaMatches(a.learningArea, areaName) ? 1 : 0) || loadOf(a) - loadOf(b))[0]
        if (backup) {
          period = candidate
          teacher = backup
        }
      }
    }
    if (!period) {
      addUnplaced(section.grade, { sectionId: section.id, sectionName: section.name, subjectCode: item.subject.code, subjectName: item.subject.name, reason: 'No free Friday period for overflow subject', suggestion: 'Assign a backup teacher or free a Friday slot' })
      return
    }
    occupy(section, teacher, ['Friday'], period)
    days.Friday.push({ period, subject: item.subject, teacher })
  })

  // Research in RFS/ESPS sections shares its period with the TLE subject.
  researchShared.forEach(item => {
    const subject = item.subject
    const areaName = subjectAreaName(subject)
    let teacher = item.teacher
    // Find the period already used by the paired TLE subject.
    let period = null
    for (const day of CORE_DAYS) {
      const found = (days[day] || []).find(entry => {
        const text = String((entry.subject && (entry.subject.name + ' ' + entry.subject.code)) || '').toLowerCase()
        return /rfs|tle/i.test(text)
      })
      if (found) { period = found.period; break }
    }
    if (!period) {
      // Fallback: use the first placed period.
      period = (days.Monday && days.Monday.length) ? days.Monday[0].period : null
    }
    if (!period) {
      addUnplaced(section.grade, { sectionId: section.id, sectionName: section.name, subjectCode: subject.code, subjectName: subject.name, reason: 'No paired TLE period for Research', suggestion: 'Place the paired TLE subject first' })
      return
    }
    if (!teacher) {
      teacher = teacherFor(section, subject, sectionIndex, coreSubjects.length)
    }
    // Place Research in the same period (do not re-occupy the section slot,
    // since TLE already holds it; only record teacher load).
    CORE_DAYS.forEach(day => days[day].push({ period: period, subject: subject, teacher: teacher }))
    if (teacher) {
      CORE_DAYS.forEach(day => busy.add(teacher.id + '|' + day + '|' + period))
      teacherLoad.set(teacher.id, (teacherLoad.get(teacher.id) || 0) + (Number(subject.weeklyMeetings) || 4))
    }
  })

  hgpSubjects.forEach((subject, subjectIndex) => {
    const teacher = teacherFor(section, subject, sectionIndex, coreSubjects.length + subjectIndex)
    let period = null
    for (let candidate = 1; candidate <= FRIDAY_PERIODS; candidate++) {
      if (isSectionFree(section, ['Friday'], candidate) && isTeacherFree(teacher, ['Friday'], candidate)) {
        period = candidate
        break
      }
    }
    let assignedTeacher = teacher
    if (!period) {
      for (let candidate = 1; candidate <= FRIDAY_PERIODS; candidate++) {
        if (!isSectionFree(section, ['Friday'], candidate)) continue
        const backup = teachers.find(item => teacherCoversSection(item, section.id) && isTeacherFree(item, ['Friday'], candidate))
        if (backup) {
          period = candidate
          assignedTeacher = backup
          break
        }
      }
    }
    if (period) {
      occupy(section, assignedTeacher, ['Friday'], period)
      days.Friday.push({ period, subject, teacher: assignedTeacher })
    } else {
      addUnplaced(section.grade, { sectionId: section.id, sectionName: section.name, subjectCode: subject.code, subjectName: subject.name, reason: 'No free Friday period for HGP', suggestion: 'Free a Friday period' })
    }
  })
})

const toEntry = entry => ({
  period: entry.period,
  subject: {
    id: entry.subject.id,
    code: entry.subject.code,
    name: entry.subject.name,
    teacherId: entry.teacher ? entry.teacher.id : null,
    teacherName: entry.teacher ? entry.teacher.name : null,
    unassigned: !entry.teacher
  }
})

const target = schedules.get(targetSection ? targetSection.id : '') || schedules.values().next().value
const days = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday'].map(day => ({
  day,
  periods: ((target && target.days[day]) || [])
    .slice()
    .sort((a, b) => a.period - b.period)
    .map(toEntry)
}))
const countUnassigned = dayList => dayList.reduce((total, day) => total + day.periods.filter(entry => entry.subject.unassigned).length, 0)
const placementCount = days.reduce((total, day) => total + day.periods.length, 0)
const usedTeachers = new Set()
schedules.forEach(record => {
  Object.values(record.days).forEach(entries => entries.forEach(entry => {
    if (entry.teacher) usedTeachers.add(entry.teacher.id)
  }))
})
const counts = {
  placed: placementCount,
  subjects: targetSubjects.core.length + targetSubjects.friday.length + targetSubjects.hgp.length,
  sections: gradeSections.length,
  teachers: usedTeachers.size,
  unassigned: countUnassigned(days),
  unplaced: unplacedByGrade.get(Number(gradeLevel)) || 0
}

// Apply period assignments derived from the generated schedule so
// policy validation (P4/P5) reflects the real timetable.
applyGeneratedPeriods(schedules, gradeLevel)

return {
  success: true,
  schedule: {
    section: targetSection ? {
      id: targetSection.id,
      name: targetSection.name,
      grade: targetSection.grade,
      adviserName: targetSection.adviserName,
      room: targetSection.room
    } : null,
    days,
    bellSchedule,
    fridayBellSchedule: fridayBell,
    program: bellConfig.program,
    gradeEnd: bellConfig.end,
    shift: bellConfig.shift,
    gradeStart,
    openPeriod: 8,
    term: workingTerm,
    counts: counts
  },
  counts: counts,
  conflicts: unplacedDetails
    .filter(item => Number(item.grade) === Number(gradeLevel))
    .map(item => ({ sectionName: item.sectionName, subjectCode: item.subjectCode, subjectName: item.subjectName, reason: item.reason, suggestion: item.suggestion })),
  sectionSchedules: Array.from(schedules.entries()).map(([id, record]) => {
    const recordDays = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday'].map(day => ({
      day,
      periods: (record.days[day] || []).slice().sort((a, b) => a.period - b.period).map(toEntry)
    }))
    return {
      section: { id: record.section.id, name: record.section.name, grade: record.section.grade, adviserName: record.section.adviserName, room: record.section.room },
      days: recordDays,
      counts: {
        placed: recordDays.reduce((total, day) => total + day.periods.length, 0),
        subjects: targetSubjects.core.length + targetSubjects.friday.length + targetSubjects.hgp.length,
        sections: gradeSections.length,
        teachers: usedTeachers.size,
        unassigned: countUnassigned(recordDays),
        unplaced: unplacedBySection.get(id) || 0
      }
    }
  }),
  term: workingTerm,
  policyValidation: { conflicts: [], isValid: true, conflictCount: 0 }
}
}



function earliestStartLabel(gradeStartTimes) {
  const starts = Object.values(gradeStartTimes || {})
    .map(parseTimeToMinutes)
    .filter(value => value != null)
  return formatMinutes(starts.length ? Math.min(...starts) : 7 * 60)
}

/** ========== SCHEDULE HELPERS ========== */
function periodPermutations(count, pool) {
  const results = []
  const walk = prefix => {
    if (prefix.length === count) {
      results.push(prefix.slice())
      return
    }
    for (let period = 1; period <= pool; period++) {
      if (prefix.includes(period)) continue
      prefix.push(period)
      walk(prefix)
      prefix.pop()
    }
  }
  walk([])
  return results
}

function staggerAssignment(ctx, section, teacherList, sectionIndex, days, pool) {
  const busy = ctx.busy
  const count = teacherList.length
  if (!count) return []
  const isFree = (teacher, period) => !teacher || days.every(day => !busy.has(teacher.id + '|' + day + '|' + period))
  // Each section starts two periods later than the one before it, so a teacher
  // shared by several sections teaches the same subject at different times
  // (Section 1 period 1, Section 2 period 3, Section 3 period 5).
  const desired = index => ((index + sectionIndex * 2) % pool) + 1
  const base = teacherList.map((_, index) => desired(index))
  if (count > pool) {
    const used = []
    return teacherList.map((teacher, index) => {
      const start = desired(index)
      for (let step = 0; step < pool; step++) {
        const period = ((start - 1 + step) % pool) + 1
        if (!used.includes(period) && isFree(teacher, period)) {
          used.push(period)
          return period
        }
      }
      return null
    })
  }
  const candidates = periodPermutations(count, pool)
    .map(perm => ({ perm, distance: perm.reduce((total, period, index) => total + Math.abs(period - base[index]), 0) }))
    .sort((a, b) => a.distance - b.distance)
  for (const candidate of candidates) {
    if (candidate.perm.every((period, index) => isFree(teacherList[index], period))) return candidate.perm
  }
  return teacherList.map(() => null)
}

const AREA_RULES = [
  { area: 'English', test: /english|\beng\b/i },
  { area: 'Mathematics', test: /math/i },
  { area: 'Science', test: /science|\bsci\b|stem|physics|chemistry|biology/i },
  { area: 'Filipino', test: /filipino|komunikasyon|pagbasa/i },
  { area: 'Araling Panlipunan', test: /araling|\bap\b|ucsp|social/i },
  { area: 'Edukasyon sa Pagpapakatao', test: /\besp\b|edukasyon|pagpapakatao|values/i },
  { area: 'Technology and Livelihood Education', test: /\btle\b|livelihood|techpro|industrial/i },
  { area: 'MAPEH', test: /mapeh|\bmusic\b|\barts\b|physical|health|\bpe\b/i },
  { area: 'Homeroom Guidance', test: /\bhgp\b|homeroom|guidance/i },
  { area: 'Research', test: /research|practical/i }
]

function parseTimeToMinutes(value) {
  const match = String(value || '').trim().match(/^(\d{1,2}):(\d{2})\s*(AM|PM)?$/i)
  if (!match) return null
  const minutes = Number(match[2])
  if (minutes > 59) return null
  if (!match[3]) {
    const hours24 = Number(match[1])
    if (hours24 > 23) return null
    return hours24 * 60 + minutes
  }
  const hours = Number(match[1])
  if (hours < 1 || hours > 12) return null
  let total = (hours % 12) * 60 + minutes
  if (/pm/i.test(match[3])) total += 12 * 60
  return total
}

function formatMinutes(total) {
  const normalized = ((total % 1440) + 1440) % 1440
  const hours24 = Math.floor(normalized / 60)
  const minutes = normalized % 60
  const suffix = hours24 >= 12 ? 'PM' : 'AM'
  const hours12 = hours24 % 12 === 0 ? 12 : hours24 % 12
  return hours12 + ':' + String(minutes).padStart(2, '0') + ' ' + suffix
}

function buildBellSchedule(startTime) {
  const parsed = parseTimeToMinutes(startTime)
  const origin = parsed == null ? 7 * 60 : parsed
  return [
    { period: 1, offset: 0, minutes: 60 },
    { period: 2, offset: 60, minutes: 60 },
    { period: 3, offset: 120, minutes: 60 },
    { break: true, label: 'Morning Break', offset: 180, minutes: 20 },
    { period: 4, offset: 200, minutes: 60 },
    { period: 5, offset: 260, minutes: 60 },
    { break: true, label: 'Lunch Break', offset: 320, minutes: 40 },
    { period: 6, offset: 360, minutes: 60 },
    { period: 7, offset: 420, minutes: 60 },
    { break: true, label: 'Afternoon Break', offset: 480, minutes: 15 },
    { period: 8, offset: 495, minutes: 60, openTime: true }
  ].map(row => {
    const start = origin + row.offset
    return {
      period: row.period == null ? null : row.period,
      label: row.break ? row.label : null,
      break: Boolean(row.break),
      openTime: Boolean(row.openTime),
      start: formatMinutes(start),
      end: formatMinutes(start + row.minutes),
      minutes: row.minutes
    }
  })
}

function subjectAreaName(subject) {
  const text = String((subject && (subject.name + ' ' + subject.code)) || '')
  const rule = AREA_RULES.find(item => item.test.test(text))
  return rule ? rule.area : text
}

function areaMatches(teacherArea, subjectArea) {
  const teacher = String(teacherArea || '').toLowerCase().trim()
  const subject = String(subjectArea || '').toLowerCase().trim()
  if (!teacher || !subject) return false
  if (teacher === subject || teacher.includes(subject) || subject.includes(teacher)) return true
  const rule = AREA_RULES.find(item => item.area.toLowerCase() === subject)
  return Boolean(rule && rule.test.test(teacher))
}

/** Random token, still used to label changes and ids. */
function randomToken(bytes) {
  const buffer = crypto.getRandomValues(new Uint8Array(bytes || 32))
  let binary = ''
  for (const byte of buffer) binary += String.fromCharCode(byte)
  return btoa(binary).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '')
}

async function ensureArchiveTable(env) {
  await env.DB.prepare(
    'CREATE TABLE IF NOT EXISTS workspace_archive (id INTEGER PRIMARY KEY AUTOINCREMENT, label TEXT, summary TEXT, created_at TEXT NOT NULL, snapshot TEXT NOT NULL)'
  ).run()
}

async function ensureMembersTable(env) {
  await env.DB.prepare(
    'CREATE TABLE IF NOT EXISTS members (sub TEXT PRIMARY KEY, name TEXT, email TEXT, picture TEXT, role TEXT NOT NULL, teacher_id TEXT, school_id TEXT NOT NULL DEFAULT "general", created_at TEXT NOT NULL, last_seen_at TEXT NOT NULL)'
  ).run()
  // Migrate existing rows: set school_id = "general" if null
  await env.DB.prepare('UPDATE members SET school_id = "general" WHERE school_id IS NULL').run()
}

/** Returns the saved record for one member, or null when it is missing. */
async function memberRecord(env, sub) {
  if (!env || !env.DB || !sub) return null
  try {
    await ensureMembersTable(env)
    return await env.DB.prepare('SELECT sub, name, email, role, teacher_id, school_id FROM members WHERE sub = ?').bind(sub).first()
  } catch (error) {
    console.error('Member lookup failed:', error.message)
    return null
  }
}

async function listMembers(env) {
  try {
    await ensureMembersTable(env)
    const rows = await env.DB.prepare(
      'SELECT sub, name, email, role, teacher_id, created_at, last_seen_at FROM members ORDER BY created_at ASC'
    ).all()
    return (rows && rows.results ? rows.results : []).map(row => ({
      sub: row.sub,
      name: row.name,
      email: row.email,
      role: row.role,
      teacherId: row.teacher_id,
      createdAt: row.created_at,
      lastSeenAt: row.last_seen_at
    }))
  } catch (error) {
    console.error('Member list failed:', error.message)
    return []
  }
}

function repairTeacherGroups(source, workingTerm) {
  const schedules = Array.isArray(source && source.schedules) ? source.schedules : []
  const working = schedules.filter(item => item && String(item.term) === String(workingTerm))
  const repairedChanges = []
  const moves = []
  let repaired = 0

  const DAY_ORDER = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday']
  const daySet = new Set()
  working.forEach(sched => {
    if (sched && sched.days && typeof sched.days === 'object') {
      Object.keys(sched.days).forEach(day => daySet.add(day))
    }
  })
  const days = [...daySet].sort((a, b) => {
    const ia = DAY_ORDER.indexOf(a)
    const ib = DAY_ORDER.indexOf(b)
    const va = ia === -1 ? 99 : ia
    const vb = ib === -1 ? 99 : ib
    if (va !== vb) return va - vb
    return String(a).localeCompare(String(b))
  })
  if (!days.length) {
    days.push('Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday')
  }

  let maxPeriod = 1
  working.forEach(sched => {
    days.forEach(day => {
      const list = sched && sched.days && Array.isArray(sched.days[day]) ? sched.days[day] : []
      list.forEach(entry => {
        const period = Number(entry && entry.period)
        if (!Number.isNaN(period) && period > maxPeriod) maxPeriod = period
      })
    })
  })
  const periodLimit = Math.max(maxPeriod + 3, 8)

  working.forEach(sched => {
    if (!sched.days || typeof sched.days !== 'object') sched.days = {}
    days.forEach(day => {
      if (!Array.isArray(sched.days[day])) sched.days[day] = sched.days[day] ? [sched.days[day]] : []
    })
    const subjectPositions = new Map()
    days.forEach(day => {
      const list = Array.isArray(sched.days[day]) ? sched.days[day] : []
      list.forEach((entry, index) => {
        if (!entry || !entry.subjectId) return
        if (!subjectPositions.has(entry.subjectId)) subjectPositions.set(entry.subjectId, [])
        subjectPositions.get(entry.subjectId).push({ day, index })
      })
    })
    for (const [subjectId, positions] of subjectPositions) {
      positions.sort((a, b) => {
        const da = days.indexOf(a.day)
        const db = days.indexOf(b.day)
        if (da !== db) return da - db
        return a.index - b.index
      })
      const teacherIds = positions
        .map(pos => sched.days[pos.day][pos.index] && sched.days[pos.day][pos.index].teacherId)
        .filter(Boolean)
      const distinct = new Set(teacherIds)
      if (distinct.size > 1) {
        repaired += 1
        repairedChanges.push('Unified teacher for subject ' + subjectId + ' in section ' + (sched.sectionId || ''))
        const target = teacherIds.length ? teacherIds[0] : null
        if (target) {
          positions.forEach(pos => {
            if (sched.days[pos.day][pos.index]) sched.days[pos.day][pos.index].teacherId = target
          })
        }
      }
    }
  })

  const schedOrder = new Map(working.map((sched, index) => [sched, index]))
  const allEntries = []
  working.forEach(sched => {
    days.forEach(day => {
      const list = Array.isArray(sched.days[day]) ? sched.days[day] : []
      list.forEach((entry, index) => {
        if (entry && entry.teacherId) allEntries.push({ sched, day, index, entry })
      })
    })
  })

  const slotMap = new Map()
  allEntries.forEach(loc => {
    const key = loc.entry.teacherId + '|' + loc.day + '|' + loc.entry.period
    if (!slotMap.has(key)) slotMap.set(key, [])
    slotMap.get(key).push(loc)
  })

  const toMove = []
  for (const locs of slotMap.values()) {
    if (locs.length <= 1) continue
    const sorted = locs.slice().sort((a, b) => schedOrder.get(a.sched) - schedOrder.get(b.sched))
    for (let i = 1; i < sorted.length; i++) toMove.push(sorted[i])
  }

  toMove.forEach(loc => {
    const sched = loc.sched
    const entry = loc.entry
    const fromDay = loc.day
    const fromPeriod = entry.period
    const list = Array.isArray(sched.days[fromDay]) ? sched.days[fromDay] : []
    const idx = list.indexOf(entry)
    if (idx !== -1) list.splice(idx, 1)

    let moved = false
    outer: for (const day of days) {
      for (let p = 1; p <= periodLimit; p++) {
        const targetList = Array.isArray(sched.days[day]) ? sched.days[day] : (sched.days[day] = [])
        if (targetList.some(item => item && item.period === p)) continue
        let teacherBusy = false
        working.forEach(other => {
          const otherList = other && other.days && Array.isArray(other.days[day]) ? other.days[day] : []
          if (otherList.some(item => item && item.teacherId === entry.teacherId && item.period === p)) teacherBusy = true
        })
        if (teacherBusy) continue
        entry.period = p
        targetList.push(entry)
        moves.push({ from: { day: fromDay, period: fromPeriod }, to: { day, period: p } })
        moved = true
        break outer
      }
    }

    if (!moved) {
      const originalList = Array.isArray(sched.days[fromDay]) ? sched.days[fromDay] : (sched.days[fromDay] = [])
      entry.period = fromPeriod
      originalList.push(entry)
    }
  })

  return { repaired, changes: repairedChanges, moves }
}


export default app
export { app, dataStore, repairTeacherGroups }
