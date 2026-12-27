import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { test } from 'node:test';
import { compileFunction } from 'node:vm';
import { createElement, type ComponentType, type ReactNode } from 'react';
import { renderToStaticMarkup } from 'react-dom/server';
import ts from 'typescript';
import * as marks from '../lib/attendance-contracts.ts';
import * as corrections from '../lib/attendance-correction-contracts.ts';
import * as batch from '../lib/attendance-batch-contracts.ts';
import * as activity from '../lib/class-activity-contracts.ts';
import * as homework from '../lib/homework-contracts.ts';
import { ownRegularTimetablePath } from '../lib/own-regular-timetable.ts';
import { cursorSchema, schoolIdSchema } from '../lib/contracts.ts';
import * as contracts from '../lib/contracts.ts';
import * as members from '../lib/member-contracts.ts';
import * as ownConference from '../lib/own-assigned-conference-contracts.ts';

const external = createRequire(import.meta.url);
function load<T>(path: string, dependencies: Record<string, unknown>, fetchResponse?: typeof fetch) {
  const source = new URL(path, import.meta.url);
  const {outputText, diagnostics} = ts.transpileModule(readFileSync(source, 'utf8'), {
    fileName: source.pathname, reportDiagnostics: true,
    compilerOptions: {module: ts.ModuleKind.CommonJS, jsx: ts.JsxEmit.ReactJSX, target: ts.ScriptTarget.ES2022, esModuleInterop: true},
  });
  assert.deepEqual(diagnostics, []);
  const exports = {} as T;
  compileFunction(outputText, ['require', 'exports', 'fetch', 'process'])((id: string) => {
    assert.ok(Object.hasOwn(dependencies, id), 'Unexpected dependency: ' + id);
    return dependencies[id];
  }, exports, fetchResponse, {env:{EDUVERSE_API_ORIGIN:origin}});
  return exports;
}

const root = '../app/workspace/[schoolId]/';
const routes = ['attendance', 'my-classes'] as const;
type Route = typeof routes[number];
const schoolId = '8eca3aac-9850-4a0f-a905-623427775c4c', yearId = '8eca3aac-9850-4a0f-a905-623427775c4d';
const classId = '8eca3aac-9850-4a0f-a905-623427775c4e', date = '2026-11-24', cursor = 'PAGE-01';
const recordedId = '8eca3aac-9850-4a0f-a905-623427775c4f', newId = '8eca3aac-9850-4a0f-a905-623427775c50';
const scope = {schoolId, yearId, classId, date};
const params = Promise.resolve({schoolId});
const query = {year: yearId, class: classId, date, after: cursor};
const origin = 'https://eduverse.example';
const token = 'fixture-session';

class ApiError extends Error {
  readonly status: number;
  constructor(status: number) {super('Synthetic API error'); this.status = status;}
}
const year = {id: yearId, startsOn: '2026-08-01', endsOn: '2027-06-01', label: 'Academic year'};
const group = {yearId, classId, startsOn: year.startsOn, endsOn: year.endsOn, yearLabel: year.label,
  label: 'Grade seven', section: 'A', attendanceAvailable: true, canMarkAttendance: true};
const academicClass = {id: classId, yearId, label: group.label, section: group.section};
const roster = [
  marks.attendanceRosterRowSchema.parse({studentId: recordedId, studentNumber: 'S-021', displayName: 'Synthetic recorded', status: 'PRESENT', revision: 4}),
  marks.attendanceRosterRowSchema.parse({studentId: newId, studentNumber: 'S-022', displayName: 'Synthetic initial', status: null, revision: null}),
];
const capability = (requiresApprovalForExisting: boolean) =>
  ({canRequest: true, canDecide: false, requiresApprovalForExisting, classLabel: group.label, section: group.section, yearLabel: year.label});

type Options = { activityAccess?: 'enabled' | 'disabled'; writeCapabilities?: unknown; writeError?: Error; policy?: unknown; policyError?: Error; rosterError?: Error; eligible?: boolean; mark?: boolean; session?: boolean; assigned?: boolean;
  markBody?: marks.AttendanceMark; markError?: Error; membershipError?: Error; rosterResponse?: unknown; markResponse?: () => Response;
  editorState?: marks.AttendanceMarkState; clientTransportError?: Error;
  academicYears?: typeof year[]; academicClasses?: typeof academicClass[];
  canonicalRoster?: typeof roster; otherAssigned?: typeof group; writePolicyForPath?: (path: string) => unknown; };

