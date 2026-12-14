import assert from 'node:assert/strict';
import {existsSync,readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {dirname,resolve} from 'node:path';
import {test} from 'node:test';
import {fileURLToPath} from 'node:url';
import {compileFunction} from 'node:vm';
import {createElement,type ReactNode} from 'react';
import {renderToStaticMarkup} from 'react-dom/server';
import ts from 'typescript';

const web=fileURLToPath(new URL('../',import.meta.url)),external=createRequire(import.meta.url);
const id=(n:number)=>'a8f43c41-8efe-48b0-ac88-'+String(n).padStart(12,'0');
const school={id:id(1),slug:'synthetic-school',displayName:'Synthetic school'};
const caseId=id(2),docId=id(3),token='synthetic-staff',origin='http://127.0.0.1:8080';
const caseApp='/workspace/'+school.id+'/admissions/'+caseId;
const app=caseApp+'/test-documents',slot=app+'/'+docId;
const scope='app/workspace/[schoolId]/admissions/[caseId]/test-documents';
const member='/api/v1/me/schools',exact='/api/v1/schools/'+school.id+'/admission-cases/'+caseId;
const pipelineId=id(11),pipelineApi='/api/v1/schools/'+school.id+'/admission-pipelines/'+pipelineId;
type Cursor=string|string[];
type ReturnQuery={after?:Cursor;caseListAfter?:Cursor};
const gate=exact+'/document-content-capability',list=exact+'/documents',availability=list+'/'+docId+'/content/availability';
const noDownload='This slot has a clean scan verdict, but no test file is currently available to download.';
const requiresClean='Only content with a current clean verdict can be downloaded.';
const denied=new Error('Synthetic no access');
const cleanUnavailable={state:'CLEAN',canUpload:false,canDownload:false};

function fixture({status=cleanUnavailable,role=true,gateStatus=200,availabilityStatus=200,listed,listStatus=200}:{
  status?:typeof cleanUnavailable;role?:boolean;gateStatus?:number;availabilityStatus?:number|Error|Response;listStatus?:number|Error;listed?:{id:string;label:string;state:string}[];
}={}){
  const calls:{path:string;query:Record<string,string>}[]=[];
  const slotForms:{documentsUrl:string;caseListAfter?:string}[]=[];
  let currentListStatus=listStatus;
  let currentAvailabilityStatus=availabilityStatus;
  const cache=new Map<string,Record<string,unknown>>();
  const fetchFixture:typeof fetch=async(url,options)=>{
    assert.ok(url instanceof URL);
    assert.equal(url.origin,origin);
    assert.equal(options?.method,'GET');
    assert.equal(options?.cache,'no-store');
    assert.equal(options?.body,undefined);
    assert.equal(new Headers(options?.headers).get('Authorization'),'Bearer '+token);
    const path=url.pathname;
    calls.push({path,query:Object.fromEntries(url.searchParams)});
    if(path===member)return Response.json([{...school,permissions:['admissions.read',...(role?['admissions.documents.manage']:[])]}]);
    if(path===exact)return Response.json({id:caseId,pipelineId,revision:0,reference:'SYNTHETIC-CASE',applicantName:'Fictional applicant',
      stageKey:'intake',stageLabel:'Intake',outcome:'OPEN'});
    if(path===pipelineApi)return Response.json({id:pipelineId,label:'Synthetic admissions',createdAt:'2026-11-27T00:00:00Z',
      stages:[{key:'intake',label:'Intake',entryPoint:true,outcome:'OPEN'},
        {key:'approved',label:'Approved',entryPoint:false,outcome:'ADMITTED'}],
      transitions:[{fromStage:'intake',toStage:'approved'}]});
    if(path===exact+'/history')return Response.json([
      {revision:0,previousStage:null,nextStage:'intake',occurredAt:'2026-11-27T00:00:00Z'},
    ]);
    if(path===exact+'/form-answers')return new Response(null,{status:404});
    if(path===gate)return gateStatus===200?Response.json({enabled:true}):new Response(null,{status:gateStatus});
    if(path===list){
      if(currentListStatus instanceof Error)throw currentListStatus;
      return currentListStatus===200?Response.json(listed??[{id:docId,label:'Synthetic empty slot',state:status.state}]):new Response(null,{status:currentListStatus});
    }
    assert.equal(path,availability,'No binary transfer is performed on a slot GET');
    if(currentAvailabilityStatus instanceof Error)throw currentAvailabilityStatus;
    if(currentAvailabilityStatus instanceof Response)return currentAvailabilityStatus;
    return currentAvailabilityStatus===200?Response.json(status):new Response(null,{status:currentAvailabilityStatus});
  };
  function load(file:string):Record<string,unknown>{
    const cached=cache.get(file);
    if(cached)return cached;
    const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,esModuleInterop:true,
        ignoreDeprecations:'6.0'}});
    assert.deepEqual(diagnostics,[]);
    const module={exports:{}};
    cache.set(file,module.exports);
    const importPath=(name:string):unknown=>{
      if(name==='server-only')return {};
      if(name==='next/navigation')return {notFound:()=>{throw denied;},redirect:()=>{throw denied;}};
      if(name==='next/link')return ({children,href}:{children?:ReactNode;href:string})=>createElement('a',{href},children);
      if(name.endsWith('.module.css'))return {};
      if(!name.startsWith('.'))return external(name);
      const path=resolve(dirname(file),name);
      if(path===resolve(web,'lib/auth'))return {sessionToken:async()=>token};
      if(path===resolve(web,'app/workspace/[schoolId]/admissions/forms'))return {AdmissionUpdateForm:()=>assert.fail('No case write role')};
      if(path===resolve(web,scope,'slot-form'))return {SyntheticSlotForm:({documentsUrl,caseListAfter}:{documentsUrl:string;caseListAfter?:string})=>{
        slotForms.push({documentsUrl,caseListAfter});
        return null;
      }};
      if(path===resolve(web,scope,'[docId]/upload-form')){
        return {SyntheticUploadForm:({statusUrl}:{statusUrl?:string})=>createElement('p',null,'Existing upload form',
          createElement('a',{href:statusUrl},'Refresh slot status'))};
      }
      return load([path,path+'.ts',path+'.tsx'].find(existsSync)??path);
    };
    compileFunction(outputText,['require','module','exports','fetch','process'],{filename:file})(
      importPath,module,module.exports,fetchFixture,{env:{EDUVERSE_API_ORIGIN:origin}});
    return module.exports;
  }
  const entry=load(resolve(web,scope,'[docId]/page.tsx')) as {
    default:(request:{params:Promise<{schoolId:string;caseId:string;docId:string}>;
      searchParams:Promise<ReturnQuery>})=>Promise<ReactNode>;
  };
  return {calls,slotForms,restoreAvailability:()=>{currentAvailabilityStatus=200;},restoreList:()=>{currentListStatus=200;},paths:()=>calls.map(({path})=>path),async renderList(after?:string,caseListAfter?:Cursor){
    const {default:Page}=load(resolve(web,scope,'page.tsx')) as
      typeof import('../app/workspace/[schoolId]/admissions/[caseId]/test-documents/page');
    return renderToStaticMarkup(await Page({params:Promise.resolve({schoolId:school.id,caseId}),searchParams:Promise.resolve({after,caseListAfter})}));
  },async render(after?:Cursor,caseListAfter?:Cursor){
    return renderToStaticMarkup(await entry.default({params:Promise.resolve({schoolId:school.id,caseId,docId}),
      searchParams:Promise.resolve({after,caseListAfter})}));
  },async renderCase(caseListAfter?:Cursor){
    const {default:Page}=load(resolve(web,scope,'../page.tsx')) as
      typeof import('../app/workspace/[schoolId]/admissions/[caseId]/page');
    return renderToStaticMarkup(await Page({params:Promise.resolve({schoolId:school.id,caseId}),searchParams:Promise.resolve({caseListAfter})}));
  }};
}

