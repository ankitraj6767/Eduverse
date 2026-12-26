import assert from 'node:assert/strict';
import {createServer} from 'node:http';
import {existsSync,readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {dirname,resolve} from 'node:path';
import {fileURLToPath} from 'node:url';
import {compileFunction} from 'node:vm';
import {createElement,type ReactNode} from 'react';
import {renderToStaticMarkup} from 'react-dom/server';
import ts from 'typescript';
import test from 'node:test';
import {canReadRecordedPlacementHistory,readRecordedPlacementHistory,recordedPlacementHistoryApiPath,
  recordedPlacementHistoryPath,recordedPlacementRosterPath} from '../lib/recorded-placement-history.ts';
import {openPlacementProvenance} from '../lib/placement-provenance-ticket.ts';

const uuid=(n:number)=>'f1111000-0011-4111-8111-'+String(n).padStart(12,'0');
const school=uuid(1),student=uuid(2),from='exact.directory_5';
const row={yearId:uuid(11),yearLabel:'Academic year 2026',startsOn:'2026-04-01',endsOn:'2027-03-31',
  classId:uuid(22),classLabel:'Grade 5',section:'A'};
const earlier={...row,yearId:uuid(12),yearLabel:'Academic year 2025',startsOn:'2025-04-01',endsOn:'2026-03-31',classId:uuid(23)};

test('the staff action uses exactly the existing two native read grants and scoped navigation',()=>{
  assert.equal(canReadRecordedPlacementHistory(['students.read','academics.read']),true);
  for(const grants of [[],['students.read'],['academics.read'],['students.read','academics.manage']])
    assert.equal(canReadRecordedPlacementHistory(grants),false);
  assert.equal(recordedPlacementHistoryPath(school,student,from),'/workspace/'+school+'/students/'+student+'/placements?from='+from);
  assert.equal(recordedPlacementHistoryApiPath(school,student),'/api/v1/schools/'+school+'/students/'+student+'/placements');
  assert.equal(recordedPlacementRosterPath(school,row.yearId,row.classId),'/workspace/'+school+'/academics?year='+row.yearId+'&class='+row.classId);
  assert.throws(()=>recordedPlacementHistoryPath(school,student,'?from=https://test.invalid'));
  assert.throws(()=>recordedPlacementRosterPath(school,row.yearId,'other school'));
});

test('a genuine no-write HTTP fetch renders only the existing bounded placement fields',async()=>{
  const calls:string[]=[];
  const server=createServer((req,res)=>{
    calls.push(req.method+' '+req.url);
    res.writeHead(200,{'Content-Type':'Application/JSON; charset=utf-8'});
    res.end(JSON.stringify([{...row,unrelatedContact:'never projected'},earlier]));
  });
  try{
    await new Promise<void>(resolve=>server.listen(0,'127.0.0.1',resolve));
    const address=server.address();
    assert.ok(address&&typeof address==='object');
    const path=recordedPlacementHistoryApiPath(school,student);
    const wire=await fetch('http://127.0.0.1:'+address.port+path,{cache:'no-store'});
    assert.deepEqual(await readRecordedPlacementHistory(wire),{items:[row,earlier],mayHaveOlderRows:false});
    assert.deepEqual(calls,['GET '+path]);
  }finally{await new Promise<void>((resolve,reject)=>server.close(error=>error?reject(error):resolve()));}
});

test('partial, accepted, non-JSON, corrupt, overlong and inconsistent rows do not prove history or absence',async()=>{
  for(const wire of [
    Response.json([row],{status:206}),Response.json([],{status:202}),
    Response.json([row],{headers:{'Content-Range':''}}),
    Response.json([],{headers:{'Content-Type':'text/plain'}}),
    new Response('{"incomplete":',{headers:{'content-type':'application/json'}}),
    new Response(new Uint8Array([255]),{headers:{'content-type':'application/json'}}),
    new Response(' '.repeat(262_145)+'[]',{headers:{'content-type':'application/json'}}),
    Response.json([earlier,row]),Response.json([row,row]),
    Response.json([row,{...row,yearId:uuid(10)}]),Response.json([{...row,endsOn:'2026-02-31'}]),
    Response.json([{...row,startsOn:'2027-05-01'}]),
  ])assert.equal(await readRecordedPlacementHistory(wire),null);
});

test('only a complete zero-row result is empty; the list limit can never establish exhaustive history',async()=>{
  assert.deepEqual(await readRecordedPlacementHistory(Response.json([])),{items:[],mayHaveOlderRows:false});
  const rows=Array.from({length:101},(_,i)=>({...row,yearId:uuid(100+i)}));
  assert.deepEqual(await readRecordedPlacementHistory(Response.json(rows.slice(0,100))),{
    items:rows.slice(0,100),mayHaveOlderRows:true,
  });
  assert.equal(await readRecordedPlacementHistory(Response.json(rows)),null);
});

const home=fileURLToPath(new URL('../',import.meta.url)),external=createRequire(import.meta.url);
const memberNative='/api/v1/me/schools';
const studentNative='/api/v1/schools/'+school+'/students/'+student, placementsNative=studentNative+'/placements';
const reportsNative='/api/v1/schools/'+school+'/report-card-cohorts?limit=25';
const term=uuid(30),otherTerm=uuid(31);
const cohort=(termId:string,rowInfo:typeof row,termLabel:string)=>({
  cursor:termId+'~'+rowInfo.classId,yearId:rowInfo.yearId,yearLabel:rowInfo.yearLabel,termId,termLabel,
  classId:rowInfo.classId,classLabel:rowInfo.classLabel,section:rowInfo.section,
});
const currentContext='/api/v1/schools/'+school+'/academic-years/'+row.yearId+'/terms/'+term+'/students/'+student+'/report-card/context';
const combined=['academics.read','academics.manage','students.read','admissions.read','reports.cards.draft'];
const withProvenance=[...combined,'placement_provenance.read'];
const provenanceNative=(item:typeof row)=>'/api/v1/schools/'+school+'/academic-years/'+item.yearId+'/classes/'+item.classId+'/students/'+student+'/placement-provenance';
const provenanceBase='/workspace/'+school+'/academics/placement-provenance';
const reportBase='/workspace/'+school+'/report-cards';
const fakeOrigin='http://127.0.0.1:8080',denied=new Error('Synthetic not found');
const actor='synthetic-report-placement-actor',key=new Uint8Array(32).fill(17);
type Params={schoolId:string;studentId?:string};
type Render=(args:{params:Promise<Params>;searchParams:Promise<Record<string,string>>})=>Promise<ReactNode>;

function reportPlacementFixture({permissions=combined,actorToken=actor,rawRows=[row,earlier],status=200}={}){
  const calls:string[]=[],mutable={changedPlacement:false},modules=new Map<string,Record<string,unknown>>();
  const fixtureFetch:typeof fetch=async(url,options)=>{
    assert.ok(url instanceof URL);
    assert.equal(url.origin,fakeOrigin);
    assert.equal(options?.method,'GET');
    assert.equal(options?.cache,'no-store');
    assert.equal(options?.body,undefined);
    assert.equal(new Headers(options?.headers).get('Authorization'),'Bearer '+actorToken);
    const path=url.pathname+url.search;
    calls.push(path);
    if(path===memberNative)return Response.json([{id:school,slug:'synthetic-school',displayName:'Synthetic school',permissions}]);
    if(path===studentNative)return Response.json({id:student,displayName:'Synthetic learner',studentNumber:'BA-22',revision:2});
    if(path===placementsNative)return Response.json(mutable.changedPlacement?
      [{...row,classId:uuid(27)},earlier]:rawRows,{status,headers:{'Cache-Control':'no-store'}});
    if(path===reportsNative)return Response.json([cohort(term,row,'Matching report term'),cohort(otherTerm,earlier,'Other private term')]);
    const placement=[row,earlier].find(item=>provenanceNative(item)===path);
    if(placement)return Response.json({schoolToday:'2026-05-01',timezone:'Asia/Kolkata',
      academicYearStartsOn:placement.startsOn,academicYearEndsOn:placement.endsOn,
      placementRecordedAt:placement.startsOn+'T12:00:00+05:30',outgoingPromotionRecordedAt:null},
      {headers:{'Cache-Control':'no-store'}});
    assert.equal(path,currentContext);
    return Response.json({classId:row.classId,classLabel:row.classLabel,section:row.section,
      studentName:'Synthetic learner',termLabel:'Matching report term',startsOn:'2026-04-01',endsOn:'2026-07-31'});
  };
  function load(file:string):Record<string,unknown>{
    const entry=modules.get(file);if(entry)return entry;
    const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,
        esModuleInterop:true,ignoreDeprecations:'6.0'}});
    assert.deepEqual(diagnostics,[]);
    const mod={exports:{}};modules.set(file,mod.exports);
    compileFunction(outputText,['require','module','exports','fetch','process'],{filename:file})((name:string)=>{
      if(name==='server-only'||name.endsWith('.module.css'))return {};
      if(name==='next/navigation')return {notFound:()=>{throw denied;},redirect:()=>{throw denied;}};
      if(name==='next/link')return ({children,href,prefetch,...rest}:{children:ReactNode;href:string;prefetch?:boolean})=>
        createElement('a',{href,'data-prefetch':String(prefetch),...rest},children);
      if(!name.startsWith('.'))return external(name);
      const target=resolve(dirname(file),name);
      if(target===resolve(home,'lib/auth'))return {sessionToken:async()=>actorToken,key:()=>key};
      if(name.endsWith('/homework/frame'))return {HomeworkFrame:({children}:{children:ReactNode})=>createElement('main',null,children)};
      if(name.endsWith('/print-controls'))return {RevalidatePrivatePage:()=>null};
      return load([target,target+'.ts',target+'.tsx'].find(existsSync)??target);
    },mod,mod.exports,fixtureFetch,{env:{EDUVERSE_API_ORIGIN:fakeOrigin}});
    return mod.exports;
  }
  const history=load(resolve(home,'app/workspace/[schoolId]/students/[studentId]/placements/page.tsx')).default as Render;
  const report=load(resolve(home,'app/workspace/[schoolId]/report-cards/page.tsx')).default as Render;
  const provenance=load(resolve(home,'app/workspace/[schoolId]/academics/placement-provenance/page.tsx')).default as Render;
  const render=async(page:Render,args:Params,search:Record<string,string>)=>
    renderToStaticMarkup(await page({params:Promise.resolve(args),searchParams:Promise.resolve(search)}));
  return {calls,mutable,openHistory:()=>render(history,{schoolId:school,studentId:student},{from}),
    openReport:(href:URL)=>render(report,{schoolId:school},Object.fromEntries(href.searchParams)),
    openProvenance:(href:URL)=>render(provenance,{schoolId:school},Object.fromEntries(href.searchParams))};
}
function namedHref(html:string,label:string){
  const link=[...html.matchAll(/<a ([^>]+)>/g)].find(([,attrs])=>attrs.includes('aria-label="'+label+'"'));
  const href=link?.[1].match(/href="([^"]+)"/)?.[1];
  assert.ok(href,'Missing exact private link: '+label);
  return new URL(href.replaceAll('&amp;','&'),fakeOrigin);
}

