import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { test } from 'node:test';
import { compileFunction } from 'node:vm';
import { isValidElement, type ReactElement } from 'react';
import { renderToStaticMarkup } from 'react-dom/server';
import ts from 'typescript';
import type { AdmissionState } from '../app/workspace/[schoolId]/admissions/actions.ts';
import * as contracts from '../lib/admission-contracts.ts';
import { validatePipeline } from '../lib/admission-builder-contracts.ts';
import { admissionNextSteps } from '../lib/admission-next-steps.ts';
import { schoolIdSchema } from '../lib/contracts.ts';

const external = createRequire(import.meta.url);
function load<T>(path: string, dependencies: Record<string, unknown>, reload = () => {}, transport:unknown=fetch) {
  const source = new URL(path, import.meta.url);
  const {outputText, diagnostics} = ts.transpileModule(readFileSync(source, 'utf8'), {
    fileName: source.pathname, reportDiagnostics: true,
    compilerOptions: {module: ts.ModuleKind.CommonJS, jsx: ts.JsxEmit.ReactJSX, target: ts.ScriptTarget.ES2022},
  });
  assert.deepEqual(diagnostics, []);
  const exports = {} as T;
  compileFunction(outputText, ['require', 'exports', 'window','fetch','process'])((id: string) => {
    assert.ok(Object.hasOwn(dependencies, id), 'Unexpected dependency: ' + id);
    return dependencies[id];
  }, exports, {location: {reload}},transport,{env:{EDUVERSE_API_ORIGIN:origin}});
  return exports;
}

const root = '../app/workspace/[schoolId]/admissions/';
const school = '8eca3aac-9850-4a0f-a905-623427775c4c';
const caseId = '8bc015a5-bceb-48ae-bdcd-536e529ee9e6';
const studentId = '7b7a9b46-5215-4eca-b74e-e953c172e1a2';
const origin = 'https://eduverse.example';
const caseUrl = '/workspace/' + school + '/admissions/' + caseId;
const queueUrl = '/workspace/' + school + '/admissions';
const intakeUrl = '/api/v1/schools/' + school + '/admission-cases';
const apiUrl = intakeUrl + '/' + caseId;
const redirected = new Error('Synthetic Next redirect');
type Lane = 'move' | 'enroll';
const lanes = ['move', 'enroll'] as const;
type Reply = (lane: Lane | 'intake') => object | void;
type FixtureOptions = {
  origin?: string; signedOut?: boolean; moveStatus?: number; enrollmentStatus?: number;
  enrollmentRange?: string; enrollmentMedia?: string | null; moveBasis?: () => Response;
  moveReceipt?: () => Response;
};
const success: Reply = (lane) => lane !== 'enroll'
  ? {id: caseId, pipelineId: studentId, reference: 'FIXTURE-C', applicantName: 'Synthetic applicant',
    stageKey: 'review', stageLabel: 'Review', outcome: 'OPEN', revision: 8}
  : {caseId, studentId, studentNumber: 'QA.123', enrolledAt: '2026-11-28T00:00:00Z'};

class ApiError extends Error {
  readonly status: number;
  constructor(status: number) {super('Synthetic API error'); this.status = status;}
}

