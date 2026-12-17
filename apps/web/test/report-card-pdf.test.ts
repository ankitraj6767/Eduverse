import assert from 'node:assert/strict';
import test from 'node:test';
import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { compileFunction } from 'node:vm';
import { createElement } from 'react';
import { renderToStaticMarkup } from 'react-dom/server';
import ts from 'typescript';
import * as pdfContract from '../lib/report-card-pdf-contracts.ts';
import { isPrivatePdfNavigation, looksLikeReportPdf, MAX_REPORT_PDF_BYTES, parseReportPdfRequest } from '../lib/report-card-pdf-contracts.ts';
const id = '266ec2d9-d684-49d8-8c9b-ab8410aff408';
const origin = 'https://school.example.test';
const payload = new TextEncoder().encode('%PDF-1.4\n1 0 obj\n<< >>\nendobj\n%%EOF\n');
test('same-origin download fetch metadata cannot be contradicted or missing', () => {
  assert.equal(isPrivatePdfNavigation(new Headers({ 'Sec-Fetch-Site': 'same-origin' }), origin), true);
  assert.equal(isPrivatePdfNavigation(new Headers({ Referer: origin + '/workspace' }), origin), true);
  assert.equal(isPrivatePdfNavigation(new Headers({}), origin), false);
  assert.equal(isPrivatePdfNavigation(new Headers({ 'Sec-Fetch-Site': 'same-site', Origin: origin }), origin), false);
  assert.equal(isPrivatePdfNavigation(new Headers({ 'Sec-Fetch-Site': 'same-origin', Origin: 'https://different.example.test' }), origin), false);
  assert.equal(isPrivatePdfNavigation(new Headers({ Referer: origin + '.wrong.example/workspace' }), origin), false);
});
test('only exact opaque release links and bounded complete PDF bytes are accepted', () => {
  const query = new URLSearchParams({ mode: 'student', report: id, version: '1' });
  assert.equal(parseReportPdfRequest(query)?.version, 1);
  assert.equal(parseReportPdfRequest(new URLSearchParams(query + '&version=2')), null);
  assert.equal(parseReportPdfRequest(new URLSearchParams(query + '&next=https://example.test')), null);
  assert.equal(parseReportPdfRequest(new URLSearchParams({ mode: 'children', report: id, version: '1' })), null);
  assert.equal(looksLikeReportPdf(payload), true);
  assert.equal(looksLikeReportPdf(payload.slice(0, -7)), false);
  assert.equal(looksLikeReportPdf(new TextEncoder().encode('<!doctype html>%%EOF')), false);
  assert.equal(looksLikeReportPdf(new Uint8Array(MAX_REPORT_PDF_BYTES + 1)), false);
});

const external = createRequire(import.meta.url);
const released = '/workspace/' + id + '/my-report-cards/pdf?mode=student&report=' + id;
const pdfPath = released + '&version=1';
const newerPath = released + '&version=2';
const pdfBlob = () => new Blob([payload], {type:'application/pdf'});
type FixtureReader = {
  read:()=>Promise<ReadableStreamReadResult<Uint8Array>>;
  cancel:()=>Promise<void>;
  releaseLock:()=>void;
};
const pdfReply = (blob:()=>Promise<Blob>,headers:HeadersInit={},override?:FixtureReader) => {
  const responseHeaders=new Headers({'Cache-Control':'private, no-store','Content-Type':'application/pdf'});
  new Headers(headers).forEach((value,name)=>responseHeaders.set(name,value));
  const body={cancel:async()=>{},getReader:()=>{
    if(override)return override;
    let sent=false;
    return {
      read:async():Promise<ReadableStreamReadResult<Uint8Array>>=>{
        if(sent)return {done:true,value:undefined};
        sent=true;
        return {done:false,value:new Uint8Array(await (await blob()).arrayBuffer())};
      },
      cancel:async()=>{},
      releaseLock:()=>{},
    };
  }};
  return {status:200,headers:responseHeaders,blob,body};
};
function delayed<T>(){
  let complete:((value:T)=>void)|undefined;
  const result=new Promise<T>((resolve)=>{complete=resolve;});
  return {result,finish(value:T){assert.ok(complete);complete(value);}};
}

