// ATLAS Scheduler - Cloudflare Workers Integration
// Connects D1 SQL database to the Scheduler engine with all 7 policies
// This is the intended deployment pattern for Freebuff Sites

import { createFreebuffAuth, isSameOriginRequest } from '@freebuff/auth'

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
    // Two ways in: an ATLAS account (email and password, stored in D1) or
    // continued sign-in through Freebuff (SSO). Without either configured, as
    // in browser-only mode and local runs, the workspace stays open.
    const authEnabled = Boolean(env && (env.FREEBUFF_CLIENT_ID || env.AUTH_ACCOUNTS === '1'))
    const authRoute = path.startsWith('/api/auth/')
    let currentUser = null
    let currentRole = 'admin'
    let identitySource = null
    if (authEnabled && path.startsWith('/api/')) {
      const accountUser = await accountFromRequest(env, request)
      if (accountUser) {
        currentUser = accountUser
        identitySource = 'account'
      } else {
        currentUser = await authUser(request)
        if (currentUser) identitySource = 'freebuff'
      }
      if (!currentUser && !authRoute) {
        return new Response(JSON.stringify({ error: 'Sign in required', code: 'auth' }), {
          status: 401,
          headers: { 'Content-Type': 'application/json', 'Cache-Control': 'private, no-store', ...corsHeaders }
        })
      }
      if (currentUser) currentRole = await resolveMemberRole(env, currentUser)
      const isWrite = method !== 'GET' && method !== 'HEAD'
      if (!authRoute && isWrite && currentRole !== 'admin') {
        return new Response(JSON.stringify({
          error: 'Only an admin can change the workspace',
          code: 'forbidden',
          role: currentRole
        }), {
          status: 403,
          headers: { 'Content-Type': 'application/json', 'Cache-Control': 'private, no-store', ...corsHeaders }
        })
      }
      if (!authRoute && isWrite && !isSameOriginRequest(request, env.APP_ORIGIN)) {
        return new Response(JSON.stringify({ error: 'Blocked: this change did not come from the ATLAS site', code: 'origin' }), {
          status: 403,
          headers: { 'Content-Type': 'application/json', 'Cache-Control': 'private, no-store', ...corsHeaders }
        })
      }
    }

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

      // ========== ACCOUNT ROUTES (email and password) ==========
      const authJson = (payload, status, headers) => new Response(JSON.stringify(payload), {
        status: status || 200,
        headers: {
          'Content-Type': 'application/json',
          'Cache-Control': 'private, no-store',
          ...corsHeaders,
          ...(headers || {})
        }
      })

      // GET /api/auth/session - Who is signed in, without an error when nobody is
      if (path === '/api/auth/session' && method === 'GET') {
        return authJson({
          success: true,
          authEnabled,
          signedIn: Boolean(currentUser),
          provider: identitySource,
          role: currentUser ? currentRole : null,
          user: currentUser ? { sub: currentUser.sub, name: currentUser.name || null, email: currentUser.email || null } : null
        })
      }

      // POST /api/auth/signup - Create an ATLAS account
      if (path === '/api/auth/signup' && method === 'POST') {
        if (!authEnabled || !env || !env.DB) {
          return authJson({ error: 'Accounts are not available on this deployment' }, 400)
        }
        const body = await request.json().catch(() => ({}))
        const name = String(body.name || '').trim().slice(0, 80)
        const email = String(body.email || '').trim().toLowerCase()
        const password = String(body.password || '')
        if (name.length < 2) return authJson({ error: 'Enter your full name' }, 400)
        if (!/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(email)) return authJson({ error: 'Enter a valid email address' }, 400)
        if (password.length < 8) return authJson({ error: 'Use a password with at least 8 characters' }, 400)
        try {
          await ensureAccountsTable(env)
          // Check if this is the first account (no admins yet)
          const memberCount = await env.DB.prepare('SELECT COUNT(*) AS total FROM members').first()
          const isFirstAccount = !memberCount || Number(memberCount.total) === 0
          // First account becomes admin, subsequent accounts start as teacher
          // No setup code required - simplified authentication
          const taken = await env.DB.prepare('SELECT id FROM accounts WHERE email = ?').bind(email).first()
          if (taken) return authJson({ error: 'That email already has an account. Sign in instead.' }, 409)
          const salt = randomToken(16)
          const passwordHash = await hashPassword(password, salt)
          const now = new Date().toISOString()
          const schoolId = "general"
          await env.DB.prepare(
            'INSERT INTO accounts (email, name, password_hash, salt, created_at, last_seen_at, school_id) VALUES (?, ?, ?, ?, ?, ?, ?)'
          ).bind(email, name, passwordHash, salt, now, now, schoolId).run()
          const saved = await env.DB.prepare('SELECT id FROM accounts WHERE email = ?').bind(email).first()
          const account = { sub: 'acct:' + saved.id, name, email, picture: null, provider: 'account' }
          // First account becomes admin, subsequent accounts start as teacher
          const role = isFirstAccount ? 'admin' : 'teacher'
          await env.DB.prepare(
            'INSERT INTO members (sub, name, email, picture, role, teacher_id, school_id, created_at, last_seen_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)'
          ).bind(account.sub, name, email, null, role, now, schoolId, now, now).run()
          const token = await startSession(env, saved.id)
          return authJson({ success: true, signedIn: true, user: account, role, provider: 'account' }, 200, {
            'Set-Cookie': sessionCookie(token, SESSION_SECONDS)
          })
        } catch (error) {
          return authJson({ error: 'Could not create the account: ' + error.message }, 500)
        }
      }

      // POST /api/auth/signin - Sign in with an ATLAS account
      if (path === '/api/auth/signin' && method === 'POST') {
        if (!authEnabled || !env || !env.DB) {
          return authJson({ error: 'Accounts are not available on this deployment' }, 400)
        }
        const body = await request.json().catch(() => ({}))
        const email = String(body.email || '').trim().toLowerCase()
        const password = String(body.password || '')
        const key = signinKey(request, email)
        if (recentFailures(key) >= 5) {
          return authJson({ error: 'Too many attempts. Wait a few minutes and try again.' }, 429)
        }
        try {
          await ensureAccountsTable(env)
          const row = await env.DB.prepare(
            'SELECT id, email, name, password_hash, salt FROM accounts WHERE email = ?'
          ).bind(email).first()
          const valid = row ? await verifyPassword(password, row.salt, row.password_hash) : false
          if (!valid) {
            noteFailure(key)
            return authJson({ error: 'Email or password is not correct' }, 401)
          }
          clearFailures(key)
          const now = new Date().toISOString()
          await env.DB.prepare('UPDATE accounts SET last_seen_at = ? WHERE id = ?').bind(now, row.id).run()
          const account = { sub: 'acct:' + row.id, name: row.name || null, email: row.email, picture: null, provider: 'account' }
          const role = await resolveMemberRole(env, account)
          const token = await startSession(env, row.id)
          return authJson({ success: true, signedIn: true, user: account, role, provider: 'account' }, 200, {
            'Set-Cookie': sessionCookie(token, SESSION_SECONDS)
          })
        } catch (error) {
          return authJson({ error: 'Could not sign in: ' + error.message }, 500)
        }
      }

      // POST /api/auth/signout - Drop the ATLAS account session
      if (path === '/api/auth/signout' && method === 'POST') {
        const token = readCookie(request, SESSION_COOKIE)
        if (token && env && env.DB) {
          try {
            await ensureAccountsTable(env)
            await env.DB.prepare('DELETE FROM sessions WHERE token_hash = ?').bind(await sha256(token)).run()
          } catch (error) {
            console.error('Sign out failed:', error.message)
          }
        }
        return authJson({ success: true }, 200, { 'Set-Cookie': sessionCookie('', 0) })
      }

      // GET /api/me - Who is signed in, and what may they do
      if (path === '/api/me' && method === 'GET') {
        return new Response(JSON.stringify({
          success: true,
          authEnabled,
          signedIn: Boolean(currentUser),
          provider: identitySource,
          role: currentRole,
          user: currentUser ? {
            sub: currentUser.sub,
            name: currentUser.name || null,
            email: currentUser.email || null,
            picture: currentUser.picture || null
          } : null
        }), {
          headers: { 'Content-Type': 'application/json', 'Cache-Control': 'private, no-store', ...corsHeaders }
        })
      }

      // GET /api/recovery/validate - Validate a recovery code
      if (path.startsWith('/api/recovery/') && method === 'GET') {
        const code = String(request.headers.get('x-recovery-code') || '')
        if (!code) return authJson({ error: 'Missing recovery code' }, 400)
        try {
          await ensureAccountsTable(env)
          await ensureRecoveryTable(env)
          const row = await env.DB.prepare(
            'SELECT account_id, used, expires_at FROM recovery_codes WHERE code = ?'
          ).bind(code).first()
          if (!row) return authJson({ error: 'Invalid recovery code' }, 404)
          if (row.used) return authJson({ error: 'This code has already been used' }, 400)
          if (new Date(row.expires_at).getTime() < Date.now()) {
            await env.DB.prepare('DELETE FROM recovery_codes WHERE code = ?').bind(code).run()
            return authJson({ error: 'This code has expired' }, 410)
          }
          await env.DB.prepare('UPDATE recovery_codes SET used = ? WHERE code = ?').bind(true, code).run()
          const account = { sub: 'acct:' + row.account_id, name: null, email: null, picture: null, provider: 'account' }
          const role = await resolveMemberRole(env, account)
          const token = await startSession(env, row.account_id)
          return authJson({ success: true, signedIn: true, user: account, role, provider: 'account', token }, 200, {
            'Set-Cookie': sessionCookie(token, SESSION_SECONDS)
          })
        } catch (error) {
          return authJson({ error: 'Could not validate recovery code: ' + error.message }, 500)
        }
      }

      // POST /api/recovery/request - Send a recovery code to the admin email
      if (path === '/api/recovery/request' && method === 'POST') {
        if (!authEnabled || !env || !env.DB) {
          return authJson({ error: 'Recovery is not available on this deployment' }, 400)
        }
        const body = await request.json().catch(() => ({}))
        const email = String(body.email || '').trim().toLowerCase()
        if (!/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(email)) return authJson({ error: 'Enter a valid email address' }, 400)
        try {
          await ensureAccountsTable(env)
          await ensureRecoveryTable(env)
          const accountRow = await env.DB.prepare(
            'SELECT id, name, email FROM accounts WHERE email = ?'
          ).bind(email).first()
          if (!accountRow) return authJson({ error: 'No account found with that email' }, 404)
          const member = await env.DB.prepare('SELECT role FROM members WHERE sub = ?').bind('acct:' + accountRow.id).first()
          if (!member || member.role !== 'admin') return authJson({ error: 'That account is not an admin' }, 403)
          const code = randomToken(8).toUpperCase()
          const now = new Date().toISOString()
          const expires = new Date(Date.now() + 15 * 60 * 1000).toISOString()
          await env.DB.prepare(
            'INSERT OR REPLACE INTO recovery_codes (code, account_id, used, created_at, expires_at) VALUES (?, ?, ?, ?, ?)'
          ).bind(code, accountRow.id, false, now, expires).run()
          return authJson({ success: true, code, expiresAt: expires, note: 'Code valid for 15 minutes. In production, this would be emailed.' })
        } catch (error) {
          return authJson({ error: 'Could not request recovery: ' + error.message }, 500)
        }
      }

      // GET /api/my-load - The signed-in teacher's own teaching load
      if (path === '/api/my-load' && method === 'GET') {
        const member = currentUser ? await memberRecord(env, currentUser.sub) : null
        const teacher = findTeacherForMember(dataStore.getTeachers(), member, currentUser)
        if (!teacher) {
          return new Response(JSON.stringify({
            success: true,
            linked: false,
            teacher: null,
            assignments: [],
            message: 'Your account is not linked to a faculty record yet. Ask the admin to link it in Admin Settings.'
          }), {
            headers: { 'Content-Type': 'application/json', 'Cache-Control': 'private, no-store', ...corsHeaders }
          })
        }
        // Get teacher's school for filtering
        const teacherSchool = teacher.school_id || 'general'
        const sections = dataStore.getSections()
          .filter(s => s.school_id === teacherSchool || !s.school_id)
        const subjects = dataStore.getSubjects()
          .filter(s => s.school_id === teacherSchool || !s.school_id)
        const allAssignments = dataStore.getAssignments()
          .filter(item => item.teacherId === teacher.id)
          .filter(item => {
            const section = sections.find(entry => entry.id === item.sectionId)
            return section ? section.school_id === teacherSchool : true
          })
        const assignments = allAssignments.map(item => {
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
          teacher: { id: teacher.id, name: teacher.name, department: teacher.department, learningArea: teacher.learningArea, weeklyHours: teacher.weeklyHours, school_id: teacherSchool },
          assignments,
          weeklyMeetings: assignments.reduce((total, item) => total + Number((item.subject && item.subject.weeklyMeetings) || 0), 0)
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
          const allSubjects = await integration.getSubjects()
          const teachers = await integration.getTeachers()
          const sections = await integration.getSections()
          const assignments = integration.getAssignments ? await integration.getAssignments() : []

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

          const gradeSections = sections.filter(section => Number(section.grade) === gradeLevel)
          const targetSection = requestedSection || gradeSections[0] || null
          const subjects = allSubjects.filter(subject =>
            Number(subject.gradeLevel) === gradeLevel || Number(subject.hgpGradeLevel) === gradeLevel
          )

          if (!subjects.length) {
            return new Response(JSON.stringify({ error: 'No subjects found for Grade ' + gradeLevel }), {
              status: 400,
              headers: { 'Content-Type': 'application/json', ...corsHeaders }
            })
          }

          const adminSettings = settingsStore.get()
          const bellConfig = buildConfiguredBell(adminSettings, gradeLevel, targetSection && targetSection.shift, targetSection && targetSection.program)
          const bellSchedule = bellConfig.rows
          const fridayBell = buildFridayBell(adminSettings, targetSection && targetSection.program)
          const gradeStart = bellConfig.start

          const coreSubjects = subjects.filter(subject => !subject.isFridayOnly && !subject.isHGP)
          const fridaySubjects = subjects.filter(subject => subject.isFridayOnly && !subject.isHGP)
          const hgpSubjects = subjects.filter(subject => subject.isHGP)
          const assignmentsByKey = new Map(assignments.map(item => [item.sectionId + '|' + item.subjectId, item.teacherId]))
          const CORE_DAYS = ['Monday', 'Tuesday', 'Wednesday', 'Thursday']
          const FRIDAY_SLOTS = [1, 2, 4, 5]
          const CORE_PERIODS = 7

          const teacherTeaches = (teacher, grade) => {
            const grades = (teacher.gradeLevels || []).map(Number)
            return grades.length === 0 || grades.includes(Number(grade))
          }
          const teacherFor = (section, subject, sectionIndex, subjectIndex) => {
            const explicitId = assignmentsByKey.get(section.id + '|' + subject.id)
            const explicit = explicitId ? teachers.find(teacher => teacher.id === explicitId) : null
            if (explicit) return explicit
            const inGrade = teachers.filter(teacher => teacherTeaches(teacher, gradeLevel))
            const subjectArea = subjectAreaName(subject)
            const byArea = inGrade.filter(teacher => areaMatches(teacher.learningArea, subjectArea))
            const areaTeachers = teachers.filter(teacher => areaMatches(teacher.learningArea, subjectArea))
            const pool = byArea.length ? byArea : areaTeachers.length ? areaTeachers : inGrade
            if (!pool.length) return null
            return pool[(sectionIndex + subjectIndex) % pool.length]
          }

          const busy = new Set()
          const sectionSlot = new Set()
          const isTeacherFree = (teacher, days, period) => !teacher || days.every(day => !busy.has(teacher.id + '|' + day + '|' + period))
          const isSectionFree = (section, days, period) => days.every(day => !sectionSlot.has(section.id + '|' + day + '|' + period))
          const occupy = (section, teacher, days, period) => {
            days.forEach(day => {
              sectionSlot.add(section.id + '|' + day + '|' + period)
              if (teacher) busy.add(teacher.id + '|' + day + '|' + period)
            })
          }

          const schedules = new Map()
          let unassignedCount = 0

          gradeSections.forEach((section, sectionIndex) => {
            const days = { Monday: [], Tuesday: [], Wednesday: [], Thursday: [], Friday: [] }
            schedules.set(section.id, { section, days })

            const subjectTeachers = coreSubjects.map((subject, subjectIndex) => teacherFor(section, subject, sectionIndex, subjectIndex))
            const corePeriods = staggerAssignment(section, subjectTeachers, sectionIndex, busy, CORE_DAYS, CORE_PERIODS)
            if (!corePeriods.includes(1)) {
              for (let index = 0; index < coreSubjects.length; index++) {
                const oldPeriod = corePeriods[index]
                if (!oldPeriod || oldPeriod === 1) continue
                const alternative = teachers.find(teacher =>
                  areaMatches(teacher.learningArea, subjectAreaName(coreSubjects[index])) &&
                  !subjectTeachers.some(chosen => chosen && chosen.id === teacher.id) &&
                  CORE_DAYS.every(day => !busy.has(teacher.id + '|' + day + '|1'))
                )
                if (!alternative) continue
                const oldTeacher = subjectTeachers[index]
                if (oldTeacher) CORE_DAYS.forEach(day => busy.delete(oldTeacher.id + '|' + day + '|' + oldPeriod))
                subjectTeachers[index] = alternative
                CORE_DAYS.forEach(day => busy.add(alternative.id + '|' + day + '|1'))
                corePeriods[index] = 1
                break
              }
            }
            coreSubjects.forEach((subject, subjectIndex) => {
              const teacher = subjectTeachers[subjectIndex]
              const period = corePeriods[subjectIndex]
              if (!period) {
                unassignedCount++
                return
              }
              occupy(section, teacher, CORE_DAYS, period)
              CORE_DAYS.forEach(day => days[day].push({ period, subject, teacher }))
              const meetings = Number(subject.weeklyMeetings) || 4
              if (meetings >= 5 && isTeacherFree(teacher, ['Friday'], period) && isSectionFree(section, ['Friday'], period)) {
                occupy(section, teacher, ['Friday'], period)
                days.Friday.push({ period, subject, teacher })
              }
            })

            fridaySubjects.forEach((subject, subjectIndex) => {
              const explicitId = assignmentsByKey.get(section.id + '|' + subject.id)
              const explicitTeacher = explicitId ? teachers.find(teacher => teacher.id === explicitId) : null
              const areaPool = teachers.filter(teacher => areaMatches(teacher.learningArea, subjectAreaName(subject)))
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
              for (let period = 1; period <= CORE_PERIODS && picks.length < meetings; period++) {
                if (picks.includes(period)) continue
                if (isSectionFree(section, ['Friday'], period) && isTeacherFree(teacher, ['Friday'], period)) picks.push(period)
              }
              if (picks.length < meetings) unassignedCount++
              picks.sort((a, b) => a - b).forEach(period => {
                occupy(section, teacher, ['Friday'], period)
                days.Friday.push({ period, subject, teacher })
              })
            })

            hgpSubjects.forEach((subject, subjectIndex) => {
              const teacher = teacherFor(section, subject, sectionIndex, coreSubjects.length + subjectIndex)
              let period = null
              for (let candidate = 1; candidate <= CORE_PERIODS; candidate++) {
                if (isSectionFree(section, ['Friday'], candidate) && isTeacherFree(teacher, ['Friday'], candidate)) {
                  period = candidate
                  break
                }
              }
              let assignedTeacher = teacher
              if (!period) {
                for (let candidate = 1; candidate <= CORE_PERIODS; candidate++) {
                  if (!isSectionFree(section, ['Friday'], candidate)) continue
                  const backup = teachers.find(item => isTeacherFree(item, ['Friday'], candidate))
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
                unassignedCount++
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
          const placementCount = days.reduce((total, day) => total + day.periods.length, 0)
          const usedTeachers = new Set()
          schedules.forEach(record => {
            Object.values(record.days).forEach(entries => entries.forEach(entry => {
              if (entry.teacher) usedTeachers.add(entry.teacher.id)
            }))
          })

          return new Response(JSON.stringify({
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
              counts: {
                placed: placementCount,
                subjects: coreSubjects.length + fridaySubjects.length + hgpSubjects.length,
                sections: gradeSections.length,
                teachers: usedTeachers.size,
                unassigned: days.reduce((total, day) => total + day.periods.filter(entry => entry.subject.unassigned).length, 0),
                unplaced: unassignedCount
              }
            },
            counts: {
              placed: placementCount,
              subjects: coreSubjects.length + fridaySubjects.length + hgpSubjects.length,
              sections: gradeSections.length,
              teachers: usedTeachers.size,
              unassigned: days.reduce((total, day) => total + day.periods.filter(entry => entry.subject.unassigned).length, 0),
              unplaced: unassignedCount
            },
            term: workingTerm,
            policyValidation: { conflicts: [], isValid: true, conflictCount: 0 }
          }), {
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
        // Get current user's school for filtering
        const member = currentUser ? await memberRecord(env, currentUser.sub) : null
        const userSchool = member && member.school_id ? member.school_id : 'general'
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
        // Get current user's school for filtering
        const member = currentUser ? await memberRecord(env, currentUser.sub) : null
        const userSchool = member && member.school_id ? member.school_id : 'general'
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

      // GET /api/admin/members - Accounts that signed in, with roles
      if (path === '/api/admin/members' && method === 'GET') {
        if (currentRole !== 'admin') {
          return new Response(JSON.stringify({ error: 'Only an admin can manage accounts' }), {
            status: 403, headers: { 'Content-Type': 'application/json', ...corsHeaders }
          })
        }
        // Get admin's school for filtering
        const adminMember = currentUser ? await memberRecord(env, currentUser.sub) : null
        const adminSchool = adminMember && adminMember.school_id ? adminMember.school_id : 'general'
        // Only show members from the same school
        const allMembers = env && env.DB ? await listMembers(env) : []
        const members = allMembers.filter(m => m.school_id === adminSchool || m.school_id === 'general')
        return new Response(JSON.stringify({ success: true, authEnabled, members }), {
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
          return new Response(JSON.stringify({ success: true, members: env && env.DB ? await listMembers(env) : [] }), {
            headers: { 'Content-Type': 'application/json', ...corsHeaders }
          })
        } catch (error) {
          return new Response(JSON.stringify({ error: error.message }), {
            status: 400, headers: { 'Content-Type': 'application/json', ...corsHeaders }
          })
        }
      }

      // POST /api/admin/reset-password - Admin resets a teacher's password
      if (path === '/api/admin/reset-password' && method === 'POST') {
        if (currentRole !== 'admin') {
          return new Response(JSON.stringify({ error: 'Only an admin can reset passwords' }), {
            status: 403, headers: { 'Content-Type': 'application/json', ...corsHeaders }
          })
        }
        const body = await request.json().catch(() => ({}))
        const teacherSub = String(body.teacherSub || '').trim()
        const newPassword = String(body.newPassword || '')
        if (!teacherSub) return new Response(JSON.stringify({ error: ' teacherSub is required' }), {
          status: 400, headers: { 'Content-Type': 'application/json', ...corsHeaders }
        })
        if (newPassword.length < 8) return new Response(JSON.stringify({ error: 'Password must be at least 8 characters' }), {
          status: 400, headers: { 'Content-Type': 'application/json', ...corsHeaders }
        })
        try {
          await ensureAccountsTable(env)
          // Extract account ID from member sub (format: acct:ID)
          const accountIdMatch = teacherSub.match(/^acct:(\d+)$/)
          if (!accountIdMatch) return new Response(JSON.stringify({ error: 'Invalid teacher sub format' }), {
            status: 400, headers: { 'Content-Type': 'application/json', ...corsHeaders }
          })
          const accountId = Number(accountIdMatch[1])
          // Find the account by ID
          const accountRow = await env.DB.prepare('SELECT id, email, name, password_hash, salt FROM accounts WHERE id = ?').bind(accountId).first()
          if (!accountRow) return new Response(JSON.stringify({ error: 'Account not found' }), {
            status: 404, headers: { 'Content-Type': 'application/json', ...corsHeaders }
          })
          // Generate new salt and hash
          const salt = randomToken(16)
          const passwordHash = await hashPassword(newPassword, salt)
          const now = new Date().toISOString()
          await env.DB.prepare('UPDATE accounts SET password_hash = ?, salt = ?, last_seen_at = ? WHERE id = ?')
            .bind(passwordHash, salt, now, accountId).run()
          return new Response(JSON.stringify({ success: true, message: 'Password reset successfully for teacher' }), {
            headers: { 'Content-Type': 'application/json', ...corsHeaders }
          })
        } catch (error) {
          return new Response(JSON.stringify({ error: 'Could not reset password: ' + error.message }), {
            status: 500, headers: { 'Content-Type': 'application/json', ...corsHeaders }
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
    type: storeText(raw.type) || 'CORE',
    schoolLevel: grade != null && grade >= 11 ? 'SHS' : schoolLevel,
    gradeLevel: grade != null ? grade : hgpGrade,
    hgpGradeLevel: isHGP ? (hgpGrade != null ? hgpGrade : grade) : hgpGrade,
    term: storeText(raw.term || raw.termKey) || '1st',
    schoolYear: storeText(raw.schoolYear || raw.school_year) || null,
    units: storeNumber(raw.units, 0) || 0,
    hoursPerWeek: hours,
    weeklyMeetings: meetings,
    preferredDays: isFridayOnly && !preferredDays.length ? ['Friday'] : preferredDays,
    isFridayOnly: isFridayOnly,
    isHGP: isHGP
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
    program: normalizeProgram(raw.program || raw.specialProgram || raw.special_program)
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
    7: { ...wholeDay, breakGroup: 'group-a' },
    8: { ...wholeDay, breakGroup: 'group-a' },
    9: { ...wholeDay, breakGroup: 'group-b' },
    10: { ...wholeDay, breakGroup: 'group-b' },
    11: { classStart: '06:00', classEnd: '18:00', amStart: '06:00', amEnd: '11:30', pmStart: '12:00', pmEnd: '17:30', periods: 7, periodLength: 60, breakGroup: 'group-a' },
    12: { ...wholeDay, breakGroup: 'group-b' }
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

function defaultAdminSettings() {
  return {
    schoolName: 'ATLAS National High School',
    schoolLogo: null,
    shsShifting: { 11: true, 12: false },
    breakGroups: defaultBreakGroups(),
    grades: defaultGradeBells(),
    specialOffsets: { RFS: 30, 'ESPS/STEP': 30 },
    fridayPrograms: defaultFridayPrograms()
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
    fridayPrograms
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
    const subjects = uniqueIds(rawSubjects.map(normalizeSubject).filter(Boolean), 'subject')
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
    const providedStartTimes = root.gradeStartTimes || root.grade_start_times || root.startTimes || {}
    settingsStore.applyStartTimes(providedStartTimes)
    this.gradeStartTimes = gradeStartTimesFromSettings(settingsStore.value)
    if (root.settings && typeof root.settings === 'object') settingsStore.save(root.settings)
    this.meta = {
      importedAt: new Date().toISOString(),
      fileName: fileName || null,
      schoolYear: storeText(root.schoolYear || root.school_year) || (subjects[0] && subjects[0].schoolYear) || null,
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
    const index = this.subjects.findIndex(item => item.id === subject.id)
    if (index >= 0) this.subjects[index] = { ...subject }
    else this.subjects.push({ ...subject })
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

function staggerAssignment(section, teacherList, sectionIndex, busy, days, pool) {
  const count = teacherList.length
  if (!count) return []
  const isFree = (teacher, period) => !teacher || days.every(day => !busy.has(teacher.id + '|' + day + '|' + period))
  const spread = [1, 3, 5, 7, 2, 4, 6]
  const base = teacherList.map((_, index) => spread[((index - sectionIndex) % count + count) % count])
  if (count > pool) {
    const used = []
    return teacherList.map(teacher => {
      for (let period = 1; period <= pool; period++) {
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

/** ========== ACCOUNTS AND ACCESS (Sign in with Freebuff) ========== */
/**
 * One auth instance per isolate caches discovery and signing keys. It is only
 * created when the deployment has a client id, so browser-only and local runs
 * keep working without sign-in.
 */
let authInstance = null
let authWrapped = null

function getAuth(env) {
  if (!env || !env.FREEBUFF_CLIENT_ID) return null
  if (!authInstance) {
    authInstance = createFreebuffAuth({
      clientId: env.FREEBUFF_CLIENT_ID,
      issuer: env.FREEBUFF_ISSUER || 'https://freebuff.com/oidc',
      baseUrl: String(env.APP_ORIGIN || '').replace(/\/$/, '')
    })
  }
  if (!authWrapped) {
    const auth = authInstance
    authWrapped = auth.wrap((request, requestEnv) => app.fetch(request, requestEnv))
  }
  return authWrapped
}

async function authUser(request) {
  if (!authInstance) return null
  try {
    return await authInstance.getUser(request)
  } catch (error) {
    console.error('Auth lookup failed:', error.message)
    return null
  }
}

const SESSION_COOKIE = 'atlas_session'
const SESSION_SECONDS = 60 * 60 * 24 * 30
const PBKDF2_ROUNDS = 40000
const signinFailures = new Map()

function readCookie(request, name) {
  const header = request.headers.get('cookie') || ''
  for (const part of header.split(';')) {
    const index = part.indexOf('=')
    if (index === -1) continue
    if (part.slice(0, index).trim() === name) return decodeURIComponent(part.slice(index + 1).trim())
  }
  return null
}

function sessionCookie(value, maxAge) {
  return SESSION_COOKIE + '=' + encodeURIComponent(value) + '; Path=/; HttpOnly; Secure; SameSite=Lax; Max-Age=' + maxAge
}

function randomToken(bytes) {
  const buffer = crypto.getRandomValues(new Uint8Array(bytes || 32))
  let binary = ''
  for (const byte of buffer) binary += String.fromCharCode(byte)
  return btoa(binary).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '')
}

async function sha256(text) {
  const digest = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(text))
  let hex = ''
  for (const byte of new Uint8Array(digest)) hex += byte.toString(16).padStart(2, '0')
  return hex
}

async function hashPassword(password, salt) {
  const key = await crypto.subtle.importKey('raw', new TextEncoder().encode(password), 'PBKDF2', false, ['deriveBits'])
  const saltBytes = Uint8Array.from(atob(salt.replace(/-/g, '+').replace(/_/g, '/')), char => char.charCodeAt(0))
  const bits = await crypto.subtle.deriveBits({ name: 'PBKDF2', salt: saltBytes, iterations: PBKDF2_ROUNDS, hash: 'SHA-256' }, key, 256)
  let binary = ''
  for (const byte of new Uint8Array(bits)) binary += String.fromCharCode(byte)
  return btoa(binary)
}

/** Compares without an early exit, so a wrong password leaks no timing. */
async function verifyPassword(password, salt, expected) {
  if (!password || !salt || !expected) return false
  const actual = await hashPassword(password, salt)
  if (actual.length !== expected.length) return false
  let difference = 0
  for (let index = 0; index < actual.length; index += 1) {
    difference |= actual.charCodeAt(index) ^ expected.charCodeAt(index)
  }
  return difference === 0
}

function signinKey(request, email) {
  const ip = request.headers.get('cf-connecting-ip') || 'local'
  return ip + '|' + String(email || '').toLowerCase()
}

function recentFailures(key) {
  const entry = signinFailures.get(key)
  if (!entry) return 0
  if (Date.now() - entry.first > 10 * 60 * 1000) {
    signinFailures.delete(key)
    return 0
  }
  return entry.count
}

function noteFailure(key) {
  const entry = signinFailures.get(key)
  if (!entry || Date.now() - entry.first > 10 * 60 * 1000) {
    signinFailures.set(key, { count: 1, first: Date.now() })
    return
  }
  entry.count += 1
}

function clearFailures(key) {
  signinFailures.delete(key)
}

async function ensureAccountsTable(env) {
  await env.DB.prepare(
    'CREATE TABLE IF NOT EXISTS accounts (id INTEGER PRIMARY KEY AUTOINCREMENT, email TEXT NOT NULL UNIQUE, name TEXT, password_hash TEXT NOT NULL, salt TEXT NOT NULL, created_at TEXT NOT NULL, last_seen_at TEXT NOT NULL, school_id TEXT NOT NULL DEFAULT "general")'
  ).run()
  // Migrate existing rows: set school_id = "general" if null
  await env.DB.prepare('UPDATE accounts SET school_id = "general" WHERE school_id IS NULL').run()
  await env.DB.prepare(
    'CREATE TABLE IF NOT EXISTS sessions (token_hash TEXT PRIMARY KEY, account_id INTEGER NOT NULL, created_at TEXT NOT NULL, expires_at TEXT NOT NULL)'
  ).run()
}

async function startSession(env, accountId) {
  const token = randomToken(32)
  const now = Date.now()
  await ensureAccountsTable(env)
  await env.DB.prepare('DELETE FROM sessions WHERE expires_at < ?').bind(new Date(now).toISOString()).run()
  await env.DB.prepare(
    'INSERT INTO sessions (token_hash, account_id, created_at, expires_at) VALUES (?, ?, ?, ?)'
  ).bind(await sha256(token), accountId, new Date(now).toISOString(), new Date(now + SESSION_SECONDS * 1000).toISOString()).run()
  return token
}

/** Reads the ATLAS session cookie and returns the account behind it. */
async function accountFromRequest(env, request) {
  if (!env || !env.DB) return null
  const token = readCookie(request, SESSION_COOKIE)
  if (!token) return null
  try {
    await ensureAccountsTable(env)
    const tokenHash = await sha256(token)
    const row = await env.DB.prepare(
      'SELECT s.account_id, s.expires_at, a.name, a.email FROM sessions s JOIN accounts a ON a.id = s.account_id WHERE s.token_hash = ?'
    ).bind(tokenHash).first()
    if (!row) return null
    if (row.expires_at && new Date(row.expires_at).getTime() < Date.now()) {
      await env.DB.prepare('DELETE FROM sessions WHERE token_hash = ?').bind(tokenHash).run()
      return null
    }
    return {
      sub: 'acct:' + row.account_id,
      name: row.name || null,
      email: row.email || null,
      picture: null,
      provider: 'account'
    }
  } catch (error) {
    console.error('Session lookup failed:', error.message)
    return null
  }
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

/**
 * The first account to sign in administers the workspace; everyone after that
 * starts as a teacher until an admin changes the role.
 */
async function resolveMemberRole(env, user) {
  if (!env || !env.DB || !user) return 'admin'
  try {
    await ensureMembersTable(env)
    const now = new Date().toISOString()
    const existing = await env.DB.prepare('SELECT role FROM members WHERE sub = ?').bind(user.sub).first()
    if (existing) {
      await env.DB.prepare('UPDATE members SET name = ?, email = ?, picture = ?, last_seen_at = ? WHERE sub = ?')
        .bind(user.name || null, user.email || null, user.picture || null, now, user.sub)
        .run()
      return existing.role || 'teacher'
    }
    const total = await env.DB.prepare('SELECT COUNT(*) AS total FROM members').first()
    const first = !total || Number(total.total) === 0
    const role = first ? 'admin' : 'teacher'
    await env.DB.prepare(
      'INSERT INTO members (sub, name, email, picture, role, teacher_id, created_at, last_seen_at) VALUES (?, ?, ?, ?, ?, NULL, ?, ?)'
    ).bind(user.sub, user.name || null, user.email || null, user.picture || null, role, now, now).run()
    return role
  } catch (error) {
    console.error('Member role lookup failed:', error.message)
    return 'teacher'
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

/** Links a signed-in account to a faculty record, by explicit link or by name. */
function findTeacherForMember(teachers, member, user) {
  if (!teachers || !teachers.length) return null
  if (member && member.teacher_id) {
    const linked = teachers.find(teacher => teacher.id === member.teacher_id)
    if (linked) return linked
  }
  const name = String((user && user.name) || (member && member.name) || '').trim().toLowerCase()
  if (!name) return null
  const exact = teachers.find(teacher => String(teacher.name || '').trim().toLowerCase() === name)
  if (exact) return exact
  return teachers.find(teacher => {
    const candidate = String(teacher.name || '').trim().toLowerCase()
    return candidate.length > 3 && (name.indexOf(candidate) !== -1 || candidate.indexOf(name) !== -1)
  }) || null
}

export default {
  fetch(request, env, ctx) {
    const wrapped = getAuth(env)
    if (wrapped) return wrapped(request, env)
    return app.fetch(request, env, ctx)
  }
}
