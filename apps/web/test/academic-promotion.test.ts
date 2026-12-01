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
import {sealPlacementProvenance} from '../lib/placement-provenance-ticket.ts';

const web=fileURLToPath(new URL('../',import.meta.url)), external=createRequire(import.meta.url);
const id=(n:number)=>'7fac0000-0000-4000-8000-'+String(n).padStart(12,'0');
const scope={school:id(1),year:id(2),cls:id(3),student:id(4)};
const origin='http://127.0.0.1:8080', actor='synthetic-student-promotion-actor', key=Buffer.alloc(32,43);
const grants=['placement_provenance.read','academics.read','academics.manage','students.read'];
const otherSchool=id(12);
const next={id:id(5),label:'Next configured year',startsOn:'2027-01-01',endsOn:'2027-12-31'};
const sameDate={...next,id:id(6),label:'Alternative on the exact next start'};
const later={id:id(7),label:'Later ineligible year',startsOn:'2028-01-01',endsOn:'2028-12-31'};
const source={id:scope.year,label:'Original year',startsOn:'2026-01-01',endsOn:'2026-12-31'};
const original={id:scope.cls,yearId:source.id,label:'Synthetic Grade 5',section:'A'};
const destination={id:id(9),yearId:next.id,label:'Synthetic Grade 6',section:'B'};
const another={id:id(10),yearId:next.id,label:'Another target class',section:'C'};
const learner={id:scope.student,displayName:'Fixture Learner',studentNumber:'S-0004',revision:2};
const proof={schoolToday:'2026-12-01',timezone:'Asia/Kolkata',academicYearStartsOn:source.startsOn,
  academicYearEndsOn:source.endsOn,placementRecordedAt:'2026-10-01T07:32:18.123456+05:30',outgoingPromotionRecordedAt:null};
const receipt={studentId:scope.student,sourceYearId:source.id,targetYearId:next.id,targetClassId:destination.id,
  promotedAt:'2026-12-01T07:32:19.123456+05:30'};
