import assert from 'node:assert/strict';
import test from 'node:test';
import {withdrawalScope,withdrawalIntent,exactWithdrawalRecovery,hasWithdrawalGrant,type WithdrawalChange,type WithdrawalReceipt} from '../lib/withdrawal-lifecycle-contracts.ts';
import {sealWithdrawalScope,sealWithdrawalChange,openWithdrawal,claimWithdrawalAttempt,finishWithdrawalAttempt,withdrawalMutationFenced} from '../lib/withdrawal-lifecycle-ticket.ts';
import {readWithdrawalPrivateJson,verifyWithdrawalMissing,proveWithdrawalAvailability} from '../lib/withdrawal-lifecycle-wire.ts';
import {prepareWithdrawal,confirmWithdrawal,recoverWithdrawal,type WithdrawalContext,type WithdrawalAccess} from '../lib/withdrawal-lifecycle-workflow.ts';

const id=(n:number)=>'a127f266-0000-4000-8000-'+String(n).padStart(12,'0');
const school=id(1),student=id(2),year=id(3),cls=id(4),intentId=id(5);
const scope=withdrawalScope.parse({schoolId:school,studentId:student,scope:'PLACEMENT',yearId:year,classId:cls});
const whole=withdrawalScope.parse({schoolId:school,studentId:student,scope:'SCHOOL',yearId:null,classId:null});
const evidence=withdrawalIntent.parse({...scope,intentId,revision:1,reviewedOn:'2026-12-20',reviewedTimezone:'UTC',
  effectiveOn:'2026-12-31',effectiveOnset:'2026-12-31T00:00:00Z'});
