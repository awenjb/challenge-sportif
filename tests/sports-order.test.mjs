import {test} from 'node:test'
import assert from 'node:assert/strict'
import {orderSports} from '../src/sports-order.mjs'
test('intensities at end, low to high, non-intensity configured order unchanged',()=>{
 const input=['Intensité élevée','Vélo','Intensité modérée','Aviron','Intensité faible','Ski'].map(label=>({label}))
 assert.deepEqual(orderSports(input).map(x=>x.label),['Vélo','Aviron','Ski','Intensité faible','Intensité modérée','Intensité élevée'])
 assert.equal(input[0].label,'Intensité élevée')
})
test('accent and case tolerant, other labels unchanged',()=>{
 const rows=[' INTENSITE   MODEREE ','Course','Intensité faible','Intensité élevée','Yoga'].map(label=>({label}))
 assert.deepEqual(orderSports(rows).map(x=>x.label),['Course','Yoga','Intensité faible',' INTENSITE   MODEREE ','Intensité élevée'])
})