function fixture(reply: Reply, options: FixtureOptions = {}) {
  const writes: unknown[][] = [], reads: unknown[][] = [];
  const revalidations: string[] = [], redirects: string[] = [];
  const api = {ApiError, async response(path: string, token: string, input?: unknown, method?: string) {
    if (method === undefined) {
      assert.equal(path,apiUrl);
      assert.equal(input,undefined);
      reads.push([path,token]);
      return options.moveBasis?.()??Response.json(reviewedCandidate);
    }
    writes.push([path, token, input, method]);
    const lane = path === intakeUrl ? 'intake' : path.endsWith('/moves') ? 'move' : 'enroll';
    if (lane === 'move' && options.moveReceipt) return options.moveReceipt();
    const headers = new Headers();
    if (lane === 'move') headers.set('Content-Type', 'application/json');
    if (lane === 'enroll') {
      if (options.enrollmentRange) headers.set('Content-Range', options.enrollmentRange);
      if (options.enrollmentMedia !== null) headers.set('Content-Type', options.enrollmentMedia ?? 'application/json');
    }
    return {status: lane === 'move' ? options.moveStatus ?? 200 : lane === 'enroll' ? options.enrollmentStatus ?? 200 : 200,
      headers,
      json: async () => reply(lane)};
  }};
  const admissions = load('../lib/admissions.ts', {
    'server-only': {}, zod: external('zod'), './api': api, './admission-contracts': contracts, './contracts': {schoolIdSchema},
  });
  let saved:object|void;
  const marker={'X-Eduverse-Enrollment-Scope':'current-v1','Cache-Control':'no-store'};
  const sessionToken=async()=>options.signedOut?null:'fixture-token';
  const reviewed=load('../lib/reviewed-admission-enrollment.ts',{
    'server-only':{},zod:external('zod'),'./api':{ApiError,memberships:async()=>[{id:school,permissions:
      ['admissions.read','admissions.enroll','students.read','students.create']}],
    },'./auth':{sessionToken},'./admissions':{loadCase:async()=>({...reviewedCandidate,outcome:'ADMITTED',revision:7})},
    './admission-contracts':contracts,
  },()=>{},async(url:URL,request:RequestInit)=>{
    assert.equal(url.pathname,apiUrl+'/enrollment');
    assert.equal(new Headers(request.headers).get('authorization'),'Bearer fixture-token');
    assert.equal(new Headers(request.headers).get('accept'),'application/json, application/problem+json');
    if(request.method==='GET')return saved?Response.json(saved,{headers:marker}):
      Response.json({type:'about:blank',title:'Not Found',status:404,instance:url.pathname},
        {status:404,headers:{...marker,'Content-Type':'application/problem+json'}});
    assert.equal(request.method,'PUT');
    writes.push([url.pathname,'fixture-token',JSON.parse(String(request.body)),'PUT']);
    const headers=new Headers(marker),status=options.enrollmentStatus??200;
    if(options.enrollmentRange)headers.set('Content-Range',options.enrollmentRange);
    if(options.enrollmentMedia!==null)headers.set('Content-Type',options.enrollmentMedia??'application/json');
    if(status!==200||options.enrollmentRange||options.enrollmentMedia===null||
      (options.enrollmentMedia&&!options.enrollmentMedia.toLowerCase().startsWith('application/json')))
      return new Response('{}',{status,headers});
    saved=reply('enroll');
    return new Response(JSON.stringify(saved),{status,headers});
  });
  const actions = load<typeof import('../app/workspace/[schoolId]/admissions/actions.ts')>(root + 'actions.ts', {
    'next/cache': {revalidatePath: (path: string) => revalidations.push(path)},
    'next/headers': {headers: async () => new Headers({origin: options.origin ?? origin})},
    'next/navigation': {redirect: (path: string) => { redirects.push(path); throw redirected; }},
    '../../../../lib/api': api,
    '../../../../lib/auth': {appOrigin: () => origin, key: () => new Uint8Array(32),
      sessionToken: async () => options.signedOut ? null : 'fixture-token'},
    '../../../../lib/contracts': {schoolIdSchema},
    '../../../../lib/admission-contracts': contracts,
    '../../../../lib/admissions': admissions,
    '../../../../lib/reviewed-admission-enrollment': reviewed,
    '../../../../lib/admission-enrollment-check': {
      sealEnrollmentCheck: async () => { throw new Error('Legacy reload fixture without an exact check ticket'); },
    },
  });
  const update = (lane: Lane, revision = '7') => {
    const form = new FormData();
    form.set('revision', revision);
    form.set(lane === 'move' ? 'targetStage' : 'studentNumber', lane === 'move' ? 'review' : 'QA.123');
    return actions.changeAdmissionCase(school, caseId, lane, {kind: 'idle'}, form);
  };
  return {reads, writes, revalidations, redirects, actions, update};
}

type ChangeTransition = (state: AdmissionState, fields: FormData) => Promise<AdmissionState>;
function focusLifecycle() {
  const body = {}, inside = {}, outside = {};
  const document = {body, activeElement: inside};
  let focused = 0;
  const button = {focus() {focused++; document.activeElement = button;}};
  return {body, inside, outside, document, button, focused: () => focused, refs: [] as {current: unknown}[],
    form: {ownerDocument: document, contains: (node: unknown) => node === inside || node === button}};
}
function renderedForm(lane: Lane, state: AdmissionState, options: {ready?: boolean; pending?: boolean; revision?:number;
  change?: ReturnType<typeof fixture>['actions']['changeAdmissionCase'];
  stages?: Parameters<typeof import('../app/workspace/[schoolId]/admissions/forms.tsx')['AdmissionUpdateForm']>[0]['stages'];
  focus?: ReturnType<typeof focusLifecycle>;
} = {}) {
  let reloads = 0;
  let transition: ChangeTransition | undefined;
  const focus = options.focus ?? focusLifecycle();
  let hookIndex = 0;
  const effects: (() => void)[] = [];
  const forms = load<typeof import('../app/workspace/[schoolId]/admissions/forms.tsx')>(root + 'forms.tsx', {
    'react/jsx-runtime': external('react/jsx-runtime'),
    '../../../../lib/admission-contracts': contracts,
    react: {
      useSyncExternalStore: () => options.ready ?? true,
      useRef(seed: unknown) {
        const index = hookIndex++;
        return focus.refs[index] ?? (focus.refs[index] = {current: seed});
      },
      useEffect: (effect: () => void) => effects.push(effect),
      useActionState: (callback: ChangeTransition) => {
        transition = callback;
        return [state, () => {}, options.pending ?? false];
      },
    },
    './actions': {changeAdmissionCase: options.change ?? (() => { throw new Error('Fixture must not dispatch'); })},
  }, () => reloads++);
  const tree = forms.AdmissionUpdateForm({school, caseId, revision: options.revision ?? 7, operation: lane,
    stages: options.stages ?? [{key: 'review', label: 'Review', outcome: 'OPEN'}]});
  const html = renderToStaticMarkup(tree);
  const children = tree.props.children as unknown[];
  const button = children.find((element) => isValidElement(element) && element.type === 'button' &&
    ['Reload case', 'Check enrolled student'].includes(String((element as ReactElement<{children?: string}>).props.children))) as
      ReactElement<{children?: string; type: string; onClick: () => void; ref?: {current: unknown}}> | undefined;
  let prevented = false;
  (tree.props as {onSubmit?: (event: {preventDefault: () => void; currentTarget: typeof focus.form}) => void})
    .onSubmit?.({preventDefault: () => {prevented = true;}, currentTarget: focus.form});
  assert.ok(transition);
  return {html, button, reloads: () => reloads, prevented, submit: transition as ChangeTransition,
    commitFocus() {
      if (button?.props.ref) button.props.ref.current = focus.button;
      effects.forEach(effect => effect());
    },
  };
}

