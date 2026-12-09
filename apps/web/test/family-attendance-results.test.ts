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

const web=fileURLToPath(new URL('../',import.meta.url)), external=createRequire(import.meta.url);
const id=(n:number)=>'3ea0df86-4970-42d8-8ddb-'+String(n).padStart(12,'0');
const school=id(1), child=id(2), other=id(12), actor='synthetic-family';
const childName='Synthetic child',otherName='Other linked child';
const selection={mode:'children',child,from:'2025-09-01',to:'2025-09-30'};
const cursor='2025-09-05~'+id(3);
const next={...selection,after:cursor};
const scope='/api/v1/schools/'+school+'/my-attendance/children/'+child;
const linkedScope='/api/v1/schools/'+school+'/my-children';
const pagePath='/workspace/'+school+'/my-attendance';
const noAccess=new Error('Synthetic not-found'), signIn=new Error('Synthetic sign-in');
const historic={cursor:'2025-09-04~'+id(4),date:'2025-09-04',status:'PRESENT',classLabel:'Grade 4',section:'A',yearLabel:'2025–26'};
type Query=Record<string,string|string[]|undefined>;

function attendanceHistory() {
  type Listener=(event:Pick<PageTransitionEvent,'persisted'>)=>void;
  const listeners=new Map<string,Listener>(), effects:(()=>void|(()=>void))[]=[];
  const styles=new Map<string,[string,string]>();
  const content={hidden:false,inert:false,style:{setProperty:(name:string,value:string,priority:string)=>styles.set(name,[value,priority])}};
  const status={hidden:true};
  let reloads=0;
  const concealed=()=>{
    assert.equal(content.hidden,true);
    assert.equal(content.inert,true);
    assert.equal(status.hidden,false);
    assert.deepEqual(styles.get('display'),['none','important']);
  };
  return {content,status,effects,listeners,concealed,reloads:()=>reloads,
    event:(name:string,persisted:boolean)=>listeners.get(name)?.({persisted}),
    doc:{getElementById:(name:string)=>name==='content'?content:name==='checking-current-attendance-access'?status:null},
    win:{addEventListener:(name:string,fn:Listener)=>{assert.equal(listeners.has(name),false);listeners.set(name,fn);},
      removeEventListener:(name:string,fn:Listener)=>{if(listeners.get(name)===fn)listeners.delete(name);},
      location:{reload:()=>{concealed();reloads++;}}},
  };
}

