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
const uuid=(n:number)=>'afd248a5-cf00-4df7-a683-'+String(n).padStart(12,'0');
const school=uuid(1),after=uuid(20),request=uuid(21),sibling=uuid(22),categoryId=uuid(3);
const origin='http://127.0.0.1:8080',token='synthetic-leave-reviewer',member='/api/v1/me/schools';
const api='/api/v1/schools/'+school+'/staff-leave',exact=api+'/review/'+request,write=exact+'/decision';
const detail='/workspace/'+school+'/staff-leave/review/'+request;
const pending={id:request,categoryId,categoryLabel:'Synthetic leave',staffLabel:'Synthetic staff',
  startsOn:'2026-12-04',endsOn:'2026-12-04',state:'PENDING',revision:8};
const approved={...pending,state:'APPROVED',revision:9};
const missing=new Error('Synthetic not found'),expired=new Error('Synthetic sign-in needed');
type Query=Record<string,string|string[]|undefined>;
type Decision=(schoolId:string,reviewed:unknown,form:FormData)=>Promise<{kind:string;message?:string}>;
const json=(value:unknown,status=200,headers:HeadersInit={})=>Response.json(value,{status,headers});
function fixture(){
  let clientUncertain=false;
  const modules=new Map<string,Record<string,unknown>>(),calls:Array<readonly [string,string]>=[];
  const invalidations:string[]=[];
  let canReview=true,inSchool=true,writeCount=0;
  let exactResponse:()=>Response=()=>json(pending),writeResponse:()=>Response=()=>json(approved);
  const fetchFixture:typeof fetch=async(url,options)=>{
    assert.ok(url instanceof URL);
    assert.equal(url.origin,origin);
    assert.equal(url.search,'','presentation flag and queue cursor are never sent to exact API');
    assert.equal(options?.cache,'no-store');
    assert.equal(new Headers(options?.headers).get('Authorization'),'Bearer '+token);
    calls.push([options?.method??'GET',url.pathname]);
    if(url.pathname===write){
      assert.equal(options?.method,'PUT');
      assert.deepEqual(JSON.parse(String(options.body)),{decision:'APPROVE',expectedRevision:pending.revision});
      writeCount++;return writeResponse();
    }
    assert.equal(options?.method,'GET');
    assert.equal(options?.body,undefined);
    if(url.pathname===member)return json(inSchool?[{id:school,slug:'synthetic-school',displayName:'Synthetic school',permissions:['leave.review']}]:[]);
    if(url.pathname===api+'/capabilities')return json({canRequest:false,canReview,canConfigure:false,schoolToday:'2026-12-01'});
    assert.equal(url.pathname,exact);
    return exactResponse();
  };
  function load(file:string):Record<string,unknown>{
    const prior=modules.get(file); if(prior)return prior;
    const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,target:ts.ScriptTarget.ES2022,jsx:ts.JsxEmit.ReactJSX,esModuleInterop:true}});
    assert.deepEqual(diagnostics,[]);
    const mod:{exports:Record<string,unknown>}={exports:{}}; modules.set(file,mod.exports);
    compileFunction(outputText,['require','module','exports','fetch','process'])((name:string)=>{
      if(name==='server-only')return {};
      if(name==='next/navigation')return {notFound:()=>{throw missing;},redirect:()=>{throw expired;}};
      if(name==='next/cache')return {revalidatePath:(path:string)=>invalidations.push(path)};
      if(name==='next/headers')return {headers:async()=>new Headers({Origin:origin})};
      if(name.endsWith('.module.css'))return {};
      if(name==='react'&&file.endsWith('/staff-leave/forms.tsx')&&clientUncertain)return {
        ...external('react'),useSyncExternalStore:()=>true,
        useActionState:()=>[{kind:'uncertain',message:'Synthetic uncertain decision'},'/synthetic-not-called',false],
      };
      if(!name.startsWith('.'))return external(name);
      if(name.endsWith('/homework/frame'))return {HomeworkFrame:({children}:{children:ReactNode})=>createElement('main',{},children)};
      if(name==='../../forms')return {LeaveDecisionForm:()=>createElement('p',null,'Synthetic decision control')};
      const path=resolve(dirname(file),name);
      if(path===resolve(web,'lib/auth'))return {sessionToken:async()=>token,appOrigin:()=>origin};
      return load([path,path+'.ts',path+'.tsx'].find(existsSync)??path);
    },mod,mod.exports,fetchFixture,{env:{EDUVERSE_API_ORIGIN:origin}});
    return mod.exports;
  }
  type Page=(args:{params:Promise<{schoolId:string;leaveId:string}>;searchParams:Promise<Query>})=>Promise<ReactNode>;
  const folder=resolve(web,'app/workspace/[schoolId]/staff-leave');
  const decide=load(resolve(folder,'actions.ts')).decideReviewedStaffLeave as Decision;
  const record=load(resolve(folder,'review/[leaveId]/page.tsx')).default as Page;
  return {calls,invalidations,get writeCount(){return writeCount;},
    renderUncertainForm(){
      clientUncertain=true;
      const Form=load(resolve(folder,'forms.tsx')).LeaveDecisionForm as
        (props:{school:string;row:typeof pending;queueAfter:string})=>ReactNode;
      return renderToStaticMarkup(createElement(Form,{school,row:pending,queueAfter:after}));
    },
    exact(next:()=>Response){exactResponse=next;},reply(next:()=>Response){writeResponse=next;},
    dropReview(){canReview=false;},leaveSchool(){inSchool=false;},
    decide(){
      const form=new FormData();form.set('confirmed','yes');form.set('decision','APPROVE');
      return decide(school,pending,form);
    },
    async render(search:Query={},leaveId=request){
      return renderToStaticMarkup(await record({params:Promise.resolve({schoolId:school,leaveId}),searchParams:Promise.resolve(search)}));
    }
  };
}
const checked=[['GET',member],['GET',api+'/capabilities'],['GET',exact]];
function outbound(markup:string,label:string){
  const found=[...markup.matchAll(/<a [^>]*href="([^"]+)"[^>]*>([^<]+)<\/a>/g)].find(([, ,text])=>text===label)?.[1];
  assert.ok(found,'Missing '+label);
  return new URL(found.replaceAll('&amp;','&'),origin);
}
const readback={queueAfter:after,view:'recorded'};

