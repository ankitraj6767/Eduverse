import assert from 'node:assert/strict';
import { existsSync, readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { dirname, resolve } from 'node:path';
import { test } from 'node:test';
import { fileURLToPath } from 'node:url';
import { compileFunction } from 'node:vm';
import { renderToStaticMarkup } from 'react-dom/server';
import { isValidElement, type ReactNode } from 'react';
import ts from 'typescript';
import { openAnnouncementSelection, sealAnnouncementSelection } from '../lib/member-announcement-ticket.ts';

type Query=Record<string,string|string[]|undefined>;
const web=fileURLToPath(new URL('../',import.meta.url)),external=createRequire(import.meta.url);
const id=(n:number)=>'61e9134c-db7c-499e-99fc-'+String(n).padStart(12,'0');
const origin='http://127.0.0.1:8080', school=id(1), session='synthetic-guardian-notices', key=new Uint8Array(32).fill(33);
const base='/workspace/'+school+'/my-announcements', schoolApi='/api/v1/schools/'+school;
const member='/api/v1/me/schools', feedApi=schoolApi+'/my-announcements', caps=feedApi+'/capabilities', childApi=schoolApi+'/my-children';
const linked=Array.from({length:26},(_,i)=>({studentId:id(i+50),displayName:'Synthetic linked student '+(i+1)}));
const firstAnchor=linked[23]!.studentId, exact=linked[24]!, sibling=linked[25]!;
const notices=Array.from({length:25},(_,i)=>({cursor:id(i+110),audience:'CLASS',publishedAt:'2026-11-01T12:00:00Z',
  title:'Synthetic first child notice '+(i+1),body:'Synthetic first child notice body'}));
const siblingNotice={...notices[0],title:'Synthetic sibling notice',body:'Synthetic sibling notice body'};
const noticeAnchor=notices[23]!.cursor;
const denied=new Error('Synthetic private not found');

function fixture({revoked=false,anyLinked=true,ownFeedStatus=200,duplicateTitles=false}:
  {revoked?:boolean;anyLinked?:boolean;ownFeedStatus?:number;duplicateTitles?:boolean}={}) {
  let exactStatus=200, childPreviewFailure:number|Error|undefined, childChooserFailure:number|Error|undefined;
  let exactFeedResponse:(()=>Response)|undefined, childResponseEnvelope:ResponseInit|undefined;
  const calls:{path:string;query:Record<string,string>}[]=[];
  const modules=new Map<string,Record<string,unknown>>();
  const fetchFixture:typeof fetch=async(url,request)=>{
    assert.ok(url instanceof URL);
    assert.equal(url.origin,origin);
    assert.equal(request?.method,'GET');
    assert.equal(request?.cache,'no-store');
    assert.equal(request?.body,undefined);
    assert.equal(new Headers(request?.headers).get('Authorization'),'Bearer '+session);
    const path=url.pathname,query=Object.fromEntries(url.searchParams);
    calls.push({path,query});
    if(path===member)return Response.json([{id:school,slug:'synthetic-school',displayName:'Synthetic school',permissions:[]}]);
    if(path===caps)return Response.json({enabled:true});
    if(path===childApi){
      if(query.limit==='1'){
        if(childPreviewFailure instanceof Error)throw childPreviewFailure;
        if(childPreviewFailure!==undefined)return new Response(null,{status:childPreviewFailure});
        return Response.json(anyLinked?[linked[0]]:[],childResponseEnvelope);
      }
      assert.equal(query.limit,'25');
      if(childChooserFailure instanceof Error)throw childChooserFailure;
      if(childChooserFailure!==undefined)return new Response(null,{status:childChooserFailure});
      assert.ok(query.after===undefined||query.after===firstAnchor);
      return Response.json(linked.filter(row=>row.studentId>(query.after??'')&&!(revoked&&row.studentId===exact.studentId)).slice(0,25),
        childResponseEnvelope);
    }
    if(path===schoolApi+'/my-student')return new Response(null,{status:404});
    assert.equal(query.limit,'25');
    if(path===feedApi)return ownFeedStatus===200?Response.json([{...notices[0],audience:'SCHOOL',title:'Synthetic school notice'}]):new Response(null,{status:ownFeedStatus});
    if(path===feedApi+'/children/'+exact.studentId){
      if(exactStatus!==200)return new Response(null,{status:exactStatus});
      assert.ok(query.after===undefined||query.after===noticeAnchor);
      if(exactFeedResponse)return exactFeedResponse();
      return Response.json(notices.map((row,index)=>duplicateTitles&&index<2 ?
        {...row,title:'Synthetic duplicate notice'} : row).filter(row=>row.cursor>(query.after??'')));
    }
    if(path===schoolApi+'/my-announcements/children/'+linked[0]!.studentId)return Response.json([notices[0]]);
    assert.equal(path,schoolApi+'/my-announcements/children/'+sibling.studentId);
    assert.ok(query.after===undefined);
    return Response.json([siblingNotice]);
  };
  function load(file:string):Record<string,unknown>{
    const cached=modules.get(file);
    if(cached)return cached;
    const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,esModuleInterop:true,ignoreDeprecations:'6.0'}});
    assert.deepEqual(diagnostics,[]);
    const module={exports:{}};
    modules.set(file,module.exports);
    const importPath=(name:string):unknown=>{
      if(name==='server-only'||name.endsWith('.module.css'))return {};
      if(name==='next/navigation')return {notFound:()=>{throw denied;},redirect:()=>{throw denied;}};
      if(name==='next/link')return ({children}: {children?:ReactNode})=>children;
      if(!name.startsWith('.'))return external(name);
      const path=resolve(dirname(file),name);
      if(path===resolve(web,'lib/auth'))return {sessionToken:async()=>session,key:()=>key};
      if(path===resolve(web,'lib/member-announcement-ticket'))return {openAnnouncementSelection,sealAnnouncementSelection};
      return load([path,path+'.ts',path+'.tsx'].find(existsSync)??path);
    };
    compileFunction(outputText,['require','module','exports','fetch','process'],{filename:file})(
      importPath,module,module.exports,fetchFixture,{env:{EDUVERSE_API_ORIGIN:origin}});
    return module.exports;
  }
  async function render(query:Query){
    const page=load(resolve(web,'app/workspace/[schoolId]/my-announcements/page.tsx')) as {
      default:(request:{params:Promise<{schoolId:string}>;searchParams:Promise<Query>})=>Promise<ReactNode>;
    };
    const tree=await page.default({params:Promise.resolve({schoolId:school}),searchParams:Promise.resolve(query)});
    const verifyKeys=(node:ReactNode)=>{
      if(Array.isArray(node))node.forEach(verifyKeys);
      else if(isValidElement<{children?:ReactNode}>(node)){
        assert.ok(!notices.some(({cursor})=>node.key===cursor),'Server element keys must not expose notice cursors');
        verifyKeys(node.props.children);
      }
    };
    verifyKeys(tree);
    return renderToStaticMarkup(tree);
  }
  return {calls,render,setExactStatus:(status:number)=>{exactStatus=status;},
    setExactFeedResponse:(response?:()=>Response)=>{exactFeedResponse=response;},
    setChildResponseEnvelope:(envelope?:ResponseInit)=>{childResponseEnvelope=envelope;},
    setChildPreviewFailure:(failure?:number|Error)=>{childPreviewFailure=failure;},
    setChooserFailure:(failure?:number|Error)=>{childChooserFailure=failure;}};
}

