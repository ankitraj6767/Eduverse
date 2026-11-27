import assert from 'node:assert/strict';
import {randomBytes} from 'node:crypto';
import test from 'node:test';
import {canReadHelpdeskRecovery,exactHelpdeskRecoveryPath,helpdeskRecoveryContext,helpdeskRecoveryInput,helpdeskRecoveryReceipt,matchesHelpdeskRecoveryContext,
  matchesHelpdeskRecoveryReceipt,HELPDESK_RECOVER} from '../lib/helpdesk-orphan-recovery-contracts.ts';
import {openHelpdeskRecovery,sealHelpdeskRecovery} from '../lib/helpdesk-orphan-recovery-ticket.ts';

const school='f89a0000-0000-4000-8000-000000000001',ticket='f89a0000-0000-4000-8000-000000000002';
const other='f89a0000-0000-4000-8000-000000000003';
const scope={school,ticket},review={...scope,revision:9};
const metadata={revision:9,canReturnToQueue:true};

test('the UI needs both independent exact recovery and existing source-read authority',()=>{
  assert.equal(canReadHelpdeskRecovery([HELPDESK_RECOVER,'helpdesk.queue.read']),true);
  assert.equal(canReadHelpdeskRecovery([HELPDESK_RECOVER]),false);
  assert.equal(canReadHelpdeskRecovery([HELPDESK_RECOVER,'helpdesk.queue.manage']),false);
  assert.equal(canReadHelpdeskRecovery(['helpdesk.queue.read','helpdesk.queue.manage']),false);
});

test('strict minimal metadata and receipt prove the exact safe transition and blocker cases',()=>{
  assert.equal(matchesHelpdeskRecoveryContext(helpdeskRecoveryContext.parse(metadata),9),true);
  assert.equal(matchesHelpdeskRecoveryContext(metadata,10),false);
  assert.equal(matchesHelpdeskRecoveryContext({...metadata,canReturnToQueue:false},9),false);
  assert.equal(matchesHelpdeskRecoveryContext({revision:Number.MAX_SAFE_INTEGER,canReturnToQueue:true},Number.MAX_SAFE_INTEGER),false);
  assert.equal(helpdeskRecoveryContext.safeParse({...metadata,actor:'hidden'}).success,false);
  assert.equal(helpdeskRecoveryContext.safeParse({...metadata,body:'hidden'}).success,false);
  assert.equal(helpdeskRecoveryInput.safeParse({expectedRevision:9,assignee:'hidden'}).success,false);
  const receipt=helpdeskRecoveryReceipt.parse({id:ticket,state:'OPEN',revision:10});
  assert.equal(matchesHelpdeskRecoveryReceipt(review,receipt),true);
  assert.equal(matchesHelpdeskRecoveryReceipt(review,{...receipt,id:other}),false);
  assert.equal(matchesHelpdeskRecoveryReceipt(review,{...receipt,revision:11}),false);
  assert.equal(helpdeskRecoveryReceipt.safeParse({...receipt,state:'IN_PROGRESS'}).success,false);
});

test('signed exact known-ticket review stays bound to school, actor, ticket, and prior revision',async()=>{
  const key=randomBytes(32);
  const token=await sealHelpdeskRecovery(key,'synthetic-a',review);
  assert.match(exactHelpdeskRecoveryPath(scope,token),/\/return-to-queue\?review=/);
  assert.deepEqual(await openHelpdeskRecovery(key,'synthetic-a',scope,token),review);
  assert.equal(await openHelpdeskRecovery(key,'synthetic-a',{school:other,ticket},token),null);
  assert.equal(await openHelpdeskRecovery(key,'synthetic-a',{school,ticket:other},token),null);
  assert.equal(await openHelpdeskRecovery(key,'synthetic-b',scope,token),null);
  assert.equal(await openHelpdeskRecovery(key,'synthetic-a',scope,token+'changed'),null);
});