test('clean verdict without downloadable content is stated explicitly without creating a download or transfer',async()=>{
  const after=id(9),f=fixture();
  const html=await f.render(after);
  assert.match(html,/Clean verdict/);
  assert.ok(html.includes(noDownload));
  assert.ok(!html.includes(requiresClean));
  assert.doesNotMatch(html,/Download exact clean test file|Existing upload form|\/content"/);
  assert.ok(html.includes('href="'+slot+'?after='+after+'">Refresh slot status</a>'));
  assert.deepEqual(f.calls,[{path:member,query:{}},{path:gate,query:{}},{path:availability,query:{}},{path:list,query:{limit:'17',after}}]);
});

test('exact clean download still depends on the availability flag and still points only to its private route',async()=>{
  const f=fixture({status:{...cleanUnavailable,canDownload:true}});
  const html=await f.render();
  assert.ok(!html.includes(noDownload));
  assert.ok(html.includes('href="'+slot+'/content">Download exact clean test file</a>'));
  assert.deepEqual(f.paths(),[member,gate,availability,list]);
});

test('pending, scanning and quarantined states preserve status and never get the clean-only availability message',async()=>{
  for(const [state,heading,canUpload] of [['PENDING','Pending upload',true],['SCANNING','Awaiting scan verdict',false],
    ['QUARANTINED','Quarantined',false]] as const){
    const html=await fixture({status:{state,canUpload,canDownload:false}}).render();
    assert.match(html,new RegExp('<dt>Upload and scan'+(canUpload?' at last check':'')+'</dt><dd>'+heading+'</dd>'));
    assert.ok(!html.includes(noDownload) && html.includes(requiresClean));
    assert.equal(html.includes('Existing upload form'),canUpload);
    assert.doesNotMatch(html,/Download exact clean test file/);
  }
});

test('forbidden capability, no document grant, malformed cursor and denied exact availability stay closed',async()=>{
  const deniedCap=fixture({gateStatus:404});
  await assert.rejects(deniedCap.render(),denied);
  assert.deepEqual(deniedCap.paths(),[member,gate]);
  const noGrant=fixture({role:false});
  await assert.rejects(noGrant.render(),denied);
  assert.deepEqual(noGrant.paths(),[member]);
  const wrongCursor=fixture();
  await assert.rejects(wrongCursor.render([id(9)]),denied);
  assert.deepEqual(wrongCursor.calls,[]);
  const exactDenied=fixture({availabilityStatus:403});
  await assert.rejects(exactDenied.render(),denied);
  assert.deepEqual(exactDenied.paths(),[member,gate,availability,list]);
});


test('clean remains a scanner verdict in the staff document list, with no implied review or binary access',async()=>{
  const f=fixture(),after=id(9);
  const html=await f.renderList(after);
  assert.match(html,/The list shows upload and scan status, not staff review/);
  assert.match(html,/Upload and scan: Clean verdict/);
  assert.ok(html.includes('href="'+slot+'?after='+after+'">Synthetic empty slot</a>'));
  assert.doesNotMatch(html,/verified by staff|Download exact clean test file|Approval granted/i);
  assert.deepEqual(f.calls,[{path:member,query:{}},{path:gate,query:{}},{path:list,query:{limit:'17',after}}]);
});

test('exact slot staff review is not recorded by this tool for a scan verdict, with or without file access',async()=>{
  for(const canDownload of [false,true]){
    const f=fixture({status:{...cleanUnavailable,canDownload}});
    const html=await f.render();
    assert.match(html,/<dt>Upload and scan<[/]dt><dd>Clean verdict<[/]dd><dt>Staff review<[/]dt><dd>Not recorded by this synthetic tool<[/]dd>/);
    assert.match(html,/A clean scan is not a staff review or an admissions decision/);
    assert.equal(html.includes('Download exact clean test file'),canDownload);
    assert.doesNotMatch(html,/Approve enrollment|Verify document|\/review["?]/);
    assert.deepEqual(f.paths(),[member,gate,availability,list]);
  }
  const pending=await fixture({status:{state:'PENDING',canUpload:true,canDownload:false}}).render();
  assert.match(pending,/<dt>Staff review<[/]dt><dd>Not recorded by this synthetic tool<[/]dd>/);
  assert.doesNotMatch(pending,/A clean scan is not|Download exact clean test file/);
});

test('an upload-capable slot labels its pre-upload snapshot and forwards the exact single refresh route',async()=>{
  const after=id(9),f=fixture({status:{state:'PENDING',canUpload:true,canDownload:false}});
  const html=await f.render(after);
  assert.match(html,/<dt>Upload and scan at last check<[/]dt><dd>Pending upload<[/]dd>/);
  assert.equal(html.split('Refresh slot status').length-1,1);
  assert.ok(html.includes('href="'+slot+'?after='+after+'">Refresh slot status</a>'));
  assert.doesNotMatch(html,/Download exact clean test file|A clean scan is not/);
  assert.deepEqual(f.calls,[{path:member,query:{}},{path:gate,query:{}},{path:availability,query:{}},{path:list,query:{limit:'17',after}}]);
});

test('duplicate fictional slot labels describe distinct exact authorized links without adding lookahead or file reads',async()=>{
  const after=id(9);
  const listed=Array.from({length:17},(_,i)=>({id:id(20+i),label:'Fictional label '+i,state:'PENDING'}));
  listed[0]={...listed[0]!,label:'Sample transcript'};
  listed[1]={...listed[1]!,label:'SAMPLE   TRANSCRIPT'};
  listed[16]={...listed[16]!,label:listed[15]!.label};
  const f=fixture({listed}),html=await f.renderList(after);
  assert.ok(html.includes('href="'+app+'/'+listed[0]!.id+'?after='+after+'">Sample transcript<span class="hint"> · Slot 1 on this page</span></a>'));
  assert.ok(html.includes('href="'+app+'/'+listed[1]!.id+'?after='+after+'">SAMPLE   TRANSCRIPT<span class="hint"> · Slot 2 on this page</span></a>'));
  for(const row of listed.slice(0,2)) assert.ok(html.includes('Exact slot: <code class="[overflow-wrap:anywhere]">'+row.id+'</code>'));
  assert.equal(html.split('Exact slot: ').length-1,2);
  assert.ok(html.includes('href="'+app+'/'+listed[15]!.id+'?after='+after+'">'+listed[15]!.label+'</a>'));
  assert.ok(html.includes('href="'+app+'?after='+listed[15]!.id+'">Next page</a>'));
  assert.doesNotMatch(html,new RegExp(listed[16]!.id+'|Download exact|Upload to this exact slot|Staff review recorded'));
  assert.deepEqual(f.calls,[{path:member,query:{}},{path:gate,query:{}},{path:list,query:{limit:'17',after}}]);
});

test('a temporary case document-list failure announces no verified list and a same-page retry without exposing creation',async()=>{
  for(const listStatus of [502,new DOMException('Internal timeout diagnostic','TimeoutError')]){
    const after=id(9),f=fixture({listStatus});
    const html=await f.renderList(after);
    assert.match(html,/<h2 id="test-document-slots">Document slots<[/]h2>/);
    assert.match(html,/<p id="test-slots-unavailable" role="status">This page of document slots could not be checked/);
    assert.ok(html.includes('href="'+app+'?after='+after+'" aria-describedby="test-slots-unavailable">Reload this document list</a>'));
    assert.doesNotMatch(html,/Synthetic empty slot|No document slots on this page|Next page|Create a test slot|Internal timeout diagnostic/);
    const expected=[{path:member,query:{}},{path:gate,query:{}},{path:list,query:{limit:'17',after}}];
    assert.deepEqual(f.calls,expected);
    f.restoreList();
    const rechecked=await f.renderList(after);
    assert.match(rechecked,/Synthetic empty slot/);
    assert.match(rechecked,/Create a test slot/);
    assert.doesNotMatch(rechecked,/Reload this document list/);
    assert.deepEqual(f.calls,[...expected,...expected]);
  }
  const empty=await fixture({listed:[]}).renderList(id(9));
  assert.match(empty,/No document slots on this page/);
  assert.match(empty,/Create a test slot/);
  assert.doesNotMatch(empty,/Reload this document list/);
});

test('case list recovery does not catch denied, missing, malformed or unauthorized responses',async()=>{
  for(const listStatus of [401,403,404]){
    const f=fixture({listStatus});
    await assert.rejects(f.renderList(),denied);
    assert.deepEqual(f.paths(),[member,gate,list]);
  }
  await assert.rejects(fixture({listStatus:new TypeError('Unexpected program failure')}).renderList(),/Unexpected program failure/);
  await assert.rejects(fixture({listed:[{id:'not-a-slot',label:'Synthetic',state:'PENDING'}]}).renderList(),{name:'ZodError'});
  const role=fixture({role:false,listStatus:503});
  await assert.rejects(role.renderList(),denied);
  assert.deepEqual(role.paths(),[member]);
});

function href(html:string,label:string){
  const raw=[...html.matchAll(/<a [^>]*href="([^"]+)"[^>]*>([^<]+)<\/a>/g)].find(([, , text])=>text===label)?.[1];
  assert.ok(raw,'Missing exact link '+label);
  const url=new URL(raw.replaceAll('&amp;','&'),origin);
  return {path:url.pathname,query:Object.fromEntries(url.searchParams)};
}

test('a paged admission case keeps its queue position across a gated existing slot round trip',async()=>{
  const caseListAfter=id(19),after=id(0),f=fixture();
  const fromCase=href(await f.renderCase(caseListAfter),'Synthetic document testing');
  assert.deepEqual(fromCase,{path:app,query:{caseListAfter}});
  const listPage=await f.renderList(after,fromCase.query.caseListAfter);
  const selected=href(listPage,'Synthetic empty slot');
  assert.deepEqual(selected,{path:slot,query:{after,caseListAfter}});
  const before=f.calls.length;
  const detail=await f.render(selected.query.after,selected.query.caseListAfter);
  assert.deepEqual(href(detail,'Refresh slot status'),selected);
  assert.deepEqual(f.calls.slice(before),[{path:member,query:{}},{path:gate,query:{}},{path:availability,query:{}},{path:list,query:{limit:'17',after}}]);
  const back=href(detail,'Synthetic admission documents');
  assert.deepEqual(back,{path:app,query:{after,caseListAfter}});
  const documents=await f.renderList(back.query.after,back.query.caseListAfter);
  assert.deepEqual(href(documents,'First page'),{path:app,query:{caseListAfter}});
  const backToCase=href(documents,'Admission case');
  assert.deepEqual(backToCase,{path:caseApp,query:{caseListAfter}});
  assert.deepEqual(href(await f.renderCase(backToCase.query.caseListAfter),'Admissions'),
    {path:'/workspace/'+school.id+'/admissions',query:{after:caseListAfter}});
  assert.ok(!f.calls.some(({query})=>'caseListAfter' in query));

  const listed=Array.from({length:17},(_,i)=>({id:id(40+i),label:'Fictional slot '+i,state:'PENDING'}));
  const pagedRead=fixture({listed});
  const paged=await pagedRead.renderList(after,caseListAfter);
  assert.deepEqual(pagedRead.slotForms,[{documentsUrl:app+'?caseListAfter='+caseListAfter,caseListAfter}]);
  assert.deepEqual(href(paged,'Next page'),{path:app,query:{after:listed[15]!.id,caseListAfter}});
  const outage=await fixture({listStatus:503}).renderList(after,caseListAfter);
  assert.deepEqual(href(outage,'Reload this document list'),{path:app,query:{after,caseListAfter}});
});

test('document read still refuses invalid duplicate queue context and requires the same document scope',async()=>{
  const after=id(0),caseListAfter=id(19);
  const malformed=fixture();
  await assert.rejects(malformed.renderList(after,[caseListAfter,caseListAfter]),denied);
  await assert.rejects(malformed.render(after,[caseListAfter,caseListAfter]),denied);
  assert.deepEqual(malformed.calls,[]);
  const deniedRole=fixture({role:false});
  await assert.rejects(deniedRole.render(after,caseListAfter),denied);
  assert.deepEqual(deniedRole.paths(),[member]);
  const lostCapability=fixture({gateStatus:404});
  await assert.rejects(lostCapability.renderList(after,caseListAfter),denied);
  assert.deepEqual(lostCapability.paths(),[member,gate]);
});

test('an unchecked bookmarked slot offers neutral recovery without displaying an unverified slot',async()=>{
  const after=id(9),caseListAfter=id(19);
  for(const f of [fixture({availabilityStatus:503,listStatus:503,status:{...cleanUnavailable,canDownload:true}}),
    fixture({availabilityStatus:new DOMException('Internal timeout diagnostic','TimeoutError'),listed:[]})]){
    const page=await f.render(after,caseListAfter);
    assert.match(page,/Test document status unavailable/);
    assert.match(page,/No document details or file actions are shown/);
    assert.doesNotMatch(page,/Exact slot:|Staff review|Clean verdict|Existing upload form|Download exact|Internal timeout/);
    assert.deepEqual(href(page,'Try checking the document again'),{path:slot,query:{after,caseListAfter}});
    assert.deepEqual(href(page,'Synthetic admission documents'),{path:app,query:{after,caseListAfter}});
    assert.deepEqual(f.calls,[{path:member,query:{}},{path:gate,query:{}},{path:availability,query:{}},
      {path:list,query:{limit:'17',after}}]);
    f.restoreAvailability();
    const fresh=await f.render(after,caseListAfter);
    assert.match(fresh,/Exact slot:/);
    assert.doesNotMatch(fresh,/Test document status unavailable/);
  }
});

test('an uncorroborated slot rejection still uses existing inaccessible response',async()=>{
  for(const status of [401,403,404]){
    const f=fixture({availabilityStatus:status,listStatus:503});
    await assert.rejects(f.render(id(9),id(19)),denied);
    assert.deepEqual(f.paths(),[member,gate,availability,list]);
  }
});


test('incomplete exact slot availability cannot establish verified custody or file controls',async context=>{
  const after=id(0),caseListAfter=id(19);
  const clean={...cleanUnavailable,canDownload:true};
  const pending={state:'PENDING',canUpload:true,canDownload:false};
  for(const entry of [
    {name:'queued clean scan',status:clean,envelope:{status:202}},
    {name:'partial clean scan',status:clean,envelope:{status:206}},
    {name:'partial pending upload',status:pending,envelope:{status:206}},
    {name:'range-marked clean scan',status:clean,envelope:{headers:{'Content-Range':'bytes 0-10/100'}}},
  ]){
    await context.test(entry.name,async()=>{
      const f=fixture({status:entry.status,availabilityStatus:Response.json(entry.status,entry.envelope)});
      const html=await f.render(after,caseListAfter);
      assert.match(html,/<dd>Could not be verified<[/]dd>/);
      assert.match(html,/Upload and download are unavailable until the file status can be checked/);
      assert.match(html,/Not recorded by this synthetic tool/);
      assert.doesNotMatch(html,/Clean verdict|A clean scan|Pending upload|Download exact clean test file|Existing upload form/);
      const retry=href(html,'Refresh slot status');
      assert.deepEqual(retry,{path:slot,query:{after,caseListAfter}});
      assert.deepEqual(href(html,'Synthetic admission documents'),{path:app,query:{after,caseListAfter}});
      const expected=[{path:member,query:{}},{path:gate,query:{}},{path:availability,query:{}},{path:list,query:{limit:'17',after}}];
      assert.deepEqual(f.calls,expected);
      f.restoreAvailability();
      const fresh=await f.render(retry.query.after,retry.query.caseListAfter);
      assert.match(fresh,entry.status.canDownload?/Download exact clean test file/:/Existing upload form/);
      assert.doesNotMatch(fresh,/<dd>Could not be verified<[/]dd>/);
      assert.deepEqual(f.calls,[...expected,...expected]);
    });
  }
});

test('unconfirmed exact slot availability and no list corroboration reveal no slot details',async()=>{
  const after=id(0),caseListAfter=id(19),status={...cleanUnavailable,canDownload:true};
  const f=fixture({status,listed:[],availabilityStatus:Response.json(status,{status:206})});
  const html=await f.render(after,caseListAfter);
  assert.match(html,/Test document status unavailable/);
  assert.doesNotMatch(html,/Exact slot:|Clean verdict|Staff review|Download exact clean test file|Existing upload form/);
  assert.deepEqual(href(html,'Try checking the document again'),{path:slot,query:{after,caseListAfter}});
  assert.deepEqual(f.paths(),[member,gate,availability,list]);
});
