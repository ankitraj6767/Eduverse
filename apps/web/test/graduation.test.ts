import assert from 'node:assert/strict';
import {randomBytes} from 'node:crypto';
import test from 'node:test';
import {graduationActions,graduationGrants,graduationPath,graduationRecord,graduationSelection,placementIsCurrent,
  sameGraduationClock, type GraduationSelection} from '../lib/graduation-contracts.ts';
import {openGraduation,sealGraduation} from '../lib/graduation-ticket.ts';

const id=(n:number)=>'e6817667-bafa-4124-86ac-'+String(n).padStart(12,'0');
const scope={schoolId:id(1),studentId:id(2)};
const source={academicYearId:id(3),classId:id(4)};
const day='2026-11-27',timezone='Asia/Kolkata';
const clock={expectedSchoolDay:day,expectedTimezone:timezone};
const dates={startsOn:'2026-07-01',endsOn:'2027-06-01'};
const labels={academicYearLabel:'Fixture year',classLabel:'Fixture class',section:'A'};

test('record read and placement authoring require independent exact permissions',()=>{
  const capability={canRead:true,canDraft:true,canRelease:true,schoolToday:day};
  assert.deepEqual(graduationGrants(['students.read','graduation.draft','graduation.read','graduation.release'],capability),
    {canRead:true,canDraft:false,canRelease:false});
  assert.deepEqual(graduationGrants(['students.read','academics.read','graduation.draft'],capability),
    {canRead:false,canDraft:true,canRelease:false});
  assert.deepEqual(graduationGrants(['academics.read','graduation.draft','graduation.read','graduation.release'],capability),
    {canRead:false,canDraft:false,canRelease:false});
  const placement={yearId:id(3),yearLabel:labels.academicYearLabel,classId:id(4),classLabel:labels.classLabel,section:'A',...dates};
  assert.equal(placementIsCurrent(placement,day),true);
  assert.equal(placementIsCurrent(placement,dates.endsOn),true);
  assert.equal(placementIsCurrent(placement,'2027-06-02'),false);
});

test('exact release authority includes both reviewed day/zone; false flags expose neither',()=>{
  const available={canRelease:true,canCancel:true,schoolToday:day,timezone};
  const unavailable={canRelease:false,canCancel:true,schoolToday:null,timezone:null};
  assert.equal(graduationActions.safeParse(available).success,true);
  assert.equal(graduationActions.safeParse(unavailable).success,true);
  assert.equal(graduationActions.safeParse({...available,timezone:null}).success,false);
  assert.equal(graduationActions.safeParse({...available,canRelease:false}).success,false);
  assert.equal(sameGraduationClock(clock,available),true);
  assert.equal(sameGraduationClock(clock,{schoolToday:day,timezone:'Asia/Singapore'}),false);
  assert.equal(sameGraduationClock(clock,{schoolToday:'2026-11-28',timezone}),false);
});

test('dated immutable records reject terminal, temporal, extra-field and action mismatches',()=>{
  const draft={id:id(5),...source,...labels,draftedOn:day,releasedOn:null,state:'DRAFT',revision:1};
  assert.deepEqual(graduationRecord.parse(draft),draft);
  assert.equal(graduationRecord.safeParse({...draft,state:'RELEASED',revision:2,releasedOn:day}).success,true);
  for(const invalid of [{...draft,person:'never'},{...draft,revision:2},{...draft,state:'RELEASED'},
    {...draft,state:'RELEASED',revision:2,releasedOn:'2026-11-26'},
    {...draft,state:'CANCELLED',revision:2,releasedOn:day}])assert.equal(graduationRecord.safeParse(invalid).success,false);
  assert.equal(graduationSelection.safeParse({kind:'release',id:id(5),revision:1}).success,false);
  assert.equal(graduationSelection.safeParse({kind:'cancel',id:id(5),revision:1}).success,true);
  assert.equal(graduationSelection.safeParse({kind:'cancel',id:id(5),revision:1,clock}).success,false);
});

test('opaque reviewed source/clock is bound to exact school, learner and actor',async()=>{
  const key=randomBytes(32);
  const selection:GraduationSelection={kind:'draft',source,clock};
  const val=await sealGraduation(key,'fixture-a',scope,selection);
  assert.equal(val.includes(source.classId),false);
  assert.equal(graduationPath(scope,val).includes(source.academicYearId),false);
  assert.deepEqual(await openGraduation(key,'fixture-a',scope,val),selection);
  assert.equal(await openGraduation(key,'fixture-a',{...scope,studentId:id(6)},val),null);
  assert.equal(await openGraduation(key,'fixture-a',{...scope,schoolId:id(6)},val),null);
  assert.equal(await openGraduation(key,'fixture-b',scope,val),null);
  assert.equal(await openGraduation(key,'fixture-a',scope,val+'corrupted'),null);
});
