import assert from 'node:assert/strict';
import {randomBytes} from 'node:crypto';
import {readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {compileFunction} from 'node:vm';
import {createElement,type ReactNode} from 'react';
import {renderToStaticMarkup} from 'react-dom/server';
import ts from 'typescript';
import * as contracts from '../lib/dated-lesson-plan-contracts.ts';
import * as tickets from '../lib/dated-lesson-plan-ticket.ts';
import * as agendaContracts from '../lib/class-agenda-contracts.ts';
import * as agendaTickets from '../lib/class-agenda-ticket.ts';
import test from 'node:test';
import {canDiscoverLessonPlan,dateIsInLessonPeriod,lessonContext,lessonPlanInput,lessonPlanPath,lessonPlan,lessonSelection,matchesLessonClock,
  type LessonPeriodChoice,type LessonSelection} from '../lib/dated-lesson-plan-contracts.ts';
import {openLessonSelection,sealLessonSelection} from '../lib/dated-lesson-plan-ticket.ts';

const id=(n:number)=>'f83a0000-0000-4000-8000-'+String(n).padStart(12,'0');
const school=id(1),date='2026-11-27',timezone='Asia/Kolkata';
const period:LessonPeriodChoice={school,year:id(2),cls:id(3),term:id(4),period:id(5),startsOn:'2026-10-01',endsOn:'2026-12-31',weekday:5};
const clock={expectedRevision:0,expectedSchoolDay:date,expectedTimezone:timezone};
const context={lessonOn:date,startsAt:'09:00',endsAt:'10:00',timezone,schoolToday:date,classLabel:'Class',subjectLabel:'Geometry',closed:false,canDraft:true};
const example={objective:'Compare sets',activities:['Sort shapes','Discuss examples'],wrapUp:null};

test('entry is an existing scoped period with a real explicit matching civil date',()=>{
  assert.equal(canDiscoverLessonPlan(['academics.read']),false);
  assert.equal(canDiscoverLessonPlan(['lesson_plans.read']),false);
  assert.equal(canDiscoverLessonPlan(['academics.read','lesson_plans.read']),true);
  assert.equal(canDiscoverLessonPlan(['lesson_plans.assigned']),true);
  assert.equal(canDiscoverLessonPlan(['timetable_substitutions.cover','academics.read']),false);
  assert.equal(dateIsInLessonPeriod(date,period),true);
  assert.equal(dateIsInLessonPeriod('2026-11-26',period),false);
  assert.equal(dateIsInLessonPeriod('2027-01-01',period),false);
  assert.equal(dateIsInLessonPeriod('2026-11-31',period),false);
});

test('objective and ordered activities are bounded NFC text, not markup, links or extra metadata',()=>{
  assert.deepEqual(lessonPlanInput.parse({...example,objective:'  Re\u0301viser les étapes  '}),
    {...example,objective:'Réviser les étapes'});
  assert.equal(lessonPlanInput.safeParse({...example,objective:'🟦'.repeat(240)}).success,true);
  for(const raw of [{...example,identity:'no'},{...example,objective:'🟦'.repeat(241)},{...example,activities:[]},
    {...example,activities:Array(9).fill('Task')},{...example,wrapUp:'a\nb'},{...example,objective:'Read <b>now</b>'},
    {...example,objective:'Check test.example'},{...example,objective:'dev@example.com'},{...example,objective:'Visit https://school.test'}])
    assert.equal(lessonPlanInput.safeParse(raw).success,false);
  assert.equal(lessonPlan.safeParse({...example,snapshotId:id(7),revision:1,lessonOn:date,plannedTimezone:timezone,teacher:'private'}).success,false);
});

test('only exact current day, zone, plan revision and actionable context match a reviewed save',()=>{
  assert.equal(lessonContext.safeParse(context).success,true);
  assert.equal(lessonContext.safeParse({...context,closed:true}).success,false);
  assert.equal(matchesLessonClock(clock,context,0),true);
  assert.equal(matchesLessonClock(clock,context,1),false);
  assert.equal(matchesLessonClock(clock,{...context,timezone:'Asia/Singapore'},0),false);
  assert.equal(matchesLessonClock(clock,{...context,schoolToday:'2026-11-28'},0),false);
  assert.equal(matchesLessonClock(clock,{...context,canDraft:false},0),false);
  assert.equal(lessonSelection.safeParse({kind:'period',period:{...period,actor:'private'}}).success,false);
});

test('short sealed exact period links hide identifiers and are tied to school and actor',async()=>{
  const key=randomBytes(32);
  const pick:LessonSelection={kind:'period',period};
  const ticket=await sealLessonSelection(key,'synthetic-a',pick);
  assert.equal(lessonPlanPath(school,ticket,date).includes(period.period),false);
  assert.deepEqual(await openLessonSelection(key,'synthetic-a',school,ticket),pick);
  assert.equal(await openLessonSelection(key,'synthetic-a',id(9),ticket),null);
  assert.equal(await openLessonSelection(key,'synthetic-b',school,ticket),null);
  assert.equal(await openLessonSelection(key,'synthetic-a',school,ticket+'changed'),null);
});

class FixtureApiError extends Error {
  readonly status:number;
  constructor(status:number){super('Synthetic lesson read failed');this.status=status;}
}

async function pickerFixture(period:LessonPeriodChoice,{
  permitted=true,wrongActor=false,editable=false,editorProbe=false,agendaRead=false,planResult,contextFailure,contextResult,
}:{
  permitted?:boolean;wrongActor?:boolean;editable?:boolean;editorProbe?:boolean;agendaRead?:boolean;
  planResult?:(day:string)=>Response|Error;contextFailure?:()=>Error|undefined;
  contextResult?:(row:typeof context)=>Response;
}={}){
  const entry=new URL('../app/workspace/[schoolId]/timetable/lesson-plan/page.tsx',import.meta.url);
  const {outputText,diagnostics}=ts.transpileModule(readFileSync(entry,'utf8'),{fileName:entry.pathname,reportDiagnostics:true,
    compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,esModuleInterop:true}});
  assert.deepEqual(diagnostics,[]);
  const key=randomBytes(32),actor='synthetic-lesson-teacher';
  const selection=await sealLessonSelection(key,wrongActor?'different-synthetic-teacher':actor,{kind:'period',period});
  const notFound=new Error('Synthetic denied');
  const exact:unknown[]=[];
  const lib='../../../../../lib/';
  const apiEntry=new URL('../lib/dated-lesson-plan-api.ts',import.meta.url);
  const apiSource=ts.transpileModule(readFileSync(apiEntry,'utf8'),{fileName:apiEntry.pathname,reportDiagnostics:true,
    compilerOptions:{module:ts.ModuleKind.CommonJS,target:ts.ScriptTarget.ES2022}});
  assert.deepEqual(apiSource.diagnostics,[]);
  const api={} as typeof import('../lib/dated-lesson-plan-api.ts');
  const base='/api/v1/schools/'+period.school+'/academic-years/'+period.year+'/classes/'+period.cls+
    '/terms/'+period.term+'/timetable/'+period.period+'/lesson-plans/';
  compileFunction(apiSource.outputText,['require','exports'])((name:string)=>{
    if(name==='server-only')return {};
    if(name==='./dated-lesson-plan-contracts')return contracts;
    assert.equal(name,'./api');
    return {ApiError:FixtureApiError,async response(path:string,token:string,body?:unknown,method='GET'){
      assert.equal(token,actor);
      assert.ok(path.startsWith(base));
      const [lessonOn,isContext]=path.slice(base.length).split('/');
      assert.ok(lessonOn && (!isContext||isContext==='context'));
      const scope={school:period.school,year:period.year,cls:period.cls,term:period.term,period:period.period,lessonOn};
      if(method==='PUT'){
        assert.equal(isContext,undefined);
        assert.equal(typeof (body as typeof clock).expectedRevision,'number');
        const expected=(body as typeof clock).expectedRevision;
        assert.deepEqual(body,{...clock,expectedRevision:expected,...example});
        exact.push(['PUT',scope]);
        return Response.json({snapshotId:id(7),revision:expected+1});
      }
      assert.equal(method,'GET');
      assert.equal(body,undefined);
      exact.push([isContext?'context':'plan',scope]);
      if(isContext){
        const error=contextFailure?.();
        if(error)throw error;
        const row={...context,lessonOn,canDraft:editable};
        return contextResult?.(row)??Response.json(row);
      }
      const reply=planResult?.(lessonOn)??new FixtureApiError(404);
      if(reply instanceof Error)throw reply;
      return reply;
    }};
  },api);
  const dependencies:Record<string,unknown>={
    'next/navigation':{notFound:()=>{throw notFound;}},
    '../../../../../lib/academic-view':{
      async signedSchool(id:string){
        assert.equal(id,period.school);
        const permissions=permitted?['lesson_plans.assigned',...(agendaRead?['academics.read']:[])]:[];
        return {school:{id,displayName:'Synthetic school',permissions},token:actor};
      },
      academicView:<T>(value:Promise<T>)=>value,
    },
    '../../../../../lib/auth':{key:()=>key},
    '../../../../../lib/curriculum-contracts':{WEEKDAYS:['Monday','Tuesday','Wednesday','Thursday','Friday','Saturday','Sunday']},
    '../../../../../lib/dated-lesson-plan-contracts':contracts,
    [lib+'class-agenda-contracts']:agendaContracts,
    [lib+'class-agenda-ticket']:agendaTickets,
    '../../../../../lib/dated-lesson-plan-ticket':tickets,
    [lib+'dated-lesson-plan-api']:api,
    [lib+'api']:{ApiError:FixtureApiError},
    '../../homework/frame':{HomeworkFrame:({children}:{children:ReactNode})=>createElement('main',null,children)},
    '../../my-report-cards/print-controls':{RevalidatePrivatePage:()=>null},
    './editor':{DatedLessonEditor:({revision}:{revision:number})=>editorProbe
      ? createElement('p',{'data-draft-revision':revision},'Synthetic draft editor')
      : assert.fail('A date chooser does not create or open an unverified draft editor')},
    './text':{LessonPlanText:({text}:{text:{objective:string}})=>createElement('p',null,text.objective)},
    './lesson.module.css':{},
  };
  const external=createRequire(import.meta.url);
  const exports={} as typeof import('../app/workspace/[schoolId]/timetable/lesson-plan/page.tsx');
  compileFunction(outputText,['require','exports'])((name:string)=>Object.hasOwn(dependencies,name)?dependencies[name]:external(name),exports);
  return {exact,notFound,selection,openAgenda:(selection:string)=>agendaTickets.openClassAgenda(key,actor,period.school,selection),
    async reviewedSave(expectedRevision=0){
    const action=new URL('../app/workspace/[schoolId]/timetable/lesson-plan/actions.ts',import.meta.url);
    const code=ts.transpileModule(readFileSync(action,'utf8'),{fileName:action.pathname,reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,target:ts.ScriptTarget.ES2022}});
    assert.deepEqual(code.diagnostics,[]);
    const target={} as typeof import('../app/workspace/[schoolId]/timetable/lesson-plan/actions.ts');
    const origin='http://127.0.0.1:3000';
    const deps:Record<string,unknown>={
      ...dependencies,'next/headers':{headers:async()=>new Headers({Origin:origin})},
      [lib+'auth']:{key:()=>key,sessionToken:async()=>actor,appOrigin:()=>origin},
      [lib+'api']:{ApiError:FixtureApiError,memberships:async()=>[
        {id:period.school,permissions:permitted?['lesson_plans.assigned']:[]},
      ]},
    };
    compileFunction(code.outputText,['require','exports'])((name:string)=>Object.hasOwn(deps,name)?deps[name]:external(name),target);
    const scope={school:period.school,year:period.year,cls:period.cls,term:period.term,period:period.period,lessonOn:date};
    const ticket=await sealLessonSelection(key,actor,{kind:'review',scope,clock:{...clock,expectedRevision}});
    return target.saveReviewedLessonPlan(period.school,ticket,example,true);
  },async render(day?:string){
    return renderToStaticMarkup(await exports.default({params:Promise.resolve({schoolId:period.school}),
      searchParams:Promise.resolve({selection,date:day})}));
  }};
}