test('authorized placement history opens only the exact private report term check on deliberate clicks',async()=>{
  const f=reportPlacementFixture(),history=await f.openHistory();
  const url=namedHref(history,'Check report-card terms for '+row.yearLabel);
  assert.equal(url.pathname,reportBase);
  assert.deepEqual([...url.searchParams.keys()],['reportPlacement']);
  assert(!url.href.includes(student)&&!url.href.includes(row.yearId)&&!url.href.includes(row.classId));
  assert.match(history,/referrerPolicy="no-referrer" aria-label="Check report-card terms for Academic year 2026"/);
  assert.match(history,new RegExp('/workspace/'+school+'/students/'+student+'\\?from='+from));
  assert.doesNotMatch(history,/Matching report term|Other private term/);
  assert.deepEqual(f.calls,[memberNative,studentNative,placementsNative]);

  const options=await f.openReport(url);
  assert.match(options,/Matching report term/);
  assert.doesNotMatch(options,/Other private term|Verified report context|Continue to the exact report draft/);
  const scoped=namedHref(options,'Check report context for Matching report term');
  assert.deepEqual([...scoped.searchParams.keys()],['cohort','reportPlacement']);
  assert.deepEqual(f.calls,[memberNative,studentNative,placementsNative,memberNative,placementsNative,reportsNative]);
  const context=await f.openReport(scoped);
  assert.match(context,/Verified report context/);
  assert.match(context,/No draft was opened, saved, or published/);
  assert.deepEqual(f.calls.slice(-4),[memberNative,placementsNative,reportsNative,currentContext]);

  f.calls.length=0;f.mutable.changedPlacement=true;
  await assert.rejects(f.openReport(url),error=>error===denied);
  assert.deepEqual(f.calls,[memberNative,placementsNative]);
  const other=reportPlacementFixture({actorToken:'different-fixture-account'});
  await assert.rejects(other.openReport(url),error=>error===denied);
  assert.deepEqual(other.calls,[memberNative]);
  const withoutDraft=reportPlacementFixture({permissions:combined.filter(p=>p!=='reports.cards.draft')});
  await assert.rejects(withoutDraft.openReport(url),error=>error===denied);
  assert.deepEqual(withoutDraft.calls,[memberNative]);
});

