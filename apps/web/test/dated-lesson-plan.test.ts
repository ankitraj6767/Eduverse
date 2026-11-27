import assert from 'node:assert/strict';
import {randomBytes} from 'node:crypto';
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