function dateControl(html:string){
  const found=html.match(/<input\b[^>]*type="date"[^>]*>/)?.[0];
  assert.ok(found,'Expected the exact lesson date control');
  return found;
}

test('the exact signed lesson picker constrains native selection to recurring civil weekdays',async()=>{
  const f=await pickerFixture(period),first=await f.render(),field=dateControl(first);
  assert.match(field,/min="2026-10-02"/);
  assert.match(field,/max="2026-12-25"/);
  assert.match(field,/step="7"/);
  assert.match(field,/aria-describedby="lesson-date-window"/);
  assert.match(first,/Choose a Friday in this period/);
  assert.doesNotMatch(first,/role="alert"/);
  assert.deepEqual(f.exact,[]);
  const invalid=await f.render('2026-11-26');
  assert.match(invalid,/This school date does not match the selected period/);
  assert.match(dateControl(invalid),/aria-describedby="lesson-date-window lesson-date-error"/);
  assert.doesNotMatch(dateControl(invalid),/value="2026-11-26"/);
  assert.deepEqual(f.exact,[]);
  for(const lessonOn of ['2026-10-02','2026-12-25']){
    const state=await f.render(lessonOn);
    assert.match(dateControl(state),new RegExp('value="'+lessonOn+'"'));
    const scope={school,year:period.year,cls:period.cls,term:period.term,period:period.period,lessonOn};
    assert.deepEqual(f.exact.slice(-3),[['context',scope],['plan',scope],['context',scope]]);
  }
  assert.equal(f.exact.length,6);
});