test('a whole exact decision confirms success and does not change scoped native request or invalidation paths',async()=>{
  const f=fixture();assert.equal((await f.decide()).kind,'saved');
  assert.deepEqual(f.calls,[...checked,['PUT',write]]);
  assert.deepEqual(f.invalidations,[detail,detail.slice(0,detail.lastIndexOf('/'))]);
  assert.equal(f.writeCount,1);
});

test('ranged, incomplete, malformed or wrong media decision receipts do not report success or revalidate',async()=>{
  for(const make of [
    ()=>json(approved,200,{'Content-Range':'items 0-0/2'}),
    ()=>json(approved,206),()=>json(approved,202),
    ()=>new Response(JSON.stringify(approved),{headers:{'Content-Type':'text/html'}}),
    ()=>new Response(JSON.stringify(approved)),
    ()=>new Response('{"id":',{headers:{'Content-Type':'application/json'}}),
    ()=>json({...approved,id:sibling}),()=>json({...approved,revision:8}),()=>json(pending),
    ()=>new Response(null,{status:502}),()=>{throw new TypeError('Synthetic lost response');},
  ]){
    const f=fixture();f.reply(make);
    const result=await f.decide();
    assert.equal(result.kind,'uncertain');
    assert.match(result.message??'',/without resending/);
    assert.deepEqual(f.calls,[...checked,['PUT',write]]);
    assert.deepEqual(f.invalidations,[]);
    assert.equal(f.writeCount,1);
  }
});

