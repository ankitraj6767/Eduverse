import assert from 'node:assert/strict';
import test from 'node:test';
import {existsSync,readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {dirname,resolve} from 'node:path';
import {fileURLToPath} from 'node:url';
import {compileFunction} from 'node:vm';
import {createElement,type ReactNode} from 'react';
import {renderToStaticMarkup} from 'react-dom/server';
import ts from 'typescript';

const web=fileURLToPath(new URL('../',import.meta.url)),external=createRequire(import.meta.url),origin='http://127.0.0.1:8080';
const id=(n:number)=>'8bf764f4-dc8a-475d-8dd5-'+n.toString(16).padStart(12,'0');
const school=id(1),caseId=id(2),studentId=id(3),pipelineId=id(4),caseListAfter=id(5),other=id(6);
const token='synthetic-admission-bonafide-session',returnContext={caseId,caseListAfter,revisionAfter:0};
const denied=new Error('not-found'),signedOut=new Error('sign-in');
const prefix='/api/v1/schools/'+school,casePath=prefix+'/admission-cases/'+caseId,studentPath=prefix+'/students/'+studentId;
const enrollmentPath=casePath+'/enrollment',certificateRoot=studentPath+'/certificates',certificateCap=certificateRoot+'/capabilities',first=certificateRoot+'?limit=21';
const enrolledAt='2090-05-01T23:15:00-02:00';
const applicant={id:caseId,pipelineId,reference:'CASE-A',applicantName:'Synthetic applicant',stageKey:'approved',stageLabel:'Approved',outcome:'ADMITTED',revision:2};
const enrolled={caseId,studentId,studentNumber:'STUDENT-A',enrolledAt};
const student={id:studentId,studentNumber:'STUDENT-A',displayName:'Synthetic enrolled student',revision:1};
const rawJwtKey=Buffer.alloc(32,62),member='/api/v1/me/schools';
const grants=['admissions.read','students.read','certificates.review'];
const cap={canDraft:false,canReview:true,canPublish:false,schoolToday:'2090-05-01',
  schoolLabel:'Never render captured school',studentLabel:'Never render captured learner',eligibleYears:[]};
const record=(n:number)=>({id:id(100+n),kind:'BONAFIDE',reference:'BON-'+String(n).padStart(2,'0'),
  schoolLabel:'Never render captured school',studentLabel:'Never render captured learner',
  academicYearLabel:'Never render captured year',classLabel:'Never render captured class',section:'Never render captured section',
  capturedOn:'2090-05-01',issuedOn:n===1?'2090-05-02':null,state:n===1?'RELEASED':'DRAFT',revision:n===1?2:0});
const defaultPaths:Record<string,unknown>={[casePath]:applicant,[enrollmentPath]:enrolled,[studentPath]:student,
  [certificateCap]:cap,[first]:[record(1),record(2)]};
const readTrace=[member,casePath,enrollmentPath,studentPath,certificateCap,first,member,casePath,enrollmentPath,studentPath,certificateCap];

function fixture(override?:(path:string,n:number)=>unknown){
  const trace:string[]=[], cache=new Map<string,Record<string,unknown>>();
  const fetchFixture:typeof fetch=async(url,options)=>{
    assert.ok(url instanceof URL);
    assert.equal(url.origin,origin);
    assert.equal(options?.cache,'no-store');
    assert.equal(options?.method,'GET');
    assert.equal(new Headers(options?.headers).get('Authorization'),'Bearer '+token);
    const path=url.pathname+url.search;
    trace.push(path);
    const supplied=override?.(path,trace.filter(current=>current===path).length);
    if(supplied instanceof Response)return supplied;
    if(path===member)return Response.json([{id:school,slug:'synthetic-admissions',displayName:'Current school',permissions:supplied??grants}]);
    assert.ok(path in defaultPaths||supplied!==undefined,'unexpected '+path);
    const headers=path.startsWith(certificateRoot)?{'Cache-Control':'no-store'}:undefined;
    return Response.json(supplied??defaultPaths[path],{headers});
  };
  function load(file:string):Record<string,unknown>{
    const memoized=cache.get(file);
    if(memoized)return memoized;
    const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,esModuleInterop:true,ignoreDeprecations:'6.0'}});
    assert.deepEqual(diagnostics,[]);
    const module={exports:{}};cache.set(file,module.exports);
    const lookup=(name:string):unknown=>{
      if(name==='server-only'||name.endsWith('.module.css'))return {};
      if(name==='next/navigation')return {notFound:()=>{throw denied;},redirect:()=>{throw signedOut;}};
      if(name==='next/headers')return {headers:async()=>new Headers({origin})};
      if(name==='next/cache')return {revalidatePath:()=>{}};
      if(name==='next/link')return ({children,href}:{children:ReactNode;href:string})=>createElement('a',{href},children);
      if(name.endsWith('/print-controls'))return {RevalidatePrivatePage:()=>null};
      if(!name.startsWith('.'))return external(name);
      const path=resolve(dirname(file),name);
      if(path===resolve(web,'lib/auth'))return {sessionToken:async()=>token,key:()=>rawJwtKey,appOrigin:()=>origin};
      return load([path+'.ts',path+'.tsx',path].find(existsSync)??path);
    };
    compileFunction(outputText,['require','module','exports','fetch','process'],{filename:file})(
      lookup,module,module.exports,fetchFixture,{env:{EDUVERSE_API_ORIGIN:origin}});
    return module.exports;
  }
  const route=resolve(web,'app/workspace/[schoolId]/admissions/[caseId]');
  async function seal(extra:{owner?:string;student?:string;revision?:number}={}){
    const {sealAdmissionCertificateReview}=load(resolve(web,'lib/admission-certificate-review.ts')) as
      typeof import('../lib/admission-certificate-review');
    return sealAdmissionCertificateReview(rawJwtKey,extra.owner??token,{
      school,student:extra.student??studentId,pipeline:pipelineId,source:returnContext,revision:extra.revision??2,enrolledAt,
    });
  }
  return {trace,seal,async render(selection?:string,requestedCase=caseId){
    const {default:Page}=load(resolve(route,'certificates/page.tsx')) as
      typeof import('../app/workspace/[schoolId]/admissions/[caseId]/certificates/page');
    return renderToStaticMarkup(await Page({params:Promise.resolve({schoolId:school,caseId:requestedCase}),
      searchParams:Promise.resolve({selection:selection??await seal()})}));
  },async renderCase(){
    const {default:Case}=load(resolve(route,'page.tsx')) as typeof import('../app/workspace/[schoolId]/admissions/[caseId]/page');
    return renderToStaticMarkup(await Case({params:Promise.resolve({schoolId:school,caseId}),
      searchParams:Promise.resolve({caseListAfter,revisionAfter:'0'})}));
  }};
}

