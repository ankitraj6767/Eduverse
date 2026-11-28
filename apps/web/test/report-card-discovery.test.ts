import { test } from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {compileFunction} from 'node:vm';
import ts from 'typescript';
import * as discovery from '../lib/report-card-discovery-contracts.ts';
import { reportCardCohortSchema, reportCardDiscoveryQuery, reportCardDiscoveryUrl, reportCardRosterRowSchema } from '../lib/report-card-discovery-contracts.ts';

const yearId = '34f5f2c8-2150-4499-ac5d-13715ae96e2f';
const termId = '1d7defc2-9b5b-4008-8c1f-d41deea0db93';
const classId = '79e0852f-f4c1-433f-a222-8bf7426be438';
const cursor = termId + '~' + classId;

test('scoped report-class choices use canonical paired cursors and reject coordinate tampering', () => {
  const value = { cursor, yearId, yearLabel: '2026', termId, termLabel: 'Term One', classId, classLabel: 'Grade 7', section: 'A' };
  assert.deepEqual(reportCardCohortSchema.parse({ ...value, roster: ['private data'] }), value);
  assert.equal(reportCardCohortSchema.safeParse({ ...value, classId: yearId }).success, false);
  for (const cohort of [cursor.toUpperCase(), termId + '/' + classId, termId + '~../private', [cursor]])
    assert.equal(reportCardDiscoveryQuery.safeParse({ cohort }).success, false);
  assert.equal(reportCardDiscoveryQuery.safeParse({ after: yearId }).success, false);
  assert.equal(new URL(reportCardDiscoveryUrl(yearId, { cohort: cursor }), 'https://eduverse.example.test').searchParams.get('cohort'), cursor);
});
test('report roster adapters never expose contact information or student numbers', () => {
  assert.deepEqual(reportCardRosterRowSchema.parse({ studentId: yearId, studentName: 'Fixture Student', number: 'ignore', email: 'ignore' }),
    { studentId: yearId, studentName: 'Fixture Student' });
});

const external=createRequire(import.meta.url);
const id=(n:number)=>'aa43172d-39c6-46bc-843c-'+String(n).padStart(12,'0');
const tenant=id(1),actor='fixture-scoped-reviewer';
const pair=(term:number,cls:number)=>id(term)+'~'+id(cls);
const cohort=(term:number,cls:number)=>discovery.reportCardCohortSchema.parse({
  cursor:pair(term,cls),yearId,yearLabel:'Synthetic year',termId:id(term),termLabel:'Synthetic term',
  classId:id(cls),classLabel:'Synthetic class',section:'A',
});
const student=(studentId:string)=>({studentId,studentName:'Synthetic learner'});
function scopedReader(payload:unknown){
  const file=new URL('../lib/report-card-discovery-api.ts',import.meta.url);
  const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file.pathname,reportDiagnostics:true,
    compilerOptions:{module:ts.ModuleKind.CommonJS,target:ts.ScriptTarget.ES2022}});
  assert.deepEqual(diagnostics,[]);
  const calls:unknown[][]=[];
  const api={} as typeof import('../lib/report-card-discovery-api.ts');
  compileFunction(outputText,['require','exports'])((name:string)=>{
    if(name==='server-only')return {};
    if(name==='./report-card-discovery-contracts')return discovery;
    if(name==='./api')return {response:async (...args:unknown[])=>{calls.push(args);return Response.json(payload);}};
    return external(name);
  },api);
  return {api,calls};
}
test('the actual cohort reader rejects repeated or reversed composite cursors and accepts strict tuple progression',async()=>{
  const after=pair(10,50);
  const good=[cohort(10,51),cohort(11,3),cohort(12,1)];
  for(const rows of [[cohort(10,50)], [cohort(10,49)], [cohort(11,3),cohort(10,51)],
    [cohort(11,3),cohort(11,3)]]){
    const f=scopedReader(rows);
    await assert.rejects(f.api.reportCardCohorts(actor,tenant,after));
    assert.equal(f.calls.length,1);
  }
  for(const rows of [[],good]){
    const f=scopedReader(rows);
    assert.deepEqual(await f.api.reportCardCohorts(actor,tenant,after),rows);
    assert.deepEqual(f.calls,[['/api/v1/schools/'+tenant+'/report-card-cohorts?'+new URLSearchParams({limit:'25',after}),actor]]);
  }
});
test('the exact student roster reader rejects replay and reversed pages even at the lookahead boundary',async()=>{
  const after=id(100).toUpperCase(),target=cohort(10,50);
  const valid=Array.from({length:25},(_,i)=>student(id(i+101)));
  for(const rows of [[student(id(100))],[student(id(99))],[student(id(103)),student(id(102))],
    [...valid.slice(0,24),student(id(101).toUpperCase())]]){
    const f=scopedReader(rows);
    await assert.rejects(f.api.reportCardRoster(actor,tenant,target,after));
    assert.equal(f.calls.length,1);
  }
  const f=scopedReader(valid);
  assert.deepEqual(await f.api.reportCardRoster(actor,tenant,target,after),valid);
  const path='/api/v1/schools/'+tenant+'/academic-years/'+yearId+'/terms/'+target.termId+'/classes/'+target.classId+
    '/report-card-roster?'+new URLSearchParams({limit:'25',after});
  assert.deepEqual(f.calls,[[path,actor]]);
});
