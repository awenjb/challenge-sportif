import { test } from 'node:test'
import assert from 'node:assert/strict'
import { csvText } from '../src/admin-utils.mjs'
test('CSV escapes separators, quotes and newlines', () =>
  assert.equal(csvText([['a;b', 'a"b', 'a\nb', 2]]), '"a;b";"a""b";"a\nb";"2"'))
test('CSV neutralizes spreadsheet formulas', () =>
  assert.equal(
    csvText([['=1+1', '  @SUM(1)', '-cmd', '+x', -1]]),
    '"\'=1+1";"\'  @SUM(1)";"\'-cmd";"\'+x";"-1"'
  ))
test('CSV supports blank values', () => assert.equal(csvText([[null, '']]), '"";""'))
