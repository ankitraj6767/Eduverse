import assert from 'node:assert/strict';
import {test} from 'node:test';
import {readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {compileFunction} from 'node:vm';
import ts from 'typescript';
import {createElement,type ReactNode} from 'react';
import {renderToStaticMarkup} from 'react-dom/server';
import * as contracts from '../lib/class-participation-contracts.ts';
import * as activity from '../lib/class-activity-contracts.ts';
import * as common from '../lib/contracts.ts';
import * as history from '../lib/class-activity-history-contracts.ts';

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
const token='fixture-bound-only',schoolId='cab10000-0000-4000-8000-000000000001',yearId='cab10000-0000-4000-8000-000000000002',
  classId='cab10000-0000-4000-8000-000000000003',studentId='cab10000-0000-4000-8000-000000000004';
const day=contracts.schoolToday('UTC')!,scope=contracts.participationScope.parse({schoolId,yearId,classId,day,category:'ART'});
const group={yearId,classId,yearLabel:'Synthetic year',label:'Synthetic group',section:'A',startsOn:'1900-01-01',endsOn:'9999-12-31',
  attendanceAvailable:false,canMarkAttendance:false};
const permissions=['students.read','class_activities.read','class_activity_participation.read'];
const member={id:schoolId,displayName:'Synthetic school',slug:'test-school',permissions};
const student={id:studentId,studentNumber:'S-025',displayName:'Synthetic learner'};
const prefix='/api/v1/schools/'+schoolId+'/academic-years/'+yearId+'/classes/'+classId;
const marker=prefix+'/activity-log/'+day+'/ART/students/'+studentId+'/participation';
const headers={'cache-control':'no-store'};
type Options={missingGrant?:boolean;duplicateMembership?:boolean;duplicateAssignment?:boolean;historical?:boolean;missingCategory?:boolean;roster?:unknown;
  marker?:()=>Response;lateRoster?:boolean;lateGrant?:boolean;lateToken?:boolean;lateCategory?:boolean;};
function fixture(options:Options={}){
  const calls:string[]=[];let markerSeen=false;
  const api={
    memberships:async (received:string,settings:unknown)=>{
      assert.equal(received,token);assert.deepEqual(settings,{requireCompleteResponse:true});calls.push('memberships');
      if(options.duplicateMembership)return [member,member];
      return [{...member,permissions:options.missingGrant||options.lateGrant&&markerSeen?permissions.slice(0,2):permissions}];
    },
    response:async (path:string,received:string)=>{
      assert.equal(received,token);calls.push(path);
      if(path===prefix+'/activity-log/'+day)return Response.json({day,timezone:'UTC',
        categories:options.missingCategory||options.lateCategory&&markerSeen?[]:['ART']},{headers});
      if(path===prefix+'/students?after=S-024&limit=25')return Response.json(options.lateRoster&&markerSeen?[]:options.roster??[student],{headers});
      assert.equal(path,marker);markerSeen=true;return options.marker?.()??Response.json({recorded:false},{headers});
    },
  };
  const assigned={assignedClasses:async (received:string,id:string,settings:unknown)=>{
    assert.equal(received,token);assert.equal(id,schoolId);assert.deepEqual(settings,{requireCompleteResponse:true});calls.push('assignment');
    return options.duplicateAssignment?[group,group]:[options.historical?{...group,endsOn:'1900-01-02'}:group];
  }};
  const auth={sessionToken:async()=>options.lateToken&&markerSeen?'new-token':token};
  const parser=load<typeof import('../lib/class-activity-history-api.ts')>('../lib/class-activity-history-api.ts',{
    'server-only':{},'./api':api,'./assigned-class-api':assigned,'./auth':auth,'./class-activity-history-contracts':history,
    './class-activity-contracts':activity,
  });
  const helper=load<typeof import('../lib/class-participation-api.ts')>('../lib/class-participation-api.ts',{
    'server-only':{},'./api':api,'./assigned-class-api':assigned,'./auth':auth,'./class-activity-contracts':activity,
    './class-activity-history-api':parser,'./class-participation-contracts':contracts,
  });
  return {calls,helper,markerCount:()=>calls.filter(p=>p===marker).length};
}

test('explicit roster page never performs a marker read',async()=>{
  const f=fixture();const view=await f.helper.readParticipationPage(token,scope,'S-024');
  assert.equal(view.kind,'roster');assert.equal(f.markerCount(),0);
  assert.equal(f.calls.filter(x=>x.includes('/students?')).length,1);
});
test('selected exact learner is verified against the same original page before and after private marker',async()=>{
  const f=fixture();const view=await f.helper.readParticipationPage(token,scope,'S-024',studentId);
  assert.equal(view.kind,'marker');if(view.kind==='marker')assert.equal(view.recorded,false);
  assert.equal(f.markerCount(),1);assert.equal(f.calls.filter(x=>x===prefix+'/students?after=S-024&limit=25').length,2);
});
test('true fixed marker is read without mutation',async()=>{
  const f=fixture({marker:()=>Response.json({recorded:true},{headers})});
  const view=await f.helper.readParticipationPage(token,scope,'S-024',studentId);
  assert.equal(view.kind,'marker');if(view.kind==='marker')assert.equal(view.recorded,true);
  assert.equal(f.markerCount(),1);
});
test('foreign or lookahead learner cannot trigger marker request',async()=>{
  const other=fixture();await assert.rejects(other.helper.readParticipationPage(token,scope,'S-024',classId));assert.equal(other.markerCount(),0);
  const rows=Array.from({length:25},(_,i)=>({id:'cab10000-0000-4000-8000-'+String(i+100).padStart(12,'0'),studentNumber:'S-'+String(i+25).padStart(3,'0'),displayName:'Synthetic'}));
  const f=fixture({roster:rows});await assert.rejects(f.helper.readParticipationPage(token,scope,'S-024',rows[24].id));assert.equal(f.calls.filter(p=>p.endsWith('/participation')).length,0);
});
for(const [name,options] of Object.entries({grant:{missingGrant:true},duplicateMembership:{duplicateMembership:true},
  duplicateAssignment:{duplicateAssignment:true},historical:{historical:true},missingCategory:{missingCategory:true},
  duplicateRoster:{roster:[student,{...student,studentNumber:'S-026'}]},
  malformedRoster:{roster:[{...student,extra:true}]}})){
  test(name+' fails closed before marker',async()=>{
    const f=fixture(options);await assert.rejects(f.helper.readParticipationPage(token,scope,'S-024',studentId));assert.equal(f.markerCount(),0);
  });
}
for(const [name,reply] of Object.entries({extra:()=>Response.json({recorded:false,extra:1},{headers}),
  duplicate:()=>new Response('{"recorded":false,"recorded":true}',{headers:{...headers,'content-type':'application/json'}}),
  wrongType:()=>Response.json({recorded:'false'},{headers}),cache:()=>Response.json({recorded:false}),
  partial:()=>Response.json({recorded:false},{status:206,headers})})){
  test(name+' malformed wire never returns marker evidence',async()=>{
    const f=fixture({marker:reply});await assert.rejects(f.helper.readParticipationPage(token,scope,'S-024',studentId));assert.equal(f.markerCount(),1);
  });
}
for(const name of ['lateRoster','lateGrant','lateToken','lateCategory'] as const){
  test(name+' after private read clears evidence',async()=>{
    const f=fixture({[name]:true});await assert.rejects(f.helper.readParticipationPage(token,scope,'S-024',studentId));assert.equal(f.markerCount(),1);
  });
}
test('opaque ticket is bound to exact learner, original cursor, scope and session',async()=>{
  const ticket=load<typeof import('../lib/class-participation-ticket.ts')>('../lib/class-participation-ticket.ts',{
    'server-only':{},'node:crypto':external('node:crypto'),jose:await import('jose'),zod:external('zod'),
    './contracts':common,'./class-participation-contracts':contracts,
  });
  const key=new Uint8Array(32).fill(42);const sealed=await ticket.sealParticipationStudent(key,token,scope,'S-024',student);
  assert.equal(await ticket.openParticipationStudent(key,token,scope,'S-024',sealed),studentId);
  assert.equal(await ticket.openParticipationStudent(key,'rotated',scope,'S-024',sealed),null);
  assert.equal(await ticket.openParticipationStudent(key,token,scope,'S-023',sealed),null);
  assert.equal(await ticket.openParticipationStudent(key,token,{...scope,category:'MUSIC'},'S-024',sealed),null);
});
test('private page describes false as no record not absence and only offers a read',async()=>{
  const f=fixture();const pagePath='../app/workspace/[schoolId]/my-classes/activity-log/participation/page.tsx';
  const page=load<typeof import('../app/workspace/[schoolId]/my-classes/activity-log/participation/page.tsx')>(pagePath,{
    'next/navigation':{notFound:()=>{throw Error('fixture-not-found');}},'react/jsx-runtime':external('react/jsx-runtime'),
    '../../../../../../lib/academic-view':{signedSchool:async()=>({school:member,token})},'../../../../../../lib/auth':{key:()=>new Uint8Array(32)},
    '../../../../../../lib/class-activity-contracts':activity,'../../../../../../lib/class-participation-contracts':contracts,
    '../../../../../../lib/class-participation-api':f.helper,
    '../../../../../../lib/class-participation-ticket':{openParticipationStudent:async()=>studentId,sealParticipationStudent:async()=>'opaque-selection'},
    '../../../homework/frame':{HomeworkFrame:({children}:{children:ReactNode})=>createElement('main',null,children)},
    '../../../my-report-cards/print-controls':{RetainedReportGuard:()=>null},
  });
  const props={params:Promise.resolve({schoolId}),searchParams:Promise.resolve({year:yearId,class:classId,date:day,category:'ART',after:'S-024'})};
  const roster=renderToStaticMarkup(await page.default(props));
  assert.match(roster,/Check participation for Synthetic learner/);assert.doesNotMatch(roster,new RegExp(studentId));assert.equal(f.markerCount(),0);
  const selected=renderToStaticMarkup(await page.default({...props,searchParams:Promise.resolve({...await props.searchParams,selection:'opaque-selection'})}));
  assert.match(selected,/No participation marker is recorded. This does not mean the learner did not participate/);
  assert.doesNotMatch(selected,/<form|<button/);assert.equal(f.markerCount(),1);
});