const disabledWrite = /<button(?=[^>]*type="submit")(?=[^>]*disabled="")[^>]*>/;

test('staff can tell apart configured decision stages by their verified consequences before submitting the exact key', async () => {
  const current = {stageKey:'intake',outcome:'OPEN'} as const;
  const definition = validatePipeline({
    label:'Synthetic decision workflow', stages:[
      {key:'intake',label:'Intake',outcome:'OPEN',entryPoint:true},
      {key:'review',label:'Review',outcome:'OPEN',entryPoint:false},
      {key:'accept',label:'Decision',outcome:'ADMITTED',entryPoint:false},
      {key:'decline',label:'Decision',outcome:'REJECTED',entryPoint:false},
      {key:'close',label:'Decision',outcome:'WITHDRAWN',entryPoint:false},
    ],
    transitions:[
      {fromStage:'intake',toStage:'review'},
      {fromStage:'intake',toStage:'accept'},
      {fromStage:'intake',toStage:'decline'},
      {fromStage:'review',toStage:'close'},
    ],
  });
  assert.ok('draft' in definition);
  const stageOptions = (grants: string[], record:{stageKey:string;outcome:'OPEN'} = current) =>
    admissionNextSteps(record,definition.draft,new Set(grants),false).stages;
  const allowed = stageOptions(['admissions.transition','admissions.decide']);
  const field = fixture(lane => ({...success(lane),stageKey:'decline',stageLabel:'Decision',outcome:'REJECTED'}));
  const form = renderedForm('move',{kind:'idle'},{stages:allowed,change:field.actions.changeAdmissionCase});
  assert.match(form.html,/<option value="review">Review<[/]option>/);
  assert.match(form.html,/<option value="accept">Decision \(final decision: Approved\)<[/]option>/);
  const rejected = form.html.match(/<option value="([^"]+)">Decision \(final decision: Rejected\)<[/]option>/);
  assert.ok(rejected,form.html);
  assert.doesNotMatch(form.html,/value="close"|Withdrawn/);

  const nonDecider = renderedForm('move',{kind:'idle'},{stages:stageOptions(['admissions.transition'])});
  assert.match(nonDecider.html,/<option value="review">Review<[/]option>/);
  assert.doesNotMatch(nonDecider.html,/Approved|Rejected|Withdrawn|value="accept"|value="decline"/);
  const later = renderedForm('move',{kind:'idle'},{stages:stageOptions(
    ['admissions.transition','admissions.decide'],{stageKey:'review',outcome:'OPEN'},
  )});
  assert.match(later.html,/<option value="close">Decision \(final decision: Withdrawn\)<[/]option>/);

  const fields = new FormData();
  fields.set('targetStage',rejected[1]);
  fields.set('revision','7');
  assert.equal((await form.submit({kind:'idle'},fields)).kind,'success');
  assert.deepEqual(field.writes,[[apiUrl+'/moves','fixture-token',{targetStage:'decline',expectedRevision:7},'POST']]);
});

test('ambiguous move or enroll acknowledgement requires a manual case read and never repeats the write', async () => {
  const failures: Reply[] = [
    () => {throw new DOMException('Private upstream error', 'TimeoutError');},
    () => {throw new ApiError(503);},
    () => ({}),
    (lane) => ({...success(lane), ...(lane === 'move' ? {id: studentId} : {caseId: studentId})}),
  ];
  for (const lane of lanes) for (const reply of failures) {
    const f = fixture(reply);
    const result = await f.update(lane);
    assert.equal(result.kind, 'unconfirmed');
    assert.match(result.message ?? '', /Reload the case and check the current status/);
    assert.doesNotMatch(result.message ?? '', /Private upstream error|Synthetic|503/);
    const out = renderedForm(lane, result);
    assert.match(out.html, /role="alert"/);
    assert.match(out.html, /<fieldset[^>]*disabled=""/);
    assert.match(out.html, disabledWrite);
    assert.equal(out.button?.props.type, 'button');
    assert.equal(out.reloads(), 0);
    out.button?.props.onClick();
    assert.equal(out.reloads(), 1);
    assert.deepEqual(f.writes, lane === 'move'
      ? [[apiUrl + '/moves', 'fixture-token', {targetStage:'review', expectedRevision:7}, 'POST']]
      : [[apiUrl + '/enrollment', 'fixture-token', {studentNumber:'QA.123', expectedRevision:7}, 'PUT']]);
    assert.deepEqual(f.revalidations, []);
  }
});

test('a same-case receipt must confirm the exact submitted student number', async () => {
  for (const studentNumber of ['QA.124', 'qa.123']) {
    const f = fixture((lane) => ({...success(lane), studentNumber}));
    const result = await f.update('enroll');
    assert.equal(result.kind, 'unconfirmed');
    assert.doesNotMatch(result.message ?? '', /QA\.124|qa\.123/);
    assert.equal(f.writes.length, 1);
    assert.deepEqual(f.revalidations, []);
    const out = renderedForm('enroll', result);
    assert.match(out.html, disabledWrite);
    assert.equal(out.button?.props.children, 'Reload case');
  }
});

