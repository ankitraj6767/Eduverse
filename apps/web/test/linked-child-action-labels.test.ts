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
import * as familyReportContracts from '../lib/family-report-card-contracts.ts';
import { memberRecognitionUrl } from '../lib/member-recognition-contracts.ts';
import { libraryReservationUrl } from '../lib/member-library-reservation-contracts.ts';
import * as conferenceContracts from '../lib/member-conference-contracts.ts';
import * as conferenceTickets from '../lib/member-conference-ticket.ts';
import * as rescheduleTickets from '../lib/conference-reschedule-ticket.ts';
import * as conferenceReservationReader from '../lib/member-conference-reservation-read.ts';

const routeSource = new URL('../app/workspace/[schoolId]/my-children/page.tsx', import.meta.url);
const {outputText, diagnostics} = ts.transpileModule(readFileSync(routeSource, 'utf8'), {
  fileName: routeSource.pathname, reportDiagnostics: true,
  compilerOptions: {module: ts.ModuleKind.CommonJS, jsx: ts.JsxEmit.ReactJSX, target: ts.ScriptTarget.ES2022, esModuleInterop: true, ignoreDeprecations: '6.0'},
});
assert.deepEqual(diagnostics, []);
const requireExternal = createRequire(import.meta.url);
const school = 'dceced01-7689-4f18-bdda-a90a12815331';
const after = '30e8a900-59aa-4b19-a291-b0892a000000';
const syntheticToken = 'fixture-session';
const ticketKey = new Uint8Array(32).fill(41);
const child = (seq: number, displayName: string) => ({
  studentId: '30e8a900-59aa-4b19-a291-b0892a' + String(seq).padStart(6, '0'), displayName,
});
type Child = ReturnType<typeof child>;
class ApiError extends Error {
  readonly status:number;
  constructor(status:number) {super("Synthetic private upstream problem"); this.status=status;}
}

