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

async function pickerFixture(period:LessonPeriodChoice,{permitted=true,wrongActor=false}:{permitted?:boolean;wrongActor?:boolean}={}){
  const entry=new URL('../app/workspace/[schoolId]/timetable/lesson-plan/page.tsx',import.meta.url);
  const {outputText,diagnostics}=ts.transpileModule(readFileSync(entry,'utf8'),{fileName:entry.pathname,reportDiagnostics:true,
    compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,esModuleInterop:true}});
  assert.deepEqual(diagnostics,[]);
  const key=randomBytes(32),actor='synthetic-lesson-teacher';
  const selection=await sealLessonSelection(key,wrongActor?'different-synthetic-teacher':actor,{kind:'period',period});
  const notFound=new Error('Synthetic denied');
  const exact:unknown[]=[];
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
    '../../../../../lib/dated-lesson-plan-api':{
      async getLessonPlanContext(token:string,scope:contracts.LessonDatedScope){
        assert.equal(token,actor);exact.push(['context',scope]);
        return {...context,lessonOn:scope.lessonOn,canDraft:false};
      },
      async getExactLessonPlan(token:string,scope:contracts.LessonDatedScope){
        assert.equal(token,actor);exact.push(['plan',scope]);return null;
      },
    },
    '../../homework/frame':{HomeworkFrame:({children}:{children:ReactNode})=>createElement('main',null,children)},
    '../../my-report-cards/print-controls':{RevalidatePrivatePage:()=>null},
    './editor':{DatedLessonEditor:()=>assert.fail('A date chooser does not create or open an unverified draft editor')},
    './text':{LessonPlanText:()=>null},
    './lesson.module.css':{},
  };
  const external=createRequire(import.meta.url);
  const exports={} as typeof import('../app/workspace/[schoolId]/timetable/lesson-plan/page.tsx');
  compileFunction(outputText,['require','exports'])((name:string)=>Object.hasOwn(dependencies,name)?dependencies[name]:external(name),exports);
  return {exact,notFound,async render(day?:string){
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
