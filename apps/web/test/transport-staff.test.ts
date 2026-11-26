import assert from 'node:assert/strict';
import {test} from 'node:test';
import {createTransportRouteInput,nextTransportState,renameTransportInput,saveTransportInput,transportCapability,
  staffTransportMode,TRANSPORT_ROUTE_ASSIGNED,TRANSPORT_ROUTE_MANAGE,TRANSPORT_ROUTE_READ,transportDetail,transportPublicationInput,transportQuery} from '../lib/transport-staff-contracts.ts';
const id='836fe27e-a88d-4222-9ecf-fa8e8f5a450d', stopId='67535cbf-1883-4b7d-b298-0a4a7286624b';
const route={id,code:'BUS_A',label:'Fictional Route',state:'DRAFT' as const,revision:2};
const stop={id:stopId,position:1,label:'Fictional Library',pickup:'07:20',dropOff:null};
test('only canonical route codes and exact safe revisions can enter writes',()=>{
  assert.deepEqual(createTransportRouteInput.parse({code:' bus_a ',label:' Plan '}),{code:'BUS_A',label:'Plan'});
  assert.equal(createTransportRouteInput.safeParse({code:'a/b',label:'Plan'}).success,false);
  assert.equal(renameTransportInput.safeParse({label:'Plan',expectedRevision:'01'}).success,false);
  assert.equal(renameTransportInput.safeParse({label:'Plan',expectedRevision:'1',code:'cannot change'}).success,false);
});
test('planned times are local HH:mm and at least one exact time is required',()=>{
  assert(saveTransportInput.safeParse({label:'Stop',pickup:null,dropOff:'00:00',expectedRevision:'1'}).success);
  for(const pickup of [null,'7:20','24:00','07:20+05:30','07:20:00'])
    assert.equal(saveTransportInput.safeParse({label:'Stop',pickup,dropOff:null,expectedRevision:'1'}).success,false);
});
test('published and archived state projections cannot reopen a draft or reorder stops',()=>{
  assert.equal(nextTransportState({route,stops:[]}),null);
  assert.equal(nextTransportState({route,stops:[stop]}),'PUBLISHED');
  assert.equal(nextTransportState({route:{...route,state:'PUBLISHED'},stops:[stop]}),'ARCHIVED');
  assert.equal(nextTransportState({route:{...route,state:'ARCHIVED'},stops:[stop]}),null);
  assert.equal(transportPublicationInput.safeParse({state:'DRAFT',expectedRevision:'2'}).success,false);
  assert.equal(transportDetail.safeParse({route,stops:[{...stop,position:2}]}).success,false);
  assert.equal(transportDetail.safeParse({route,stops:[stop,{...stop,position:2}]}).success,false);
});
test('private projection strips unrelated IDs and strict filters only allow the route page cursor',()=>{
  assert.deepEqual(transportDetail.parse({route:{...route,student:'remove'},stops:[{...stop,contact:'remove'}]}),{route,stops:[stop]});
  assert.equal(transportQuery.safeParse({after:[id,id]}).success,false);
  assert.equal(transportQuery.safeParse({student:id}).success,false);
  assert(transportCapability.safeParse({canRead:true,canManage:true,timezone:'Asia/Kolkata'}).success);
  assert.equal(transportCapability.safeParse({canRead:false,canManage:true,timezone:'Asia/Kolkata'}).success,false);
});

test('scoped route supervisor does not inherit school-wide read, assignment management or authoring',()=>{
  assert.equal(staffTransportMode([TRANSPORT_ROUTE_ASSIGNED]),'assigned');
  assert.equal(staffTransportMode([TRANSPORT_ROUTE_ASSIGNED,TRANSPORT_ROUTE_READ]),'read');
  assert.equal(staffTransportMode([TRANSPORT_ROUTE_ASSIGNED,TRANSPORT_ROUTE_MANAGE]),'manage');
  assert.equal(staffTransportMode(['transport.assignments.manage','transport.supervisors.manage','students.read']),null);
});
