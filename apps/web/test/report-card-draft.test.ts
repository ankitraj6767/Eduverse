import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { compileFunction } from 'node:vm';
import { createElement, isValidElement, type ReactElement, type ReactNode } from 'react';
import { renderToStaticMarkup } from 'react-dom/server';
import ts from 'typescript';
import * as discoveryContracts from '../lib/report-card-discovery-contracts.ts';
import * as draftContracts from '../lib/report-card-draft-contracts.ts';
import * as templateContracts from '../lib/report-template-contracts.ts';
import * as examResultContracts from '../lib/personal-exam-result-contracts.ts';
import { reportCardContextSchema, reportCardDraftInputSchema, reportCardDraftQuery, reportCardDraftSchema, reportCardDraftUrl } from '../lib/report-card-draft-contracts.ts';

const id = '34f5f2c8-2150-4499-ac5d-13715ae96e2f';
const input = { templateId: id, expectedRevision: '0', teacherRemarks: '<em>Plain remark</em>\nA second line', principalRemarks: null };
const scope = { schoolId: id, yearId: id, termId: id, studentId: id };
const content = {
  studentName: 'Fixture learner', classLabel: 'Grade 7', section: 'A', termLabel: 'Term one', templateLabel: 'Fixture template',
  sections: [{ kind: 'EXAM_RESULTS', heading: 'Results' }, { kind: 'TEACHER_REMARKS', heading: 'Teacher remarks' }],
  exams: [{ examId: id, markVersion: 2, examTitle: 'Science exam', subjectLabel: 'Science', status: 'SCORED',
    points: 9.05, maximumPoints: 10, gradeLabel: 'A' }], attendance: [], teacherRemarks: input.teacherRemarks, principalRemarks: null,
};

test('card draft input uses exact revision and bounded plain remarks', () => {
  assert.deepEqual(reportCardDraftInputSchema.parse(input), { ...input, expectedRevision: 0 });
  for (const expectedRevision of ['00', '1e1', '9007199254740991', '-1', '1.5'])
    assert.equal(reportCardDraftInputSchema.safeParse({ ...input, expectedRevision }).success, false);
  for (const teacherRemarks of ['x'.repeat(1601), 'Hidden\u202eControl', 'Contains\tTab'])
    assert.equal(reportCardDraftInputSchema.safeParse({ ...input, teacherRemarks }).success, false);
  assert.equal(reportCardDraftQuery.safeParse({ version: '0' }).success, false);
  assert.equal(reportCardDraftUrl(scope, { version: 3 }), '/workspace/' + id + '/report-cards/' + id + '/' + id + '/' + id + '?version=3');
});
test('report snapshots carry only authorized fields, ordered template sections and bounded released data', () => {
  const definition = { id, templateId: id, cardRevision: 3, version: 2, content };
  assert.deepEqual(reportCardDraftSchema.parse({ ...definition, draftContact: 'ignore', content: { ...content, email: 'ignore' } }), definition);
  assert.equal(reportCardDraftSchema.safeParse({ ...definition, version: 4 }).success, false);
  assert.equal(reportCardDraftSchema.safeParse({ ...definition, content: { ...content, sections: [content.sections[1]] } }).success, false);
  assert.equal(reportCardDraftSchema.safeParse({ ...definition, content: { ...content, principalRemarks: 'Unexpected field for sections' } }).success, false);
  assert.equal(reportCardContextSchema.safeParse({ classId: id, classLabel: 'Grade 7', section: 'A', studentName: 'Fixture learner',
    termLabel: 'Term one', startsOn: '2099-12-30', endsOn: '2099-01-01' }).success, false);
});