const membership='/api/v1/me/schools', root='/api/v1/schools/'+scope.school, years=root+'/academic-years';
const exact=years+'/'+source.id+'/classes/'+original.id+'/students/'+scope.student+'/placement-provenance';
const sourceClasses=years+'/'+source.id+'/classes', targetClasses=years+'/'+next.id+'/classes';
const record=root+'/students/'+scope.student, placements=record+'/placements', put=years+'/'+source.id+'/students/'+scope.student+'/promotion';
const denied=new Error('Synthetic not found'), signIn=new Error('Synthetic signin');
const route='app/workspace/[schoolId]/academics/promotion/';
type Call={path:string;method:string|undefined;body:unknown};
type Page=(props:{params:Promise<{schoolId:string}>;searchParams:Promise<Record<string,string>>})=>Promise<ReactNode>;
type Outcome={kind:string;message:string};
type ReviewProps={school:string;ticket:string;statusPath:string};
type Modes={
  actor:string|null;origin:string;grants:string[];sourceStatus:number;sourceProof:unknown;catalogue:unknown;yearStatus:number;
  targetRows:unknown;studentStatus:number;learner:unknown;placements:unknown;writeStatus:number;receipt:unknown;lost:boolean;
};
function fixture(opts:Partial<Modes>={}){
  const settings:Modes={actor,origin,grants,sourceStatus:200,sourceProof:proof,catalogue:[later,sameDate,next,source],
    yearStatus:200,targetRows:[destination,another],studentStatus:200,learner,placements:[],writeStatus:200,receipt,lost:false,...opts};
  const calls:Call[]=[], cache=new Map<string,Record<string,unknown>>();
  let currentReview:ReviewProps|undefined;
  const fetcher:typeof fetch=async(url,init)=>{
    assert.ok(url instanceof URL);
    assert.equal(url.origin,origin);
    assert.equal(init?.cache,'no-store');
    assert.equal(init?.redirect,'error');
    const hdrs=new Headers(init?.headers);
    assert.equal(hdrs.get('Authorization'),'Bearer '+settings.actor);
    const path=url.pathname+url.search,body=typeof init?.body==='string'?JSON.parse(init.body) as unknown:undefined;
    calls.push({path,method:init?.method,body});
    if(path===put){
      assert.equal(init?.method,'PUT');
      assert.equal(hdrs.get('Content-Type'),'application/json');
      if(settings.lost)throw new Error('Synthetic transport interrupted');
      return Response.json(settings.receipt,{status:settings.writeStatus});
    }
    assert.equal(init?.method,'GET');
    assert.equal(init.body,undefined);
    if(path===membership)return Response.json([{id:scope.school,slug:'synthetic-school',displayName:'Synthetic school',permissions:settings.grants}]);
    if(path===exact)return Response.json(settings.sourceProof,{status:settings.sourceStatus,headers:{'Cache-Control':'no-store'}});
    if(path===years)return Response.json(settings.catalogue,{status:settings.yearStatus});
    if(path===sourceClasses)return Response.json([original]);
    if(path===targetClasses)return Response.json(settings.targetRows);
    if(path===record)return Response.json(settings.learner,{status:settings.studentStatus});
    if(path===placements)return Response.json(settings.placements);
    throw new Error('Unplanned synthetic endpoint '+path);
  };
  function load(file:string):Record<string,unknown>{
    const cached=cache.get(file);if(cached)return cached;
    const transpiled=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,compilerOptions:{
      module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,esModuleInterop:true,ignoreDeprecations:'6.0',
    }});
    assert.deepEqual(transpiled.diagnostics,[]);
    const mod={exports:{}};cache.set(file,mod.exports);
    compileFunction(transpiled.outputText,['require','module','exports','fetch','process'],{filename:file})((name:string)=>{
      if(name==='server-only')return {};
      if(name==='next/navigation')return {notFound:()=>{throw denied;},redirect:()=>{throw signIn;}};
      if(name==='next/headers')return {headers:async()=>new Headers({Origin:settings.origin})};
      if(name==='next/link')return ({children,href,className}:{children?:ReactNode;href:string;className?:string})=>createElement('a',{href,className},children);
      if(name.endsWith('.module.css'))return {};
      if(!name.startsWith('.'))return external(name);
      const path=resolve(dirname(file),name);
      if(path===resolve(web,'lib/auth'))return {key:()=>key,appOrigin:()=>origin,sessionToken:async()=>settings.actor};
      const value=load([path,path+'.ts',path+'.tsx'].find(existsSync)??path);
      if(path===resolve(web,route+'review')){
        const frame=value.PromotionReview as (props:ReviewProps)=>ReactNode;
        return {PromotionReview:(props:ReviewProps)=>{currentReview=props;return createElement(frame,props);}};
      }
      return value;
    },mod,mod.exports,fetcher,{env:{EDUVERSE_API_ORIGIN:origin}});
    return mod.exports;
  }
  const render=async(path:string,query:Record<string,string>,school=scope.school)=>{
    currentReview=undefined;
    const entry=load(resolve(web,path)).default as Page;
    return renderToStaticMarkup(await entry({params:Promise.resolve({schoolId:school}),searchParams:Promise.resolve(query)}));
  };
  return {settings,calls,paths:()=>calls.map(row=>row.path),writes:()=>calls.filter(row=>row.method==='PUT'),
    render:(query:Record<string,string>,school=scope.school)=>render(route+'page.tsx',query,school),
    source:(selection:string)=>render('app/workspace/[schoolId]/academics/placement-provenance/page.tsx',{selection}),
    getReview(){assert.ok(currentReview);return currentReview;},
    submit(school:unknown,ticket:unknown,yes:unknown=true){
      const action=load(resolve(web,route+'actions.ts')).submitReviewedPromotion as (school:unknown,ticket:unknown,yes:unknown)=>Promise<Outcome>;
      return action(school,ticket,yes);
    },
  };
}
const sourceTicket=(token=actor)=>sealPlacementProvenance(key,token,scope);
function selectionLink(html:string,label:string){
  const href=html.match(new RegExp('href="([^"]+)"[^>]*>'+label+'<[/]a>'))?.[1];
  assert.ok(href);
  return new URL(href.replaceAll('&amp;','&'),origin);
}

