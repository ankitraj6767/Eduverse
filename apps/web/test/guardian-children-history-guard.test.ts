import assert from 'node:assert/strict';
import { existsSync, readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { dirname, resolve } from 'node:path';
import { test } from 'node:test';
import { fileURLToPath } from 'node:url';
import { compileFunction } from 'node:vm';
import { createElement, type ReactNode } from 'react';
import { renderToStaticMarkup } from 'react-dom/server';
import ts from 'typescript';

const root=fileURLToPath(new URL('../',import.meta.url));
const external=createRequire(import.meta.url);
const origin='http://127.0.0.1:8080';
const id=(tail:number)=>'0cd837bf-3772-4b0c-aaff-'+String(tail).padStart(12,'0');
const amber={id:id(100),slug:'amber-fixture',displayName:'Synthetic Amber School',permissions:[]};
const blue={id:id(200),slug:'blue-fixture',displayName:'Synthetic Blue School',permissions:[]};
const learnerA={studentId:id(101),displayName:'Synthetic Amber Learner'};
const learnerB={studentId:id(201),displayName:'Synthetic Blue Learner'};
const members='/api/v1/me/schools';
const path=(school:string)=>'/api/v1/schools/'+school+'/my-children';
const denied=new Error('No current school scope');
const signIn=new Error('Current session required');
const pageFile=resolve(root,'app/workspace/[schoolId]/my-children/page.tsx');

function fixture({membership=()=>[amber,blue],read,signed=true}:{
  membership?:()=>Array<typeof amber>; read?:(school:string)=>Response; signed?:boolean;
}={}) {
  type BrowserListener=(event:Pick<PageTransitionEvent,'persisted'>)=>void;
  const listeners=new Map<string,BrowserListener>();
  const order:string[]=[],calls:{path:string;query:Record<string,string>}[]=[];
  const styles=new Map<string,{value:string;priority:string}>();
  const view={hidden:false,inert:false,style:{setProperty:(name:string,value:string,priority:string)=>styles.set(name,{value,priority})}};
  const checking={hidden:true};
  const doc={getElementById:(name:string)=>name==='content'?view:name==='checking-linked-children-access'?checking:null};
  const win={
    addEventListener:(name:string,handler:BrowserListener)=>{ assert.equal(listeners.has(name),false);listeners.set(name,handler); },
    removeEventListener:(name:string,handler:BrowserListener)=>{if(listeners.get(name)===handler)listeners.delete(name);},
    location:{reload:()=>{
      assert.equal(view.hidden,true);assert.equal(view.inert,true);
      assert.deepEqual(styles.get('display'),{value:'none',priority:'important'});
      assert.equal(checking.hidden,false);
      order.push('fresh document requested');
    }},
  };
  const modules=new Map<string,Record<string,unknown>>();
  let unmount:(()=>void)|undefined, mountEffect:(()=>void|(()=>void))|undefined;
  const fetchFixture:typeof fetch=async(url,options)=>{
    assert.ok(url instanceof URL);
    assert.equal(url.origin,origin);
    assert.equal(options?.method,'GET');
    assert.equal(options?.cache,'no-store');
    assert.equal(new Headers(options?.headers).get('Authorization'),'Bearer one-synthetic-guardian');
    calls.push({path:url.pathname,query:Object.fromEntries(url.searchParams)});
    if(url.pathname===members)return Response.json(membership());
    if(url.pathname===path(amber.id))return read?.(amber.id)??Response.json([learnerA]);
    if(url.pathname===path(blue.id))return read?.(blue.id)??Response.json([learnerB]);
    // No optional feature leads need be shown in this fixture; the only
    // accepted capability queries belong to an already selected school.
    const id= /^\/api\/v1\/schools\/([^/]+)\//.exec(url.pathname)?.[1];
    assert.ok(id===amber.id||id===blue.id);
    return new Response(null,{status:403});
  };
  function load(file:string):Record<string,unknown>{
    const old=modules.get(file);
    if(old)return old;
    const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{
      fileName:file,reportDiagnostics:true,compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,
        esModuleInterop:true,ignoreDeprecations:'6.0'}});
    assert.deepEqual(diagnostics,[]);
    const module={exports:{}};
    modules.set(file,module.exports);
    const local=(name:string)=>{
      if(name==='server-only')return {};
      if(name==='next/navigation')return {notFound:()=>{throw denied;},redirect:(where:string)=>{assert.equal(where,'/workspace');throw signIn;}};
      if(name==='next/link')return ({children,href}:{children?:ReactNode;href:string})=>createElement('a',{href},children);
      if(name==='react'&&file.endsWith('/my-children/history-guard.tsx'))
        return {useLayoutEffect:(effect:()=>void|(()=>void))=>{mountEffect=effect;const cleanup=effect();if(cleanup)unmount=cleanup;}};
      if(!name.startsWith('.'))return external(name);
      const path=resolve(dirname(file),name);
      if(path===resolve(root,'lib/auth'))return {sessionToken:async()=>signed?'one-synthetic-guardian':null,key:()=>new Uint8Array(32).fill(7)};
      return load([path,path+'.ts',path+'.tsx'].find(existsSync)??path);
    };
    compileFunction(outputText,['require','module','exports','fetch','process','window','document'],{filename:file})(
      local,module,module.exports,fetchFixture,{env:{EDUVERSE_API_ORIGIN:origin}},win,doc);
    return module.exports;
  }
  async function render(school:string,after?:string) {
    const page=load(pageFile) as typeof import('../app/workspace/[schoolId]/my-children/page.tsx');
    const tree=await page.default({params:Promise.resolve({schoolId:school}),searchParams:Promise.resolve({after})});
    return renderToStaticMarkup(tree);
  }
  function remount() {
    assert.ok(mountEffect);
    unmount?.();
    const cleanup=mountEffect();
    unmount=typeof cleanup==='function'?cleanup:undefined;
  }
  return {views:{view,checking,styles},calls,order,listeners,render,remount,dispose:()=>unmount?.(),
    event:(name:string,persisted:boolean)=>listeners.get(name)?.({persisted})};
}

