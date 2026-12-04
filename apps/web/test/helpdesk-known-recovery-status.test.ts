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
const school={id:id(1),slug:'synthetic-helpdesk',displayName:'Synthetic school'},ticket=id(10);
const app='http://127.0.0.1:3000',api='http://127.0.0.1:8080',member='/api/v1/me/schools';
const caps='/api/v1/schools/'+school.id+'/helpdesk/capabilities',status='/api/v1/schools/'+school.id+'/helpdesk/queue/';
const base='/workspace/'+school.id+'/helpdesk/recovery-status',desired=['helpdesk.queue.read','helpdesk.queue.recover'];
const noStore={'Cache-Control':'no-store'},denied=new Error('Synthetic denial');
const privateOwner='synthetic-recovery-owner-do-not-render';
class Navigation extends Error {
  readonly target:string;
  constructor(target:string){super('Synthetic redirect');this.target=target;}
}
function fixture(reply:(target:string)=>Response=target=>target===ticket
  ?Response.json({revision:2,canReturnToQueue:true},{headers:noStore}):new Response(null,{status:404,headers:noStore})){
  let permissions=desired,canRead=true,from=app,token='synthetic-helpdesk-supervisor';
  const key=new Uint8Array(32).fill(4),trace:string[]=[];
  const modules=new Map<string,Record<string,unknown>>();
  const fetchFixture:typeof fetch=async(url,options)=>{
    assert.ok(url instanceof URL);assert.equal(url.origin,api);
    assert.equal(options?.method,'GET');assert.equal(options?.cache,'no-store');assert.equal(options?.body,undefined);
    assert.equal(new Headers(options?.headers).get('Authorization'),'Bearer '+token);
    assert.equal(url.search,'');
    trace.push(url.pathname);
    if(url.pathname===member)return Response.json([{...school,permissions}]);
    if(url.pathname===caps)return Response.json({canRead,canManage:false,canConfigure:false});
    assert.ok(url.pathname.startsWith(status)&&url.pathname.endsWith('/recovery'),'no ticket body or queue may be requested');
    return reply(url.pathname.slice(status.length,-'/recovery'.length));
  };
  function load(p:string):Record<string,unknown>{
    const previous=modules.get(p);if(previous)return previous;
    const {outputText,diagnostics}=ts.transpileModule(readFileSync(p,'utf8'),{fileName:p,reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,
        esModuleInterop:true,ignoreDeprecations:'6.0'}});
    assert.deepEqual(diagnostics,[]);
    const module={exports:{}};modules.set(p,module.exports);
    const resolveDep=(name:string):unknown=>{
      if(name==='server-only')return {};
      if(name==='next/navigation')return {notFound:()=>{throw denied;},redirect:(v:string)=>{throw new Navigation(v);}};
      if(name==='next/headers')return {headers:async()=>new Headers(from?{origin:from}:{})};
      if(name.endsWith('/homework/frame'))return {HomeworkFrame:({children}:{children:ReactNode})=>children};
      if(name.endsWith('/print-controls'))return {RevalidatePrivatePage:()=>null};
      if(name.endsWith('.module.css'))return {};
      if(name==='./forms')return {HelpdeskActionForm:()=>null};
      if(!name.startsWith('.'))return external(name);
      const path=resolve(dirname(p),name);
      if(path===resolve(web,'lib/auth'))return {sessionToken:async()=>token,key:()=>key,appOrigin:()=>app};
      return load([path,path+'.ts',path+'.tsx'].find(existsSync)??path);
    };
    compileFunction(outputText,['require','module','exports','fetch','process'],{filename:p})(
      resolveDep,module,module.exports,fetchFixture,{env:{EDUVERSE_API_ORIGIN:api}});
    return module.exports;
  }
  const dir=resolve(web,'app/workspace/[schoolId]/helpdesk');
  const action=load(resolve(dir,'recovery-status/actions.ts')) as typeof import('../app/workspace/[schoolId]/helpdesk/recovery-status/actions.ts');
  const page=load(resolve(dir,'recovery-status/page.tsx')) as typeof import('../app/workspace/[schoolId]/helpdesk/recovery-status/page.tsx');
  const home=load(resolve(dir,'page.tsx')) as typeof import('../app/workspace/[schoolId]/helpdesk/page.tsx');
  const writer=load(resolve(web,'lib/helpdesk-orphan-recovery-ticket.ts')) as typeof import('../lib/helpdesk-orphan-recovery-ticket.ts');
  return {trace,allow:(next:string[])=>{permissions=next;},capOff:()=>{canRead=false;},rotate:()=>{token='different session';},origin:(v:string)=>{from=v;},
    async home(){return renderToStaticMarkup(await home.default({params:Promise.resolve({schoolId:school.id})}));},
    async lookup(values:string[],schoolId=school.id){
      const form=new FormData();for(const v of values)form.append('reference',v);
      try{await action.openKnownHelpdeskRecoveryStatus(schoolId,form);assert.fail('Expected private navigation');}
      catch(e){if(e instanceof Navigation)return e.target;throw e;}
    },
    async render(href=base,schoolId=school.id){
      return renderToStaticMarkup(await page.default({params:Promise.resolve({schoolId}),
        searchParams:Promise.resolve(Object.fromEntries(new URL(href,app).searchParams))}));
    },
    openAsWrite:(value:string)=>writer.openHelpdeskRecovery(key,token,{school:school.id,ticket},value),
  };
}
const exactPath=(ref:string)=>status+ref+'/recovery';
test('known reference returns only verified recovery eligibility, never body, ticket ID, revision or a write review',async()=>{
  const f=fixture();
  assert.match(await f.home(),/Check recovery eligibility by reference/);
  assert.match(await f.render(),/aria-label="Check exact Helpdesk recovery eligibility"/);
  f.trace.length=0;
  const target=await f.lookup([' '+ticket.toUpperCase()+' ']),url=new URL(target,app);
  assert.deepEqual(f.trace,[member,caps]);
  assert.equal(url.pathname,base);assert.ok(!target.includes(ticket));
  assert.deepEqual([...url.searchParams.keys()],['check']);
  assert.equal(await f.openAsWrite(url.searchParams.get('check')!),null);
  f.trace.length=0;
  const view=await f.render(target);
  assert.deepEqual(f.trace,[member,caps,exactPath(ticket)]);
  assert.match(view,/eligible for return-to-queue review when checked/);
  assert.ok(!view.includes(ticket));
  assert.doesNotMatch(view,/Confirm return|Review return|Revision|Ticket message/);
});

