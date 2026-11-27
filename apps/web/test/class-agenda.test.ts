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