function fixture({status=200,rows=[historic] as unknown[],linked=true,own=false,history}: {
  status?:number|Error|Response;rows?:unknown[];linked?:boolean;own?:boolean;history?:ReturnType<typeof attendanceHistory>;
}={}){
  const calls:string[]=[],linkedReads:Record<string,string>[]=[];
  let resultStatus=status,hasLinks=linked;
  const g=new Map<string,Record<string,unknown>>();
  const fetchFixture:typeof fetch=async(input,init)=>{
    assert.ok(input instanceof URL);assert.equal(input.origin,'http://127.0.0.1:8080');
    assert.equal(init?.cache,'no-store');assert.equal(init?.method,'GET');
    assert.equal(new Headers(init?.headers).get('Authorization'),'Bearer '+actor);
    if(input.pathname===linkedScope){
      const options=Object.fromEntries(input.searchParams);
      linkedReads.push(options);
      const rows=hasLinks?[{studentId:child,displayName:childName},{studentId:other,displayName:otherName}]:[];
      return Response.json(rows.filter(({studentId})=>!options.after||studentId>options.after).slice(0,Number(options.limit)));
    }
    calls.push(input.pathname+input.search);
    if(input.pathname==='/api/v1/me/schools')return Response.json([{id:school,slug:'synthetic-school',displayName:'Synthetic school',permissions:[]}]);
    assert.ok([scope,scope.replace(child,other),'/api/v1/schools/'+school+'/my-attendance'].includes(input.pathname));
    if(resultStatus instanceof Error)throw resultStatus;
    if(resultStatus instanceof Response)return resultStatus;
    const exactOwn = input.pathname === '/api/v1/schools/' + school + '/my-attendance' &&
      input.searchParams.get('limit') === '1';
    return resultStatus === 200
      ? Response.json(rows, exactOwn ? {headers:{'Cache-Control':'no-store'}} : undefined)
      : new Response(null,{status:resultStatus});
  };
  function load(file:string):Record<string,unknown>{
    const prior=g.get(file);if(prior)return prior;
    const compiled=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,esModuleInterop:true,ignoreDeprecations:'6.0'}});
    assert.deepEqual(compiled.diagnostics,[]);
    const mod={exports:{}};g.set(file,mod.exports);
    const importer=(name:string):unknown=>{
      if(name==='server-only')return {};
      if(name==='next/navigation')return {notFound:()=>{throw noAccess;},redirect:(value:string)=>{assert.equal(value,'/workspace');throw signIn;}};
      if(name==='next/link')return ({children,href,className}:{children?:ReactNode;href:string;className?:string})=>createElement('a',{href,className},children);
      if(name.endsWith('.module.css'))return {form:'form',panel:'panel',results:'results',table:'table'};
      if(name==='react'&&history&&file.endsWith('/my-attendance/history-guard.tsx'))
        return {...external(name),useLayoutEffect:(effect:()=>void|(()=>void))=>history.effects.push(effect)};
      if(!name.startsWith('.'))return external(name);
      const path=resolve(dirname(file),name);
      if(path===resolve(web,'lib/auth'))return {sessionToken:async()=>actor};
      if(path===resolve(web,'lib/student-homework-api'))return {ownStudent:async()=>{
        if(!own)throw Error('Guardian path must not query self records');
        return {displayName:'Own student profile'};
      }};
      if(path===resolve(web,'app/workspace/[schoolId]/my-report-cards/print-controls'))return {RevalidatePrivatePage:()=>null};
      return load([path,path+'.ts',path+'.tsx'].find(existsSync)??path);
    };
    compileFunction(compiled.outputText,['require','module','exports','fetch','process','window','document'],{filename:file})(
      importer,mod,mod.exports,fetchFixture,{env:{EDUVERSE_API_ORIGIN:'http://127.0.0.1:8080'}},history?.win,history?.doc);
    return mod.exports;
  }
  const screen=load(resolve(web,'app/workspace/[schoolId]/my-attendance/page.tsx')) as {
    default:(props:{params:Promise<{schoolId:string}>;searchParams:Promise<Query>})=>Promise<ReactNode>;
  };
  return {calls,linkedReads,restore:()=>{resultStatus=200;},unlink:()=>{hasLinks=false;},async render(query:Query=selection,schoolId=school){
    return renderToStaticMarkup(await screen.default({params:Promise.resolve({schoolId}),searchParams:Promise.resolve(query)}));
  },async renderOwnPoint(){
    const point=load(resolve(web,'app/workspace/[schoolId]/my-attendance/[date]/[year]/page.tsx')) as {
      default:(props:{params:Promise<{schoolId:string;date:string;year:string}>})=>Promise<ReactNode>;
    };
    return renderToStaticMarkup(await point.default({params:Promise.resolve({schoolId:school,date:historic.date,year:id(4)})}));
  }};
}

const neutralAttendanceStatus=/<p id="checking-current-attendance-access"[^>]*role="status" hidden="">Checking current attendance access…<\/p>\s*<main id="content"/;

