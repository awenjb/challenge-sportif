import test from 'node:test'
import assert from 'node:assert/strict'
import {sortRankRows,rankMovement} from '../src/ranking-utils.mjs'
test('server positions take precedence over locale sorting and do not mutate rows',()=>{
 const rows=[{id:'a',name:'A',points:20,weekly_points:5,quota_count:0,total_rank:2,weekly_rank:1,quota_rank:2},{id:'b',name:'B',points:20,weekly_points:5,quota_count:0,total_rank:1,weekly_rank:2,quota_rank:1}]
 assert.deepEqual(sortRankRows(rows,'total').map(r=>r.id),['b','a'])
 assert.deepEqual(sortRankRows(rows,'week').map(r=>r.id),['a','b'])
 assert.deepEqual(sortRankRows(rows,'quotas').map(r=>r.id),['b','a'])
 assert.equal(rows[0].id,'a')
})
test('movement handles direction, zero, missing data and quotas',()=>{
 const row={rank_change:2,weekly_rank_change:-1}
 assert.equal(rankMovement(row,'total').text,'↑ 2')
 assert.equal(rankMovement(row,'week').text,'↓ 1')
 assert.equal(rankMovement(row,'quotas'),null)
 assert.equal(rankMovement({},'week'),null)
 assert.equal(rankMovement({rank_change:0},'total').kind,'stable')
})
