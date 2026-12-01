import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {test} from 'node:test';
import {compileFunction} from 'node:vm';
import * as React from 'react';
import {renderToStaticMarkup} from 'react-dom/server';
import ts from 'typescript';
import * as tripContracts from '../lib/transport-trip-contracts.ts';
import {markTripInput,permittedTripActions,staffTripPath,transitionTripInput,tripCapability,tripDetailQuery,tripListQuery,
  tripPlanningDay,tripRider,validTripMarks,validTripWindow,type TripRecord,type TripRoute} from '../lib/transport-trip-contracts.ts';
const id='836fe27e-a88d-4222-9ecf-fa8e8f5a450d',other='67535cbf-1883-4b7d-b298-0a4a7286624b';
const trip:TripRecord={id,serviceOn:'2026-11-26',direction:'PICKUP',state:'READY',revision:0};
const route:TripRoute={id:other,code:'BUS-A',label:'Fictional route',state:'PUBLISHED'};
test('school-local planning and paging date bounds are inclusive and strictly parsed',()=>{
  assert(validTripWindow('2026-11-26','2026-12-27'));
  assert(!validTripWindow('2026-11-26','2026-12-28'));
  assert(!validTripWindow('2026-11-26','2026-11-25'));
  assert(tripPlanningDay('2024-05-29','2024-02-29'));
  assert(!tripPlanningDay('2024-05-30','2024-02-29'));
  assert(!tripPlanningDay('2024-02-28','2024-02-29'));
  assert.equal(tripListQuery.safeParse({from:'2026-11-26'}).success,false);
  assert.equal(tripDetailQuery.safeParse({after:id}).success,false);
  assert.equal(staffTripPath(id,other,id,{riderAfter:other}),'/workspace/'+id+'/transport-trips/'+other+'/'+id+'?riderAfter='+other);
});
test('scoped operator can start same-day and end, but cannot cancel or start archived plans',()=>{
  assert.deepEqual(permittedTripActions(trip,route,false,'2026-11-26'),['STARTED']);
  assert.deepEqual(permittedTripActions(trip,route,false,'2026-11-27'),[]);
  assert.deepEqual(permittedTripActions(trip,{...route,state:'ARCHIVED'},true,'2026-11-26'),['CANCELLED']);
  assert.deepEqual(permittedTripActions({...trip,state:'STARTED'},route,false,'2026-11-26'),['ENDED']);
  assert.deepEqual(permittedTripActions({...trip,state:'ENDED'},route,true,'2026-11-26'),[]);
  assert.equal(tripCapability.safeParse({canRead:false,canPlan:true,schoolToday:trip.serviceOn,timezone:'UTC'}).success,false);
});
test('only direction-compatible frozen rider marks are permitted on started trips',()=>{
  assert.deepEqual(validTripMarks(trip),[]);
  assert.deepEqual(validTripMarks({...trip,state:'STARTED'}),['BOARDED','ABSENT']);
  assert.deepEqual(validTripMarks({...trip,state:'STARTED',direction:'DROP_OFF'}),['DROPPED_OFF','ABSENT']);
  assert.equal(markTripInput.safeParse({mark:'UNMARKED',expectedRevision:'0'}).success,false);
  assert.equal(markTripInput.safeParse({mark:'ABSENT',expectedRevision:'01'}).success,false);
  assert.equal(transitionTripInput.safeParse({state:'READY',expectedRevision:'0'}).success,false);
});
test('frozen rider response strips information unrelated to the exact operation',()=>{
  const rider={studentId:id,studentName:'Synthetic rider',stopLabel:'Synthetic stop',mark:'UNMARKED',revision:0};
  assert.deepEqual(tripRider.parse({...rider,gps:'drop',studentNumber:'drop',parentContact:'drop'}),rider);
});

