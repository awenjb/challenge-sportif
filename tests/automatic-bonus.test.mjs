import {test} from 'node:test'
import assert from 'node:assert/strict'
import {automaticBonusRows} from '../src/automatic-bonus.mjs'
const base={id:'r',title:'Marche',rule_id:'walk',min_quantity:3,points:5,starts_on:'2026-11-21',ends_on:'2026-11-24',weekdays:[1,2,3,4,5,6,7],frequency:'daily',enabled:true}
const activities=[{rule_id:'walk',activity_date:'2026-11-21',quantity:1},{rule_id:'walk',activity_date:'2026-11-21',quantity:2},{rule_id:'walk',activity_date:'2026-11-22',quantity:4},{rule_id:'bike',activity_date:'2026-11-23',quantity:40},{rule_id:'walk',activity_date:'2026-11-25',quantity:5}]
test('daily quantities, once, day restriction, all sports, disable',()=>{
 assert.deepEqual(automaticBonusRows(activities,[base]).map(x=>x.activity_date),['2026-11-22','2026-11-21'])
 assert.equal(automaticBonusRows(activities,[{...base,frequency:'once'}])[0].activity_date,'2026-11-21')
 assert.equal(automaticBonusRows(activities,[{...base,weekdays:[7]}]).length,1)
 assert.equal(automaticBonusRows(activities,[{...base,rule_id:null,min_quantity:0}]).length,3)
 assert.equal(automaticBonusRows(activities,[{...base,enabled:false}]).length,0)
})