test('selected family attendance conceals the current private main before a retained snapshot, then rechecks once',async()=>{
  const history=attendanceHistory(), f=fixture({history});
  const html=await f.render();
  assert.match(html,neutralAttendanceStatus);
  assert.match(html,/<td>2025–26<\/td><td><a[^>]*aria-label="Check recorded attendance for Synthetic child,/);
  assert.match(html,/<td>Present<\/td>/);
  assert.equal(history.effects.length,1);
  const cleanup=history.effects[0]!();
  const before=[...f.calls];
  history.event('pagehide',false);history.event('pageshow',false);
  assert.equal(history.content.inert,false);assert.equal(history.content.hidden,false);
  assert.equal(history.status.hidden,true);assert.equal(history.reloads(),0);
  history.event('pagehide',true);
  history.concealed();assert.equal(history.reloads(),0);
  history.event('pageshow',true);history.event('pageshow',true);
  history.concealed();assert.equal(history.reloads(),1);
  assert.deepEqual(f.calls,before,'the guard must not add a background family read');
  assert.equal(typeof cleanup,'function');cleanup?.();assert.equal(history.listeners.size,0);
  const deniedHistory=attendanceHistory(), denied=fixture({linked:false,history:deniedHistory});
  await assert.rejects(denied.render(),noAccess);
  assert.equal(deniedHistory.effects.length,0);
});

test('exact own attendance suppresses a retained page even when its save event was not observed',async()=>{
  const history=attendanceHistory(), f=fixture({own:true,history});
  const html=await f.renderOwnPoint();
  assert.match(html,neutralAttendanceStatus);
  assert.match(html,/Your current recorded mark/);
  assert.match(html,/<dd>Present<\/dd>/);
  assert.equal(history.effects.length,1);
  const cleanup=history.effects[0]!();
  const before=[...f.calls];
  history.event('pageshow',false);
  assert.equal(history.content.hidden,false);assert.equal(history.reloads(),0);
  history.event('pageshow',true);history.event('pageshow',true);
  history.concealed();assert.equal(history.reloads(),1);
  assert.deepEqual(f.calls,before,'the only refresh is a reload of the exact accepted URL');
  assert.equal(typeof cleanup,'function');cleanup?.();assert.equal(history.listeners.size,0);
  const deniedHistory=attendanceHistory(), denied=fixture({status:404,own:true,history:deniedHistory});
  await assert.rejects(denied.renderOwnPoint(),noAccess);
  assert.equal(deniedHistory.effects.length,0);
});

test('a cached exact own attendance envelope never renders a matching prior mark; the same exact retry displays fresh data',async()=>{
  const path='/api/v1/schools/'+school+'/my-attendance';
  const exact=path+'?'+new URLSearchParams({from:historic.date,to:historic.date,limit:'1',after:historic.date+'~'+id(5)});
  const retry=pagePath+'/'+historic.date+'/'+id(4);
  const reads=['/api/v1/me/schools',exact];
  for (const cache of [undefined, 'private, max-age=120', 'no-store="stale"', 'extension="one, no-store, two"']) {
    const stale=Response.json([{...historic,status:'ABSENT',classLabel:'Synthetic stale class'}],
      cache===undefined ? undefined : {headers:{'Cache-Control':cache}});
    const f=fixture({own:true,status:stale});
    const html=await f.renderOwnPoint();
    assert.match(html,/Attendance mark unavailable/);
    assert.doesNotMatch(html,/Your current recorded mark|<dd>Absent<\/dd>|Synthetic stale class/);
    assert.ok(html.includes('href="'+retry+'">Check again</a>'));
    assert.deepEqual(f.calls,reads);
    assert.equal(stale.bodyUsed,true,'the unverified body is discarded');
    f.restore();
    const fresh=await f.renderOwnPoint();
    assert.match(fresh,/<dd>Present<\/dd>/);
    assert.doesNotMatch(fresh,/Attendance mark unavailable|Synthetic stale class/);
    assert.deepEqual(f.calls,[...reads,...reads]);
  }
  const range=fixture({own:true,status:Response.json([historic],{headers:{'Cache-Control':'private, max-age=120'}})});
  assert.match(await range.render({mode:'student',from:historic.date,to:historic.date}),/<td>Present<\/td>/);
  assert.deepEqual(range.calls,['/api/v1/me/schools',path+'?'+new URLSearchParams({from:historic.date,to:historic.date,limit:'25'})]);
});

test('typed attendance service 5xx preserves the exact linked-child date selection, without false empty history or automatic retries',async()=>{
  const f=fixture({status:503});
  const html=await f.render(next);
  assert.match(html,/role="status"[^>]*>Recorded attendance for these dates could not be loaded right now/);
  assert.match(html,/name="child" value="/);
  assert.match(html,/value="2025-09-01"/);assert.match(html,/value="2025-09-30"/);
  assert.match(html,/Choose another linked child/);
  assert.doesNotMatch(html,/No attendance marks|No more attendance marks|Recorded attendance table|First page/);
  assert.deepEqual(f.calls,['/api/v1/me/schools',scope+'?'+new URLSearchParams({from:selection.from,to:selection.to,limit:'25',after:cursor})]);
});

test('later empty pages do not claim the entire range is empty and keep the exact first-page link',async()=>{
  const f=fixture({rows:[]});
  const first=await f.render();
  assert.match(first,/No attendance marks are recorded for this range/);
  assert.doesNotMatch(first,/No more attendance marks|First page/);
  const more=await f.render(next);
  assert.match(more,/No more attendance marks on this page/);
  assert.doesNotMatch(more,/No attendance marks are recorded for this range/);
  assert.ok(more.includes('href="'+pagePath+'?mode=children&amp;child='+child+'&amp;from=2025-09-01&amp;to=2025-09-30"'));
});

test('matching authorized rows and existing disabled attendance remain independent states',async()=>{
  const html=await fixture().render(next);
  assert.match(html,/Recorded attendance table/);
  assert.match(html,/Grade 4/);
  assert.match(html,/2025-09-04/);
  const off=await fixture({status:403}).render();
  assert.match(off,/Attendance is not available for this workspace/);
  assert.doesNotMatch(off,/No attendance marks|could not be loaded/);
});

test('revoked child, wrong school, auth, other rejections and malformed history never downgrade to partial success',async()=>{
  const unlinked=fixture({linked:false});
  await assert.rejects(unlinked.render(),(error)=>error===noAccess);
  assert.deepEqual(unlinked.calls,['/api/v1/me/schools']);
  const wrong=fixture();
  await assert.rejects(wrong.render(selection,id(99)),(error)=>error===noAccess);
  assert.deepEqual(wrong.calls,['/api/v1/me/schools']);
  for(const status of [401,404,429]){
    await assert.rejects(fixture({status}).render(),
      (error)=>status===401?error===signIn:status===404?error===noAccess:(error as {status?:number}).status===status);
  }
  const abort=new DOMException('Private synthetic cancellation','AbortError');
  await assert.rejects(fixture({status:abort}).render(),(error)=>error===abort);
  await assert.rejects(fixture({rows:[{...historic,status:'UNKNOWN'}]}).render(),{name:'ZodError'});
});


test('attendance date form and exact results identify only the selected linked learner',async()=>{
  for(const [selected,name,notSelected] of [[child,childName,otherName],[other,otherName,childName]]){
    const f=fixture();
    const withoutDates=await f.render({mode:'children',child:selected});
    assert.match(withoutDates,new RegExp('id="family-attendance-date-owner">Linked child: <strong>'+name+'</strong>'));
    assert.match(withoutDates,/aria-describedby="family-attendance-date-owner"/);
    assert.doesNotMatch(withoutDates,new RegExp(notSelected+'|family-attendance-result-owner'));
    assert.deepEqual(f.calls,['/api/v1/me/schools']);
    const withDates=await f.render({...selection,child:selected});
    assert.match(withDates,new RegExp('id="family-attendance-result-owner">Linked child: <strong>'+name+'</strong>'));
    assert.match(withDates,/aria-label="Recorded attendance table" aria-describedby="family-attendance-result-owner"/);
    assert.doesNotMatch(withDates,new RegExp(notSelected));
    assert.deepEqual(f.calls.slice(1),['/api/v1/me/schools',scope.replace(child,selected)+'?'+new URLSearchParams({
      from:selection.from,to:selection.to,limit:'25',
    })]);
  }
  const availableEmpty=await fixture({rows:[]}).render();
  assert.match(availableEmpty,/family-attendance-result-owner">Linked child: <strong>Synthetic child/);
  assert.match(availableEmpty,/No attendance marks are recorded for this range/);
  const own=await fixture({own:true}).render({mode:'student',from:selection.from,to:selection.to});
  assert.match(own,/family-attendance-result-owner">Your own attendance/);
  assert.doesNotMatch(own,/Linked child:|Own student profile/);
});

test('a past chooser name is not repeated on an unavailable exact attendance read and retry parameters remain',async()=>{
  for(const status of [403,503]){
    const html=await fixture({status}).render({...next,child:other,childAfter:id(10)});
    assert.doesNotMatch(html,/family-attendance-date-owner|family-attendance-result-owner|Linked child:|Other linked child|Synthetic child/);
    assert.match(html,new RegExp('name="child" value="'+other+'"'));
    assert.match(html,new RegExp('name="childAfter" value="'+id(10)+'"'));
    assert.match(html,/name="from"[^>]*value="2025-09-01"/);
  }
});


for(const [reason,status] of [
  ['HTTP 503',503],['DOM TimeoutError',new DOMException('Private synthetic attendance deadline','TimeoutError')],
] as const) test('exact later linked-child attendance retry ('+reason+') keeps both validated cursors and reauthorizes on click',async()=>{
  const f=fixture({status}),childAfter=id(10),queried={...next,child:other,childAfter};
  const html=await f.render(queried);
  assert.doesNotMatch(html,/Synthetic child|Other linked child|Grade 4|No attendance marks|Recorded attendance table|Private synthetic attendance deadline/);
  const anchor=html.match(/<a [^>]*href="([^"]+)"[^>]*>Retry this attendance page<[/]a>/)?.[1];
  assert.ok(anchor,'temporary results need a same-page retry link');
  const retry=new URL(anchor.replaceAll('&amp;','&'),'http://127.0.0.1:8080');
  assert.equal(retry.pathname,pagePath);
  assert.deepEqual(Object.fromEntries(retry.searchParams),queried);
  assert.deepEqual(f.linkedReads,[{limit:'25',after:childAfter}]);
  const request=scope.replace(child,other)+'?'+new URLSearchParams({from:selection.from,to:selection.to,limit:'25',after:cursor});
  assert.deepEqual(f.calls,['/api/v1/me/schools',request]);
  f.restore();
  const restored=await f.render(Object.fromEntries(retry.searchParams));
  assert.match(restored,/Recorded attendance table/);
  assert.match(restored,/Other linked child/);
  assert.doesNotMatch(restored,/Synthetic child|Retry this attendance page/);
  assert.deepEqual(f.linkedReads,[{limit:'25',after:childAfter},{limit:'25',after:childAfter}]);
  assert.deepEqual(f.calls,['/api/v1/me/schools',request,'/api/v1/me/schools',request]);
  f.unlink();
  await assert.rejects(f.render(Object.fromEntries(retry.searchParams)),noAccess);
  assert.deepEqual(f.linkedReads.at(-1),{limit:'25',after:childAfter});
  assert.equal(f.calls.length,5,'revoked link must stop before the exact attendance request');
  assert.equal(f.calls.at(-1),'/api/v1/me/schools');
});

test('disabled attendance, a missing scoped child and invalid result cursor cannot produce a retry link',async()=>{
  const childAfter=id(10),denied=fixture({status:403});
  assert.doesNotMatch(await denied.render({...next,child:other,childAfter}),/Retry this attendance page|Other linked child/);
  const wrong=fixture({status:503});
  await assert.rejects(wrong.render({...next,childAfter}),noAccess);
  assert.deepEqual(wrong.linkedReads,[{limit:'25',after:childAfter}]);
  assert.deepEqual(wrong.calls,['/api/v1/me/schools']);
  const invalid=fixture({status:503});
  assert.doesNotMatch(await invalid.render({...next,after:'malformed',child:other,childAfter}),
    /Retry this attendance page|Recorded attendance table/);
  assert.deepEqual(invalid.calls,['/api/v1/me/schools']);
});

test('invalid history bookmark can restart its verified linked child and exact valid dates without an attendance read', async () => {
  const childAfter = id(10), exact = { ...selection, child: other, childAfter };
  const f = fixture();
  const badCursors = ['bad-bookmark', '2025-10-01~' + id(3), [cursor, cursor]];
  for (const after of badCursors) {
    const markup = await f.render({ ...exact, after });
    assert.match(markup, /This attendance page bookmark is no longer usable/);
    assert.doesNotMatch(markup, /Choose valid dates in order|No attendance marks|Recorded attendance table|bad-bookmark/);
    const link = markup.match(/<a [^>]*href="([^"]+)"[^>]*>Start at the first attendance page<[/]a>/)?.[1];
    assert.ok(link);
    const target = new URL(link.replaceAll('&amp;', '&'), 'https://fixture.example.test');
    assert.equal(target.pathname, pagePath);
    assert.deepEqual(Object.fromEntries(target.searchParams), exact);
    assert.deepEqual(f.calls.splice(0), ['/api/v1/me/schools']);
    assert.deepEqual(f.linkedReads.splice(0), [{ limit: '25', after: childAfter }]);

    const reopened = await f.render(Object.fromEntries(target.searchParams));
    assert.match(reopened, /Recorded attendance table/);
    assert.match(reopened, /Other linked child/);
    assert.doesNotMatch(reopened, /Synthetic child|Start at the first attendance page/);
    assert.deepEqual(f.calls.splice(0), ['/api/v1/me/schools', scope.replace(child, other) + '?' + new URLSearchParams({
      from: exact.from, to: exact.to, limit: '25',
    })]);
    assert.deepEqual(f.linkedReads.splice(0), [{ limit: '25', after: childAfter }]);
  }
  const invalidDates = await f.render({ ...exact, from: '2025-09-31', after: 'bad-bookmark' });
  assert.match(invalidDates, /Choose valid dates in order/);
  assert.doesNotMatch(invalidDates, /Start at the first attendance page/);
  assert.deepEqual(f.calls.splice(0), ['/api/v1/me/schools']);
  f.unlink();
  await assert.rejects(f.render({ ...exact, after: 'bad-bookmark' }), noAccess);
  assert.deepEqual(f.calls.splice(0), ['/api/v1/me/schools']);
});

test('a verified guardian can explicitly compare the same dates for another linked child without carrying the first child’s result cursor', async () => {
  const f = fixture(), childAfter = id(1);
  const dates = { from: selection.from, to: selection.to };
  const selected = await f.render({ ...next, childAfter });
  const href = selected.match(/href="([^"]+)">Choose another linked child for these dates<[/]a>/)?.[1];
  assert.ok(href, 'the selected result can open a child chooser keeping only its school dates');
  const compare = new URL(href.replaceAll('&amp;', '&'), 'https://fixture.example.test');
  assert.equal(compare.pathname, pagePath);
  assert.deepEqual(Object.fromEntries(compare.searchParams), { mode: 'children', childAfter, ...dates });
  assert.deepEqual(f.calls.splice(0), ['/api/v1/me/schools', scope+'?'+new URLSearchParams({...dates,limit:'25',after:cursor})]);

  const picker = await f.render(Object.fromEntries(compare.searchParams));
  assert.match(picker, /Choose a linked child/);
  assert.match(picker, /2025-09-01.*2025-09-30/);
  assert.doesNotMatch(picker, /Recorded attendance table|Grade 4|No attendance marks/);
  assert.deepEqual(f.calls.splice(0), ['/api/v1/me/schools']);
  const another = picker.match(/href="([^"]+)"[^>]*>View attendance<[/]a>/g)!
    .map(link => link.match(/href="([^"]+)"/)![1]!.replaceAll('&amp;', '&'))
    .map(link => new URL(link, 'https://fixture.example.test'))
    .find(link => link.searchParams.get('child') === other);
  assert.ok(another);
  assert.deepEqual(Object.fromEntries(another.searchParams), { mode: 'children', child: other, childAfter, ...dates });
  const opened = Object.fromEntries(another.searchParams);
  const sibling = await f.render(opened);
  assert.match(sibling, /Other linked child/);
  assert.doesNotMatch(sibling, /Synthetic child/);
  assert.deepEqual(f.calls.splice(0), ['/api/v1/me/schools', scope.replace(child,other)+'?'+new URLSearchParams({...dates,limit:'25'})]);
  assert.deepEqual(f.linkedReads, Array.from({length:3},()=>({limit:'25',after:childAfter})));
  f.unlink();
  await assert.rejects(f.render(opened),noAccess);
  assert.deepEqual(f.calls.splice(0), ['/api/v1/me/schools']);

  for (const invalid of [{mode:'children',childAfter,...dates,after:cursor},
    {mode:'children',childAfter,from:[dates.from, dates.from],to:dates.to},
    {mode:'children',childAfter,from:'2025-09-31',to:dates.to},dates]) {
    const refused=fixture();
    await assert.rejects(refused.render(invalid),noAccess);
    assert.deepEqual(refused.calls,['/api/v1/me/schools']);
    assert.deepEqual(refused.linkedReads,[]);
  }
  for(const status of [403,503])
    assert.doesNotMatch(await fixture({status}).render({...next,childAfter}),/Choose another linked child for these dates/);
});