test('verified enrollment stays locked and only offers a case read to find its exact linked student', async () => {
  const f = fixture(success);
  const result = await f.update('enroll');
  const out = renderedForm('enroll', result);
  assert.equal(result.kind, 'success');
  assert.match(out.html, /role="status"/);
  assert.match(out.html, disabledWrite);
  assert.equal(out.button?.props.children, 'Check enrolled student');
  assert.equal(out.button?.props.type, 'button');
  assert.equal(out.reloads(), 0);
  out.button?.props.onClick();
  assert.equal(out.reloads(), 1);
  assert.equal(f.writes.length, 1);
});

test('a queued or partial enrollment acknowledgement locks the form without claiming success or resubmitting', async () => {
  for (const flags of [{enrollmentStatus:202},{enrollmentStatus:206},{enrollmentRange:'bytes 0-20/500'}]) {
    let parsed=0;
    const f=fixture((lane)=>{parsed++;return success(lane);},flags);
    const state=await f.update('enroll');
    assert.equal(parsed,0);
    assert.equal(state.kind,'unconfirmed');
    assert.doesNotMatch(state.message??'',/Student enrolled|Approve this case|202|206/);
    assert.deepEqual(f.revalidations,[]);
    const view=renderedForm('enroll',state,{change:f.actions.changeAdmissionCase});
    assert.match(view.html,disabledWrite);
    assert.equal(view.prevented,true);
    assert.equal(view.button?.props.children,'Reload case');
    const queued=new FormData();
    queued.set('revision','7');
    queued.set('studentNumber','QA.123');
    assert.deepEqual(await view.submit(state,queued),state);
    view.button?.props.onClick();
    assert.equal(view.reloads(),1);
    assert.equal(f.writes.length,1);
  }
});

for (const [label, enrollmentMedia] of [['wrong media', 'text/plain'], ['missing media', null]] as const) {
  test('an exact-shaped enrollment response with ' + label + ' stays unconfirmed without resending', async () => {
    let parsed = 0;
    const f = fixture(lane => { parsed++; return success(lane); }, {enrollmentMedia});
    const state = await f.update('enroll');
    assert.equal(state.kind, 'unconfirmed');
    assert.equal(parsed, 0);
    assert.doesNotMatch(state.message ?? '', /Student enrolled|QA\.123|text\/plain/);
    assert.deepEqual(f.revalidations, []);
    const view = renderedForm('enroll', state, {change: f.actions.changeAdmissionCase});
    assert.match(view.html, disabledWrite);
    assert.equal(view.prevented, true);
    assert.equal(view.button?.props.children, 'Reload case');
    const queued = new FormData();
    queued.set('revision', '7');
    queued.set('studentNumber', 'QA.123');
    assert.deepEqual(await view.submit(state, queued), state);
    view.button?.props.onClick();
    assert.equal(view.reloads(), 1);
    assert.deepEqual(f.writes, [[apiUrl + '/enrollment','fixture-token',{studentNumber:'QA.123',expectedRevision:7},'PUT']]);
  });
}

test('a standard parameterized JSON enrollment receipt confirms only the tested case and submitted number', async () => {
  const f = fixture(success, {enrollmentMedia:'Application/JSON; charset=utf-8'});
  assert.deepEqual(await f.update('enroll'), {kind:'success',message:'An enrollment is recorded for this case and student number.'});
  assert.deepEqual(f.writes, [[apiUrl + '/enrollment','fixture-token',{studentNumber:'QA.123',expectedRevision:7},'PUT']]);
  assert.deepEqual(f.revalidations, [queueUrl, caseUrl, '/workspace/' + school]);
});

test('known rejections keep their original status and 409 keeps its manual reload', async () => {
  for (const lane of lanes) {
    const expected = new Map([
      [422, {kind: 'error', message: lane === 'move' ? 'That stage is not an allowed next step.' : 'Approve this case before enrollment.'}],
      [403, {kind: 'error', message: 'You do not have permission to save this change.'}],
      [404, {kind: 'error', message: 'This case is not available in this school.'}],
      [409, {kind: 'conflict', message: 'The case changed or the student number is already in use. Reload before retrying.'}],
    ]);
    for (const [code, state] of expected) {
      const actual = await fixture(() => {throw new ApiError(code);}).update(lane);
      assert.deepEqual(actual, state);
      const form = renderedForm(lane, actual);
      assert.equal(disabledWrite.test(form.html), code === 409);
      assert.equal(Boolean(form.button), code === 409);
    }
  }
});

test('verified saves, session/validation failures, and pending readiness keep existing boundaries', async () => {
  for (const lane of lanes) {
    const f = fixture(success);
    assert.equal((await f.update(lane)).kind, 'success');
    assert.deepEqual(f.revalidations, ['/workspace/' + school + '/admissions', caseUrl, ...(lane === 'enroll' ? ['/workspace/' + school] : [])]);
    assert.equal(f.writes.length, 1);
    for (const state of [{kind:'idle'}, {kind:'success', message:'Saved'}] as const) {
      const updated = renderedForm(lane, state);
      assert.equal(updated.button?.props.children, state.kind === 'success' ?
        (lane === 'enroll' ? 'Check enrolled student' : 'Reload case') : undefined);
      assert.equal(disabledWrite.test(updated.html), state.kind === 'success');
      assert.match(renderedForm(lane, state, {pending:true}).html, disabledWrite);
      assert.match(renderedForm(lane, state, {ready:false}).html, disabledWrite);
    }
    for (const denied of [fixture(success, {origin:'https://other.example'}), fixture(success, {signedOut:true})]) {
      assert.equal((await denied.update(lane)).kind, 'error');
      assert.deepEqual(denied.writes, []);
    }
    const invalid = fixture(success);
    assert.equal((await invalid.update(lane, 'invalid')).kind, 'error');
    assert.deepEqual(invalid.writes, []);
  }
});


