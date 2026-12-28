import assert from 'node:assert/strict';
import {test} from 'node:test';
import {observeStaffHelpdeskNote} from '../lib/staff-helpdesk-note-observation.ts';
import {sealStaffHelpdeskMessage} from '../lib/staff-helpdesk-message-review.ts';

const school='0dc243d2-27a9-465a-92c9-1e93b127c3c8',ticket='b4c7274b-5dea-4239-a878-d646570955dd',
  operationId='11286635-08ba-45f0-8b7f-3c69369ec6c1',messageId='ebf18128-763c-48d8-b0d9-1a9663d80628';
const scope={school,ticket},selection={operationId,body:'Fictional original note'};
const key=new Uint8Array(32).fill(7),token='synthetic bearer';
const root='/api/v1/schools/'+school+'/helpdesk',point=root+'/queue/'+ticket,exact=point+'/messages/operations/'+operationId;
const members=[{id:school,slug:'fictional',displayName:'Fictional school',permissions:['helpdesk.queue.read','helpdesk.queue.manage']}];
const caps={canRead:true,canManage:true,canConfigure:false};
const row={id:ticket,state:'IN_PROGRESS',revision:1,assignedToMe:true,categoryId:messageId,categoryLabel:'Fictional category',
  title:'Fictional ticket',body:'Fictional ticket detail',resolution:null,createdAt:'2026-11-27T09:30:00Z',closedAt:null};
const receipt={schoolId:school,ticketId:ticket,operationId,messageId,sequence:4,body:selection.body};
const json=(value:unknown,status=200,cache='no-store')=>new Response(JSON.stringify(value),{status,headers:{'Content-Type':'application/json','Cache-Control':cache}});
type Override=(path:string,seen:string[])=>Response|undefined;
function harness(override?:Override){
  const seen:string[]=[];let current:string|null=token;
  return {seen,rotate:()=>{current='different bearer';},deps:{key:()=>key,currentToken:async()=>current,read:async(path:string,bearer:string)=>{
    assert.equal(bearer,token);seen.push(path);
    const custom=override?.(path,seen);if(custom)return custom;
    if(path==='/api/v1/me/schools')return json(members);
    if(path===root+'/capabilities')return json(caps);
    if(path===point)return json(row);
    if(path===exact)return json(receipt);
    throw Error('Unexpected observation path');
  }}};
}
const sealed=(attempt:0|1=1)=>sealStaffHelpdeskMessage(key,token,scope,selection,attempt);
test('observation returns boolean only and reads one exact operation with current private grants, capability and assignment reproof',async()=>{
  const h=harness();
  assert.equal(await observeStaffHelpdeskNote(h.deps,scope,await sealed()),true);
  const proof=['/api/v1/me/schools',root+'/capabilities',point,'/api/v1/me/schools'];
  assert.deepEqual(h.seen,[...proof,exact,...proof]);
});
test('initial write review, wrong scope and stale bearer cannot dispatch an observation',async()=>{
  const h=harness();
  assert.equal(await observeStaffHelpdeskNote(h.deps,scope,await sealed(0)),false);
  assert.equal(await observeStaffHelpdeskNote(h.deps,{school,ticket:messageId},await sealed()),false);
  h.rotate();
  assert.equal(await observeStaffHelpdeskNote(h.deps,scope,await sealed()),false);
  assert.deepEqual(h.seen,[]);
});
test('absent, malformed, partial, non-private or mismatching observations remain neutral',async()=>{
  const altered=[
    json(receipt,404),json(receipt,206),json(receipt,200,'no-cache'),
    json({...receipt,operationId:messageId}),json({...receipt,body:'Different body'}),
    json({...receipt,schoolId:messageId}),json({...receipt,ticketId:messageId}),
    json({...receipt,sequence:1001}),json({...receipt,messageId:'invalid'}),
    json({...receipt,actor:'excluded'}),new Response(JSON.stringify(receipt).replace('"sequence":4','"sequence":4,"sequence":4'),
      {headers:{'Content-Type':'application/json','Cache-Control':'no-store'}}),
    new Response(JSON.stringify(receipt).replace('"sequence":4','"sequence":4.0'),
      {headers:{'Content-Type':'application/json','Cache-Control':'no-store'}}),
  ];
  for(const response of altered){
    const h=harness(path=>path===exact?response:undefined);
    assert.equal(await observeStaffHelpdeskNote(h.deps,scope,await sealed()),false);
    assert.equal(h.seen.filter(path=>path===exact).length,1);
  }
});
test('lost current grant or assignment prevents exact observation and late loss redacts a matching read',async()=>{
  for(const late of [false,true]){
    for(const loss of ['grant','capability','assignment']){
      const h=harness((path,seen)=>{
        if(late&&!seen.includes(exact))return undefined;
        if(loss==='grant'&&path==='/api/v1/me/schools')return json([{...members[0],permissions:['helpdesk.queue.read']}]);
        if(loss==='capability'&&path===root+'/capabilities')return json({...caps,canManage:false});
        if(loss==='assignment'&&path===point)return json({...row,assignedToMe:false});
      });
      assert.equal(await observeStaffHelpdeskNote(h.deps,scope,await sealed()),false);
      assert.equal(h.seen.filter(path=>path===exact).length,late?1:0);
    }
  }
});
test('bearer rotation during the exact receipt read cannot return evidence or issue further calls',async()=>{
  const h=harness(path=>{if(path===exact){h.rotate();return json(receipt);}});
  assert.equal(await observeStaffHelpdeskNote(h.deps,scope,await sealed()),false);
  assert.equal(h.seen.at(-1),exact);
});