test('verified linked-child attendance can open only that child’s released reports without eager reads', async () => {
  const childAfter = id(10);
  const f = fixture();
  const html = await f.render({ ...next, child: other, childAfter });
  const anchor = html.match(/<a\b[^>]*>View released report cards for this linked child<[/]a>/)?.[0];
  assert.ok(anchor);
  assert.match(anchor, /\breferrerpolicy="no-referrer"/i);
  const href = anchor.match(/\bhref="([^"]+)"/)?.[1];
  assert.ok(href);
  const target = new URL(href.replaceAll('&amp;', '&'), 'https://fixture.example.test');
  assert.equal(target.pathname, '/workspace/' + school + '/my-report-cards');
  assert.deepEqual(Object.fromEntries(target.searchParams), { mode: 'children', child: other, childAfter });
  assert.deepEqual(f.linkedReads, [{ limit: '25', after: childAfter }]);
  assert.deepEqual(f.calls, ['/api/v1/me/schools', scope.replace(child,other) + '?' + new URLSearchParams({
    from: selection.from, to: selection.to, limit: '25', after: cursor,
  })]);

  const cta = /View released report cards for this linked child/;
  assert.match(await fixture({ rows: [] }).render(), cta);
  assert.doesNotMatch(await fixture().render({ mode: 'children', child }), cta);
  assert.doesNotMatch(await fixture({ own: true }).render({ ...selection, mode: 'student', child: undefined }), cta);
  for (const status of [403, 503, 206, new Response('[]', { headers: { 'Content-Range': 'items 0-0/2' } })])
    assert.doesNotMatch(await fixture({ status }).render(), cta);
  await assert.rejects(fixture({ linked: false }).render(), noAccess);
  await assert.rejects(fixture().render({ ...selection, child: id(99) }), noAccess);
});

