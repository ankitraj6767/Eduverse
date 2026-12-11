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
const id=(n:number)=>'6a503f8f-0120-4eac-be36-'+String(n).padStart(12,'0');
const school=id(1),book=id(2),after=id(11),copy=id(12);
const origin='http://127.0.0.1:8080',session='synthetic-library-actor',notFound=new Error('Synthetic not found');
const base='/workspace/'+school+'/library',detail=base+'/'+book;
const endpoint='/api/v1/schools/'+school+'/library/books/'+book, scope='/api/v1/schools/'+school;
const list=endpoint+'/copies?'+new URLSearchParams({limit:'25',after});
const mutation=endpoint+'/copies/'+copy+'/retire', membership='/api/v1/me/schools', capability=scope+'/my-library/capability';
const selected={id:copy,accessionCode:'SYNTHETIC-12',status:'ACTIVE',revision:0};
const complete=()=>Response.json([selected],{headers:{'Cache-Control':'no-store'}});
const retired={...selected,status:'RETIRED',revision:1};
const acknowledgement=()=>Response.json(retired,{headers:{'Cache-Control':'No-Store','Content-Type':'application/json; charset=UTF-8'}});
const unrelated=[
  () => Response.json([selected],{status:206,headers:{'Cache-Control':'no-store'}}),
  () => Response.json([selected],{headers:{'Cache-Control':'no-store','Content-Range':'items 0-0/2'}}),
  () => Response.json([selected]),
  () => Response.json([selected,selected],{headers:{'Cache-Control':'no-store'}}),
  () => Response.json([selected,{...selected,id:after}],{headers:{'Cache-Control':'no-store'}}),
];
function fixture(getPage:()=>Response,canManage=true,acknowledge=acknowledgement){
  const modules=new Map<string,Record<string,unknown>>(),calls:string[]=[],writes:unknown[]=[],revalidated:string[]=[];
  const fake:typeof fetch=async(input,init)=>{
    assert.ok(input instanceof URL);assert.equal(input.origin,origin);
    assert.equal(init?.cache,'no-store');
    assert.equal(new Headers(init?.headers).get('Authorization'),'Bearer '+session);
    const key=input.pathname+input.search;calls.push(key);
    if(key===mutation){
      assert.equal(init?.method,'PUT');writes.push(JSON.parse(String(init.body)));
      return acknowledge();
    }
    assert.equal(init?.method,'GET');assert.equal(init?.body,undefined);
    if(key===membership)return Response.json([{id:school,slug:'synthetic-school',displayName:'Synthetic school',
      permissions:canManage?['library.read','library.manage']:['library.read']}]);
    if(key===capability)return Response.json({enabled:true});
    if(key===endpoint)return Response.json({id:book,title:'Synthetic book',author:null,isbn:null,state:'PUBLISHED',revision:1,activeCopies:2});
    assert.equal(key,list);return getPage();
  };
  function load(file:string):Record<string,unknown>{
    const cached=modules.get(file);if(cached)return cached;
    const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,esModuleInterop:true,ignoreDeprecations:'6.0'}});
    assert.deepEqual(diagnostics,[]);
    const mod={exports:{}};modules.set(file,mod.exports);
    const route=(name:string):unknown=>{
      if(name==='server-only'||name.endsWith('.module.css'))return {};
      if(name==='next/headers')return {headers:async()=>new Headers({origin})};
      if(name==='next/cache')return {revalidatePath:(value:string)=>revalidated.push(value)};
      if(name==='next/navigation')return {notFound:()=>{throw notFound;},redirect:()=>{throw notFound;}};
      if(name==='next/link')return ({children,href}:{children?:ReactNode;href:string})=>createElement('a',{href},children);
      if(!name.startsWith('.'))return external(name);
      const path=resolve(dirname(file),name);
      if(path===resolve(web,'lib/auth'))return {sessionToken:async()=>session,appOrigin:()=>origin};
      return load([path,path+'.ts',path+'.tsx'].find(existsSync)??path);
    };
    compileFunction(outputText,['require','module','exports','fetch','process'])(route,mod,mod.exports,fake,{env:{EDUVERSE_API_ORIGIN:origin}});
    return mod.exports;
  }
  const folder='app/workspace/[schoolId]/library';
  return {calls,writes,revalidated,async render(){
    const page=load(resolve(web,folder,'[bookId]/page.tsx')).default as (props:{
      params:Promise<{schoolId:string;bookId:string}>;searchParams:Promise<{after:string}>;
    })=>Promise<ReactNode>;
    return renderToStaticMarkup(await page({params:Promise.resolve({schoolId:school,bookId:book}),searchParams:Promise.resolve({after})}));
  },async retire(rawSchool=school,rawCopy=copy,revision='0',confirmed='yes'){
    const action=load(resolve(web,folder,'actions.ts')).retireLibraryCopy as (a:string,b:string,c:string,d:string,f:FormData)=>
      Promise<{kind:string;message:string}>;
    const form=new FormData();form.set('expectedRevision',revision);form.set('confirmed',confirmed);
    return action(rawSchool,book,rawCopy,after,form);
  }};
}