test('known denial and version conflict remain distinct from uncertain write',async()=>{
  for(const [status,kind] of [[400,'error'],[401,'error'],[403,'error'],[404,'error'],[409,'stale']] as const){
    const f=fixture();f.reply(()=>new Response(null,{status}));
    assert.equal((await f.decide()).kind,kind);
    assert.equal(f.writeCount,1);assert.deepEqual(f.invalidations,[]);
  }
  const changed=fixture();changed.exact(()=>json({...pending,revision:9}));
  assert.equal((await changed.decide()).kind,'stale');
  assert.equal(changed.writeCount,0);
});

test('same exact readback after an uncertain write reads the authorized record once without new write or attribution',async()=>{
  const f=fixture();f.reply(()=>json(approved,200,{'Content-Range':'items 0-0/2'}));
  assert.equal((await f.decide()).kind,'uncertain');
  f.exact(()=>json(approved));f.calls.length=0;
  const current=await f.render(readback);
  assert.match(current,/Approved/);
  assert.match(current,/does not confirm whether your earlier action caused it/);
  assert.doesNotMatch(current,/Synthetic decision control|No notice was sent/);
  assert.deepEqual(f.calls,checked);
  assert.equal(f.writeCount,1);
  const back=outbound(current,'Back to pending requests');
  assert.equal(back.searchParams.get('after'),after);
  // A point view never offers a mutation even if the status stayed pending.
  f.exact(()=>json(pending));
  assert.doesNotMatch(await f.render(readback),/Synthetic decision control/);
  assert.match(await f.render({queueAfter:after}),/Synthetic decision control/);
});

test('corrupt or unavailable exact records retain a same-point read-only retry with no request text',async()=>{
  for(const make of [
    ()=>json(approved,206),()=>json(approved,200,{'Content-Range':'items 0-0/2'}),
    ()=>new Response(JSON.stringify(approved),{headers:{'Content-Type':'text/plain'}}),
    ()=>new Response(null,{status:429}),()=>json({...approved,id:sibling}),
    ()=>new Response('{"id":',{headers:{'Content-Type':'application/json'}}),
  ]){
    const f=fixture();f.exact(make);
    const state=await f.render(readback);
    assert.match(state,/could not be verified/);
    assert.doesNotMatch(state,/Synthetic staff|Synthetic leave|Approved|Synthetic decision control/);
    const retry=outbound(state,'Retry this exact check');
    assert.equal(retry.pathname,detail);
    assert.deepEqual(Object.fromEntries(retry.searchParams),readback);
    assert.deepEqual(f.calls,checked);
    assert.equal(f.writeCount,0);
  }
});

test('readback re-proves school, review grant and specific one-record access, with no fallback',async()=>{
  const malformed=fixture();
  await assert.rejects(malformed.render({view:['recorded','recorded']}),error=>error===missing);
  assert.deepEqual(malformed.calls,[]);
  const revoked=fixture();revoked.dropReview();
  await assert.rejects(revoked.render(readback),error=>error===missing);
  assert.deepEqual(revoked.calls,checked.slice(0,2));
  const foreign=fixture();foreign.leaveSchool();
  await assert.rejects(foreign.render(readback),error=>error===missing);
  assert.deepEqual(foreign.calls,checked.slice(0,1));
  for(const [status,expected] of [[401,expired],[403,missing],[404,missing]] as const){
    const f=fixture();f.exact(()=>new Response(null,{status}));
    await assert.rejects(f.render(readback),error=>error===expected);
    assert.deepEqual(f.calls,checked);
    assert.equal(f.writeCount,0);
  }
});

test('uncertain form disables submission and offers an exact readback link with its queue hint',()=>{
  const f=fixture(),markup=f.renderUncertainForm();
  assert.match(markup,/<fieldset[^>]+disabled/);
  assert.match(markup,/Synthetic uncertain decision/);
  const next=outbound(markup,'Check this exact request without resending');
  assert.equal(next.pathname,detail);
  assert.deepEqual(Object.fromEntries(next.searchParams),readback);
  assert.deepEqual(f.calls,[]);
});
