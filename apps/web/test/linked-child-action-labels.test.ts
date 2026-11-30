import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { test } from 'node:test';
import { compileFunction } from 'node:vm';
import { createElement, type ReactNode } from 'react';
import { renderToStaticMarkup } from 'react-dom/server';
import ts from 'typescript';
import { schoolIdSchema } from '../lib/contracts.ts';
import { CHILD_PAGE_SIZE } from '../lib/guardian-contracts.ts';
import { memberRecognitionUrl } from '../lib/member-recognition-contracts.ts';
import { libraryReservationUrl } from '../lib/member-library-reservation-contracts.ts';

const routeSource = new URL('../app/workspace/[schoolId]/my-children/page.tsx', import.meta.url);
const {outputText, diagnostics} = ts.transpileModule(readFileSync(routeSource, 'utf8'), {
  fileName: routeSource.pathname, reportDiagnostics: true,
  compilerOptions: {module: ts.ModuleKind.CommonJS, jsx: ts.JsxEmit.ReactJSX, target: ts.ScriptTarget.ES2022, esModuleInterop: true, ignoreDeprecations: '6.0'},
});
assert.deepEqual(diagnostics, []);
const requireExternal = createRequire(import.meta.url);
const school = 'dceced01-7689-4f18-bdda-a90a12815331';
const after = 'dceced01-7689-4f18-bdda-a90a12815332';
const syntheticToken = 'fixture-session';
const child = (seq: number, displayName: string) => ({
  studentId: '30e8a900-59aa-4b19-a291-b0892a' + String(seq).padStart(6, '0'), displayName,
});
type Child = ReturnType<typeof child>;
class ApiError extends Error {
  readonly status:number;
  constructor(status:number) {super("Synthetic private upstream problem"); this.status=status;}
}

function fixture(linked: Child[], config: {recognition?: boolean; reservations?: boolean; signedOut?: boolean; wrongSchool?: boolean; linkedFailure?:Error; membershipFailure?:Error} = {}) {
  const calls: unknown[][] = [];
  const libraryTickets: unknown[][] = [];
  const recognitionTickets: unknown[][] = [];
  const handlers: Record<string, unknown> = {
    'next/navigation': {
      notFound() {throw new Error('fixture-not-found');},
      redirect(path: string) {throw new Error('fixture-redirect-' + path);},
    },
    'next/link': ({children, ...attributes}: {children?: ReactNode;href: string}) => createElement('a', attributes, children),
    '../../../mark': {EduverseMark: () => null},
    '../../../../lib/api': {
      ApiError,
      async memberships(token: string) {
        calls.push(['memberships', token]);
        if(config.membershipFailure)throw config.membershipFailure;
        return config.wrongSchool ? [] : [{id: school, displayName: 'Synthetic School'}];
      },
    },
    '../../../../lib/auth': {key: () => 'synthetic-key', async sessionToken() {return config.signedOut ? null : syntheticToken;}},
    '../../../../lib/contracts': {schoolIdSchema},
    '../../../../lib/guardian-contracts': {CHILD_PAGE_SIZE},
    '../../../../lib/guardian-api': {
      async linkedChildren(token: string, id: string, cursor?: string) {
        calls.push(['linked', token, id, cursor]);
        if(config.linkedFailure)throw config.linkedFailure;
        return linked;
      },
    },
    '../../../../lib/member-library-reservation-api': {
      async getMemberLibraryReservationCapability(token: string, id: string) {
        calls.push(['library', token, id]);
        return {canReadLinkedChildren: config.reservations ?? true};
      },
    },
    '../../../../lib/member-recognition-api': {
      async getMemberRecognitionCaps(token: string, id: string) {
        calls.push(['recognition', token, id]);
        return {canReadLinkedChildren: config.recognition ?? true};
      },
    },
    '../../../../lib/member-library-reservation-ticket': {
      async sealLibraryReservation(...args: unknown[]) {
        libraryTickets.push(args);
        return 'library-selection-' + libraryTickets.length;
      },
    },
    '../../../../lib/member-recognition-ticket': {
      async sealMemberRecognition(...args: unknown[]) {
        recognitionTickets.push(args);
        return 'recognition-selection-' + recognitionTickets.length;
      },
    },
    '../../../../lib/member-library-reservation-contracts': {libraryReservationUrl},
    '../../../../lib/member-recognition-contracts': {memberRecognitionUrl},
  };
  const module = {exports: {}};
  compileFunction(outputText, ['require', 'module', 'exports'], {filename: routeSource.pathname})(
    (specifier: string) => handlers[specifier] ?? requireExternal(specifier), module, module.exports,
  );
  const page = module.exports as {default: (props: {params: Promise<{schoolId: string}>; searchParams: Promise<{after?: string}>}) => Promise<ReactNode>};
  return {calls, libraryTickets, recognitionTickets,
    async render(cursor?: string) {
      return renderToStaticMarkup(await page.default({params: Promise.resolve({schoolId: school}), searchParams: Promise.resolve({after: cursor})}));
    },
  };
}