test('an unverified exact copy page never offers irreversible retirement and reopens its exact cursor',async()=>{
  for(const malformed of unrelated){
    const app=fixture(malformed);
    const html=await app.render();
    assert.match(html,/Permanent retirement is unavailable/);
    assert.doesNotMatch(html,/Retire this copy|Confirm retirement/);
    const retry=html.match(/href="([^"]+)">Recheck this copy page<[/]a>/)?.[1];
    assert.ok(retry);assert.equal(retry,detail+'?after='+after);
    assert.deepEqual(app.calls,[membership,capability,endpoint,list]);
    assert.deepEqual(app.writes,[]);
  }
  const app=fixture(complete);
  const html=await app.render();
  assert.match(html,/Retire copy SYNTHETIC-12/);
  assert.doesNotMatch(html,/Permanent retirement is unavailable/);
});
test('a previously reviewed retirement requires a freshly verified copy page and sends at most the exact write',async()=>{
  for(const incomplete of unrelated){
    const app=fixture(incomplete);
    const result=await app.retire();
    assert.equal(result.kind,'conflict');assert.match(result.message,/Nothing was submitted/);
    assert.deepEqual(app.calls,[membership,capability,list]);
    assert.deepEqual(app.writes,[]);assert.deepEqual(app.revalidated,[]);
  }
  const app=fixture(complete);
  assert.equal((await app.retire()).kind,'success');
  assert.deepEqual(app.calls,[membership,capability,list,mutation]);
  assert.deepEqual(app.writes,[{expectedRevision:0}]);
  assert.deepEqual(app.revalidated,[base,detail]);
});
test('reader, foreign scope, confirmation, stale revision and foreign copy never gain retirement authority',async()=>{
  const reader=fixture(complete,false);
  assert.doesNotMatch(await reader.render(),/Retire this copy|Permanent retirement is unavailable/);
  reader.calls.length=0;
  await assert.rejects(reader.retire(),err=>err===notFound);
  assert.deepEqual(reader.calls,[membership]);
  const foreign=fixture(complete);
  await assert.rejects(foreign.retire(id(99)),err=>err===notFound);
  assert.deepEqual(foreign.calls,[membership]);
  const app=fixture(complete);
  assert.equal((await app.retire(school,copy,'0','no')).kind,'error');
  assert.deepEqual(app.calls,[]);
  for(const [candidate,revision] of [[id(13),'0'],[copy,'1']]){
    assert.equal((await app.retire(school,candidate,revision)).kind,'conflict');
  }
  assert.deepEqual(app.calls,[membership,capability,list,membership,capability,list]);
  assert.deepEqual(app.writes,[]);assert.deepEqual(app.revalidated,[]);
});

const badAcknowledgements: [string,() => Response][] = [
  ['queued 202',()=>Response.json(retired,{status:202,headers:{'Cache-Control':'no-store'}})],
  ['partial 206',()=>Response.json(retired,{status:206,headers:{'Cache-Control':'no-store'}})],
  ['ranged 200',()=>Response.json(retired,{headers:{'Cache-Control':'no-store','Content-Range':'bytes 0-10/100'}})],
  ['wrong media',()=>Response.json(retired,{headers:{'Cache-Control':'no-store','Content-Type':'text/plain'}})],
  ['missing private cache policy',()=>Response.json(retired)],
  ['contradictory cache policy',()=>Response.json(retired,{headers:{'Cache-Control':'public, no-store'}})],
  ['different accession',()=>Response.json({...retired,accessionCode:'SYNTHETIC-OTHER'},{headers:{'Cache-Control':'no-store'}})],
];
for (const [message,acknowledge] of badAcknowledgements) {
  test('retirement receipt with '+message+' stays unconfirmed without replay or cache invalidation',async()=>{
    const app=fixture(complete,true,acknowledge);
    const result=await app.retire();
    assert.equal(result.kind,'conflict');
    assert.match(result.message,/did not confirm/);
    assert.deepEqual(app.calls,[membership,capability,list,mutation]);
    assert.deepEqual(app.writes,[{expectedRevision:0}]);
    assert.deepEqual(app.revalidated,[]);
  });
}
test('uncertain retirement remains a read-only recheck when the exact copy was already retired',async()=>{
  let committed=false;
  const app=fixture(()=>committed?Response.json([retired],{headers:{'Cache-Control':'no-store'}}):complete(),true,()=>{
    committed=true;
    return Response.json(retired,{status:202,headers:{'Cache-Control':'no-store'}});
  });
  assert.equal((await app.retire()).kind,'conflict');
  assert.match(await app.render(),/Retired/);
  assert.doesNotMatch(await app.render(),/Retire this copy/);
  assert.equal((await app.retire()).kind,'conflict');
  assert.deepEqual(app.writes,[{expectedRevision:0}]);
  assert.deepEqual(app.revalidated,[]);
});