test('one matching Sunday, no occurrence in a short term and existing denials stay distinct',async()=>{
  // Calendar arithmetic crosses a leap day and month without using device time.
  const single=await pickerFixture({...period,startsOn:'2028-02-29',endsOn:'2028-03-07',weekday:7});
  const field=dateControl(await single.render());
  assert.match(field,/min="2028-03-05"/);
  assert.match(field,/max="2028-03-05"/);
  const empty=await pickerFixture({...period,startsOn:'2028-02-29',endsOn:'2028-03-03',weekday:7});
  const html=await empty.render();
  assert.match(html,/No Sunday occurs in this period’s term/);
  assert.doesNotMatch(html,/type="date"|Open dated plan/);
  assert.deepEqual(empty.exact,[]);
  for(const options of [{permitted:false},{wrongActor:true}]){
    const denied=await pickerFixture(period,options);
    await assert.rejects(denied.render(date),denied.notFound);
    assert.deepEqual(denied.exact,[]);
  }
});

const exactScope={school,year:period.year,cls:period.cls,term:period.term,period:period.period,lessonOn:date};
const timetable='/workspace/'+school+'/timetable?'+new URLSearchParams({year:period.year,class:period.cls,term:period.term});
const storedPlan={...example,snapshotId:id(7),revision:1,lessonOn:date,plannedTimezone:timezone};