test('terminal or missing reference and unverified recovery proof stay neutral with the same exact manual retry',async()=>{
  for(const make of [
    ()=>Response.json({revision:2,canReturnToQueue:false},{headers:noStore}),
    ()=>new Response(null,{status:404,headers:noStore}),
    ()=>Response.json({revision:2,canReturnToQueue:true},{status:206,headers:noStore}),
    ()=>Response.json({revision:2,canReturnToQueue:true},{headers:{...noStore,'Content-Range':'items 0-0/2'}}),
    ()=>Response.json({revision:Number.MAX_SAFE_INTEGER,canReturnToQueue:true},{headers:noStore}),
    ()=>Response.json({revision:2,canReturnToQueue:true,owner:privateOwner},{headers:noStore}),
    ()=>Response.json({revision:2,canReturnToQueue:true}),
  ]){
    const f=fixture(make),href=await f.lookup([ticket]),view=await f.render(href);
    assert.deepEqual(f.trace,[member,caps,member,caps,exactPath(ticket)]);
    assert.ok(view.includes('href="'+href+'">Check this reference again</a>'));
    assert.match(view,/Recovery eligibility could not be confirmed/);
    // React's generated form shim contains ownerDocument. Check UI separately,
    // then inspect the unfiltered output for any serialized owner data.
    const markup=view.replace(/<script\b[^>]*>[\s\S]*?<\/script>/gi,'');
    assert.doesNotMatch(markup,/eligible for return-to-queue review when checked|Confirm return|Review return|owner/i);
    assert.doesNotMatch(view,/\bowner\b|\bowner(?:Subject|Name|Id|Email)\b/i);
    assert.ok(!view.includes(privateOwner));
  }
});

test('both original grants and current read capability are required, and cross-origin or stale actors cannot get a recovery read',async()=>{
  for(const mutation of ['read-only','recover-only','capability','rotate','foreign'] as const){
    const f=fixture(),href=await f.lookup([ticket]);
    if(mutation==='read-only')f.allow(['helpdesk.queue.read']);
    if(mutation==='recover-only')f.allow(['helpdesk.queue.recover']);
    if(mutation==='capability')f.capOff();
    if(mutation==='rotate')f.rotate();
    await assert.rejects(f.render(href,mutation==='foreign'?id(2):school.id),e=>e===denied);
    assert.equal(f.trace.filter(p=>p===exactPath(ticket)).length,0);
    if(mutation==='read-only')assert.doesNotMatch(await f.home(),/Check recovery eligibility by reference/);
  }
  const hostile=fixture();hostile.origin('https://outside.test');
  await assert.rejects(hostile.lookup([ticket]),e=>e===denied);assert.deepEqual(hostile.trace,[]);
  const duplicate=fixture();
  assert.match(await duplicate.render(await duplicate.lookup([ticket,ticket])),/Enter one full ticket reference/);
  assert.deepEqual(duplicate.trace,[member,caps,member,caps]);
});