test('a complete bounded attendance range summarizes recorded marks by exact stored status, not by unique day',async()=>{
  const rows=[
    {...historic,cursor:'2025-09-09~'+id(11),date:'2025-09-09',status:'ABSENT',yearLabel:'2025–26'},
    {...historic,cursor:'2025-09-09~'+id(10),date:'2025-09-09',status:'EXCUSED',yearLabel:'2024–25'},
    {...historic,cursor:'2025-09-08~'+id(9),date:'2025-09-08',status:'LATE'},
    {...historic,cursor:'2025-09-07~'+id(8),date:'2025-09-07',status:'PRESENT'},
    historic,
  ];
  const f=fixture({rows});
  const html=await f.render();
  const summary=html.match(/<section aria-labelledby="recorded-attendance-summary">(.*?)<[/]section>/)?.[1];
  assert.ok(summary,'the verified complete range has a recorded-mark count');
  assert.match(summary,/5 recorded marks/);
  for(const [status,count] of [['Present',2],['Absent',1],['Late',1],['Excused',1]]){
    assert.match(summary,new RegExp('<dt>'+status+'<[/]dt><dd>'+count+'<[/]dd>'));
  }
  assert.doesNotMatch(summary,/attendance rate|school days|percentage|%/i);
  assert.match(html,/Recorded attendance table/);
  assert.deepEqual(f.calls,['/api/v1/me/schools',scope+'?from=2025-09-01&to=2025-09-30&limit=25']);
});