function fixture(route: Route, options: Options = {}) {
  const calls: unknown[][] = [], writes: unknown[][] = [], revalidations: string[] = [], updates: unknown[] = [];
  let dispatch: ((prior: marks.AttendanceMarkState, form: FormData) => Promise<marks.AttendanceMarkState>) | undefined;
  let clientCalls = 0;
  const activityReads: unknown[][] = [];
  const permissions = ['attendance.read', 'academics.read', 'students.read',
    ...(options.activityAccess ? [activity.ACTIVITY_READ] : []),
    ...(options.mark === false ? [] : ['attendance.manage']),
    ...(options.eligible === false ? [] : [corrections.CORRECTIONS_REQUEST])];
  const assigned = {...group, canMarkAttendance: options.mark !== false};
  const assignedApi = {assignedClasses: async () => options.assigned === false ? [] : [assigned, ...(options.otherAssigned ? [options.otherAssigned] : [])]};
  const canonical = (after:string,limit:number) =>
    (options.canonicalRoster??roster).filter((item)=>item.studentNumber>after).slice(0,limit);
  const nativeMark = options.markResponse ? load<typeof import('../lib/api.ts')>('../lib/api.ts',{
    'server-only': {}, zod: external('zod'), './contracts': contracts,
    './member-contracts': members, './attendance-contracts': marks,
  }, async (url,init) => {
    assert.ok(url instanceof URL);
    assert.equal(url.href, origin+'/api/v1/schools/'+schoolId+'/academic-years/'+yearId+
      '/classes/'+classId+'/attendance/'+date+'/'+newId);
    assert.equal(init?.method,'PUT');
    assert.equal(init?.cache,'no-store');
    assert.equal(init?.redirect,'error');
    assert.equal(new Headers(init?.headers).get('Authorization'),'Bearer '+token);
    assert.deepEqual(JSON.parse(String(init?.body)),{status:'PRESENT',expectedRevision:0});
    return options.markResponse!();
  }).markAttendance : undefined;
  const api = {
    ApiError, DIRECTORY_LIMIT: 24,
    memberships: async (key: string) => {
      calls.push(['membership', key]);
      if (options.membershipError) throw options.membershipError;
      return [{id: schoolId, displayName: 'Synthetic school', permissions}];
    },
    academicYears: async () => options.academicYears??[year],
    academicClasses: async () => options.academicClasses??[academicClass],
    attendanceRoster: async (...args: unknown[]) => {
      calls.push(['roster', ...args]);
      if (options.rosterError) throw options.rosterError;
      if(options.canonicalRoster)return canonical(String(args[5]),25);
      return options.rosterResponse !== undefined ? marks.verifiedAttendanceRoster(options.rosterResponse, String(args[5]), 25) : roster;
    },
    markAttendance: async (...args: Parameters<typeof import('../lib/api.ts').markAttendance>) => {
      writes.push(args);
      if (nativeMark) return nativeMark(...args);
      if (options.markError) throw options.markError;
      if (options.markBody) return options.markBody;
      throw new ApiError(409); // Simulates a different operator inserting the mark after the roster read.
    },
    classRoster: async () => assert.fail('Unexpected non-attendance roster'),
    response: async (path: string, key: string) => {
      if(path.includes('/roster?')){
        calls.push(['batch roster',path,key]);
        const url=new URL(path,origin);
        return Response.json(canonical(url.searchParams.get('after')??'',Number(url.searchParams.get('limit'))));
      }
      if(path.endsWith('/batch/capabilities')){
        calls.push(['write policy',path,key]);
        if(options.writeError) throw options.writeError;
        return {json:async()=>options.writePolicyForPath?.(path)??options.writeCapabilities??{closed:false,requiresApprovalForExisting:false}};
      }
      calls.push(['correction policy', path, key]);
      if (options.policyError) throw options.policyError;
      return {json: async () => options.policy ?? capability(false)};
    },
  };
  const correctionApi = load('../lib/attendance-correction-api.ts', {
    'server-only': {}, zod: external('zod'), './api': api, './attendance-correction-contracts': corrections,
  });
  const batchApi=load('../lib/attendance-batch-api.ts',{
    'server-only':{},'./api':api,'./assigned-class-api':assignedApi,'./attendance-contracts':marks,
    './attendance-correction-contracts':corrections,'./attendance-batch-contracts':batch,
  });
  const deps: Record<string, unknown> = {
    'next/navigation': {notFound: () => {throw new Error('fixture-not-found');}, redirect: (path: string) => {throw new Error('fixture-redirect ' + path);}},
    'next/link': ({children, prefetch: _prefetch, ...props}: {children: ReactNode; href: string; prefetch?: boolean}) => createElement('a', props, children),
    'next/headers': {headers: async () => new Headers({origin})},
    'next/cache': {revalidatePath: (path: string) => revalidations.push(path)},
    'react/jsx-runtime': external('react/jsx-runtime'), zod: external('zod'),
    '../../../../lib/api': api, '../../../../lib/attendance-contracts': marks,
    '../../../../lib/auth': {appOrigin: () => origin, sessionToken: async () => options.session === false ? null : token},
    '../../../../lib/contracts': {cursorSchema, schoolIdSchema},
    '../../../../lib/attendance-correction-api': correctionApi,
    '../../../../lib/attendance-correction-contracts': corrections,
    '../../../../lib/attendance-batch-contracts': batch,
    '../../../../lib/attendance-batch-api':batchApi,
    '../../../../lib/academic-placement-entry': {canOpenAcademicPlacement: () => assert.fail('No placement return token in this fixture')},
    '../../../../lib/attendance-placement-return': {
      attendancePlacementReturnToken: {safeParse: (value: unknown) => {assert.equal(value,undefined); return {success:false};}},
      openAttendancePlacementReturn: () => assert.fail('No placement return token in this fixture'),
    },
    '../../../../lib/assigned-class-api': assignedApi,
    '../../../../lib/homework-contracts': homework,
    '../../../../lib/own-regular-timetable': {ownRegularTimetablePath},
    '../../../../lib/own-assigned-conference-contracts': ownConference,
    '../../../../lib/class-activity-contracts': activity,
    '../../../../lib/class-activity-api': {
      readActivityDay: async (session: string, scope: activity.ActivityScope, day: string) => {
        activityReads.push([session, scope, day]);
        if (options.activityAccess !== 'enabled') throw new ApiError(403);
        return {day, timezone: 'Asia/Kolkata', categories: ['ART']};
      },
    },
    '../homework/homework.module.css': {},
    '../../../mark': {EduverseMark: () => null},
  };
  const actions = load<
    typeof import('../app/workspace/[schoolId]/attendance/actions.ts') &
    typeof import('../app/workspace/[schoolId]/my-classes/actions.ts')
  >(root + route + '/actions.ts', deps);
  type EditorProps = {context: typeof scope & {studentId: string}; studentName: string; current?: marks.AttendanceMark; initialOnly?: boolean};
  const markAction = route === 'attendance' ? 'saveMark' : 'saveAssignedMark';
  const clientActions = options.clientTransportError ? {...actions, [markAction]: async () => {
    clientCalls++;
    throw options.clientTransportError;
  }} : actions;
  const editor = load<Record<string, ComponentType<EditorProps>>>(root + route + (route === 'attendance' ? '/row.tsx' : '/mark-form.tsx'), {
    ...deps, './actions': clientActions,
    react: options.editorState ? {
      useActionState: (fn: typeof dispatch) => {dispatch = fn; return [options.editorState, () => {}, false];},
      useState: (state: unknown) => [state, (value: unknown) => updates.push(value)],
      useSyncExternalStore: () => true,
    } : external('react'),
  });
  const page = load<{default: (input: {params: typeof params; searchParams: Promise<typeof query>}) => Promise<ReactNode>}>(
    root + route + '/page.tsx', {...deps, './row': editor, './mark-form': editor},
  );
  return {
    calls, writes, actions, revalidations, updates, activityReads, clientCalls: () => clientCalls,
    editorMarkup(current?:marks.AttendanceMark) {
      return renderToStaticMarkup(createElement(editor[route === 'attendance' ? 'MarkEditor' : 'AssignedMarkForm'], {
        context: {...scope, studentId: current?.studentId??newId}, studentName: current?'Synthetic recorded':'Synthetic initial',current,
      }));
    },
    dispatch(prior: marks.AttendanceMarkState, form: FormData) {
      assert.ok(dispatch, 'Render the actual editor before calling its captured action');
      return dispatch(prior, form);
    },
    async batch(paramsIn:Record<string,string>){
      const batchPage=load<{default:(input:{params:typeof params;searchParams:Promise<Record<string,string>>})=>Promise<ReactNode>}>(
        root+'attendance/batch/page.tsx',{
          'next/navigation':deps['next/navigation'],'next/link':deps['next/link'],'react/jsx-runtime':deps['react/jsx-runtime'],
          '../../../../../lib/api':api,'../../../../../lib/attendance-batch-contracts':batch,
          '../../../../../lib/attendance-batch-api':batchApi,'../../../../../lib/auth':deps['../../../../lib/auth'],
          '../../../../../lib/reviewed-attendance-api':{requireReviewedAttendance:async()=>{throw new ApiError(404);}},
          '../../../../../lib/reviewed-attendance-contracts':{reviewedAttendanceUrl:()=>assert.fail('Do not open receipt mode')},
          '../../../../mark':deps['../../../mark'],
          './editor':{BatchEditor:({initial}:{initial:{rows:typeof roster}})=>createElement('p',null,
            initial.rows.at(0)?.displayName??'No fixture rows')},
        });
      return renderToStaticMarkup(await batchPage.default({params,searchParams:Promise.resolve(paramsIn)}));
    },
    async page(changes: Partial<typeof query> = {}) {
      return renderToStaticMarkup(await page.default({params, searchParams: Promise.resolve({...query, ...changes})}));
    },
  };
}