test('authorized source enters separate review, earliest tied years, exact class, and one real write; no GET chooses or writes',async()=>{
  const f=fixture(), selection=await sourceTicket();
  const anchor=selectionLink(await f.source(selection),'Review student promotion');
  assert.equal(anchor.pathname,'/workspace/'+scope.school+'/academics/promotion');
  assert.deepEqual(Object.fromEntries(anchor.searchParams),{selection});
  assert.deepEqual(f.paths(),[membership,exact]);
  const yearPage=await f.render({selection});
  assert.match(yearPage,/Fixture Learner|Original year/);
  assert.match(yearPage,/Next configured year/);
  assert.match(yearPage,/Alternative on the exact next start/);
  assert.doesNotMatch(yearPage,/Later ineligible year|Record promotion|Synthetic Grade 6/);
  assert.deepEqual(f.paths().slice(2),[membership,exact,years,sourceClasses,record]);
  const classPage=await f.render({selection,targetYear:next.id});
  assert.match(classPage,/Choose a class in Next configured year/);
  assert.match(classPage,/Synthetic Grade 6 · Section B/);
  assert.doesNotMatch(classPage,/Record promotion/);
  const selected=await f.render({selection,targetYear:next.id,targetClass:destination.id});
  assert.match(selected,/Synthetic Grade 5 · Section A/);
  assert.match(selected,/Synthetic Grade 6 · Section B/);
  assert.match(selected,/The source placement is retained/);
  assert.match(selected,/<fieldset disabled=""/);
  assert.match(selected,/<button [^>]*disabled=""[^>]*>Record promotion/);
  assert.equal(f.writes().length,0);
  const ready=f.getReview();
  assert.ok(!ready.ticket.includes(learner.displayName)&&!ready.ticket.includes(scope.student));
  assert.equal(ready.school,scope.school);
  assert.equal(new URL(ready.statusPath,origin).searchParams.get('selection'),selection);
  const at=f.calls.length;
  assert.equal((await f.submit(scope.school,ready.ticket)).kind,'recorded');
  assert.deepEqual(f.paths().slice(at),[membership,exact,years,sourceClasses,record,targetClasses,placements,put]);
  assert.deepEqual(f.writes(),[{path:put,method:'PUT',body:{targetYearId:next.id,targetClassId:destination.id}}]);
});

test('unauthorized, wrong-session, wrong-tenant, and erased source selections open no target catalogue or write',async()=>{
  const selection=await sourceTicket();
  const f=fixture({grants:grants.filter(part=>part!=='academics.read')});
  assert.doesNotMatch(await f.source(selection),/Review student promotion/);
  await assert.rejects(f.render({selection}),denied);
  assert.deepEqual(f.paths(),[membership,exact,membership]);
  for(const setting of [{selection:await sourceTicket('other-session'),school:scope.school},{selection,school:otherSchool}]){
    const wrong=fixture();
    await assert.rejects(wrong.render({selection:setting.selection},setting.school),denied);
    assert.deepEqual(wrong.paths(),[membership]);
  }
  const absent=fixture({sourceStatus:404});
  await assert.rejects(absent.render({selection}),denied);
  assert.deepEqual(absent.paths(),[membership,exact]);
});