test('an incomplete, non-first, denied or empty attendance page makes no range-wide count claim',async()=>{
  const many=Array.from({length:25},(_,n)=>{
    const date='2025-09-'+String(30-n).padStart(2,'0');
    return {...historic,cursor:date+'~'+id(20+n),date};
  });
  const examples=[
    [fixture({rows:many}),selection],
    [fixture(),next],
    [fixture({rows:[]}),selection],
    [fixture({status:503}),selection],
    [fixture({status:403}),selection],
    [fixture({status:Response.json([historic],{status:206})}),selection],
    [fixture({status:Response.json([historic],{headers:{'Content-Range':'bytes 0-150/300'}})}),selection],
  ] as const;
  for(const [f,query] of examples){
    assert.doesNotMatch(await f.render(query),/recorded-attendance-summary|recorded marks in this view/);
    assert.equal(f.calls.length,2);
  }
  assert.match(await fixture({rows:many}).render(),/>Next page<[/]a>/);
  await assert.rejects(fixture({linked:false}).render(),noAccess);
});

test('partial exact-day attendance never discloses rows or claims an empty day and offers the same signed read', async () => {
  const day = historic.date;
  const childAfter = id(1);
  for (const [owner, exactPath, own] of [
    [{ mode: 'children', child, childAfter }, scope, false],
    [{ mode: 'student' }, '/api/v1/schools/' + school + '/my-attendance', true],
  ] as const) {
    const query = { ...owner, from: day, to: day };
    const request = exactPath + '?' + new URLSearchParams({ from: day, to: day, limit: '25' });
    const href = new URLSearchParams();
    for (const [key, value] of Object.entries(query)) {
      if (typeof value === 'string') href.set(key, value);
    }
    const exactLink = pagePath + '?' + href.toString().replaceAll('&', '&amp;');
    for (const status of [
      Response.json([], { status: 206 }),
      Response.json([historic], { headers: { 'Content-Range': 'items 0-0/2' } }),
    ]) {
      const f = fixture({ status, own });
      const before = await f.render(query);
      assert.ok(before.includes('href="' + exactLink + '"'));
      assert.match(before, /Retry this attendance page/);
      assert.doesNotMatch(before, /Recorded attendance table|Grade 4|Synthetic child|No attendance marks|No more attendance marks|Check this mark|>Next page/);
      assert.deepEqual(f.calls, ['/api/v1/me/schools', request]);
      assert.deepEqual(f.linkedReads, own ? [] : [{ limit: '25', after: childAfter }]);

      f.restore();
      const after = await f.render(query);
      assert.match(after, /Recorded attendance table/);
      assert.match(after, /Grade 4/);
      assert.doesNotMatch(after, /Retry this attendance page/);
      assert.deepEqual(f.calls, ['/api/v1/me/schools', request, '/api/v1/me/schools', request]);
    }
  }
});