const caseEvidence={
  [prefix+'/admission-pipelines/'+pipelineId]:{id:pipelineId,label:'Fictional workflow',createdAt:enrolledAt,
    stages:[{key:'received',label:'Received',entryPoint:true,outcome:'OPEN'},{key:'approved',label:'Approved',entryPoint:false,outcome:'ADMITTED'}],
    transitions:[{fromStage:'received',toStage:'approved'}]},
  [casePath+'/history?limit=25&after=0']:[{previousStage:'received',nextStage:'approved',revision:2,occurredAt:enrolledAt}],
  [casePath+'/form-answers']:new Response(null,{status:404}),
};
function caseFixture(permissions?:string[]){
  return fixture((path)=>{
    if(path===member)return permissions;
    const answer=(caseEvidence as Record<string,unknown>)[path];
    return answer instanceof Response?answer.clone():answer;
  });
}
function href(html:string,label:string){
  const link=html.match(new RegExp('href="([^"]+)"[^>]*>'+label))?.[1];
  assert.ok(link,'Missing exact '+label+' link');
  return new URL(link.replaceAll('&amp;','&'),origin);
}

test('authorized recorded admission opens only exact read-only Bonafide references and preserves its source',async()=>{
  const f=caseFixture();
  const html=await f.renderCase();
  const url=href(html,'Review Bonafide records for this enrolled student');
  assert.equal(url.pathname,'/workspace/'+school+'/admissions/'+caseId+'/certificates');
  assert.ok(url.searchParams.get('selection'));
  assert.ok(!url.href.includes(studentId));
  assert.ok(!f.trace.some(path=>path.includes('/certificates')));
  f.trace.length=0;
  const dest=await f.render(url.searchParams.get('selection')!);
  assert.match(dest,/BON-01.*Released in Eduverse/);
  assert.match(dest,/BON-02.*Private draft/);
  assert.doesNotMatch(dest,/Never render captured|Synthetic enrolled student|Open exact certificate|type="submit".*Publish|\.pdf|BON-21/);
  assert.equal(href(dest,'Back to this admission case').searchParams.get('caseListAfter'),caseListAfter);
  assert.equal(href(dest,'Back to this admission case').searchParams.get('revisionAfter'),'0');
  assert.deepEqual(f.trace,readTrace);
  const without=caseFixture(grants.slice(0,2));
  assert.doesNotMatch(await without.renderCase(),/Review Bonafide records for this enrolled student/);
  assert.ok(!without.trace.some(path=>path.includes('/certificates')));
});