const external = createRequire(import.meta.url);
const draftRoot = '../app/workspace/[schoolId]/report-cards/[yearId]/[termId]/[studentId]/';
const stableCardId = '34f5f2c8-2150-4499-ac5d-13715ae96e30';
const selectedTemplate = {id,label:content.templateLabel,version:4,sections:content.sections};
const draftBefore = reportCardDraftSchema.parse({id:stableCardId,templateId:id,cardRevision:1,version:1,content});
const draftAfter = {...draftBefore,cardRevision:2,version:2};
const author = 'fixture-draft-author';
const origin = 'https://eduverse.example';
const path = '/api/v1/schools/' + id + '/academic-years/' + id + '/terms/' + id + '/students/' + id + '/report-card';
const draftUrl = reportCardDraftUrl(scope);
type Reply = import('../app/workspace/[schoolId]/report-cards/[yearId]/[termId]/[studentId]/actions.ts').CardSaveState;
const uncertain: Reply = {kind:'unconfirmed',message:draftContracts.reportDraftUnconfirmedMessage};
function compile<T>(rel:string,deps:(name:string)=>unknown):T{
  const file=new URL(rel,import.meta.url);
  const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{
    fileName:file.pathname, reportDiagnostics:true,
    compilerOptions:{module:ts.ModuleKind.CommonJS,target:ts.ScriptTarget.ES2022,jsx:ts.JsxEmit.ReactJSX,esModuleInterop:true},
  });
  assert.deepEqual(diagnostics,[]);
  const nodeModule={} as T;
  compileFunction(outputText,['require','exports'])(deps,nodeModule);
  return nodeModule;
}

class FixtureApiError extends Error {
  readonly status:number;
  constructor(status:number){super('Fixture result');this.status=status;}
}

function fixture(receipt:draftContracts.ReportCardDraft|Error, opts:{
  readError?:Error;renderState?:Reply;clientUncertain?:boolean;templateId?:string;
  rosterSource?:ReturnType<typeof discoveryContracts.draftRosterSource>;
  editorTemplate?:templateContracts.ReportTemplate;
}={}){
  const calls:unknown[][]=[],revalidated:string[]=[];
  let dispatch:((state:Reply, data:FormData)=>Promise<Reply>)|undefined;
  let clientCalls=0,hook=0;
  const hookState:unknown[]=[];
  const api={
    ApiError:FixtureApiError,
    memberships:async (_key:string)=>[{id,permissions:[draftContracts.REPORT_CARD_DRAFT,draftContracts.REPORT_CARD_APPROVE]}],
    response:async (url:string,key:string,body?:unknown,method?:string)=>{
      assert.equal(key,author);
      calls.push([url,method??'GET',body??null]);
      if(url===path+'/context'){
        if(opts.readError)throw opts.readError;
        return Response.json({classId:id,classLabel:'Grade 7',section:'A',studentName:'Synthetic learner',termLabel:'Term one',
          startsOn:'2026-01-01',endsOn:'2026-03-01'});
      }
      assert.equal(url,path);
      if(!method)return Response.json(draftBefore);
      assert.equal(method,'PUT');
      if(receipt instanceof Error)throw receipt;
      return Response.json(receipt);
    },
  };
  const deps=(name:string):unknown=>{
    if(name==='server-only')return {};
    if(name==='./api'||name.endsWith('/api'))return api;
    if(name.endsWith('report-card-draft-contracts'))return draftContracts;
    if(name.endsWith('report-card-discovery-contracts'))return discoveryContracts;
    if(name.endsWith('/auth'))return {appOrigin:()=>origin,sessionToken:async()=>author};
    if(name==='next/headers')return {headers:async()=>new Headers({origin})};
    if(name==='next/cache')return {revalidatePath:(link:string)=>revalidated.push(link)};
    if(name==='next/link')return ({href,children}:{href:string,children:ReactNode})=>createElement('a',{href},children);
    if(name.endsWith('/report-template-contracts'))return templateContracts;
    if(name.endsWith('/report-template-api'))return {reportTemplate:async()=>({...selectedTemplate,id:opts.templateId??id})};
    if(name.endsWith('.module.css'))return {};
    return external(name);
  };
  const draftApi=compile('../lib/report-card-draft-api.ts',deps);
  const actions=compile<typeof import('../app/workspace/[schoolId]/report-cards/[yearId]/[termId]/[studentId]/actions.ts')>(draftRoot+'actions.ts',
    name=>name.endsWith('/report-card-draft-api')?draftApi:deps(name));
  const forms=compile<typeof import('../app/workspace/[schoolId]/report-cards/[yearId]/[termId]/[studentId]/form.tsx')>(draftRoot+'form.tsx',name=>{
    if(name==='./actions')return opts.clientUncertain?{appendDraft:async()=>{clientCalls++;throw new Error('Fixture client disconnect');}}:actions;
    if(name==='react')return {useActionState:(handler:typeof dispatch)=>{dispatch=handler;return [opts.renderState??{kind:'idle'},()=>{},false];},
      useState:(seed:unknown)=>{
        const index=hook++;
        if(!(index in hookState))hookState[index]=typeof seed==='function'?seed():seed;
        return [hookState[index],(value:unknown)=>{hookState[index]=value;}];
      },useSyncExternalStore:()=>true};
    return deps(name);
  });
  const render=(current:draftContracts.ReportCardDraft|null=draftBefore)=>{
    hook=0;
    return forms.ReportDraftForm({scope,draft:current,template:opts.editorTemplate ?? selectedTemplate as Parameters<typeof forms.ReportDraftForm>[0]['template'],
      canWritePrincipal:true,rosterSource:opts.rosterSource});
  };
  return {actions,calls,revalidated,clientCalls:()=>clientCalls,dispatch:(state:Reply,f:FormData)=>{assert.ok(dispatch);return dispatch(state,f);},
    render,markup:()=>renderToStaticMarkup(render())};
}
function confirmedDraft(){
  const f=new FormData();
  f.set('templateId',id);f.set('expectedRevision','1');f.set('confirm','on');f.set('teacherRemarks',input.teacherRemarks);
  return f;
}
const expectedCalls=[[path+'/context','GET',null],[path,'GET',null],[path,'PUT',{...input,expectedRevision:1}]];

