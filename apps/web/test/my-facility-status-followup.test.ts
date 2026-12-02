import {strict as assert} from 'node:assert';
import {test} from 'node:test';
import {compareOwnMaintenanceStatus as compare} from '../lib/my-facility-status-followup.ts';
const first='2027-01-01T12:10:00Z', second='2027-01-01T12:20:00Z';
const open={state:'OPEN',revision:0,changedAt:first} as const;
const triaged={state:'TRIAGED',revision:1,changedAt:second} as const;
test('exact original or later reachable recorded status; skipped changes are not a timeline',()=>{
  assert.equal(compare(open,{...open,changedAt:'2027-01-01T17:40:00+05:30'}),'unchanged');
  assert.equal(compare(open,triaged),'advanced');
  assert.equal(compare(open,{state:'RESOLVED',revision:3,changedAt:second}),'advanced');
  assert.equal(compare(open,{state:'DECLINED',revision:1,changedAt:second}),'advanced');
  assert.equal(compare(triaged,{state:'DECLINED',revision:2,changedAt:second}),'advanced');
  assert.equal(compare(open,{state:'CANCELLED',revision:1,changedAt:second}),'advanced');
});
test('backward, inconsistent, same-revision mutation and impossible readings remain unverified',()=>{
  assert.equal(compare(triaged,open),'unverified');
  assert.equal(compare(open,{...open,changedAt:second}),'unverified');
  assert.equal(compare(triaged,{state:'CANCELLED',revision:1,changedAt:second}),'unverified');
  assert.equal(compare(triaged,{state:'CANCELLED',revision:2,changedAt:second}),'unverified');
  assert.equal(compare(open,{state:'TRIAGED',revision:1,changedAt:'2026-01-01T12:20:00Z'}),'unverified');
  assert.equal(compare(open,{state:'IN_PROGRESS',revision:1,changedAt:second}),'unverified');
  assert.equal(compare(open,{...open,changedAt:'invalid'}),'unverified');
});