test('an uncertain saved-plan read retains the exact retry and timetable Back without showing contents or draft controls',async()=>{
  for(const error of [new FixtureApiError(502),new FixtureApiError(503),new FixtureApiError(504),
    new DOMException('Synthetic confidential detail','TimeoutError')]){
    let failure=true;
    const f=await pickerFixture(period,{planResult:()=>failure?error:Response.json(storedPlan)});
    const html=await f.render(date);
    assert.match(html,/Could not check the saved draft for this date/);
    assert.ok(html.includes('href="'+timetable.replaceAll('&','&amp;')+'">Back to selected timetable</a>'));
    assert.ok(html.includes('href="'+lessonPlanPath(school,f.selection,date).replaceAll('&','&amp;')+'">Retry this dated plan</a>'));
    assert.match(dateControl(html),/value="2026-11-27"/);
    assert.doesNotMatch(html,/No saved draft|Latest saved draft|Geometry|Compare sets|Synthetic confidential detail/);
    assert.deepEqual(f.exact,[['context',exactScope],['plan',exactScope]]);
    failure=false;
    const read=await f.render(date);
    assert.match(read,/Latest saved draft · Revision 1/);
    assert.match(read,/Compare sets/);
    assert.doesNotMatch(read,/Retry this dated plan/);
    assert.deepEqual(f.exact,[['context',exactScope],['plan',exactScope],['context',exactScope],['plan',exactScope]]);
  }
  let revoked=false;
  const denied=new FixtureApiError(404);
  const editor=await pickerFixture(period,{editable:true,planResult:()=>new FixtureApiError(503),
    contextFailure:()=>revoked?denied:undefined});
  assert.match(await editor.render(date),/Could not check the saved draft for this date/);
  revoked=true;
  await assert.rejects(editor.render(date),denied);
  assert.deepEqual(editor.exact,[['context',exactScope],['plan',exactScope],['context',exactScope]]);
});