function readLink(html:string,label:string){
  const matched=Array.from(html.matchAll(/<a ([^>]*)>([^<]+)<[/]a>/g)).find(([,attrs,text])=>
    text===label||attrs.includes('aria-label="'+label+'"'));
  assert.ok(matched,label);
  const href=matched[1]?.match(/href="([^"]+)"/)?.[1];
  assert.ok(href);
  const url=new URL(href.replaceAll('&amp;','&'),origin);
  assert.equal(url.origin,origin);
  assert.equal(url.pathname,base);
  return Object.fromEntries(url.searchParams);
}

test('a later linked child notice page returns to the originating linked-child chooser rather than page one',async()=>{
  const f=fixture();
  const beginning=await f.render({view:'children'});
  const second=readLink(beginning,'Next page');
  const picker=await f.render(second);
  const selection=readLink(picker,'View announcements for '+exact.displayName);
  const feed=await f.render(selection);
  const next=readLink(feed,'Next page');
  const later=await f.render(next);
  assert.match(later,/Synthetic first child notice 25/);
  const back=readLink(later,'Choose another linked child');
  assert.equal(back.view,'children');
  assert.ok(back.selection,'The exact later chooser uses its existing encrypted selection');
  assert.deepEqual(await openAnnouncementSelection(key,back.selection,session,school),{kind:'children',childAfter:firstAnchor});
  assert.ok(!back.selection.includes(exact.studentId)&&!back.selection.includes(noticeAnchor));
  const before=f.calls.length;
  const returned=await f.render(back);
  assert.deepEqual(f.calls.slice(before),[{path:member,query:{}},{path:caps,query:{}},{path:childApi,query:{limit:'25',after:firstAnchor}}]);
  assert.match(returned,/Synthetic linked student 26/);
  assert.doesNotMatch(returned,/Synthetic first child notice/);
  const nextChild=readLink(returned,'View announcements for '+sibling.displayName);
  const siblingFeed=await f.render(nextChild);
  assert.match(siblingFeed,/Synthetic sibling notice body/);
  assert.doesNotMatch(siblingFeed,/Synthetic first child notice/);
  assert.deepEqual(f.calls.at(-1),{path:schoolApi+'/my-announcements/children/'+sibling.studentId,query:{limit:'25'}});
});


