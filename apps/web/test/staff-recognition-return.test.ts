import assert from 'node:assert/strict';
import { existsSync, readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { dirname, resolve } from 'node:path';
import { test } from 'node:test';
import { fileURLToPath } from 'node:url';
import { compileFunction } from 'node:vm';
import { renderToStaticMarkup } from 'react-dom/server';
import { createElement, type ReactNode } from 'react';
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

const actionFlags={canApprove:false,canDecline:false,canRelease:false,canWithdraw:true};
function fixture({read=true,liveRead=true,detailStatus=200,publish=false,record=tail}: {
  read?:boolean;liveRead?:boolean;detailStatus?:number;publish?:boolean;record?:Omit<typeof tail,'releasedOn'> & {releasedOn:string|null};
}={}) {
  const calls:{path:string;query:Record<string,string>}[]=[];
  const writes:string[]=[];
  let actionsReply=()=>Response.json(actionFlags);
  let detailReply=()=>detailStatus===200?Response.json(record,{headers:{'Cache-Control':'no-store'}}):
    new Response(null,{status:detailStatus});
  const fetched=async(url:URL,options:RequestInit)=>{
    assert.equal(url.origin,origin);
    assert.equal(options.cache,'no-store');
    assert.equal(new Headers(options.headers).get('Authorization'),'Bearer synthetic-staff');
    if(options.method==='PUT'){
      writes.push(url.pathname);
      assert.equal(url.pathname,detail+'/state');
      assert.deepEqual(JSON.parse(String(options.body)),{state:'WITHDRAWN',expectedRevision:2});
      return Response.json({id:tail.id,state:'WITHDRAWN',revision:3});
    }
    assert.equal(options.method,'GET');
    assert.equal(options.body,undefined);
    const current=url.pathname,query=Object.fromEntries(url.searchParams);
    calls.push({path:current,query});
    if(current===member)return Response.json([{id:schoolId,slug:'synthetic-school',displayName:'Synthetic school',
      permissions:[...(read?['recognition.records.read']:[]),...(publish?['recognition.publish']:[])]}]);
    if(current===caps)return Response.json({canRead:liveRead,canDraft:false,canReview:false,canPublish:publish,
      schoolToday:'2026-12-01',titleGuidance:'Positive records only'});
    if(current===list){
      assert.deepEqual(query,{limit:'21',...(query.after?{after:anchor}:{})});
      return Response.json(rows.filter(row=>row.id>(query.after??'')));
    }
    if(current===detail+'/actions')return actionsReply();
    assert.equal(current,detail);
    assert.deepEqual(query,{});
    return detailReply();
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
      if(name==='next/headers')return {headers:async()=>new Headers({origin})};
      if(!name.startsWith('.'))return external(name);
      const path=resolve(dirname(file),name);
      if(path===resolve(web,'lib/auth'))return {sessionToken:async()=>'synthetic-staff',appOrigin:()=>origin};
      if(path===resolve(web,view,'forms'))return {
        RecognitionStateForm:({choices}:{choices:string[]})=>createElement('form',{'aria-label':'Exact review control'},choices.join(', ')),
      };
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
  const change=()=>{
    const actions=load(resolve(web,view,'actions.ts')) as typeof import('../app/workspace/[schoolId]/students/[studentId]/recognition/actions');
    const form=new FormData();
    form.set('target','WITHDRAWN');
    form.set('confirmed','yes');
    return actions.changeKnownRecognition({schoolId,studentId},record,form);
  };
  return {calls,writes,render,change,setActions(reply:()=>Response){actionsReply=reply;},
    setDetail(reply:()=>Response){detailReply=reply;} };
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

test('staff exact recognition retries unverifiable detail without showing a row or requesting actions',async()=>{
  const route=path+'/'+tail.id;
  const requested=[member,caps,detail];
  const pending=[
    ()=>Response.json(tail,{status:206}),
    ()=>Response.json(tail,{headers:{'Content-Range':'bytes 0-50/300'}}),
    ()=>new Response(JSON.stringify(tail),{headers:{'Content-Type':'text/plain'}}),
    ()=>new Response('{"id":',{headers:{'Content-Type':'application/json'}}),
    ...[502,503,504].map(status=>()=>new Response(null,{status})),
    ()=>{throw new DOMException('Synthetic timeout','TimeoutError');},
  ];
  for(const reply of pending){
    const f=fixture({publish:true});
    f.setDetail(reply);
    const unresolved=await f.render(route,{after:anchor});
    assert.match(unresolved,/This exact recognition could not be verified/);
    assert.doesNotMatch(unresolved,/Synthetic recognition 21|Synthetic historical class|2026-02-11|Revision 2|Exact review control/);
    const retry=follow(unresolved,'Check this recognition again');
    assert.deepEqual(retry,{route,query:{after:anchor}});
    assert.deepEqual(follow(unresolved,'Back to this student&#x27;s recognition'),{route:path,query:{after:anchor}});
    assert.deepEqual(f.calls.splice(0).map(({path})=>path),requested);
    f.setDetail(()=>Response.json(tail,{headers:{'Cache-Control':'no-store','Content-Type':'Application/JSON; charset=UTF-8'}}));
    const recovered=await f.render(retry.route,retry.query);
    assert.match(recovered,/Synthetic recognition 21.*Released privately.*Revision 2.*Exact review control.*WITHDRAWN/s);
    assert.deepEqual(f.calls.map(({path})=>path),[...requested,detail+'/actions']);
    assert.deepEqual(f.writes,[]);
  }
  for(const status of [401,403,404]){
    const f=fixture({publish:true,detailStatus:status});
    await assert.rejects(f.render(route,{after:anchor}),denied);
    assert.deepEqual(f.calls.map(({path})=>path),requested);
    assert.deepEqual(f.writes,[]);
  }
  const wrong=fixture({publish:true,record:{...tail,id:id(900)}});
  await assert.rejects(wrong.render(route,{after:anchor}),/Unexpected recognition record/);
  assert.deepEqual(wrong.calls.map(({path})=>path),requested);
  assert.deepEqual(wrong.writes,[]);
});

test('staff exact recognition rejects incomplete current preflight before the existing reviewed transition',async()=>{
  const f=fixture({publish:true});
  f.setDetail(()=>Response.json(tail,{headers:{'Content-Range':'bytes 0-50/300'}}));
  const refused=await f.change();
  assert.equal(refused.kind,'invalid');
  assert.match(refused.message??'',/Nothing was submitted/);
  assert.deepEqual(f.calls.splice(0).map(({path})=>path),[member,caps,detail]);
  assert.deepEqual(f.writes,[]);
  f.setDetail(()=>Response.json(tail,{headers:{'Cache-Control':'no-store'}}));
  assert.equal((await f.change()).kind,'saved');
  assert.deepEqual(f.calls.map(({path})=>path),[member,caps,detail,detail+'/actions']);
  assert.deepEqual(f.writes,[detail+'/state']);
});

test('a temporary or incomplete review-options read preserves exact authorized recognition without an action',async()=>{
  const route=path+'/'+tail.id;
  const requested=[member,caps,detail,detail+'/actions'];
  for(const reply of [
    ()=>Response.json(actionFlags,{headers:{'Content-Range':'bytes 0-10/200'}}),
    ()=>Response.json(actionFlags,{status:206}), ()=>Response.json(actionFlags,{status:202}),
    ()=>Response.json({canWithdraw:true}), ()=>new Response(null,{status:503}),
  ]){
    const f=fixture({publish:true});
    f.setActions(reply);
    const unresolved=await f.render(route,{after:anchor});
    assert.match(unresolved,/Synthetic recognition 21.*Released privately.*Revision 2/s);
    assert.match(unresolved,/Review options could not be verified/);
    assert.doesNotMatch(unresolved,/Exact review control|No recognition change is available to this signed-in staff account/);
    const retry=follow(unresolved,'Check review options again');
    assert.deepEqual(retry,{route,query:{after:anchor}});
    assert.deepEqual(f.calls.splice(0).map(({path})=>path),requested);
    assert.deepEqual(f.writes,[]);
    f.setActions(()=>Response.json(actionFlags));
    const recovered=await f.render(retry.route,retry.query);
    assert.match(recovered,/Exact review control.*WITHDRAWN/s);
    assert.deepEqual(f.calls.map(({path})=>path),requested);
    assert.deepEqual(f.writes,[]);
  }
});

test('terminal staff history needs no action-options read, and nonterminal action denials stay closed',async()=>{
  const route=path+'/'+tail.id;
  for(const record of [
    {...tail,state:'WITHDRAWN',revision:3},
    {...tail,state:'DECLINED',revision:1,releasedOn:null},
  ]){
    const f=fixture({publish:true,record});
    f.setActions(()=>new Response(null,{status:503}));
    const body=await f.render(route);
    assert.match(body,/Synthetic recognition 21/);
    assert.doesNotMatch(body,/Exact review control|Check review options again/);
    assert.deepEqual(f.calls.map(({path})=>path),[member,caps,detail]);
  }
  for(const status of [401,403,404]){
    const f=fixture({publish:true});
    f.setActions(()=>new Response(null,{status}));
    await assert.rejects(f.render(route),denied);
    assert.deepEqual(f.calls.map(({path})=>path),[member,caps,detail,detail+'/actions']);
  }
});

test('incomplete current action flags never submit a reviewed withdrawal',async()=>{
  const f=fixture({publish:true});
  f.setActions(()=>Response.json(actionFlags,{headers:{'Content-Range':'bytes 0-10/200'}}));
  const result=await f.change();
  assert.equal(result.kind,'invalid');
  assert.match(result.message??'',/Nothing was submitted/);
  assert.deepEqual(f.calls.map(({path})=>path),[member,caps,detail,detail+'/actions']);
  assert.deepEqual(f.writes,[]);
  const allowed=fixture({publish:true});
  assert.equal((await allowed.change()).kind,'saved');
  assert.deepEqual(allowed.writes,[detail+'/state']);
});
