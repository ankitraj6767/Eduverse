import assert from 'node:assert/strict';
import {existsSync,readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {dirname,resolve} from 'node:path';
import {test} from 'node:test';
import {fileURLToPath} from 'node:url';
import {compileFunction} from 'node:vm';
import {type ReactNode} from 'react';
import {renderToStaticMarkup} from 'react-dom/server';
import ts from 'typescript';

const web=fileURLToPath(new URL('../',import.meta.url)),external=createRequire(import.meta.url);
const id=(n:number)=>'bd8904ab-1ac2-4d46-a633-'+String(n).padStart(12,'0');
const school={id:id(1),slug:'synthetic-leave',displayName:'Synthetic school'},ref=id(10);
const member='/api/v1/me/schools',caps='/api/v1/schools/'+school.id+'/staff-leave/capabilities';
const exact='/api/v1/schools/'+school.id+'/my-staff-leave/requests/';
const base='/workspace/'+school.id+'/my-staff-leave';
const item={id:ref,categoryId:id(11),categoryLabel:'Synthetic category',startsOn:'2026-12-02',endsOn:'2026-12-03',state:'APPROVED',revision:1};
const origin='http://127.0.0.1:8080',app='http://127.0.0.1:3000',header={'Cache-Control':'no-store'};
const denied=new Error('Synthetic scope denied');
class Navigation extends Error{
  readonly target:string;
  constructor(target:string){super('Synthetic redirect');this.target=target;}
}

function fixture(options:{byReference?:(value:string)=>Response}={}){
  const modules=new Map<string,Record<string,unknown>>(),calls:string[]=[];
  const secret=new Uint8Array(32).fill(8);
  let canRequest=true,token='synthetic-own-leave',requestOrigin=app;
  const fetchFixture:typeof fetch=async(url,opt)=>{
    assert.ok(url instanceof URL);assert.equal(url.origin,origin);
    assert.equal(opt?.method,'GET');assert.equal(opt?.cache,'no-store');assert.equal(opt?.body,undefined);
    assert.equal(new Headers(opt?.headers).get('Authorization'),'Bearer '+token);
    calls.push(url.pathname+url.search);
    if(url.pathname===member)return Response.json([{...school,permissions:canRequest?['leave.request']:[]}]);
    if(url.pathname===caps)return Response.json({canRequest,canReview:false,canConfigure:false,schoolToday:'2026-12-02'});
    assert.ok(url.pathname.startsWith(exact)&&url.search==='','no listing, reviewer, or write route is allowed');
    const target=url.pathname.slice(exact.length);
    return options.byReference?.(target)??(target===ref?Response.json(item,{headers:header}):new Response(null,{status:404,headers:header}));
  };
  function load(file:string):Record<string,unknown>{
    const cached=modules.get(file);if(cached)return cached;
    const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,
        esModuleInterop:true,ignoreDeprecations:'6.0'}});
    assert.deepEqual(diagnostics,[]);
    const module={exports:{}};modules.set(file,module.exports);
    const locate=(name:string):unknown=>{
      if(name==='server-only')return {};
      if(name==='next/navigation')return {notFound:()=>{throw denied;},redirect:(path:string)=>{throw new Navigation(path);}};
      if(name==='next/headers')return {headers:async()=>new Headers(requestOrigin?{origin:requestOrigin}:{})};
      if(name.endsWith('/homework/frame'))return {HomeworkFrame:({children}:{children:ReactNode})=>children};
      if(name.endsWith('/print-controls'))return {RevalidatePrivatePage:()=>null};
      if(name.endsWith('.module.css'))return {};
      if(name==='./forms')return {StaffLeaveDraftForm:()=>null,StaffLeaveWithdrawalForm:()=>null};
      if(!name.startsWith('.'))return external(name);
      const path=resolve(dirname(file),name);
      if(path===resolve(web,'lib/auth'))return {sessionToken:async()=>token,key:()=>secret,appOrigin:()=>app};
      return load([path,path+'.ts',path+'.tsx'].find(existsSync)??path);
    };
    compileFunction(outputText,['require','module','exports','fetch','process'],{filename:file})(
      locate,module,module.exports,fetchFixture,{env:{EDUVERSE_API_ORIGIN:origin}});
    return module.exports;
  }
  const dir=resolve(web,'app/workspace/[schoolId]/my-staff-leave');
  const action=load(resolve(dir,'reference-action.ts')) as typeof import('../app/workspace/[schoolId]/my-staff-leave/reference-action.ts');
  const page=load(resolve(dir,'page.tsx')) as typeof import('../app/workspace/[schoolId]/my-staff-leave/page.tsx');
  return {calls,origin:(v:string)=>{requestOrigin=v;},deny:()=>{canRequest=false;},rotate:()=>{token='different token';},
    async open(values:string[],schoolId=school.id){
      const data=new FormData();
      for(const v of values)data.append('reference',v);
      try{await action.openKnownOwnLeave(schoolId,data);assert.fail('expected navigation');}
      catch(e){if(e instanceof Navigation)return e.target;throw e;}
    },
    async render(href=base,schoolId=school.id){
      const q=Object.fromEntries(new URL(href,app).searchParams);
      return renderToStaticMarkup(await page.default({params:Promise.resolve({schoolId}),searchParams:Promise.resolve(q)}));
    }};
}
function knownHref(html:string){
  const href=html.match(/href="([^"]+)">Check a known request reference<\/a>/)?.[1];
  assert.ok(href);return href;
}

