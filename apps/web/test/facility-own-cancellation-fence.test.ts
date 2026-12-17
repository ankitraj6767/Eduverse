import assert from 'node:assert/strict';
import {test} from 'node:test';
import {ownCancellationStep,type OwnCancellationFence,type OwnCancellationStep} from '../lib/facility-own-cancellation-fence.ts';

const target={school:'school',category:'category',facility:'room',reservation:'reservation'};
const other={...target,reservation:'other'};
const review={selection:'own-ticket',startsAt:'time A',endsAt:'time B',timezone:'Zone'};
function parent(){
  let current:OwnCancellationFence|undefined;
  return {send(step:OwnCancellationStep){const next=ownCancellationStep(current,step);if(next===current)return false;current=next;return true;},
    get value(){return current;}};
}
function open(row:ReturnType<typeof parent>,attempt=1){
  assert.equal(row.send({type:'review',target,attempt}),true);
  assert.equal(row.send({type:'review-ready',attempt,review}),true);
}

test('deferred write survives result-child removal and rejects old and new re-entry until exact proof',async()=>{
  const state=parent();
  let writes=0, settle:(verified:boolean)=>void=()=>assert.fail('No write pending');
  function mount(attempt:number){
    return async()=>{
      if(!state.send({type:'submit',attempt}))return false;
      ++writes;
      const verified=await new Promise<boolean>(resolve=>{settle=resolve;});
      state.send({type:'write-result',attempt,verified});
      return true;
    };
  }
  open(state);
  const deferred=mount(1)();
  assert.equal(state.value?.kind,'submitting');
  assert.equal(state.send({type:'close-review',attempt:1}),false);
  assert.equal(state.send({type:'review',attempt:2,target:other}),false);
  assert.equal(await mount(1)(),false);
  // The owned row/child was removed; also model a BFCache hide with a new row instance.
  state.send({type:'hide'});
  assert.deepEqual(state.value,{kind:'unconfirmed',attempt:1,target});
  assert.equal(await mount(2)(),false);
  assert.equal(state.send({type:'review',attempt:2,target}),false);
  settle(false);
  await deferred;
  assert.equal(state.send({type:'check',attempt:1}),true);
  assert.equal(state.send({type:'check-result',attempt:2,verified:true}),false);
  assert.equal(state.send({type:'check-result',attempt:1,verified:false}),true);
  assert.equal(state.send({type:'review',attempt:2,target}),false);
  assert.equal(state.send({type:'check',attempt:1}),true);
  assert.equal(state.send({type:'check-result',attempt:1,verified:true}),true);
  assert.equal(state.value,undefined);
  assert.equal(writes,1);
});

test('an abandoned pre-write review or late unverified result cannot clear another exact attempt',()=>{
  const state=parent();
  state.send({type:'review',attempt:1,target});
  assert.equal(state.send({type:'close-review',attempt:1}),false);
  state.send({type:'hide'}); // no native write ever started
  open(state,2);
  assert.equal(state.send({type:'review-ready',attempt:1,review}),false);
  assert.equal(state.send({type:'close-review',attempt:2}),true);
  open(state,3);
  state.send({type:'submit',attempt:3});
  assert.equal(state.send({type:'write-result',attempt:1,verified:true}),false);
  assert.equal(state.send({type:'write-result',attempt:3,verified:true}),true);
  assert.equal(state.value,undefined);
});
