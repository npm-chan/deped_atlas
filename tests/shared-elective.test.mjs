import test from 'node:test'
import assert from 'node:assert/strict'
import { app, dataStore } from '../dist/worker.js'

const teacher = (id, name, area) => ({
  id,
  name,
  learningArea: area,
  specializations: [area],
  gradeLevels: [11],
  sectionIds: [],
  weeklyHours: 40,
  department: 'SHS'
})

const subject = (id, code, name, type, meetings) => ({
  id,
  code,
  name,
  type,
  gradeLevel: 11,
  schoolLevel: 'SHS',
  program: 'Regular',
  term: '1st',
  weeklyMeetings: meetings,
  isFridayOnly: false,
  isHGP: false
})

const section = (id, name) => ({
  id,
  name,
  grade: 11,
  schoolLevel: 'SHS',
  program: 'Regular',
  room: 'Room ' + name,
  shift: 'Morning',
  electiveCodes: ['CSS-11']
})

// Seed a small Grade 11 workspace: four core subjects and one elective that
// both sections picked. The generator runs for real.
const seed = () => {
  dataStore.subjects = [
    subject('s-math', 'MATH-11', 'General Mathematics', 'Core', 4),
    subject('s-eng', 'ENG-11', 'English', 'Core', 4),
    subject('s-sci', 'SCI-11', 'General Science', 'Core', 4),
    subject('s-fil', 'FIL-11', 'Filipino', 'Core', 4),
    subject('s-css', 'CSS-11', 'Computer System Servicing', 'Elective', 2)
  ]
  dataStore.teachers = [
    teacher('t-math', 'Math Teacher', 'Mathematics'),
    teacher('t-eng', 'English Teacher', 'English'),
    teacher('t-sci', 'Science Teacher', 'Science'),
    teacher('t-fil', 'Filipino Teacher', 'Filipino'),
    teacher('t-ict', 'ICT Teacher', 'ICT')
  ]
  dataStore.sections = [section('sec-a', 'A'), section('sec-b', 'B')]
  dataStore.learningAreas = []
  dataStore.assignments = []
  dataStore.schedules = []
  dataStore.scheduleIssues = []
  dataStore.meta = { importedAt: null, fileName: null, schoolYear: '2026-2027', term: '1st', source: 'test' }
}

const generate = async () => {
  const request = new Request('https://atlas.test/api/schedule/generate', {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ gradeLevel: 11, workingTerm: '1st' })
  })
  const response = await app.fetch(request, {})
  return { status: response.status, body: await response.json() }
}

const entriesOf = record => record.days.flatMap(day =>
  day.periods
    .filter(item => item.subject && item.subject.id)
    .map(item => ({ ...item, day: day.day })))

const teacherClashes = records => {
  const slots = new Map()
  for (const record of records) {
    for (const entry of entriesOf(record)) {
      const teacherId = entry.subject.teacherId
      if (!teacherId) continue
      const key = teacherId + '|' + entry.day + '|' + entry.period
      if (!slots.has(key)) slots.set(key, new Set())
      slots.get(key).add(record.section.id)
    }
  }
  return [...slots.values()].filter(sections => sections.size > 1).length
}

test('two sections with the same elective code both get the subject, without a teacher clash', async () => {
  seed()
  const { status, body } = await generate()
  assert.equal(status, 200)
  assert.equal(body.success, true)

  const records = body.sectionSchedules
  assert.equal(records.length, 2)

  for (const record of records) {
    const css = entriesOf(record).filter(entry => String(entry.subject.code).toUpperCase() === 'CSS-11')
    assert.equal(css.length, 2, record.section.name + ' gets both CSS-11 meetings')
  }

  const clashes = teacherClashes(records)
  assert.equal(clashes, 0, 'no teacher is in two sections at the same day and period')
})

test('a section without the elective code does not get the elective', async () => {
  seed()
  dataStore.sections = [section('sec-a', 'A'), { ...section('sec-b', 'B'), electiveCodes: [] }]
  const { status, body } = await generate()
  assert.equal(status, 200)

  const byName = new Map(body.sectionSchedules.map(record => [record.section.name, record]))
  const css = name => entriesOf(byName.get(name))
    .filter(entry => String(entry.subject.code).toUpperCase() === 'CSS-11').length

  assert.equal(css('A'), 2)
  assert.equal(css('B'), 0)
  assert.equal(teacherClashes(body.sectionSchedules), 0)
})
