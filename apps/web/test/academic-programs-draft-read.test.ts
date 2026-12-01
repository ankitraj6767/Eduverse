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

const web=fileURLToPath(new URL('../',import.meta.url)), external=createRequire(import.meta.url);
const school='21284193-85cd-47a5-93d3-000000000001',other='21284193-85cd-47a5-93d3-000000000002';
const workspace='/workspace/'+school,path=workspace+'/academic-programs-draft';
const root='/api/v1/schools/'+school, api=root+'/website/pages/academic-programs/draft';
const membership='/api/v1/me/schools', origin='http://127.0.0.1:8080',token='synthetic-drafter';
const missing=new Error('synthetic not found'),renew=new Error('synthetic sign-in');
const exactPermission='website.pages.draft';
const draft={title:'Saved synthetic programs',blocks:[
  {kind:'LEARNING_APPROACH',heading:'Learning second in catalogue',body:'Private saved approach.'},
  {kind:'PROGRAMS',heading:'Offerings',items:[
    {title:'B.Tech (Synthetic)',summary:'Private programs placeholder.'},
    {title:'Another course',summary:'Independent project work.'},
  ]},
]};
const prepared={revision:2,draft};
const privateJson=(body:unknown=prepared,init?:ResponseInit)=>Response.json(body,{headers:{'cache-control':'no-store'},...init});

function fixture(initial:string[]=[exactPermission]){
  let permissions=initial,signed=true,reply=()=>privateJson();
  const calls:string[]=[];
  function route(url:URL,options:RequestInit|undefined){
    assert.equal(url.origin,origin);
    assert.equal(options?.method,'GET');
    assert.equal(options?.body,undefined);
    assert.equal(options?.redirect,'error');
    assert.equal(options?.cache,'no-store');
    assert.equal(new Headers(options?.headers).get('Authorization'),'Bearer '+token);
    calls.push(url.pathname);
    if(url.pathname===membership)return Response.json([
      {id:school,slug:'synthetic-school',displayName:'Synthetic school',permissions},
      {id:other,slug:'other-school',displayName:'Other school',permissions:[]},
    ]);
    if(url.pathname===api){assert.equal(url.search,'');return reply();}
    // The current workspace has unrelated optional reads. None is supported
    // for the synthetic drafter-only principal.
    assert.ok(url.pathname.startsWith(root+'/'),url.pathname);
    return new Response(null,{status:404});
  }
  const request:typeof fetch=async(url,options)=>{assert.ok(url instanceof URL);return route(url,options);};
  const modules=new Map<string,Record<string,unknown>>();
  function load(file:string):Record<string,unknown>{
    const prior=modules.get(file);if(prior)return prior;
    const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),
      {fileName:file,reportDiagnostics:true,compilerOptions:{module:ts.ModuleKind.CommonJS,target:ts.ScriptTarget.ES2022,
      jsx:ts.JsxEmit.ReactJSX,esModuleInterop:true}});
    assert.deepEqual(diagnostics,[]);
    const mod:{exports:Record<string,unknown>}={exports:{}};modules.set(file,mod.exports);
    compileFunction(outputText,['require','module','exports','fetch','process'])((name:string)=>{
      if(name==='server-only'||name.endsWith('.module.css'))return {};
      if(name==='next/navigation')return {notFound:()=>{throw missing;},redirect:(url:string)=>{assert.equal(url,'/workspace');throw renew;}};
      if(name==='next/link')return ({children,href}: {children?:ReactNode;href:string})=>createElement('a',{href},children);
      if(!name.startsWith('.'))return external(name);
      const absolute=resolve(dirname(file),name);
      if(absolute===resolve(web,'lib/auth'))return {sessionToken:async()=>signed?token:null};
      if(absolute===resolve(web,'app/workspace/[schoolId]/new-student')||name.endsWith('/pinned'))
        return {NewStudent:()=>assert.fail('unexpected write control'),PinnedWorkspaceLinks:()=>assert.fail('unexpected pin')};
      return load([absolute,absolute+'.ts',absolute+'.tsx'].find(existsSync)??absolute);
    },mod,mod.exports,request,{env:{EDUVERSE_API_ORIGIN:origin}});
    return mod.exports;
  }
  type Route={default:(input:{params:Promise<{schoolId:string}>;searchParams:Promise<object>})=>Promise<ReactNode>};
  async function render(destination:string,target:string){
    calls.length=0;
    const view=load(resolve(web,'app/workspace/[schoolId]',destination)) as Route;
    return renderToStaticMarkup(await view.default({params:Promise.resolve({schoolId:target}),searchParams:Promise.resolve({})}));
  }
  return {calls,setPermissions(values:string[]){permissions=values;},signOut(){signed=false;},setReply(value:()=>Response){reply=value;},
    directory:()=>render('page.tsx',school),detail:(target=school)=>render('academic-programs-draft/page.tsx',target)};
}

