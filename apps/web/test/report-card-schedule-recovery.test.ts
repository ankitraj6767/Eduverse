import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { test } from 'node:test';
import { compileFunction } from 'node:vm';
import { renderToStaticMarkup } from 'react-dom/server';
import { createElement, type ReactNode } from 'react';
import ts from 'typescript';

import type { ScheduleSaveState } from '../app/workspace/[schoolId]/report-cards/[yearId]/[termId]/[studentId]/review/schedule/actions.ts';
import * as draft from '../lib/report-card-draft-contracts.ts';
import * as review from '../lib/report-card-review-contracts.ts';
import * as schedule from '../lib/report-card-schedule-contracts.ts';

const external = createRequire(import.meta.url);
function load<T>(path: string, dependencies: Record<string, unknown>) {
  const source = new URL(path, import.meta.url);
  const {outputText, diagnostics} = ts.transpileModule(readFileSync(source, 'utf8'), {
    fileName: source.pathname, reportDiagnostics: true,
    compilerOptions: {module: ts.ModuleKind.CommonJS, jsx: ts.JsxEmit.ReactJSX, target: ts.ScriptTarget.ES2022},
  });
  assert.deepEqual(diagnostics, []);
  const exports = {} as T;
  compileFunction(outputText, ['require', 'exports'])((id: string) => {
    assert.ok(Object.hasOwn(dependencies, id), 'Unexpected dependency: ' + id);
    return dependencies[id];
  }, exports);
  return exports;
}

type Actions = typeof import('../app/workspace/[schoolId]/report-cards/[yearId]/[termId]/[studentId]/review/schedule/actions.ts');
type Forms = typeof import('../app/workspace/[schoolId]/report-cards/[yearId]/[termId]/[studentId]/review/schedule/forms.tsx');
const root = '../app/workspace/[schoolId]/report-cards/[yearId]/[termId]/[studentId]/review/schedule/';
const actionLib = '../../../../../../../../../lib/';
const scope = {
  schoolId:'8eca3aac-9850-4a0f-a905-623427775c4c',
  yearId:'8eca3aac-9850-4a0f-a905-623427775c4d',
  termId:'8eca3aac-9850-4a0f-a905-623427775c4e',
  studentId:'8eca3aac-9850-4a0f-a905-623427775c4f',
};
const origin = 'https://eduverse.example';
const path = '/api/v1/schools/' + scope.schoolId + '/academic-years/' + scope.yearId + '/terms/' + scope.termId +
  '/students/' + scope.studentId + '/report-card/schedule';
const publishAt = new Date(Date.now() + 5*86_400_000).toISOString().slice(0,16) + 'Z';
const prior = schedule.reportScheduleSchema.parse({
  cardVersion:2, scheduleRevision:7, state:'PENDING', publishAt:'2027-11-07T01:30:00.123450-04:00', processedAt:null,
});
const approved = review.reviewedReportSchema.parse({
  current:{id: scope.studentId, templateId: scope.termId, cardRevision:2, version:2, content:{
    studentName:'Synthetic student', classLabel:'Grade 7', section:'A', termLabel:'Term 1',templateLabel:'Test template',
    sections:[{kind:'EXAM_RESULTS', heading:'Exams'}],exams:[],attendance:[],teacherRemarks:null,principalRemarks:null,
  }},
  review:{reviewRevision:4, approvedVersion:2, releasedVersion:1},
});
const acceptedCancel = {...prior, scheduleRevision:8, state:'CANCELLED', publishAt:'2027-11-07T05:30:00.12345Z',
  processedAt:'2026-11-28T00:00:00Z'};
const acceptedReplace = {...prior, scheduleRevision:8, publishAt};
type Intent = 'save' | 'cancel';