test('only a receipt for the same draft, exact remarks, and reviewed template layout confirms the save',async()=>{
  for(const next of [
    {...draftAfter,id},
    {...draftAfter,content:{...draftAfter.content,teacherRemarks:'A different note'}},
    {...draftAfter,content:{...draftAfter.content,templateLabel:'Different template'}},
    {...draftAfter,content:{...draftAfter.content,sections:[...draftAfter.content.sections].reverse()}},
    {...draftAfter,content:{...draftAfter.content,sections:draftAfter.content.sections.map(row=>({...row,heading:'Other'}))}},
  ]){
    assert.equal(reportCardDraftSchema.safeParse(next).success,true);
    const f=fixture(next);
    assert.deepEqual(await f.actions.appendDraft(scope,confirmedDraft()),uncertain);
    assert.deepEqual(f.calls,expectedCalls);
    assert.deepEqual(f.revalidated,[]);
  }
  const ok=fixture(draftAfter);
  const result=await ok.actions.appendDraft(scope,confirmedDraft());
  assert.equal(result.kind,'success');
  assert.equal(result.version,2);
  assert.deepEqual(ok.calls,expectedCalls);
  assert.deepEqual(ok.revalidated,[draftUrl]);
});

test('a lost response preserves copyable remarks, forces exact reload, and prevents queued duplicate saves',async()=>{
  const f=fixture(draftAfter,{renderState:uncertain});
  const html=f.markup();
  assert.ok(html.includes('href="'+draftUrl+'">Open latest draft</a>'));
  assert.match(html,/<textarea[^>]*readOnly=/i);
  assert.match(html,/>Save private draft<\/button>/);
  assert.match(html,/<button[^>]*disabled=""[^>]*>Save private draft/);
  assert.equal(await f.dispatch(uncertain,confirmedDraft()),uncertain);
  const success:Reply={kind:'success',version:2};
  assert.equal(await f.dispatch(success,confirmedDraft()),success);
  assert.deepEqual(f.calls,[]);
  const lost=fixture(draftAfter,{clientUncertain:true});
  lost.markup();
  assert.deepEqual(await lost.dispatch({kind:'idle'},confirmedDraft()),uncertain);
  await lost.dispatch(uncertain,confirmedDraft());
  assert.equal(lost.clientCalls(),1);
  assert.deepEqual(lost.calls,[]);
});

test('failed prechecks and explicit denials still do not claim or retry a save',async()=>{
  for(const [options,prefix] of [
    [{readError:new Error('Fixture read failure')},1],
    [{templateId:stableCardId},2],
  ] as const){
    const f=fixture(draftAfter,options);
    assert.equal((await f.actions.appendDraft(scope,confirmedDraft())).kind,'error');
    assert.deepEqual(f.calls,expectedCalls.slice(0,prefix));
    assert.deepEqual(f.revalidated,[]);
  }
  const denied=fixture(new FixtureApiError(403));
  assert.equal((await denied.actions.appendDraft(scope,confirmedDraft())).kind,'error');
  assert.deepEqual(denied.calls,expectedCalls);
  assert.deepEqual(denied.revalidated,[]);
});

