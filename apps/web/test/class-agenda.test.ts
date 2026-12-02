import assert from 'node:assert/strict';
import {randomBytes} from 'node:crypto';
import test from 'node:test';
import {classAgenda,classAgendaPath,classAgendaRangeAllowed,exactClassAgenda} from '../lib/class-agenda-contracts.ts';
import {openClassAgenda,sealClassAgenda} from '../lib/class-agenda-ticket.ts';

const id=(n:number)=>'f84a0000-0000-4000-8000-'+String(n).padStart(12,'0');
const scope={school:id(1),year:id(2),cls:id(3)};
const range={from:'2026-11-27',to:'2026-11-29'};
const cal={id:id(4),title:'Synthetic shared title',kind:'EVENT',startsOn:'2026-11-20',endsOn:'2026-11-29'};
const exam={id:id(4),title:'Synthetic shared title',examOn:'2026-11-28',startsAt:'09:05',endsAt:'10:20'};
const both={...range,timezone:'Asia/Kolkata',calendar:{items:[cal],truncated:false},exams:{items:[exam],truncated:false}};

test('inclusive date range is 1–31 school-local dates entirely within the known year',()=>{
  const year={startsOn:'2026-10-01',endsOn:'2026-12-31'};
  assert.equal(classAgendaRangeAllowed(range,year),true);
  assert.equal(classAgendaRangeAllowed({from:'2026-10-01',to:'2026-10-31'},year),true);
  assert.equal(classAgendaRangeAllowed({from:'2026-10-01',to:'2026-11-01'},year),false);
  assert.equal(classAgendaRangeAllowed({from:'2026-09-30',to:'2026-10-01'},year),false);
  assert.equal(classAgendaRangeAllowed({from:'2026-11-31',to:'2026-11-29'},year),false);
  assert.equal(classAgendaRangeAllowed({from:range.to,to:range.from},year),false);
});

test('unavailable remains null, authorized-empty stays empty; same item identity in other source is allowed',()=>{
  const parsed=classAgenda.parse(both);
  assert.deepEqual(parsed,both);
  assert.equal(exactClassAgenda(parsed,range),true);
  assert.equal(parsed.calendar?.items[0].id,parsed.exams?.items[0].id);
  const partial={...both,calendar:null,exams:{items:[],truncated:false}};
  assert.deepEqual(classAgenda.parse(partial),partial);
  assert.equal(classAgenda.safeParse({...partial,calendar:undefined}).success,false);
  assert.equal(classAgenda.safeParse({...both,calendar:{...both.calendar,items:[cal,cal]}}).success,false);
});

test('exact response holds order and range and refuses unapproved fields or contradictory truncation',()=>{
  assert.equal(classAgenda.safeParse({...both,calendar:{items:[{...cal,room:'hidden'}],truncated:false}}).success,false);
  assert.equal(classAgenda.safeParse({...both,exams:{items:[{...exam,teacher:'hidden'}],truncated:false}}).success,false);
  assert.equal(classAgenda.safeParse({...both,exams:{items:[exam],truncated:true}}).success,false);
  assert.equal(classAgenda.safeParse({...both,exams:{items:[{...exam,startsAt:'25:05'}],truncated:false}}).success,false);
  assert.equal(exactClassAgenda(classAgenda.parse(both),{...range,to:'2026-11-30'}),false);
  const dates=classAgenda.parse({...both,exams:{items:[{...exam,examOn:'2026-12-01'}],truncated:false}});
  assert.equal(exactClassAgenda(dates,range),false);
  const earlier={...cal,id:id(5),startsOn:'2026-11-19'};
  const unsorted=classAgenda.parse({...both,calendar:{items:[cal,earlier],truncated:false}});
  assert.equal(exactClassAgenda(unsorted,range),false);
  const sorted=classAgenda.parse({...both,calendar:{items:[earlier,cal],truncated:false}});
  assert.equal(exactClassAgenda(sorted,range),true);
});

test('native link contains an opaque exact school/actor/class selection, not a new class identifier',async()=>{
  const key=randomBytes(32);
  const ticket=await sealClassAgenda(key,'synthetic-a',scope);
  assert.equal(classAgendaPath(scope.school,ticket).includes(scope.cls),false);
  assert.deepEqual(await openClassAgenda(key,'synthetic-a',scope.school,ticket),scope);
  assert.equal(await openClassAgenda(key,'synthetic-a',id(9),ticket),null);
  assert.equal(await openClassAgenda(key,'synthetic-b',scope.school,ticket),null);
  assert.equal(await openClassAgenda(key,'synthetic-a',scope.school,ticket+'corrupt'),null);
});

