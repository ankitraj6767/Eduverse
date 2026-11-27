import { test } from 'node:test';
import assert from 'node:assert/strict';
import { eventSeatReceipt,mayOfferEventRegistration,memberEventConfirm,memberEventQuery,memberEventStatus } from '../lib/member-event-registration-contracts.ts';
import { openMemberEvent,sealMemberEvent } from '../lib/member-event-registration-ticket.ts';
const school='4b015a56-bceb-48ae-bdcd-536e529ee9e6';
const other='18fb5383-c059-4782-b33f-052a73d8f850';
const event='b88ac8bf-6223-4fcf-87ce-000000000001';
const id='aac69c93-dcc6-4463-83eb-000000000001';
const range={from:'2025-09-01',to:'2025-09-07'};
const state={enabled:true,accepting:true,seatAvailable:true,canRegister:false,canCancel:true,opensOn:'2025-09-01',
  closesOn:'2025-09-03',schoolToday:'2025-09-01',registration:{id,state:'REGISTERED',revision:0}};
test('member receipt/status removes identities and counts, and disabled intake still permits exact existing seat cancellation',()=>{
  assert.deepEqual(memberEventStatus.parse({...state,studentEmail:'ignored',reserved:24}),state);
  assert.deepEqual(eventSeatReceipt.parse({id,state:'REGISTERED',revision:0,learner:'ignored'}),{id,state:'REGISTERED',revision:0});
  assert.equal(eventSeatReceipt.safeParse({id,state:'CANCELLED',revision:0}).success,false);
  assert.equal(memberEventStatus.safeParse({...state,enabled:false,accepting:false,seatAvailable:false}).success,true);
  assert.equal(memberEventStatus.safeParse({...state,canRegister:true}).success,false);
  assert.equal(memberEventStatus.safeParse({...state,registration:null,canCancel:true}).success,false);
});
test('only an eligible EVENT can offer an entry and raw event or child selectors are never accepted',()=>{
  const flags={canRegisterSelf:true,canReadLinkedChildren:false};
  assert.equal(mayOfferEventRegistration({kind:'EVENT'},flags),true);
  assert.equal(mayOfferEventRegistration({kind:'CLOSURE'},flags),false);
  assert.equal(mayOfferEventRegistration({kind:'EVENT'},{canRegisterSelf:false,canReadLinkedChildren:false}),false);
  assert.equal(memberEventQuery.safeParse({event,child:id}).success,false);
});
test('reviews seal exact event provenance and same operation to one tenant and session',async()=>{
  const key=new Uint8Array(32).fill(69);
  const view={kind:'submit-register',event,range,operation:id} as const;
  const sealed=await sealMemberEvent(key,'learner',school,view);
  assert.ok(!sealed.includes(event)&&!sealed.includes(id));
  assert.deepEqual(await openMemberEvent(key,'learner',school,sealed),view);
  assert.equal(await openMemberEvent(key,'guardian',school,sealed),null);
  assert.equal(await openMemberEvent(key,'learner',other,sealed),null);
  assert.equal(memberEventConfirm.safeParse({school,selection:sealed,confirmed:false}).success,false);
});
