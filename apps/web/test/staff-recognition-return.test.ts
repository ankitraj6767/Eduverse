import assert from 'node:assert/strict';
import { existsSync, readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { dirname, resolve } from 'node:path';
import { test } from 'node:test';
import { fileURLToPath } from 'node:url';
import { compileFunction } from 'node:vm';
import { renderToStaticMarkup } from 'react-dom/server';
import type { ReactNode } from 'react';
import ts from 'typescript';

type Query={after?:string|string[]};
const web=fileURLToPath(new URL('../',import.meta.url)), external=createRequire(import.meta.url);
const id=(n:number)=>'39dc1204-fd93-4683-83bf-'+String(n).padStart(12,'0');
const schoolId=id(1),studentId=id(2),origin='http://127.0.0.1:8080';
const path='/workspace/'+schoolId+'/students/'+studentId+'/recognition', api='/api/v1/schools/'+schoolId;
const member='/api/v1/me/schools', caps=api+'/recognition/capabilities', list=api+'/students/'+studentId+'/recognition';
const view='app/workspace/[schoolId]/students/[studentId]/recognition';
const rows=Array.from({length:21},(_,i)=>({id:id(i+50),state:'RELEASED',revision:2,kind:'SERVICE',
  title:'Synthetic recognition '+(i+1),academicYearLabel:'2025–26',classLabel:'Synthetic historical class',
  section:'A',recordedOn:'2026-02-10',releasedOn:'2026-02-11'}));
const tail=rows.at(-1)!, anchor=rows[19]!.id, detail=list+'/'+tail.id;
const denied=new Error('Synthetic exact route not found');

function fixture({read=true,liveRead=true,detailStatus=200}: {read?:boolean;liveRead?:boolean;detailStatus?:number}={}) {
  const calls:{path:string;query:Record<string,string>}[]=[];
  const fetched=async(url:URL,options:RequestInit)=>{
    assert.equal(url.origin,origin);
    assert.equal(options.method,'GET');
    assert.equal(options.cache,'no-store');
    assert.equal(options.body,undefined);
    assert.equal(new Headers(options.headers).get('Authorization'),'Bearer synthetic-staff');
    const current=url.pathname,query=Object.fromEntries(url.searchParams);
    calls.push({path:current,query});
    if(current===member)return Response.json([{id:schoolId,slug:'synthetic-school',displayName:'Synthetic school',
      permissions:read?['recognition.records.read']:[]}]);
    if(current===caps)return Response.json({canRead:liveRead,canDraft:false,canReview:false,canPublish:false,
      schoolToday:'2026-12-01',titleGuidance:'Positive records only'});
    if(current===list){
      assert.deepEqual(query,{limit:'21',...(query.after?{after:anchor}:{})});
      return Response.json(rows.filter(row=>row.id>(query.after??'')));
    }
    assert.equal(current,detail);
    assert.deepEqual(query,{});
    return detailStatus===200?Response.json(tail):new Response(null,{status:detailStatus});
  };
  const modules=new Map<string,Record<string,unknown>>();
  function load(file:string):Record<string,unknown>{
    const cached=modules.get(file);
    if(cached)return cached;
    const compiled=ts.transpileModule(readFileSync(file,'utf8'),{
      fileName:file,reportDiagnostics:true,compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,
        target:ts.ScriptTarget.ES2022,esModuleInterop:true,ignoreDeprecations:'6.0'},
    });
    assert.deepEqual(compiled.diagnostics,[]);
    const module={exports:{}};
    modules.set(file,module.exports);
    const importPath=(name:string):unknown=>{
      if(name==='server-only'||name.endsWith('.module.css'))return {};
      if(name==='next/navigation')return {notFound:()=>{throw denied;},redirect:()=>{throw denied;}};
      if(!name.startsWith('.'))return external(name);
      const path=resolve(dirname(file),name);
      if(path===resolve(web,'lib/auth'))return {sessionToken:async()=>'synthetic-staff'};
      return load([path,path+'.ts',path+'.tsx'].find(existsSync)??path);
    };
    compileFunction(compiled.outputText,['require','module','exports','fetch','process'],{filename:file})(
      importPath,module,module.exports,fetched,{env:{EDUVERSE_API_ORIGIN:origin}});
    return module.exports;
  }
  async function render(route:string,query:Query={}){
    assert.ok([path,path+'/'+tail.id].includes(route));
    const page=load(resolve(web,view,route===path?'page.tsx':'[recordId]/page.tsx')) as {
      default:(request:{params:Promise<{schoolId:string;studentId:string;recordId:string}>;searchParams:Promise<Query>})=>Promise<ReactNode>;
    };
    return renderToStaticMarkup(await page.default({params:Promise.resolve({schoolId,studentId,recordId:tail.id}),
      searchParams:Promise.resolve(query)}));
  }
  return {calls,render};
}