test('a temporary first context failure keeps the exact timetable date and selection without reading the plan',async()=>{
  for(const error of [429,502,503,504].map(status=>new FixtureApiError(status))){
    await assertContextRetry(error);
  }
  await assertContextRetry(new DOMException('Synthetic private exception text','TimeoutError'));

  async function assertContextRetry(error:Error){
    let failure=true;
    const f=await pickerFixture(period,{editable:true,editorProbe:true,
      contextFailure:()=>failure?error:undefined,planResult:()=>Response.json(storedPlan)});
    const initial=await f.render(date);
    assert.match(initial,/Could not verify the selected dated period/);
    assert.match(dateControl(initial),/value="2026-11-27"/);
    assert.ok(initial.includes('href="'+lessonPlanPath(school,f.selection,date).replaceAll('&','&amp;')+'">Retry this dated plan</a>'));
    assert.ok(initial.includes('href="'+timetable.replaceAll('&','&amp;')+'">Back to selected timetable</a>'));
    assert.doesNotMatch(initial,/Geometry|Compare sets|No saved draft|Latest saved draft|Synthetic draft editor|Synthetic private exception text/);
    // No automatic retry, native plan access or write after an unverified first context.
    assert.deepEqual(f.exact,[['context',exactScope]]);
    failure=false;
    const recovered=await f.render(date);
    assert.match(recovered,/Compare sets/);
    assert.match(recovered,/Latest saved draft · Revision 1/);
    assert.match(recovered,/data-draft-revision="1"/);
    assert.doesNotMatch(recovered,/Retry this dated plan/);
    assert.deepEqual(f.exact,[['context',exactScope],['context',exactScope],['plan',exactScope]]);
  }
});

test('unexpected initial context failures, exact denial and malformed plan do not take the saved-draft recovery path',async()=>{
  const initial=new FixtureApiError(500);
  const contextDown=await pickerFixture(period,{contextFailure:()=>initial});
  await assert.rejects(contextDown.render(date),initial);
  assert.deepEqual(contextDown.exact,[['context',exactScope]]);
  for(const denial of [401,403,404]){
    const error=new FixtureApiError(denial);
    const f=await pickerFixture(period,{contextFailure:()=>error});
    await assert.rejects(f.render(date),error);
    assert.deepEqual(f.exact,[['context',exactScope]]);
  }
  for(const denial of [401,403,429,500]){
    const error=new FixtureApiError(denial);
    const f=await pickerFixture(period,{planResult:()=>error});
    await assert.rejects(f.render(date),error);
    assert.deepEqual(f.exact,[['context',exactScope],['plan',exactScope]]);
  }
  const wrongDate=await pickerFixture(period,{planResult:()=>Response.json({...storedPlan,lessonOn:'2026-12-04'})});
  await assert.rejects(wrongDate.render(date),/Unexpected dated lesson plan/);
  const absent=await pickerFixture(period);
  assert.match(await absent.render(date),/No saved draft is available for this exact dated period/);
});

const incompleteLessonResponses: ResponseInit[] = [
  {status:206}, {status:202}, {headers:{'Content-Range':'bytes 0-40/100'}},
  {headers:{'Content-Range':''}}, {headers:{'Content-Type':'text/plain'}},
];

