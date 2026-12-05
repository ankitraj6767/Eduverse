import { test } from 'node:test';
import assert from 'node:assert/strict';
import { confirmedOwnCoverProjection,coverBounds,coverChoice,exactOwnCoverPath,exactOwnCoveredPeriod,ownCoverLocatorFrom,coverPreferenceMatches,coverProfile,coverQuery,coverRangeAllowed,ownCoveredPeriod,validOwnCoverPage } from '../lib/my-timetable-cover-contracts.ts';
import { openOwnCover,sealOwnCover } from '../lib/my-timetable-cover-ticket.ts';
const school='4b015a56-bceb-48ae-bdcd-536e529ee9e6';
const other='18fb5383-c059-4782-b33f-052a73d8f850';
const id='770d154f-abbc-4fd5-b908-000000000001';
const day='2026-11-27';
const raw={id,coverOn:day,startsAt:'08:35',endsAt:'09:20',timezone:'Asia/Kolkata',subjectLabel:'Synthetic mathematics',classLabel:'Synthetic class'};
test('overlay range is at most 31 inclusive and bounded by the school clock only',()=>{
  assert.deepEqual(coverBounds(day),{min:'2026-10-28',max:'2026-12-27'});
  assert.equal(coverRangeAllowed({from:'2026-10-28',to:day},day),true);
  assert.equal(coverRangeAllowed({from:'2026-10-28',to:'2026-11-28'},day),false);
  assert.equal(coverRangeAllowed({from:'2026-12-27',to:'2026-12-28'},day),false);
  assert.equal(coverQuery.safeParse({from:day,to:day,yearId:id}).success,false);
});
test('exact own overlay is only class/subject/date/time and the recorded zone, without scope expansion',()=>{
  const parsed=ownCoveredPeriod.parse({...raw,yearId:id,classId:id,teacherName:'ignored',leaveReason:'ignored'});
  assert.deepEqual(parsed,raw);
  assert.equal(ownCoveredPeriod.safeParse({...raw,endsAt:'07:30'}).success,false);
  assert.equal(validOwnCoverPage([parsed],{from:day,to:day}),true);
  assert.equal(validOwnCoverPage([parsed],{from:day,to:day},id),false);
});
test('consent review has an exact prior state and is opaque and bound to current school and session',async()=>{
  const current=coverProfile.parse({id,label:'Private label',enabled:true});
  assert.equal(coverPreferenceMatches(current,id,true),true);
  assert.equal(coverPreferenceMatches(current,id,false),false);
  assert.equal(coverProfile.safeParse({id:null,label:null,enabled:true}).success,false);
  const view={kind:'confirm',expectedId:id,expectedEnabled:true,desired:false} as const;
  assert.equal(coverChoice.safeParse({...view,desired:true}).success,false);
  const key=new Uint8Array(32).fill(73);
  const ticket=await sealOwnCover(key,'one',school,view);
  assert.ok(!ticket.includes(id));
  assert.deepEqual(await openOwnCover(key,'one',school,ticket),view);
  assert.equal(await openOwnCover(key,'two',school,ticket),null);
  assert.equal(await openOwnCover(key,'one',other,ticket),null);
});

test('the exact confirmed point binds all 9 original locator values without projecting internal scope',()=>{
  const exact={...raw,yearId:id,classId:id,termId:id,periodId:id};
  const selected=ownCoverLocatorFrom(exactOwnCoveredPeriod.parse(exact));
  assert.deepEqual(confirmedOwnCoverProjection(exact,selected),raw);
  const path=exactOwnCoverPath(school,selected);
  assert.equal(path,'/api/v1/schools/'+school+'/my-timetable-substitutions/occurrences/'+
    [id,id,id,id,day,id].join('/'));
  for(const key of ['id','yearId','classId','termId','periodId','coverOn','startsAt','endsAt','timezone'] as const){
    const bad=key==='coverOn'?'2026-11-28':key==='startsAt'?'08:36':key==='endsAt'?'09:21':key==='timezone'?'UTC':other;
    assert.equal(confirmedOwnCoverProjection({...exact,[key]:bad},selected),null,key);
  }
  assert.equal(confirmedOwnCoverProjection({...exact,ownerSubject:'not an output field'},selected),null);
});
test('point selection sealing binds school and session and cannot authorize a preference write',async()=>{
  const selected=ownCoverLocatorFrom(exactOwnCoveredPeriod.parse({...raw,yearId:id,classId:id,termId:id,periodId:id}));
  const choice={kind:'point' as const,locator:selected};
  const key=new Uint8Array(32).fill(74);
  const ticket=await sealOwnCover(key,'one',school,choice);
  assert.ok(!ticket.includes(id));
  assert.deepEqual(await openOwnCover(key,'one',school,ticket),choice);
  assert.equal(await openOwnCover(key,'two',school,ticket),null);
  assert.equal(await openOwnCover(key,'one',other,ticket),null);
  assert.equal(coverChoice.safeParse({...choice,expectedEnabled:true,desired:false}).success,false);
  assert.equal(coverChoice.safeParse({kind:'confirm',locator:selected}).success,false);
});

test('one-day URL accepts only one exact school date without a caller-selected identity',()=>{
  assert.equal(coverQuery.safeParse({on:day}).success,true);
  for(const value of [{on:'2026-02-30'},{on:[day,day]},{on:day,from:day,to:day},
    {on:day,staffId:id},{on:day,after:id}]){
    assert.equal(coverQuery.safeParse(value).success,false);
  }
});

test('exact point can retain only its own earlier list cursor and dates inside its encrypted selection',async()=>{
  const selected=ownCoverLocatorFrom(exactOwnCoveredPeriod.parse({...raw,yearId:id,classId:id,termId:id,periodId:id,
    id:'770d154f-abbc-4fd5-b908-000000000002'}));
  const range={from:day,to:day};
  const choice={kind:'point' as const,locator:selected,returnTo:{range,after:id}};
  const key=new Uint8Array(32).fill(75);
  const ticket=await sealOwnCover(key,'one',school,choice);
  assert.ok(!ticket.includes(id)&&!ticket.includes(day));
  assert.deepEqual(await openOwnCover(key,'one',school,ticket),choice);
  assert.equal(await openOwnCover(key,'two',school,ticket),null);
  assert.equal(await openOwnCover(key,'one',other,ticket),null);
  assert.equal(coverChoice.safeParse({...choice,returnTo:{range:{from:'2026-11-28',to:'2026-11-28'},after:id}}).success,false);
  assert.equal(coverChoice.safeParse({...choice,returnTo:{range,after:selected.id}}).success,false);
  assert.equal(coverChoice.safeParse({...choice,returnTo:{range,after:id,href:'https://invalid.example/'}}).success,false);
});
