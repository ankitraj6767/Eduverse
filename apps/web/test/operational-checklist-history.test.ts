import assert from 'node:assert/strict';
import {test} from 'node:test';
import {parseChecklistHistory,readWholeChecklistJson,UnverifiedChecklistHistory} from '../lib/operational-checklist-history.ts';

const code='SHARED_AREAS_READY';
const run={id:'a7000010-0000-4000-8000-000000000001',kind:'OPENING',day:'2090-04-03',templateVersion:1,state:'CLOSED' as const,
  revision:15,items:[{code,checked:true}]};
const meta={id:run.id,kind:run.kind,day:run.day,templateVersion:run.templateVersion,state:run.state,revision:run.revision};
const changes=Array.from({length:13},(_,i)=>({revision:i+2,code,checked:i%2===0}));
const first={...meta,changes:changes.slice(0,12),nextAfter:13};
const final={...meta,changes:changes.slice(12),nextAfter:null};
const whole=(value:unknown,status=200,headers:Record<string,string>={})=>
  Response.json(value,{status,headers:{'Cache-Control':'no-store',...headers}});

test('exact history retains check, undo and check until the frozen current revision and continues one bounded page at a time',async()=>{
  const begin=parseChecklistHistory(await readWholeChecklistJson(whole(first)),run);
  assert.deepEqual(begin.changes.slice(0,3).map(x=>x.checked),[true,false,true]);
  assert.equal(begin.nextAfter,13);
  assert.deepEqual(parseChecklistHistory(await readWholeChecklistJson(whole(final)),run,13),{
    changes:[{revision:14,code,checked:true}],nextAfter:null,
  });
});

test('missing, out-of-order, wrong-scope or conflicting terminal evidence is not a whole history',()=>{
  for(const page of [
    {...first,changes:[]}, {...first,nextAfter:null}, {...first,id:'other run'}, {...first,day:'2090-04-02'},
    {...first,templateVersion:2}, {...first,revision:14}, {...first,changes:first.changes.slice().reverse()},
    {...first,changes:[{...changes[0],actor:'out-of-scope'},...first.changes.slice(1)]},
    {...first,changes:[{...changes[0],code:'LOST_PROPERTY_STORED'},...first.changes.slice(1)]},
  ]) assert.throws(()=>parseChecklistHistory(page,run),UnverifiedChecklistHistory);
  assert.throws(()=>parseChecklistHistory({...final,changes:[{...final.changes[0],checked:false}]},run,13),UnverifiedChecklistHistory);
  assert.throws(()=>parseChecklistHistory(final,run,14),UnverifiedChecklistHistory);
  const unopened={...meta,state:'OPEN' as const,revision:1,changes:[],nextAfter:null};
  assert.deepEqual(parseChecklistHistory(unopened,{...run,state:'OPEN',revision:1}),{changes:[],nextAfter:null});
});

test('read rejects matching-shaped partial, ranged, nonprivate or invalid transport before choosing a page',async()=>{
  for(const response of [
    whole(first,206),whole(first,200,{'Content-Range':'items 0-11/13'}),whole(first,200,{'Cache-Control':'max-age=4'}),
    whole(first,200,{'Content-Type':'text/plain'}),whole({body:'x'.repeat(12_289)}),new Response(null,{status:404}),
    new Response('{ broken',{headers:{'Cache-Control':'no-store','Content-Type':'application/json'}}),
  ]) await assert.rejects(readWholeChecklistJson(response),UnverifiedChecklistHistory);
  assert.deepEqual(await readWholeChecklistJson(whole(final)),final);
});
