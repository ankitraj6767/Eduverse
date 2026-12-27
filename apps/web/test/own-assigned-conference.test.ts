import assert from 'node:assert/strict';
import {test} from 'node:test';
import {readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {compileFunction} from 'node:vm';
import ts from 'typescript';
import {createElement,type ReactNode} from 'react';
import {renderToStaticMarkup} from 'react-dom/server';
import * as contracts from '../lib/own-assigned-conference-contracts.ts';
import * as wire from '../lib/custom-page-private-wire.ts';

const external=createRequire(import.meta.url);
function load<T>(path:string,dependencies:Record<string,unknown>){
  const source=new URL(path,import.meta.url);
  const {outputText,diagnostics}=ts.transpileModule(readFileSync(source,'utf8'),{fileName:source.pathname,reportDiagnostics:true,
    compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,esModuleInterop:true}});
  assert.deepEqual(diagnostics,[]);
  const exports={} as T;
  compileFunction(outputText,['require','exports'])((id:string)=>{
    assert.ok(Object.hasOwn(dependencies,id),'Unexpected dependency '+id);return dependencies[id];
  },exports);return exports;
}
const token='synthetic-own-only',uid=(n:number)=>'ebc13000-0000-4000-8000-'+String(n).padStart(12,'0'),
  schoolId=uid(1),yearId=uid(2),classId=uid(3),scope={schoolId,yearId,classId};
const grant=contracts.OWN_CONFERENCE_GRANT,manager='conferences.slots.manage';
const member={id:schoolId,slug:'synthetic-school',displayName:'Synthetic school',permissions:[grant,manager]};
const group={yearId,classId,yearLabel:'Synthetic year',label:'Assigned class',section:'A',startsOn:'2027-01-01',
  endsOn:'2028-12-31',attendanceAvailable:false,canMarkAttendance:false};
const item=(n=10)=>({id:uid(n),label:'Withheld slot label',facilitatorLabel:'Withheld facilitator label',
  startsAt:'2028-02-29T10:00:00+05:30',endsAt:'2028-02-29T10:20:00+05:30',timezone:'Asia/Kolkata',
  state:'OPEN',revision:0,reserved:false});
const root='/api/v1/schools/'+schoolId,assignment=root+'/my-classes',capability=root+'/conference-capabilities',
  own=contracts.ownConferenceApiPath(scope),headers={'cache-control':'no-store'};
type Options={members?:unknown;assignments?:unknown;cap?:()=>Response;slots?:()=>Response;
  lateGrant?:boolean;lateAssignment?:boolean;lateModule?:boolean;lateToken?:boolean;lateGroup?:boolean;after?:string};
