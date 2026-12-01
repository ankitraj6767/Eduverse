import assert from 'node:assert/strict';
import {existsSync,readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {dirname,resolve} from 'node:path';
import test from 'node:test';
import {fileURLToPath} from 'node:url';
import {compileFunction} from 'node:vm';
import {createElement,type ReactNode} from 'react';
import {renderToStaticMarkup} from 'react-dom/server';
import ts from 'typescript';

const web=fileURLToPath(new URL('../',import.meta.url)),external=createRequire(import.meta.url);
const id=(n:number)=>'dc83e04e-2720-4032-ac3e-'+String(n).padStart(12,'0');
const [schoolId,yearId,termId,classId,subjectId]=[1,2,3,4,5].map(id);
const scope={schoolId,yearId,termId,classId,subjectId};
const origin='http://127.0.0.1:8080',token='synthetic-objective-reader';
const schoolApi='/api/v1/schools/'+schoolId,capability=schoolApi+'/curriculum-objectives/capabilities';
const objectiveApi=schoolApi+'/academic-years/'+yearId+'/terms/'+termId+'/classes/'+classId+'/subjects/'+subjectId+'/curriculum-objectives';
const workspace='/workspace/'+schoolId;
const base=workspace+'/curriculum-objectives',exact=[base,yearId,termId,classId,subjectId].join('/');
const yearsApi=schoolApi+'/academic-years',yearApi=yearsApi+'/'+yearId;
const schoolYear={id:yearId,label:'Private year',startsOn:'2090-01-01',endsOn:'2090-12-31'};
const denied=new Error('Synthetic not found'),renew=new Error('Synthetic sign-in required');
const scopedContext={academicYearLabel:'Private year',termLabel:'Private term',classLabel:'Private class',section:'Z',
  subjectCode:'SYNTH',subjectLabel:'Private subject'};

function fixture({editable=false,canManage=false,hasClass=true,hasTerm=true,hasSubject=true}:{
  editable?:boolean;canManage?:boolean;hasClass?:boolean;hasTerm?:boolean;hasSubject?:boolean;
}={}){
  const modules=new Map<string,Record<string,unknown>>(),calls:string[]=[];
  let permitted=true,contextStatus=200,publication:()=>Response=()=>Response.json({snapshotId:id(6),objectives:['Explain a fictional example.']});
  const request:typeof fetch=async(url,options)=>{
    assert.ok(url instanceof URL);
    assert.equal(url.origin,origin);
    assert.equal(url.search,'');
    assert.equal(options?.method,'GET');
    assert.equal(options?.cache,'no-store');
    assert.equal(options?.body,undefined);
    assert.equal(new Headers(options?.headers).get('Authorization'),'Bearer '+token);
    calls.push(url.pathname);
    if(url.pathname==='/api/v1/me/schools')return Response.json([{id:schoolId,displayName:'Synthetic school',slug:'synthetic-school',
      permissions:['academics.read','curriculum_objectives.read',...(editable?['curriculum_objectives.draft']:[]),...(canManage?['academics.manage']:[])]}]);
    if(url.pathname===capability)return Response.json({canRead:permitted,canDraft:editable,canPublish:false});
    if(url.pathname===yearsApi)return Response.json([schoolYear]);
    if(url.pathname===yearApi+'/classes')return Response.json(hasClass?[{id:classId,yearId,label:'Private class',section:'Z'}]:[]);
    if(url.pathname===yearApi+'/terms')return Response.json(hasTerm?[{...schoolYear,id:termId,label:'Private term'}]:[]);
    if(url.pathname===yearApi+'/subjects')return Response.json(hasSubject?[{id:subjectId,code:'SYNTH',label:'Private subject'}]:[]);
    if(url.pathname===objectiveApi+'/context')return contextStatus===200?Response.json(scopedContext):new Response(null,{status:contextStatus});
    if(url.pathname===objectiveApi+'/draft'&&editable)return new Response(null,{status:404});
    assert.equal(url.pathname,objectiveApi+'/published');
    return publication();
  };
  function load(file:string):Record<string,unknown>{
    const prior=modules.get(file); if(prior)return prior;
    const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,target:ts.ScriptTarget.ES2022,jsx:ts.JsxEmit.ReactJSX,esModuleInterop:true}});
    assert.deepEqual(diagnostics,[]);
    const mod:{exports:Record<string,unknown>}={exports:{}}; modules.set(file,mod.exports);
    compileFunction(outputText,['require','module','exports','fetch','process'])((name:string)=>{
      if(name==='server-only'||name.endsWith('.module.css'))return {};
      if(name==='next/navigation')return {notFound:()=>{throw denied;},redirect:(to:string)=>{assert.equal(to,'/workspace');throw renew;}};
      if(!name.startsWith('.'))return external(name);
      const path=resolve(dirname(file),name);
      if(path===resolve(web,'lib/auth'))return {sessionToken:async()=>token};
      if(name.endsWith('/homework/frame'))return {HomeworkFrame:({children}:{children:ReactNode})=>createElement('main',{},children)};
      if(name.endsWith('/forms'))return {ScopeReviewText:()=>createElement('span',null,scopedContext.subjectLabel),
        ObjectiveDraftForm:()=>assert.fail('No unverified editor'),
        ObjectiveMetadataWithdrawalForm:()=>assert.fail('No unverified action'),
        ObjectivePointerForm:()=>assert.fail('No unverified action')};
      return load([path,path+'.ts',path+'.tsx'].find(existsSync)??path);
    },mod,mod.exports,request,{env:{EDUVERSE_API_ORIGIN:origin}});
    return mod.exports;
  }
  const route=load(resolve(web,'app/workspace/[schoolId]/curriculum-objectives/[yearId]/[termId]/[classId]/[subjectId]/page.tsx')) as typeof import('../app/workspace/[schoolId]/curriculum-objectives/[yearId]/[termId]/[classId]/[subjectId]/page.tsx');
  return {calls,denyRead(){permitted=false;},setContext(status:number){contextStatus=status;},setPublication(reply:()=>Response){publication=reply;},
    async landing(query:Record<string,string|string[]|undefined>){
      calls.length=0;
      const chooser=load(resolve(web,'app/workspace/[schoolId]/curriculum-objectives/page.tsx')) as
        typeof import('../app/workspace/[schoolId]/curriculum-objectives/page.tsx');
      return renderToStaticMarkup(await chooser.default({params:Promise.resolve({schoolId}),searchParams:Promise.resolve(query)}));
    },
    async render(){
      calls.length=0;
      return renderToStaticMarkup(await route.default({params:Promise.resolve(scope)}));
    }};
}
const authorisedReads=['/api/v1/me/schools',capability,objectiveApi+'/context',objectiveApi+'/published'];

