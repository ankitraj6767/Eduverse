import assert from 'node:assert/strict';
import {test} from 'node:test';
import {conferenceFilters,conferenceOperationAllowed,conferencePlanForm,conferencePlanForSchool,sameConferenceSlot,staffConferenceSlot}
  from '../lib/staff-conference-contracts.ts';
const id='d4462995-1d82-456d-94de-825f69d1444e';
const year={startsOn:'2026-01-01',endsOn:'2026-12-31'};
const plan={label:'Synthetic conferences',facilitatorLabel:'Fixture Facilitator',day:'2026-11-26',start:'09:00',end:'09:30',startOffset:'+05:30',endOffset:''};
test('normal school-local times and window bounds are verified without browser timezone guesses',()=>{
  const now=Date.parse('2026-11-25T08:00:00Z');
  assert.deepEqual(conferencePlanForSchool(conferencePlanForm.parse(plan),'Asia/Kolkata',year,now),{
    label:plan.label,facilitatorLabel:plan.facilitatorLabel,startsAt:'2026-11-26T09:00:00+05:30',endsAt:'2026-11-26T09:30:00+05:30',
  });
  for(const bad of [{startOffset:'+06:30'},{end:'09:09'},{end:'10:01'},{day:'2027-01-01'},{day:'2026-11-24'}])
    assert.equal(conferencePlanForSchool(conferencePlanForm.parse({...plan,...bad}),'Asia/Kolkata',year,now),null);
  assert(!conferencePlanForm.safeParse({...plan,facilitatorSubject:'untrusted caller-supplied subject'}).success);
  assert(!conferencePlanForm.safeParse({...plan,startOffset:'-00:00'}).success);
  assert(!conferenceFilters.safeParse({class:id}).success);
});
test('DST gaps are denied and repeated school-local minutes use exact reviewed offsets',()=>{
  const input={...plan,day:'2026-11-01',start:'01:40',end:'01:10',startOffset:'-04:00',endOffset:'-05:00'};
  assert.equal(conferencePlanForSchool(conferencePlanForm.parse(input),'America/New_York',year,Date.parse('2026-11-01T02:00:00Z'))?.endsAt,
    '2026-11-01T01:10:00-05:00');
  const gap={...plan,day:'2026-03-08',start:'02:15',end:'02:40',startOffset:'-05:00'};
  assert.equal(conferencePlanForSchool(conferencePlanForm.parse(gap),'America/New_York',year,Date.parse('2026-03-07T18:00:00Z')),null);
});
test('reserved release is separate from cancellation; state, snapshot timezone and revision are exact',()=>{
  const slot=staffConferenceSlot.parse({id,label:'Open slot',facilitatorLabel:'Fixture Facilitator',timezone:'Asia/Kolkata',
    startsAt:'2026-11-26T03:30:00Z',endsAt:'2026-11-26T04:00:00Z',state:'OPEN',revision:1,reserved:false});
  const when=Date.parse('2026-11-25T08:00:00Z'),reserved={...slot,reserved:true};
  assert(conferenceOperationAllowed(slot,'cancel',false,when));
  assert(!conferenceOperationAllowed(reserved,'cancel',true,when));
  assert(!conferenceOperationAllowed(reserved,'release-reservation',false,when));
  assert(conferenceOperationAllowed(reserved,'release-reservation',true,when));
  assert(!conferenceOperationAllowed(slot,'cancel',true,Date.parse(slot.startsAt)));
  assert(!sameConferenceSlot(slot,{...slot,revision:2}));
  assert(!sameConferenceSlot(slot,{...slot,timezone:'UTC'}));
  assert(!staffConferenceSlot.safeParse({...slot,residentName:'synthetic excluded'}).success);
});
