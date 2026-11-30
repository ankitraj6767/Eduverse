import assert from 'node:assert/strict';
import {randomBytes} from 'node:crypto';
import test from 'node:test';
import {readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {compileFunction} from 'node:vm';
import {renderToStaticMarkup} from 'react-dom/server';
import ts from 'typescript';
import type {ReportAvailabilityState} from '../lib/family-report-availability-contracts.ts';
import {parseReportAvailabilityWire,REPORT_AVAILABILITY_MAX_BYTES,reportAvailabilityApiPath,reportAvailabilityReferences,reportAvailabilityScope,summarizeReportAvailability}
  from '../lib/family-report-availability-contracts.ts';
import {openReportAvailability,reportAvailabilitySessionBinding,sealReportAvailability}
  from '../lib/family-report-availability-ticket.ts';

const id=(n:number)=>'fd070000-0000-4000-8000-'+String(n).padStart(12,'0');
const schoolId=id(1),child=id(2),row={yearId:id(3),termId:id(4),version:1};
const self={mode:'student',schoolId} as const;
const linked={mode:'children',schoolId,child} as const;

test('only exact own or selected-child paths are valid, with no extra selectors',()=>{
  assert.equal(reportAvailabilityApiPath(self),'/api/v1/schools/'+schoolId+'/my-report-card-availability');
  assert.equal(reportAvailabilityApiPath(linked),reportAvailabilityApiPath(self)+'/children/'+child);
  for(const invalid of [{...self,child},{...linked,child:undefined},{...linked,childAfter:id(9)},
    {...linked,mode:'all'},{...linked,schoolId:'../foreign'},{...linked,child:'../../me'}])
    assert.equal(reportAvailabilityScope.safeParse(invalid).success,false);
});
test('bounded strict reference shape collapses to a contextual state without exposing any refs',()=>{
  assert.deepEqual(summarizeReportAvailability([]),{kind:'none'});
  assert.deepEqual(summarizeReportAvailability([row]),{kind:'available'});
  assert.deepEqual(summarizeReportAvailability(Array.from({length:20},(_,i)=>({...row,termId:id(i+20)}))),{kind:'available'});
  for(const invalid of [{items:[row]},[row,row],[{...row,studentId:child}],[{...row,studentName:'Private'}],
    [{...row,yearId:row.yearId.toUpperCase()}],[row,{...row,termId:row.termId.toUpperCase()}],
    [{...row,version:0}],[{...row,version:Number.MAX_SAFE_INTEGER+1}],
    Array.from({length:21},(_,i)=>({...row,termId:id(i+20)}))])
    assert.equal(reportAvailabilityReferences.safeParse(invalid).success,false);
});
test('selection pins exact tenant/child to original sealed cookie, not merely to the upstream token',async()=>{
  const key=randomBytes(32),original=reportAvailabilitySessionBinding('synthetic-cookie-A');
  const newSession=reportAvailabilitySessionBinding('synthetic-cookie-B');
  const ticket=await sealReportAvailability(key,original,linked);
  assert.equal(ticket.includes(child),false);
  assert.equal(ticket.includes(schoolId),false);
  assert.deepEqual(await openReportAvailability(key,original,ticket),linked);
  assert.equal(await openReportAvailability(key,newSession,ticket),null);
  assert.equal(await openReportAvailability(randomBytes(32),original,ticket),null);
  assert.equal(await openReportAvailability(key,original,ticket.slice(2)),null);
});

test('wire parser rejects stream-size equivalents, duplicate decoded keys and non-contract structure',()=>{
  const valid=JSON.stringify([row]);
  const escaped=valid.replace('"yearId"',String.raw`"\u0079earId"`);
  assert.deepEqual(parseReportAvailabilityWire(' \t'+valid+'\r\n'),{kind:'available'});
  assert.deepEqual(parseReportAvailabilityWire(escaped),{kind:'available'});
  assert.deepEqual(parseReportAvailabilityWire(' [ ] '),{kind:'none'});
  assert.deepEqual(parseReportAvailabilityWire(valid+' '.repeat(REPORT_AVAILABILITY_MAX_BYTES-valid.length)),{kind:'available'});
  for(const invalid of [
    valid.replace('"version":1','"version":2,"version":1'),
    valid.replace('"version":1',String.raw`"\u0076ersion":9,"version":1`),
    escaped.replace('"termId"',String.raw`"yea\u0072Id":"`+row.yearId+'","termId"'),
    valid.replace('"version":1','"version":1.0'),
    valid.replace('"version":1','"version":1e0'),
    valid.replace('"version":1','"version":9007199254740992'),
    valid.replace('"version":1','"version":{"version":1}'),
    valid.replace('"version":1','"version":1,"__proto__":{}'),
    valid.replace('}]','},{}]'),
    JSON.stringify([row,{...row,yearId:row.yearId.toUpperCase(),termId:row.termId.toUpperCase()}]),
    valid+'{}',
    valid+' '.repeat(REPORT_AVAILABILITY_MAX_BYTES+1-valid.length),
    '["'+ 'é'.repeat(4500) +'"]',
  ]) assert.throws(()=>parseReportAvailabilityWire(invalid));
});

test('a lost availability response replaces earlier feedback with a neutral, manually retryable result',async()=>{
  const file=new URL('../app/workspace/[schoolId]/my-report-cards/availability-check.tsx',import.meta.url);
  const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{
    fileName:file.pathname,reportDiagnostics:true,
    compilerOptions:{module:ts.ModuleKind.CommonJS,target:ts.ScriptTarget.ES2022,jsx:ts.JsxEmit.ReactJSX},
  });
  assert.deepEqual(diagnostics,[]);
  const implementation={} as typeof import('../app/workspace/[schoolId]/my-report-cards/availability-check.tsx');
  const external=createRequire(import.meta.url);
  const calls:unknown[][]=[];
  const ticket='sealed-exact-selected-child';
  let dispatch:((previous:ReportAvailabilityState,fields:FormData)=>Promise<ReportAvailabilityState>)|undefined;
  let state:ReportAvailabilityState={kind:'available'};
  let pending=false;
  compileFunction(outputText,['require','exports'])((name:string)=>{
    if(name==='react')return {
      useSyncExternalStore:()=>true,
      useActionState:(callback:typeof dispatch)=>{dispatch=callback;return [state,()=>{},pending];},
    };
    if(name==='./availability-action')return {viewReportAvailability:async (...args:unknown[])=>{
      calls.push(args);
      if(calls.length===1)throw new Error('Synthetic private transport error');
      return {kind:'none'};
    }};
    return external(name);
  },implementation);
  const render=()=>renderToStaticMarkup(implementation.ReportAvailabilityCheck({ticket,selectionDescriptionId:'released-report-selection'}));
  const noDelivery=/This check does not send a notification or mark a report as read\./;
  assert.match(render(),/Report availability was found/);
  assert.match(render(),noDelivery);
  assert.deepEqual(calls,[]);
  pending=true;
  assert.match(render(),/disabled="">Checking report availability/);
  assert.doesNotMatch(render(),/Report availability was found/);
  assert.match(render(),noDelivery);
  const fields=new FormData();
  const check=()=>{assert.ok(dispatch);return dispatch(state,fields);};
  state=await check();
  pending=false;
  assert.deepEqual(state,{kind:'unavailable'});
  const unavailable=render();
  assert.match(unavailable,noDelivery);
  assert.match(unavailable,/Report availability could not be checked. The released reports list is separate./);
  assert.doesNotMatch(unavailable,/Report availability was found|No availability was found|Synthetic private/);
  assert.match(unavailable,/<button type="submit" class="button secondary" aria-describedby="released-report-selection">Check report availability/);
  assert.deepEqual(calls,[[ticket,{kind:'available'},fields]]);
  state=await check();
  assert.match(render(),/No availability was found/);
  assert.match(render(),/Released reports may still be listed/);
  assert.match(render(),noDelivery);
  assert.deepEqual(calls,[[ticket,{kind:'available'},fields],[ticket,{kind:'unavailable'},fields]]);
});