const chosenYear={startsOn:'2026-11-01',endsOn:'2027-10-31'};

test('days and weeks are civil dates, bounded by their original academic year',async()=>{
  const {classAgendaLayoutRange}=await import('../lib/class-agenda-day-week.ts');
  assert.deepEqual(classAgendaLayoutRange('day','2026-11-01',chosenYear),{from:'2026-11-01',to:'2026-11-01'});
  assert.deepEqual(classAgendaLayoutRange('week','2026-12-29',chosenYear),{from:'2026-12-29',to:'2027-01-04'});
  assert.deepEqual(classAgendaLayoutRange('week','2027-10-30',chosenYear),{from:'2027-10-30',to:'2027-10-31'});
  assert.deepEqual(classAgendaLayoutRange('week','2028-02-27',{startsOn:'2028-01-01',endsOn:'2028-12-31'}),
    {from:'2028-02-27',to:'2028-03-04'});
  assert.deepEqual(classAgendaLayoutRange('week','9999-12-31',{startsOn:'9999-01-01',endsOn:'9999-12-31'}),
    {from:'9999-12-31',to:'9999-12-31'});
  for(const rejected of [undefined,['2026-11-01'],'2026-10-31','2027-11-01','2027-02-29','2026-11-01T00:00:00Z']){
    assert.equal(classAgendaLayoutRange('week',rejected,chosenYear),null);
  }
});

test('daily exam times are preserved and each multi-day entry is displayed once with clipped dates',async()=>{
  const {arrangeClassAgendaDays}=await import('../lib/class-agenda-day-week.ts');
  const selected={from:'2026-10-31',to:'2026-11-03'};
  const multiple=classAgenda.parse({...selected,timezone:'America/New_York',
    calendar:{items:[
      {id:id(8),title:'Prior-start closure',kind:'CLOSURE',startsOn:'2026-10-29',endsOn:'2026-11-01'},
      {id:id(5),title:'Starts on this date',kind:'EVENT',startsOn:'2026-11-01',endsOn:'2026-11-01'},
      {id:id(9),title:'End beyond view',kind:'EVENT',startsOn:'2026-11-02',endsOn:'2026-11-05'},
    ],truncated:false},
    exams:{items:[{...exam,examOn:'2026-11-01',startsAt:'01:05',endsAt:'02:20'}],truncated:false}});
  assert.equal(exactClassAgenda(multiple,selected),true);
  const p=arrangeClassAgendaDays(multiple);
  assert.deepEqual(p.days.map(({date})=>date),['2026-10-31','2026-11-01','2026-11-02','2026-11-03']);
  assert.deepEqual(p.spanning.map(({from,to})=>[from,to]),[['2026-10-31','2026-11-01'],['2026-11-02','2026-11-03']]);
  assert.doesNotMatch(JSON.stringify(p),/2026-10-29|2026-11-05/);
  assert.equal(p.days[1].dated[0].title,'Starts on this date');
  assert.equal(p.days[1].timed[0].startsAt,'01:05');
  assert.equal(p.days[0].hasSpan,true);
});

test('only two independently complete sources permit a verified-empty school day',async()=>{
  const {arrangeClassAgendaDays}=await import('../lib/class-agenda-day-week.ts');
  const date={from:'2026-11-30',to:'2026-11-30'};
  const yes={items:[],truncated:false};
  const half=arrangeClassAgendaDays(classAgenda.parse({...date,timezone:'Asia/Kolkata',calendar:yes,exams:null}));
  assert.equal(half.exams,'unavailable');
  assert.equal(half.days[0].availability,'unknown');
  const noEntries=arrangeClassAgendaDays(classAgenda.parse({...date,timezone:'Asia/Kolkata',calendar:yes,exams:yes}));
  assert.equal(noEntries.days[0].availability,'verifiedEmpty');
  const truncatedRows=Array.from({length:50},(_,i)=>({...cal,id:id(i+100),startsOn:'2026-11-29',endsOn:'2026-11-29'}));
  const limited=arrangeClassAgendaDays(classAgenda.parse({from:'2026-11-29',to:date.to,timezone:'Asia/Kolkata',
    calendar:{items:truncatedRows,truncated:true},exams:yes}));
  assert.equal(limited.calendar,'limited');
  assert.equal(limited.days[0].availability,'hasEntries');
  assert.equal(limited.days[1].availability,'unknown');
});