test('the private workspace discovers Programs only for the current exact effective draft grant, without fetching content',async()=>{
  const f=fixture();
  const html=await f.directory();
  assert.ok(html.match(/<a[^>]*href="([^"]+)"[^>]*>View private Academic Programs draft/)?.[1]===path,'missing private academic programs handoff');
  assert.ok(!f.calls.includes(api));
  assert.doesNotMatch(html,/Saved synthetic programs/);
  for(const permissions of [[],['website.homepage.draft'],['website.homepage.publish'],['schools.modules.manage']]){
    f.setPermissions(permissions);
    assert.doesNotMatch(await f.directory(),/View private Academic Programs draft/);
    assert.ok(!f.calls.includes(api));
  }
});

test('the existing scoped draft can be checked in order without granting public preview or a write',async()=>{
  const f=fixture();
  const html=await f.detail();
  assert.deepEqual(f.calls,[membership,api]);
  assert.match(html,/Saved synthetic programs/);
  assert.match(html,/Saved draft revision 2/);
  assert.ok(html.indexOf('Learning second in catalogue')<html.indexOf('Offerings'));
  assert.ok(html.indexOf('B.Tech (Synthetic)')<html.indexOf('Another course'));
  assert.doesNotMatch(html,/href="[^"]*B.Tech|<textarea|type="submit">(?:Save|Publish)/);
  f.setReply(()=>privateJson({revision:0,draft:null}));
  assert.match(await f.detail(),/There is no saved Academic Programs draft/);
  assert.deepEqual(f.calls,[membership,api]);
});

test('draft route fails closed against stale grants, another school and malformed or incomplete responses',async()=>{
  const f=fixture();
  await assert.rejects(f.detail(other),missing);assert.deepEqual(f.calls,[membership]);
  for(const status of [401,403,404]){
    f.setReply(()=>new Response(null,{status}));
    await assert.rejects(f.detail(),status===401?renew:missing);
    assert.deepEqual(f.calls,[membership,api]);
  }
  for(const reply of [()=>privateJson({revision:0,draft}),()=>privateJson({revision:2,draft:null}),
    ()=>privateJson({...prepared,author:'not part of contract'}),
    ()=>privateJson({revision:1,draft:{...draft,blocks:[draft.blocks[0]]}}),
    ()=>privateJson(prepared,{status:206,headers:{'cache-control':'no-store'}}),
    ()=>privateJson(prepared,{headers:{'content-range':'bytes 0-60/200','cache-control':'no-store'}}),
    ()=>privateJson(prepared,{headers:{'cache-control':'private'}}),
    ()=>new Response(new Uint8Array(48*1024+1),{headers:{'content-type':'application/json','cache-control':'no-store'}})]){
    f.setReply(reply);
    await assert.rejects(f.detail(),/Invalid Academic Programs draft response/);
    assert.deepEqual(f.calls,[membership,api]);
  }
  f.setPermissions(['website.homepage.draft']);await assert.rejects(f.detail(),missing);assert.deepEqual(f.calls,[membership]);
  f.signOut();await assert.rejects(f.detail(),renew);assert.deepEqual(f.calls,[]);
});
