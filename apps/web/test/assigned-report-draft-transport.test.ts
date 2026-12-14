import {test} from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {compileFunction} from 'node:vm';
import {createRequire} from 'node:module';
import ts from 'typescript';
import * as wire from '../lib/assigned-report-draft-wire.ts';

const requireLive = createRequire(import.meta.url);
const id = (n:number) => '97ca2295-88fb-4723-b195-'+String(n).padStart(12,'0');
const schoolId=id(1), cohort={schoolId,yearId:id(2),termId:id(3),classId:id(4)};
const learner={...cohort,studentId:id(5)};
const exact={...learner,cardId:id(9),currentDraftVersion:2,reviewRevision:4};
const position={cohortsAfter:id(6)+'~'+id(7),learnersAfter:id(8)};
const content={templateLabel:'Captured report', sections:[{kind:'TEACHER_REMARKS',heading:'Teacher remarks'}],
  exams:[],attendance:[],teacherRemarks:'Captured note',principalRemarks:null};
const key = new Uint8Array(32).fill(17);
class FixtureError extends Error { readonly status:number; constructor(status:number){super('fixture status');this.status=status;} }

type Api = typeof import('../lib/assigned-report-draft-api');
function fixture(respond:(url:URL)=>unknown) {
  const src=new URL('../lib/assigned-report-draft-api.ts',import.meta.url);
  const compiled=ts.transpileModule(readFileSync(src,'utf8'),{fileName:src.pathname,compilerOptions:{
    module:ts.ModuleKind.CommonJS,target:ts.ScriptTarget.ES2022,
  }});
  const trace:Array<{url:URL, options:RequestInit}>=[];
  const modules:Record<string,unknown>={
    'server-only':{},'node:crypto':requireLive('node:crypto'),jose:requireLive('jose'),zod:requireLive('zod'),
    './api':{ApiError:FixtureError},'./assigned-report-draft-wire':wire,
  };
  const sealedExports:Record<string,unknown>={};
  const fetch=async (url:URL,options:RequestInit)=>{
    trace.push({url,options});
    const body=respond(url);
    return body instanceof Response ? body : Response.json(body,{headers:{'Cache-Control':'no-store'}});
  };
  compileFunction(compiled.outputText,['exports','require','fetch'])(sealedExports,(name:string)=>{
    if(!(name in modules)) throw Error('Unexpected import '+name);
    return modules[name];
  },fetch);
  return {api:sealedExports as unknown as Api,trace};
}

test('purpose-bound ticket maintains exact Back-position but cannot cross actor, school or altered ciphertext',async ()=>{
  const {api,trace}=fixture(()=>{throw new Error('No upstream request');});
  const status = {step:'status',learner,...position} as const;
  const ticket=await api.sealAssignedDraft(key,'one-session',status);
  assert.deepEqual(await api.openAssignedDraft(key,'one-session',schoolId,ticket),status);
  assert.equal(await api.openAssignedDraft(key,'different-session',schoolId,ticket),null);
  assert.equal(await api.openAssignedDraft(key,'one-session',id(15),ticket),null);
  const slices=ticket.split('.');
  const ciphertext=slices[3];
  slices[3]=(ciphertext[0]==='A'?'B':'A')+ciphertext.slice(1);
  assert.equal(await api.openAssignedDraft(key,'one-session',schoolId,slices.join('.')),null);
  assert.ok(!ticket.includes(learner.studentId));
  assert.equal(trace.length,0);
});

test('actual native preview transport sends only its exact fixed scope and three native selection headers once',async ()=>{
  const {api,trace}=fixture(()=>({...exact,content}));
  assert.deepEqual(await api.assignedDraftPreview('one-session', exact),content);
  assert.equal(trace.length,1);
  const [{url,options}]=trace;
  assert.equal(url.pathname,'/api/v1/schools/'+schoolId+'/academic-years/'+cohort.yearId+'/terms/'+cohort.termId+
    '/classes/'+cohort.classId+'/students/'+learner.studentId+'/report-review-status/draft-preview');
  assert.equal(url.search,'');
  assert.equal(options.method,'GET');
  assert.equal(options.cache,'no-store');
  assert.equal(options.redirect,'error');
  assert.deepEqual(options.headers,{Accept:'application/json',Authorization:'Bearer one-session',
    'X-Eduverse-Report-Card':exact.cardId,'X-Eduverse-Report-Version':'2','X-Eduverse-Review-Revision':'4'});
  assert.equal(options.body,undefined);
});

