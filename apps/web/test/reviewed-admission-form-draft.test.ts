import assert from 'node:assert/strict';
import {test} from 'node:test';
import {randomBytes} from 'node:crypto';
import {createReviewedFormLifecycle,reviewedFormFields,reviewedFormBasis,reviewedFormReceipt} from '../lib/reviewed-admission-form-draft-contracts.ts';
import {exactReviewedFormWire,sealReviewedForm,openReviewedForm,claimReviewedForm,finishReviewedForm,runReviewedForm} from '../lib/reviewed-admission-form-draft.ts';

const school='ad220001-0000-4000-8000-000000000001',pipeline='ad220001-0000-4000-8000-000000000002',id='ad220001-0000-4000-8000-000000000003';
const fields=reviewedFormFields.parse({pipelineId:pipeline,formKey:'synthetic-intake',title:'Synthetic intake',guidance:'Choose one',
  questions:[{key:'q-one',label:'Synthetic option',required:true,options:['One','Two']}]});
const basis=reviewedFormBasis.parse({school,slug:'synthetic-school',displayName:'Synthetic school',pipelineLabel:'Synthetic pipeline',fields});
const receipt=reviewedFormReceipt.parse({...fields,id,enabled:false,revision:0});
const headers={'cache-control':'no-store','content-type':'application/json'};
const reply=(value:unknown,status=200,override:Record<string,string>={})=>new Response(JSON.stringify(value),{status,headers:{...headers,...override}});
const raw=(value:string,status=200,override:Record<string,string>={})=>new Response(value,{status,headers:{...headers,...override}});

test('canonical exact ordered input rejects normalization, duplicate fields and malformed question types',()=>{
  for(const bad of [{...fields,title:' Synthetic intake'},{...fields,guidance:'Line\nBreak'},{...fields,enabled:false},
    {...fields,questions:[...fields.questions,...fields.questions]},{...fields,questions:[{...fields.questions[0],required:'true'}]},
    {...fields,questions:[{...fields.questions[0],options:['One','One']}]}])
    assert.equal(reviewedFormFields.safeParse(bad).success,false);
});
test('exact private receipt and known point reject malformed or stale framing and fields',async()=>{
  assert.deepEqual(await exactReviewedFormWire(reply(receipt,201),201),receipt);
  assert.deepEqual(await exactReviewedFormWire(reply(receipt),200),receipt);
  for(const response of [reply(receipt,200),reply(receipt,201,{'cache-control':'public'}),reply(receipt,201,{'content-range':'bytes 0-9/10'}),
    reply(receipt,201,{'cache-control':'no-store,no-store'}),reply(receipt,201,{'content-type':'text/html'}),reply(receipt,201,{'age':'2'}),
    reply({...receipt,enabled:true},201),reply({...receipt,revision:1},201),reply({...receipt,extra:true},201),
    raw(JSON.stringify(receipt).replace('"revision":0','"revision":0.0'),201),
    raw(JSON.stringify(receipt).replace('"key":"q-one"','"key":"q-two","key":"q-one"'),201),
    raw(JSON.stringify(receipt).replace('"revision":0','"revi\\u0073ion":0'),201),
    raw(' '.repeat(32769),201)])await assert.rejects(exactReviewedFormWire(response,201));
});
test('encrypted review binds exact bearer and school, tampering cannot authorize',async()=>{
  const key=randomBytes(32),token='synthetic-bearer';
  const ticket=await sealReviewedForm(key,token,basis);
  assert.deepEqual(await openReviewedForm(key,token,school,ticket),basis);
  assert.equal(await openReviewedForm(key,'rotated',school,ticket),null);
  assert.equal(await openReviewedForm(key,token,pipeline,ticket),null);
  assert.equal(await openReviewedForm(key,token,school,ticket.slice(0,-3)+'xxx'),null);
});
test('one process-local claim spans same school and form key, even after settlement',()=>{
  const key=randomBytes(32),first=claimReviewedForm(key,'one',basis);assert.ok(first);
  assert.equal(claimReviewedForm(key,'one',basis),null);
  finishReviewedForm(first);assert.equal(claimReviewedForm(key,'one',basis),null);
  assert.equal(claimReviewedForm(key,'one',{...basis,fields:{...fields,title:'Changed title'}}),null);
  const other=claimReviewedForm(key,'two',basis);assert.ok(other);finishReviewedForm(other);
});
function fixture(options:{authority?:()=>boolean;post?:()=>Promise<Response>;point?:()=>Promise<Response>;denyClaim?:boolean}={}){
  let proofs=0,writes=0,points=0,finished=0,claims=0,known='';
  return {run:()=>runReviewedForm(basis,{fresh:async()=>{proofs++;return options.authority?.()??true;},
    claim:()=>{claims++;return options.denyClaim?null:{id:'synthetic',owner:Symbol()};},finish:()=>{finished++;},
    post:async()=>{writes++;return options.post?options.post():reply(receipt,201);},point:async(id)=>{known=id;points++;return options.point?options.point():reply(receipt);}}),
    counts:()=>({proofs,writes,points,finished,claims,known})};
}
test('recorded requires one exact private 201 then only the ID returned by receipt and current authorization',async()=>{
  const f=fixture();assert.equal(await f.run(),'recorded');assert.deepEqual(f.counts(),{proofs:3,writes:1,points:1,finished:1,claims:1,known:id});
});
test('denied current authority or spent claim sends no request',async()=>{
  const a=fixture({authority:()=>false});assert.equal(await a.run(),'not-sent');assert.equal(a.counts().writes,0);
  const b=fixture({denyClaim:true});assert.equal(await b.run(),'not-sent');assert.equal(b.counts().writes,0);
});
test('lost or mismatching receipt never triggers a guessed point or retry',async()=>{
  for(const post of [async()=>{throw Error('Synthetic response lost');},async()=>reply({...receipt,title:'Different'},201),async()=>reply(receipt,201,{'cache-control':'public'})]){
    const f=fixture({post});assert.equal(await f.run(),'uncertain');assert.equal(f.counts().writes,1);assert.equal(f.counts().points,0);assert.equal(f.counts().finished,1);
  }
});
test('known point mismatch and late authority loss remain uncertain without resend',async()=>{
  const f=fixture({point:async()=>reply({...receipt,questions:[]})});assert.equal(await f.run(),'uncertain');assert.equal(f.counts().writes,1);assert.equal(f.counts().points,1);
  let proofs=0;const late=fixture({authority:()=>++proofs<2});assert.equal(await late.run(),'uncertain');assert.equal(late.counts().points,0);
  proofs=0;const final=fixture({authority:()=>++proofs<3});assert.equal(await final.run(),'uncertain');assert.equal(final.counts().writes,1);assert.equal(final.counts().points,1);
});


