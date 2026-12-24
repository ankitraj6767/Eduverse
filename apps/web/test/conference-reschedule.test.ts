import assert from 'node:assert/strict';
import {test} from 'node:test';
import {randomBytes} from 'node:crypto';
import {moveScope,moveQuery,moveSlot,moveReview,moveDestinationId,exactMoveReceipt,exactMoveReview,sameMoveBasis,
  sameMoveCoordinates,sameScope,runConferenceMove,readMovePrivateJson,type MoveReview,type MoveScope} from '../lib/conference-reschedule-contracts.ts';
import {sealConferenceMove,openConferenceMove,conferenceMoveEpochs,conferenceMoveBlocked,claimConferenceMove,finishConferenceMove,claimConferenceLegacyAction,finishConferenceLegacyAction} from '../lib/conference-reschedule-ticket.ts';

const id=(n:number)=>'a132f04d-8f27-4018-8000-'+String(n).padStart(12,'0');
const scope:MoveScope=moveScope.parse({school:id(1),child:id(2),booking:id(3),childAfter:id(4),slotsAfter:id(5)});
const source=moveSlot.parse({id:id(6),label:'Synthetic meeting',facilitatorLabel:'Synthetic educator',startsAt:'2027-01-10T03:30:00Z',
  endsAt:'2027-01-10T03:50:00Z',timezone:'Asia/Kolkata',serviceOn:'2027-01-10',localStart:'09:00',localEnd:'09:20'});