test('a synchronous same-case move must confirm the exact chosen stage and next revision', async () => {
  const mismatches = [
    {stageKey: 'other-stage'},
    {revision: 7},
    {revision: 9},
  ];
  for (const f of [
    ...mismatches.map((wrong) => fixture((lane) => ({...success(lane), ...wrong}))),
    fixture(success, {moveStatus: 202}),
  ]) {
    const state = await f.update('move');
    assert.equal(state.kind, 'unconfirmed');
    assert.match(state.message ?? '', /Reload the case and check the current status/);
    assert.doesNotMatch(state.message ?? '', /other-stage|202|Unexpected|Admission case updated/);
    assert.equal(f.writes.length, 1);
    assert.deepEqual(f.revalidations, []);
    const rendered = renderedForm('move', state);
    assert.match(rendered.html, disabledWrite);
    assert.equal(rendered.button?.props.children, 'Reload case');
    rendered.button?.props.onClick();
    assert.equal(rendered.reloads(), 1);
    assert.equal(f.writes.length, 1);
  }
});


type IntakeTransition = (state: AdmissionState, fields: FormData) => AdmissionState | Promise<AdmissionState>;
function intakeFields(reference = 'FIXTURE-C') {
  const fields = new FormData();
  fields.set('pipelineId', studentId);
  fields.set('reference', reference);
  fields.set('applicantName', 'Synthetic applicant');
  return fields;
}

function renderIntake(addAdmissionCase: ReturnType<typeof fixture>['actions']['addAdmissionCase'],
    state: AdmissionState, options: {pending?: boolean; ready?: boolean} = {}) {
  let reducer: IntakeTransition | undefined;
  const forms = load<typeof import('../app/workspace/[schoolId]/admissions/forms.tsx')>(root + 'forms.tsx', {
    'react/jsx-runtime': external('react/jsx-runtime'),
    '../../../../lib/admission-contracts': contracts,
    react: {
      useSyncExternalStore: () => options.ready ?? true,
      useActionState(callback: IntakeTransition) {
        reducer = callback;
        return [state, () => {}, options.pending ?? false];
      },
    },
    './actions': {addAdmissionCase},
  });
  const tree = forms.AdmissionIntakeForm({school, pipelines: [{id: studentId, label: 'Synthetic intake'}]});
  const props = tree.props as {onSubmit?: (event: {preventDefault: () => void}) => void};
  let eventStopped = false;
  props.onSubmit?.({preventDefault: () => { eventStopped = true; }});
  assert.ok(reducer);
  return {html: renderToStaticMarkup(tree), eventStopped, submit: reducer};
}

test('uncertain manual intake cannot queue another creation, even with a different reference', async () => {
  for (const reply of [
    () => { throw new DOMException('Private test timeout', 'TimeoutError'); },
    () => { throw new ApiError(503); },
    () => ({id: 'bad receipt'}),
  ]) {
    const f = fixture(reply);
    const action = f.actions.addAdmissionCase;
    const original = renderIntake(action, {kind:'idle'});
    assert.equal(original.eventStopped, false);
    const result = await original.submit({kind:'idle'}, intakeFields());
    assert.equal(result.kind, 'unconfirmed');
    assert.match(result.message ?? '', /could not confirm whether the case was created/);
    const locked = renderIntake(action, result);
    assert.ok(locked.eventStopped);
    assert.match(locked.html, /role="alert"/);
    assert.match(locked.html, /<fieldset[^>]*disabled=""/);
    assert.match(locked.html, disabledWrite);
    assert.ok(locked.html.includes('href="' + queueUrl + '">Review admissions list'));
    assert.doesNotMatch(locked.html, /FIXTURE-C|Private test timeout|bad receipt/);
    assert.equal(await original.submit(result, intakeFields('DIFFERENT')), result);
    assert.deepEqual(f.writes, [[intakeUrl, 'fixture-token',
      {pipelineId: studentId, reference: 'FIXTURE-C', applicantName: 'Synthetic applicant'}, 'POST']]);
    assert.deepEqual(f.revalidations, []);
    assert.deepEqual(f.redirects, []);
  }
});

test('definite staff intake refusals remain correctable and ordinary exact success still redirects', async () => {
  for (const status of [400,401,403,404,409]) {
    const f = fixture(() => { throw new ApiError(status); });
    const result = await f.actions.addAdmissionCase(school, {kind:'idle'}, intakeFields());
    assert.equal(result.kind, 'error');
    const available = renderIntake(f.actions.addAdmissionCase, result);
    assert.equal(available.eventStopped, false);
    assert.doesNotMatch(available.html, /Review admissions list/);
    assert.doesNotMatch(available.html, disabledWrite);
    assert.equal(f.writes.length, 1);
    assert.deepEqual(f.redirects, []);
  }

  const f = fixture(success);
  const rendered = renderIntake(f.actions.addAdmissionCase, {kind:'idle'});
  await assert.rejects(async () => rendered.submit({kind:'idle'}, intakeFields()), redirected);
  assert.deepEqual(f.revalidations, [queueUrl]);
  assert.deepEqual(f.redirects, [caseUrl]);
  assert.equal(f.writes.length, 1);
  for (const options of [{pending: true}, {ready: false}]) {
    const guarded = renderIntake(f.actions.addAdmissionCase, {kind:'idle'}, options);
    assert.ok(guarded.eventStopped);
    assert.match(guarded.html, disabledWrite);
    assert.doesNotMatch(guarded.html, /Review admissions list/);
  }
});