test('first-page chooser remains canonical and revoked or lookahead-only links cannot read announcements',async()=>{
  const first=fixture();
  const chooser=await first.render({view:'children'});
  const selected=readLink(chooser,'View announcements for '+linked[0]!.displayName);
  assert.deepEqual(readLink(await first.render(selected),'Choose another linked child'),{view:'children'});
  const revoked=fixture({revoked:true});
  const later=await sealAnnouncementSelection(key,session,school,{kind:'child',child:exact.studentId,childAfter:firstAnchor});
  await assert.rejects(revoked.render({view:'children',selection:later}),denied);
  assert.deepEqual(revoked.calls,[{path:member,query:{}},{path:caps,query:{}},{path:childApi,query:{limit:'25',after:firstAnchor}}]);
  const lookahead=fixture();
  const hidden=await sealAnnouncementSelection(key,session,school,{kind:'child',child:exact.studentId});
  await assert.rejects(lookahead.render({view:'children',selection:hidden}),denied);
  assert.deepEqual(lookahead.calls,[{path:member,query:{}},{path:caps,query:{}},{path:childApi,query:{limit:'25'}}]);
});


test('a temporary child feed failure still allows the guardian to open a sibling or the school feed',async()=>{
  const f=fixture();
  const second=readLink(await f.render({view:'children'}),'Next page');
  const selection=readLink(await f.render(second),'View announcements for '+exact.displayName);
  const next=readLink(await f.render(selection),'Next page');
  f.setExactStatus(503);

  const before=f.calls.length;
  const failed=await f.render(next);
  assert.match(failed,/Announcements are temporarily unavailable/);
  assert.doesNotMatch(failed,/Synthetic linked student|Synthetic first child notice|Synthetic sibling notice/);
  assert.deepEqual(readLink(failed,'Retry announcements'),next);
  const choose=readLink(failed,'Choose another linked child');
  assert.deepEqual(await openAnnouncementSelection(key,choose.selection!,session,school),{kind:'children',childAfter:firstAnchor});
  assert.deepEqual(f.calls.slice(before),[{path:member,query:{}},{path:caps,query:{}},
    {path:childApi,query:{limit:'25',after:firstAnchor}},
    {path:feedApi+'/children/'+exact.studentId,query:{limit:'25',after:noticeAnchor}}]);

  const choices=await f.render(choose);
  assert.doesNotMatch(choices,/Synthetic linked student 1</);
  const secondChild=readLink(choices,'View announcements for '+sibling.displayName);
  assert.match(await f.render(secondChild),/Synthetic sibling notice body/);
  assert.match(await f.render(readLink(failed,'Back to my announcements')),/Synthetic school notice/);
  f.setExactStatus(403);
  await assert.rejects(f.render(next),denied);
});