test('opening an exact saved draft or reloading an unconfirmed save keeps the verified roster return',()=>{
  const rosterSource={cohort:id+'~'+id,after:stableCardId};
  const normal=fixture(draftAfter,{renderState:{kind:'success',version:2},rosterSource}).markup();
  const lost=fixture(draftAfter,{renderState:uncertain,rosterSource}).markup();
  const expected=(url:string)=>discoveryContracts.withDraftRosterSource(url,rosterSource).replaceAll('&','&amp;');
  assert.ok(normal.includes('href="'+expected(reportCardDraftUrl(scope,{version:2}))+'">View saved draft version 2</a>'));
  assert.ok(lost.includes('href="'+expected(draftUrl)+'">Open latest draft</a>'));
});

test('staff snapshots distinguish equal-score exam results by the exact captured mark revision',()=>{
  const {ReportDraftSnapshot}=compile<typeof import('../app/workspace/[schoolId]/report-cards/[yearId]/[termId]/[studentId]/snapshot.tsx')>(
    draftRoot+'snapshot.tsx',name=>{
      if(name.endsWith('/personal-exam-result-contracts'))return examResultContracts;
      if(name.endsWith('.module.css'))return {};
      return external(name);
    });
  const captured=(markVersion:number,status:'SCORED'|'ABSENT'|'EXEMPT'='SCORED')=>{
    const exam={...content.exams[0],markVersion,status,points:status==='SCORED'?9.05:null,
      gradeLabel:status==='SCORED'?'A':null};
    const draft=reportCardDraftSchema.parse({...draftBefore,content:{...content,exams:[exam]}});
    return renderToStaticMarkup(createElement(ReportDraftSnapshot,{draft}));
  };
  for(const version of [2,3]){
    const html=captured(version);
    assert.match(html,/Science exam/);
    assert.match(html,/9[.]05 out of 10.*Grade:.*A/);
    assert.ok(html.includes('Captured mark version '+version));
    assert.ok(!html.includes('Captured mark version '+(version===2?3:2)));
  }
  for(const [status,label] of [['ABSENT','Absent'],['EXEMPT','Exempt']] as const){
    const html=captured(4,status);
    assert.ok(html.includes('Captured mark version 4'));
    assert.ok(html.includes('>'+label+'</p>'));
  }
  const empty=reportCardDraftSchema.parse({...draftBefore,content:{...content,exams:[]}});
  const html=renderToStaticMarkup(createElement(ReportDraftSnapshot,{draft:empty}));
  assert.match(html,/No released exam results were available in this snapshot/);
  assert.doesNotMatch(html,/Captured mark version/);
});

type FormProps={children?:ReactNode;name?:string;value?:string|number;checked?:boolean;readOnly?:boolean;disabled?:boolean;
  onChange?:(e:{target:{value:string;checked:boolean}})=>void;onSubmit?:(e:{preventDefault:()=>void})=>void};
function part(tree:ReactNode,tag:string,check:(props:FormProps)=>boolean=()=>true):ReactElement<FormProps>{
  function visit(node:ReactNode):ReactElement<FormProps>|undefined{
    if(Array.isArray(node))return node.map(visit).find(Boolean);
    if(!isValidElement<FormProps>(node))return undefined;
    return node.type===tag&&check(node.props)?node:visit(node.props.children);
  }
  const found=visit(tree);
  assert.ok(found,'Missing '+tag);
  return found;
}
test('refreshed report draft cannot submit retained remarks against a newly supplied base revision',async()=>{
  for(const start of [null,draftBefore]){
    const picked={...draftAfter,content:{...draftAfter.content,teacherRemarks:'Newer persisted remarks'}};
    const rosterSource={cohort:id+'~'+id,after:stableCardId};
    const f=fixture(draftAfter,{rosterSource});
    const teacher=part(f.render(start),'textarea',p=>p.name==='teacherRemarks');
    teacher.props.onChange?.({target:{value:'Unsaved local note',checked:false}});
    part(f.render(start),'input',p=>p.name==='confirm').props.onChange?.({target:{value:'on',checked:true}});
    const same=f.render(start);
    assert.equal(part(same,'button',p=>p.children==='Save private draft').props.disabled,false);
    assert.equal(part(same,'input',p=>p.name==='expectedRevision').props.value,start?.cardRevision??0);
    const updated=f.render(picked);
    assert.equal(part(updated,'input',p=>p.name==='expectedRevision').props.value,start?.cardRevision??0);
    assert.equal(part(updated,'textarea',p=>p.name==='teacherRemarks').props.value,'Unsaved local note');
    assert.equal(part(updated,'textarea',p=>p.name==='teacherRemarks').props.readOnly,true);
    assert.equal(part(updated,'button',p=>p.children==='Save private draft').props.disabled,true);
    let prevented=false;
    part(updated,'form').props.onSubmit?.({preventDefault:()=>{prevented=true;}});
    assert.equal(prevented,true);
    const link=discoveryContracts.withDraftRosterSource(draftUrl,rosterSource).replaceAll('&','&amp;');
    const html=renderToStaticMarkup(updated);
    assert.match(html,/role="alert"/);
    assert.ok(html.includes('href="'+link+'">Open latest draft</a>'));
    const submitted=confirmedDraft();
    submitted.set('expectedRevision',String(picked.cardRevision));
    assert.equal((await f.dispatch({kind:'idle'},submitted)).kind,'conflict');
    assert.deepEqual(f.calls,[]);
  }
});