function fields(intent: Intent, rev = 7) {
  const form = new FormData();
  for (const [k,v] of Object.entries({intent,confirm:'on',expectedScheduleRevision:String(rev),publishAt,version:'2',expectedReviewRevision:'4'})) form.set(k,v);
  return form;
}
class ApiError extends Error {
  readonly status: number;
  constructor(status: number) {super('Synthetic upstream error'); this.status = status;}
}
type Options = { grants?: string[]; signedOut?: boolean; origin?: string; unavailable?: boolean; preflightError?: Error;
  writeError?: Error; receipt?: unknown; advance?: boolean };

function fixture(options: Options = {}) {
  const reads: string[] = [], writes: unknown[][] = [], refreshed: string[] = [];
  let state: unknown = prior;
  const api = {
    ApiError,
    memberships: async () => [{id:scope.schoolId, permissions:options.grants ?? [review.REPORT_CARD_PUBLISH]}],
    async response(target: string, token: string, payload?: unknown, method='GET') {
      if (method === 'GET') {
        reads.push(target);
        if (target.endsWith('/availability')) {
          if(options.unavailable) throw new ApiError(404);
          return {json:async()=>({enabled:true})};
        }
        if (options.preflightError) throw options.preflightError;
        return {json:async()=>state};
      }
      writes.push([target,token,payload,method]);
      if (options.writeError) throw options.writeError;
      const receipt = options.receipt ?? (target.endsWith('/cancel') ? acceptedCancel : acceptedReplace);
      if (options.advance) state = receipt;
      return {json:async()=>receipt};
    },
  };
  const apiModule = load('../lib/report-card-schedule-api.ts', {
    'server-only':{}, './api':api, './report-card-draft-contracts':draft, './report-card-schedule-contracts':schedule,
  });
  const actions = load<Actions>(root+'actions.ts',{
    'next/cache':{revalidatePath:(value: string)=>refreshed.push(value)},
    'next/headers':{headers: async () => new Headers({origin:options.origin ?? origin})},
    [actionLib+'api']:api,
    [actionLib+'auth']:{appOrigin:()=>origin,sessionToken:async()=>options.signedOut ? null : 'fixture-session'},
    [actionLib+'report-card-draft-contracts']:draft,
    [actionLib+'report-card-review-api']:{reviewedReport:async()=>approved},
    [actionLib+'report-card-review-contracts']:review,
    [actionLib+'report-card-schedule-api']:apiModule,
    [actionLib+'report-card-schedule-contracts']:schedule,
  });
  return {reads,writes,refreshed,change:(intent:Intent, rev?:number)=>actions.changeReleaseSchedule(scope,fields(intent,rev))};
}

function renderForms(state:ScheduleSaveState, pending=false, loseResponse=false) {
  const invokes:FormData[]=[], inputChanges:unknown[]=[];
  let callback:((previous:ScheduleSaveState, form:FormData)=>Promise<ScheduleSaveState>)|undefined;
  let init=0;
  const forms = load<Forms>(root+'forms.tsx',{
    'react/jsx-runtime':external('react/jsx-runtime'),
    react:{
      useSyncExternalStore:()=>true,
      useState:()=>[[publishAt,true,true][init++],(next:unknown)=>inputChanges.push(next)],
      useActionState:(active:typeof callback)=>{callback=active; return [state,()=>{},pending];},
    },
    './actions':{changeReleaseSchedule:async(_scope:unknown,form:FormData)=>{ invokes.push(form); if (loseResponse) throw new Error('Synthetic browser response lost'); return {kind:'success'}; }},
    [actionLib+'report-card-schedule-contracts']:schedule,
    '../../draft.module.css':{},
  });
  const html = renderToStaticMarkup(forms.ReleaseScheduleForms({scope,reviewed:approved,schedule:prior}));
  return {html,invokes,inputChanges,queued:(value:ScheduleSaveState,intent:Intent)=>callback!(value,fields(intent))};
}
const disabledButtons = (html:string) =>
  (html.match(/<button(?=[^>]*type="submit")(?=[^>]*disabled="")[^>]*>/g) ?? []).length;

