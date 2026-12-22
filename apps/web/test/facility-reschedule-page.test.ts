import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {compileFunction} from 'node:vm';
import {test} from 'node:test';
import {createElement,type ReactNode} from 'react';
import {renderToStaticMarkup} from 'react-dom/server';
import ts from 'typescript';
import * as contracts from '../lib/facility-reschedule-contracts.ts';
import * as tickets from '../lib/facility-reschedule-ticket.ts';
import * as facilities from '../lib/facility-contracts.ts';
import * as time from '../lib/facility-time.ts';
import * as originalTicket from '../lib/facility-ticket.ts';

const external=createRequire(import.meta.url),key=new Uint8Array(32).fill(22),token='fictional-staff-room-booker';
const id=(n:number)=>'a132f06c-8f27-4018-8000-'+String(n).padStart(12,'0');
const scope=contracts.facilityMoveScope.parse({school:id(1),category:id(2),facility:id(3),reservation:id(4)});
const source=contracts.facilityMoveInterval.parse({startsAt:'2027-11-07T01:45:00-04:00',endsAt:'2027-11-07T01:15:00-05:00',timezone:'America/New_York'});
const target=contracts.facilityMoveInterval.parse({startsAt:'2027-11-08T10:00:00+05:30',endsAt:'2027-11-08T10:30:00+05:30',timezone:'Asia/Kolkata'});
const review=contracts.facilityMoveReview.parse({originalReservationId:scope.reservation,reviewedOriginalRevision:0,source,target,fingerprint:'a'.repeat(64)});
const receipt=contracts.verifyFacilityMoveReceipt({originalReservationId:scope.reservation,destinationReservationId:contracts.facilityMoveDestinationId(review.fingerprint),source,target,destinationCancelled:true},review);
const denied=new Error('Synthetic not found');
function fixture(){
  const calls:string[]=[];
  let allowed=true,changed=false,revokeAfter=false,historical=false;
  const file=new URL('../app/workspace/[schoolId]/facilities/reschedule/page.tsx',import.meta.url);
  const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file.pathname,reportDiagnostics:true,
    compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,esModuleInterop:true,ignoreDeprecations:'6.0'}});
  assert.deepEqual(diagnostics,[]);
  const lib='../../../../../lib/';
  const deps:Record<string,unknown>={
    'next/navigation':{notFound:()=>{throw denied;},redirect:()=>{throw denied;}},
    [lib+'academic-view']:{academicView:(p:Promise<unknown>)=>p},
    [lib+'auth']:{sessionToken:async()=>token,key:()=>key},
    [lib+'facility-contracts']:facilities,
    [lib+'facility-ticket']:originalTicket,
    [lib+'facility-time']:time,
    [lib+'facility-reschedule-contracts']:contracts,
    [lib+'facility-reschedule-ticket']:tickets,
    [lib+'facility-reschedule-api']:{
      currentFacilityMoveBooker:async(_t:string,s:contracts.FacilityMoveScope)=>{calls.push('booker');assert.deepEqual(s,scope);
        return allowed?{school:{id:scope.school,displayName:'Synthetic school'},
          caps:{canBook:true,timezone:historical?'UTC':'Asia/Kolkata',schoolToday:'2027-11-01'}}:null;},
      readFacilityMoveReview:async(_t:string,s:contracts.FacilityMoveScope,old:contracts.FacilityMoveInterval,next:contracts.FacilityMoveInterval)=>{
        calls.push('review');assert.deepEqual(s,scope);assert.deepEqual(old,source);assert.deepEqual(next,target);
        if(revokeAfter)allowed=false;
        return changed?{...review,fingerprint:'b'.repeat(64)}:review;
      },
      readFacilityMoveReceipt:async(_t:string,s:contracts.FacilityMoveScope,r:contracts.FacilityMoveReview)=>{
        calls.push('receipt');assert.deepEqual(s,scope);assert.deepEqual(r,review);
        if(revokeAfter)allowed=false;return historical?receipt:null;
      }
    },
    '../../homework/frame':{HomeworkFrame:({children}:{children:ReactNode})=>children},
    '../../my-report-cards/print-controls':{RevalidatePrivatePage:()=>null},
    './forms':{FacilityMoveTimeForm:()=>createElement('form',{'aria-label':'Review replacement room time'}),
      FacilityMoveConfirmForm:({checkHref}:{checkHref:string})=>createElement('form',{'aria-label':'Confirm exact own facility reschedule'},
        createElement('a',{href:checkHref},'Check exact recorded reschedule'))}
  };
  const module={exports:{}};
  compileFunction(outputText,['require','module','exports'],{filename:file.pathname})((name:string)=>{
    if(name in deps)return deps[name];if(!name.startsWith('.'))return external(name);
    assert.fail('Uninstrumented relative module: '+name);
  },module,module.exports);
  const Page=(module.exports as typeof import('../app/workspace/[schoolId]/facilities/reschedule/page')).default;
  return {calls,change:()=>{changed=true;},revoke:()=>{revokeAfter=true;},record:()=>{historical=true;},
    render:async(q:Record<string,string>)=>renderToStaticMarkup(await Page({params:Promise.resolve({schoolId:scope.school}),searchParams:Promise.resolve(q)}))};
}
function checkLink(html:string){
  const raw=html.match(/href="([^"]+)"[^>]*>Check exact recorded reschedule<\/a>/)?.[1];assert.ok(raw);
  return new URL(raw.replaceAll('&amp;','&'),'https://test.invalid');
}
test('source selection preserves original offsets, exact native review precedes confirmation, manual check does not resubmit',async()=>{
  const f=fixture(),initial=await tickets.sealFacilityMove(key,token,{kind:'source',scope,source});
  const sourcePage=await f.render({selection:initial});
  assert.match(sourcePage,/01:45 UTC-04:00/);assert.match(sourcePage,/01:15 UTC-05:00/);
  assert.match(sourcePage,/Review replacement room time/);assert.doesNotMatch(sourcePage,/Confirm exact own facility reschedule/);
  assert.deepEqual(f.calls.splice(0),['booker']);
  const sealed=await tickets.sealFacilityMove(key,token,{kind:'review',scope,review});
  const page=await f.render({selection:sealed});
  assert.match(page,/Confirm exact own facility reschedule/);assert.match(page,/10:00 UTC\+05:30/);
  assert.deepEqual(f.calls.splice(0),['booker','review','booker']);
  const check=checkLink(page);assert.equal(check.searchParams.get('check'),'1');
  const unknown=await f.render(Object.fromEntries(check.searchParams));
  assert.match(unknown,/could not be verified/);assert.doesNotMatch(unknown,/<form/);
  assert.deepEqual(f.calls.splice(0),['booker','receipt','booker']);
  f.record(); // Current school zone UTC, historical room offsets unchanged.
  const historical=await f.render(Object.fromEntries(check.searchParams));
  assert.match(historical,/exact recorded reschedule is verified/);assert.match(historical,/cancellation of the replacement/);
  assert.match(historical,/01:45 UTC-04:00/);assert.match(historical,/10:00 UTC\+05:30/);
  assert.doesNotMatch(historical,/<form/);assert.deepEqual(f.calls.splice(0),['booker','receipt','booker']);
});
test('changed native fingerprint and authority loss after exact read never offer confirmation',async()=>{
  const selection=await tickets.sealFacilityMove(key,token,{kind:'review',scope,review}),f=fixture();f.change();
  const html=await f.render({selection});
  assert.match(html,/No confirmation is available/);assert.doesNotMatch(html,/<form|01:45 UTC-04:00/);
  const lost=fixture();lost.revoke();
  await assert.rejects(lost.render({selection}),denied);assert.deepEqual(lost.calls,['booker','review','booker']);
});
