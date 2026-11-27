import assert from 'node:assert/strict';
import {test} from 'node:test';
import {createTransportRouteInput,nextTransportState,renameTransportInput,saveTransportInput,transportCapability,
  staffTransportMode,transportStaffReadPath,transportReadSearch,transportDetailQuery,transportCapabilityMatchesScope,transportRoutesMatchScope,TRANSPORT_ROUTE_ASSIGNED,TRANSPORT_ROUTE_MANAGE,TRANSPORT_ROUTE_READ,transportDetail,transportPublicationInput,transportQuery} from '../lib/transport-staff-contracts.ts';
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

test('assigned-only navigation can narrow verified grants but cannot force broad access or use ambiguous marker',()=>{
  assert.equal(staffTransportMode([TRANSPORT_ROUTE_MANAGE,TRANSPORT_ROUTE_ASSIGNED],true),'assigned');
  assert.equal(staffTransportMode([TRANSPORT_ROUTE_READ],true),null);
  assert.equal(staffTransportMode([TRANSPORT_ROUTE_MANAGE],true),null);
  assert(transportQuery.safeParse({after:id,assignedOnly:'true'}).success);
  for(const assignedOnly of ['false','TRUE','',false,['true','true']]) {
    assert.equal(transportQuery.safeParse({assignedOnly}).success,false);
    assert.equal(transportDetailQuery.safeParse({assignedOnly}).success,false);
  }
  assert.equal(transportStaffReadPath(id,'assigned',id),'/workspace/'+id+'/transport-routes/'+id+'?assignedOnly=true');
  assert.equal(transportStaffReadPath(id,'assigned',undefined,id),'/workspace/'+id+'/transport-routes?after='+id+'&assignedOnly=true');
  assert.equal(transportStaffReadPath(id,'ordinary',id),'/workspace/'+id+'/transport-routes/'+id);
  assert.equal(transportReadSearch('assigned',{assignedOnly:'false',limit:'25'}),'?limit=25&assignedOnly=true');
  assert.equal(transportReadSearch('ordinary',{assignedOnly:'true',limit:'25'}),'?limit=25');
});

test('assigned transport refuses manage-looking capability and any nonpublished row; ordinary mode unchanged',()=>{
  const cap={canRead:true,canManage:false,timezone:'Asia/Kolkata'};
  assert(transportCapabilityMatchesScope(cap,'assigned'));
  assert.equal(transportCapabilityMatchesScope({...cap,canManage:true},'assigned'),false);
  assert.equal(transportCapabilityMatchesScope({...cap,canRead:false},'assigned'),false);
  assert(transportCapabilityMatchesScope({...cap,canManage:true},'ordinary'));
  const published={...route,state:'PUBLISHED' as const};
  assert(transportRoutesMatchScope([published],'assigned'));
  assert(transportRoutesMatchScope([],'assigned'));
  assert.equal(transportRoutesMatchScope([published,route],'assigned'),false);
  assert.equal(transportRoutesMatchScope([{...route,state:'ARCHIVED'}],'assigned'),false);
  assert(transportRoutesMatchScope([published,route],'ordinary'));
});
