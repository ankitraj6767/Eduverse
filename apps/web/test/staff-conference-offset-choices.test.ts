import assert from 'node:assert/strict';
import {test} from 'node:test';
import {existsSync,readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {dirname,resolve} from 'node:path';
import {fileURLToPath} from 'node:url';
import {compileFunction} from 'node:vm';
import {createElement} from 'react';
import {renderToStaticMarkup} from 'react-dom/server';
import ts from 'typescript';
import * as contracts from '../lib/staff-conference-contracts.ts';

const web=fileURLToPath(new URL('../',import.meta.url));
const external=createRequire(import.meta.url);
const year={startsOn:'2026-01-01',endsOn:'2026-12-31'};
const scope={school:'af7a937b-8ece-4567-80f7-000000000001',year:'af7a937b-8ece-4567-80f7-000000000002',
  cls:'af7a937b-8ece-4567-80f7-000000000003'};
const now=Date.parse('2026-11-01T00:00:00Z');

test('actual assigned-class plan form exposes an explicit local offset check without preselecting or sending',()=>{
  const files=new Map<string,Record<string,unknown>>();
  const load=(file:string):Record<string,unknown>=>{
    const prior=files.get(file);if(prior)return prior;
    const compiled=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,compilerOptions:{
      target:ts.ScriptTarget.ES2022,module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,esModuleInterop:true,
      ignoreDeprecations:'6.0'}});
    assert.deepEqual(compiled.diagnostics,[]);
    const module={exports:{}};files.set(file,module.exports);
    const unavailable=()=>assert.fail('Rendering the local planner must submit nothing');
    compileFunction(compiled.outputText,['require','module','exports'],{filename:file})((name:string)=>{
      if(name.endsWith('.module.css'))return {};
      if(name==='./actions')return {planReviewedConference:unavailable,changeReviewedConference:unavailable};
      if(!name.startsWith('.'))return external(name);
      const path=resolve(dirname(file),name);
      const resolved=[path,path+'.ts',path+'.tsx'].find(existsSync);
      if(!resolved)throw new Error('Unexpected local fixture import: '+name);
      return load(resolved);
    },module,module.exports);
    return module.exports;
  };
  const {PlanOwnConferenceForm}=load(resolve(web,'app/workspace/[schoolId]/conference-slots/forms.tsx')) as
    typeof import('../app/workspace/[schoolId]/conference-slots/forms');
  const html=renderToStaticMarkup(createElement(PlanOwnConferenceForm,{scope,timezone:'America/New_York',
    audience:'Synthetic exact class',url:'/synthetic',year,now}));
  assert.match(html,/<button[^>]+type="button"[^>]+disabled[^>]*>Check school-time offsets<\/button>/);
  assert.match(html,/<input[^>]+name="startOffset"[^>]+value=""/);
  assert.match(html,/<input[^>]+name="endOffset"[^>]+value=""/);
  assert.doesNotMatch(html,/occurrence\)<\/button>|name="confirmed"/);
  assert.match(html,/<button[^>]+disabled[^>]*>Plan reviewed slot<\/button>/);
});

test('school offset candidates are ordered by real instant in one-hour and half-hour repeated times',()=>{
  for(const [zone,day,time,early,late] of [
    ['America/New_York','2026-11-01','01:40','-04:00','-05:00'],
    ['Australia/Lord_Howe','2026-04-05','01:45','+11:00','+10:30'],
  ]){
    const choices=contracts.conferenceOffsetChoices(day,time,zone);
    assert.deepEqual(choices,[{offset:early,instant:Date.parse(day+'T'+time+':00'+early)},
      {offset:late,instant:Date.parse(day+'T'+time+':00'+late)}]);
    assert.ok(choices![0]!.instant<choices![1]!.instant);
  }
});
test('gaps, malformed civil inputs, and invalid school zones cannot be mistaken for a usable offset',()=>{
  assert.deepEqual(contracts.conferenceOffsetChoices('2026-03-08','02:15','America/New_York'),[]);
  assert.deepEqual(contracts.conferenceOffsetChoices('2026-10-04','02:15','Australia/Lord_Howe'),[]);
  assert.equal(contracts.conferenceOffsetChoices('2026-05-02','24:00','Europe/Paris'),null);
  assert.equal(contracts.conferenceOffsetChoices('2026-02-29','09:00','Europe/Paris'),null);
  assert.equal(contracts.conferenceOffsetChoices('2026-05-02','09:00','invalid/School_Zone'),null);
});
test('fall-back start and end are independent; previous or next UTC dates never change the school date',()=>{
  const zone='America/New_York',day='2026-11-01';
  const start=contracts.conferenceOffsetChoices(day,'01:50',zone)![0]!;
  const end=contracts.conferenceOffsetChoices(day,'01:10',zone)![1]!;
  const parsed=contracts.conferencePlanForm.parse({label:'Synthetic',facilitatorLabel:'Fictional instructor',
    day,start:'01:50',end:'01:10',startOffset:start.offset,endOffset:end.offset});
  const plan=contracts.conferencePlanForSchool(parsed,zone,year,now);
  assert.ok(plan);
  assert.equal(Date.parse(plan.endsAt)-Date.parse(plan.startsAt),20*60_000);
  const utc=contracts.conferenceOffsetChoices('2026-12-14','00:05','Pacific/Kiritimati');
  assert.deepEqual(utc,[{offset:'+14:00',instant:Date.parse('2026-12-13T10:05:00Z')}]);
  assert.deepEqual(contracts.conferenceOffsetChoices('2026-12-14','09:00','Asia/Kathmandu'),
    [{offset:'+05:45',instant:Date.parse('2026-12-14T03:15:00Z')}]);
});

test('checking both offsets requires two valid civil times and keeps opposite fold choices independent',()=>{
  assert.equal(contracts.conferenceOffsetChoicePair('2026-11-01','01:40','','America/New_York'),null);
  assert.equal(contracts.conferenceOffsetChoicePair('2026-11-01','01:40','01:10','invalid/School_Zone'),null);
  const pair=contracts.conferenceOffsetChoicePair('2026-11-01','01:40','01:10','America/New_York');
  assert.deepEqual(pair?.start.map(choice=>choice.offset),['-04:00','-05:00']);
  assert.deepEqual(pair?.end.map(choice=>choice.offset),['-04:00','-05:00']);
  assert.ok(pair!.start[0]!.instant<pair!.end[1]!.instant);
});

test('deferred manual checks cancel invalid or superseded work even if a stale timer runs',()=>{
  const queued:(()=>void)[]=[],delays:number[]=[],cancels:number[]=[],reads:string[]=[],published:string[]=[];
  const defer=(run:()=>void,ms:number)=>{
    delays.push(ms);const at=queued.push(run)-1;
    return ()=>{cancels.push(at);};
  };
  const run=(key:string)=>contracts.scheduleConferenceOffsetProof(()=>{reads.push(key);return key;},
    key=>published.push(key),defer);
  const first=run('A:first');
  first();
  const second=run('B');
  second();
  const third=run('A:new');
  assert.deepEqual(reads,[]);
  queued[0]!();queued[1]!();
  assert.deepEqual(reads,[]);
  assert.deepEqual(published,[]);
  queued[2]!();
  assert.deepEqual(delays,[180,180,180]);
  assert.deepEqual(cancels,[0,1]);
  assert.deepEqual(reads,['A:new']);
  assert.deepEqual(published,['A:new']);
  third();
});