test('the linked-children page conceals private school content before a retained snapshot and demands a fresh exact document on restore',async()=>{
  const f=fixture();
  const fresh=await f.render(amber.id,id(55));
  assert.match(fresh,/Synthetic Amber Learner/);
  assert.doesNotMatch(fresh,/Synthetic Blue School|Synthetic Blue Learner/);
  assert.equal(f.listeners.has('pagehide'),true,'the actual page must protect a retained private school snapshot');
  assert.equal(f.listeners.has('pageshow'),true);
  const former=f.listeners.get('pageshow');
  f.remount(); // Simulate framework setup → cleanup → setup, not a second live page.
  assert.equal(f.listeners.size,2);
  assert.notEqual(f.listeners.get('pageshow'),former);
  assert.match(fresh,/<p[^>]*id="checking-linked-children-access"[^>]*role="status"[^>]*hidden="">Checking current school access/);
  assert.deepEqual(f.calls.filter(call=>call.path===path(amber.id)).map(call=>call.query),[
    {limit:'25',after:id(55)},{limit:'25',after:id(55)},
  ],'both server reads must use the original exact school and cursor');
  assert.equal(f.calls.some(call=>call.path===path(blue.id)),false);

  f.event('pageshow',false);
  f.event('pagehide',false);
  assert.equal(f.views.view.hidden,false);
  assert.equal(f.views.view.inert,false);
  assert.equal(f.views.checking.hidden,true);
  f.event('pagehide',true);
  assert.equal(f.views.view.hidden,true);
  assert.equal(f.views.view.inert,true);
  assert.deepEqual(f.views.styles.get('display'),{value:'none',priority:'important'});
  assert.deepEqual(f.order,[]);
  f.event('pageshow',true);
  f.event('pageshow',true);
  assert.deepEqual(f.order,['fresh document requested']);
  assert.equal(f.calls.filter(call=>call.path===path(amber.id)).length,2,'browser restore must reload the exact document without adding an API read');
  f.dispose();
  assert.equal(f.listeners.size,0);
});

test('persisted browser restore also conceals synchronously when its save event was not observed',async()=>{
  const f=fixture();
  await f.render(blue.id);
  assert.equal(f.views.view.hidden,false);
  f.event('pageshow',true);
  assert.equal(f.views.view.hidden,true);
  assert.deepEqual(f.order,['fresh document requested']);
});

test('a fresh exact-school document after stale history rechecks membership and linked-child authority',async()=>{
  const noMember=fixture({membership:()=>[blue]});
  await assert.rejects(noMember.render(amber.id),denied);
  assert.deepEqual(noMember.calls,[{path:members,query:{}}]);
  assert.equal(noMember.listeners.size,0);
  const noLink=fixture({read:school=>school===amber.id?Response.json([]):Response.json([learnerB])});
  const after=await noLink.render(amber.id);
  assert.match(after,/No students are linked/);
  assert.doesNotMatch(after,/Synthetic Amber Learner|Synthetic Blue Learner/);
  assert.deepEqual(noLink.calls.map(call=>call.path),[members,path(amber.id)]);
  const afterSwitch=await fixture().render(blue.id);
  assert.match(afterSwitch,/Synthetic Blue Learner/);
  assert.doesNotMatch(afterSwitch,/Synthetic Amber School|Synthetic Amber Learner/);
  const signedOut=fixture({signed:false});
  await assert.rejects(signedOut.render(amber.id),signIn);
  assert.deepEqual(signedOut.calls,[]);
});

test('a partial or denied child response is never restored as private details',async()=>{
  const clipped=fixture({read:()=>Response.json([learnerA],{status:206})});
  const rendered=await clipped.render(amber.id);
  assert.match(rendered,/We couldn’t check your linked students/);
  assert.doesNotMatch(rendered,/Synthetic Amber Learner|Synthetic Blue Learner/);
  assert.deepEqual(clipped.calls.map(call=>call.path),[members,path(amber.id)]);
  const deniedLink=fixture({read:()=>new Response(null,{status:403})});
  await assert.rejects(deniedLink.render(amber.id),denied);
  assert.deepEqual(deniedLink.calls.map(call=>call.path),[members,path(amber.id)]);
});