test('a temporary school feed failure offers the independently verified linked-child chooser only when available',async()=>{
  const f=fixture({ownFeedStatus:503});
  const failed=await f.render({});
  const chooser=readLink(failed,'Choose a linked child');
  assert.deepEqual(chooser,{view:'children'});
  assert.doesNotMatch(failed,/Synthetic linked student|Synthetic school notice/);
  const selected=readLink(await f.render(chooser),'View announcements for '+linked[0]!.displayName);
  assert.match(await f.render(selected),/Synthetic first child notice body/);

  const noChildren=fixture({ownFeedStatus:503,anyLinked:false});
  assert.doesNotMatch(await noChildren.render({}),/Choose a linked child/);
});

test('a verified family can find a notice directly in the current page without a new request or a different feed',async()=>{
  const f=fixture({duplicateTitles:true});
  const second=readLink(await f.render({view:'children'}),'Next page');
  const input=readLink(await f.render(second),'View announcements for '+exact.displayName);
  f.calls.length=0;
  const feed=await f.render(input);
  assert.match(feed,/<h3[^>]*>Synthetic duplicate notice<[/]h3>/);
  const index=feed.match(/<details><summary>Find a notice on this page<[/]summary>(.*?)<[/]details>/)?.[1];
  assert.ok(index,'The verified page has an optional native index before its long notice bodies');
  const anchors=[...index.matchAll(/<a href="#([^"]+)" aria-label="([^"]+)">([^<]+)<[/]a>/g)];
  assert.equal(anchors.length,24);
  const [, idOne, labelOne]=anchors[0]!;
  const [, idTwo, labelTwo]=anchors[1]!;
  assert.match(labelOne!,/^Synthetic duplicate notice.*Current class.*Notice 1 on this page$/);
  assert.match(labelTwo!,/^Synthetic duplicate notice.*Current class.*Notice 2 on this page$/);
  assert.notEqual(idOne,idTwo);
  for(const [,id,,title] of anchors){
    assert.match(feed,new RegExp('<h3 id="'+id+'" tabindex="-1">'+title+'<[/]h3>'));
    assert.equal([...feed.matchAll(new RegExp('id="'+id+'"','g'))].length,1);
  }
  assert.doesNotMatch(index,/Synthetic first child notice 25|Synthetic first child notice body/);
  assert.ok(notices.every(({cursor})=>!feed.includes(cursor)));
  assert.deepEqual(f.calls,[{path:member,query:{}},{path:caps,query:{}},
    {path:childApi,query:{limit:'25',after:firstAnchor}},{path:feedApi+'/children/'+exact.studentId,query:{limit:'25'}}]);
  const next=readLink(feed,'Next page');
  assert.deepEqual(await openAnnouncementSelection(key,next.selection!,session,school),
    {kind:'child',child:exact.studentId,childAfter:firstAnchor,after:noticeAnchor});
  const remaining=await f.render(next);
  assert.match(remaining,/Synthetic first child notice 25/);
  assert.doesNotMatch(remaining,/Find a notice on this page/);
  f.setExactStatus(503);
  assert.doesNotMatch(await f.render(input),/Find a notice on this page|Synthetic duplicate notice/);
  f.setExactStatus(403);
  await assert.rejects(f.render(input),denied);
});


test('a temporary optional child preview failure does not block already-published school notices',async()=>{
  const f=fixture();
  const after=id(100);
  const selection=await sealAnnouncementSelection(key,session,school,{kind:'feed',after});
  const reads=[{path:member,query:{}},{path:caps,query:{}},{path:schoolApi+'/my-student',query:{}},
    {path:childApi,query:{limit:'1'}},{path:feedApi,query:{limit:'25',after}}];

  for(const failure of [503,new DOMException('Synthetic roster timeout','TimeoutError')]){
    f.setChildPreviewFailure(failure);
    const schoolOnly=await f.render({selection});
    assert.match(schoolOnly,/Synthetic school notice/);
    assert.match(schoolOnly,/Linked child choices are temporarily unavailable/);
    assert.doesNotMatch(schoolOnly,/Choose a linked child|Synthetic linked student|Announcements are temporarily unavailable/);
    assert.deepEqual(readLink(schoolOnly,'Check linked child choices again'),{selection});
    assert.deepEqual(f.calls.splice(0),reads);

    f.setChildPreviewFailure();
    const restored=await f.render(readLink(schoolOnly,'Check linked child choices again'));
    assert.doesNotMatch(restored,/Linked child choices are temporarily unavailable/);
    assert.deepEqual(readLink(restored,'Choose a linked child'),{view:'children'});
    assert.deepEqual(f.calls.splice(0),reads);
  }
});