test('an incomplete exact dated period never opens the draft or offers an editor; explicit retry uses the same selection',async()=>{
  for(const damaged of incompleteLessonResponses){
    let useDamaged=true;
    const f=await pickerFixture(period,{
      contextResult:row=>Response.json(row,useDamaged?damaged:{}),
      planResult:()=>Response.json(storedPlan),
    });
    const initial=await f.render(date);
    assert.match(initial,/Could not verify the selected dated period/);
    assert.ok(initial.includes('href="'+lessonPlanPath(school,f.selection,date).replaceAll('&','&amp;')+'">Retry this dated plan</a>'));
    assert.doesNotMatch(initial,/Geometry|Compare sets|Latest saved draft|No saved draft/);
    assert.deepEqual(f.exact,[['context',exactScope]]);
    useDamaged=false;
    const result=await f.render(date);
    assert.match(result,/Geometry/);
    assert.match(result,/Compare sets/);
    assert.deepEqual(f.exact,[['context',exactScope],['context',exactScope],['plan',exactScope]]);
  }
});

test('an incomplete saved-plan response cannot disclose text or mint an editor, including range-marked 200',async()=>{
  for(const damaged of incompleteLessonResponses){
    const f=await pickerFixture(period,{editable:true,planResult:()=>Response.json(storedPlan,damaged)});
    const html=await f.render(date);
    assert.match(html,/Could not check the saved draft for this date/);
    assert.ok(html.includes('href="'+lessonPlanPath(school,f.selection,date).replaceAll('&','&amp;')+'">Retry this dated plan</a>'));
    assert.doesNotMatch(html,/Geometry|Compare sets|Latest saved draft|No saved draft/);
    assert.deepEqual(f.exact,[['context',exactScope],['plan',exactScope]]);
  }
});

test('complete dated JSON preserves known absence and accepts normal case-insensitive media type with charset',async()=>{
  const f=await pickerFixture(period,{
    contextResult:row=>Response.json(row,{headers:{'Content-Type':'Application/JSON; charset=UTF-8'}}),
  });
  const noDraft=await f.render(date);
  assert.match(noDraft,/No saved draft is available for this exact dated period/);
  assert.doesNotMatch(noDraft,/Could not verify|Retry this dated plan/);
  assert.deepEqual(f.exact,[['context',exactScope],['plan',exactScope],['context',exactScope]]);
});

test('a still-held review ticket does not dispatch an existing plan save if either fresh exact read is incomplete',async()=>{
  const partial={headers:{'Content-Range':'bytes 0-20/500'}};
  const badContext=await pickerFixture(period,{
    editable:true,contextResult:row=>Response.json(row,partial),
  });
  const blockedByContext=await badContext.reviewedSave();
  assert.equal(blockedByContext.kind,'reload');
  assert.match(blockedByContext.message,/No change was sent/);
  assert.deepEqual(badContext.exact,[['context',exactScope]]);

  const badPlan=await pickerFixture(period,{
    editable:true,planResult:()=>Response.json(storedPlan,partial),
  });
  const blockedByPlan=await badPlan.reviewedSave(1);
  assert.equal(blockedByPlan.kind,'reload');
  assert.match(blockedByPlan.message,/No change was sent/);
  assert.deepEqual(badPlan.exact,[['context',exactScope],['plan',exactScope]]);

  const good=await pickerFixture(period,{editable:true});
  assert.equal((await good.reviewedSave()).kind,'saved');
  assert.deepEqual(good.exact,[['context',exactScope],['plan',exactScope],['PUT',exactScope]]);
});

test('an ambiguous exact draft 404 cannot mint an editor from an assignment that disappeared after the initial context',async()=>{
  for(const status of [401,403,404]){
    const failure=new FixtureApiError(status);
    let contextReads=0;
    const f=await pickerFixture(period,{editable:true,editorProbe:true,contextFailure:()=>++contextReads===2?failure:undefined});
    await assert.rejects(f.render(date),failure);
    assert.deepEqual(f.exact,[['context',exactScope],['plan',exactScope],['context',exactScope]]);
  }
});