test('an own known reference can be submitted privately and reads only the established exact owner-protected GET',async()=>{
  const f=fixture();
  const form=await f.render(knownHref(await f.render()));
  assert.match(form,/aria-label="Check my exact leave reference"/);
  assert.match(form,/name="reference"/);
  assert.doesNotMatch(form,/method="get"|Synthetic category/);
  assert.deepEqual(f.calls,[member,caps,member,caps]);
  f.calls.length=0;
  const href=await f.open([' '+ref.toUpperCase()+' ']);
  assert.equal(new URL(href,app).pathname,base);
  assert.deepEqual([...new URL(href,app).searchParams.keys()],['selection']);
  assert.ok(!href.includes(ref));
  assert.deepEqual(f.calls,[member,caps]);
  f.calls.length=0;
  const output=await f.render(href);
  assert.deepEqual(f.calls,[member,caps,exact+ref]);
  assert.match(output,/Synthetic category/);
  assert.match(output,/Approved/);
  assert.match(output,/2026-12-03/);
  assert.doesNotMatch(output,/Confirm withdrawal|Review withdrawal|Staff label|Medical|No requests are available/);
});

test('unknown or another request is indistinguishable, does not fall back, and can only retry the same selection',async()=>{
  for(const candidate of [id(12),id(13)]){
    const f=fixture(),href=await f.open([candidate]),output=await f.render(href);
    assert.deepEqual(f.calls,[member,caps,member,caps,exact+candidate]);
    assert.ok(!href.includes(candidate)&&!output.includes(candidate));
    assert.ok(output.includes('href="'+href+'">Check this reference again</a>'));
    assert.match(output,/could not be verified in your current workspace/);
    assert.doesNotMatch(output,/No requests are available|Approved|Synthetic category|Review withdrawal/);
  }
});

test('malformed/duplicate input, cross origin, lost authority, or rotated session cannot read an exact request',async()=>{
  for(const invalid of [[],['invalid'],[ref,ref]]){
    const f=fixture(),output=await f.render(await f.open(invalid));
    assert.deepEqual(f.calls,[member,caps,member,caps]);
    assert.match(output,/Enter one full request reference/);
  }
  const origin=fixture();origin.origin('https://cross.test');
  await assert.rejects(origin.open([ref]),error=>error===denied);
  assert.deepEqual(origin.calls,[]);
  const revoked=fixture(),url=await revoked.open([ref]);revoked.deny();
  await assert.rejects(revoked.render(url),error=>error===denied);
  assert.deepEqual(revoked.calls,[member,caps,member,caps]);
  const rotated=fixture(),stale=await rotated.open([ref]);rotated.rotate();
  await assert.rejects(rotated.render(stale),error=>error===denied);
  assert.deepEqual(rotated.calls,[member,caps,member,caps]);
});

test('mismatched, partial, ranged or nonprivate own decision responses never render a detail',async()=>{
  for(const byReference of [
    ()=>Response.json({...item,id:id(99)},{headers:header}),
    ()=>Response.json(item,{status:206,headers:header}),
    ()=>Response.json(item,{headers:{...header,'Content-Range':'items 0-0/2'}}),
    ()=>Response.json(item),
    ()=>new Response('not JSON',{headers:{...header,'Content-Type':'application/json'}}),
  ]){
    const f=fixture({byReference}),html=await f.render(await f.open([ref]));
    assert.match(html,/Request not verified/);
    assert.doesNotMatch(html,/Approved|Synthetic category|Leave request details/);
    assert.equal(f.calls.filter(x=>x===exact+ref).length,1);
  }
  const pending=fixture({byReference:()=>Response.json({...item,state:'PENDING',revision:0},{headers:header})});
  const output=await pending.render(await pending.open([ref]));
  assert.match(output,/Pending review/);
  assert.doesNotMatch(output,/Review withdrawal|Confirm withdrawal/);
});