test('wrong actor, case, sibling student or revision must stop before certificates',async()=>{
  const f=fixture();
  await assert.rejects(f.render(await f.seal({owner:'different actor'})),denied);
  await assert.rejects(f.render(await f.seal(),other),denied);
  assert.deepEqual(f.trace,[member,member]);
  for(const altered of [
    {sibling:true,changed:false},{sibling:false,changed:true},
  ]){
    const scoped=fixture();
    await assert.rejects(scoped.render(await scoped.seal({student:altered.sibling?other:studentId,revision:altered.changed?1:2})),denied);
    assert.ok(!scoped.trace.some(path=>path.includes('/certificates')));
  }
});

test('late loss of certificate access or enrolled learner suppresses all earlier references',async()=>{
  for(const change of ['membership','case','student','capability']){
    const f=fixture((path,n)=>{
      if(n!==2)return;
      if(change==='membership'&&path===member)return grants.slice(0,2);
      if(change==='case'&&path===casePath)return {...applicant,revision:3};
      if(change==='student'&&path===studentPath)return {...student,studentNumber:'Another enrollment'};
      if(change==='capability'&&path===certificateCap)return new Response(null,{status:403});
    });
    await assert.rejects(f.render(),denied);
    assert.equal(f.trace.filter(p=>p===first).length,1);
  }
});

test('temporary, ranged or uncacheable-proof responses show only an exact retry, not false emptiness',async()=>{
  for(const answer of [
    ()=>new Response(null,{status:503}),
    ()=>Response.json([record(1)],{status:206,headers:{'Cache-Control':'no-store'}}),
    ()=>Response.json([record(1)],{headers:{'Cache-Control':'private, max-age=20'}}),
  ]){
    const f=fixture(path=>path===first?answer():undefined);
    const original=await f.seal();
    const html=await f.render(original);
    assert.match(html,/No references or states are shown/);
    assert.doesNotMatch(html,/BON-01|No Bonafide records|Next certificate page/);
    assert.equal(href(html,'Check this same certificate page again').searchParams.get('selection'),original);
  }
});

test('certificate paging uses its sealed exact cursor, never a URL student ID or lookahead row',async()=>{
  const later=certificateRoot+'?limit=21&after='+id(120);
  const f=fixture(path=>path===first?Array.from({length:21},(_,i)=>record(i+1)):
    path===later?[record(21)]:undefined);
  const firstHtml=await f.render();
  assert.doesNotMatch(firstHtml,/BON-21/);
  const link=href(firstHtml,'Next certificate page');
  assert.ok(!link.href.includes(studentId)&&!link.href.includes(id(120)));
  const laterHtml=await f.render(link.searchParams.get('selection')!);
  assert.match(laterHtml,/BON-21/);
  assert.doesNotMatch(laterHtml,/BON-20|Next certificate page/);
  assert.ok(f.trace.includes(later));
});