test('learner first attendance range with an interrupted successful response retries only the same dates',async()=>{
  const learnerRange={mode:'student',from:historic.date,to:historic.date};
  const requested='/api/v1/schools/'+school+'/my-attendance?'+new URLSearchParams({
    from:historic.date,to:historic.date,limit:'25',
  });
  const exactReads=['/api/v1/me/schools',requested];
  const expectedUrl=pagePath+'?'+new URLSearchParams(learnerRange);
  const body=(error:Error)=>new ReadableStream<Uint8Array>({
    start(controller){
      controller.enqueue(new TextEncoder().encode('[{"date":'));
      controller.error(error);
    },
  });
  const interrupted=new TypeError('terminated',{cause:{code:'UND_ERR_SOCKET',message:'Private attendance transport data'}});
  const f=fixture({own:true,status:new Response(body(interrupted),{
    headers:{'Content-Type':'application/json','Cache-Control':'no-store'},
  })});
  const html=await f.render(learnerRange);
  assert.match(html,/Recorded attendance for these dates could not be loaded right now/);
  assert.doesNotMatch(html,/Private attendance transport data|No attendance marks|Recorded attendance table|recorded-attendance-summary|Check this mark/);
  const href=html.match(/href="([^"]+)"[^>]*>Retry this attendance page<[/]a>/)?.[1]?.replaceAll('&amp;','&');
  assert.ok(href);
  assert.equal(href,expectedUrl);
  assert.deepEqual(f.calls,exactReads,'one membership and one date-range read; no hidden retry');
  assert.deepEqual(f.linkedReads,[],'the learner path never reads linked children');
  f.restore();
  const fresh=await f.render(Object.fromEntries(new URL(href,'https://fixture.example.test').searchParams));
  assert.match(fresh,/<td>Present<[/]td>/);
  assert.match(fresh,/Check this mark/);
  assert.doesNotMatch(fresh,/Retry this attendance page/);
  assert.deepEqual(f.calls,[...exactReads,...exactReads]);
  for(const other of [new TypeError('terminated',{cause:{code:'UND_ERR_OTHER'}}),new DOMException('Synthetic voluntary interruption','AbortError')]){
    const controlled=fixture({own:true,status:new Response(body(other))});
    await assert.rejects(controlled.render(learnerRange),e=>e===other);
    assert.deepEqual(controlled.calls,exactReads);
  }
});
