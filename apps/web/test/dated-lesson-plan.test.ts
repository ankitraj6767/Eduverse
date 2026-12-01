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
  permitted=true,wrongActor=false,editable=false,planResult,contextFailure,
}:{
  permitted?:boolean;wrongActor?:boolean;editable?:boolean;planResult?:(day:string)=>Response|Error;contextFailure?:()=>Error|undefined;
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
    return {ApiError:FixtureApiError,async response(path:string,token:string){
      assert.equal(token,actor);
      assert.ok(path.startsWith(base));
      const [lessonOn,isContext]=path.slice(base.length).split('/');
      assert.ok(lessonOn && (!isContext||isContext==='context'));
      const scope={school:period.school,year:period.year,cls:period.cls,term:period.term,period:period.period,lessonOn};
      exact.push([isContext?'context':'plan',scope]);
      if(isContext){
        const error=contextFailure?.();
        if(error)throw error;
        return Response.json({...context,lessonOn,canDraft:editable});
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
        return {school:{id,displayName:'Synthetic school',permissions:permitted?['lesson_plans.assigned']:[]},token:actor};
      },
      academicView:<T>(value:Promise<T>)=>value,
    },
    '../../../../../lib/auth':{key:()=>key},
    '../../../../../lib/curriculum-contracts':{WEEKDAYS:['Monday','Tuesday','Wednesday','Thursday','Friday','Saturday','Sunday']},
    '../../../../../lib/dated-lesson-plan-contracts':contracts,
    '../../../../../lib/dated-lesson-plan-ticket':tickets,
    [lib+'dated-lesson-plan-api']:api,
    [lib+'api']:{ApiError:FixtureApiError},
    '../../homework/frame':{HomeworkFrame:({children}:{children:ReactNode})=>createElement('main',null,children)},
    '../../my-report-cards/print-controls':{RevalidatePrivatePage:()=>null},
    './editor':{DatedLessonEditor:()=>assert.fail('A date chooser does not create or open an unverified draft editor')},
    './text':{LessonPlanText:({text}:{text:{objective:string}})=>createElement('p',null,text.objective)},
    './lesson.module.css':{},
  };
  const external=createRequire(import.meta.url);
  const exports={} as typeof import('../app/workspace/[schoolId]/timetable/lesson-plan/page.tsx');
  compileFunction(outputText,['require','exports'])((name:string)=>Object.hasOwn(dependencies,name)?dependencies[name]:external(name),exports);
  return {exact,notFound,selection,async render(day?:string){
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
    assert.deepEqual(f.exact.slice(-2),[['context',scope],['plan',scope]]);
  }
  assert.equal(f.exact.length,4);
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

test('initial context failures, exact denial and malformed plan do not take the saved-draft recovery path',async()=>{
  const initial=new FixtureApiError(503);
  const contextDown=await pickerFixture(period,{contextFailure:()=>initial});
  await assert.rejects(contextDown.render(date),initial);
  assert.deepEqual(contextDown.exact,[['context',exactScope]]);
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