function fixture(linked: Child[], config: {recognition?: boolean; reservations?: boolean; signedOut?: boolean; wrongSchool?: boolean; linkedFailure?:Error; membershipFailure?:Error; conferences?: boolean | Error; schoolId?: string; rechecked?: Child[] | Error} = {}) {
  const selectedSchool = config.schoolId ?? school;
  const calls: unknown[][] = [];
  const rosterReads: unknown[][] = [];
  const libraryTickets: unknown[][] = [];
  const recognitionTickets: unknown[][] = [];
  const handlers: Record<string, unknown> = {
    'next/navigation': {
      notFound() {throw new Error('fixture-not-found');},
      redirect(path: string) {throw new Error('fixture-redirect-' + path);},
    },
    'next/link': ({children, ...attributes}: {children?: ReactNode;href: string}) => createElement('a', attributes, children),
    '../../../mark': {EduverseMark: () => null},
    './history-guard': {LinkedChildrenHistoryGuard: () => null},
    '../../../../lib/api': {
      ApiError,
      async memberships(token: string) {
        calls.push(['memberships', token]);
        if(config.membershipFailure)throw config.membershipFailure;
        return config.wrongSchool ? [] : [{id: selectedSchool, displayName: 'Synthetic School'}];
      },
    },
    '../../../../lib/auth': {key: () => 'synthetic-key', async sessionToken() {return config.signedOut ? null : syntheticToken;}},
    '../../../../lib/contracts': {schoolIdSchema},
    '../../../../lib/guardian-contracts': {CHILD_PAGE_SIZE},
    '../../../../lib/family-report-card-contracts': familyReportContracts,
    '../../../../lib/guardian-api': {
      async linkedChildren(token: string, id: string, cursor: string | undefined, size: number, options: unknown) {
        calls.push(['linked', token, id, cursor]);
        rosterReads.push([token, id, cursor, size, options]);
        if(config.linkedFailure)throw config.linkedFailure;
        if(rosterReads.length > 1 && config.rechecked !== undefined){
          if(config.rechecked instanceof Error)throw config.rechecked;
          return config.rechecked;
        }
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
    '../../../../lib/member-conference-api': {
      async memberConferencesEnabled(token: string, id: string) {
        if (config.conferences === undefined) return false;
        calls.push(['conferences', token, id]);
        if (config.conferences instanceof Error) throw config.conferences;
        return config.conferences;
      },
    },
    '../../../../lib/member-transport-api': {
      async memberTransportEnabled(token: string, id: string) {
        calls.push(['transport', token, id]);
        return false;
      },
    },
    '../../../../lib/member-transport-contracts': {},
    '../../../../lib/member-transport-ticket': {},
    '../../../../lib/member-conference-contracts': conferenceContracts,
    '../../../../lib/member-conference-ticket': {
      async sealMemberConference(key: string, token: string, id: string, selection: conferenceContracts.MemberConferenceSelection) {
        assert.equal(key, 'synthetic-key');
        return conferenceTickets.sealMemberConference(ticketKey, token, id, selection);
      },
    },
  };
  const module = {exports: {}};
  compileFunction(outputText, ['require', 'module', 'exports'], {filename: routeSource.pathname})(
    (specifier: string) => handlers[specifier] ?? requireExternal(specifier), module, module.exports,
  );
  const page = module.exports as {default: (props: {params: Promise<{schoolId: string}>; searchParams: Promise<{after?: string}>}) => Promise<ReactNode>};
  return {calls, rosterReads, libraryTickets, recognitionTickets,
    async render(cursor?: string) {
      return renderToStaticMarkup(await page.default({params: Promise.resolve({schoolId: selectedSchool}), searchParams: Promise.resolve({after: cursor})}));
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
  assert.deepEqual(calls, [['memberships', syntheticToken], ['linked', syntheticToken, school, after], ['transport', syntheticToken, school], ['library', syntheticToken, school], ['recognition', syntheticToken, school], ['linked', syntheticToken, school, after]]);
  assert.deepEqual(libraryTickets, profiles.map(({studentId}) =>
    ['synthetic-key', syntheticToken, school, {kind: 'child', child: studentId, childAfter: after}]));
  assert.deepEqual(recognitionTickets, profiles.map(({studentId}) =>
    ['synthetic-key', syntheticToken, school, {kind: 'list', owner: {kind: 'child', child: studentId, childAfter: after}}]));
  const elsewhere=profiles.reduce((text,{studentId})=>{
    const href=familyReportContracts.familyReportUrl(school,{mode:'children',child:studentId,childAfter:after}).replaceAll('&','&amp;');
    assert.ok(text.includes('href="'+href+'"'));
    return text.replace('href="'+href+'"','');
  },html);
  assert(!profiles.some(({studentId}) => elsewhere.includes(studentId)));
});

test('second exact private roster proof drops stale child actions and preserves a sibling and another school', async()=>{
  const removed=child(1,'Former first learner'),sibling=child(2,'Retained sibling');
  const cursor=child(0,'Page anchor').studentId;
  const a=fixture([removed,sibling],{rechecked:[sibling],conferences:true});
  const rendered=await a.render(cursor);
  assert.doesNotMatch(rendered,/Former first learner|View library reservations|View positive recognition|View conferences|selection=/);
  assert.match(rendered,/<strong>Retained sibling<\/strong>/);
  assert.match(rendered,/Reload available actions/);
  assert.deepEqual(a.rosterReads,Array.from({length:2},()=>[syntheticToken,school,cursor,CHILD_PAGE_SIZE+1,{requireCompleteResponse:true}]));
  assert.equal(a.calls.at(-1)?.[0],'linked');
  const willow='dceced01-7689-4f18-bdda-a90a12815333';
  const b=fixture([child(3,'Own Willow learner')],{schoolId:willow});
  const willowHtml=await b.render();
  assert.match(willowHtml,/View positive recognition for Own Willow learner/);
  assert.doesNotMatch(willowHtml,/Former first learner|Retained sibling/);
  assert.deepEqual(b.rosterReads,Array.from({length:2},()=>[syntheticToken,willow,undefined,CHILD_PAGE_SIZE+1,{requireCompleteResponse:true}]));
});

test('unavailable final link proof never renders retained rows, links or paging as current', async()=>{
  for(const failure of [new ApiError(502),new DOMException('Synthetic timeout','TimeoutError')]){
    const f=fixture([child(1,'Private old learner')],{rechecked:failure});
    const rendered=await f.render(after);
    assert.match(rendered,/Reload linked students/);
    assert.doesNotMatch(rendered,/Private old learner|View positive recognition|View library reservations|selection=|No additional students|Next page|First page/);
    assert.deepEqual(f.rosterReads,Array.from({length:2},()=>[syntheticToken,school,after,CHILD_PAGE_SIZE+1,{requireCompleteResponse:true}]));
  }
  for(const status of [401,403,404]){
    const f=fixture([child(1,'Private old learner')],{rechecked:new ApiError(status)});
    await assert.rejects(f.render(after),status===401?/fixture-redirect-\/workspace/:/fixture-not-found/);
    assert.equal(f.rosterReads.length,2);
  }
});

test('a page-local ordinal distinguishes duplicate spoken names without using an identifier', async () => {
  const profiles = [child(1, 'Alex Example'), child(2, ' Alex  Example '), child(3, 'Other Learner')];
  const {render} = fixture(profiles);
  const html = await render();
  assert.match(html, /aria-label="View positive recognition for Alex Example, linked student 1 on this page"/);
  assert.match(html, /aria-label="View positive recognition for Alex Example, linked student 2 on this page"/);
  assert.match(html, /aria-label="View library reservations for Other Learner"/);
  // Existing sealed links and visible/accessibility text still never include a raw ID.
  const elsewhere=profiles.reduce((text,{studentId})=>text.replace(
    familyReportContracts.familyReportUrl(school,{mode:'children',child:studentId}).replaceAll('&','&amp;'),''),html);
  assert(!profiles.some(({studentId}) => elsewhere.includes(studentId)));
});

test('empty or capability-limited views do not gain actions, and unchanged membership checks run before any delegated links', async () => {
  const empty = fixture([], {conferences: true});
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
      const f=fixture([child(1,'Private learner canary')],{linkedFailure:problem,conferences:true});
      const html=await f.render(cursor);
      assert.match(html,/role="alert">We couldn’t check your linked students/);
      assert.doesNotMatch(html,/No students|No additional students|Synthetic private|Private learner canary|View positive recognition|View library reservations|View conferences|Next page|First page/);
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


async function renderConference(target:URL,{linked,enabled=true,calls}: {linked:Child[];enabled?:boolean;calls:unknown[][]}) {
  const file=new URL('../app/workspace/[schoolId]/my-conferences/page.tsx',import.meta.url);
  const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file.pathname,reportDiagnostics:true,
    compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022}});
  assert.deepEqual(diagnostics,[]);
  const conferenceLib='../../../../lib/';
  const mod={exports:{}};
  const deps:Record<string,unknown>={
    'next/navigation':{notFound(){throw new Error('fixture-not-found');}},
    [conferenceLib+'academic-view']:{academicView:<T,>(read:Promise<T>)=>read,signedSchool:async(id:string)=>{
      calls.push(['school',id]);return {school:{id:school,displayName:'Synthetic School'},token:syntheticToken};
    }},
    [conferenceLib+'api']:{ApiError},
    [conferenceLib+'auth']:{key:()=>ticketKey},
    [conferenceLib+'guardian-contracts']:{CHILD_PAGE_SIZE},
    [conferenceLib+'member-conference-api']:{
      IncompleteMemberConferencePage: class IncompleteMemberConferencePage extends Error {},
      async exactActiveMemberConferenceReservation(){assert.fail('No exact reservation read on ordinary linked-child entry');},
      async memberConferencesEnabled(token:string,id:string){calls.push(['conferences',token,id]);return enabled;},
      async memberConferenceChildren(token:string,id:string,after?:string){
        calls.push(['linked',token,id,after]);return linked.filter(({studentId})=>!after||studentId>after);
      },
      async memberConferenceList(token:string,id:string,childId:string,kind:string,after?:string){
        calls.push([kind,token,id,childId,after]);return [];
      },
    },
    [conferenceLib+'member-conference-contracts']:conferenceContracts,
    [conferenceLib+'member-conference-ticket']:conferenceTickets,
    [conferenceLib+'conference-reschedule-ticket']:rescheduleTickets,
    [conferenceLib+'member-conference-reservation-read']:conferenceReservationReader,
    '../homework/frame':{HomeworkFrame:({children}:{children:ReactNode})=>createElement('main',{},children)},
    '../my-report-cards/print-controls':{RevalidatePrivatePage:()=>null},
    './review-form':{ConferenceReviewForm:()=>assert.fail('No action review on child entry')},
    './conferences.module.css':{},
  };
  compileFunction(outputText,['require','module','exports'],{filename:file.pathname})(
    (specifier:string)=>deps[specifier]??requireExternal(specifier),mod,mod.exports);
  const {default:Page}=mod.exports as typeof import('../app/workspace/[schoolId]/my-conferences/page.tsx');
  return renderToStaticMarkup(await Page({params:Promise.resolve({schoolId:school}),
    searchParams:Promise.resolve(Object.fromEntries(target.searchParams))}));
}

test('a verified later linked-child row opens that child’s existing conference lists without repeating the chooser',async()=>{
  const originCursor='20e7f634-91a5-4b7c-8ab9-c9a003504426';
  const visible=Array.from({length:CHILD_PAGE_SIZE},(_,index)=>child(index+1,'Fixture child '+(index+1)));
  const lookahead=child(CHILD_PAGE_SIZE+1,'Lookahead-only child');
  const selected=visible.at(-2)!;
  const listed=[...visible,lookahead];
  const f=fixture(listed,{conferences:true});
  const html=await f.render(originCursor);
  const links=[...html.matchAll(/href="([^"]+\/my-conferences\?selection=[^"]+)" aria-label="View conferences for ([^"]+)">View conferences<\/a>/g)];
  assert.equal(links.length,CHILD_PAGE_SIZE);
  assert.doesNotMatch(html,/View conferences for Lookahead-only child/);
  assert.equal(f.calls.filter(([kind])=>kind==='conferences').length,1);
  const found=links.at(-2)!;
  assert.equal(found[2],selected.displayName);
  assert(!links.some(([link])=>listed.some(({studentId})=>link.includes(studentId))));
  const url=new URL(found[1]!,'https://fixture.example');
  assert.equal(url.pathname,'/workspace/'+school+'/my-conferences');
  assert.deepEqual([...url.searchParams.keys()],['selection']);
  assert.deepEqual(await conferenceTickets.openMemberConference(ticketKey,url.searchParams.get('selection')!,syntheticToken,school),
    {kind:'child',child:selected.studentId,childAfter:originCursor});
  const reads:unknown[][]=[];
  const page=await renderConference(url,{linked:listed,calls:reads});
  assert.match(page,new RegExp('Conferences for '+selected.displayName));
  assert.doesNotMatch(page,/Choose a linked child|Lookahead-only child/);
  assert.deepEqual(reads,[['school',school],['conferences',syntheticToken,school],['linked',syntheticToken,school,originCursor],
    ['slots',syntheticToken,school,selected.studentId,undefined],['reservations',syntheticToken,school,selected.studentId,undefined]]);

  const revoked:unknown[][]=[];
  await assert.rejects(renderConference(url,{linked:listed.filter(row=>row!==selected),calls:revoked}),/fixture-not-found/);
  assert.deepEqual(revoked,reads.slice(0,3));
  const disabled:unknown[][]=[];
  await assert.rejects(renderConference(url,{linked:listed,enabled:false,calls:disabled}),/fixture-not-found/);
  assert.deepEqual(disabled,reads.slice(0,2));
  for(const conferences of [false,new ApiError(503)]){
    assert.doesNotMatch(await fixture([selected],{conferences}).render(originCursor),/View conferences/);
  }
});

test('a complete current guardian page opens the same child report selection with no eager report reads',async()=>{
  const anchor=child(10,'First page anchor').studentId;
  const profiles=[child(11,'Same Name'),child(12,'Same  Name')];
  const f=fixture(profiles);
  const html=await f.render(anchor);
  const choices=Array.from(html.matchAll(/href="([^"]+)" aria-label="(View released reports for [^"]+)">View released reports<\/a>/g));
  assert.equal(choices.length,2);
  choices.forEach((choice,index)=>{
    const url=new URL(choice[1]!.replaceAll('&amp;','&'),'https://fixture.example');
    assert.equal(url.pathname,'/workspace/'+school+'/my-report-cards');
    assert.deepEqual(Object.fromEntries(url.searchParams),{mode:'children',child:profiles[index]!.studentId,childAfter:anchor});
    assert.equal(choice[2],'View released reports for Same Name, linked student '+(index+1)+' on this page');
  });
  assert.deepEqual(f.rosterReads,Array.from({length:2},()=>[syntheticToken,school,anchor,CHILD_PAGE_SIZE+1,{requireCompleteResponse:true}]));
  assert.deepEqual(f.calls,[['memberships',syntheticToken],['linked',syntheticToken,school,anchor],['transport',syntheticToken,school],
    ['library',syntheticToken,school],['recognition',syntheticToken,school],['linked',syntheticToken,school,anchor]]);
});

test('no report action survives changed, incomplete or invalid linked-child roster evidence',async()=>{
  const a=child(11,'First linked learner'),b=child(12,'Second linked learner'),cursor=child(10,'Page anchor').studentId;
  for(const f of [
    fixture([a,b],{rechecked:[b]}),
    fixture([a,b],{rechecked:new ApiError(502)}),
    fixture([a,b],{rechecked:[a,{...b,displayName:'Changed learner'}]}),
    fixture([a,a]),
    fixture([b,a]),
    fixture([child(9,'On an earlier page'),b]),
  ]){
    assert.doesNotMatch(await f.render(cursor),/View released reports|my-report-cards/);
  }
});