test('if the exact dated context cannot be reconfirmed after a draft 404, only the same neutral retry can recover a saved draft',async()=>{
  let transient=true,contexts=0;
  const f=await pickerFixture(period,{editable:true,editorProbe:true,
    contextFailure:()=>++contexts===2&&transient?new FixtureApiError(503):undefined,
    planResult:()=>transient?new FixtureApiError(404):Response.json(storedPlan)});
  const html=await f.render(date);
  assert.match(html,/Could not verify the selected dated period/);
  assert.ok(html.includes('href="'+lessonPlanPath(school,f.selection,date).replaceAll('&','&amp;')+'">Retry this dated plan</a>'));
  assert.doesNotMatch(html,/No saved draft|Latest saved draft|Geometry|Compare sets|Synthetic draft editor/);
  assert.deepEqual(f.exact,[['context',exactScope],['plan',exactScope],['context',exactScope]]);
  transient=false;
  const ready=await f.render(date);
  assert.match(ready,/Class · Geometry/);
  assert.match(ready,/Latest saved draft · Revision 1/);
  assert.match(ready,/Compare sets/);
  assert.match(ready,/data-draft-revision="1"/);
  assert.deepEqual(f.exact,[['context',exactScope],['plan',exactScope],['context',exactScope],['context',exactScope],['plan',exactScope]]);
});

test('a confirmed no-draft state uses only the reproved ability, not the initial draft permission',async()=>{
  let count=0;
  const f=await pickerFixture(period,{editable:true,editorProbe:true,contextResult:row=>Response.json({...row,canDraft:++count===1})});
  const html=await f.render(date);
  assert.match(html,/No saved draft is available/);
  assert.match(html,/current authorization does not allow drafting/);
  assert.doesNotMatch(html,/Synthetic draft editor/);
  assert.deepEqual(f.exact,[['context',exactScope],['plan',exactScope],['context',exactScope]]);
  const authorized=await pickerFixture(period,{editable:true,editorProbe:true});
  assert.match(await authorized.render(date),/data-draft-revision="0"/);
  assert.deepEqual(authorized.exact,[['context',exactScope],['plan',exactScope],['context',exactScope]]);
});

test('an exact dated lesson opens just that class day in a new tab without changing the draft or fetching the agenda',async()=>{
  const f=await pickerFixture(period,{agendaRead:true,editable:true,editorProbe:true,planResult:()=>Response.json(storedPlan)});
  const html=await f.render(date);
  const found=html.match(/<a\b[^>]*href="([^"]*\/academics\/class-agenda\?[^"]+)"[^>]*>/);
  assert.ok(found);
  assert.match(found[0],/target="_blank"/);
  assert.match(found[0],/rel="noopener noreferrer"/);
  assert.match(html,/data-draft-revision="1"/);
  const url=new URL(found[1].replaceAll('&amp;','&'),'https://eduverse.test');
  assert.equal(url.pathname,'/workspace/'+school+'/academics/class-agenda');
  assert.deepEqual([...url.searchParams.keys()],['selection','view','on']);
  assert.equal(url.searchParams.get('view'),'day');
  assert.equal(url.searchParams.get('on'),date);
  for(const privateValue of [period.year,period.cls,period.period,storedPlan.objective])assert.equal(url.href.includes(privateValue),false);
  assert.deepEqual(await f.openAgenda(url.searchParams.get('selection')??''),{school,year:period.year,cls:period.cls});
  assert.deepEqual(f.exact,[['context',exactScope],['plan',exactScope]]);
});

test('assigned-only, invalid, and unverified dated lesson views do not offer the agenda shortcut',async()=>{
  const denied=await pickerFixture(period,{planResult:()=>Response.json(storedPlan)});
  assert.doesNotMatch(await denied.render(date),/academics\/class-agenda/);
  const invalid=await pickerFixture(period,{agendaRead:true});
  assert.doesNotMatch(await invalid.render('2026-11-26'),/academics\/class-agenda/);
  assert.deepEqual(invalid.exact,[]);
  const incomplete=await pickerFixture(period,{agendaRead:true,planResult:()=>Response.json(storedPlan,{status:206})});
  assert.doesNotMatch(await incomplete.render(date),/academics\/class-agenda/);
  assert.deepEqual(incomplete.exact,[['context',exactScope],['plan',exactScope]]);
});