function browser(reply:()=>Promise<ReturnType<typeof pdfReply>>, brokenClick=false, ready=true) {
  const element=external('react/jsx-runtime');
  const requests:Array<{path:string;signal:AbortSignal|null|undefined;options?:RequestInit}>=[];
  const changes:Array<{state:string;url:string;message?:string}>=[];
  const fired:string[][]=[],opened:Blob[]=[],revoked:string[]=[],removed:string[]=[],timers:Array<()=>void>=[];
  const deadlines=new Map<number,()=>void>();
  let nextTimer=0;
  const history=new Map<string,()=>void>();
  const refs:Array<{current:unknown}>=[];
  let nextRef=0;
  let cleanup:(()=>void)|undefined;
  let effectUrl:unknown;
  let state:typeof changes[number]|undefined;
  let handler:(()=>Promise<void>)|undefined;
  const file=new URL('../app/workspace/[schoolId]/my-report-cards/pdf-button.tsx',import.meta.url);
  const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{
    fileName:file.pathname,reportDiagnostics:true,compilerOptions:{
      module:ts.ModuleKind.CommonJS,target:ts.ScriptTarget.ES2022,jsx:ts.JsxEmit.ReactJSX,esModuleInterop:true,
    },
  });
  assert.deepEqual(diagnostics,[]);
  const exports={} as typeof import('../app/workspace/[schoolId]/my-report-cards/pdf-button.tsx');
  compileFunction(outputText,['require','exports','fetch','window','document'])((name:string)=>{
    if(name==='react')return {
      ...external('react'),
      useSyncExternalStore:()=>ready,
      useState:(initial:typeof changes[number])=>[state??=initial,(next:typeof changes[number])=>{state=next;changes.push(next);}],
      useRef:(initial:unknown)=>{const i=nextRef++; return refs[i]??=( {current:initial} );},
      useLayoutEffect:(apply:()=>()=>void,deps:unknown[])=>{if(effectUrl!==deps[0]){cleanup?.();effectUrl=deps[0];cleanup=apply();}},
      useEffect: (apply:()=>()=>void)=> {cleanup=apply();}, // Allows the original source to reproduce the stale completion in this fixture.
    };
    if(name==='react/jsx-runtime')return {...element,jsx:(type:string,props:{onClick?:()=>Promise<void>},key:unknown)=>{
      if(type==='button')handler=props.onClick;
      return element.jsx(type,props,key);
    }};
    if(name.endsWith('report-card-pdf-contracts'))return pdfContract;
    return external(name);
  },exports,async(target:URL,options?:RequestInit)=>{
    requests.push({path:target.pathname+target.search,signal:options?.signal,options});return reply();
  },{
    location:{origin},
    addEventListener:(name:string,listener:()=>void)=>{assert.equal(history.has(name),false);history.set(name,listener);},
    removeEventListener:(name:string,listener:()=>void)=>{assert.equal(history.get(name),listener);history.delete(name);},
    URL:{createObjectURL:(blob:Blob)=>{opened.push(blob);return 'blob:fixture-'+opened.length;},
      revokeObjectURL:(url:string)=>revoked.push(url)},
    setTimeout:(run:()=>void,delay:number)=>{
      const handle=++nextTimer;
      if(delay===10_000)timers.push(run);
      else {assert.equal(delay,60_000);deadlines.set(handle,run);}
      return handle;
    },
    clearTimeout:(handle:number)=>{deadlines.delete(handle);},
  },{
    createElement:(tag:string)=>{assert.equal(tag,'a');return {
      href:'',download:'',hidden:false,
      click(){if(brokenClick)throw new Error('Synthetic click refusal');fired.push([this.href,this.download]);},
      remove(){removed.push(this.href);},
    };},
    body:{appendChild:()=>{}},
  });
  return {requests,changes,fired,opened,revoked,removed,timers,deadlines,
    expireAttempt(){const attempt=[...deadlines.entries()];assert.equal(attempt.length,1);deadlines.delete(attempt[0][0]);attempt[0][1]();},
    render(url:string,listUrl='/workspace/'+id+'/my-report-cards?mode=student',withReport=false){
      const printable=withReport ? {printControl:createElement('button',null,'Print report card'),
        children:createElement('article',null,'Synthetic verified report')} : {};
      nextRef=0;return renderToStaticMarkup(createElement(exports.ReportPdfButton,{url,listUrl,...printable}));},
    currentHandler(){assert.ok(handler);return handler;},
    pagehide(){history.get('pagehide')?.();},
    unmount(){cleanup?.();cleanup=undefined;},
  };
}

