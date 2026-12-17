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
  contextResponse?:ResponseInit;draftResponse?:ResponseInit;receiptResponse?:ResponseInit;templateWire?:()=>Response;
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
          startsOn:'2026-01-01',endsOn:'2026-03-01'},opts.contextResponse);
      }
      if(opts.templateWire&&url==='/api/v1/schools/'+id+'/report-card-templates/'+id)return opts.templateWire();
      assert.equal(url,path);
      if(!method)return Response.json(draftBefore,opts.draftResponse);
      assert.equal(method,'PUT');
      if(receipt instanceof Error)throw receipt;
      return Response.json(receipt,opts.receiptResponse);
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
    if(name.endsWith('/report-template-api'))return opts.templateWire ? compile('../lib/report-template-api.ts',deps) : {
      reportTemplate:async(_token:string,_school:string,_template:string,complete:boolean)=>{
        assert.equal(complete,true,'draft save must use complete template proof');
        return {...selectedTemplate,id:opts.templateId??id};
      },
    };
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

test('draft context and current snapshot require a complete JSON 200 before any save',async()=>{
  const incomplete:ResponseInit[]=[
    {status:202},
    {status:206},
    {headers:{'Content-Range':'bytes 0-9/100'}},
    {headers:{'Content-Type':'text/plain'}},
  ];
  for (const envelope of incomplete) for (const [read,expected] of [
    ['contextResponse',1],['draftResponse',2],
  ] as const) {
    const f=fixture(draftAfter,{[read]:envelope});
    assert.deepEqual(await f.actions.appendDraft(scope,confirmedDraft()),{
      kind:'error',message:'The current draft or template could not be checked. Try again.',
    });
    assert.deepEqual(f.calls,expectedCalls.slice(0,expected));
    assert.deepEqual(f.revalidated,[]);
  }
});