function enrollmentFields(studentNumber = 'QA.123') {
  const fields = new FormData();
  fields.set('revision', '7');
  fields.set('studentNumber', studentNumber);
  return fields;
}

test('queued enrollment cannot replace a confirmed or uncertain acknowledgement with another write', async () => {
  for (const [reply, kind, label] of [
    [success, 'success', 'Check enrolled student'],
    [() => {throw new ApiError(503);}, 'unconfirmed', 'Reload case'],
    [() => {throw new ApiError(409);}, 'conflict', 'Reload case'],
  ] as const) {
    const f = fixture(reply);
    const options = {change: f.actions.changeAdmissionCase};
    const first = renderedForm('enroll', {kind:'idle'}, options);
    assert.equal(first.prevented, false);
    const result = await first.submit({kind:'idle'}, enrollmentFields());
    assert.equal(result.kind, kind);
    const queued = await first.submit(result, enrollmentFields('QA.456'));
    assert.equal(f.writes.length, 1, 'another enrollment PUT must not be sent');
    assert.equal(queued, result);
    assert.deepEqual(f.writes, [[apiUrl + '/enrollment', 'fixture-token', {studentNumber:'QA.123', expectedRevision:7}, 'PUT']]);
    const locked = renderedForm('enroll', result, options);
    assert.ok(locked.prevented);
    assert.match(locked.html, disabledWrite);
    assert.equal(locked.button?.props.children, label);
    assert.equal(locked.reloads(), 0);
    locked.button?.props.onClick();
    assert.equal(locked.reloads(), 1);
    assert.equal(f.writes.length, 1);
  }
});

test('browser-to-Next enrollment reply loss restores a manual case check and never repeats the action', async () => {
  let homeCalls = 0;
  const change = async () => {homeCalls++; throw new Error('Private details from browser');};
  const outbound = renderedForm('enroll', {kind:'idle'}, {change});
  const value = await outbound.submit({kind:'idle'}, enrollmentFields());
  assert.equal(value.kind, 'unconfirmed');
  const locked = renderedForm('enroll', value, {change});
  assert.ok(locked.prevented);
  assert.match(locked.html, /role="alert"/);
  assert.match(locked.html, disabledWrite);
  assert.equal(locked.button?.props.children, 'Reload case');
  assert.doesNotMatch(locked.html, /Private details from browser/);
  assert.equal(await outbound.submit(value, enrollmentFields()), value);
  assert.equal(homeCalls, 1);
  const denied = await fixture(() => {throw new ApiError(422);}).update('enroll');
  assert.equal(denied.kind, 'error');
  assert.equal(renderedForm('enroll', denied).prevented, false);
});

function decisionFields(targetStage = 'accept') {
  const fields = new FormData();
  fields.set('revision', '7');
  fields.set('targetStage', targetStage);
  return fields;
}

const approvedMove = {...success('move'),stageKey:'accept',stageLabel:'Approve',outcome:'ADMITTED'};
const reviewedCandidate = {...success('move'),stageKey:'intake',stageLabel:'Intake',revision:7};
const approvalStages = [{key:'accept',label:'Approve',outcome:'ADMITTED'}] as const;
for(const [field,change] of [
  ['pipeline',{pipelineId:'8e8c5c27-577d-4bad-a47f-d7be1a109f2f'}],
  ['reference',{reference:'FIXTURE-FOREIGN'}],
  ['candidate',{applicantName:'Different synthetic applicant'}],
] as const){
  test('an accepted approval receipt cannot replace the prior case '+field,async()=>{
    const receipt={...approvedMove,...change};
    assert.equal(contracts.admissionCaseSchema.safeParse(receipt).success,true);
    const f=fixture(()=>receipt);
    const first=renderedForm('move',{kind:'idle'},{change:f.actions.changeAdmissionCase,stages:approvalStages});
    const result=await first.submit({kind:'idle'},decisionFields());
    assert.equal(result.kind,'unconfirmed');
    assert.doesNotMatch(result.message??'',/Admission case updated|Different synthetic|FIXTURE-FOREIGN/);
    const locked=renderedForm('move',result,{change:f.actions.changeAdmissionCase,stages:approvalStages});
    assert.equal(locked.button?.props.children,'Reload case');
    assert.match(locked.html,disabledWrite);
    assert.equal(await first.submit(result,decisionFields()),result);
    assert.deepEqual(f.reads,[[apiUrl,'fixture-token']]);
    assert.deepEqual(f.writes,[[apiUrl+'/moves','fixture-token',{targetStage:'accept',expectedRevision:7},'POST']]);
    assert.deepEqual(f.revalidations,[]);
  });
}