test('a late header or body from a detached report cannot start a download',async()=>{
  const headers=delayed<ReturnType<typeof pdfReply>>();
  let reads=0;
  const headerBrowser=browser(()=>headers.result);
  headerBrowser.render(pdfPath);
  const proceed=headerBrowser.currentHandler();
  const first=proceed();
  headerBrowser.unmount();
  headers.finish(pdfReply(async()=>{reads++;return pdfBlob();}));
  await first;
  await proceed();
  assert.equal(headerBrowser.requests.length,1);
  assert.equal(headerBrowser.requests[0].signal?.aborted,true);
  assert.equal(reads,0);
  assert.deepEqual(headerBrowser.opened,[]);
  assert.deepEqual(headerBrowser.changes.map(x=>x.state),['pending']);

  const body=delayed<Blob>(),bodyRead=delayed<true>();
  const bodyBrowser=browser(async()=>pdfReply(()=>{bodyRead.finish(true);return body.result;}));
  bodyBrowser.render(pdfPath);
  const pending=bodyBrowser.currentHandler()();
  await bodyRead.result;
  bodyBrowser.unmount();
  body.finish(pdfBlob());
  await pending;
  assert.equal(bodyBrowser.requests[0].signal?.aborted,true);
  assert.deepEqual(bodyBrowser.fired,[]);
  assert.deepEqual(bodyBrowser.opened,[]);
  assert.deepEqual(bodyBrowser.changes.map(x=>x.state),['pending']);
});

test('leaving a retained guardian report discards a pending PDF without opening or retrying it',async()=>{
  const child='c15c8e47-6c85-497e-ae3e-709117030a71';
  const selected='/workspace/'+id+'/my-report-cards/pdf?'+new URLSearchParams({mode:'children',child,report:id,version:'1'});
  const list='/workspace/'+id+'/my-report-cards?'+new URLSearchParams({mode:'children',child});
  const header=delayed<ReturnType<typeof pdfReply>>(), body=delayed<Blob>(), reading=delayed<true>();
  let hiddenHeaderBodyReads=0;
  const pendingHeader=browser(()=>header.result);
  const pendingBody=browser(async()=>pdfReply(()=>{reading.finish(true);return body.result;}));
  pendingHeader.render(selected,list);
  pendingBody.render(selected,list);
  const startHeader=pendingHeader.currentHandler(),startBody=pendingBody.currentHandler();
  const headerRead=startHeader(),bodyRead=startBody();
  await reading.result;
  pendingHeader.pagehide();
  pendingBody.pagehide();
  // Retain the same mounted component and URL. A transport may resolve even after abort.
  header.finish(pdfReply(async()=>{hiddenHeaderBodyReads++;return pdfBlob();}));
  body.finish(pdfBlob());
  await Promise.all([headerRead,bodyRead]);
  for(const held of [pendingHeader,pendingBody]){
    assert.deepEqual(held.fired,[],'retained document must not start a download');
    assert.deepEqual(held.opened,[]);
    assert.equal(held.requests[0].signal?.aborted,true);
    assert.equal(held.deadlines.size,0);
    assert.deepEqual(held.changes.map(({state})=>state),['pending']);
  }
  assert.equal(hiddenHeaderBodyReads,0);
  await Promise.all([startHeader(),startBody()]);
  assert.equal(pendingHeader.requests.length,1);
  assert.equal(pendingBody.requests.length,1);

  const fresh=browser(async()=>pdfReply(async()=>pdfBlob()));
  fresh.render(selected,list);
  await fresh.currentHandler()();
  assert.deepEqual(fresh.requests.map(({path})=>path),[selected]);
  assert.deepEqual(fresh.fired,[['blob:fixture-1',pdfContract.REPORT_PDF_NAME]]);
});