const policyRequest = '/api/v1/schools/' + schoolId + '/academic-years/' + yearId + '/classes/' + classId + '/attendance/' + date + '/corrections/capabilities';
const retryPath = (route: Route) => '/workspace/' + schoolId + '/' + route + '?' + new URLSearchParams(query).toString().replaceAll('&', '&amp;');

test('optional denial is not treated as transient; known 5xx and typed transport timeouts degrade within exact roster scope', async () => {
  for (const route of routes) {
    for (const policyError of [new ApiError(500), new ApiError(503), new DOMException('Fixture timeout', 'TimeoutError')]) {
      const f = fixture(route, {policyError});
      const html = await f.page();
      assert.match(html, /Synthetic recorded/);
      assert.match(html, /Present/);
      assert.match(html, /Synthetic initial/);
      assert.doesNotMatch(html, /Mark attendance for Synthetic recorded|Batch attendance|>Attendance corrections</);
      assert.match(html, /aria-label="Mark attendance for Synthetic initial/);
      assert.match(html, /name="expectedRevision" value="0"/);
      assert.ok(html.includes('href="' + retryPath(route) + '">Reload attendance</a>'));
      assert.deepEqual(f.calls.filter(([kind]) => kind !== 'membership'), [
        ['roster', token, schoolId, yearId, classId, date, cursor], ['correction policy', policyRequest, token],
        ['write policy', writePolicyRequest, token],
      ]);
      assert.deepEqual(f.writes, []);
    }
    for (const status of [400, 403, 404]) {
      const denied = await fixture(route, {policyError: new ApiError(status)}).page();
      assert.match(denied, /Mark attendance for Synthetic recorded/);
      assert.doesNotMatch(denied, /Reload attendance|>Attendance corrections</);
    }
  }
});

test('approval restrictions, no optional permission, read-only users and exact-scope conditions keep existing semantics', async () => {
  for (const route of routes) {
    const pendingApproval = await fixture(route, {policy: capability(true)}).page();
    assert.match(pendingApproval, />Attendance corrections</);
    assert.match(pendingApproval, /Batch attendance/);
    assert.doesNotMatch(pendingApproval, /Mark attendance for Synthetic recorded|Reload attendance/);
    assert.match(await fixture(route).page(), /Mark attendance for Synthetic recorded/);
    const noGrant = fixture(route, {eligible: false, policyError: new ApiError(503)});
    assert.match(await noGrant.page(), /Mark attendance for Synthetic recorded/);
    assert.ok(noGrant.calls.every(([kind]) => kind !== 'correction policy'));
    const noDate = fixture(route, {policyError: new ApiError(503)});
    assert.doesNotMatch(await noDate.page({date:'2028-01-01'}), /Synthetic recorded|Reload attendance/);
    assert.ok(noDate.calls.every(([kind]) => kind === 'membership'));
    const viewOnly = await fixture(route, {mark: false, policyError: new ApiError(503)}).page();
    assert.match(viewOnly, /Synthetic recorded/);
    assert.doesNotMatch(viewOnly, /Mark attendance for Synthetic|Batch attendance/);
  }
});

test('a primary auth or roster failure is never degraded, and invalid optional replies are not swallowed', async () => {
  for (const route of routes) {
    await assert.rejects(fixture(route, {session:false}).page, /fixture-redirect \/workspace/);
    await assert.rejects(fixture(route, {policyError:new ApiError(401)}).page, /fixture-redirect \/workspace/);
    for (const status of [403,404]) {
      const denied = fixture(route, {rosterError:new ApiError(status)});
      await assert.rejects(denied.page, /fixture-not-found/);
      assert.ok(denied.calls.every(([kind]) => kind !== 'correction policy'));
    }
    await assert.rejects(fixture(route, {rosterError:new ApiError(503)}).page, ApiError);
    await assert.rejects(fixture(route, {policyError:new TypeError('fixture unexpected failure')}).page, /fixture unexpected failure/);
    await assert.rejects(fixture(route, {policy:{bad:'shape'}}).page, /Invalid input/);
  }
  await assert.rejects(fixture('my-classes', {assigned:false}).page, /fixture-not-found/);
});

test('initial marking passes exact scope and zero expected revision to original actions and a collision is a conflict', async () => {
  for (const route of routes) {
    const f = fixture(route, {policyError:new ApiError(503)});
    const html = await f.page();
    assert.match(html, /name="expectedRevision" value="0"/);
    const form = new FormData();
    form.set('expectedRevision', '0');
    form.set('status', 'PRESENT');
    const context = {...scope, studentId:newId};
    const response = route === 'attendance' ? await f.actions.saveMark(context, form) : await f.actions.saveAssignedMark(context, form);
    assert.equal(response.kind, 'conflict');
    assert.deepEqual(f.writes, [[token,schoolId,yearId,classId,date,newId,{status:'PRESENT',expectedRevision:0}]]);
  }
});

test('an initially empty editor disables local edits as soon as its initial save advances the revision', () => {
  for (const route of routes) for (const initialOnly of [false,true]) {
    let stateCall = 0;
    const filename = route === 'attendance' ? 'row.tsx' : 'mark-form.tsx';
    const deps = {
      react: {
        useState: () => [stateCall++ === 0 ? 'PRESENT' : 1, () => {}],
        useSyncExternalStore: () => true,
        useActionState: () => [{kind:'success',message:'Attendance saved.'}, () => {}, false],
      },
      'react/jsx-runtime': external('react/jsx-runtime'),
      '../../../../lib/attendance-contracts': marks,
      './actions': {},
    };
    const props = {context:{...scope, studentId:newId}, studentName:'Synthetic initial', initialOnly};
    const render = route === 'attendance'
      ? load<typeof import('../app/workspace/[schoolId]/attendance/row.tsx')>(root + route + '/' + filename, deps).MarkEditor
      : load<typeof import('../app/workspace/[schoolId]/my-classes/mark-form.tsx')>(root + route + '/' + filename, deps).AssignedMarkForm;
    const html = renderToStaticMarkup(render(props));
    assert.match(html, /name="expectedRevision" value="1"/);
    assert.match(html, /role="status"[^>]*>Attendance saved/);
    assert.equal(/<button(?=[^>]*type="submit")(?=[^>]*disabled="")[^>]*>/.test(html), initialOnly);
    assert.equal(/<select[^>]*disabled=""/.test(html), initialOnly);
  }
});

const postedContext = {...scope, studentId: newId};
const exactReceipt: marks.AttendanceMark = {studentId: newId, status: 'PRESENT', revision: 1};
function firstMark() {
  const form = new FormData();
  form.set('expectedRevision', '0');
  form.set('status', 'PRESENT');
  return form;
}

test('both individual attendance actions distinguish unconfirmed writes from known denials and exact receipts', async () => {
  for (const route of routes) {
    for (const options of [
      {markError: new ApiError(503)}, {markError: new DOMException('Fixture timeout', 'TimeoutError')},
      {markBody: {...exactReceipt, studentId: recordedId}}, {markBody: {...exactReceipt, revision: 2}},
      {markBody: {...exactReceipt, status: 'ABSENT' as const}},
    ]) {
      const f = fixture(route, options);
      const result = await (route === 'attendance' ? f.actions.saveMark : f.actions.saveAssignedMark)(postedContext, firstMark());
      assert.deepEqual(result, marks.attendanceMarkUnconfirmed());
      assert.deepEqual(f.writes, [[token, schoolId, yearId, classId, date, newId, {status: 'PRESENT', expectedRevision: 0}]]);
      assert.deepEqual(f.revalidations, []);
    }
    for (const [options, attempted] of [
      [{markError: new ApiError(403)}, 1], [{markError: new ApiError(422)}, 1],
      [{membershipError: new Error('Fixture before write')}, 0],
    ] as const) {
      const f = fixture(route, options);
      assert.equal((await (route === 'attendance' ? f.actions.saveMark : f.actions.saveAssignedMark)(postedContext, firstMark())).kind, 'error');
      assert.equal(f.writes.length, attempted);
      assert.deepEqual(f.revalidations, []);
    }
    const f = fixture(route, {markBody: exactReceipt});
    const result = await (route === 'attendance' ? f.actions.saveMark : f.actions.saveAssignedMark)(postedContext, firstMark());
    assert.equal(result.kind, 'success');
    assert.deepEqual(result.saved, exactReceipt);
    assert.deepEqual(f.revalidations, ['/workspace/' + schoolId + '/' + route]);
  }
});

test('exact-looking but incomplete individual mark receipts require an explicit roster recheck, never a resend',async context=>{
  for(const [label,make] of [
    ['queued',()=>Response.json(exactReceipt,{status:202})],
    ['partial',()=>Response.json(exactReceipt,{status:206})],
    ['ranged success',()=>Response.json(exactReceipt,{headers:{'Content-Range':'items 0-0/2'}})],
    ['wrong media',()=>Response.json(exactReceipt,{headers:{'Content-Type':'text/plain'}})],
  ] as const){
    await context.test(label,async()=>{
      const attempts=await Promise.all(routes.map(async route=>{
        let decoded=false;
        const f=fixture(route,{editorState:{kind:'idle'},markResponse:()=>{
          const reply=make(), parse=reply.json.bind(reply);
          reply.json=async()=>{decoded=true;return parse();};
          return reply;
        }});
        f.editorMarkup();
        const state=await f.dispatch({kind:'idle'},firstMark());
        return {route,f,state,decoded};
      }));
      assert.deepEqual(attempts.map(({state})=>state),routes.map(()=>marks.attendanceMarkUnconfirmed()));
      for(const {route,f,state,decoded} of attempts){
        assert.equal(decoded,false);
        assert.deepEqual(f.updates,[]);
        assert.deepEqual(f.revalidations,[]);
        assert.match(fixture(route,{editorState:state}).editorMarkup(),/>Reload marks<\/button>/);
        assert.equal(await f.dispatch(state,firstMark()),state);
        assert.deepEqual(f.writes,[[token,schoolId,yearId,classId,date,newId,{status:'PRESENT',expectedRevision:0}]]);
      }
    });
  }
  for(const route of routes){
    const confirmed=fixture(route,{editorState:{kind:'idle'},markResponse:()=>Response.json(exactReceipt,
      {headers:{'Content-Type':'application/json; charset=utf-8'}})});
    confirmed.editorMarkup();
    const saved=await confirmed.dispatch({kind:'idle'},firstMark());
    assert.equal(saved.kind,'success');
    assert.deepEqual(saved.saved,exactReceipt);
    assert.deepEqual(confirmed.revalidations,['/workspace/'+schoolId+'/'+route]);
  }
});

test('both editors stop queued resubmission after an uncertain response and offer explicit reload', async () => {
  for (const route of routes) {
    const unconfirmed = marks.attendanceMarkUnconfirmed();
    const f = fixture(route, {editorState: unconfirmed, markBody: exactReceipt});
    const html = f.editorMarkup();
    assert.match(html, /<select[^>]* disabled=""/);
    assert.match(html, /<button type="submit"[^>]* disabled="">Save mark|<button[^>]*type="submit" disabled="">Save mark/);
    assert.match(html, />Reload marks<\/button>/);
    assert.match(html, /role="alert"[^>]*>We could not confirm the mark/);
    assert.equal(await f.dispatch(unconfirmed, firstMark()), unconfirmed);
    const conflict = {kind: 'conflict' as const, message: 'A conflicting revision exists'};
    assert.equal(await f.dispatch(conflict, firstMark()), conflict);
    assert.deepEqual(f.writes, []);
    assert.deepEqual(f.updates, []);
    assert.deepEqual(f.revalidations, []);
  }
});

test('client transport loss locks the same editor without updating its known mark', async () => {
  for (const route of routes) {
    const f = fixture(route, {editorState: {kind: 'idle'}, clientTransportError: new Error('Synthetic reply lost')});
    f.editorMarkup();
    const unconfirmed = await f.dispatch({kind: 'idle'}, firstMark());
    assert.deepEqual(unconfirmed, marks.attendanceMarkUnconfirmed());
    assert.equal(await f.dispatch(unconfirmed, firstMark()), unconfirmed);
    assert.equal(f.clientCalls(), 1);
    assert.deepEqual(f.updates, []);
    assert.deepEqual(f.writes, []);
  }
});

test('dated roster verification rejects duplicate learners, repeated page boundaries, and malformed IDs before rendering marks',async()=>{
  const recorded=roster[0], initial=roster[1];
  const id=(n:number)=>'8eca3aac-9850-4a0f-a905-'+String(n).padStart(12,'0');
  const maxRows=Array.from({length:25},(_, index)=>({...initial,studentId:id(index+50),studentNumber:'S-'+String(index+100)}));
  const overLimit=[...maxRows,{...initial,studentId:id(99),studentNumber:'S-999'}];
  const duplicateLookahead=[...maxRows.slice(0,24),{...maxRows[0],studentNumber:'S-999'}];
  for (const route of routes) for (const rosterResponse of [
    {invalid:'shape'}, [recorded,{...initial,studentId:recorded.studentId.toUpperCase()}],
    [recorded,{...initial,studentNumber:recorded.studentNumber}], [{...recorded,studentNumber:cursor}],
    [{...initial,studentNumber:'Unsafe number!'}], [{...recorded,revision:null}], overLimit, duplicateLookahead,
  ]) {
    const f=fixture(route,{rosterResponse});
    const html=await f.page();
    assert.match(html,/Attendance roster could not be verified/);
    assert.ok(html.includes('href="'+retryPath(route)+'">Reload attendance</a>'));
    assert.doesNotMatch(html,/Synthetic recorded|Synthetic initial|Mark attendance for|Batch attendance|Attendance corrections|No students are listed|Next (roster )?page/);
    assert.deepEqual(f.calls.filter(([kind])=>kind!=='membership'),[['roster',token,schoolId,yearId,classId,date,cursor]]);
    assert.deepEqual(f.writes,[]);
  }
});

test('distinct roster records and verified empty results keep their original read and edit behavior',async()=>{
  for (const route of routes) {
    const valid=fixture(route,{rosterResponse:roster});
    const html=await valid.page();
    assert.match(html,/Synthetic recorded/);
    assert.match(html,/Mark attendance for Synthetic initial/);
    assert.doesNotMatch(html,/Attendance roster could not be verified/);
    const empty=fixture(route,{rosterResponse:[]});
    const emptyPage=await empty.page();
    assert.match(emptyPage,/No students are listed/);
    assert.doesNotMatch(emptyPage,/Attendance roster could not be verified|Synthetic recorded/);
    assert.deepEqual(valid.writes,[]);
    assert.deepEqual(empty.writes,[]);
  }
});

const writePolicyRequest = policyRequest.replace('/corrections/capabilities','/batch/capabilities');
test('individual school attendance honors the exact direct-write policy without granting corrections',async()=>{
  const restricted=fixture('attendance',{eligible:false,writeCapabilities:{closed:false,requiresApprovalForExisting:true}});
  const initial=await restricted.page();
  assert.match(initial,/Existing marks require an approved correction/);
  assert.match(initial,/Mark attendance for Synthetic initial/);
  assert.match(initial,/name="expectedRevision" value="0"/);
  assert.doesNotMatch(initial,/Mark attendance for Synthetic recorded|>Attendance corrections</);
  assert.deepEqual(restricted.calls.filter(([kind])=>kind!=='membership'),[
    ['roster',token,schoolId,yearId,classId,date,cursor],['write policy',writePolicyRequest,token],
  ]);
  const closed=fixture('attendance',{writeCapabilities:{closed:true,requiresApprovalForExisting:false}});
  const readOnly=await closed.page();
  assert.match(readOnly,/Attendance marking is closed for this day/);
  assert.match(readOnly,/Synthetic recorded/);
  assert.match(readOnly,/Present/);
  assert.doesNotMatch(readOnly,/Mark attendance for|Batch attendance/);
  assert.match(readOnly,/>Attendance corrections</);
  assert.deepEqual(closed.writes,[]);
});

test('an unknown direct-write policy does not hide the verified roster or permit a write',async()=>{
  for(const options of [
    {writeCapabilities:{closed:false}}, {writeError:new ApiError(400)},
    {writeError:new ApiError(403)}, {writeError:new ApiError(503)},
    {writeError:new DOMException('Synthetic timeout','TimeoutError')},
  ]){
    const f=fixture('attendance',{...options,eligible:false});
    const html=await f.page();
    assert.match(html,/Synthetic recorded/);
    assert.match(html,/Attendance marking availability could not be verified/);
    assert.doesNotMatch(html,/Mark attendance for|Batch attendance/);
    assert.ok(html.includes('href="'+retryPath('attendance')+'">Reload attendance</a>'));
    assert.deepEqual(f.writes,[]);
  }
  await assert.rejects(fixture('attendance',{writeError:new ApiError(401)}).page,/fixture-redirect \/workspace/);
  const viewer=fixture('attendance',{mark:false,eligible:false,writeError:new ApiError(401)});
  assert.match(await viewer.page(),/Your account can view attendance but cannot edit it/);
  assert.ok(viewer.calls.every(([kind])=>kind!=='write policy'));
});

test('assigned teacher rechecks exact write policy after changing class, date and roster page', async () => {
  const otherClass = '8eca3aac-9850-4a0f-a905-623427775c55';
  const nextDay = '2026-11-25';
  const otherCursor = 'PAGE-02';
  const otherPolicy = writePolicyRequest.replace('/classes/'+classId+'/attendance/'+date+'/',
    '/classes/'+otherClass+'/attendance/'+nextDay+'/');
  const f = fixture('my-classes', {
    eligible:false,
    markBody:{studentId:newId,status:'PRESENT',revision:1},
    otherAssigned:{...group,classId:otherClass,section:'B'},
    writePolicyForPath:(path)=>{
      assert.ok(path===writePolicyRequest || path===otherPolicy);
      return {closed:path===otherPolicy,requiresApprovalForExisting:false};
    },
  });
  const open = await f.page();
  assert.match(open,/Mark attendance for Synthetic initial.*expectedRevision" value="0"/);
  const form = new FormData();
  form.set('expectedRevision','0');
  form.set('status','PRESENT');
  const result = await f.actions.saveAssignedMark({...scope,studentId:newId},form);
  assert.deepEqual(result.saved,{studentId:newId,status:'PRESENT',revision:1});
  const changed = await f.page({class:otherClass,date:nextDay,after:otherCursor});
  assert.match(changed,/Attendance marking is closed for this day/);
  assert.match(changed,/Synthetic recorded/);
  assert.doesNotMatch(changed,/Mark attendance for|Batch attendance/);
  assert.deepEqual(f.calls.filter(([kind])=>kind!=='membership'),[
    ['roster',token,schoolId,yearId,classId,date,cursor],['write policy',writePolicyRequest,token],
    ['roster',token,schoolId,yearId,otherClass,nextDay,otherCursor],['write policy',otherPolicy,token],
  ]);
  assert.deepEqual(f.writes,[[token,schoolId,yearId,classId,date,newId,{status:'PRESENT',expectedRevision:0}]]);
});

test('assigned teacher keeps an unavailable day read-only and retries its exact cursor; approval allows first marks only', async () => {
  const restricted = fixture('my-classes',{eligible:false,writeCapabilities:{closed:false,requiresApprovalForExisting:true}});
  const initialOnly = await restricted.page();
  assert.match(initialOnly,/Existing marks require an approved correction/);
  assert.match(initialOnly,/Mark attendance for Synthetic initial.*expectedRevision" value="0"/);
  assert.doesNotMatch(initialOnly,/Mark attendance for Synthetic recorded|>Attendance corrections</);
  for (const options of [
    {writeCapabilities:{closed:false}},
    {writeError:new ApiError(400)},
    {writeError:new ApiError(403)},
    {writeError:new ApiError(503)},
    {writeError:new DOMException('Synthetic timeout','TimeoutError')},
    {writeError:new TypeError('fetch failed',{cause:new Error('Synthetic connection loss')})},
  ]) {
    const f=fixture('my-classes',{...options,eligible:false});
    const page = await f.page();
    assert.match(page,/Synthetic recorded/);
    assert.match(page,/Attendance marking availability could not be verified/);
    assert.doesNotMatch(page,/Mark attendance for|Batch attendance/);
    assert.ok(page.includes('href="'+retryPath('my-classes')+'">Reload attendance</a>'));
    assert.deepEqual(f.writes,[]);
  }
  await assert.rejects(fixture('my-classes',{writeError:new ApiError(401)}).page,/fixture-redirect \/workspace/);
  await assert.rejects(fixture('my-classes',{writeError:new TypeError('unexpected policy failure')}).page,/unexpected policy failure/);
  const viewer=fixture('my-classes',{mark:false,eligible:false,writeError:new ApiError(401)});
  assert.match(await viewer.page(),/Your class assignment lets you view attendance, but not change it/);
  assert.ok(viewer.calls.every(([kind])=>kind!=='write policy'));
});

for (const route of routes) {
test(route+' same exact attendance row distinguishes its confirmed older save from a newer roster mark', async () => {
  type Reply = marks.AttendanceMarkState;
  const recorded: marks.AttendanceMark = { studentId: recordedId, status: 'PRESENT', revision: 4 };
  const saved: marks.AttendanceMark = { studentId: recordedId, status: 'EXCUSED', revision: 5 };
  const newer: marks.AttendanceMark = { studentId: recordedId, status: 'LATE', revision: 6 };
  const slots: unknown[] = [];
  let hook = 0, actionReply: Reply = { kind: 'idle' }, actionCalls = 0;
  let pending = false;
  let action: ((previous: Reply, form: FormData) => Promise<Reply>) | undefined;
  const dependencies = {
    react: {
      useState: (seed: unknown) => {
        const index = hook++;
        if (!(index in slots)) slots[index] = seed;
        return [slots[index], (value: unknown) => { slots[index] = value; }];
      },
      useActionState: (fn: typeof action) => { action = fn; return [actionReply, () => {}, pending]; },
      useSyncExternalStore: () => true,
    },
    'react/jsx-runtime': external('react/jsx-runtime'),
    '../../../../lib/attendance-contracts': marks,
    './actions': {
      [route === 'attendance' ? 'saveMark' : 'saveAssignedMark']: async () => {
        actionCalls++; return { kind: 'success', message: 'Attendance saved.', saved };
      },
    },
  };
  const MarkEditor=route==='attendance'
    ? load<typeof import('../app/workspace/[schoolId]/attendance/row.tsx')>(root+'attendance/row.tsx',dependencies).MarkEditor
    : load<typeof import('../app/workspace/[schoolId]/my-classes/mark-form.tsx')>(root+'my-classes/mark-form.tsx',dependencies).AssignedMarkForm;
  const context={ ...scope, studentId: recordedId };
  const render = (current: marks.AttendanceMark) => {
    hook = 0;
    return renderToStaticMarkup(MarkEditor({ context, current, studentName: 'Synthetic recorded learner' }));
  };
  const form = new FormData();
  form.set('status', 'EXCUSED');
  form.set('expectedRevision', '4');
  const initial = render(recorded);
  assert.match(initial,/<option value="PRESENT" selected="">Present/);
  assert.ok(action);
  actionReply = await action(actionReply, form);
  // A normal action response and exact refreshed roster at the same revision
  // keep the existing success acknowledgement and live controls.
  const normal = render(saved);
  assert.match(normal,/role="status"[^>]*>Attendance saved\.<\/p>/);
  assert.match(normal,/<option value="EXCUSED" selected="">Excused/);
  assert.doesNotMatch(normal,/Reload marks|<select[^>]*disabled/);
  // A router refresh with a new exact roster mark reuses this mounted row.
  const mismatch = render({ ...saved, status: 'ABSENT' });
  assert.match(mismatch,/<option value="ABSENT" selected="">Absent/);
  assert.match(mismatch,/<select[^>]*disabled=""/);
  assert.match(mismatch,/role="alert"[^>]*>The saved response and refreshed roster disagree/);
  assert.doesNotMatch(mismatch,/Attendance saved/);
  assert.ok(action);
  assert.equal(await action(actionReply, form),actionReply);
  assert.equal(actionCalls,1);

  const advanced = render(newer);
  assert.match(advanced,/<option value="LATE" selected="">Late/);
  assert.doesNotMatch(advanced,/<option value="EXCUSED" selected=/);
  assert.match(advanced,/<select[^>]*disabled=""/);
  assert.match(advanced,/role="status"[^>]*>Attendance saved at an earlier revision. A newer mark is now recorded/);
  assert.match(advanced,/>Reload marks<\/button>/);
  assert.ok(action);
  assert.equal(await action(actionReply, form),actionReply);
  assert.equal(actionCalls,1);
  pending = true;
  assert.doesNotMatch(render(newer),/saved at an earlier revision/);

  // The explicit reload remounts with the latest exact roster record.
  slots.length = 0;
  pending = false;
  actionReply = { kind: 'idle' };
  const refreshed = render(newer);
  assert.match(refreshed,/name="expectedRevision" value="6"/);
  assert.doesNotMatch(refreshed,/Reload marks|<select[^>]*disabled|Attendance saved/);
});

test(route+' verified roster advance before any save requires a fresh review and never claims an old save', () => {
  let call = 0;
  const dependencies = {
    react: { useState: () => [call++===0?'ABSENT':3,()=>{}], useActionState: () => [{kind:'idle'},()=>{},false],
      useSyncExternalStore: () => true },
    'react/jsx-runtime': external('react/jsx-runtime'),
    '../../../../lib/attendance-contracts': marks,
    './actions': {},
  };
  const MarkEditor=route==='attendance'
    ? load<typeof import('../app/workspace/[schoolId]/attendance/row.tsx')>(root+'attendance/row.tsx',dependencies).MarkEditor
    : load<typeof import('../app/workspace/[schoolId]/my-classes/mark-form.tsx')>(root+'my-classes/mark-form.tsx',dependencies).AssignedMarkForm;
  const html=renderToStaticMarkup(MarkEditor({context:{...scope,studentId:recordedId},studentName:'Synthetic recorded learner',
    current:{studentId:recordedId,status:'PRESENT',revision:4}}));
  assert.match(html,/<option value="PRESENT" selected="">Present/);
  assert.match(html,/role="status"[^>]*>A newer mark is now recorded/);
  assert.doesNotMatch(html,/Attendance saved/);
});
}

function routeLink(html:string,text:string){
  const hit=Array.from(html.matchAll(/<a [^>]*href="([^"]+)"[^>]*>([^<]+)<\/a>/g)).find((row)=>row[2]===text);
  assert.ok(hit,'Missing '+text);
  const url=new URL(hit[1].replaceAll('&amp;','&'),origin);
  return {path:url.pathname,query:Object.fromEntries(url.searchParams)};
}

test('assigned roster → ordinary batch → assigned roster preserves the exact exclusive row anchor and date',async()=>{
  const existing=Array.from({length:55},(_,i)=>({
    ...roster[0],studentId:'c742ecdb-4fc8-4ebd-b7cb-'+String(i+1).padStart(12,'0'),
    studentNumber:'PAGE-'+String(i+1).padStart(3,'0'),displayName:'Synthetic numbered learner '+(i+1),
  }));
  const f=fixture('my-classes',{canonicalRoster:existing,eligible:false});
  const first=await f.page({after:''});
  const batchBase='/workspace/'+schoolId+'/attendance/batch',assignedBase='/workspace/'+schoolId+'/my-classes';
  const coordinates={year:yearId,class:classId,date};
  assert.deepEqual(routeLink(first,'Batch attendance'),{path:batchBase,query:{...coordinates,view:'assigned'}});
  const second=routeLink(first,'Next page');
  assert.deepEqual(second,{path:assignedBase,query:{...coordinates,after:'PAGE-024'}});
  const visible=await f.page(second.query);
  assert.match(visible,/Synthetic numbered learner 25/);
  assert.doesNotMatch(visible,/Synthetic numbered learner 24/);
  const batchLink=routeLink(visible,'Batch attendance');
  assert.deepEqual(batchLink,{path:batchBase,query:{...coordinates,view:'assigned',after:'PAGE-024'}});
  const batchHtml=await f.batch(batchLink.query);
  assert.match(batchHtml,/Synthetic numbered learner 25/);
  const back=routeLink(batchHtml,'Class attendance');
  assert.deepEqual(back,second);
  assert.match(await f.page(back.query),/Synthetic numbered learner 25/);
  const exact=policyRequest.replace('/corrections/capabilities','/roster');
  assert.deepEqual(f.calls.filter(([kind])=>kind==='batch roster'),[
    ['batch roster',exact+'?after=PAGE-024&limit=51',token],
  ]);
  assert.deepEqual(f.calls.filter(([kind])=>kind==='roster').map((call)=>call.at(-1)),['','PAGE-024','PAGE-024']);
  assert.deepEqual(f.writes,[]);

  const denied=fixture('my-classes',{canonicalRoster:existing,assigned:false});
  await assert.rejects(denied.batch(batchLink.query),/fixture-not-found/);
  await assert.rejects(denied.page(back.query),/fixture-not-found/);
  await assert.rejects(f.batch({...batchLink.query,class:newId}),/fixture-not-found/);
  await assert.rejects(f.page({...back.query,class:newId}),/fixture-not-found/);
  assert.ok(denied.calls.every(([kind])=>kind!=='batch roster'&&kind!=='roster'));
  assert.equal(f.calls.filter(([kind])=>kind==='batch roster').length,1);
  assert.equal(f.calls.filter(([kind])=>kind==='roster').length,3);
  assert.deepEqual(f.writes,[]);
});

test('school-wide batch retains its existing unanchored class-attendance breadcrumb',async()=>{
  const f=fixture('attendance',{eligible:false});
  const input={year:yearId,class:classId,date,after:cursor,view:'school'};
  const back=routeLink(await f.batch(input),'Class attendance');
  assert.deepEqual(back,{path:'/workspace/'+schoolId+'/attendance',query:{year:yearId,class:classId,date}});
  assert.deepEqual(f.writes,[]);
});

test('a selectable existing staff mark waits for hydration before offering or dispatching its ordinary edit',async()=>{
  const staged=fixture('attendance'),html=await staged.page();
  const row=html.match(/<form[^>]+aria-label="Mark attendance for Synthetic recorded \(S-021\)"[^>]*>.*?<\/form>/)?.[0];
  assert.ok(row,'A signed writable roster must render the existing recorded row');
  assert.match(row,/<option value="PRESENT" selected="">Present/);
  assert.match(row,/name="expectedRevision" value="4"/);
  assert.match(row,/<select[^>]* disabled=""/);
  assert.match(row,/<button(?=[^>]*type="submit")(?=[^>]*disabled="")[^>]*>Save mark/);
  assert.deepEqual(staged.writes,[]);

  const mark={studentId:recordedId,status:'PRESENT',revision:4} as const;
  const saved={studentId:recordedId,status:'EXCUSED',revision:5} as const;
  const ready=fixture('attendance',{editorState:{kind:'idle'},markBody:saved});
  const mounted=ready.editorMarkup(mark);
  assert.match(mounted,/<option value="PRESENT" selected="">Present/);
  assert.doesNotMatch(mounted,/<select[^>]* disabled|<button(?=[^>]*type="submit")(?=[^>]*disabled="")[^>]*>/);
  const form=new FormData();
  form.set('status','EXCUSED');
  form.set('expectedRevision','4');
  assert.deepEqual((await ready.dispatch({kind:'idle'},form)).saved,saved);
  assert.deepEqual(ready.writes,[[token,schoolId,yearId,classId,date,recordedId,{status:'EXCUSED',expectedRevision:4}]]);
});

test('staff attendance holds an ambiguous selected year or class without reading or displaying any marks', async () => {
  for (const options of [
    {academicYears:[year,{...year,id:yearId.toUpperCase(),label:'Conflicting year'}]},
    {academicClasses:[academicClass,{...academicClass,id:classId.toUpperCase(),label:'Conflicting class'}]},
    {academicClasses:[academicClass,{...academicClass,yearId:recordedId,label:'Conflicting class'}]},
    {academicYears:[{...year,startsOn:year.endsOn,endsOn:year.startsOn}]},
  ]) {
    const f = fixture('attendance', options);
    const html = await f.page();
    assert.match(html, /Attendance scope could not be verified/);
    assert.ok(html.includes('href="' + retryPath('attendance') + '"'));
    assert.doesNotMatch(html, /Grade seven|Academic year|Conflicting year|Conflicting class|Synthetic recorded|Synthetic initial|Batch attendance|Attendance corrections|No students are listed/);
    assert.deepEqual(f.calls, [['membership', token]]);
    assert.deepEqual(f.writes, []);
  }
});

test('staff attendance ignores unrelated metadata duplicates but still requires the selected year and class', async () => {
  const otherYear = {...year,id:recordedId,label:'Another year'};
  const otherClass = {...academicClass,id:recordedId,label:'Another class'};
  const f = fixture('attendance', {
    academicYears:[otherYear,year,otherYear], academicClasses:[otherClass,academicClass,otherClass],
  });
  assert.match(await f.page(), /Synthetic recorded/);
  assert.deepEqual(f.calls.filter(([kind])=>kind==='roster'), [['roster',token,schoolId,yearId,classId,date,cursor]]);
  const missing = fixture('attendance', {academicClasses:[otherClass]});
  await assert.rejects(missing.page(), /fixture-not-found/);
  assert.deepEqual(missing.calls, [['membership',token]]);
});

test('assigned attendance keeps the optional activity log off unless the exact class probe succeeds', async () => {
  const noGrant = fixture('my-classes');
  assert.doesNotMatch(await noGrant.page(), />Class activity log<\/a>/);
  assert.deepEqual(noGrant.activityReads, []);

  const exactScope = {schoolId, yearId, classId};
  const exactProbe = [[token, exactScope, group.startsOn]];
  const disabled = fixture('my-classes', {activityAccess: 'disabled'});
  assert.doesNotMatch(await disabled.page(), />Class activity log<\/a>/);
  assert.deepEqual(disabled.activityReads, exactProbe);

  const enabled = fixture('my-classes', {activityAccess: 'enabled'});
  const html = await enabled.page();
  assert.match(html, />Class activity log<\/a>/);
  assert.ok(html.includes(activity.activityPath(exactScope).replaceAll('&', '&amp;')));
  assert.doesNotMatch(html, />Art<\/li>/);
  assert.deepEqual(enabled.activityReads, exactProbe);
});