test('ineligible calendar/class, incomplete catalogue, and a competing target placement produce no action',async()=>{
  const selection=await sourceTicket(), argument={selection,targetYear:next.id,targetClass:destination.id};
  for(const [settings,query] of [
    [{},{selection,targetYear:later.id}],
    [{},{selection,targetYear:next.id,targetClass:id(333)}],
  ] as const){
    const f=fixture(settings); await assert.rejects(f.render(query),denied);
    assert.equal(f.writes().length,0);
  }
  for(const settings of [{yearStatus:206},{yearStatus:503},{catalogue:Array.from({length:200},(_,i)=>({...next,id:id(i+100)}))},
    {targetRows:[{...destination,yearId:sameDate.id}]},{sourceStatus:202},{learner:{...learner,id:id(123)}}]){
    const f=fixture(settings);
    const page=await f.render(argument);
    assert.match(page,/The exact promotion review could not be verified/);
    assert.equal(selectionLink(page,'Check this exact selection again').searchParams.get('targetClass'),destination.id);
    assert.doesNotMatch(page,/Record promotion|Synthetic Grade 6|Fixture Learner/);
    assert.equal(f.writes().length,0);
  }
  const f=fixture({placements:[{yearId:next.id,classId:another.id,classLabel:another.label,section:another.section}]});
  const blocked=await f.render(argument);
  assert.match(blocked,/already has a different class in this target year/);
  assert.doesNotMatch(blocked,/Another target class|Record promotion/);
  assert.equal(f.writes().length,0);
});

test('fresh provenance and learner revision are bound to review; forged, stale or revoked submissions send no PUT',async()=>{
  const selection=await sourceTicket(), argument={selection,targetYear:next.id,targetClass:destination.id};
  const f=fixture();
  await f.render(argument);
  const {ticket}=f.getReview();
  for(const [school,value,confirmed] of [[otherSchool,ticket,true],[scope.school,ticket+'tamper',true],[scope.school,ticket,false]] as const){
    const at=f.calls.length;
    assert.equal((await f.submit(school,value,confirmed)).kind,'reload');
    assert.deepEqual(f.calls.slice(at),[]);
  }
  const fresh={...f.settings};
  for(const changed of [{origin:'https://different.example.test'},{actor:'changed-session'},{grants:grants.slice(1)},
    {sourceProof:{...proof,placementRecordedAt:'2026-10-01T07:32:18.123457+05:30'}},
    {learner:{...learner,revision:3}},{catalogue:[source,{...next,label:'Renamed target'}]},
    {targetRows:[{...destination,section:'Changed'}]},{sourceProof:{...proof,outgoingPromotionRecordedAt:receipt.promotedAt}}]){
    Object.assign(f.settings,fresh,changed);
    assert.equal((await f.submit(scope.school,ticket)).kind,'reload');
    assert.equal(f.writes().length,0);
  }
});

test('an ambiguous write stays unconfirmed; a later read shows source evidence only without inferring target or retrying',async()=>{
  const selection=await sourceTicket(), argument={selection,targetYear:next.id,targetClass:destination.id};
  for(const settings of [{lost:true},{writeStatus:202},{writeStatus:206},{receipt:{...receipt,targetClassId:another.id}}]){
    const f=fixture(settings);
    await f.render(argument);
    const {ticket}=f.getReview();
    assert.equal((await f.submit(scope.school,ticket)).kind,'unconfirmed');
    assert.equal(f.writes().length,1);
    f.settings.sourceProof={...proof,outgoingPromotionRecordedAt:receipt.promotedAt};
    const at=f.calls.length;
    const page=await f.render(argument);
    assert.match(page,/An outgoing promotion is already recorded for this source placement. This read does not verify its destination./);
    assert.doesNotMatch(page,/Fixture Learner|Synthetic Grade 6|Record promotion/);
    assert.deepEqual(f.paths().slice(at),[membership,exact]);
    assert.equal(f.writes().length,1);
  }
});

test('existing exact target placement is not mistaken for a completed promotion; native 409 never triggers a retry',async()=>{
  const f=fixture({placements:[{yearId:next.id,classId:destination.id,classLabel:destination.label,section:destination.section}]});
  const selection=await sourceTicket();
  const view=await f.render({selection,targetYear:next.id,targetClass:destination.id});
  assert.match(view,/exact target class placement is already recorded/);
  assert.doesNotMatch(view,/Promotion is recorded for the exact student/);
  assert.equal(f.writes().length,0);
  const {ticket}=f.getReview();
  f.settings.writeStatus=409;
  assert.equal((await f.submit(scope.school,ticket)).kind,'reload');
  assert.deepEqual(f.writes(),[{path:put,method:'PUT',body:{targetYearId:next.id,targetClassId:destination.id}}]);
});