test('a different released version does not inherit a stale download or block its own action',async()=>{
  const oldBody=delayed<Blob>(),decoded=delayed<true>();
  let fetches=0;
  const client=browser(async()=>pdfReply(()=>++fetches===1?(decoded.finish(true),oldBody.result):Promise.resolve(pdfBlob())));
  client.render(pdfPath);
  const oldStart=client.currentHandler();
  const old=oldStart();
  await decoded.result;
  const next=client.render(newerPath);
  assert.doesNotMatch(next,/Preparing PDF|download started/);
  await oldStart();
  await client.currentHandler()();
  oldBody.finish(pdfBlob());
  await old;
  assert.equal(client.requests.length,2);
  assert.equal(client.requests[0].signal?.aborted,true);
  assert.equal(client.requests[1].path,newerPath);
  assert.equal(client.requests[1].options?.credentials,'same-origin');
  assert.equal(client.requests[1].options?.cache,'no-store');
  assert.equal(client.requests[1].options?.redirect,'error');
  assert.deepEqual(client.fired,[['blob:fixture-1',pdfContract.REPORT_PDF_NAME]]);
  assert.deepEqual(client.changes.filter(x=>x.state==='started').map(x=>x.url),[newerPath]);
  assert.deepEqual(client.removed,['blob:fixture-1']);
  assert.equal(client.timers.length,1);
  client.timers[0]();
  assert.deepEqual(client.revoked,['blob:fixture-1']);
});

test('invalid blob length or a failed browser click never claims a download',async()=>{
  for(const blob of [new Blob(),new Blob([new Uint8Array(MAX_REPORT_PDF_BYTES+1)])]){
    const f=browser(async()=>pdfReply(async()=>blob));
    f.render(pdfPath);
    await f.currentHandler()();
    assert.deepEqual(f.opened,[]);
    assert.deepEqual(f.changes.map(x=>x.state),['pending','error']);
  }
  const failure=browser(async()=>pdfReply(async()=>pdfBlob()),true);
  failure.render(pdfPath);
  await failure.currentHandler()();
  assert.deepEqual(failure.fired,[]);
  assert.deepEqual(failure.removed,['blob:fixture-1']);
  assert.deepEqual(failure.revoked,['blob:fixture-1']);
  assert.deepEqual(failure.timers,[]);
  assert.deepEqual(failure.changes.map(x=>x.state),['pending','error']);
});


test('a mislabeled or incomplete PDF body never starts a browser download',async()=>{
  for(const [blob,headers,expectedReads] of [
    [new Blob(['An ordinary upstream status message.']),{},1],
    [new Blob([payload.slice(0,-7)]),{},1],
    [pdfBlob(),{'Content-Length':String(payload.length+1)},1],
    [pdfBlob(),{'Content-Length':String(MAX_REPORT_PDF_BYTES+1)},0],
    [pdfBlob(),{'Content-Length':'not-a-length'},0],
  ] as const){
    let reads=0;
    const f=browser(async()=>pdfReply(async()=>{reads++;return blob;},headers));
    f.render(pdfPath);
    await f.currentHandler()();
    assert.equal(reads,expectedReads);
    assert.deepEqual(f.opened,[]);
    assert.deepEqual(f.changes.map(x=>x.state),['pending','error']);
  }
  for(const headers of [new Headers({'Content-Length':String(payload.length)}),
    new Headers({'Content-Length':'20','Content-Encoding':'gzip'})]){
    const f=browser(async()=>pdfReply(async()=>pdfBlob(),headers));
    f.render(pdfPath);
    await f.currentHandler()();
    assert.equal(f.fired.length,1);
  }
});