test('approval can confirm the same candidate only after a complete matching pre-move case read',async()=>{
  for(const [moveBasis,kind] of [
    [()=>Response.json({...reviewedCandidate,revision:8}),'conflict'],
    [()=>Response.json({...reviewedCandidate,id:studentId}),'unconfirmed'],
    [()=>Response.json(reviewedCandidate,{status:206}),'unconfirmed'],
    [()=>new Response(JSON.stringify(reviewedCandidate),{headers:{'Content-Type':'text/plain'}}),'unconfirmed'],
    [()=>{throw new ApiError(403);},'error'],
  ] as const){
    const f=fixture(()=>approvedMove,{moveBasis});
    const first=renderedForm('move',{kind:'idle'},{change:f.actions.changeAdmissionCase,stages:approvalStages});
    assert.equal((await first.submit({kind:'idle'},decisionFields())).kind,kind);
    assert.deepEqual(f.reads,[[apiUrl,'fixture-token']]);
    assert.deepEqual(f.writes,[]);
    assert.deepEqual(f.revalidations,[]);
  }
  const f=fixture(()=>approvedMove);
  const first=renderedForm('move',{kind:'idle'},{change:f.actions.changeAdmissionCase,stages:approvalStages});
  assert.deepEqual(await first.submit({kind:'idle'},decisionFields()),{kind:'success',message:'Admission case updated.'});
  assert.deepEqual(f.reads,[[apiUrl,'fixture-token']]);
  assert.deepEqual(f.writes,[[apiUrl+'/moves','fixture-token',{targetStage:'accept',expectedRevision:7},'POST']]);
  assert.deepEqual(f.revalidations,[queueUrl,caseUrl]);
});

test('an incomplete approval receipt cannot confirm the exact decision or replay a queued decision', async () => {
  const options = [
    new Headers({ 'Content-Type': 'application/json', 'Content-Range': 'bytes 0-99/512' }),
    new Headers({ 'Content-Type': 'text/plain' }),
    new Headers({ 'Content-Type': 'application/json; charset=utf-8, text/plain' }),
  ];
  for (const headers of options) {
    const f = fixture(() => assert.fail('Use the exact supplied response'), {
      moveReceipt: () => new Response(JSON.stringify(approvedMove), { status: 200, headers }),
    });
    const form = { change: f.actions.changeAdmissionCase, stages: approvalStages };
    const started = renderedForm('move', { kind: 'idle' }, form);
    const result = await started.submit({ kind: 'idle' }, decisionFields());
    assert.equal(result.kind, 'unconfirmed');
    assert.match(result.message ?? '', /Reload the case and check the current status/);
    const locked = renderedForm('move', result, form);
    assert.match(locked.html, disabledWrite);
    assert.equal(locked.button?.props.children, 'Reload case');
    assert.equal(await started.submit(result, decisionFields()), result);
    assert.deepEqual(f.reads, [[apiUrl, 'fixture-token']]);
    assert.deepEqual(f.writes, [[apiUrl + '/moves', 'fixture-token', { targetStage: 'accept', expectedRevision: 7 }, 'POST']]);
    assert.deepEqual(f.revalidations, []);
  }

  const clean = fixture(() => assert.fail('Use the exact supplied response'), {
    moveReceipt: () => Response.json(approvedMove, { headers: { 'Content-Type': 'application/json; charset=UTF-8' } }),
  });
  const form = renderedForm('move', { kind: 'idle' }, { change: clean.actions.changeAdmissionCase, stages: approvalStages });
  assert.deepEqual(await form.submit({ kind: 'idle' }, decisionFields()),
    { kind: 'success', message: 'Admission case updated.' });
  assert.deepEqual(clean.reads, [[apiUrl, 'fixture-token']]);
  assert.deepEqual(clean.writes, [[apiUrl + '/moves', 'fixture-token', { targetStage: 'accept', expectedRevision: 7 }, 'POST']]);
  assert.deepEqual(clean.revalidations, [queueUrl, caseUrl]);
});

test('queued admission decisions do not send another exact stage move after uncertain or conflicting result', async () => {
  const stages = [{key:'accept',label:'Approve',outcome:'ADMITTED'},{key:'decline',label:'Reject',outcome:'REJECTED'}] as const;
  for (const [status, kind] of [[503,'unconfirmed'],[409,'conflict']] as const) {
    const f = fixture(() => {throw new ApiError(status);});
    const options = {change:f.actions.changeAdmissionCase, stages};
    const entry = renderedForm('move', {kind:'idle'}, options);
    assert.equal(entry.prevented,false);
    const result = await entry.submit({kind:'idle'}, decisionFields());
    assert.equal(result.kind,kind);
    const locked = renderedForm('move',result,options);
    assert.match(locked.html,disabledWrite);
    assert.equal(locked.button?.props.children,'Reload case');
    assert.equal(await entry.submit(result,decisionFields('decline')),result);
    assert.equal(locked.prevented,true);
    assert.deepEqual(f.writes,[[apiUrl+'/moves','fixture-token',{targetStage:'accept',expectedRevision:7},'POST']]);
    assert.deepEqual(f.revalidations,[]);
    locked.button?.props.onClick();
    assert.equal(locked.reloads(),1);
    assert.equal(f.writes.length,1);
  }
});

test('lost browser-to-Next decision response returns neutral exact reload and blocks already queued choice', async () => {
  let attempts=0;
  const change = async () => {attempts++;throw new Error('Private test response detail');};
  const original = renderedForm('move',{kind:'idle'},{change});
  const result = await original.submit({kind:'idle'},decisionFields());
  assert.equal(result.kind,'unconfirmed');
  assert.match(result.message??'',/Could not confirm the stage change/);
  const locked=renderedForm('move',result,{change});
  assert.ok(locked.prevented);
  assert.match(locked.html,disabledWrite);
  assert.doesNotMatch(locked.html,/Private test response detail|Admission case updated/);
  assert.equal(locked.button?.props.children,'Reload case');
  assert.equal(await original.submit(result,decisionFields('decline')),result);
  assert.equal(attempts,1);
  const corrected = await fixture(() => {throw new ApiError(422);}).update('move');
  assert.equal(renderedForm('move',corrected).prevented,false);
});


