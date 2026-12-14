import { test } from 'node:test'
import assert from 'node:assert/strict'
import { teamInvitation, teamInvitationLink, clearTeamInvitation } from '../src/team-invite.mjs'
import { teamFinalSummary } from '../src/team-statistics.mjs'
test('invitation links preserve deployment path and reject invalid codes', () => {
  const edition = '00000000-0000-0000-0000-000000000001',
    code = 'abcdef0123456789abcdef0123456789',
    url = 'https://example.test/challenge-sportif/?bonus=old#old'
  const link = teamInvitationLink(url, edition, code)
  assert.deepEqual(teamInvitation(link), { edition, code })
  assert.equal(clearTeamInvitation(link), 'https://example.test/challenge-sportif/')
  assert.equal(teamInvitation(url), null)
  assert.equal(teamInvitation(link.replace(code, 'invalid')), null)
  assert.throws(() => teamInvitationLink(url, edition, 'invalid'))
})
test('final summary uses official weekly totals, stable best week and empty result', () => {
  const rows = [
    { week: '2026-11-09', sport_points: 15, bonus_points: 5 },
    { week: '2026-11-02', sport_points: 10, bonus_points: 10 }
  ]
  const result = teamFinalSummary(rows, [{}, {}])
  assert.equal(result.sportPoints, 25)
  assert.equal(result.bonusPoints, 15)
  assert.equal(result.bestWeek.week, '2026-11-02')
  assert.equal(result.successCount, 2)
  assert.equal(teamFinalSummary([], []).bestWeek, null)
})