const target=moveSlot.parse({...source,id:id(7),startsAt:'2027-01-10T04:30:00Z',endsAt:'2027-01-10T04:50:00Z',localStart:'10:00',localEnd:'10:20'});
const review:MoveReview=moveReview.parse({originalBookingId:scope.booking,source,target,fingerprint:'a'.repeat(64),recordedReceipt:null});
const receipt=(cancelled=false)=>({originalBookingId:scope.booking,destinationBookingId:moveDestinationId(review.fingerprint),source,target,destinationCancelled:cancelled});
const recorded=(cancelled=false):MoveReview=>({...review,recordedReceipt:receipt(cancelled)});
const authorized=async()=>true;
function fixture(before:MoveReview,after:MoveReview|Error,post:()=>Promise<{status:number;body:unknown}>){
  let reads=0,writes=0;
  return {run:()=>runConferenceMove(review,async()=>{if(++reads===1)return before;if(after instanceof Error)throw after;return after;},
    async()=>{writes++;return post();},authorized,()=>true,()=>{}),counts:()=>({reads,writes})};
}
test('strict review rejects wrong exact booking or target and hidden educator identity',()=>{
  assert.throws(()=>exactMoveReview({...review,originalBookingId:id(8)},scope,target.id));
  assert.throws(()=>exactMoveReview({...review,target:{...target,id:id(8)}},scope,target.id));
  assert.throws(()=>exactMoveReview({...review,source:{...source,facilitatorSubject:'private'}},scope,target.id));
  assert.throws(()=>exactMoveReview({...review,source:target},scope,target.id));
  assert.throws(()=>exactMoveReview({...review,recordedReceipt:{...receipt(),destinationBookingId:id(8)}},scope,target.id));
  assert.deepEqual(exactMoveReview(recorded(),scope,target.id),recorded());
});
test('school-local date and time are verified against exact stored zone and instant',()=>{
  assert.throws(()=>moveSlot.parse({...target,localStart:'10:10'}));
  assert.throws(()=>moveSlot.parse({...target,serviceOn:'2027-01-11'}));
  assert.throws(()=>moveSlot.parse({...target,timezone:'Europe/London'}));
  assert.throws(()=>moveSlot.parse({...target,endsAt:'2027-01-10T04:20:00Z'}));
  assert.equal(sameMoveCoordinates(source,{...source,facilitatorLabel:'Different display'}),false);
  assert.equal(sameScope(scope,{...scope,child:id(20)}),false);
  assert.equal(sameScope(scope,{...scope,slotsAfter:id(20)}),false);
  assert.equal(moveQuery.safeParse({selection:'x',check:'1'}).success,false);
});
test('receipt identity is deterministic, exact, and status 201 cannot already be canceled',()=>{
  assert.match(receipt().destinationBookingId,/^[0-9a-f]{8}-[0-9a-f]{4}-8[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/);
  assert.deepEqual(exactMoveReceipt(receipt(),review,201),receipt());
  assert.deepEqual(exactMoveReceipt(receipt(true),review,200),receipt(true));
  assert.throws(()=>exactMoveReceipt(receipt(true),review,201));
  assert.throws(()=>exactMoveReceipt(receipt(),review,202));
  assert.throws(()=>exactMoveReceipt({...receipt(),destinationBookingId:id(20)},review,200));
  assert.throws(()=>exactMoveReceipt({...receipt(),target:{...target,facilitatorLabel:'Other'}},review,200));
});
test('201 then separate exact recorded GET is necessary for positive status',async()=>{
  const f=fixture(review,recorded(),async()=>({status:201,body:receipt()}));
  assert.deepEqual(await f.run(),{kind:'verified',destinationCancelled:false,observed:false});assert.deepEqual(f.counts(),{reads:2,writes:1});
  const absent=fixture(review,review,async()=>({status:201,body:receipt()}));
  assert.deepEqual(await absent.run(),{kind:'uncertain'});assert.equal(absent.counts().writes,1);
});
test('an independently canceled replacement remains a recorded move with explicit cancellation',async()=>{
  const f=fixture(review,recorded(true),async()=>({status:200,body:receipt()}));
  assert.deepEqual(await f.run(),{kind:'verified',destinationCancelled:true,observed:true});assert.equal(f.counts().writes,1);
});
test('a previously recorded exact move never POSTs',async()=>{
  const f=fixture(recorded(),recorded(true),async()=>{assert.fail('Must not write again');});
  assert.deepEqual(await f.run(),{kind:'verified',destinationCancelled:true,observed:true});assert.deepEqual(f.counts(),{reads:2,writes:0});
});
test('new reviewed fingerprint and wrong target fail closed, no POST on stale review',async()=>{
  const altered={...review,fingerprint:'b'.repeat(64)};
  assert.equal(sameMoveBasis(review,altered),false);
  const f=fixture(altered,recorded(),async()=>{assert.fail('Must not write stale review');});
  assert.deepEqual(await f.run(),{kind:'stale'});assert.equal(f.counts().writes,0);
  const uncertain=fixture(review,{...recorded(),target:{...target,id:id(20)}},async()=>({status:201,body:receipt()}));
  assert.deepEqual(await uncertain.run(),{kind:'uncertain'});
});
test('lost response permits only same exact independent GET, never POST retry',async()=>{
  const f=fixture(review,recorded(),async()=>{throw Error('lost network response');});
  assert.deepEqual(await f.run(),{kind:'verified',destinationCancelled:false,observed:true});assert.deepEqual(f.counts(),{reads:2,writes:1});
  const unknown=fixture(review,new Error('unavailable'),async()=>{throw Error('lost');});
  assert.deepEqual(await unknown.run(),{kind:'uncertain'});assert.deepEqual(unknown.counts(),{reads:2,writes:1});
});
test('received malformed or rejected responses remain uncertain even with positive GET',async()=>{
  for(const result of [{status:409,body:null},{status:201,body:{...receipt(),destinationBookingId:id(30)}}]){
    const f=fixture(review,recorded(),async()=>result);
    assert.deepEqual(await f.run(),{kind:'uncertain'});assert.equal(f.counts().writes,1);
  }
});
test('fresh scope loss at entry or after read-back suppresses positive status',async()=>{
  let writes=0,reads=0;
  assert.deepEqual(await runConferenceMove(review,async()=>{reads++;return review;},async()=>{writes++;return{status:201,body:receipt()};},async()=>false,()=>true,()=>{}),
    {kind:'unavailable'});assert.equal(writes,0);assert.equal(reads,0);
  let checks=0;
  assert.deepEqual(await runConferenceMove(review,async()=>++reads===1?review:recorded(),async()=>{writes++;return{status:201,body:receipt()};},
    async()=>++checks<3,()=>true,()=>{}),{kind:'uncertain'});assert.equal(writes,1);
});
test('encrypted review remains exact session and school bound; no raw child/booking in URL ticket',async()=>{
  const k=randomBytes(32),token='fictional-guardian-session',selected={kind:'review' as const,scope,review};
  const epochs=conferenceMoveEpochs(token,scope,target.id);assert.ok(epochs);
  const sealed=await sealConferenceMove(k,token,selected,epochs);
  assert.ok(!sealed.includes(scope.child)&&!sealed.includes(scope.booking));
  const opened=await openConferenceMove(k,token,scope.school,sealed);assert.ok(opened?.kind==='review');
  assert.deepEqual(opened.scope,scope);assert.deepEqual(opened.review,review);assert.deepEqual(opened.epochs,epochs);
  assert.equal(await openConferenceMove(k,'other token',scope.school,sealed),null);
  assert.equal(await openConferenceMove(k,token,id(20),sealed),null);
  assert.equal(await openConferenceMove(k,token,scope.school,(sealed[0]==='a'?'b':'a')+sealed.slice(1)),null);
});

test('post-review link or session loss and failed local claim never dispatch',async()=>{
  let calls=0,writes=0,claims=0;
  assert.deepEqual(await runConferenceMove(review,async()=>review,async()=>{writes++;return{status:201,body:receipt()};},
    async()=>++calls<2,()=>{claims++;return true;},()=>{}),{kind:'unavailable'});
  assert.equal(writes,0);assert.equal(claims,0);
  assert.deepEqual(await runConferenceMove(review,async()=>review,async()=>{writes++;return{status:201,body:receipt()};},
    authorized,()=>false,()=>{}),{kind:'uncertain'});
  assert.equal(writes,0);
});
test('scope-pair epochs block alternate targets and legacy actions while unresolved and stale held after recovery',async()=>{
  const k=randomBytes(32),token='synthetic-pair-guardian';
  const make=async(r:MoveReview)=>{
    const epochs=conferenceMoveEpochs(token,scope,r.target.id);assert.ok(epochs);
    const opened=await openConferenceMove(k,token,scope.school,await sealConferenceMove(k,token,{kind:'review',scope,review:r},epochs));
    assert.ok(opened?.kind==='review');return opened;
  };
  const alternate={...review,target:{...target,id:id(70)},fingerprint:'b'.repeat(64)};
  const first=await make(review),held=await make(alternate);
  assert.ok(claimConferenceMove(token,first));
  assert.equal(conferenceMoveEpochs(token,scope,alternate.target.id),null);
  assert.equal(conferenceMoveBlocked(token,scope.school,scope.child,'cancel',scope.booking),true);
  assert.equal(conferenceMoveBlocked(token,scope.school,scope.child,'book',target.id),true);
  assert.equal(claimConferenceLegacyAction(token,scope.school,scope.child,'cancel',scope.booking),null);
  assert.equal(claimConferenceLegacyAction(token,scope.school,scope.child,'book',target.id),null);
  assert.equal(claimConferenceMove(token,held,Date.now()+60*60_000),false);
  assert.equal(finishConferenceMove(token,held),false);
  const other=claimConferenceLegacyAction(token,scope.school,scope.child,'book',id(90));assert.ok(other);
  finishConferenceLegacyAction(other);
  const independent=conferenceMoveEpochs('other account',scope,target.id);assert.ok(independent);
  assert.equal(finishConferenceMove(token,first),true);
  assert.equal(claimConferenceMove(token,first),false);assert.equal(claimConferenceMove(token,held),false);
  const fresh=await make(alternate);
  assert.ok(claimConferenceMove(token,fresh));assert.equal(finishConferenceMove(token,first),false);
  assert.ok(conferenceMoveBlocked(token,scope.school,scope.child,'cancel',scope.booking));
  assert.ok(finishConferenceMove(token,fresh));
  const heldBeforeOrdinary=await make(review);
  const legacy=claimConferenceLegacyAction(token,scope.school,scope.child,'cancel',scope.booking);assert.ok(legacy);
  assert.equal(conferenceMoveEpochs(token,scope,target.id),null);
  finishConferenceLegacyAction(legacy);
  assert.equal(claimConferenceMove(token,heldBeforeOrdinary),false);
});
test('strict private response rejects duplicate fields, cache, partial, unsupported charset and truncated length',async()=>{
  const headers={'content-type':'application/json','cache-control':'no-store'};
  assert.deepEqual(await readMovePrivateJson(new Response(JSON.stringify(review),{headers})),review);
  for(const [raw,extra,status] of [
    ['{"fingerprint":"a","fingerprint":"b"}',{},200],
    ['{}',{'cache-control':'public, no-store'},200],
    ['{}',{'age':'1'},200],['{}',{'content-range':'bytes 0-1/2'},206],
    ['{}',{'content-type':'application/json; charset=latin-1'},200],
    ['{}',{'content-length':'3'},200],
    [' '.repeat(8193),{},200],
  ] as const){
    await assert.rejects(readMovePrivateJson(new Response(raw,{status,headers:{...headers,...extra}})));
  }
});
test('separate page and action module evaluations share the exact bounded move epoch without bypass',async()=>{
  // Distinct module URL cache entries must exercise independently evaluated
  // modules, not two references to the same import. Use a unique synthetic
  // account key; all persisted/native proof remains outside this local guard.
  const moduleUrl=new URL('../lib/conference-reschedule-ticket.ts',import.meta.url);
  const pageUrl=new URL(moduleUrl),actionUrl=new URL(moduleUrl);
  pageUrl.searchParams.set('synthetic-module','page');
  actionUrl.searchParams.set('synthetic-module','action');
  const page:typeof import('../lib/conference-reschedule-ticket.ts')=await import(pageUrl.href);
  const action:typeof import('../lib/conference-reschedule-ticket.ts')=await import(actionUrl.href);
  assert.notEqual(page.conferenceMoveEpochs,action.conferenceMoveEpochs);
  const k=randomBytes(32),token='synthetic-cross-module-'+randomBytes(16).toString('hex');
  const epochs=page.conferenceMoveEpochs(token,scope,target.id);assert.ok(epochs);
  const selected={kind:'review' as const,scope,review};
  const sealed=await page.sealConferenceMove(k,token,selected,epochs);
  const held=await page.sealConferenceMove(k,token,selected,epochs);
  const opened=await action.openConferenceMove(k,token,scope.school,sealed);
  const competing=await action.openConferenceMove(k,token,scope.school,held);
  assert.ok(opened?.kind==='review'&&competing?.kind==='review');
  assert.deepEqual(opened.epochs,epochs);
  assert.equal(action.claimConferenceMove(token,opened),true);
  assert.equal(page.claimConferenceMove(token,competing),false);
  assert.equal(page.claimConferenceMove(token,opened),false);
  assert.equal(page.conferenceMoveEpochs(token,scope,target.id),null);
  assert.equal(page.claimConferenceLegacyAction(token,scope.school,scope.child,'cancel',scope.booking),null);
  assert.equal(page.finishConferenceMove(token,competing),false);
  assert.equal(page.finishConferenceMove(token,opened),true);
  assert.equal(action.claimConferenceMove(token,opened),false);
  assert.equal(action.claimConferenceMove(token,competing),false);
  const freshEpochs=page.conferenceMoveEpochs(token,scope,target.id);assert.ok(freshEpochs);
  assert.notDeepEqual(freshEpochs,epochs);
  const freshTicket=await page.sealConferenceMove(k,token,selected,freshEpochs);
  const fresh=await action.openConferenceMove(k,token,scope.school,freshTicket);
  assert.ok(fresh?.kind==='review');
  assert.equal(action.claimConferenceMove(token,fresh),true);
  assert.equal(page.finishConferenceMove(token,fresh),true);
});
