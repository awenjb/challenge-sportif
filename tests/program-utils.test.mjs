import test from 'node:test'
import assert from 'node:assert/strict'
import {
  addDays,
  monday,
  programCalendarWeeks,
  programStats,
  programWeeks,
  programAchievements,
  sessionProgress,
  programColumns,
  sessionRow,
  parseProgramDate,
  validateProgramRows,
  displayAdherence,
  programExportSections
} from '../src/program-utils.mjs'

const date = '2026-12-20'
const session = (fields = {}) => ({ session_date: date, target: 60, ...fields })
test('adherence gives equal weight to due sessions, caps quantities and excludes rest/future/cancelled', () => {
  const sessions = [
    session({ quantity: 30 }),
    session({ quantity: 100 }),
    session(),
    session({ is_rest: true }),
    session({ cancelled: true }),
    session({ session_date: addDays(date, 1) })
  ]
  assert.equal(sessionProgress(sessions[1]), 1)
  assert.equal(sessionProgress(sessions[3]), null)
  assert.deepEqual(programStats(sessions, date), {
    planned: 3,
    completed: 1,
    partial: 1,
    adherence: 50
  })
  assert.equal(programStats(sessions, '2026-01-01').adherence, null)
})
test('weeks start Monday and perfect-week rewards wait for future sessions', () => {
  assert.equal(monday(date), '2026-12-14')
  const rows = [
    session({ quantity: 60, session_date: '2026-12-14' }),
    session({ session_date: date })
  ]
  assert.equal(programWeeks(rows, '2026-12-15')[0].completeWeek, false)
  assert.equal(programAchievements(rows, '2026-12-15', date)[1].earned, false)
  rows[1].quantity = 60
  assert.equal(programAchievements(rows, date, date)[1].earned, true)
  assert.equal(programAchievements(rows, date, date)[3].earned, true)
})
test('Excel native serials, 1904 dates, and French date strings work', () => {
  assert.equal(parseProgramDate(1), '1900-01-01')
  assert.equal(parseProgramDate(60), '')
  assert.equal(parseProgramDate(61), '1900-03-01')
  assert.equal(parseProgramDate(0, true), '1904-01-01')
  assert.equal(parseProgramDate('20/12/2026'), date)
  assert.equal(parseProgramDate('2026-02-29'), '')
})
const row = [date, 0.5, 'Endurance', 'Vélo', 60, 'min', '', 'Facile', '', 'Non', 'Non', '']
test('template round trips, including native Excel time and rest rows', () => {
  const result = validateProgramRows(
    [programColumns, row, [date, '', 'Repos', '', '', '', '', '', '', 'Oui']],
    date,
    date
  )
  assert.deepEqual(result.errors, [])
  assert.equal(result.sessions[0].starts_at, '12:00')
  assert.equal(result.sessions[1].target, null)
  assert.deepEqual(
    validateProgramRows([programColumns, ...result.sessions.map((s) => sessionRow(s))], date, date)
      .sessions,
    result.sessions
  )
})
test('import rejects duplicates, out of range, nonpositive targets and invalid identifiers', () => {
  const bad = (idx, value) => row.map((v, i) => (i === idx ? value : v))
  const data = validateProgramRows(
    [programColumns, row, row, bad(0, '2026-12-21'), bad(4, -2), bad(11, 'wrong')],
    date,
    date
  )
  assert.equal(data.sessions.length, 1)
  assert.equal(data.errors.length, 4)
  assert.equal(validateProgramRows([['Date'], row], date, date).errors.length, 1)
})

test('full calendar groups every week in order, even weeks without sessions', () => {
  const rows = [
    session({ session_date: '2026-12-13', title: 'Sunday' }),
    session({ session_date: '2026-12-28', title: 'Next' }),
    session({ session_date: '2027-01-03', title: 'End' })
  ]
  const weeks = programCalendarWeeks(rows, '2026-12-10', '2027-01-03')
  assert.deepEqual(
    weeks.map((w) => w.week),
    ['2026-12-07', '2026-12-14', '2026-12-21', '2026-12-28']
  )
  assert.deepEqual(
    weeks.map((w) => w.sessions.length),
    [1, 0, 0, 2]
  )
  assert.equal(weeks[3].end, '2027-01-03')
})

