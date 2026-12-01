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
const id=(n:number)=>'2baf5ddd-c986-4517-9d04-'+String(n).padStart(12,'0');
const schoolId=id(1),yearId=id(2),groupCode='CORE';
const root='/api/v1/schools/'+schoolId+'/academic-years',namedGroup=root+'/'+yearId+'/subject-groups/'+groupCode;
const catalog=root+'/'+yearId+'/subjects',memberships='/api/v1/me/schools';
const origin='http://127.0.0.1:8080',token='synthetic-catalog-actor';
const noAccess=new Error('synthetic absence'),renew=new Error('synthetic renewal');
const groups=[{id:id(4),code:'ZOOLOGY',label:'Synthetic Zoology'},{id:id(3),code:'ART',label:'Synthetic Art'}];
const exactURL='/workspace/'+schoolId+'/subject-groups/'+yearId+'/'+groupCode;
const notice=/The subject catalog could not be checked/;
const readPermissions=['academics.read','subject_groups.read'];
const managePermissions=[...readPermissions,'academics.manage','subject_groups.manage'];

function fixture({retired=false}:{retired?:boolean}={}){
  let permissions=managePermissions,exactStatus=200,catalogReply=()=>Response.json(groups);
  const calls:string[]=[];
  const request:typeof fetch=async(url,options)=>{
    assert.ok(url instanceof URL);
    assert.equal(url.origin,origin);
    assert.equal(url.search,'');
    assert.equal(options?.method,'GET');
    assert.equal(options?.cache,'no-store');
    assert.equal(options?.body,undefined);
    assert.equal(new Headers(options?.headers).get('Authorization'),'Bearer '+token);
    calls.push(url.pathname);
    if(url.pathname===memberships)return Response.json([{id:schoolId,displayName:'Synthetic school',slug:'synthetic-school',permissions}]);
    if(url.pathname===root)return Response.json([{id:yearId,label:'2026–27',startsOn:'2026-07-01',endsOn:'2027-06-30'}]);
    if(url.pathname===namedGroup)return exactStatus===200?Response.json({
      code:groupCode,label:'Synthetic core group',state:retired?'RETIRED':'ACTIVE',revision:2,subjects:groups,
    }):new Response(null,{status:exactStatus});
    assert.equal(url.pathname,catalog);
    return catalogReply();
  };
  const modules=new Map<string,Record<string,unknown>>();
  function load(file:string):Record<string,unknown>{
    const prior=modules.get(file);if(prior)return prior;
    const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,target:ts.ScriptTarget.ES2022,jsx:ts.JsxEmit.ReactJSX,esModuleInterop:true}});
    assert.deepEqual(diagnostics,[]);
    const mod:{exports:Record<string,unknown>}={exports:{}};modules.set(file,mod.exports);
    compileFunction(outputText,['require','module','exports','fetch','process'])((name:string)=>{
      if(name==='server-only')return {};
      if(name==='next/navigation')return {notFound:()=>{throw noAccess;},redirect:(path:string)=>{assert.equal(path,'/workspace');throw renew;}};
      if(!name.startsWith('.'))return external(name);
      const path=resolve(dirname(file),name);
      if(path===resolve(web,'lib/auth'))return {sessionToken:async()=>token};
      if(name.endsWith('/homework/frame'))return {HomeworkFrame:({children}:{children:ReactNode})=>createElement('main',{},children)};
      if(name.endsWith('.module.css'))return {};
      if(path===resolve(web,'app/workspace/[schoolId]/subject-groups/actions'))return {
        saveReviewedSubjectGroup:()=>assert.fail('unexpected save'),
        retireReviewedSubjectGroup:()=>assert.fail('unexpected retirement'),
      };
      return load([path,path+'.ts',path+'.tsx'].find(existsSync)??path);
    },mod,mod.exports,request,{env:{EDUVERSE_API_ORIGIN:origin}});
    return mod.exports;
  }
  const route=load(resolve(web,'app/workspace/[schoolId]/subject-groups/[yearId]/[groupCode]/page.tsx')) as typeof import('../app/workspace/[schoolId]/subject-groups/[yearId]/[groupCode]/page.tsx');
  return {calls,setPermissions(values:string[]){permissions=values;},setExactStatus(status:number){exactStatus=status;},
    setCatalog(reply:()=>Response){catalogReply=reply;},
    async render(){
      calls.length=0;
      return renderToStaticMarkup(await route.default({params:Promise.resolve({schoolId,yearId,groupCode})}));
    }};
}
const savedReads=[memberships,root,namedGroup];

test('an already-authorized manager keeps the exact saved group during a temporary optional catalog failure',async()=>{
  const f=fixture();
  for(const reply of [502,503,504].map(status=>()=>new Response(null,{status})).concat([()=>{
    throw new DOMException('Synthetic timeout','TimeoutError');
  }])){
    f.setCatalog(reply);
    const html=await f.render();
    assert.match(html,/Synthetic core group/);
    assert.match(html,/<ol><li>ZOOLOGY · Synthetic Zoology<[/]li><li>ART · Synthetic Art<[/]li><[/]ol>/);
    assert.match(html,notice);
    assert.ok(html.includes('href="'+exactURL+'">Reload this subject group</a>'));
    assert.doesNotMatch(html,/Edit exact subject group|Review permanent subject group retirement|No groups/);
    assert.deepEqual(f.calls,[...savedReads,catalog]);
  }
  f.setCatalog(()=>Response.json(groups));
  const restored=await f.render();
  assert.match(restored,/Edit exact subject group/);assert.match(restored,/Review permanent subject group retirement/);
  assert.doesNotMatch(restored,notice);
  assert.deepEqual(f.calls,[...savedReads,catalog]);
  f.setPermissions(['academics.read']);
  await assert.rejects(f.render(),err=>err===noAccess);
  assert.deepEqual(f.calls,[memberships]);
});

test('optional catalog recovery does not downgrade exact refusal or non-temporary catalog failure',async()=>{
  const f=fixture();
  for(const [status,expected] of [[401,renew],[403,noAccess],[404,noAccess],[503,{status:503}]] as const){
    f.setExactStatus(status);
    await assert.rejects(f.render(),expected);
    assert.deepEqual(f.calls,savedReads);
  }
  f.setExactStatus(200);
  for(const [status,expected] of [[401,renew],[403,noAccess],[404,noAccess],[429,{status:429}]] as const){
    f.setCatalog(()=>new Response(null,{status}));
    await assert.rejects(f.render(),expected);
    assert.deepEqual(f.calls,[...savedReads,catalog]);
  }
  f.setCatalog(()=>Response.json([{bad:'malformed'}]));
  await assert.rejects(f.render(),{name:'ZodError'});
});

test('readers and retired groups keep normal immutable detail without any catalog request',async()=>{
  const reader=fixture(),retired=fixture({retired:true});
  reader.setPermissions(readPermissions);
  for(const f of [reader,retired]){
    f.setCatalog(()=>assert.fail('non-editable state must not load the editor catalog'));
    const html=await f.render();
    assert.match(html,/Synthetic core group/);
    assert.doesNotMatch(html,/Edit exact subject group|Review permanent subject group retirement|The subject catalog could not be checked/);
    assert.deepEqual(f.calls,savedReads);
  }
});