test('a browser PDF response must be complete and private before opening the stream',async()=>{
  const badHeaders:HeadersInit[] = [
    {'Content-Range':'bytes 0-31/64'}, {'Content-Range':''}, {'Cache-Control':''},
    {'Cache-Control':'private'}, {'Cache-Control':'public, no-store'}, {'Cache-Control':'no-store, no-store'},
    {'Cache-Control':'no-store, max-age=1'}, {'Content-Type':'text/html'},
  ];
  for(const headers of badHeaders){
    let cancelled=0,bufferReads=0,readerOpens=0;
    const f=browser(async()=>{
      const reply=pdfReply(async()=>{bufferReads++;return pdfBlob();},headers);
      if(reply.headers.get('cache-control')==='')reply.headers.delete('cache-control');
      return {...reply,body:{
        cancel:async()=>{cancelled++;},
        getReader:()=>{readerOpens++;return assert.fail('Rejected envelope must not open the stream');},
      }};
    });
    f.render(pdfPath);
    await f.currentHandler()();
    assert.equal(f.requests.length,1);
    assert.equal(cancelled,1);
    assert.equal(bufferReads,0);
    assert.equal(readerOpens,0);
    assert.deepEqual(f.opened,[]);
    assert.deepEqual(f.fired,[]);
    assert.deepEqual(f.changes.map(x=>x.state),['pending','error']);
  }
  const good=browser(async()=>pdfReply(async()=>pdfBlob(),{'Cache-Control':'Private, NO-STORE'}));
  good.render(pdfPath);
  await good.currentHandler()();
  assert.equal(good.fired.length,1);
});

test('a detached PDF cannot finish downloading after the body read begins',async()=>{
  const chunk=delayed<ArrayBuffer>(),entered=delayed<true>();
  const blob=pdfBlob();
  blob.arrayBuffer=()=>{entered.finish(true);return chunk.result;};
  const f=browser(async()=>pdfReply(async()=>blob));
  f.render(pdfPath);
  const pending=f.currentHandler()();
  await entered.result;
  f.unmount();
  chunk.finish(await pdfBlob().arrayBuffer());
  await pending;
  assert.equal(f.requests[0].signal?.aborted,true);
  assert.deepEqual(f.opened,[]);
  assert.deepEqual(f.changes.map(x=>x.state),['pending']);
});

