import assert from 'node:assert/strict';
import {test} from 'node:test';
import {HELPDESK_MANAGE,HELPDESK_READ,allowedHelpdeskOperation,helpdeskGrants,helpdeskQueueQuery,helpdeskReceipt,newStaffCategory,
  saveStaffCategory,staffHelpdeskPath,staffHelpdeskResolution,staffHelpdeskTicket} from '../lib/staff-helpdesk-contracts.ts';
const id='b4c7274b-5dea-4239-a878-d646570955dd',categoryId='11286635-08ba-45f0-8b7f-3c69369ec6c1';
test('queue read, queue manage and category configuration are distinct',()=>{
  const all={canRead:true,canManage:true,canConfigure:true};
  assert.deepEqual(helpdeskGrants(all,[HELPDESK_MANAGE]),{canManage:true,canRead:false,canConfigure:false});
  assert.deepEqual(helpdeskGrants(all,[HELPDESK_READ]),{canManage:false,canRead:true,canConfigure:false});
});
test('ticket content is strict; manage-only receipts exclude content and actor identifiers',()=>{
  const receipt={id,state:'IN_PROGRESS' as const,assignedToMe:true,revision:1};
  assert(helpdeskReceipt.safeParse(receipt).success);
  assert(!helpdeskReceipt.safeParse({...receipt,body:'excluded private body'}).success);
  assert(!helpdeskReceipt.safeParse({...receipt,assignedSubject:'excluded account pointer'}).success);
  assert.equal(allowedHelpdeskOperation({...receipt,state:'OPEN'}),'claim');
  assert.equal(allowedHelpdeskOperation(receipt),'resolution');
  assert.equal(allowedHelpdeskOperation({...receipt,assignedToMe:false}),null);
  assert.equal(allowedHelpdeskOperation({...receipt,state:'RESOLVED'}),null);
  const row={...receipt,categoryId,categoryLabel:'Fictional label',title:'Ticket title',body:'Fictional letter',
    resolution:null,createdAt:'2026-11-27T09:00:00Z',closedAt:null};
  assert(staffHelpdeskTicket.safeParse(row).success);
  assert(!staffHelpdeskTicket.safeParse({...row,resolution:'Wrong state'}).success);
});
test('exact category and resolution writes validate bounds and state query cannot mix arrays',()=>{
  assert.deepEqual(newStaffCategory.parse({code:' IT_help ',label:' Support '}),{code:'IT_HELP',label:'Support'});
  assert(!newStaffCategory.safeParse({code:'IT/Help',label:'Support'}).success);
  assert.deepEqual(saveStaffCategory.parse({label:'Support',enabled:'disabled',expectedRevision:'0'}),{label:'Support',enabled:false,expectedRevision:0});
  assert(!saveStaffCategory.safeParse({label:'Support',enabled:'disabled',expectedRevision:'01'}).success);
  assert.equal(staffHelpdeskResolution.parse(' line one\r\nline two '),'line one\nline two');
  assert(!staffHelpdeskResolution.safeParse('bad\u0000text').success);
  assert(!helpdeskQueueQuery.safeParse({state:['OPEN','RESOLVED']}).success);
  assert.equal(staffHelpdeskPath(id,'queue',undefined,{state:'RESOLVED',after:categoryId}),
    '/workspace/'+id+'/helpdesk/queue?state=RESOLVED&after='+categoryId);
});
