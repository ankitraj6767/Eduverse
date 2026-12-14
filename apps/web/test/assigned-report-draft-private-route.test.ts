import {test} from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {compileFunction} from 'node:vm';
import ts from 'typescript';
import type {AssignedDraftSelection} from '../lib/assigned-report-draft-wire.ts';

const id = (n:number) => '97ca2295-88fb-4723-b195-'+String(n).padStart(12,'0');
const exact:AssignedDraftSelection = {schoolId:id(1),yearId:id(2),termId:id(3),classId:id(4),studentId:id(5),
  cardId:id(6),currentDraftVersion:2,reviewRevision:0};
const selected = {step:'preview',exact};
const approval = 'reports.cards.approve';

class FixtureApiError extends Error { readonly status:number; constructor(status:number){super('fixture response');this.status=status;} }

type Scenario = {
  selection?:{step:string;exact:AssignedDraftSelection}|null;
  sessions?:Array<string|null>;
  permission?:Array<boolean>;
  exactError?:number;
  startPreview?:()=>Promise<void>;
};
function fixture(options:Scenario={}) {
  const src = new URL('../app/workspace/[schoolId]/assigned-report-drafts/preview/route.ts',import.meta.url);
  const compiled = ts.transpileModule(readFileSync(src,'utf8'),{
    compilerOptions:{module:ts.ModuleKind.CommonJS,target:ts.ScriptTarget.ES2022},fileName:src.pathname,
  });
  const trace:Array<unknown> = [];
  const fixtures = {
    '../../../../../lib/api':{
      ApiError:FixtureApiError,
      memberships:async (token:string) => {
        trace.push(['memberships',token]);
        return [{id:id(1),permissions:(options.permission?.shift() ?? true) ? [approval] : ['reports.cards.publish']}];
      },
    },
    '../../../../../lib/auth':{
      sessionToken:async () => {
        trace.push('session');
        return options.sessions && options.sessions.length ? options.sessions.shift() : 'fixture-session';
      },
      key:() => new Uint8Array(32),
    },
    '../../../../../lib/assigned-report-draft-api':{
      APPROVE_ASSIGNED_REPORT:approval,
      openAssignedDraft:async (_key:Uint8Array,token:string,school:string,ticket:string) => {
        trace.push(['verifySelection',token,school,ticket]);
        if (token!=='fixture-session' || school!==id(1) || ticket!=='sealed-fixture') return null;
        return options.selection === undefined ? selected : options.selection;
      },
      assignedDraftPreview:async (token:string,proof:AssignedDraftSelection) => {
        trace.push(['exactGET',token,proof]);
        await options.startPreview?.();
        if (options.exactError) throw new FixtureApiError(options.exactError);
        return {templateLabel:'Captured fixture',sections:[],exams:[],attendance:[],teacherRemarks:null,principalRemarks:null};
      },
      temporaryAssignedDraftRead:(error:unknown) => error instanceof FixtureApiError && error.status === 503,
    },
  };
  const exports:Record<string,unknown> = {};
  compileFunction(compiled.outputText,['exports','require'])(exports,(path:keyof typeof fixtures) => {
    if (!(path in fixtures)) throw Error('Unexpected fixture module');
    return fixtures[path];
  });
  const get = exports.GET as (request:Request, context:{params:Promise<{schoolId:string}>})=>Promise<Response>;
  const invoke = (schoolId=id(1),ticket='sealed-fixture', suffix='') => get(new Request('https://fixture.example.test/draft'+suffix,
    {headers:{'X-Eduverse-Assigned-Draft':ticket}}),{params:Promise.resolve({schoolId})});
  return {trace,invoke};
}

test('explicit BFF read binds one saved draft request and private body to two current role proofs',async () => {
  const {trace,invoke} = fixture();
  const result = await invoke();
  assert.equal(result.status,200);
  assert.equal(result.headers.get('cache-control'),'private, no-store');
  assert.deepEqual(trace,['session',['verifySelection','fixture-session',id(1),'sealed-fixture'],
    ['memberships','fixture-session'],['exactGET','fixture-session',exact],'session',['memberships','fixture-session']]);
  const body = await result.text();
  assert.match(body,/Captured fixture/);
  for (const secret of [exact.studentId,exact.cardId,exact.classId,'fixture-session','sealed-fixture']) assert.ok(!body.includes(secret));
});

test('missing or different session, wrong school, stages and publish-only never open any draft',async () => {
  const cases:Array<[Scenario,string,string,string,number]> = [
    [{sessions:[null]},id(1),'sealed-fixture','',401],
    [{sessions:['another-session']},id(1),'sealed-fixture','',404],
    [{},id(9),'sealed-fixture','',404],
    [{},id(1),'swapped-ticket','',404],
    [{},id(1),'sealed-fixture','?studentId=x',404],
    [{selection:{step:'status',exact}},id(1),'sealed-fixture','',404],
    [{permission:[false]},id(1),'sealed-fixture','',404],
  ];
  for (const [options,school,ticket,query,expected] of cases) {
    const {invoke,trace}=fixture(options);
    const result=await invoke(school,ticket,query);
    assert.equal(result.status,expected);
    assert.equal(await result.text(),'');
    assert.equal(trace.some((event) => Array.isArray(event) && event[0]==='exactGET'),false);
  }
});

test('late grant and actor loss discard captured response and never repeat the preview',async () => {
  for (const options of [{permission:[true,false]},{sessions:['fixture-session','changed-session']}]) {
    let release:()=>void=()=>{};
    let started:()=>void=()=>{};
    const waiting=new Promise<void>((done)=>{release=done;});
    const entered=new Promise<void>((done)=>{started=done;});
    const {trace,invoke}=fixture({...options,startPreview:()=>{started();return waiting;}});
    const ongoing=invoke();
    await entered;
    release();
    const result=await ongoing;
    assert.equal(result.status,404);
    assert.equal(await result.text(),'');
    assert.equal(trace.filter((event)=>Array.isArray(event)&&event[0]==='exactGET').length,1);
  }
});

test('hard native denial and moved revision are not recovered through another draft request',async () => {
  for (const status of [401,403,404,409,503]) {
    const {trace,invoke}=fixture({exactError:status});
    const result=await invoke();
    assert.equal(result.status,status);
    assert.equal(await result.text(),'');
    assert.equal(trace.filter((event)=>Array.isArray(event)&&event[0]==='exactGET').length,1);
  }
});