test('an incomplete draft write receipt prompts exact recovery rather than reporting or resending a save',async()=>{
  for (const envelope of [
    {status:202}, {status:206},
    {headers:{'Content-Range':'bytes 0-9/100'}},
    {headers:{'Content-Type':'text/plain'}},
  ] as ResponseInit[]) {
    const f=fixture(draftAfter,{receiptResponse:envelope});
    f.markup();
    const result=await f.dispatch({kind:'idle'},confirmedDraft());
    assert.deepEqual(result,uncertain);
    assert.deepEqual(await f.dispatch(result,confirmedDraft()),uncertain);
    assert.deepEqual(f.calls,expectedCalls);
    assert.deepEqual(f.revalidated,[]);
  }
  const jsonWithCharset:ResponseInit={headers:{'Content-Type':'Application/JSON; charset=UTF-8','Cache-Control':'no-store'}};
  const f=fixture(draftAfter,{contextResponse:jsonWithCharset,draftResponse:jsonWithCharset,receiptResponse:jsonWithCharset});
  assert.equal((await f.actions.appendDraft(scope,confirmedDraft())).kind,'success');
  assert.deepEqual(f.calls,expectedCalls);
  assert.deepEqual(f.revalidated,[draftUrl]);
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

const templateCatalog='/api/v1/schools/'+id+'/report-card-templates';
const setupUrl='/workspace/'+id+'/report-card-templates';
const deniedComposer=new Error('Synthetic report scope unavailable');

function firstDraftFixture(options:{configure?:boolean;canDraft?:boolean;draft?:draftContracts.ReportCardDraft;
  historical?:draftContracts.ReportCardDraft;template?:boolean;contextDenied?:boolean;catalogDenied?:boolean;
  versionCheck?:()=>Response;templateWire?:()=>Response;
  editorTemplate?:templateContracts.ReportTemplate}={}){
  const calls:string[]=[];
  const grants=[...(options.canDraft===false?[]:[draftContracts.REPORT_CARD_DRAFT]),
    ...(options.configure?[templateContracts.REPORT_TEMPLATE_CONFIGURE]:[])];
  const exactTemplate=options.editorTemplate??{...selectedTemplate,key:'fictional-template'};
  const get=async(url:string,token:string,body?:unknown,method?:string)=>{
    assert.equal(token,author);
    assert.equal(body,undefined);
    assert.ok(method===undefined||method==='GET');
    calls.push(url);
    if(url===path+'/context'){
      if(options.contextDenied)throw new FixtureApiError(404);
      return Response.json({classId:id,classLabel:'Grade 7',section:'A',studentName:'Synthetic first enrolled learner',termLabel:'Term one',
        startsOn:'2026-01-01',endsOn:'2026-03-01'});
    }
    if(url===path+'?version=2'&&options.versionCheck)return options.versionCheck();
    if(url===path||url===path+'?version=1'){
      const selected=url.endsWith('?version=1')?options.historical??options.draft:options.draft;
      if(!selected)throw new FixtureApiError(404);
      return Response.json(selected);
    }
    if(url===templateCatalog+'/'+exactTemplate.id){
      assert.ok(options.template||options.draft);
      return options.templateWire?.()??Response.json(exactTemplate);
    }
    const list=new URL(url,origin);
    assert.equal(list.pathname,templateCatalog);
    assert.equal(list.searchParams.get('limit'),'25');
    if(options.catalogDenied)throw new FixtureApiError(403);
    return Response.json(options.template&&!list.searchParams.has('after')?[exactTemplate]:[]);
  };
  const snapshot=compile(draftRoot+'snapshot.tsx',(name)=>{
    if(name.endsWith('personal-exam-result-contracts'))return examResultContracts;
    if(name.endsWith('.module.css'))return {};
    return external(name);
  });
  const deps=(name:string):unknown=>{
    if(name==='server-only')return {};
    if(name==='./api'||name.endsWith('/api'))return {response:get,ApiError:FixtureApiError};
    if(name.endsWith('report-card-draft-contracts'))return draftContracts;
    if(name.endsWith('report-card-discovery-contracts'))return discoveryContracts;
    if(name.endsWith('report-template-contracts'))return templateContracts;
    if(name.endsWith('report-card-review-contracts'))return {reportCardReviewUrl:(target:typeof scope)=>reportCardDraftUrl(target)+'/review'};
    if(name.endsWith('/auth'))return {key:()=>assert.fail('Ordinary draft entry must not need a source ticket key')};
    if(name.endsWith('report-card-source-review-contracts'))return {
      canReviewReleasedReportSources:()=>false,
      releasedReportReviewPath:()=>assert.fail('Ordinary draft entry must not create a source review path'),
    };
    if(name.endsWith('report-card-source-review-ticket'))return {
      openReportSourceReview:()=>assert.fail('Ordinary draft entry must not read a source ticket'),
    };
    if(name.endsWith('placement-report-preview'))return {
      canPreviewPlacementReport:()=>assert.fail('Ordinary draft entry must not check a placement hint'),
      openPlacementReport:()=>assert.fail('Ordinary draft entry must not read a placement ticket'),
    };
    if(name==='next/navigation')return {notFound:()=>{throw deniedComposer;}};
    if(name==='next/link')return ({href,children,prefetch}:{href:string;children:ReactNode;prefetch:boolean})=>
      createElement('a',{href,'data-prefetch':prefetch===false?'off':'on'},children);
    if(name.endsWith('/academic-view'))return {
      signedSchool:async(school:string)=>{assert.equal(school,id);return {school:{id,displayName:'Fixture school',permissions:grants},token:author};},
      academicView:async(result:Promise<unknown>)=>{try{return await result;}catch(error){
        if(error instanceof FixtureApiError)throw deniedComposer;
        throw error;
      }},
    };
    if(name.endsWith('/homework/frame'))return {HomeworkFrame:({children}:{children:ReactNode})=>createElement('main',{},children)};
    if(name.endsWith('.module.css'))return {};
    if(name==='./form'&&options.editorTemplate)return compile(draftRoot+'form.tsx',(dependency)=>dependency==='./actions'?
      {appendDraft:()=>assert.fail('Rendering the authorized template preview never saves a draft')}:deps(dependency));
    if(name==='./form')return {ReportDraftForm:()=>createElement('form',{},'Existing exact draft form'),
      ReportTemplateEditor:()=>createElement('form',{},'Existing template setup form')};
    if(name==='./snapshot')return snapshot;
    return external(name);
  };
  const draftApi=compile('../lib/report-card-draft-api.ts',deps), templates=compile('../lib/report-template-api.ts',deps);
  const routeDeps=(name:string)=>name.endsWith('/report-card-draft-api')?draftApi:
    name.endsWith('/report-template-api')?templates:deps(name);
  const {default:route}=compile<typeof import('../app/workspace/[schoolId]/report-cards/[yearId]/[termId]/[studentId]/page.tsx')>(draftRoot+'page.tsx',routeDeps);
  const {default:templateRoute}=compile<typeof import('../app/workspace/[schoolId]/report-card-templates/page.tsx')>(
    '../app/workspace/[schoolId]/report-card-templates/page.tsx',routeDeps);
  return {calls,async render(query:Record<string,string>={}){
    return renderToStaticMarkup(await route({params:Promise.resolve(scope),searchParams:Promise.resolve(query)}));
  },async setup(){
    return renderToStaticMarkup(await templateRoute({params:Promise.resolve({schoolId:id}),searchParams:Promise.resolve({})}));
  }};
}

test('a partial exact template keeps the draft editor closed and never dispatches save',async()=>{
  for(const wire of [
    ()=>Response.json({...selectedTemplate,key:'fictional-template'},{status:206}),
    ()=>Response.json({...selectedTemplate,key:'fictional-template'},{headers:{'Content-Range':'items 0-0/2'}}),
    ()=>new Response(JSON.stringify({...selectedTemplate,key:'fictional-template'}),{headers:{'Content-Type':'text/plain'}}),
  ]){
    const view=firstDraftFixture({template:true,templateWire:wire});
    const rendered=await view.render({template:id});
    assert.match(rendered,/Selected template preview unavailable/);
    assert.match(rendered,/Retry selected template/);
    assert.doesNotMatch(rendered,/Existing exact draft form/);
    assert.deepEqual(view.calls,[path+'/context',path,templateCatalog+'?limit=25',templateCatalog+'/'+id]);
    const action=fixture(draftAfter,{templateWire:wire});
    const result=await action.actions.appendDraft(scope,confirmedDraft());
    assert.deepEqual(result,{kind:'error',message:'The current draft or template could not be checked. Try again.'});
    assert.deepEqual(action.calls,[[path+'/context','GET',null],[path,'GET',null],[templateCatalog+'/'+id,'GET',null]]);
    assert.deepEqual(action.revalidated,[]);
  }

  for (const wire of [
    ()=>new Response('{',{headers:{'Content-Type':'application/json'}}),
    ()=>Response.json({id}),
  ]) {
    const view=firstDraftFixture({template:true,templateWire:wire});
    await assert.rejects(view.render({template:id}));
    const action=fixture(draftAfter,{templateWire:wire});
    assert.equal((await action.actions.appendDraft(scope,confirmedDraft())).kind,'error');
    assert.deepEqual(action.calls,[[path+'/context','GET',null],[path,'GET',null],[templateCatalog+'/'+id,'GET',null]]);
    assert.deepEqual(action.revalidated,[]);
  }

  const complete=()=>Response.json({...selectedTemplate,key:'fictional-template'},
    {headers:{'Content-Type':'Application/JSON; charset=utf-8'}});
  const view=firstDraftFixture({template:true,templateWire:complete});
  assert.match(await view.render({template:id}),/Existing exact draft form/);
  const accepted=fixture(draftAfter,{templateWire:complete});
  assert.equal((await accepted.actions.appendDraft(scope,confirmedDraft())).kind,'success');
  assert.deepEqual(accepted.calls,[...expectedCalls.slice(0,2),[templateCatalog+'/'+id,'GET',null],expectedCalls[2]]);
});

test('the first learner draft with a verified empty template catalog offers existing setup only to template configurators',async()=>{
  for(const configure of [false,true]){
    const f=firstDraftFixture({configure});
    const markup=await f.render();
    assert.match(markup,/Synthetic first enrolled learner/);
    assert.match(markup,/This student’s first draft requires a report card template/);
    assert.match(markup,/No report card templates are set up for this school/);
    assert.doesNotMatch(markup,/Existing exact draft form|No templates on this page/);
    assert.deepEqual(f.calls,[path+'/context',path,templateCatalog+'?limit=25']);
    if(configure){
      assert.ok(markup.includes('href="'+setupUrl+'" data-prefetch="off">Set up the first report card template</a>'));
      assert.match(await f.setup(),/Existing template setup form/);
    }else{
      assert.doesNotMatch(markup,/Set up the first report card template/);
      assert.match(markup,/Ask staff who manage report card templates to set one up/);
      assert.doesNotMatch(await f.setup(),/Existing template setup form/);
    }
  }
});

test('later cursor, selected template, historical report and denied scopes do not claim the school is missing its first template',async()=>{
  const missing=/No report card templates are set up|Set up the first report card template/;
  const later=firstDraftFixture({configure:true,template:true});
  const laterPage=await later.render({after:stableCardId});
  assert.match(laterPage,/No templates on this page|First page/);
  assert.doesNotMatch(laterPage,missing);
  assert.equal(later.calls.at(-1),templateCatalog+'?limit=25&after='+stableCardId);
  const listed=firstDraftFixture({configure:true,template:true});
  assert.match(await listed.render(),/Choose this version/);
  const chosen=await listed.render({template:id});
  assert.match(chosen,/Existing exact draft form/);
  assert.doesNotMatch(chosen,missing);
  const original=firstDraftFixture({configure:true,draft:draftBefore});
  const historical=await original.render({version:'1'});
  assert.match(historical,/Draft version 1/);
  assert.doesNotMatch(historical,missing);
  assert.deepEqual(original.calls,[path+'/context',path+'?version=1']);
  for(const [options,reads] of [
    [{configure:true,canDraft:false},[]],
    [{configure:true,contextDenied:true},[path+'/context']],
    [{configure:true,catalogDenied:true},[path+'/context',path,templateCatalog+'?limit=25']],
  ] as const){
    const denied=firstDraftFixture(options);
    await assert.rejects(denied.render(),deniedComposer);
    assert.deepEqual(denied.calls,reads);
  }
});

test('a versioned draft displays saved learner and term labels, never live context dates, while retaining exact roster recovery',async()=>{
  const historical={...draftBefore,cardRevision:2,content:{...draftBefore.content,
    studentName:'Learner as originally recorded',classLabel:'Original class',section:'B',termLabel:'Original term'}};
  const f=firstDraftFixture({draft:draftAfter,historical});
  const roster=id+'~'+id;
  const html=await f.render({version:'1',roster,rosterAfter:stableCardId});
  assert.match(html,/Read-only saved draft/);
  assert.match(html,/Draft version 1/);
  assert.match(html,/Learner as originally recorded · Original class · Section B/);
  assert.match(html,/Original term · Fixture template · Private snapshot/);
  assert.doesNotMatch(html,/Synthetic first enrolled learner|Term dates|2026-01-01|2026-03-01|Existing exact draft form/);
  const back=discoveryContracts.reportCardDiscoveryUrl(id,{cohort:roster,after:stableCardId}).replaceAll('&','&amp;');
  assert.ok(html.includes('href="'+back+'" data-prefetch="off">Back to class report roster</a>'));
  assert.match(html,/Back to latest draft/);
  assert.deepEqual(f.calls,[path+'/context',path+'?version=1']);
  const current=firstDraftFixture({draft:draftAfter,historical});
  const now=await current.render();
  assert.match(now,/Synthetic first enrolled learner/);
  assert.match(now,/Term dates: <time dateTime="2026-01-01">/);
  assert.match(now,/Existing exact draft form/);
  assert.doesNotMatch(now,/Read-only saved draft/);
});

test('an original-term historical draft fails closed if the exact read returns the newer draft',async()=>{
  // This ordinary fixture exercises the Web read fence, not placement writes or enrolment.
  // With no historical row override, the fixture simulates a valid but incorrectly substituted response.
  const latest={...draftAfter,content:{...draftAfter.content,studentName:'Synthetic newer context only'}};
  const wrong=firstDraftFixture({draft:latest});
  await assert.rejects(wrong.render({version:'1'}),{message:'Unexpected report card version'});
  assert.deepEqual(wrong.calls,[path+'/context',path+'?version=1']);

  const missing=firstDraftFixture();
  await assert.rejects(missing.render({version:'1'}),{message:deniedComposer.message});
  assert.deepEqual(missing.calls,[path+'/context',path+'?version=1']);

  const preserved={...draftBefore,cardRevision:latest.cardRevision,content:{...draftBefore.content,
    studentName:'Synthetic original-term learner'}};
  const exact=firstDraftFixture({draft:latest,historical:preserved});
  const html=await exact.render({version:'1'});
  assert.match(html,/Draft version 1/);
  assert.match(html,/Synthetic original-term learner/);
  assert.doesNotMatch(html,/Synthetic newer context only|Existing exact draft form/);
  assert.deepEqual(exact.calls,[path+'/context',path+'?version=1']);
});

test('the actual selected template composer associates only present data-omission warnings with exact confirmation',async()=>{
  const captured=reportCardDraftSchema.parse({...draftBefore,content:{...content,
    sections:[...content.sections,{kind:'ATTENDANCE_SUMMARY',heading:'Recorded days'}],
    attendance:[{status:'PRESENT',recordedDays:3}],
  }});
  const evidenceIds=['omitted-draft-evidence-detail','omitted-draft-evidence-counts'];
  const remarksId='omitted-draft-remarks';
  const keepEvidence=captured.content.sections.filter(({kind})=>kind!=='TEACHER_REMARKS');
  const keepRemarks=captured.content.sections.filter(({kind})=>kind==='TEACHER_REMARKS');
  for(const {sections,expected} of [
    {sections:[{kind:'PRINCIPAL_REMARKS',heading:'Principal remarks'}],expected:[...evidenceIds,remarksId]},
    {sections:keepRemarks,expected:evidenceIds},
    {sections:keepEvidence,expected:[remarksId]},
    {sections:captured.content.sections,expected:[]},
  ]){
    const editorTemplate=templateContracts.reportTemplateSchema.parse({...selectedTemplate,id:'34f5f2c8-2150-4499-ac5d-13715ae96e31',
      key:'selected-replacement',sections});
    const f=firstDraftFixture({draft:captured,editorTemplate,template:true});
    const html=await f.render({template:editorTemplate.id});
    const confirm=html.match(/<input\b(?=[^>]*name="confirm")[^>]*>/)?.[0];
    assert.ok(confirm);
    const associated=confirm.match(/aria-describedby="([^"]+)"/)?.[1].split(' ')??[];
    assert.deepEqual(associated,expected);
    for(const value of [...evidenceIds,remarksId]){
      assert.equal(html.split('id="'+value+'"').length-1,expected.includes(value)?1:0);
    }
    assert.equal(/Earlier drafts and school records stay unchanged/.test(html),expected.includes(evidenceIds[0]));
    assert.equal(/Existing remarks in omitted sections/.test(html),expected.includes(remarksId));
    assert.deepEqual(f.calls,[path+'/context',path,templateCatalog+'?limit=25',templateCatalog+'/'+editorTemplate.id]);
  }
});

test('a response loss offers a manual check of the original next version, never a success or a resend',()=>{
  const f=fixture(draftAfter,{renderState:uncertain});
  const first=f.markup();
  assert.match(first,/\?version=2&amp;check=1">Check draft version 2</);
  assert.match(first,/A recorded version is not proof that your request saved it/);
  assert.doesNotMatch(first,/View saved draft version/);
  const afterRefresh=renderToStaticMarkup(f.render({...draftAfter,version:4,cardRevision:4}));
  assert.match(afterRefresh,/Check draft version 2/);
  assert.doesNotMatch(afterRefresh,/Check draft version 5|View saved draft version/);
  const idle=fixture(draftAfter).markup();
  assert.doesNotMatch(idle,/Check draft version/);
  assert.deepEqual(f.calls,[]);
});

test('staff can recheck one exact private version with fresh scope, without a latest read or authorship claim',async()=>{
  const exact=firstDraftFixture({versionCheck:()=>Response.json({...draftAfter,cardRevision:5})});
  const markup=await exact.render({version:'2',check:'1'});
  assert.match(markup,/This exact version is recorded\. It does not confirm that your request saved it/);
  assert.match(markup,/Draft version 2/);
  assert.doesNotMatch(markup,/Draft version 5|Existing exact draft form|Check this exact version again/);
  assert.deepEqual(exact.calls,[path+'/context',path+'?version=2']);

  for(const versionCheck of [
    ()=>{throw new FixtureApiError(404);},
    ()=>{throw new FixtureApiError(503);},
    ()=>Response.json(draftAfter,{status:202}),
    ()=>Response.json(draftAfter,{status:206,headers:{'Content-Range':'bytes 0-9/100'}}),
    ()=>Response.json(draftAfter,{headers:{'Content-Range':'bytes 0-9/100'}}),
    ()=>new Response('{broken JSON',{headers:{'Content-Type':'application/json'}}),
    ()=>new Response(JSON.stringify(draftAfter),{headers:{'Content-Type':'text/plain'}}),
    ()=>Response.json({...draftAfter,version:3,cardRevision:3}),
    ()=>Response.json({cardRevision:2}),
  ]){
    const f=firstDraftFixture({versionCheck});
    const status=await f.render({version:'2',check:'1'});
    assert.match(status,/That does not confirm the save failed/);
    assert.match(status,/Check this exact version again/);
    assert.doesNotMatch(status,/This exact version is recorded|Fixture learner|Existing exact draft form/);
    assert.deepEqual(f.calls,[path+'/context',path+'?version=2']);
  }
  const removed=firstDraftFixture({versionCheck:()=>{throw new FixtureApiError(403);}});
  await assert.rejects(removed.render({version:'2',check:'1'}),{message:deniedComposer.message});
  assert.deepEqual(removed.calls,[path+'/context',path+'?version=2']);
  const invalidQueries:Record<string,string>[]=[
    {version:'2',check:'1',template:id},{check:'1'},{version:'2',check:'yes'},{version:'2',check:'1',fromReleasedSource:'fixture'},
  ];
  for(const query of invalidQueries){
    const invalid=firstDraftFixture();
    await assert.rejects(invalid.render(query),{message:deniedComposer.message});
    assert.deepEqual(invalid.calls,[]);
  }
  const noGrant=firstDraftFixture({canDraft:false});
  await assert.rejects(noGrant.render({version:'2',check:'1'}),{message:deniedComposer.message});
  assert.deepEqual(noGrant.calls,[]);
});