test('a verified read-only objective can retry its exact publication after only a temporary read failure',async()=>{
  const f=fixture();
  const healthy=await f.render();
  assert.match(healthy,/Explain a fictional example/);
  assert.doesNotMatch(healthy,/Retry these exact objectives/);
  assert.deepEqual(f.calls,authorisedReads);
  for(const reply of [502,503,504].map(status=>()=>new Response(null,{status})).concat([()=>{
    throw new DOMException('Synthetic timeout','TimeoutError');}])){
    f.setPublication(reply);
    const temporary=await f.render();
    assert.match(temporary,/Could not check published objectives right now/);
    assert.ok(temporary.includes('href="'+exact+'">Retry these exact objectives</a>'));
    assert.ok(temporary.includes('href="'+base+'?yearId='+yearId+'">Choose another academic scope</a>'));
    assert.doesNotMatch(temporary,/Private subject|fictional example|No objectives are published|Saved private draft|Edit private curriculum objectives/);
    assert.deepEqual(f.calls,authorisedReads);
  }
  f.setPublication(()=>Response.json({snapshotId:id(7),objectives:['Explain a fresh example.']}));
  assert.match(await f.render(),/Explain a fresh example/);
  assert.deepEqual(f.calls,authorisedReads);
  f.denyRead();
  await assert.rejects(f.render(),err=>err===denied);
  assert.deepEqual(f.calls,authorisedReads.slice(0,2));
});

