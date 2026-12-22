import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {compileFunction} from 'node:vm';
import {test} from 'node:test';
import {renderToStaticMarkup} from 'react-dom/server';
import type {ReactNode} from 'react';
import ts from 'typescript';
import * as contracts from '../lib/conference-reschedule-contracts.ts';
import * as tickets from '../lib/conference-reschedule-ticket.ts';
import * as originalTickets from '../lib/member-conference-ticket.ts';
import * as originalContracts from '../lib/member-conference-contracts.ts';

const external=createRequire(import.meta.url),key=new Uint8Array(32).fill(17),token='synthetic-conference-guardian';
const id=(n:number)=>'a132f04d-8f27-4018-8000-'+String(n).padStart(12,'0');
const scope=contracts.moveScope.parse({school:id(1),child:id(2),booking:id(3),slotsAfter:id(4)});
const source=contracts.moveSlot.parse({id:id(5),label:'Original private meeting',facilitatorLabel:'Synthetic educator',
  startsAt:'2027-01-10T03:30:00Z',endsAt:'2027-01-10T03:50:00Z',timezone:'Asia/Kolkata',serviceOn:'2027-01-10',localStart:'09:00',localEnd:'09:20'});
const target=contracts.moveSlot.parse({...source,id:id(6),label:'Target private meeting',startsAt:'2027-01-10T04:30:00Z',
  endsAt:'2027-01-10T04:50:00Z',localStart:'10:00',localEnd:'10:20'});
const other=contracts.moveSlot.parse({...target,id:id(7),facilitatorLabel:'Unrelated educator'});
const review=contracts.moveReview.parse({originalBookingId:scope.booking,source,target,fingerprint:'a'.repeat(64),recordedReceipt:null});
const recorded={...review,recordedReceipt:{originalBookingId:scope.booking,destinationBookingId:contracts.moveDestinationId(review.fingerprint),
  source,target,destinationCancelled:true}};
