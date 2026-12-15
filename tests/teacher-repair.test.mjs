import test from 'node:test'
import assert from 'node:assert/strict'
import { repairTeacherGroups } from '../dist/worker.js'

const teacher = (id, name) => ({ id, name })
const subject = (id, code, name, grade) => ({ id, code, name, grade })
const section = (id, name, grade) => ({ id, name, grade })
const entry = (period, subjectId, teacherId) => ({ period, subjectId, teacherId })

const countEntries = record => Object.values(record.days)
  .reduce((total, list) => total + list.length, 0)

const teachersOf = (record, subjectId) => new Set(Object.values(record.days)
  .flat()
  .filter(item => item.subjectId === subjectId)
  .map(item => item.teacherId)
  .filter(Boolean))

const groupCountBySubject = record => Object.values(record.days)
  .flat()
  .reduce((counts, item) => {
    if (!item.subjectId) return counts
    counts[item.subjectId] = (counts[item.subjectId] || 0) + 1
    return counts
  }, {})

// A teacher must not be in two sections on the same day and period.
const teacherClashes = records => {
  const slots = new Map()
  records.forEach(record => Object.entries(record.days).forEach(([day, list]) => list.forEach(item => {
    if (!item.teacherId) return
    const key = item.teacherId + '|' + day + '|' + item.period
    if (!slots.has(key)) slots.set(key, new Set())
    slots.get(key).add(record.sectionId)
  })))
  return [...slots.values()].filter(sections => sections.size > 1).length
}

test('one teacher per subject, no lesson lost, other term untouched', () => {
  const math = subject('s-math', 'MATH-7', 'Mathematics', '7')
  const science = subject('s-science', 'SCI-7', 'Science', '7')
  const secA = section('sec-a', 'A', '7')
  const t1 = teacher('t1', 'Teacher One')
  const t2 = teacher('t2', 'Teacher Two')
  const t3 = teacher('t3', 'Teacher Three')

  const firstTerm = {
    term: '1st',
    sectionId: secA.id,
    days: {
      Monday: [entry(1, math.id, t1.id), entry(2, science.id, t3.id)],
      Tuesday: [entry(1, math.id, t2.id)]
    }
  }
  const secondTerm = {
    term: '2nd',
    sectionId: secA.id,
    days: {
      Monday: [entry(1, math.id, t1.id)],
      Tuesday: [entry(1, math.id, t2.id)]
    }
  }
  const secondTermBefore = JSON.stringify(secondTerm)
  const source = {
    schedules: [firstTerm, secondTerm],
    subjects: [math, science],
    sections: [secA],
    assignments: [],
    teachers: [t1, t2, t3]
  }
  const entriesBefore = countEntries(firstTerm)
  const groupsBefore = groupCountBySubject(firstTerm)

  const result = repairTeacherGroups(source, '1st')

  assert.equal(result.repaired, 1)
  assert.equal(teachersOf(firstTerm, math.id).size, 1, 'one teacher per subject in the section')
  assert.equal(groupCountBySubject(firstTerm)[math.id], groupsBefore[math.id], 'same number of math meetings')
  assert.equal(countEntries(firstTerm), entriesBefore, 'no lesson removed')
  assert.equal(JSON.stringify(secondTerm), secondTermBefore, 'other term is not changed')
  assert.equal(teacherClashes([firstTerm]), 0)
  assert.equal(result.changes.length, 1)
  assert.deepEqual(result.moves, [])
})

test('a busy teacher moves the meeting and keeps every lesson', () => {
  const math = subject('s-math', 'MATH-7', 'Mathematics', '7')
  const science = subject('s-science', 'SCI-7', 'Science', '7')
  const secA = section('sec-a', 'A', '7')
  const secB = section('sec-b', 'B', '7')
  const t1 = teacher('t1', 'Teacher One')
  const t2 = teacher('t2', 'Teacher Two')
  const t3 = teacher('t3', 'Teacher Three')

  // Teacher One is already in section B on Tuesday P1, so the Tuesday math
  // meeting in section A cannot keep that slot. It must move.
  const firstTerm = {
    term: '1st',
    sectionId: secA.id,
    days: {
      Monday: [entry(1, math.id, t1.id)],
      Tuesday: [entry(1, math.id, t2.id)],
      Wednesday: [entry(2, science.id, t3.id)]
    }
  }
  const otherSection = {
    term: '1st',
    sectionId: secB.id,
    days: {
      Tuesday: [entry(1, math.id, t1.id)]
    }
  }
  const secondTerm = {
    term: '2nd',
    sectionId: secA.id,
    days: {
      Monday: [entry(1, math.id, t1.id)],
      Tuesday: [entry(1, math.id, t2.id)]
    }
  }
  const secondTermBefore = JSON.stringify(secondTerm)
  const source = {
    schedules: [firstTerm, otherSection, secondTerm],
    subjects: [math, science],
    sections: [secA, secB],
    assignments: [],
    teachers: [t1, t2, t3]
  }
  const entriesBefore = countEntries(firstTerm)

  const result = repairTeacherGroups(source, '1st')

  assert.equal(result.repaired, 1)
  assert.equal(teachersOf(firstTerm, math.id).size, 1, 'one teacher per subject in the section')
  assert.equal(countEntries(firstTerm), entriesBefore, 'no lesson removed')
  assert.equal(JSON.stringify(secondTerm), secondTermBefore, 'other term is not changed')
  assert.equal(teacherClashes([firstTerm, otherSection]), 0, 'no teacher is in two sections at one time')
  assert.equal(result.moves.length, 1, 'the moved meeting is reported')
  assert.equal(result.moves[0].from.day, 'Tuesday')
  assert.notEqual(result.moves[0].to.day + result.moves[0].to.period, 'Tuesday1')
  for (const list of Object.values(firstTerm.days)) {
    const periods = list.map(item => item.period)
    assert.equal(new Set(periods).size, periods.length, 'no two lessons share one period on one day')
  }
})

test('an empty term changes nothing', () => {
  const result = repairTeacherGroups({ schedules: [], subjects: [], sections: [], assignments: [], teachers: [] }, '3rd')
  assert.deepEqual(result, { repaired: 0, changes: [], moves: [] })
})