test('the server-rendered exact trip action cannot accept a selection before client state is ready',()=>{
  const file=new URL('../app/workspace/[schoolId]/transport-trips/forms.tsx',import.meta.url);
  const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{
    fileName:file.pathname,reportDiagnostics:true,compilerOptions:{
      module:ts.ModuleKind.CommonJS,target:ts.ScriptTarget.ES2022,jsx:ts.JsxEmit.ReactJSX,ignoreDeprecations:'6.0',
    },
  });
  assert.deepEqual(diagnostics,[]);
  const require=createRequire(import.meta.url);
  const disabledFieldset=/<fieldset[^>]* disabled=""/;
  const unexpectedWrite=()=>assert.fail('Rendering the trip form must not dispatch any write');
  const props={scope:{school:id,route:other},trip,route,url:'/workspace/'+id,
    available:permittedTripActions(trip,route,true,'2026-11-25')};
  assert.deepEqual(props.available,['CANCELLED']);
  function render(snapshot:'server'|'idle'|'chosen'|'confirmed'){
    const implementation={} as typeof import('../app/workspace/[schoolId]/transport-trips/forms.tsx');
    const read=(name:string)=>{
      if(name.endsWith('.module.css'))return {};
      if(name==='./actions')return {createReviewedTrip:unexpectedWrite,saveReviewedTripState:unexpectedWrite,saveReviewedRider:unexpectedWrite};
      if(name.endsWith('/transport-trip-contracts'))return tripContracts;
      if(name==='react'){
        if(snapshot==='server')return React;
        return {...React,useSyncExternalStore:(_subscribe:unknown,client:()=>boolean)=>client(),
          useState:(initial:unknown)=>[initial===''?(snapshot==='idle'?'':'CANCELLED'):snapshot==='confirmed'],
          useActionState:()=>[{kind:'idle'},unexpectedWrite,false]};
      }
      return require(name);
    };
    compileFunction(outputText,['require','exports'],{filename:file.pathname})(read,implementation);
    return renderToStaticMarkup(React.createElement(implementation.TripStateForm,props));
  }
  const server=render('server');
  assert.match(server,disabledFieldset);
  assert.match(server,/<select name="state" required="">/);
  assert.match(server,/<option value="CANCELLED">Cancel trip<\/option>/);
  assert.doesNotMatch(server,/<option value="(?:STARTED|ENDED)"/);
  const idle=render('idle');
  assert.doesNotMatch(idle,disabledFieldset);
  assert.match(idle,/<button[^>]* disabled="">Apply trip action<\/button>/);
  const chosen=render('chosen');
  assert.match(chosen,/I confirm: Cancel this exact trip permanently\. It cannot be resumed\./);
  assert.match(chosen,/<button[^>]* disabled="">Cancel trip<\/button>/);
  assert.match(render('confirmed'),/<button type="submit" class="button secondary">Cancel trip<\/button>/);
});

test('the real plan form holds school-local inputs until hydration and reviews the selected day exactly',()=>{
  const file=new URL('../app/workspace/[schoolId]/transport-trips/forms.tsx',import.meta.url);
  const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{
    fileName:file.pathname,reportDiagnostics:true,compilerOptions:{
      module:ts.ModuleKind.CommonJS,target:ts.ScriptTarget.ES2022,jsx:ts.JsxEmit.ReactJSX,ignoreDeprecations:'6.0',
    },
  });
  assert.deepEqual(diagnostics,[]);
  const require=createRequire(import.meta.url);
  const disabledFieldset=/<fieldset[^>]* disabled=""/;
  const unexpectedWrite=()=>assert.fail('Rendering the plan form must not dispatch any write');
  function render(snapshot:'server'|'idle'|'chosen'|'confirmed'){
    const implementation={} as typeof import('../app/workspace/[schoolId]/transport-trips/forms.tsx');
    const read=(name:string)=>{
      if(name.endsWith('.module.css'))return {};
      if(name==='./actions')return {createReviewedTrip:unexpectedWrite,saveReviewedTripState:unexpectedWrite,saveReviewedRider:unexpectedWrite};
      if(name.endsWith('/transport-trip-contracts'))return tripContracts;
      if(name==='react'){
        if(snapshot==='server')return React;
        const picked=snapshot==='chosen'||snapshot==='confirmed';
        return {...React,useSyncExternalStore:(_subscribe:unknown,client:()=>boolean)=>client(),
          useState:(initial:unknown)=>[initial===trip.serviceOn?(picked?'2026-11-27':initial):
            initial===''?(picked?'DROP_OFF':initial):snapshot==='confirmed'],
          useActionState:()=>[{kind:'idle'},unexpectedWrite,false]};
      }
      return require(name);
    };
    compileFunction(outputText,['require','exports'],{filename:file.pathname})(read,implementation);
    return renderToStaticMarkup(React.createElement(implementation.PlanTripForm,
      {scope:{school:id,route:other},route,today:trip.serviceOn,url:'/workspace/'+id}));
  }
  const server=render('server');
  assert.match(server,disabledFieldset);
  assert.match(server,/<input[^>]*name="serviceOn"[^>]*>/);
  assert.match(server,/<select name="direction" required="">/);
  const idle=render('idle');
  assert.doesNotMatch(idle,disabledFieldset);
  assert.doesNotMatch(idle,/I confirm this exact route/);
  assert.match(idle,/<button[^>]* disabled="">Plan reviewed trip<\/button>/);
  const chosen=render('chosen');
  assert.match(chosen,/<strong>Review:<\/strong> Fictional route · 2026-11-27 · Drop-off/);
  assert.match(chosen,/<button[^>]* disabled="">Plan reviewed trip<\/button>/);
  assert.match(render('confirmed'),/<button type="submit" class="button primary">Plan reviewed trip<\/button>/);
});