test('unverified placement history or missing combined grants cannot issue a report context link',async()=>{
  for(const options of [{status:206},...['academics.manage','admissions.read','reports.cards.draft'].map(grant=>({
    permissions:combined.filter(p=>p!==grant),
  }))]){
    const f=reportPlacementFixture(options);
    assert.doesNotMatch(await f.openHistory(),/Check report-card terms|reportPlacement/);
    assert.deepEqual(f.calls,[memberNative,studentNative,placementsNative]);
  }
  const invalid={...row,classId:row.classId.replace('-8111-', '-6111-')};
  const mixed=reportPlacementFixture({rawRows:[invalid,earlier]});
  const html=await mixed.openHistory();
  assert.match(html,/Academic year 2026/);
  assert.doesNotMatch(html,/Check report-card terms for Academic year 2026/);
  assert.match(html,/Check report-card terms for Academic year 2025/);
  assert.deepEqual(mixed.calls,[memberNative,studentNative,placementsNative]);
});

test('verified historical rows link directly to exact actor-bound placement evidence without another read',async()=>{
  const f=reportPlacementFixture({permissions:withProvenance}),html=await f.openHistory();
  assert.deepEqual(f.calls,[memberNative,studentNative,placementsNative]);
  assert.match(html,/Check report-card terms for Academic year 2026/);
  assert.match(html,/Back to this student record/);
  assert.doesNotMatch(html,/Placement recorded at|Outgoing promotion recorded at/);
  for(const item of [row,earlier]){
    const label='View recorded placement details for '+item.yearLabel;
    const link=namedHref(html,label);
    assert.equal(link.pathname,provenanceBase);
    assert.deepEqual([...link.searchParams.keys()],['selection']);
    assert(!link.href.includes(student)&&!link.href.includes(item.yearId)&&!link.href.includes(item.classId));
    const attrs=[...html.matchAll(/<a ([^>]+)>/g)].find(([,value])=>value.includes('aria-label="'+label+'"'))?.[1];
    assert.ok(attrs?.includes('referrerPolicy="no-referrer"'));
    assert(!attrs?.includes('data-prefetch')); // Ordinary anchor, no framework prefetch.
    const ticket=link.searchParams.get('selection')!;
    assert.deepEqual(await openPlacementProvenance(key,actor,school,ticket),{
      school,year:item.yearId,cls:item.classId,student,
    });
    assert.equal(await openPlacementProvenance(key,'another synthetic session',school,ticket),null);
    f.calls.length=0;
    const evidence=await f.openProvenance(link);
    assert.match(evidence,/Placement recorded at/);
    assert.match(evidence,/No outgoing promotion recorded for this placement/);
    assert.deepEqual(f.calls,[memberNative,provenanceNative(item)]);
    const deniedActor=reportPlacementFixture({permissions:withProvenance,actorToken:'another synthetic session'});
    await assert.rejects(deniedActor.openProvenance(link),error=>error===denied);
    assert.deepEqual(deniedActor.calls,[memberNative]);
    for(const grant of ['placement_provenance.read','academics.manage','students.read']){
      const revoked=reportPlacementFixture({permissions:withProvenance.filter(p=>p!==grant)});
      await assert.rejects(revoked.openProvenance(link),error=>error===denied);
      assert.deepEqual(revoked.calls,[memberNative]);
    }
  }
});