const denial=new Error('Synthetic not found');
async function selection(){
  return originalTickets.sealMemberConference(key,token,scope.school,{kind:'reservation-status',child:scope.child,booking:scope.booking,slotsAfter:scope.slotsAfter});
}
function fixture(){
  const calls:string[]=[];
  let guardian=true,afterRead=false,denyReview=false,proof:contracts.MoveReview=review;
  let currentToken=token,changeToken=false;
  const pageFile=new URL('../app/workspace/[schoolId]/my-conferences/reschedule/page.tsx',import.meta.url);
  const {outputText,diagnostics}=ts.transpileModule(readFileSync(pageFile,'utf8'),{fileName:pageFile.pathname,reportDiagnostics:true,
    compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,ignoreDeprecations:'6.0'}});
  assert.deepEqual(diagnostics,[]);
  const lib='../../../../../lib/';
  const deps:Record<string,unknown>={
    'next/navigation':{notFound:()=>{throw denial;},redirect:()=>{throw denial;}},
    [lib+'academic-view']:{academicView:(p:Promise<unknown>)=>p},
    [lib+'auth']:{sessionToken:async()=>currentToken,key:()=>key},
    [lib+'member-conference-api']:{exactActiveMemberConferenceReservation:async(_t:string,s:string,c:string,b:string)=>{
      calls.push('own');assert.deepEqual([s,c,b],[scope.school,scope.child,scope.booking]);
      return {id:scope.booking,label:source.label,facilitatorLabel:source.facilitatorLabel,startsAt:source.startsAt,endsAt:source.endsAt,
        timezone:source.timezone,active:true,canCancel:true};
    }},
    [lib+'member-conference-contracts']:originalContracts,
    [lib+'member-conference-ticket']:originalTickets,
    [lib+'conference-reschedule-contracts']:contracts,
    [lib+'conference-reschedule-ticket']:tickets,
    [lib+'conference-reschedule-api']:{
      currentConferenceGuardian:async(_t:string,s:contracts.MoveScope)=>{
        calls.push('link');assert.ok(contracts.sameScope(s,scope));
        return guardian?{school:{displayName:'Synthetic school'},child:{displayName:'Private linked child'}}:null;
      },
      availableMoveSlots:async(_t:string,s:contracts.MoveScope)=>{calls.push('slots');assert.ok(contracts.sameScope(s,scope));return [target,other];},
      readConferenceMove:async(_t:string,s:contracts.MoveScope,t:string)=>{
        calls.push('review');assert.ok(contracts.sameScope(s,scope));assert.equal(t,target.id);
        if(afterRead)guardian=false;
        if(changeToken)currentToken='changed-synthetic-token';
        if(denyReview)throw Error('Native exact same-facilitator denial');
        return proof;
      }
    },
    '../../homework/frame':{HomeworkFrame:({children}:{children:ReactNode})=>children},
    '../../my-report-cards/print-controls':{RevalidatePrivatePage:()=>null},
    './form':{}
  };
  // Render a test-only confirmation placeholder, never a real mutation.
  deps['./form']={ConferenceMoveForm:({checkHref}:{checkHref:string})=>
    external('react').createElement('form',{'aria-label':'Confirm exact conference reschedule'},
      external('react').createElement('a',{href:checkHref},'Check exact recorded move'))};
  const module={exports:{}};
  compileFunction(outputText,['require','module','exports'],{filename:pageFile.pathname})((name:string)=>{
    if(name in deps)return deps[name];
    if(!name.startsWith('.'))return external(name);
    assert.fail('Uninstrumented relative module: '+name);
  },module,module.exports);
  const Page=(module.exports as typeof import('../app/workspace/[schoolId]/my-conferences/reschedule/page')).default;
  return {calls,deny:()=>{denyReview=true;},revokeAfterReview:()=>{afterRead=true;},historical:()=>{proof=recorded;},changeTokenAfterReview:()=>{changeToken=true;},
    render:async(q:Record<string,string>)=>renderToStaticMarkup(await Page({params:Promise.resolve({schoolId:scope.school}),
      searchParams:Promise.resolve(q)}))};
}
function href(html:string,label:string){
  const a=[...html.matchAll(/<a ([^>]*)>([^<]+)<\/a>/g)].find(([, ,text])=>text===label);
  assert.ok(a);const value=a[1].match(/href="([^"]+)"/)?.[1];assert.ok(value);return new URL(value.replaceAll('&amp;','&'),'https://test.invalid');
}
test('initial bounded choice only shows existing display-label candidates and native review before confirmation',async()=>{
  const f=fixture(),s=await selection(),list=await f.render({selection:s});
  assert.match(list,/Target private meeting/);assert.doesNotMatch(list,/Unrelated educator|<form/);
  assert.deepEqual(f.calls.splice(0),['link','own','slots','link']);
  const choice=href(list,'Review replacement time');
  assert.equal(choice.pathname,'/workspace/'+scope.school+'/my-conferences/reschedule');
  assert.ok(!choice.search.includes(scope.child)&&!choice.search.includes(scope.booking));
  const detail=await f.render(Object.fromEntries(choice.searchParams));
  assert.match(detail,/Original private meeting/);assert.match(detail,/09:00/);assert.match(detail,/10:00/);
  assert.match(detail,/Confirm exact conference reschedule/);assert.deepEqual(f.calls.splice(0),['link','own','slots','review','link']);
  const check=href(detail,'Check exact recorded move');assert.equal(check.searchParams.get('check'),'1');
  f.historical();
  const historical=await f.render(Object.fromEntries(check.searchParams));
  assert.match(historical,/The exact recorded reschedule is verified/);assert.match(historical,/cancellation of the replacement/);
  assert.doesNotMatch(historical,/<form/);assert.deepEqual(f.calls.splice(0),['link','review','link']);
});
test('native scope denial and link loss after review never render confirmation or private meeting details',async()=>{
  const f=fixture(),s=await selection(),choice=href(await f.render({selection:s}),'Review replacement time');
  f.deny();const unavailable=await f.render(Object.fromEntries(choice.searchParams));
  assert.match(unavailable,/No confirmation is available/);assert.doesNotMatch(unavailable,/Original private meeting|Target private meeting|<form/);
  const revoked=fixture();revoked.revokeAfterReview();
  await assert.rejects(revoked.render(Object.fromEntries(choice.searchParams)),denial);
  assert.deepEqual(revoked.calls,['link','own','slots','review','link']);
});

test('session token change after exact review cannot render private details or confirmation',async()=>{
  const f=fixture(),s=await selection(),choice=href(await f.render({selection:s}),'Review replacement time');
  f.changeTokenAfterReview();
  await assert.rejects(f.render(Object.fromEntries(choice.searchParams)),denial);
  assert.deepEqual(f.calls.slice(-5),['link','own','slots','review','link']);
});
test('unresolved exact source on re-entry hides choices, historical check only can clear matching local claim',async()=>{
  const f=fixture(),s=await selection(),choice=href(await f.render({selection:s}),'Review replacement time');
  const detail=await f.render(Object.fromEntries(choice.searchParams));
  const check=href(detail,'Check exact recorded move');
  const selected=await tickets.openConferenceMove(key,token,scope.school,check.searchParams.get('choice')!);
  assert.ok(selected?.kind==='review');assert.ok(tickets.claimConferenceMove(token,selected));
  const reopened=await f.render({selection:s});
  assert.match(reopened,/exact conference change is unresolved/);
  assert.doesNotMatch(reopened,/Review replacement time|<form|Original private meeting|Target private meeting/);
  f.historical();
  const historical=await f.render(Object.fromEntries(check.searchParams));
  assert.match(historical,/The exact recorded reschedule is verified/);
  assert.equal(tickets.conferenceMoveBlocked(token,scope.school,scope.child,'cancel',scope.booking),false);
});
