import {test} from 'node:test'
import assert from 'node:assert/strict'
import {groupBonus,intensityDescription} from '../src/group-utils.mjs'
test('group bonus once per week, minimum peers and disabled setting',()=>{
 const rows=[{activity_date:'2026-11-02',group_member_ids:['a','b','c']},{activity_date:'2026-11-03',group_member_ids:['a','b','c']},{activity_date:'2026-11-09',group_member_ids:['a','b','c']},{activity_date:'2026-11-16',group_member_ids:['a']}]
 assert.equal(groupBonus(rows,10,3),20);assert.equal(groupBonus(rows,0,3),0);assert.equal(groupBonus(rows,10,4),0)
})
test('intensity guidance available for generic categories',()=>{assert.ok(intensityDescription('Intensité modérée'));assert.equal(intensityDescription('Vélo'),'')})