test('calendar respects the server cutoff, including a partial event week and future start', () => {
  const rows = [
    session({ session_date: '2026-12-14' }),
    session({ session_date: '2026-12-20' }),
    session({ session_date: '2026-12-21' })
  ]
  const visible = programCalendarWeeks(rows, '2026-12-14', '2026-12-20')
  assert.equal(visible.length, 1)
  assert.equal(visible[0].sessions.length, 2)
  assert.deepEqual(programCalendarWeeks(rows, '2026-12-21', '2026-12-20'), [])
  assert.equal(programCalendarWeeks(rows, '2026-12-17', '2026-12-19')[0].sessions.length, 0)
})

test('partial completion never displays a perfect score', () => {
  assert.equal(displayAdherence(99.99999), 99.99)
  assert.equal(displayAdherence(100), 100)
  assert.equal(displayAdherence(null), null)
  assert.equal(displayAdherence(75), 75)
})
test('Excel date limits include the last real date and reject 1904 overflow', () => {
  assert.equal(parseProgramDate(2957003, true), '9999-12-31')
  assert.equal(parseProgramDate(2957004, true), '')
  assert.equal(parseProgramDate('0000-01-01'), '')
  assert.equal(parseProgramDate('1'), '1900-01-01')
})
test('collective export shares its workbook budget across the schedule, summary and optional sheets', () => {
  assert.deepEqual(programExportSections(60, 10, 55, 500), {
    includeMatrix: true,
    includeDeclarations: true
  })
  // Both optional sheets individually fit their old limits, but together
  // with the summary and calendar exceed the writer's total budget.
  assert.deepEqual(programExportSections(2000, 1000, 110, 12000), {
    includeMatrix: true,
    includeDeclarations: true
  })
  assert.deepEqual(programExportSections(2000, 4000, 28, 12000), {
    includeMatrix: true,
    includeDeclarations: false
  })
  assert.deepEqual(programExportSections(2000, 10000, 2000, 12001), {
    includeMatrix: false,
    includeDeclarations: false
  })
})
test('weekly aggregation matches independent date-window statistics', () => {
  const rows = Array.from({ length: 140 }, (_, i) =>
    session({
      session_date: addDays(date, i - 70),
      quantity: i % 3 ? 60 : 30,
      is_rest: i % 7 === 0
    })
  )
  for (const week of programWeeks(rows, date)) {
    const { week: start, completeWeek, ...stats } = week
    assert.deepEqual(stats, programStats(rows, date, start, addDays(start, 6)))
    assert.equal(
      completeWeek,
      !rows.some(
        (s) =>
          s.session_date > date && monday(s.session_date) === start && sessionProgress(s) !== null
      )
    )
  }
})

test('confirmed program declarations update personal progress without replacing the schedule', async () => {
  const { applyProgramDeclaration, programStats } = await import('../src/program-utils.mjs')
  const rows = [
    { id: 'a', session_date: '2026-12-29', target: 20, quantity: null, is_rest: false },
    { id: 'b', session_date: '2026-12-30', target: 10, quantity: null, is_rest: false },
    { id: 'c', session_date: '2026-12-31', target: 5, quantity: null, is_rest: true }
  ]
  const after = applyProgramDeclaration(rows, 'a', 25)
  assert.equal(rows[0].quantity, null)
  assert.equal(after[1], rows[1])
  assert.equal(programStats(after, '2026-12-30').adherence, 50)
  const both = applyProgramDeclaration(after, 'b', 5)
  assert.equal(programStats(both, '2026-12-30').adherence, 75)
  const removed = applyProgramDeclaration(both, 'a', null)
  assert.equal(programStats(removed, '2026-12-30').adherence, 25)
})
