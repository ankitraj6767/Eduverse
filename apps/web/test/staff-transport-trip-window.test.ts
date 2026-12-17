import assert from 'node:assert/strict';
import {test} from 'node:test';
import {adjacentStaffTripWindows} from '../lib/staff-transport-trip-window.ts';

test('inclusive ranges step without overlap across leap day, month, DST, and year',()=>{
  for(const [from,to,expected] of [
    ['2024-02-28','2024-02-29',{previous:{from:'2024-02-26',to:'2024-02-27'},next:{from:'2024-03-01',to:'2024-03-02'}}],
    ['2026-03-07','2026-03-09',{previous:{from:'2026-03-04',to:'2026-03-06'},next:{from:'2026-03-10',to:'2026-03-12'}}],
    ['2026-12-31','2026-12-31',{previous:{from:'2026-12-30',to:'2026-12-30'},next:{from:'2027-01-01',to:'2027-01-01'}}],
    ['2026-11-01','2026-12-02',{previous:{from:'2026-09-30',to:'2026-10-31'},next:{from:'2026-12-03',to:'2027-01-03'}}],
  ] as const)assert.deepEqual(adjacentStaffTripWindows(from,to),expected);
});

test('invalid ranges and civil years outside public date grammar produce no links',()=>{
  for(const [from,to] of [
    ['2026-02-29','2026-03-05'],['2026-12-02','2026-11-01'],['2026-11-01','2026-12-03'],
    ['2026-11-1','2026-11-02'],['0000-12-31','0001-01-01'],['10000-01-01','10000-01-01'],
    ['2026-11-01T01:00:00Z','2026-11-01'],
  ])assert.deepEqual(adjacentStaffTripWindows(from,to),{previous:null,next:null});
  assert.deepEqual(adjacentStaffTripWindows('0001-01-01','0001-01-01'),
    {previous:null,next:{from:'0001-01-02',to:'0001-01-02'}});
  assert.deepEqual(adjacentStaffTripWindows('9999-12-31','9999-12-31'),
    {previous:{from:'9999-12-30',to:'9999-12-30'},next:null});
});