test('hidden or closed review cannot dispatch or revive a held response',async()=>{
  const gate=createReviewedFormLifecycle();gate.mount();
  assert.equal(gate.begin(false),null);
  const first=gate.begin(true);assert.notEqual(first,null);
  assert.equal(gate.begin(true),null);
  let resolve!:()=>void,revived=0,writes=0;
  const pending=new Promise<void>(done=>{resolve=done;}).then(()=>{
    if(gate.accepts(first!,true)){revived++;writes++;}
    gate.finish(first!);
  });
  gate.close();
  assert.equal(gate.begin(true),null);resolve();await pending;
  assert.equal(revived,0);assert.equal(writes,0);assert.equal(gate.begin(true),null);
});

test('held confirmation closes synchronously without a later settlement or extra write',async()=>{
  const gate=createReviewedFormLifecycle();gate.mount();
  const initial=gate.begin(true);assert.notEqual(initial,null);
  assert.equal(gate.accepts(initial!,true),true);gate.finish(initial!);
  const confirmation=gate.begin(true);assert.notEqual(confirmation,null);
  let writes=1,settled=0,resolve!:()=>void;
  const pending=new Promise<void>(done=>{resolve=done;}).then(()=>{
    if(gate.accepts(confirmation!,true))settled++;
    gate.finish(confirmation!);
  });
  gate.close();
  if(gate.begin(true)!==null)writes++;
  resolve();await pending;
  gate.unmount();gate.mount();
  assert.equal(settled,0);assert.equal(writes,1);assert.equal(gate.begin(true),null);
});


test('normal confirmation settlement closes the gate before stale control handlers can dispatch',()=>{
  const gate=createReviewedFormLifecycle();gate.mount();
  const confirmation=gate.begin(true);assert.notEqual(confirmation,null);
  assert.equal(gate.accepts(confirmation!,true),true);
  // Settle closes before rendering the result or clearing busy state.
  gate.close();
  assert.equal(gate.begin(true),null);
  gate.finish(confirmation!);
  assert.equal(gate.begin(true),null);
});