test('exact cancellation receipt accepts offset normalization, not wrong version/time/state or incomplete processing', async () => {
  const valid = fixture({advance:true});
  assert.equal((await valid.change('cancel')).kind,'success');
  assert.deepEqual(valid.writes,[[path+'/cancel','fixture-session',{expectedScheduleRevision:7},'PUT']]);
  assert.deepEqual(valid.refreshed,[schedule.reportScheduleUrl(scope)]);
  assert.equal((await valid.change('cancel')).kind,'conflict');
  assert.equal(valid.writes.length,1);
  for (const receipt of [
    {...acceptedCancel,cardVersion:1},
    {...acceptedCancel,publishAt:'2027-11-07T05:30:00.12346Z'},
    {...acceptedCancel,publishAt:'2027-11-07T01:30:00.12345-05:00'},
    {...acceptedCancel,state:'RELEASED'},
    {...acceptedCancel,processedAt:undefined},
    {...acceptedCancel,scheduleRevision:7},
  ]) {
    const f = fixture({receipt});
    assert.equal((await f.change('cancel')).kind,'unconfirmed');
    assert.equal(f.writes.length,1);
    assert.deepEqual(f.refreshed,[]);
  }
});

test('confirmed replacement keeps existing exact wire and refuses a second stale write or a wrong precise instant', async () => {
  const f = fixture({advance:true});
  assert.equal((await f.change('save')).kind,'success');
  assert.deepEqual(f.writes,[[path,'fixture-session',{publishAt,version:2,expectedReviewRevision:4,expectedScheduleRevision:7},'PUT']]);
  assert.deepEqual(f.refreshed,[schedule.reportScheduleUrl(scope)]);
  assert.equal((await f.change('save')).kind,'conflict');
  assert.equal(f.writes.length,1);
  const wrong = fixture({receipt:{...acceptedReplace,publishAt:publishAt.replace('Z',':00.00001Z')}});
  assert.equal((await wrong.change('save')).kind,'unconfirmed');
  assert.deepEqual(wrong.refreshed,[]);
});

test('unconfirmed and conflict states lock both sibling forms and suppress queued mutations until manual fresh read', async () => {
  for (const intent of ['save','cancel'] as const) {
    const f=fixture({writeError:new DOMException('Fixture timeout','TimeoutError')});
    const state=await f.change(intent);
    assert.equal(state.kind,'unconfirmed');
    assert.equal(f.writes.length,1);
    assert.deepEqual(f.refreshed,[]);
    const locked=renderForms(state);
    assert.equal(disabledButtons(locked.html),2);
    assert.equal((locked.html.match(/<fieldset[^>]*disabled=""/g) ?? []).length,2);
    assert.ok(locked.html.includes('href="'+schedule.reportScheduleUrl(scope)+'">Reload schedule</a>'));
    for (const sibling of ['save','cancel'] as const) assert.deepEqual(await locked.queued(state,sibling),state);
    assert.deepEqual(locked.invokes,[]);
  }
  const stale=await fixture({writeError:new ApiError(409)}).change('save');
  assert.equal(stale.kind,'conflict');
  const form=renderForms(stale);
  assert.equal(disabledButtons(form.html),2);
  assert.deepEqual(await form.queued(stale,'cancel'),stale);
  assert.deepEqual(form.invokes,[]);
  assert.equal(disabledButtons(renderForms({kind:'idle'},true).html),2);
  assert.equal(disabledButtons(renderForms({kind:'idle'}).html),0);
});

test('fresh authority and no confirmed write preserve known rejection, session, and feature gates', async () => {
  for (const config of [
    {grants:[draft.REPORT_CARD_APPROVE]}, {grants:[draft.REPORT_CARD_DRAFT]}, {unavailable:true}, {signedOut:true},
    {origin:'https://elsewhere.example'}, {preflightError:new ApiError(503)},
  ]) {
    const f=fixture(config);
    assert.equal((await f.change('save')).kind,'error');
    assert.deepEqual(f.writes,[]);
  }
  for (const status of [400,401,403,404]) for (const intent of ['save','cancel'] as const) {
    const f=fixture({writeError:new ApiError(status)});
    assert.equal((await f.change(intent)).kind,'error');
    assert.deepEqual(f.refreshed,[]);
  }
});