test('guardian PDF checks stream bounds before buffering and releases the reader when bytes exceed a limit',async()=>{
  for(const [chunks,headers] of [
    [[2_000_000,1_000_001],{}],
    [[2_000_000,1_000_001],{'Content-Length':'20','Content-Encoding':'gzip'}],
    [[20,1],{'Content-Length':'20'}],
  ] as [number[],Record<string,string>][]){
    let reads=0,cancelled=0,releasedLock=0,buffered=0;
    const f=browser(async()=>pdfReply(async()=>{buffered++;return new Blob([new Uint8Array(chunks[0]+chunks[1])]);},headers,{
      async read(){
        assert.ok(reads<chunks.length,'reads must stop at the first excess byte');
        return {done:false,value:new Uint8Array(chunks[reads++])};
      },
      async cancel(){cancelled++;},
      releaseLock(){releasedLock++;},
    }));
    f.render(pdfPath);
    await f.currentHandler()();
    assert.equal(buffered,0);
    assert.equal(reads,2);
    assert.equal(cancelled,1);
    assert.equal(releasedLock,1);
    assert.deepEqual(f.opened,[]);
    assert.deepEqual(f.changes.map(({state})=>state),['pending','error']);
  }
  const split=[payload.slice(0,5),payload.slice(5,-4),payload.slice(-4)];
  let index=0,cancelled=0,releasedLock=0;
  const good=browser(async()=>pdfReply(async()=>{throw Error('Must not buffer the response with blob()');},
    {'Content-Length':String(payload.length)},{
      async read(){
        if(index===split.length)return {done:true,value:undefined};
        return {done:false,value:split[index++]};
      },
      async cancel(){cancelled++;},
      releaseLock(){releasedLock++;},
    }));
  good.render(pdfPath);
  await good.currentHandler()();
  assert.equal(good.opened.length,1);
  assert.equal(good.opened[0].type,'application/pdf');
  assert.deepEqual(new Uint8Array(await good.opened[0].arrayBuffer()),payload);
  assert.equal(cancelled,1);
  assert.equal(releasedLock,1);
});

test('a stalled guardian PDF attempt times out, offers manual retry, and ignores late headers',async()=>{
  const firstReply=delayed<ReturnType<typeof pdfReply>>();
  let issued=0;
  const f=browser(()=>++issued===1?firstReply.result:Promise.resolve(pdfReply(async()=>pdfBlob())));
  f.render(pdfPath);
  const slow=f.currentHandler()();
  assert.match(f.render(pdfPath),/Preparing PDF/);
  assert.equal(f.requests.length,1);
  f.expireAttempt();
  assert.equal(f.requests[0].signal?.aborted,true);
  assert.match(f.render(pdfPath),/The download timed out. Try again or print the report instead./);
  assert.doesNotMatch(f.render(pdfPath),/Preparing PDF/);
  assert.equal(f.requests.length,1,'there must be no automatic retry');
  const manual=f.currentHandler()();
  firstReply.finish(pdfReply(async()=>pdfBlob()));
  await Promise.all([slow,manual]);
  assert.deepEqual(f.requests.map(({path})=>path),[pdfPath,pdfPath]);
  assert.deepEqual(f.fired,[['blob:fixture-1',pdfContract.REPORT_PDF_NAME]]);
  assert.deepEqual(f.changes.map(({state})=>state),['pending','error','pending','started']);
  assert.equal(f.deadlines.size,0);
});

test('an attempt deadline guards a stalled body read and is cleared when leaving the report',async()=>{
  const body=delayed<Blob>(),entered=delayed<true>();
  const f=browser(async()=>pdfReply(()=>{entered.finish(true);return body.result;}));
  f.render(pdfPath);
  const pending=f.currentHandler()();
  await entered.result;
  f.expireAttempt();
  body.finish(pdfBlob());
  await pending;
  assert.equal(f.requests[0].signal?.aborted,true);
  assert.deepEqual(f.opened,[]);
  assert.deepEqual(f.changes.map(({state})=>state),['pending','error']);
  f.render(pdfPath);
  const detached=f.currentHandler()();
  f.unmount();
  await detached;
  assert.equal(f.deadlines.size,0);
  assert.equal(f.requests[1].signal?.aborted,true);
  assert.deepEqual(f.changes.map(({state})=>state),['pending','error','pending']);
});


