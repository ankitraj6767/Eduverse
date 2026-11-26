import assert from 'node:assert/strict';
import {test} from 'node:test';
import {assignmentRouteSchema,assignmentSelection,assignmentStopOptions,staffAssignmentPath,staffAssignmentQuery,staffAssignmentSchema}
  from '../lib/transport-assignment-contracts.ts';
const school='836fe27e-a88d-4222-9ecf-fa8e8f5a450d';
const student='67535cbf-1883-4b7d-b298-0a4a7286624b';
const route='f4201db5-1766-4504-8348-93dfd8349f56';
const stop='1bfcfcea-870d-4989-a071-c85d17f2d0f5';

test('stop assignment body accepts exact route and stop only, not learner substitutions',()=>{
  assert.deepEqual(assignmentSelection.parse({routeId:route,stopId:stop}),{routeId:route,stopId:stop});
  for(const extra of [{studentId:student},{state:'PUBLISHED'},{active:true},{assignedOn:'2026-11-26'}])
    assert.equal(assignmentSelection.safeParse({routeId:route,stopId:stop,...extra}).success,false);
  assert.equal(staffAssignmentQuery.safeParse({route:[route]}).success,false);
  assert.equal(staffAssignmentQuery.safeParse({route,student}).success,false);
  assert.equal(staffAssignmentPath(school,student,{route,after:stop}),
    '/workspace/'+school+'/students/'+student+'/transport?after='+stop+'&route='+route);
});
test('transport assignment strips unrelated rows and preserves school-local date/time',()=>{
  const value={id:school,routeId:route,stopId:stop,routeLabel:'Fictional Route',stopLabel:'Exact stop',
    pickup:null,dropOff:'16:30',timezone:'Asia/Kolkata',assignedOn:'2026-11-26',active:true};
  assert.deepEqual(staffAssignmentSchema.parse({...value,displayName:'unexpected',studentId:student,contact:'omit'}),value);
  assert.equal(staffAssignmentSchema.safeParse({...value,dropOff:null}).success,false);
  assert.equal(staffAssignmentSchema.safeParse({...value,dropOff:'16:30:00Z'}).success,false);
  assert.equal(staffAssignmentSchema.safeParse({...value,assignedOn:'2026-02-29'}).success,false);
});
test('assignment-only route choices do not carry timetable, learner or archived route metadata',()=>{
  assert.deepEqual(assignmentRouteSchema.parse({id:route,code:'RT_1',label:'Fictional Route',
    learnerCount:1,state:'PUBLISHED',revision:8}),{id:route,code:'RT_1',label:'Fictional Route'});
  const fixture={id:stop,position:1,label:'Synthetic stop',pickup:'07:20',dropOff:null};
  assert(assignmentStopOptions.safeParse([fixture]).success);
  assert.equal(assignmentStopOptions.safeParse([{...fixture,position:2}]).success,false);
  assert.equal(assignmentStopOptions.safeParse([fixture,{...fixture,position:2}]).success,false);
});
