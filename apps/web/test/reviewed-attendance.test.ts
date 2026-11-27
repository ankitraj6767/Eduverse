import assert from 'node:assert/strict';
import test from 'node:test';
import {randomBytes} from 'node:crypto';
import {matchingReviewedReceipt,reviewedAttendanceCapability,reviewedAttendanceInput,reviewedAttendanceUrl,
  reviewedAttendanceVerification,type ReviewedAttendanceAttempt} from '../lib/reviewed-attendance-contracts.ts';
import {openReviewedAttendance,sealReviewedAttendance} from '../lib/reviewed-attendance-ticket.ts';

const id=(n:number)=>'96d5bcb8-0ed4-4140-b13d-'+String(n).padStart(12,'0');
const input={operationId:id(1),marks:[{studentId:id(10),status:'ABSENT' as const,expectedRevision:0}]};
const receipt={operationId:id(1),appliedCount:1};
const context={schoolId:id(2),yearId:id(3),classId:id(4),date:'2026-04-12',after:'FIRST',view:'assigned' as const};
const attempt={context,input};
const a='a'.repeat(64),b='b'.repeat(64);

test('only affirmative capability enables the separate lane; receipts are exact, minimal and historical',()=>{
  assert.equal(reviewedAttendanceCapability.safeParse({enabled:true}).success,true);
  for(const raw of [{enabled:false},{enabled:'yes'},{enabled:true,schoolId:id(1)},null])
    assert.equal(reviewedAttendanceCapability.safeParse(raw).success,false);
  assert.equal(matchingReviewedReceipt(input,receipt),true);
  assert.equal(matchingReviewedReceipt(input,{...receipt,operationId:id(2)}),false);
  assert.equal(matchingReviewedReceipt(input,{...receipt,appliedCount:2}),false);
  assert.deepEqual(reviewedAttendanceVerification.parse({receipt:null}),{receipt:null});
  assert.deepEqual(reviewedAttendanceVerification.parse({receipt}),{receipt});
  assert.equal(reviewedAttendanceVerification.safeParse({receipt:{...receipt,marks:input.marks}}).success,false);
});

test('exact reviewed input recognizes distinct rows and valid attendance selections only',()=>{
  assert.equal(reviewedAttendanceInput.safeParse(input).success,true);
  assert.equal(reviewedAttendanceInput.safeParse({...input,marks:[]}).success,false);
  assert.equal(reviewedAttendanceInput.safeParse({...input,marks:[input.marks[0],input.marks[0]]}).success,false);
  assert.equal(reviewedAttendanceInput.safeParse({...input,marks:[{...input.marks[0],status:'MAYBE'}]}).success,false);
  assert.equal(reviewedAttendanceInput.safeParse({...input,marks:[{...input.marks[0],expectedRevision:-1}]}).success,false);
  assert.equal(reviewedAttendanceUrl(context),'/workspace/'+id(2)+'/attendance/batch/reviewed?year='+id(3)+'&class='+id(4)+'&date=2026-04-12&view=assigned&after=FIRST');
  assert.equal(reviewedAttendanceUrl(context).includes(id(10)),false);
});

test('opaque exact signed review accepts a full capped batch only in the exact browser session',async()=>{
  const key=randomBytes(32);
  const max:ReviewedAttendanceAttempt={...attempt,input:{...input,marks:Array.from({length:50},(_,i)=>({studentId:id(i+10),status:'EXCUSED',expectedRevision:123}))}};
  const ticket=await sealReviewedAttendance(key,a,max);
  assert.equal(ticket.includes(id(10)),false);
  assert.ok(ticket.length<10_000);
  assert.deepEqual(await openReviewedAttendance(key,a,ticket),max);
  assert.equal(await openReviewedAttendance(key,b,ticket),null);
  assert.equal(await openReviewedAttendance(randomBytes(32),a,ticket),null);
  assert.equal(await openReviewedAttendance(key,a,ticket+'tamper'),null);
});
