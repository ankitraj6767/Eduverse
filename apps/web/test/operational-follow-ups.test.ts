import assert from 'node:assert/strict';
import {randomBytes} from 'node:crypto';
import test from 'node:test';
import {exactFollowUpPage,followUpCapability,followUpChoice,followUpCreate,followUpReceipt,followUpRow,followUpTransition,ownFollowUpsPath,
  permittedFollowUpDueOn,sameFollowUpClock,type FollowUpRow,type FollowUpSelection} from '../lib/operational-follow-ups-contracts.ts';
import {openOwnFollowUp,sealOwnFollowUp} from '../lib/operational-follow-ups-ticket.ts';

const id=(n:number)=>'f90a0000-0000-4000-8000-'+String(n).padStart(12,'0');
const school=id(1);
const cap=followUpCapability.parse({schoolToday:'2026-11-27',timezone:'Asia/Kolkata',latestDueOn:'2027-02-25'});
const row=(n:number):FollowUpRow=>({id:id(n),kind:'CHECK_SHARED_EQUIPMENT',priority:'NORMAL',dueOn:'2026-12-02',timezone:cap.timezone,state:'OPEN',revision:1});

test('reviewed school date+zone is authoritative; due bounds are today through plus 90',()=>{
  assert.equal(permittedFollowUpDueOn('2026-11-27',cap),true);
  assert.equal(permittedFollowUpDueOn('2027-02-25',cap),true);
  assert.equal(permittedFollowUpDueOn('2026-11-26',cap),false);
  assert.equal(permittedFollowUpDueOn('2027-02-26',cap),false);
  assert.equal(permittedFollowUpDueOn('2027-02-30',cap),false);
  assert.equal(followUpCapability.safeParse({...cap,latestDueOn:'2027-02-24'}).success,false);
  assert.equal(followUpCapability.safeParse({...cap,schoolToday:'not-a-date'}).success,false);
  assert.equal(sameFollowUpClock(cap,{...cap,timezone:'Asia/Singapore'}),false);
});

test('only fixed choices and no free text, identities, links or unsupported terminal state',()=>{
  const choice={kind:'REVIEW_ROOM_SETUP',priority:'HIGH',dueOn:'2026-12-02'};
  assert.equal(followUpChoice.safeParse(choice).success,true);
  for(const extra of [{body:'hidden'},{person:'hidden'},{kind:'TEXT'},{priority:'URGENT'},{title:'hidden'},{url:'hidden'}])
    assert.equal(followUpChoice.safeParse({...choice,...extra}).success,false);
  assert.equal(followUpCreate.safeParse({...choice,operationId:id(3),expectedSchoolDay:cap.schoolToday,expectedTimezone:cap.timezone}).success,true);
  assert.equal(followUpTransition.safeParse({expectedRevision:1,state:'COMPLETED'}).success,true);
  assert.equal(followUpTransition.safeParse({expectedRevision:2,state:'COMPLETED'}).success,false);
  assert.equal(followUpTransition.safeParse({expectedRevision:1,state:'OPEN'}).success,false);
  assert.equal(followUpReceipt.safeParse({id:id(5),revision:2,state:'DISMISSED'}).success,true);
  assert.equal(followUpRow.safeParse({...row(5),state:'COMPLETED',revision:1}).success,false);
});

test('paired due-date/ID keyset order rejects outsider state, cursor reuse, duplicate or reversed rows',()=>{
  const first=row(10),second=row(11);
  assert.equal(exactFollowUpPage([first,second],'OPEN'),true);
  assert.equal(exactFollowUpPage([second],'OPEN',{afterId:first.id,afterDueOn:first.dueOn}),true);
  assert.equal(exactFollowUpPage([first],'OPEN',{afterId:first.id,afterDueOn:first.dueOn}),false);
  assert.equal(exactFollowUpPage([second,first],'OPEN'),false);
  assert.equal(exactFollowUpPage([first,first],'OPEN'),false);
  assert.equal(exactFollowUpPage([{...first,state:'DISMISSED',revision:2}],'OPEN'),false);
});

test('opaque current operation and exact own selections are actor and school bound',async()=>{
  const key=randomBytes(32);
  const pick:FollowUpSelection={screen:'create-review',operationId:id(8),capability:cap};
  const secret=await sealOwnFollowUp(key,'synthetic-a',school,pick);
  assert.equal(ownFollowUpsPath(school,secret).includes(id(8)),false);
  assert.deepEqual(await openOwnFollowUp(key,'synthetic-a',school,secret),pick);
  assert.equal(await openOwnFollowUp(key,'synthetic-b',school,secret),null);
  assert.equal(await openOwnFollowUp(key,'synthetic-a',id(9),secret),null);
  assert.equal(await openOwnFollowUp(key,'synthetic-a',school,secret+'changed'),null);
});