function follow(html:string,label:string){
  const anchor=Array.from(html.matchAll(/<a ([^>]*)>([^<]+)<[/]a>/g)).find(([, ,text])=>text===label)?.[1];
  assert.ok(anchor,label);
  const href=anchor.match(/href="([^"]+)"/)?.[1];
  assert.ok(href,label);
  const url=new URL(href.replaceAll('&amp;','&'),origin);
  assert.equal(url.origin,origin);
  return {route:url.pathname,query:Object.fromEntries(url.searchParams)};
}

test('a read-only later recognition entry returns to the exact same page for the same student',async()=>{
  const f=fixture();
  const first=await f.render(path);
  assert.doesNotMatch(first,/Synthetic recognition 21/);
  const more=follow(first,'Next page');
  assert.deepEqual(more,{route:path,query:{after:anchor}});
  const last=await f.render(more.route,more.query);
  const next=follow(last,tail.title);
  assert.deepEqual(next,{route:path+'/'+tail.id,query:{after:anchor}});
  const exact=await f.render(next.route,next.query);
  assert.match(exact,/Synthetic recognition 21/);
  assert.match(exact,/No recognition change is available/);
  assert.doesNotMatch(exact,/Back to the student record|Draft positive recognition/);
  const back=follow(exact,'Back to this student&#x27;s recognition');
  assert.deepEqual(back,more);
  assert.match(await f.render(back.route,back.query),/Synthetic recognition 21/);
  assert.deepEqual(f.calls.map(({path,query})=>[path,query]),[
    [member,{}],[caps,{}],[list,{limit:'21'}],
    [member,{}],[caps,{}],[list,{limit:'21',after:anchor}],
    [member,{}],[caps,{}],[detail,{}],
    [member,{}],[caps,{}],[list,{limit:'21',after:anchor}],
  ]);
});

test('direct recognition stays on the first page and a return hint cannot change existing access checks',async()=>{
  const normal=fixture();
  const first=await normal.render(path);
  assert.deepEqual(follow(first,rows[0]!.title),{route:path+'/'+rows[0]!.id,query:{}});
  const read=await normal.render(path+'/'+tail.id);
  assert.deepEqual(follow(read,'Back to this student&#x27;s recognition'),{route:path,query:{}});
  for(const after of ['//foreign.example',[anchor,anchor],tail.id,id(999)]){
    const invalid=fixture();
    const current=await invalid.render(path+'/'+tail.id,{after});
    assert.match(current,/Synthetic recognition 21/);
    assert.deepEqual(follow(current,'Back to this student&#x27;s recognition'),{route:path,query:{}});
    assert.deepEqual(invalid.calls,[{path:member,query:{}},{path:caps,query:{}},{path:detail,query:{}}]);
  }
  for(const options of [{read:false},{liveRead:false},{detailStatus:403},{detailStatus:404}]){
    const refused=fixture(options);
    await assert.rejects(refused.render(path+'/'+tail.id,{after:anchor}),denied);
    assert.deepEqual(refused.calls.map(({path})=>path),options.read===false?[member]:
      options.liveRead===false?[member,caps]:[member,caps,detail]);
    assert.ok(refused.calls.every(({query})=>Object.keys(query).length===0));
  }
});
