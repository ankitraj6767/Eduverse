import assert from 'node:assert/strict';
import {test} from 'node:test';
import {mayPostStaffNote,orderedStaffNotes,staffNote,staffNoteAfter,staffNoteBody,staffNotePath,staffNoteQuery}
  from '../lib/staff-helpdesk-messages-contracts.ts';
import {openStaffHelpdeskMessage,sealStaffHelpdeskMessage} from '../lib/staff-helpdesk-message-review.ts';

const school='0dc243d2-27a9-465a-92c9-1e93b127c3c8',ticket='b4c7274b-5dea-4239-a878-d646570955dd',id='11286635-08ba-45f0-8b7f-3c69369ec6c1';
test('plain immutable notes, exact sequence cursors and staff eligibility are bounded',()=>{
  assert.equal(staffNoteBody.parse('  one\r\ntwo '),'one\ntwo');
  assert(!staffNoteBody.safeParse('one\u0000two').success);
  assert(!staffNoteBody.safeParse('A'.repeat(2401)).success);
  assert.equal(staffNoteAfter.parse('1000'),1000);
  assert(!staffNoteAfter.safeParse('1001').success);
  assert(!staffNoteAfter.safeParse('01').success);
  assert(!staffNoteQuery.safeParse({after:['1','2']}).success);
  const row=staffNote.parse({id,sequence:3,authorKind:'SUPPORT',body:'Safe note',createdAt:'2026-11-27T09:30:00Z'});
  assert.equal(staffNote.parse({...row,body:'\u00a0Synthetic note\u00a0'}).body,'\u00a0Synthetic note\u00a0');
  assert(orderedStaffNotes([row],2));
  assert(!orderedStaffNotes([row],1));
  assert(!orderedStaffNotes([row,{...row,sequence:4}],2));
  assert(!staffNote.safeParse({...row,authorSubject:'excluded actor'}).success);
  assert(mayPostStaffNote({state:'IN_PROGRESS',assignedToMe:true},true));
  assert(!mayPostStaffNote({state:'IN_PROGRESS',assignedToMe:false},true));
  assert(!mayPostStaffNote({state:'IN_PROGRESS',assignedToMe:true},false));
  assert(!mayPostStaffNote({state:'RESOLVED',assignedToMe:true},true));
  assert.equal(staffNotePath({school,ticket},20),'/workspace/'+school+'/helpdesk/queue/'+ticket+'/messages?after=20');
});
test('sealed original and retry reviews are opaque and bind identical content to exact session, school and ticket',async()=>{
  const key=new Uint8Array(32).fill(9),scope={school,ticket},selection={operationId:id,body:'Synthetic confidential note'};
  const first=await sealStaffHelpdeskMessage(key,'fixture-token',scope,selection);
  const retry=await sealStaffHelpdeskMessage(key,'fixture-token',scope,selection,1);
  assert(!first.includes(selection.body));
  assert.deepEqual(await openStaffHelpdeskMessage(key,'fixture-token',scope,first),{selection,attempt:0});
  assert.deepEqual(await openStaffHelpdeskMessage(key,'fixture-token',scope,retry),{selection,attempt:1});
  assert.equal(await openStaffHelpdeskMessage(key,'other-token',scope,retry),null);
  assert.equal(await openStaffHelpdeskMessage(key,'fixture-token',{...scope,ticket:id},retry),null);
  assert.equal(await openStaffHelpdeskMessage(key,'fixture-token',{...scope,school:id},retry),null);
});