const draft:WithdrawalChange={kind:'draft',effectiveOn:evidence.effectiveOn};
const revised={...evidence,revision:2,effectiveOn:'2027-01-01',effectiveOnset:'2027-01-01T00:00:00Z'};
const revision:WithdrawalChange={kind:'revision',prior:evidence,effectiveOn:revised.effectiveOn};
const approval:WithdrawalChange={kind:'approval',review:{intent:evidence,fingerprint:'a'.repeat(64)}};
const receipt:WithdrawalReceipt={intent:evidence,approvalId:id(6),approvedAt:'2026-12-20T18:00:00Z'};
const selection='s'.repeat(90);
function fixture(change:WithdrawalChange,opts:{foreign?:boolean;stale?:boolean;denied?:boolean;origin?:boolean;lost?:boolean;
  failedRead?:boolean;later?:boolean;changedAfter?:boolean;noClaim?:boolean;prepare?:boolean}={}){
  const calls:string[]=[];
  let stored:typeof evidence|null=change.kind==='revision'?change.prior:null,recorded:unknown=null,availableCount=0;
  const context:WithdrawalContext={
    selected:opts.prepare?{kind:'scope',scope}:{kind:'confirm',scope,change},
    available:async mode=>{
      calls.push('available:'+mode);availableCount++;
      return !opts.denied&&!(opts.changedAfter&&availableCount>2);
    },
    current:async()=>{calls.push('current');return opts.stale?{...evidence,revision:3}:stored;},
    review:async()=>{calls.push('review');return {intent:opts.foreign?{...evidence,schoolId:id(99)}:evidence,
      fingerprint:opts.stale?'b'.repeat(64):'a'.repeat(64)};},
    present:async()=>true,
    seal:async()=>{calls.push('seal');return selection;},
    claim:()=>{calls.push('claim');return !opts.noClaim;},
    finish:()=>{calls.push('finish');},
    send:async()=>{
      calls.push('POST');
      const actual=change.kind==='approval'?receipt:change.kind==='revision'?revised:evidence;
      recorded=actual;
      if(opts.lost)throw new Error('synthetic dropped response');
      return actual;
    },
    recover:async()=>{
      calls.push('GET recovery');
      if(opts.failedRead)throw Error('synthetic unavailable');
      if(opts.later)return {...revised,revision:3};
      return recorded??(change.kind==='approval'?receipt:change.kind==='revision'?revised:evidence);
    },
  };
  const access:WithdrawalAccess={sameOrigin:async()=>opts.origin!==false,open:async()=>context};
  return {access,calls};
}
test('separate exact scopes, canonical dates, revisions, role authority and receipt matching',()=>{
  assert.ok(hasWithdrawalGrant(['academics.manage','students.read','enrollment_withdrawal.draft'],'author'));
  assert.ok(!hasWithdrawalGrant(['academics.manage','students.read','enrollment_withdrawal.draft'],'reviewer'));
  assert.equal(exactWithdrawalRecovery(whole,draft,evidence),null);
  assert.equal(exactWithdrawalRecovery(scope,draft,{...evidence,studentId:id(55)}),null);
  assert.equal(exactWithdrawalRecovery(scope,draft,{...evidence,revision:2}),null);
  assert.deepEqual(exactWithdrawalRecovery(scope,revision,revised),revised);
  assert.equal(exactWithdrawalRecovery(scope,approval,{...receipt,intent:{...evidence,revision:2}}),null);
  assert.deepEqual(exactWithdrawalRecovery(scope,approval,receipt),receipt);
  assert.equal(withdrawalIntent.safeParse({...evidence,authorSubject:'not permitted'}).success,false);
  assert.equal(withdrawalIntent.safeParse({...evidence,effectiveOn:'2026-02-31'}).success,false);
  assert.equal(withdrawalIntent.safeParse({...evidence,schoolId:id(0).toUpperCase()}).success,false);
  assert.equal(withdrawalIntent.safeParse({...evidence,scope:'SCHOOL'}).success,false);
  assert.equal(withdrawalIntent.safeParse({...evidence,effectiveOnset:'2026-12-30T24:00:00Z'}).success,false);
  assert.equal(withdrawalIntent.safeParse({...evidence,intentId:intentId+'\n'}).success,false);
});
test('opaque selections bind session, scope and one-shot dispatch epoch amid competing actions',async()=>{
  const key=new Uint8Array(32).fill(44);
  const token='synthetic-one',sealed=await sealWithdrawalScope(key,token,scope,true);
  const link=await openWithdrawal(key,token,await sealWithdrawalScope(key,token,whole));
  assert.ok(link?.kind==='scope');assert.equal(link.epoch,null);
  const selected=await openWithdrawal(key,token,sealed);
  assert.ok(selected?.kind==='scope'&&selected.epoch);
  assert.equal(await openWithdrawal(key,'synthetic-two',sealed),null);
  const approvedTicket=await sealWithdrawalChange(key,token,scope,approval,selected.epoch);
  const authorTicket=await sealWithdrawalChange(key,token,scope,draft,selected.epoch);
  assert.ok(!approvedTicket.includes(approval.review.fingerprint));
  const approvedClaim=await openWithdrawal(key,token,approvedTicket),authorClaim=await openWithdrawal(key,token,authorTicket);
  assert.ok(approvedClaim?.kind==='confirm'&&authorClaim?.kind==='confirm');
  await assert.rejects(sealWithdrawalChange(key,token,whole,approval,selected.epoch));
  assert.ok(claimWithdrawalAttempt(token,scope,approvedClaim.epoch,approvedClaim.attemptId));
  assert.ok(withdrawalMutationFenced(token,scope));
  assert.ok(!claimWithdrawalAttempt(token,scope,authorClaim.epoch,authorClaim.attemptId));
  const reopened=await openWithdrawal(key,token,await sealWithdrawalScope(key,token,scope,true));
  assert.ok(reopened?.kind==='scope'&&reopened.epoch);
  await assert.rejects(sealWithdrawalChange(key,token,scope,revision,reopened.epoch));
  // Pending is never cleared merely by waiting, nor by another review ID.
  assert.ok(!claimWithdrawalAttempt(token,scope,reopened.epoch,authorClaim.attemptId,Date.now()+60*60_000));
  assert.ok(!finishWithdrawalAttempt(token,scope,authorClaim.attemptId));
  assert.ok(withdrawalMutationFenced(token,scope));
  const otherScope=await openWithdrawal(key,token,await sealWithdrawalScope(key,token,whole,true));
  assert.ok(otherScope?.kind==='scope'&&otherScope.epoch);
  const otherClaim=await openWithdrawal(key,token,await sealWithdrawalChange(key,token,whole,draft,otherScope.epoch));
  assert.ok(otherClaim?.kind==='confirm');
  assert.ok(claimWithdrawalAttempt(token,whole,otherClaim.epoch,otherClaim.attemptId));
  assert.ok(finishWithdrawalAttempt(token,whole,otherClaim.attemptId));
  assert.ok(withdrawalMutationFenced(token,scope));
  const independent=await openWithdrawal(key,'synthetic-two',await sealWithdrawalScope(key,'synthetic-two',scope,true));
  assert.ok(independent?.kind==='scope'&&independent.epoch);
  const independentClaim=await openWithdrawal(key,'synthetic-two',
    await sealWithdrawalChange(key,'synthetic-two',scope,approval,independent.epoch));
  assert.ok(independentClaim?.kind==='confirm');
  assert.ok(claimWithdrawalAttempt('synthetic-two',scope,independentClaim.epoch,independentClaim.attemptId));
  assert.ok(finishWithdrawalAttempt('synthetic-two',scope,independentClaim.attemptId));
  assert.ok(finishWithdrawalAttempt(token,scope,approvedClaim.attemptId));
  assert.ok(!withdrawalMutationFenced(token,scope));
  assert.ok(!claimWithdrawalAttempt(token,scope,approvedClaim.epoch,approvedClaim.attemptId));
  assert.ok(!claimWithdrawalAttempt(token,scope,authorClaim.epoch,authorClaim.attemptId));
  const fresh=await openWithdrawal(key,token,await sealWithdrawalScope(key,token,scope,true));
  assert.ok(fresh?.kind==='scope'&&fresh.epoch);
  const next=await openWithdrawal(key,token,await sealWithdrawalChange(key,token,scope,revision,fresh.epoch));
  assert.ok(next?.kind==='confirm');
  assert.ok(claimWithdrawalAttempt(token,scope,next.epoch,next.attemptId));
  assert.ok(!finishWithdrawalAttempt(token,scope,approvedClaim.attemptId));
  assert.ok(withdrawalMutationFenced(token,scope));
  assert.ok(finishWithdrawalAttempt(token,scope,next.attemptId));
});
test('author prepares exact draft or same current revision; independent reviewer prepares known intent only',async()=>{
  for(const [change,request] of [
    [draft,{kind:'draft',selection,effectiveOn:draft.effectiveOn}],
    [revision,{kind:'revision',selection,effectiveOn:revision.effectiveOn,intentId,revision:1}],
    [approval,{kind:'approval',selection,intentId}],
  ] as const){
    const f=fixture(change,{prepare:true});
    const got=await prepareWithdrawal(request,f.access);
    assert.equal(got.kind,'ready');
    assert.ok(!JSON.stringify(got).includes('a'.repeat(64)));
    assert.ok(!f.calls.includes('POST'));
  }
  const stale=fixture(revision,{prepare:true,stale:true});
  assert.equal((await prepareWithdrawal({kind:'revision',selection,effectiveOn:revision.effectiveOn,intentId,revision:1},stale.access)).kind,'unavailable');
  const foreign=fixture(approval,{prepare:true,foreign:true});
  assert.equal((await prepareWithdrawal({kind:'approval',selection,intentId},foreign.access)).kind,'unavailable');
});
test('confirmed exact draft, revision, and approval each make one write then exact fresh readback',async()=>{
  for(const change of [draft,revision,approval]){
    const f=fixture(change);
    const got=await confirmWithdrawal({selection,confirmed:true},f.access);
    assert.equal(got.kind,'recorded');
    assert.equal(f.calls.filter(c=>c==='POST').length,1);
    assert.equal(f.calls.filter(c=>c==='GET recovery').length,1);
    assert.equal(f.calls.filter(c=>c==='finish').length,1);
  }
});
test('stale/foreign/denied/CSRF/missing explicit confirmation and claimed attempts never send',async()=>{
  for(const opts of [{stale:true},{foreign:true},{denied:true},{origin:false},{noClaim:true}]){
    const f=fixture(approval,opts);
    assert.notEqual((await confirmWithdrawal({selection,confirmed:true},f.access)).kind,'recorded');
    assert.ok(!f.calls.includes('POST'));
  }
  const f=fixture(draft);
  assert.equal((await confirmWithdrawal({selection,confirmed:false},f.access)).kind,'unavailable');
  assert.ok(!f.calls.includes('POST'));
});
test('lost generated intent ID and lost approval response recover only matching recorded evidence by GET',async()=>{
  for(const change of [draft,revision,approval]){
    const f=fixture(change,{lost:true});
    assert.equal((await confirmWithdrawal({selection,confirmed:true},f.access)).kind,'uncertain');
    assert.equal(f.calls.filter(c=>c==='POST').length,1);
    assert.ok(!f.calls.includes('finish'));
    const recovered=await recoverWithdrawal({selection},f.access);
    assert.equal(recovered.kind,'recorded');
    if(recovered.kind==='recorded')assert.equal(recovered.recovered,true);
    assert.equal(f.calls.filter(c=>c==='finish').length,1);
    assert.equal(f.calls.filter(c=>c==='POST').length,1);
  }
});
test('late authority loss, later revision, or failed read cannot yield successful confirmation',async()=>{
  for(const opts of [{changedAfter:true},{later:true},{failedRead:true}]){
    const f=fixture(revision,opts);
    assert.equal((await confirmWithdrawal({selection,confirmed:true},f.access)).kind,'uncertain');
    assert.equal(f.calls.filter(c=>c==='POST').length,1);
    assert.notEqual((await recoverWithdrawal({selection},f.access)).kind,'recorded');
    assert.ok(!f.calls.includes('finish'));
    assert.equal(f.calls.filter(c=>c==='POST').length,1);
  }
});

