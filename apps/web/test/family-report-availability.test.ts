import assert from 'node:assert/strict';
import {randomBytes} from 'node:crypto';
import test from 'node:test';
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