test('the real linked-child page gives each existing action a visible-name-compatible child label and the same sealed URL', async () => {
  const profiles = [child(1, 'Asha <Example>'), child(2, 'Leo Example')];
  const {render, calls, libraryTickets, recognitionTickets} = fixture(profiles);
  const html = await render(after);
  assert.match(html, /aria-label="View positive recognition for Asha &lt;Example&gt;">View positive recognition<\/a>/);
  assert.match(html, /aria-label="View library reservations for Leo Example">View library reservations<\/a>/);
  assert.match(html, /href="[^"]+\/my-recognition\?selection=recognition-selection-1" aria-label="View positive recognition for Asha/);
  assert.match(html, /href="[^"]+\/my-library\/reservations\?selection=library-selection-2" aria-label="View library reservations for Leo/);
  assert.match(html, /<ul class="academic-list" role="list">/);
  assert.deepEqual(calls, [['memberships', syntheticToken], ['linked', syntheticToken, school, after], ['library', syntheticToken, school], ['recognition', syntheticToken, school]]);
  assert.deepEqual(libraryTickets, profiles.map(({studentId}) =>
    ['synthetic-key', syntheticToken, school, {kind: 'child', child: studentId, childAfter: after}]));
  assert.deepEqual(recognitionTickets, profiles.map(({studentId}) =>
    ['synthetic-key', syntheticToken, school, {kind: 'list', owner: {kind: 'child', child: studentId, childAfter: after}}]));
  assert(!profiles.some(({studentId}) => html.includes(studentId)));
});

test('a page-local ordinal distinguishes duplicate spoken names without using an identifier', async () => {
  const profiles = [child(1, 'Alex Example'), child(2, ' Alex  Example '), child(3, 'Other Learner')];
  const {render} = fixture(profiles);
  const html = await render();
  assert.match(html, /aria-label="View positive recognition for Alex Example, linked student 1 on this page"/);
  assert.match(html, /aria-label="View positive recognition for Alex Example, linked student 2 on this page"/);
  assert.match(html, /aria-label="View library reservations for Other Learner"/);
  assert(!profiles.some(({studentId}) => html.includes(studentId)));
});

test('empty or capability-limited views do not gain actions, and unchanged membership checks run before any delegated links', async () => {
  const empty = fixture([]);
  assert.match(await empty.render(), /No students are linked/);
  assert.deepEqual(empty.calls, [['memberships', syntheticToken], ['linked', syntheticToken, school, undefined]]);
  const disabled = fixture([child(1, 'Only Example')], {recognition: false, reservations: false});
  const inactive = await disabled.render();
  assert.doesNotMatch(inactive, /View positive recognition|View library reservations/);
  assert.deepEqual(disabled.libraryTickets, []);
  assert.deepEqual(disabled.recognitionTickets, []);
  const anonymous = fixture([child(1, 'Only Example')], {signedOut: true});
  await assert.rejects(anonymous.render(), /fixture-redirect-\/workspace/);
  assert.deepEqual(anonymous.calls, []);
  const unrelated = fixture([child(1, 'Only Example')], {wrongSchool: true});
  await assert.rejects(unrelated.render(), /fixture-not-found/);
  assert.deepEqual(unrelated.calls, [['memberships', syntheticToken]]);
});

test('label scope is limited to visible children, and the same page-size caps are preserved', async () => {
  const visible = Array.from({length: CHILD_PAGE_SIZE}, (_, index) => child(index + 1, 'Fixture Learner ' + (index + 1)));
  const hidden = child(CHILD_PAGE_SIZE + 1, visible[0]!.displayName);
  const {render, recognitionTickets, libraryTickets} = fixture([...visible, hidden]);
  const html = await render();
  assert.match(html, /aria-label="View positive recognition for Fixture Learner 1"/);
  assert.doesNotMatch(html, /for Fixture Learner 1, linked student/);
  assert.match(html, /Next page/);
  assert(!html.includes(hidden.studentId));
  assert.equal(recognitionTickets.length, CHILD_PAGE_SIZE);
  assert.equal(libraryTickets.length, CHILD_PAGE_SIZE);
});


test('a temporary linked-child outage offers only an exact school and page retry, never an empty list or child actions', async () => {
  for (const problem of [new ApiError(503),new DOMException('Synthetic private timeout','TimeoutError')]){
    for (const cursor of [undefined,after]){
      const f=fixture([child(1,'Private learner canary')],{linkedFailure:problem});
      const html=await f.render(cursor);
      assert.match(html,/role="alert">We couldn’t check your linked students/);
      assert.doesNotMatch(html,/No students|No additional students|Synthetic private|Private learner canary|View positive recognition|View library reservations|Next page|First page/);
      const href=html.match(/aria-describedby="linked-children-unavailable" href="([^"]+)">Reload linked students/)?.[1];
      assert.equal(href,'/workspace/'+school+'/my-children'+(cursor?'?after='+cursor:''));
      assert.deepEqual(f.calls,[['memberships',syntheticToken],['linked',syntheticToken,school,cursor]]);
      assert.deepEqual(f.recognitionTickets,[]);
      assert.deepEqual(f.libraryTickets,[]);
    }
  }
  const ready=fixture([child(1,'Previously linked learner')]);
  assert.match(await ready.render(after),/Previously linked learner/);
  assert.deepEqual(ready.calls[1],['linked',syntheticToken,school,after]);
});

test('linked-child retry does not catch lost authority, unexpected code failures or membership outages', async () => {
  for(const status of [401,403,404,429]){
    const failure=new ApiError(status);
    const f=fixture([],{linkedFailure:failure});
    await assert.rejects(f.render(after), status===401 ? /fixture-redirect-\/workspace/ :
      status===403||status===404 ? /fixture-not-found/ : failure);
    assert.deepEqual(f.calls,[['memberships',syntheticToken],['linked',syntheticToken,school,after]]);
  }
  const problem=new ApiError(503);
  const membership=fixture([],{membershipFailure:problem});
  await assert.rejects(membership.render(after),problem);
  assert.deepEqual(membership.calls,[['memberships',syntheticToken]]);
  const invalid=fixture([],{linkedFailure:new TypeError('Synthetic programming error')});
  await assert.rejects(invalid.render(after),TypeError);
});