function fixture(options:Options={}){
  let seen=false;const calls:string[]=[];
  const response=async(path:string,received:string,body?:unknown,method='GET')=>{
    assert.equal(received,token);assert.equal(method,'GET');assert.equal(body,undefined);calls.push(path);
    if(path==='/api/v1/me/schools')return Response.json(options.members??[{...member,
      permissions:seen&&options.lateGrant?[manager]:member.permissions}],{headers});
    if(path===assignment)return Response.json(options.assignments??(seen&&options.lateAssignment?[]:[seen&&options.lateGroup?{...group,label:'Changed'}:group]),{headers});
    if(path===capability)return seen&&options.lateModule?Response.json({},{status:403,headers}):
      options.cap?.()??Response.json({canPlanForOthers:true,timezone:'Asia/Kolkata'},{headers});
    assert.equal(path,contracts.ownConferenceApiPath(scope,options.after));
    seen=true;return options.slots?.()??Response.json([item()],{headers});
  };
  const helper=load<typeof import('../lib/own-assigned-conference-api.ts')>('../lib/own-assigned-conference-api.ts',{
    'server-only':{},zod:external('zod'),'./api':{response},'./auth':{sessionToken:async()=>seen&&options.lateToken?'replacement-token':token},
    './custom-page-private-wire':wire,'./own-assigned-conference-contracts':contracts,
  });
  return {helper,calls,slotCount:()=>calls.filter(p=>p.includes('/my-conference-slots?')).length};
}
test('dual granted staff still read only the exact own recorded slots and reprove before disclosure',async()=>{
  const f=fixture(),view=await f.helper.readOwnConferenceSchedule(token,member,scope);
  assert.deepEqual(view.slots,[{startsAt:'2028-02-29T04:30:00.000Z',endsAt:'2028-02-29T04:50:00.000Z',
    timezone:'Asia/Kolkata',state:'Recorded open'}]);
  assert.equal(view.next,undefined);
  assert.deepEqual(f.calls,['/api/v1/me/schools',assignment,capability,'/api/v1/me/schools',own,
    '/api/v1/me/schools',assignment,capability,'/api/v1/me/schools']);
});
test('route discovery uses the same bounded literal membership proof, never the legacy membership API',async()=>{
  const f=fixture();assert.equal((await f.helper.openOwnConferenceSchool(token,schoolId)).id,schoolId);
  assert.deepEqual(f.calls,['/api/v1/me/schools']);
  const denied=fixture({members:[{...member,permissions:[manager]}]});
  await assert.rejects(denied.helper.openOwnConferenceSchool(token,schoolId));assert.equal(denied.slotCount(),0);
});
test('manager-only, wrong school or malformed cursor cannot start own scope',async()=>{
  const f=fixture();
  await assert.rejects(f.helper.readOwnConferenceSchedule(token,{...member,permissions:[manager]},scope));
  await assert.rejects(f.helper.readOwnConferenceSchedule(token,member,{...scope,schoolId:uid(90)}));
  await assert.rejects(f.helper.readOwnConferenceSchedule(token,member,scope,'unreviewed'));
  assert.deepEqual(f.calls,[]);
});
for(const [name,options] of Object.entries({
  revoked:{members:[{...member,permissions:[manager]}]},duplicateMember:{members:[member,member]},
  unknownSchool:{members:[{...member,id:uid(90)}]},extraMemberField:{members:[{...member,extra:true}]},
  duplicateGrant:{members:[{...member,permissions:[grant,grant]}]},unassigned:{assignments:[]},
  duplicateAssignment:{assignments:[group,group]},ambiguousYear:{assignments:[group,{...group,classId:uid(4),yearLabel:'Other'}]},
  moduleOff:{cap:()=>Response.json({},{status:403,headers})},malformedCapability:{cap:()=>Response.json({canPlanForOthers:'yes',timezone:'UTC'},{headers})},
})){
  test(name+' denies own slot fetch',async()=>{
    const f=fixture(options);await assert.rejects(f.helper.readOwnConferenceSchedule(token,member,scope));assert.equal(f.slotCount(),0);
  });
}
for(const [name,slots] of Object.entries({
  extra:()=>Response.json([{...item(),bookingId:uid(99)}],{headers}),
  duplicateKey:()=>new Response(JSON.stringify([item()]).replace('"revision":0','"revision":0,"revision":1'),{headers:{...headers,'content-type':'application/json'}}),
  decimalRevision:()=>new Response(JSON.stringify([item()]).replace('"revision":0','"revision":0.0'),{headers:{...headers,'content-type':'application/json'}}),
  unordered:()=>Response.json([item(12),item(11)],{headers}),duplicateSlot:()=>Response.json([item(),item()],{headers}),
  impossibleReserved:()=>Response.json([{...item(),state:'CANCELLED',reserved:true}],{headers}),
  nonMinute:()=>Response.json([{...item(),startsAt:'2028-02-29T10:00:01+05:30'}],{headers}),
  invalidDate:()=>Response.json([{...item(),startsAt:'2028-02-30T10:00:00+05:30'}],{headers}),
  duration:()=>Response.json([{...item(),endsAt:'2028-02-29T10:05:00+05:30'}],{headers}),
  zone:()=>Response.json([{...item(),timezone:'<script>'}],{headers}),uncached:()=>Response.json([item()]),
  contradictoryCache:()=>Response.json([item()],{headers:{'cache-control':'no-store, public'}}),
  partial:()=>Response.json([item()],{status:206,headers}),range:()=>Response.json([item()],{headers:{...headers,'content-range':'0-1/2'}}),
  aged:()=>Response.json([item()],{headers:{...headers,'age':'1'}}),
  oversized:()=>Response.json([{...item(),label:'x'.repeat(17_000)}],{headers}),
  tooMany:()=>Response.json(Array.from({length:22},(_,i)=>item(i+10)),{headers}),
})){
  test(name+' invalid wire never returns private evidence',async()=>{
    const f=fixture({slots});await assert.rejects(f.helper.readOwnConferenceSchedule(token,member,scope));assert.equal(f.slotCount(),1);
  });
}
for(const name of ['lateGrant','lateAssignment','lateModule','lateToken','lateGroup'] as const){
  test(name+' after slot response discards the entire page',async()=>{
    const f=fixture({[name]:true});await assert.rejects(f.helper.readOwnConferenceSchedule(token,member,scope));assert.equal(f.slotCount(),1);
  });
}
test('strict UUID page cursor advances by last visible wire row, not chronological sort or lookahead',async()=>{
  const rows=Array.from({length:21},(_,i)=>item(20+i));
  rows[0]={...rows[0],startsAt:'2028-02-29T12:00:00+05:30',endsAt:'2028-02-29T12:20:00+05:30'};
  const f=fixture({after:uid(19),slots:()=>Response.json(rows,{headers})});
  const view=await f.helper.readOwnConferenceSchedule(token,member,scope,uid(19));
  assert.equal(view.slots.length,20);assert.equal(view.next,uid(39));
  assert.equal(view.slots.at(-1)?.startsAt,'2028-02-29T06:30:00.000Z');
  const stale=fixture({after:uid(20),slots:()=>Response.json(rows,{headers})});
  await assert.rejects(stale.helper.readOwnConferenceSchedule(token,member,scope,uid(20)));
});
test('authorized empty differs from unavailable and recorded reserved/cancelled are neutral',async()=>{
  const f=fixture({slots:()=>Response.json([],{headers})});
  assert.deepEqual((await f.helper.readOwnConferenceSchedule(token,member,scope)).slots,[]);
  const other=fixture({slots:()=>Response.json([{...item(),reserved:true},{...item(11),state:'CANCELLED'}],{headers})});
  assert.deepEqual((await other.helper.readOwnConferenceSchedule(token,member,scope)).slots.map(row=>row.state),['Recorded reserved','Cancelled']);
});
test('private page renders minimized original recorded times only, never slot labels or action controls',async()=>{
  const f=fixture();
  const page=load<typeof import('../app/workspace/[schoolId]/my-classes/conference-schedule/page.tsx')>(
    '../app/workspace/[schoolId]/my-classes/conference-schedule/page.tsx',{
      'react/jsx-runtime':external('react/jsx-runtime'),'next/navigation':{notFound:()=>{throw Error('not-found');}},
      '../../../../../lib/auth':{sessionToken:async()=>token},
      '../../../../../lib/own-assigned-conference-contracts':contracts,'../../../../../lib/own-assigned-conference-api':f.helper,
      '../../homework/frame':{HomeworkFrame:({children,beforeMain,title}:{children:ReactNode;beforeMain:ReactNode;title:string})=>
        createElement('main',null,beforeMain,createElement('h1',null,title),children)},
      './retained-guard':{OwnConferenceRetainedGuard:()=>createElement('span',{'data-retained-guard':'true'})},
    });
  const props={params:Promise.resolve({schoolId}),searchParams:Promise.resolve({year:yearId,class:classId})};
  const markup=renderToStaticMarkup(await page.default(props));
  assert.match(markup,/My recorded conference slots/);assert.match(markup,/2028-02-29 04:30 UTC/);
  assert.match(markup,/Recorded timezone: Asia\/Kolkata/);assert.match(markup,/Recorded open/);
  assert.match(markup,/data-retained-guard/);assert.doesNotMatch(markup,/Withheld slot label|Withheld facilitator label|<form|<button|bookingId/);
  await assert.rejects(page.default({...props,searchParams:Promise.resolve({year:yearId,class:classId,facilitator:uid(10)})}),/not-found/);
  assert.equal(f.slotCount(),1);
});