test('strict no-store complete bounded JSON rejects duplicate keys, coercion and stale cached bodies',async()=>{
  const headers={'content-type':'application/json','cache-control':'no-store'};
  assert.deepEqual(await readWithdrawalPrivateJson(new Response(JSON.stringify(evidence),{headers})),evidence);
  for(const [body,extra,status] of [
    ['{"revision":1,"revision":2}',{},200],
    ['{"intent":{"revision":1.0}}',{},200],
    ['{"revision":1e0}',{},200],
    ['{}',{'cache-control':'public, no-store'},200],
    ['{}',{'age':'1'},200],
    ['{}',{},206],
    ['{}',{'content-range':'bytes 0-1/2'},200],
    ['{}',{'content-type':'text/plain'},200],
    [' '.repeat(4097),{},200],
  ] as const){
    await assert.rejects(readWithdrawalPrivateJson(new Response(body,{headers:{...headers,...extra},status})));
  }
  await assert.rejects(readWithdrawalPrivateJson(new Response(Uint8Array.of(0xc3,0x28),{headers})));
});

test('exact availability rechecks membership after native probe; private missing is no-store only',async()=>{
  const calls:string[]=[];
  let granted=true;
  assert.equal(await proveWithdrawalAvailability(async()=>{calls.push('membership');return granted;},
    async()=>{calls.push('probe');granted=false;}),false);
  assert.deepEqual(calls,['membership','probe','membership']);
  assert.doesNotThrow(()=>verifyWithdrawalMissing(new Response('not shown',{status:404,
    headers:{'content-type':'application/problem+json','cache-control':'no-store'}})));
  const badHeaders:Record<string,string>[]=[
    {},{'cache-control':'public, no-store'},{'cache-control':'no-store','content-range':'bytes 0-1/2'},
    {'cache-control':'no-store','age':'1'},{'cache-control':'no-store','content-length':'4097'},
  ];
  for(const headers of badHeaders){
    assert.throws(()=>verifyWithdrawalMissing(new Response(null,{status:404,headers})));
  }
});