test('missing provenance grant or malformed row suppresses only the optional evidence links',async()=>{
  for(const grant of ['placement_provenance.read','academics.manage']){
    const f=reportPlacementFixture({permissions:withProvenance.filter(p=>p!==grant)});
    const html=await f.openHistory();
    assert.match(html,/Academic year 2026/);
    assert.doesNotMatch(html,/View recorded placement details/);
    assert.deepEqual(f.calls,[memberNative,studentNative,placementsNative]);
  }
  for(const grant of ['academics.read','students.read']){
    const f=reportPlacementFixture({permissions:withProvenance.filter(p=>p!==grant)});
    await assert.rejects(f.openHistory(),error=>error===denied);
    assert.deepEqual(f.calls,[memberNative]);
  }
  const unavailable=reportPlacementFixture({permissions:withProvenance,status:206});
  assert.doesNotMatch(await unavailable.openHistory(),/View recorded placement details/);
  assert.deepEqual(unavailable.calls,[memberNative,studentNative,placementsNative]);
  const invalid={...row,classId:row.classId.replace('-8111-', '-6111-')};
  const mixed=reportPlacementFixture({permissions:withProvenance,rawRows:[invalid,earlier]});
  const html=await mixed.openHistory();
  assert.match(html,/Academic year 2026/);
  assert.doesNotMatch(html,/View recorded placement details for Academic year 2026/);
  assert.match(html,/View recorded placement details for Academic year 2025/);
  assert.deepEqual(mixed.calls,[memberNative,studentNative,placementsNative]);
});