test('a confirmed move consumes only its old rendered revision and preserves success against a queued move',async()=>{
  let current=7;
  const f=fixture((lane)=>{
    assert.equal(lane,'move');
    const input=f.writes.at(-1)?.[2] as {targetStage:string;expectedRevision:number};
    if(input.expectedRevision!==current)throw new ApiError(409);
    return {...success(lane),stageKey:input.targetStage,revision:++current};
  },{moveBasis:()=>Response.json({...reviewedCandidate,revision:current})});
  const original=renderedForm('move',{kind:'idle'},{change:f.actions.changeAdmissionCase});
  const first=await original.submit({kind:'idle'},decisionFields('review'));
  assert.deepEqual(first,{kind:'success',message:'Admission case updated.'});
  assert.equal(await original.submit(first,decisionFields('review')),first);
  assert.deepEqual(f.writes,[[apiUrl+'/moves','fixture-token',{targetStage:'review',expectedRevision:7},'POST']]);
  const locked=renderedForm('move',first);
  assert.match(locked.html,/role="status"[^>]*>Admission case updated\./);
  assert.match(locked.html,disabledWrite);
  assert.equal(locked.prevented,true);
  assert.equal(locked.button?.props.children,'Reload case');
  locked.button?.props.onClick();
  assert.equal(locked.reloads(),1);
  assert.equal(f.writes.length,1,'reload is a verified read, never a mutation');

  // The actual case page keys its move form by record.revision: a verified
  // replacement has its own idle controller, not the old confirmed state.
  const next=renderedForm('move',{kind:'idle'},{revision:8,change:f.actions.changeAdmissionCase});
  assert.match(next.html,/name="revision" value="8"/);
  assert.equal(next.prevented,false);
  assert.doesNotMatch(next.html,disabledWrite);
  const newChoice=decisionFields('accept');newChoice.set('revision','8');
  assert.deepEqual(await next.submit({kind:'idle'},newChoice),first);
  assert.deepEqual(f.writes.at(-1),[apiUrl+'/moves','fixture-token',{targetStage:'accept',expectedRevision:8},'POST']);
  assert.deepEqual(f.revalidations,[queueUrl,caseUrl,queueUrl,caseUrl]);
});

test('a stale move routes focus from the disabled decision controls to the associated current-case reload',async()=>{
  const f=fixture(()=>{throw new ApiError(409);});
  const focus=focusLifecycle();
  const original=renderedForm('move',{kind:'idle'},{focus,change:f.actions.changeAdmissionCase});
  const fields=new FormData();
  fields.set('revision','7');
  fields.set('targetStage','review');
  const state=await original.submit({kind:'idle'},fields);
  assert.equal(state.kind,'conflict');
  focus.document.activeElement=focus.body;
  const locked=renderedForm('move',state,{focus,change:f.actions.changeAdmissionCase});
  locked.commitFocus();
  assert.equal(focus.document.activeElement,focus.button);
  assert.equal(focus.focused(),1);
  assert.match(locked.html,/<p(?=[^>]*id="move-conflict-feedback")(?=[^>]*role="alert")[^>]*>The case changed/);
  assert.match(locked.html,/<button(?=[^>]*aria-describedby="move-conflict-feedback")(?=[^>]*type="button")[^>]*>Reload case/);
  assert.match(locked.html,disabledWrite);
  assert.equal(locked.prevented,true);
  assert.equal(await locked.submit(state,fields),state);
  assert.equal(locked.reloads(),0);
  assert.deepEqual(f.writes,[[apiUrl+'/moves','fixture-token',{targetStage:'review',expectedRevision:7},'POST']]);
  assert.deepEqual(f.revalidations,[]);
  locked.button?.props.onClick();
  assert.equal(locked.reloads(),1);
});

test('stale-move focus stays put after outside activation, outside navigation, or an unrelated outcome',async()=>{
  for(const scenario of [
    {lane:'move',status:409,initial:'outside',final:'body'},
    {lane:'move',status:409,initial:'inside',final:'outside'},
    {lane:'move',status:403,initial:'inside',final:'body'},
    {lane:'move',status:503,initial:'inside',final:'body'},
    {lane:'enroll',status:409,initial:'inside',final:'body'},
  ] as const){
    const f=fixture(()=>{throw new ApiError(scenario.status);});
    const focus=focusLifecycle();
    focus.document.activeElement=focus[scenario.initial];
    const original=renderedForm(scenario.lane,{kind:'idle'},{focus,change:f.actions.changeAdmissionCase});
    const fields=new FormData();
    fields.set('revision','7');
    fields.set(scenario.lane==='move'?'targetStage':'studentNumber',scenario.lane==='move'?'review':'QA.123');
    const state=await original.submit({kind:'idle'},fields);
    focus.document.activeElement=focus[scenario.final];
    const result=renderedForm(scenario.lane,state,{focus});
    result.commitFocus();
    assert.equal(focus.document.activeElement,focus[scenario.final]);
    assert.equal(focus.focused(),0);
    assert.equal(f.writes.length,1);
    if(scenario.lane!=='move'||scenario.status!==409)assert.doesNotMatch(result.html,/move-conflict-feedback/);
  }
  const f=fixture(()=>{throw new ApiError(409);});
  const state=await f.update('move'),focus=focusLifecycle();
  const detached=renderedForm('move',state,{focus});
  detached.commitFocus();
  assert.equal(focus.focused(),0);
});