test('the client requires hydration and confirmation, drops queued clicks and keeps an exact check after a lost action',async()=>{
  function client(){
    const runtime=external('react/jsx-runtime');
    let checked=false,result:Outcome|null=null,ready=false,count=0,failed=true;
    let onCheck:(event:{target:{checked:boolean}})=>void=()=>{},onSubmit:(event:{preventDefault:()=>void})=>void=()=>{};
    const ref={current:false};
    const checkpoint=resolve(web,route+'review.tsx');
    const {outputText}=ts.transpileModule(readFileSync(checkpoint,'utf8'),{fileName:checkpoint,compilerOptions:{
      module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,esModuleInterop:true,ignoreDeprecations:'6.0',
    }});
    const scopeStatus='/workspace/'+scope.school+'/academics/placement-provenance?selection=synthetic-free-test';
    const mod={exports:{}};
    let active:Promise<void>|undefined;
    compileFunction(outputText,['require','module','exports'])((name:string)=>{
      if(name==='react')return {
        useSyncExternalStore:()=>ready,
        useRef:()=>ref,
        useState:(initial:unknown)=>typeof initial==='boolean'
          ?[checked,(next:boolean)=>{checked=next;}]:[result,(next:Outcome)=>{result=next;}],
        useTransition:()=>[false,(start:()=>Promise<void>)=>{active=start();}],
      };
      if(name==='./actions')return {submitReviewedPromotion:async(school:string,ticket:string,confirmed:boolean)=>{
        assert.deepEqual([school,ticket,confirmed],[scope.school,'synthetic-review-ticket',true]);
        count++; if(failed)throw new Error('Synthetic lost browser response');
        return {kind:'recorded',message:'Exact receipt'};
      }};
      if(name==='react/jsx-runtime'){
        type EventProps={onChange?:typeof onCheck;onSubmit?:typeof onSubmit};
        const jsx=(use:(type:string,props:EventProps,key?:unknown)=>ReactNode)=>(type:string,props:EventProps,key?:unknown)=>{
          if(props.onChange)onCheck=props.onChange;
          if(props.onSubmit)onSubmit=props.onSubmit;
          return use(type,props,key);
        };
        return {...runtime,jsx:jsx(runtime.jsx),jsxs:jsx(runtime.jsxs)};
      }
      return external(name);
    },mod,mod.exports);
    const component=(mod.exports as {PromotionReview:(p:ReviewProps)=>ReactNode}).PromotionReview;
    return {count:()=>count,awaitActive:()=>active,setReady:()=>{ready=true;},setSuccess:()=>{failed=false;},
      check:()=>onCheck({target:{checked:true}}),submit:()=>onSubmit({preventDefault:()=>{}}),
      render:()=>renderToStaticMarkup(createElement(component,{school:scope.school,ticket:'synthetic-review-ticket',statusPath:scopeStatus})),
      scopeStatus,
    };
  }
  const c=client();
  assert.match(c.render(),/<fieldset disabled=""/);
  c.check(); c.render(); c.submit();
  assert.equal(c.count(),0);
  c.setReady();c.render();c.submit();c.submit();
  assert.equal(c.count(),1);
  await c.awaitActive();
  const failed=c.render();
  assert.match(failed,/We could not confirm whether this promotion was recorded/);
  assert.doesNotMatch(failed,/Record promotion|Exact receipt/);
  assert.equal(selectionLink(failed,'Check source placement').pathname,new URL(c.scopeStatus,origin).pathname);
  c.submit();
  assert.equal(c.count(),1);
  const successful=client();
  successful.setReady();successful.setSuccess();successful.render();successful.submit();
  assert.equal(successful.count(),0);
  successful.check();successful.render();successful.submit();
  await successful.awaitActive();
  assert.match(successful.render(),/role="status">Exact receipt/);
  assert.equal(successful.count(),1);
});
