import {test} from 'node:test'
import assert from 'node:assert/strict'
import {summarizeStats,progression,monthCells,weekWindow,elapsedDays} from '../src/profile-statistics.mjs'
const stats={starts_on:'2026-11-30',ends_on:'2026-12-08',sports:[],days:[
 {activity_date:'2026-11-30',sport_points:5,bonus_points:10,activities:2},
 {activity_date:'2026-12-01',sport_points:0,bonus_points:0,activities:1},
 {activity_date:'2026-12-03',sport_points:0,bonus_points:10,activities:0},
 {activity_date:'2026-12-07',sport_points:8,bonus_points:0,activities:1}
]}
test('sport-only active days, yesterday streak, Monday weeks, bonuses in points',()=>{
 const s=summarizeStats(stats)
 assert.equal(s.activeDays,3);assert.equal(s.elapsed,9);assert.equal(s.current,1);assert.equal(s.best,2)
 assert.deepEqual(s.bestWeek,['2026-11-30',25]);assert.equal(s.total,33)
 assert.deepEqual(weekWindow(stats),[{date:'2026-11-30',points:25},{date:'2026-12-07',points:8}])
 assert.equal(progression(stats).at(-1).points,33)
 assert.equal(summarizeStats({...stats,ends_on:'2026-12-10'}).current,0)
})
test('future, empty, leap year and long edition',()=>{
 const future={...stats,starts_on:'2026-12-20',ends_on:'2026-12-19',days:[]}
 assert.equal(elapsedDays(future.starts_on,future.ends_on),0)
 assert.deepEqual(progression(future),[]);assert.deepEqual(weekWindow(future),[])
 assert.equal(summarizeStats(future).current,0)
 assert.equal(monthCells('2024-02').filter(Boolean).length,29)
 assert.equal(monthCells('2026-12')[0],null)
 const long={...stats,starts_on:'2020-01-01',ends_on:'2026-12-08'}
 assert.ok(progression(long).length<=366);assert.equal(progression(long).at(-1).date,long.ends_on)
 assert.equal(weekWindow(long).length,12)
 assert.equal(weekWindow(long,1).length,12)
})