test('objective read retry is not shown for initial failures, denied or invalid responses, absence, or editable scopes',async()=>{
  const f=fixture();
  f.setContext(503);
  await assert.rejects(f.render(),{status:503});
  assert.deepEqual(f.calls,authorisedReads.slice(0,3));
  f.setContext(200);
  for(const [status,expected] of [[401,renew],[403,denied],[429,{status:429}]] as const){
    f.setPublication(()=>new Response(null,{status}));
    await assert.rejects(f.render(),expected instanceof Error?err=>err===expected:expected);
    assert.deepEqual(f.calls,authorisedReads);
  }
  f.setPublication(()=>Response.json({objectives:[]}));
  await assert.rejects(f.render(),{name:'ZodError'});
  f.setPublication(()=>new Response(null,{status:404}));
  const absent=await f.render();
  assert.match(absent,/No objectives are published for this exact scope/);
  assert.doesNotMatch(absent,/Retry these exact objectives/);
  const editor=fixture({editable:true});
  editor.setPublication(()=>new Response(null,{status:503}));
  await assert.rejects(editor.render(),{status:503});
  assert.deepEqual(editor.calls,[...authorisedReads.slice(0,3),objectiveApi+'/draft',objectiveApi+'/published']);
});

const selectorReads=['/api/v1/me/schools',capability,yearsApi,yearApi+'/classes',yearApi+'/terms',yearApi+'/subjects'];
const classSetup=workspace+'/academics?year='+yearId,termSubjectSetup=workspace+'/curriculum?year='+yearId;
test('a verified manager with missing curriculum objective prerequisites can open only the required exact-year setup',async()=>{
  for(const {present,classMissing,curriculumMissing} of [
    {present:{hasClass:false},classMissing:true,curriculumMissing:false},
    {present:{hasTerm:false},classMissing:false,curriculumMissing:true},
    {present:{hasSubject:false},classMissing:false,curriculumMissing:true},
    {present:{hasClass:false,hasTerm:false},classMissing:true,curriculumMissing:true},
  ]){
    const f=fixture({canManage:true,...present}),html=await f.landing({yearId});
    assert.equal(html.includes('href="'+classSetup+'">Open class setup for this year</a>'),classMissing);
    assert.equal(html.includes('href="'+termSubjectSetup+'">Open term and subject setup for this year</a>'),curriculumMissing);
    assert.doesNotMatch(html,/Open this exact objectives workspace/);
    assert.deepEqual(f.calls,selectorReads);
  }
});

test('read-only, wrong year, revoked capability and ready curriculum objective selection keep existing authority',async()=>{
  const reader=fixture({hasClass:false,hasTerm:false,hasSubject:false});
  assert.doesNotMatch(await reader.landing({yearId}),/Open (class|term and subject) setup/);
  assert.deepEqual(reader.calls,selectorReads);

  const manager=fixture({canManage:true});
  assert.doesNotMatch(await manager.landing({}),/Open (class|term and subject) setup/);
  assert.deepEqual(manager.calls,selectorReads.slice(0,3));
  await assert.rejects(manager.landing({yearId:id(99)}),denied);
  assert.deepEqual(manager.calls,selectorReads.slice(0,3));
  const html=await manager.landing({yearId,termId,classId,subjectId});
  assert.ok(html.includes('href="'+exact+'">Open this exact objectives workspace</a>'));
  assert.doesNotMatch(html,/Open (class|term and subject) setup/);
  assert.deepEqual(manager.calls,selectorReads);

  manager.denyRead();
  await assert.rejects(manager.landing({yearId}),denied);
  assert.deepEqual(manager.calls,selectorReads.slice(0,2));
});