test('a browser reply loss locks both schedule controls without resending or clearing the submitted time', async () => {
  for (const intent of ['save','cancel'] as const) {
    const ready = renderForms({kind:'idle'},false,true);
    assert.equal(disabledButtons(ready.html),0);
    const lost = await ready.queued({kind:'idle'},intent);
    assert.deepEqual(lost,{kind:'unconfirmed',message:schedule.reportScheduleUnconfirmedMessage});
    assert.equal(ready.invokes.length,1);
    assert.deepEqual(ready.inputChanges,[]);
    assert.deepEqual(await ready.queued(lost,'save'),lost);
    assert.deepEqual(await ready.queued(lost,'cancel'),lost);
    assert.equal(ready.invokes.length,1);
    const blocked = renderForms(lost);
    assert.equal(disabledButtons(blocked.html),2);
    assert.ok(blocked.html.includes('href="'+schedule.reportScheduleUrl(scope)+'">Reload schedule</a>'));
  }
});

test('the staff schedule presents a terminal worker release separately from the exact current review release',async()=>{
  const historical = schedule.reportScheduleSchema.parse({...prior,state:'RELEASED',processedAt:prior.publishAt});
  for(const releasedVersion of [null,2,3]){
    const exact = review.reviewedReportSchema.parse({
      current:{...approved.current,version:3,cardRevision:3},review:{...approved.review,reviewRevision:7,releasedVersion},
    });
    const reads:string[]=[];
    const verify=(kind:string,token:string,requested:unknown)=>{
      assert.equal(token,'fixture-session');
      assert.deepEqual(requested,scope);
      reads.push(kind);
    };
    const page=load<typeof import('../app/workspace/[schoolId]/report-cards/[yearId]/[termId]/[studentId]/review/schedule/page.tsx')>(root+'page.tsx',{
      'react/jsx-runtime':external('react/jsx-runtime'),
      'next/link':({href,children}:{href:string;children:ReactNode})=>createElement('a',{href},children),
      'next/navigation':{notFound:()=>{throw new Error('Synthetic authorized route was not found');}},
      [actionLib+'academic-view']:{
        academicView:(x:Promise<unknown>)=>x,
        signedSchool:async(id:string)=>{
          assert.equal(id,scope.schoolId);
          return {school:{id,displayName:'Synthetic school',permissions:[review.REPORT_CARD_PUBLISH]},token:'fixture-session'};
        },
      },
      [actionLib+'report-card-draft-contracts']:draft,
      [actionLib+'report-card-review-contracts']:review,
      [actionLib+'report-card-review-api']:{reviewedReport:async(token:string,requested:unknown)=>{
        verify('review',token,requested);return exact;
      }},
      [actionLib+'report-card-schedule-api']:{
        reportScheduleAvailable:async(token:string,requested:unknown)=>{verify('availability',token,requested);return true;},
        reportSchedule:async(token:string,requested:unknown)=>{verify('schedule',token,requested);return historical;},
      },
      '../../../../../../homework/frame':{HomeworkFrame:({children}:{children:ReactNode})=>createElement('main',{},children)},
      '../../draft.module.css':{},
      './forms':{ReleaseScheduleForms:()=>null},
    });
    const html=renderToStaticMarkup(await page.default({params:Promise.resolve(scope)}));
    assert.deepEqual(reads,['availability','review','schedule']);
    assert.match(html,/<dt>Schedule status<\/dt><dd>Released by schedule<\/dd>/);
    assert.match(html,/<dt>Scheduled report version<\/dt><dd>Version 2<\/dd>/);
    assert.ok(html.includes('<dt>Current release in review</dt><dd>'+(releasedVersion===null?'None':'Version '+releasedVersion)+'</dd>'));
    assert.match(html,/A successful schedule does not establish whether linked users can currently view the report/);
  }
});