test('normal assigned list parses only its exact cohort and ordered known cursor range',async ()=>{
  const last=id(29);
  const {api,trace}=fixture(()=>({...cohort,learners:[
    {studentId:last,displayName:'Synthetic learner'},
  ]}));
  assert.deepEqual(await api.assignedDraftLearners('one-session',cohort,position.learnersAfter),
    {rows:[{studentId:last,displayName:'Synthetic learner'}],next:null});
  assert.equal(trace[0].url.searchParams.get('after'),position.learnersAfter);
  assert.equal(trace[0].url.searchParams.get('limit'),'16');
  for(const wrong of [
    {...cohort,classId:id(19),learners:[{studentId:last,displayName:'Synthetic learner'}]},
    {...cohort,learners:[{studentId:position.learnersAfter,displayName:'Synthetic learner'}]},
    {...cohort,learners:[{studentId:last,displayName:'Synthetic learner'},{studentId:last,displayName:'Repeat'}]},
  ]) {
    const candidate=fixture(()=>wrong);
    await assert.rejects(candidate.api.assignedDraftLearners('one-session',cohort,position.learnersAfter),
      candidate.api.IncompleteAssignedReport);
    assert.equal(candidate.trace.length,1);
  }
});

test('the exact assigned status GET preserves separate recorded approval and release versions outside the preview ticket',async()=>{
  for(const recorded of [{approvedVersion:2,releasedVersion:1},{approvedVersion:2,releasedVersion:null},
    {approvedVersion:null,releasedVersion:null}]){
    const {api,trace}=fixture(()=>({...exact,...recorded}));
    const observed=await api.assignedDraftStatus('one-session',learner);
    assert.deepEqual(observed,{exact,recorded});
    const ticket=await api.sealAssignedDraft(key,'one-session',{step:'preview',exact:observed.exact});
    assert.deepEqual(await api.openAssignedDraft(key,'one-session',schoolId,ticket),{step:'preview',exact});
    assert.equal(trace.length,1);
    const [{url,options}]=trace;
    assert.equal(url.pathname,'/api/v1/schools/'+schoolId+'/academic-years/'+cohort.yearId+'/terms/'+cohort.termId+
      '/classes/'+cohort.classId+'/students/'+learner.studentId+'/report-review-status');
    assert.equal(url.search,'');
    assert.equal(options.method,'GET');
    assert.equal(options.cache,'no-store');
    assert.equal(options.body,undefined);
  }
});

test('contradictory review pointers stay neutral and incomplete or wrong-scope responses provide no selection',async()=>{
  for(const pointers of [{approvedVersion:1,releasedVersion:2},{approvedVersion:null,releasedVersion:1},
    {reviewRevision:0,approvedVersion:1,releasedVersion:null}]){
    const {api,trace}=fixture(()=>({...exact,...pointers}));
    const result=await api.assignedDraftStatus('one-session',learner);
    assert.equal(result.recorded,null);
    assert.equal(result.exact.cardId,exact.cardId);
    assert.equal(trace.length,1);
  }
  const good={...exact,approvedVersion:2,releasedVersion:1};
  for(const unverified of [
    {...good,classId:id(20)}, {...good,studentId:id(21)}, {...good,approvedVersion:3},
    Response.json(good,{status:206,headers:{'Cache-Control':'no-store'}}),
    Response.json(good,{headers:{'Cache-Control':'no-store','Content-Range':'items 0-0/2'}}),
  ]){
    const candidate=fixture(()=>unverified);
    await assert.rejects(candidate.api.assignedDraftStatus('one-session',learner),candidate.api.IncompleteAssignedReport);
    assert.equal(candidate.trace.length,1);
  }
});
