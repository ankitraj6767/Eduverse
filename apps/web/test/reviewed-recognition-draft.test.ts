import assert from 'node:assert/strict';
import test from 'node:test';
import {claimRecognition,finishRecognition,matchesReview,openRecognition,reviewedBasis,reviewedInput,reviewWire,runRecognition,sealRecognition} from '../lib/reviewed-recognition-draft.ts';
const scope={schoolId:'de71de01-2db0-4bb6-9235-47f38c5a99b7',studentId:'de71de01-2db0-4bb6-9235-47f38c5a99b8'};
const input={academicYearId:'de71de01-2db0-4bb6-9235-47f38c5a99b9',kind:'TEAMWORK',title:'Synthetic positive teamwork'} as const;
const placement={academicYearId:input.academicYearId,academicYearLabel:'2090',classLabel:'Synthetic class',section:'A'};
const day='2090-01-10',operationId='de71de01-2db0-4bb6-9235-47f38c5a99ba',id='de71de01-2db0-8bb6-9235-47f38c5a99bb',expectedFingerprint='a'.repeat(64);
const b=reviewedBasis.parse({scope,input,placement,day,operationId,expectedFingerprint,canRead:true});
const review={academicYearLabel:placement.academicYearLabel,classLabel:placement.classLabel,section:'A',schoolDay:day,kind:input.kind,title:input.title,operationId,expectedFingerprint};
const receipt={id,state:'DRAFT',revision:0,operationId,intentFingerprint:expectedFingerprint};
const point={id,state:'DRAFT',revision:0,kind:input.kind,title:input.title,academicYearLabel:'2090',classLabel:'Synthetic class',section:'A',recordedOn:day,releasedOn:null};
const wire=(v:unknown,status:number,cache='no-store')=>new Response(JSON.stringify(v),{status,headers:{'content-type':'application/json','cache-control':cache}});
const key=new Uint8Array(32).fill(17);
test('exact strict private review binds school day, title, kind and placement labels',()=>{
  assert.equal(matchesReview(input,placement,day,reviewWire.parse(review)),true);
  assert.equal(matchesReview(input,placement,day,reviewWire.parse({...review,schoolDay:'2090-01-11'})),false);
  assert.equal(reviewWire.safeParse({...review,learnerName:'Synthetic hidden'}).success,false);
  assert.equal(reviewedInput.safeParse({...input,title:' Outer whitespace'}).success,false);
});
test('encrypted selection is bound to same current bearer and exact scope',async()=>{
  const ticket=await sealRecognition(key,'fictional-a',b);
  assert.deepEqual(await openRecognition(key,'fictional-a',scope,ticket),b);
  assert.equal(await openRecognition(key,'fictional-b',scope,ticket),null);
  assert.equal(await openRecognition(key,'fictional-a',{...scope,studentId:scope.schoolId},ticket),null);
});
test('process fence cannot claim same exact operation twice',()=>{
  const claim=claimRecognition(key,'fence-test',b);assert.ok(claim);
  assert.equal(claimRecognition(key,'fence-test',b),null);finishRecognition(claim);
  assert.equal(claimRecognition(key,'fence-test',b),null);
});
function dependencies(overrides:Partial<Parameters<typeof runRecognition>[1]>={}){
  let posts=0,points=0,finished=0;const deps={fresh:async()=>true,claim:()=>({id:'synthetic',owner:Symbol()}),finish:()=>{finished++;},
    post:async()=>{posts++;return wire(receipt,201);},point:async(requested:string)=>{points++;assert.equal(requested,id);return wire(point,200);},...overrides};
  return {deps,counts:()=>[posts,points,finished]};
}
test('one confirmation uses only exact known receipt point when read authority exists',async()=>{
  const d=dependencies();assert.equal(await runRecognition(b,d.deps),'observed');assert.deepEqual(d.counts(),[1,1,1]);
});
test('draft-only authority does not request record reads',async()=>{
  const d=dependencies();assert.equal(await runRecognition({...b,canRead:false},d.deps),'recorded');assert.deepEqual(d.counts(),[1,0,1]);
});
test('stale review or duplicate claim sends nothing',async()=>{
  for(const extra of [{fresh:async()=>false},{claim:()=>null}]){const d=dependencies(extra);assert.equal(await runRecognition(b,d.deps),'not-sent');assert.deepEqual(d.counts(),[0,0,0]);}
});
test('unverified receipt and post interruption stay uncertain and do not read or retry',async()=>{
  for(const post of [async()=>wire(receipt,201,'public'),async()=>wire({...receipt,intentFingerprint:'b'.repeat(64)},201),async()=>{throw Error('synthetic interruption');}]){
    const d=dependencies({post});assert.equal(await runRecognition(b,d.deps),'uncertain');assert.deepEqual(d.counts(),[0,0,1]);
  }
});
test('wrong exact point or lost current authority remains uncertain',async()=>{
  const d=dependencies({point:async()=>wire({...point,title:'Changed'},200)});assert.equal(await runRecognition(b,d.deps),'uncertain');
  let checks=0;const loss=dependencies({fresh:async()=>++checks===1});
  assert.equal(await runRecognition(b,loss.deps),'uncertain');assert.deepEqual(loss.counts(),[1,0,1]);
});