test('an in-progress guardian download remains in the keyboard tab order while refusing repeat activation',async()=>{
  const headers=delayed<ReturnType<typeof pdfReply>>();
  const f=browser(()=>headers.result);
  const firstButton=f.render(pdfPath).match(/<button[^>]*>/)?.[0]??'';
  assert.doesNotMatch(firstButton,/disabled|tabindex/i);
  const attempt=f.currentHandler()();
  const pending=f.render(pdfPath),button=pending.match(/<button[^>]*>/)?.[0]??'';
  assert.match(pending,/Preparing PDF…/);
  assert.match(button,/ aria-disabled="true"/);
  assert.doesNotMatch(button,/ disabled=| tabindex="-1"/i);
  await f.currentHandler()();
  assert.equal(f.requests.length,1,'pending activation must not start a second fetch');
  f.expireAttempt();
  await f.currentHandler()();
  assert.equal(f.requests.length,1,'the pending rendered control remains inert until shown as available');
  const failed=f.render(pdfPath);
  assert.match(failed,/role="alert"[^>]*>The download timed out/);
  assert.doesNotMatch(failed.match(/<button[^>]*>/)?.[0]??'',/disabled|tabindex/i);
  headers.finish(pdfReply(async()=>pdfBlob()));
  await attempt;
  assert.equal(f.fired.length,0,'expired bytes must not trigger a download');
  assert.equal(f.requests.length,1,'there is no automatic retry');
});

test('the unhydrated guardian download control remains natively disabled',()=>{
  const f=browser(async()=>pdfReply(async()=>pdfBlob()),false,false);
  assert.match(f.render(pdfPath),/<button[^>]* disabled=""/);
  assert.deepEqual(f.requests,[]);
});

for(const status of [401,404]) test(`late ${status} from an earlier child does not conceal or disable the current report`,async()=>{
  const late=delayed<ReturnType<typeof pdfReply>>();
  const f=browser(async()=>late.result);
  const oldPath=pdfPath.replace('mode=student','mode=children&child='+id);
  const nextPath=oldPath.replace('child='+id,'child=12f96c77-4e5e-4284-9c34-000000000002');
  f.render(oldPath,undefined,true);
  const pending=f.currentHandler()();
  assert.match(f.render(nextPath,undefined,true),/Synthetic verified report/);
  assert.equal(f.requests[0].signal?.aborted,true);
  late.finish({...pdfReply(async()=>assert.fail('late denial has no body')),status});
  await pending;
  const active=f.render(nextPath,undefined,true);
  assert.match(active,/Synthetic verified report/);
  assert.match(active,/Print report card/);
  assert.doesNotMatch(active,/no longer available|Sign in again|aria-disabled/);
  assert.equal(f.requests.length,1);
});

test('the active exact report stops exposing printable content after a definitive 401',async()=>{
  const reportListUrl='/workspace/'+id+'/my-report-cards?mode=children&child='+id+'&after='+id;
  const exactPath=pdfPath.replace('mode=student','mode=children&child='+id);
  const f=browser(async()=>({...pdfReply(async()=>assert.fail('session denial must not read any document body')),status:401}));
  assert.match(f.render(exactPath,reportListUrl,true),/Synthetic verified report/);
  const queued=f.currentHandler();
  await queued();
  const denied=f.render(exactPath,reportListUrl,true);
  assert.match(denied,/Sign in again to check access to this report/);
  assert.doesNotMatch(denied,/Synthetic verified report|Print report card|PDF download started/);
  assert.match(denied,/<button[^>]*aria-disabled="true"/);
  assert.ok(denied.includes('href="'+reportListUrl.replaceAll('&','&amp;')+'">Check the released reports list'));
  await queued();
  await f.currentHandler()();
  assert.deepEqual(f.requests.map(request=>request.path),[exactPath]);
  assert.deepEqual(f.fired,[]);
  assert.equal(f.opened.length,0);
});