test('hard authorization does not enter the preview or exact-child recovery',async()=>{
  const f=fixture();
  f.setChildPreviewFailure(401);
  await assert.rejects(f.render({}),denied);
  assert.ok(!f.calls.some(({path})=>path===feedApi));
  f.calls.length=0;

  for(const denial of [401,403,404]){
    f.setChooserFailure(denial);
    await assert.rejects(f.render({view:'children'}),denied);
    assert.deepEqual(f.calls.splice(0),[{path:member,query:{}},{path:caps,query:{}},{path:childApi,query:{limit:'25'}}]);
  }

  f.setChildPreviewFailure(403);
  const ordinary=await f.render({});
  assert.match(ordinary,/Synthetic school notice/);
  assert.doesNotMatch(ordinary,/Linked child choices are temporarily unavailable|Choose a linked child/);
});

test('partial guardian child scope cannot open a chooser or read a selected child feed',async()=>{
  const f=fixture();
  const selection=await sealAnnouncementSelection(key,session,school,
    {kind:'child',child:exact.studentId,childAfter:firstAnchor,after:noticeAnchor});
  const input={view:'children',selection};
  const scopeReads=[{path:member,query:{}},{path:caps,query:{}},
    {path:childApi,query:{limit:'25',after:firstAnchor}}];
  for(const envelope of [{status:202},{status:206},{status:200,headers:{'Content-Range':'items 0-1/26'}}]){
    f.setChildResponseEnvelope(envelope);
    const unverifiedChooser=await f.render({view:'children'});
    assert.match(unverifiedChooser,/Linked child choices are temporarily unavailable/);
    assert.deepEqual(readLink(unverifiedChooser,'Check linked child choices again'),{view:'children'});
    assert.doesNotMatch(unverifiedChooser,/Synthetic linked student|No linked children|Next page/);
    assert.deepEqual(f.calls.splice(0),[{path:member,query:{}},{path:caps,query:{}},{path:childApi,query:{limit:'25'}}]);
    const unverifiedChild=await f.render(input);
    assert.match(unverifiedChild,/Linked child choices are temporarily unavailable/);
    assert.deepEqual(readLink(unverifiedChild,'Check linked child choices again'),input);
    assert.doesNotMatch(unverifiedChild,/Synthetic linked student|Synthetic first child notice|No linked children|Next page/);
    assert.deepEqual(f.calls.splice(0),scopeReads);
  }
  f.setChildResponseEnvelope();
  const confirmed=await f.render(input);
  assert.match(confirmed,/Synthetic first child notice 25/);
  assert.doesNotMatch(confirmed,/Synthetic sibling notice/);
  assert.deepEqual(f.calls.splice(0),[...scopeReads,
    {path:feedApi+'/children/'+exact.studentId,query:{limit:'25',after:noticeAnchor}}]);
});

test('an incomplete optional linked-child preview never advertises a child or blocks the school feed',async()=>{
  const f=fixture();
  f.setChildResponseEnvelope({status:206});
  const unverified=await f.render({});
  assert.match(unverified,/Synthetic school notice/);
  assert.match(unverified,/Linked child choices are temporarily unavailable/);
  assert.doesNotMatch(unverified,/Choose a linked child|Synthetic linked student|Synthetic first child notice 1/);
  assert.deepEqual(readLink(unverified,'Check linked child choices again'),{});
  assert.deepEqual(f.calls.splice(0),[{path:member,query:{}},{path:caps,query:{}},
    {path:schoolApi+'/my-student',query:{}},{path:childApi,query:{limit:'1'}},{path:feedApi,query:{limit:'25'}}]);
  f.setChildResponseEnvelope();
  const confirmed=await f.render({});
  assert.deepEqual(readLink(confirmed,'Choose a linked child'),{view:'children'});
  assert.doesNotMatch(confirmed,/Linked child choices are temporarily unavailable/);
});