test('a historical draft retains distinct same-title exams in source order but cannot count one exam twice', () => {
  const captured = content.exams[0]!;
  const otherExam = {...captured, examId:stableCardId, markVersion:1};
  const historical = {...draftBefore, cardRevision:3, content:{...content, exams:[captured,otherExam]}};
  assert.deepEqual(reportCardDraftSchema.parse(historical),historical);
  for(const repeated of [captured,{...captured,markVersion:3},{...captured,examId:captured.examId.toUpperCase()}]){
    const impossible={...historical,content:{...historical.content,exams:[captured,repeated]}};
    assert.equal(reportCardDraftSchema.safeParse(impossible).success,false);
  }
});

test('changing a template identifies what same-named sections mean and flags saved exam and attendance evidence that will be omitted',()=>{
  const captured=reportCardDraftSchema.parse({...draftBefore,content:{...content,
    sections:[...content.sections,{kind:'ATTENDANCE_SUMMARY',heading:'Recorded days'}],
    attendance:[{status:'PRESENT',recordedDays:2},{status:'LATE',recordedDays:1}],
  }});
  const replacement=templateContracts.reportTemplateSchema.parse({...selectedTemplate,id:stableCardId,key:'replacement',
    sections:[{kind:'TEACHER_REMARKS',heading:'Results'}]});
  const f=fixture(draftAfter,{editorTemplate:replacement});
  const tree=f.render(captured);
  const html=renderToStaticMarkup(tree);
  assert.match(html,/Selected template section order[^>]*>.*Results.*Teacher remarks/);
  assert.match(html,/Evidence this template would omit/);
  assert.match(html,/>1 captured exam result<\/li>/);
  assert.match(html,/>3 recorded attendance days<\/li>/);
  assert.match(html,/These entries are in draft version 1 but won’t appear in the new private draft/);
  assert.match(html,/Earlier drafts and school records stay unchanged/);
  assert.equal(part(tree,'input',p=>p.name==='expectedRevision').props.value,1);
  assert.equal(part(tree,'input',p=>p.name==='templateId').props.value,replacement.id);
  assert.deepEqual(f.calls,[]);
});

test('renamed or reordered evidence is retained by section type and an empty source is not presented as data loss',()=>{
  const replacement=templateContracts.reportTemplateSchema.parse({...selectedTemplate,id:stableCardId,key:'renamed',
    sections:[{kind:'TEACHER_REMARKS',heading:'Notes'},{kind:'EXAM_RESULTS',heading:'Achievements'}]});
  const f=fixture(draftAfter,{editorTemplate:replacement});
  const html=renderToStaticMarkup(f.render(draftBefore));
  assert.match(html,/Achievements.*Exam results/);
  assert.doesNotMatch(html,/Evidence this template would omit/);
  const noEvidence=reportCardDraftSchema.parse({...draftBefore,content:{...content,exams:[]}});
  const omit=fixture(draftAfter,{editorTemplate:{...replacement,sections:replacement.sections.slice(0,1)}});
  for(const base of [null,noEvidence]){
    assert.doesNotMatch(renderToStaticMarkup(omit.render(base)),/Evidence this template would omit|Earlier drafts and school records stay unchanged/);
  }
});