test('a definite stale report stops repeat download and opens the exact released list without reading a body',async()=>{
  const reportListUrl='/workspace/'+id+'/my-report-cards?mode=children&after='+id;
  const failure=(status:number)=>({...pdfReply(async()=>assert.fail('this status must not read any document body')),status});
  let status=404;
  const f=browser(async()=>failure(status));
  assert.match(f.render(pdfPath,reportListUrl,true),/Synthetic verified report/);
  const queued=f.currentHandler();
  await queued();
  await queued();
  assert.equal(f.requests.length,1,'a queued old activation for the definite stale result must not retry');
  const stale=f.render(pdfPath,reportListUrl,true);
  assert.doesNotMatch(stale,/Synthetic verified report|Print report card/);
  assert.match(stale, /That released report is no longer available/);
  assert.match(stale,/<button[^>]*aria-disabled="true"/);
  assert.doesNotMatch(stale.match(/<button[^>]*>/)?.[0]??'',/ disabled=|tabindex="-1"/i);
  assert.ok(stale.includes('href="'+reportListUrl.replaceAll('&','&amp;')+'">Check the released reports list'));
  await f.currentHandler()();
  assert.equal(f.requests.length,1);
  assert.deepEqual(f.fired,[]);
  assert.equal(f.opened.length,0);

  for(const transient of [403,503]){
    status=transient;
    const retry=browser(async()=>failure(status));
    retry.render(pdfPath,reportListUrl,true);
    await retry.currentHandler()();
    const retryMarkup=retry.render(pdfPath,reportListUrl,true);
    assert.match(retryMarkup,/Synthetic verified report/);
    assert.match(retryMarkup,/Print report card/);
    assert.doesNotMatch(retryMarkup,/Check the released reports list|aria-disabled="true"/);
    await retry.currentHandler()();
    assert.equal(retry.requests.length,2);
  }

  status=503;
  const changed=f.render(newerPath,reportListUrl);
  assert.doesNotMatch(changed,/Check the released reports list|aria-disabled="true"/);
  await f.currentHandler()();
  assert.deepEqual(f.requests.map(({path})=>path),[pdfPath,newerPath]);
  assert.deepEqual(f.fired,[]);
});

test('a revoked linked child cannot replace another child’s pending exact PDF receipt',async()=>{
  const childA='c15c8e47-6c85-497e-ae3e-709117030a71';
  const childB='98c13995-d09f-456e-b8fb-e683319c317a';
  const cardA='a2f5bf0b-e242-4fbf-9827-eba75dfdb7fe';
  const cardB='bb98e4aa-a417-4477-8d45-d52c53a76c73';
  const childList=(child:string)=>'/workspace/'+id+'/my-report-cards?mode=children&child='+child;
  const childPdf=(child:string,report:string)=>'/workspace/'+id+'/my-report-cards/pdf?'+
    new URLSearchParams({mode:'children',child,report,version:'1'});
  const a=childPdf(childA,cardA), b=childPdf(childB,cardB);
  const denied=delayed<ReturnType<typeof pdfReply>>();
  const authorized=delayed<ReturnType<typeof pdfReply>>();
  let fetches=0, deniedBodyReads=0;
  const f=browser(()=>++fetches===1?denied.result:authorized.result);
  f.render(a,childList(childA));
  const pendingA=f.currentHandler()();
  f.render(b,childList(childB));
  const pendingB=f.currentHandler()();

  denied.finish({...pdfReply(async()=>{deniedBodyReads++;return pdfBlob();}),status:404});
  await pendingA;
  assert.deepEqual(f.requests.map(request=>[request.path,request.signal?.aborted]),[[a,true],[b,false]]);
  assert.equal(deniedBodyReads,0);
  const pending=f.render(b,childList(childB));
  assert.match(pending,/Preparing PDF/);
  assert.doesNotMatch(pending,/check the released reports list|That released report is no longer available|PDF download started/i);
  assert.equal(f.opened.length,0);
  assert.equal(f.deadlines.size,1);
  await f.currentHandler()();
  assert.equal(fetches,2);

  authorized.finish(pdfReply(async()=>pdfBlob()));
  await pendingB;
  assert.deepEqual(f.fired,[['blob:fixture-1',pdfContract.REPORT_PDF_NAME]]);
  assert.deepEqual(f.changes.map(change=>[change.url,change.state]),[[a,'pending'],[b,'pending'],[b,'started']]);
  assert.equal(f.deadlines.size,0);
});