test('an incomplete selected announcement page never looks complete or empty; retry retains its exact sealed audience',async()=>{
  const f=fixture();
  const selection=await sealAnnouncementSelection(key,session,school,
    {kind:'child',child:exact.studentId,childAfter:firstAnchor,after:noticeAnchor});
  const input={view:'children',selection};
  const reads=[{path:member,query:{}},{path:caps,query:{}},{path:childApi,query:{limit:'25',after:firstAnchor}},
    {path:feedApi+'/children/'+exact.studentId,query:{limit:'25',after:noticeAnchor}}];
  const row=notices[24]!;
  for(const response of [
    ()=>Response.json([row],{status:206}),
    ()=>Response.json([],{headers:{'Content-Range':'items 0-0/25'}}),
    ()=>new Response(JSON.stringify([row]),{headers:{'Content-Type':'text/html'}}),
    ()=>new Response('[{"title":',{headers:{'Content-Type':'application/json'}}),
    ()=>Response.json([{...row,publishedAt:'not-a-timestamp'}]),
    ()=>Response.json([notices[23]!]),
    ()=>Response.json([row,row]),
  ]){
    f.setExactFeedResponse(response);
    const failed=await f.render(input);
    assert.match(failed,/Announcements are temporarily unavailable/);
    assert.doesNotMatch(failed,/Synthetic first child notice|Synthetic sibling notice|No more published notices|Next page/);
    assert.deepEqual(readLink(failed,'Retry announcements'),input);
    assert.deepEqual(f.calls.splice(0),reads);
  }
  f.setExactFeedResponse(()=>Response.json([]));
  assert.match(await f.render(input),/No more published notices are available on this page/);
  assert.deepEqual(f.calls.splice(0),reads);

  f.setExactFeedResponse(undefined);
  f.setExactStatus(403);
  await assert.rejects(f.render(input),denied);
  assert.deepEqual(f.calls.splice(0),reads);
  f.setExactStatus(200);
  assert.match(await f.render(input),/Synthetic first child notice 25/);
  assert.deepEqual(f.calls.splice(0),reads);
});

test('a later linked-child chooser and selected alert recover only on the original sealed page',async()=>{
  const f=fixture();
  const chooser=readLink(await f.render({view:'children'}),'Next page');
  const child=readLink(await f.render(chooser),'View announcements for '+exact.displayName);
  const page=readLink(await f.render(child),'Next page');
  f.calls.length=0;
  const proof=[{path:member,query:{}},{path:caps,query:{}},{path:childApi,query:{limit:'25',after:firstAnchor}}];
  for(const failure of [503,new DOMException('Synthetic roster timeout','TimeoutError')]){
    f.setChooserFailure(failure);
    for(const target of [chooser,page]){
      const unavailable=await f.render(target);
      assert.match(unavailable,/Linked child choices are temporarily unavailable/);
      assert.doesNotMatch(unavailable,/Synthetic linked student|Synthetic first child notice|Synthetic sibling notice|No linked children|Next page/);
      assert.deepEqual(readLink(unavailable,'Check linked child choices again'),target);
      assert.deepEqual(readLink(unavailable,'Back to my announcements'),{});
      assert.ok(!unavailable.includes(firstAnchor)&&!unavailable.includes(exact.studentId)&&!unavailable.includes(noticeAnchor));
      assert.deepEqual(f.calls.splice(0),proof);
    }
  }
  f.setChooserFailure();
  assert.match(await f.render(chooser),/Synthetic linked student 25/);
  assert.deepEqual(f.calls.splice(0),proof);
  const recovered=await f.render(page);
  assert.match(recovered,/Synthetic first child notice 25/);
  assert.doesNotMatch(recovered,/Synthetic sibling notice|Linked child choices are temporarily unavailable/);
  assert.deepEqual(f.calls.splice(0),[...proof,{path:feedApi+'/children/'+exact.studentId,query:{limit:'25',after:noticeAnchor}}]);
});
