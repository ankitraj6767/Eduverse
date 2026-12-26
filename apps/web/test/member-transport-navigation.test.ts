import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { test } from 'node:test';
import { compileFunction } from 'node:vm';
import { createElement, type ReactNode } from 'react';
import { renderToStaticMarkup } from 'react-dom/server';
import { EncryptJWT, jwtDecrypt } from 'jose';
import ts from 'typescript';
import * as calendar from '../lib/calendar-event-contracts.ts';
import { schoolIdSchema } from '../lib/contracts.ts';
import * as guardian from '../lib/guardian-contracts.ts';
import { CHILD_PAGE_SIZE } from '../lib/guardian-contracts.ts';
import * as reportContracts from '../lib/family-report-card-contracts.ts';
import * as stop from '../lib/member-transport-contracts.ts';
import * as stopTicket from '../lib/member-transport-ticket.ts';
import * as trips from '../lib/member-transport-trip-contracts.ts';
import * as tripTicket from '../lib/member-transport-trip-ticket.ts';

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

const root = '../app/workspace/[schoolId]/my-transport/';
const schoolId = '9eca3aac-9850-4a0f-a905-623427775c4c', otherSchool = '9eca3aac-9850-4a0f-a905-623427775c4d';
const selectedId = '9eca3aac-9850-4a0f-a905-623427775c4e', cursor = '9eca3aac-9850-4a0f-a905-623427775c4f';
const otherChild = '9eca3aac-9850-4a0f-a905-623427775c50';
const child = {studentId:selectedId,displayName:'Synthetic linked child'};
const peer = {studentId:otherChild,displayName:'Synthetic peer child'};
const origin = 'https://eduverse.example';
const session = 'synthetic-session-one';
const key = Buffer.alloc(32, 197);
const day = '2024-02-28';
const schoolDate='2024-03-02',windowPath='/api/v1/schools/'+schoolId+'/my-transport/trip-window';
const exact = {kind:'child',studentId:selectedId,after:cursor} as const;
type Route = 'stop'|'trips';
type Query = Record<string, string | string[] | undefined>;
class ApiError extends Error {
  readonly status: number;
  constructor(status: number) {super('Synthetic upstream error'); this.status = status;}
}
type Options = {session?: string | null; school?: string; enabled?: boolean; linked?: boolean; self?: boolean;
  absentCurrent?: boolean; linkedReplies?: (typeof child[]|number|Response)[]; assignmentFailure?: number|Error; assignmentEnvelope?:{status:number;range?:string;media?:string;raw?:string}; tripStatus?: 401|403|404; tripTimezone?:string;
  transportCapabilityGate?:Promise<void>; transportCapabilityStatus?:number;
  windowReply?:number; windowDates?:{schoolToday:string;earliestDay:string}; windowRange?:string;
  tripEnvelope?:{status:number;range?:string;empty?:boolean}};
function fixture(options: Options={}) {
  const calls: unknown[][]=[];
  const strictLinkedReads: unknown[]=[];
  const userSession = options.session === undefined ? session : options.session;
  const tenant=options.school ?? schoolId;
  const api = {
    ApiError,
    memberships: async (token: string) => {
      calls.push(['membership',token]);
      return [{id:tenant,displayName:'Synthetic school'}];
    },
    async response(path:string, token:string) {
      calls.push(['api',path,token]);
      let body: object;
      if (path.endsWith('/capabilities')) {
        if(options.transportCapabilityGate)await options.transportCapabilityGate;
        if(options.transportCapabilityStatus)throw new ApiError(options.transportCapabilityStatus);
        body={enabled:options.enabled ?? true};
      }
      else if (path.endsWith('/assignment')) {
        if (options.absentCurrent) throw new ApiError(404);
        if (options.assignmentFailure instanceof Error) throw options.assignmentFailure;
        if (options.assignmentFailure !== undefined) throw new ApiError(options.assignmentFailure);
        const assignment = {routeLabel:'Current route',stopLabel:'Current stop',pickup:'08:00',dropOff:null,timezone:'Asia/Kolkata'};
        const envelope = options.assignmentEnvelope;
        const assignmentHeaders=new Headers();
        if(envelope?.range!==undefined)assignmentHeaders.set('Content-Range',envelope.range);
        if(envelope?.media!==undefined)assignmentHeaders.set('Content-Type',envelope.media);
        return envelope?.raw===undefined
          ? Response.json(assignment,{status:envelope?.status??200,headers:assignmentHeaders})
          : new Response(envelope.raw,{status:envelope.status,headers:assignmentHeaders});
      } else if (path.endsWith('/trip-window')) {
        if(options.windowReply && options.windowReply>=400)throw new ApiError(options.windowReply);
        return Response.json({schoolToday:schoolDate,earliestDay:'2024-01-31',...options.windowDates,timezone:'Asia/Kolkata'},
          {status:options.windowReply??200, headers:options.windowRange===undefined?{}:{'Content-Range':options.windowRange}});
      } else if(path.endsWith('/trips?day='+schoolDate)) {
        if(options.tripStatus)throw new ApiError(options.tripStatus);
        body=[{serviceOn:schoolDate,routeLabel:'Recorded exact day route',stopLabel:'Recorded exact day stop',direction:'DROP_OFF',
          state:'ENDED',attendance:'DROPPED_OFF',scheduledTime:'16:45',timezone:options.tripTimezone??'Asia/Kolkata'}];
      } else if (path.endsWith('/trips?day='+day)) {
        if (options.tripStatus) throw new ApiError(options.tripStatus);
        body=[{serviceOn:day,routeLabel:'Past route',stopLabel:'Past stop',direction:'PICKUP',
          state:'ENDED',attendance:'BOARDED',scheduledTime:'07:45',timezone:options.tripTimezone??'Asia/Kolkata'}];
      } else return assert.fail('Unexpected exact transport path: '+path);
      if(path.includes('/trips?')) {
        const envelope=options.tripEnvelope;
        return Response.json(envelope?.empty ? [] : body,{status:envelope?.status??200,
          headers:envelope?.range===undefined?{}:{'Content-Range':envelope.range}});
      }
      return {json:async()=>body};
    },
  };
  const auth={key:()=>key,sessionToken:async()=>userSession};
  const navigation = {notFound:()=>{throw new Error('fixture-not-found');},redirect:(path:string)=>{throw new Error('fixture-redirect '+path);}};
  const academic = load('../lib/academic-view.ts',{'next/navigation':navigation,'server-only':{},'./api':api,'./auth':auth,'./contracts':{schoolIdSchema}});
  const stopApi = load('../lib/member-transport-api.ts', {'server-only':{}, zod:external('zod'),'./api':api,'./member-transport-contracts':stop});
  const tripApi = load('../lib/member-transport-trip-api.ts', {'server-only':{}, zod:external('zod'),'./api':api,
    './calendar-event-contracts':calendar,'./member-transport-trip-contracts':trips});
  const commonDeps = {
    'academic-view':academic, api, auth,
    'calendar-event-contracts':calendar,
    'guardian-api':{linkedChildren:async (token:string,school:string,after:string|undefined,limit:number,
        strict?: {requireCompleteResponse:true})=>{
      calls.push(['links',token,school,after,limit]);
      strictLinkedReads.push(strict);
      if (options.linkedReplies) {
        const reply=options.linkedReplies.shift();
        assert.notEqual(reply,undefined,'Unexpected repeat roster read');
        if (typeof reply==='number') throw new ApiError(reply);
        if (reply instanceof Response) {
          const real=load<typeof import('../lib/guardian-api.ts')>('../lib/guardian-api.ts',{
            'server-only':{}, zod:external('zod'), './guardian-contracts':guardian,
            './api':{ApiError,response:async(path:string, bearer:string)=>{
              assert.equal(path,'/api/v1/schools/'+school+'/my-children?'+new URLSearchParams({
                limit:String(limit), ...(after?{after}:{}),
              }));
              assert.equal(bearer,token);
              return reply;
            }},
          });
          return real.linkedChildren(token,school,after,limit,strict);
        }
        return reply;
      }
      return options.linked===false ? [] : [child,peer];
    }},
    'guardian-contracts':{CHILD_PAGE_SIZE},
    'family-report-card-contracts':reportContracts,
    'member-transport-api':stopApi,'member-transport-contracts':stop,'member-transport-ticket':stopTicket,
    'member-transport-trip-api':tripApi,'member-transport-trip-contracts':trips,'member-transport-trip-ticket':tripTicket,
    'student-homework-api':{ownStudent:async (token:string,school:string)=>{
      calls.push(['own',token,school]);
      if (!options.self) throw new ApiError(404);
      return {studentId:selectedId};
    }},
  };
  async function page(route:Route, query:Query) {
    const prefix = route==='stop' ? '../../../../lib/' : '../../../../../lib/';
    const nesting = route==='stop' ? '../' : '../../';
    const deps:Record<string,unknown> = {
      'next/navigation':navigation,'react/jsx-runtime':external('react/jsx-runtime'), zod:external('zod'),
      [nesting+'homework/frame']:{HomeworkFrame:({children,title}:{children:ReactNode;title:string})=>createElement('main',null,createElement('h1',null,title),children)},
      [nesting+'my-report-cards/print-controls']:{RevalidatePrivatePage:()=>null},
      './stop.module.css':{}, './trips.module.css':{},
    };
    for (const [name, dependency] of Object.entries(commonDeps)) deps[prefix+name]=dependency;
    const pathname = root+(route==='stop' ? 'page.tsx' : 'trips/page.tsx');
    const {default:Page} = load<{default:(input:{params:Promise<{schoolId:string}>;searchParams:Promise<Query>})=>Promise<ReactNode>}>(pathname,deps);
    return renderToStaticMarkup(await Page({params:Promise.resolve({schoolId:tenant}),searchParams:Promise.resolve(query)}));
  }
  const childrenPage=async(after?:string)=>{
    const p='../../../../lib/';
    const deps:Record<string,unknown>={
      'next/navigation':navigation,'react/jsx-runtime':external('react/jsx-runtime'), zod:external('zod'),
      'next/link':({href,children}:{href:string;children:ReactNode})=>createElement('a',{href},children),
      '../../../mark':{EduverseMark:()=>null},
      './history-guard':{LinkedChildrenHistoryGuard:()=>null},
      [p+'contracts']:{schoolIdSchema},
      [p+'member-library-reservation-api']:{getMemberLibraryReservationCapability:async()=>{
        calls.push(['optional library']);return {canReadLinkedChildren:false};}},
      [p+'member-recognition-api']:{getMemberRecognitionCaps:async()=>{
        calls.push(['optional recognition']);return {canReadLinkedChildren:false};}},
      [p+'member-conference-api']:{memberConferencesEnabled:async()=>{
        calls.push(['optional conference']);return false;}},
      [p+'member-library-reservation-contracts']:{},[p+'member-library-reservation-ticket']:{},
      [p+'member-recognition-contracts']:{},[p+'member-recognition-ticket']:{},
      [p+'member-conference-contracts']:{},[p+'member-conference-ticket']:{},
    };
    for(const [name,dependency] of Object.entries(commonDeps)) deps[p+name]=dependency;
    const {default:Page}=load<typeof import('../app/workspace/[schoolId]/my-children/page.tsx')>(
      '../app/workspace/[schoolId]/my-children/page.tsx',deps);
    return renderToStaticMarkup(await Page({params:Promise.resolve({schoolId:tenant}),searchParams:Promise.resolve({after})}));
  };
  return {page,calls,childrenPage,strictLinkedReads};
}

const fromHtml = (html:string,label:string) => {
  const matches=[...html.matchAll(/<a [^>]*href="([^"]+)"[^>]*>([^<]+)<\/a>/g)];
  const href=matches.find(([, , text])=>text===label)?.[1];
  assert.ok(href,'Expected safe navigation '+label);
  return new URL(href.replaceAll('&amp;','&'),origin);
};
const queryOf = (url:URL):Query => Object.fromEntries(url.searchParams);
const apiChoice = (f:ReturnType<typeof fixture>, tail:string) => f.calls.filter(row=>row[0]==='api' && (row[1] as string).endsWith(tail));

test('a linked child with no current stop can visit their exact history without automatically querying a day',async()=>{
  const source=fixture({absentCurrent:true});
  const raw=await stopTicket.sealTransportSelection(key,session,schoolId,exact);
  const html=await source.page('stop',{view:'children',selection:raw});
  assert.match(html,/No current transport stop/);
  assert.doesNotMatch(html,/Synthetic linked child|Past stop/);
  const target=fromHtml(html,'Recorded transport trips');
  assert.equal(target.pathname,trips.memberTransportTripUrl(schoolId));
  assert.deepEqual([...target.searchParams.keys()],['view','selection']);
  assert.doesNotMatch(target.href,new RegExp([selectedId,cursor,session].join('|')));
  const ticket=target.searchParams.get('selection')!;
  assert.deepEqual(await tripTicket.openTransportTripSelection(key,ticket,session,schoolId),exact);
  assert.equal(await stopTicket.openTransportSelection(key,ticket,session,schoolId),null);
  assert.deepEqual(apiChoice(source,'/assignment'),[['api','/api/v1/schools/'+schoolId+'/my-transport/children/'+selectedId+'/assignment',session]]);
  assert.deepEqual(apiChoice(source,'/trip-window'),[]);
  assert.deepEqual(source.calls.map(([kind])=>kind),['membership','api','links','api','links']);
  assert.deepEqual(source.calls.filter(([kind])=>kind==='links'),[
    ['links',session,schoolId,cursor,CHILD_PAGE_SIZE+1],['links',session,schoolId,cursor,CHILD_PAGE_SIZE+1],
  ]);
  assert.deepEqual(source.strictLinkedReads,[{requireCompleteResponse:true},{requireCompleteResponse:true}]);
  const dest=fixture();
  const rendered=await dest.page('trips',queryOf(target));
  assert.match(rendered,/Trips for Synthetic linked child/);
  assert.match(rendered,/Choose transport service date/);
  assert.doesNotMatch(rendered,/Past stop|Current stop/);
  assert.ok(dest.calls.some(row=>row[0]==='links'&&row[3]===cursor));
  assert.deepEqual(apiChoice(dest,'/trips?day='+day),[]);
  const exactRoster=['links',session,schoolId,cursor,CHILD_PAGE_SIZE+1];
  const capability=['api','/api/v1/schools/'+schoolId+'/my-transport/capabilities',session];
  assert.deepEqual(dest.calls,[['membership',session],capability,exactRoster,['api',windowPath,session],capability,exactRoster]);
  assert.deepEqual(dest.strictLinkedReads,[undefined,{requireCompleteResponse:true}]);
});

test('an ambiguous child assignment 404 cannot advertise trip history after the exact link disappears',async()=>{
  const selection=await stopTicket.sealTransportSelection(key,session,schoolId,exact);
  const query={view:'children',selection};
  const exactRoster=['links',session,schoolId,cursor,CHILD_PAGE_SIZE+1];
  for (const latest of [[],[peer],403,404]) {
    const f=fixture({absentCurrent:true,linkedReplies:[[child,peer],latest]});
    await assert.rejects(f.page('stop',query),/fixture-not-found/);
    assert.deepEqual(f.calls.map(([kind])=>kind),['membership','api','links','api','links']);
    assert.deepEqual(f.calls.filter(([kind])=>kind==='links'),[exactRoster,exactRoster]);
  }
  const signedOut=fixture({absentCurrent:true,linkedReplies:[[child,peer],401]});
  await assert.rejects(signedOut.page('stop',query),/fixture-redirect/);
  const unavailable: [NonNullable<Options['linkedReplies']>, number][] = [
    [[Response.json([child],{status:206})],0],
    [[[child,peer],Response.json([child],{headers:{'Content-Range':'items 0-0/2'}})],1],
    [[[child,peer],502],1], [[[child,peer],[child,child]],1],
  ];
  for (const [linkedReplies, expectedAssignmentReads] of unavailable) {
    const f=fixture({absentCurrent:true,linkedReplies});
    const html=await f.page('stop',query);
    assert.match(html,/Current transport stop unavailable/);
    assert.doesNotMatch(html,/Synthetic linked child|Synthetic peer child|No current transport stop|No linked children|Recorded transport trips|Next page/);
    assert.deepEqual(queryOf(fromHtml(html,'Reload this transport stop')),query);
    assert.equal(apiChoice(f,'/assignment').length,expectedAssignmentReads);
    assert.deepEqual(apiChoice(f,'/trip-window'),[]);
  }
});

test('recorded and current stops stay distinct when returning to the exact selected child',async()=>{
  const f=fixture();
  const source=await tripTicket.sealTransportTripSelection(key,session,schoolId,exact);
  const history=await f.page('trips',{view:'children',selection:source,day});
  assert.match(history,/Past stop/);
  assert.doesNotMatch(history,/Current stop/);
  assert.deepEqual(apiChoice(f,'/trips?day='+day),[['api','/api/v1/schools/'+schoolId+'/my-transport/children/'+selectedId+'/trips?day='+day,session]]);
  assert.deepEqual(apiChoice(f,'/assignment'),[]);
  const back=fromHtml(history,'Current transport stop for this child');
  assert.equal(back.pathname,stop.memberTransportUrl(schoolId));
  assert.deepEqual([...back.searchParams.keys()],['view','selection']);
  assert.doesNotMatch(back.href,new RegExp([selectedId,cursor,session].join('|')));
  const ticket=back.searchParams.get('selection')!;
  assert.equal(await tripTicket.openTransportTripSelection(key,ticket,session,schoolId),null);
  assert.deepEqual(await stopTicket.openTransportSelection(key,ticket,session,schoolId),exact);
  const present=await fixture().page('stop',queryOf(back));
  assert.match(present,/Current stop/);
  assert.doesNotMatch(present,/Past stop/);
});

test('choosing another child returns to the same opaque roster page without reusing a child or date',async()=>{
  for(const route of ['stop','trips'] as const){
    const f=fixture();
    const selected = route==='stop'
      ? await stopTicket.sealTransportSelection(key,session,schoolId,exact)
      : await tripTicket.sealTransportTripSelection(key,session,schoolId,exact);
    const html=await f.page(route,{view:'children',selection:selected,...(route==='trips'?{day}:{})});
    const back=fromHtml(html,'Choose another linked child');
    assert.deepEqual([...back.searchParams.keys()],['view','selection']);
    assert.doesNotMatch(back.href,new RegExp([selectedId,cursor,session,day].join('|')));
    const ticket=back.searchParams.get('selection')!;
    const read=route==='stop'?stopTicket.openTransportSelection:tripTicket.openTransportTripSelection;
    const otherAudience=route==='stop'?tripTicket.openTransportTripSelection:stopTicket.openTransportSelection;
    assert.notEqual(ticket,selected);
    assert.deepEqual(await read(key,ticket,session,schoolId),{kind:'page',after:cursor});
    assert.equal(await otherAudience(key,ticket,session,schoolId),null);
    const reentry=fixture();
    const reloaded=await reentry.page(route,queryOf(back));
    assert.match(reloaded,/Choose a linked child/);
    assert.match(reloaded,/Synthetic peer child/);
    assert.doesNotMatch(reloaded,/Choose transport service date|Assigned stop for|Past stop/);
    assert.deepEqual(reentry.calls.map(([kind])=>kind),['membership','api','links']);
    assert.deepEqual(reentry.calls.at(-1),['links',session,schoolId,cursor,CHILD_PAGE_SIZE+1]);
    assert.deepEqual(queryOf(fromHtml(reloaded,'First page')),{view:'children'});

    const first = route==='stop'
      ? await stopTicket.sealTransportSelection(key,session,schoolId,{kind:'child',studentId:selectedId})
      : await tripTicket.sealTransportTripSelection(key,session,schoolId,{kind:'child',studentId:selectedId});
    assert.deepEqual(queryOf(fromHtml(await fixture().page(route,{view:'children',selection:first}),'Choose another linked child')),
      {view:'children'});
  }
});
test('self navigation persists only explicit own scope while an unselected chooser remains generic',async()=>{
  const f=fixture({self:true});
  const current=await f.page('stop',{view:'self'});
  const toHistory=fromHtml(current,'Recorded transport trips');
  assert.deepEqual(queryOf(toHistory),{view:'self'});
  const historical=await f.page('trips',queryOf(toHistory));
  assert.deepEqual(queryOf(fromHtml(historical,'Back to my transport stop')),{view:'self'});
  const chooser=await f.page('stop',{view:'children'});
  assert.deepEqual(queryOf(fromHtml(chooser,'Recorded transport trips')),{});
  const tripsChooser=await f.page('trips',{view:'children'});
  assert.deepEqual(queryOf(fromHtml(tripsChooser,'Back to my transport stop')),{});
});

test('navigation tickets fail closed on session, tenant, expiration, stale linkage or module denial',async()=>{
  const raw=await stopTicket.sealTransportSelection(key,session,schoolId,exact);
  const valid=await fixture().page('stop',{view:'children',selection:raw});
  const data=queryOf(fromHtml(valid,'Recorded transport trips'));
  assert.equal(typeof data.selection,'string');
  const {payload}=await jwtDecrypt(data.selection as string,key);
  const expired=await new EncryptJWT(payload).setProtectedHeader({alg:'dir',enc:'A256GCM'})
    .setIssuedAt(Math.floor(Date.now()/1000)-601).setExpirationTime(Math.floor(Date.now()/1000)-1).encrypt(key);
  for (const [options,query] of [
    [{session:session+'-different'},data],[{school:otherSchool},data],[{linked:false},data],
    [{enabled:false},data],[{},{...data,selection:expired}],
  ] as const) {
    const denial=fixture(options);
    await assert.rejects(denial.page('trips',query),/fixture-not-found/);
    assert.deepEqual(apiChoice(denial,'/trip-window'),[]);
    assert.deepEqual(apiChoice(denial,'/trips?day='+day),[]);
  }
  await assert.rejects(fixture({session:null}).page('trips',data),/fixture-redirect \/workspace/);
  await assert.rejects(fixture({tripStatus:404}).page('trips',{...data,day}),/fixture-not-found/);
  const returned = queryOf(fromHtml(await fixture().page('trips',data),'Current transport stop for this child'));
  for (const options of [{session:session+'-different'},{school:otherSchool},{linked:false}]) {
    const denied=fixture(options);
    await assert.rejects(denied.page('stop',returned),/fixture-not-found/);
    assert.deepEqual(apiChoice(denied,'/assignment'),[]);
  }
});


test('a temporary current-stop read failure reloads only the exact reverified guardian selection',async()=>{
  const prior='9eca3aac-9850-4a0f-a905-623427775c4b';
  const bounded={...exact,after:prior};
  const selection=await stopTicket.sealTransportSelection(key,session,schoolId,bounded);
  const assignment='/api/v1/schools/'+schoolId+'/my-transport/children/'+selectedId+'/assignment';
  for(const assignmentFailure of [502,503,504,new DOMException('private transport timeout','TimeoutError')]){
    const f=fixture({assignmentFailure});
    const html=await f.page('stop',{view:'children',selection});
    assert.match(html,/Current transport stop unavailable/);
    assert.match(html,/id="transport-stop-unavailable-detail" role="alert"/);
    assert.doesNotMatch(html,/Synthetic linked child|Current route|Current stop|Scheduled pickup|Scheduled drop-off|Recorded transport trips|No current transport stop|private transport timeout/);
    const retry=fromHtml(html,'Reload this transport stop');
    assert.equal(retry.pathname,stop.memberTransportUrl(schoolId));
    assert.deepEqual(queryOf(retry),{view:'children',selection});
    assert.deepEqual(await stopTicket.openTransportSelection(key,retry.searchParams.get('selection')!,session,schoolId),bounded);
    assert.doesNotMatch(retry.href,new RegExp([selectedId,prior,session].join('|')));
    assert.deepEqual(f.calls,[
      ['membership',session],['api','/api/v1/schools/'+schoolId+'/my-transport/capabilities',session],
      ['links',session,schoolId,prior,CHILD_PAGE_SIZE+1],['api',assignment,session],
    ]);
    const restored=fixture();
    assert.match(await restored.page('stop',queryOf(retry)),/Assigned stop for Synthetic linked child/);
    assert.deepEqual(restored.calls,f.calls);
    const revoked=fixture({linked:false});
    await assert.rejects(revoked.page('stop',queryOf(retry)),/fixture-not-found/);
    assert.deepEqual(apiChoice(revoked,'/assignment'),[]);
  }
});


test('a linked-child card cannot confirm an incomplete current assignment',async()=>{
  const roster = fixture();
  const target = fromHtml(await roster.childrenPage(schoolId),'View transport stop');
  const selected = queryOf(target);
  const assignment = '/api/v1/schools/'+schoolId+'/my-transport/children/'+selectedId+'/assignment';
  for(const assignmentEnvelope of [
    {status:202},{status:206,range:'bytes 0-8/25'},{status:200,range:'bytes 0-8/25'},{status:200,range:''},
  ]){
    const f=fixture({assignmentEnvelope});
    const html=await f.page('stop',selected);
    assert.match(html,/Current transport stop unavailable/);
    assert.doesNotMatch(html,/Synthetic linked child|Current route|Current stop|Scheduled pickup|Scheduled drop-off|Recorded transport trips|No current transport stop/);
    const retry=fromHtml(html,'Reload this transport stop');
    assert.equal(retry.pathname,target.pathname);
    assert.deepEqual(queryOf(retry),selected);
    assert.deepEqual(f.calls,[
      ['membership',session],['api','/api/v1/schools/'+schoolId+'/my-transport/capabilities',session],
      ['links',session,schoolId,schoolId,CHILD_PAGE_SIZE+1],['api',assignment,session],
    ]);
    assert.match(await fixture().page('stop',queryOf(retry)),/Assigned stop for Synthetic linked child/);
  }
});


for(const [label,assignmentEnvelope] of [
  ['non-JSON media', {status:200,media:'text/plain'}],
  ['multiple media types', {status:200,media:'application/json; charset=utf-8, text/plain'}],
  ['malformed JSON', {status:200,media:'application/json',raw:'{"routeLabel":'}],
  ['invalid shape', {status:200,media:'application/json',raw:'{"routeLabel":"Wrong incomplete stop"}'}],
] as const) {
  test('linked-child stop keeps an unverified read unavailable: '+label,async()=>{
    const selection=await stopTicket.sealTransportSelection(key,session,schoolId,exact);
    const requested={view:'children',selection};
    const f=fixture({assignmentEnvelope});
    const html=await f.page('stop',requested);
    assert.match(html,/Current transport stop unavailable/);
    assert.doesNotMatch(html,/Current route|Current stop|Wrong incomplete stop|Scheduled pickup|Recorded transport trips|No current transport stop/);
    const retry=fromHtml(html,'Reload this transport stop');
    assert.equal(retry.pathname,'/workspace/'+schoolId+'/my-transport');
    assert.deepEqual(queryOf(retry),requested);
    const assignment='/api/v1/schools/'+schoolId+'/my-transport/children/'+selectedId+'/assignment';
    assert.deepEqual(apiChoice(f,'/assignment'),[['api',assignment,session]]);
    const restored=fixture({assignmentEnvelope:{status:200,media:'Application/JSON; charset=UTF-8'}});
    assert.match(await restored.page('stop',queryOf(retry)),/Assigned stop for Synthetic linked child/);
    assert.deepEqual(apiChoice(restored,'/assignment'),[['api',assignment,session]]);
  });
}

test('only the transport stop transient response uses recovery; ordinary absence and denial stay distinct',async()=>{
  const self=fixture({self:true,assignmentFailure:503});
  const unavailable=await self.page('stop',{view:'self'});
  assert.deepEqual(queryOf(fromHtml(unavailable,'Reload this transport stop')),{view:'self'});
  assert.doesNotMatch(unavailable,/Scheduled pickup|Recorded transport trips|No current transport stop/);
  const selection=await stopTicket.sealTransportSelection(key,session,schoolId,exact);
  const scoped={view:'children',selection};
  const absent=await fixture({absentCurrent:true}).page('stop',scoped);
  assert.match(absent,/No current transport stop/);
  assert.match(absent,/Recorded transport trips/);
  assert.doesNotMatch(absent,/Reload this transport stop/);
  for(const [assignmentFailure,reason] of [
    [401,/fixture-redirect \/workspace/],[403,/fixture-not-found/],[500,{status:500}],
    [new TypeError('Synthetic strict shape or programming failure'),/strict shape or programming failure/],
  ] as const){
    const f=fixture({assignmentFailure});
    await assert.rejects(f.page('stop',scoped),reason);
    assert.equal(apiChoice(f,'/assignment').length,1);
  }
});


test('a verified child’s current scheduled stop opens directly from My Children after a parallel optional capability read',async()=>{
  const rosterAfter=schoolId; // synthetic, canonically before both returned child IDs
  const cap='/api/v1/schools/'+schoolId+'/my-transport/capabilities';
  const selectedStop='/api/v1/schools/'+schoolId+'/my-transport/children/'+selectedId+'/assignment';
  const gate=Promise.withResolvers<void>();
  const f=fixture({transportCapabilityGate:gate.promise});
  const page=f.childrenPage(rosterAfter);
  await new Promise<void>(resolve=>setImmediate(resolve));
  const starts=f.calls.slice();
  gate.resolve();
  const html=await page;
  const target=fromHtml(html,'View transport stop');
  assert.ok(starts.some(([kind,path])=>kind==='api'&&path===cap),'transport starts before other optional reads settle');
  assert.ok(starts.some(([kind])=>kind==='optional library')&&starts.some(([kind])=>kind==='optional conference'),
    'the unsettled transport capability must not delay other independent reads');
  assert.deepEqual(starts.slice(0,3),[['membership',session],['links',session,schoolId,rosterAfter,25],['api',cap,session]]);
  assert.deepEqual(f.calls.filter(([kind])=>kind==='api'),[['api',cap,session]]);
  assert.equal(target.pathname,'/workspace/'+schoolId+'/my-transport');
  assert.deepEqual(Object.keys(queryOf(target)),['view','selection']);
  assert.equal(target.searchParams.get('view'),'children');
  assert.ok(!target.href.includes(selectedId));
  assert.deepEqual(await stopTicket.openTransportSelection(key,target.searchParams.get('selection')!,session,schoolId),
    {kind:'child',studentId:selectedId,after:rosterAfter});

  f.calls.length=0;
  const details=await f.page('stop',queryOf(target));
  assert.match(details,/Assigned stop for Synthetic linked child/);
  assert.match(details,/08:00/);
  assert.doesNotMatch(details,/Synthetic peer child|Past stop/);
  assert.deepEqual(f.calls,[['membership',session],['api',cap,session],['links',session,schoolId,rosterAfter,25],['api',selectedStop,session]]);

  const disabled=fixture({enabled:false});
  await assert.rejects(disabled.page('stop',queryOf(target)),/fixture-not-found/);
  assert.deepEqual(disabled.calls,[['membership',session],['api',cap,session]]);
  const revoked=fixture({linked:false});
  await assert.rejects(revoked.page('stop',queryOf(target)),/fixture-not-found/);
  assert.deepEqual(revoked.calls,[['membership',session],['api',cap,session],['links',session,schoolId,rosterAfter,25]]);
  for(const options of [{enabled:false},{transportCapabilityStatus:503},{linked:false}]){
    const hidden=fixture(options);
    assert.doesNotMatch(await hidden.childrenPage(rosterAfter),/View transport stop/);
    if(options.linked===false)assert.deepEqual(hidden.calls,[['membership',session],['links',session,schoolId,rosterAfter,25]]);
  }
});

test('a chosen child can request the exact published school-date history without an automatic trip query',async()=>{
  const selectedTicket=await tripTicket.sealTransportTripSelection(key,session,schoolId,exact);
  const initial={view:'children',selection:selectedTicket};
  const f=fixture();
  const html=await f.page('trips',initial);
  assert.deepEqual(apiChoice(f,'/trip-window'),[['api',windowPath,session]]);
  const exactRoster=['links',session,schoolId,cursor,CHILD_PAGE_SIZE+1];
  const capability=['api','/api/v1/schools/'+schoolId+'/my-transport/capabilities',session];
  assert.deepEqual(f.calls,[['membership',session],capability,exactRoster,['api',windowPath,session],capability,exactRoster]);
  assert.deepEqual(f.strictLinkedReads,[undefined,{requireCompleteResponse:true}]);
  assert.doesNotMatch(html,/Recorded exact day stop|Past stop/);
  const dateLink=fromHtml(html,'Show records for '+schoolDate);
  assert.equal(dateLink.pathname,trips.memberTransportTripUrl(schoolId));
  assert.deepEqual(queryOf(dateLink),{...initial,day:schoolDate});
  assert.ok(!dateLink.href.includes(selectedId)&&!dateLink.href.includes(cursor));
  assert.deepEqual(await tripTicket.openTransportTripSelection(key,dateLink.searchParams.get('selection')!,session,schoolId),exact);

  const afterMidnight=fixture({windowDates:{schoolToday:'2024-03-03',earliestDay:'2024-02-01'}});
  const visited=await afterMidnight.page('trips',queryOf(dateLink));
  assert.match(visited,/Recorded trips for <time dateTime="2024-03-02">2024-03-02/);
  assert.match(visited,/Recorded exact day stop/);
  assert.doesNotMatch(visited,/Past stop|Current stop/);
  assert.deepEqual(apiChoice(afterMidnight,'/trips?day='+schoolDate),[['api',
    '/api/v1/schools/'+schoolId+'/my-transport/children/'+selectedId+'/trips?day='+schoolDate,session]]);
  for(const options of [{linked:false},{enabled:false}]){
    const stopped=fixture(options);
    await assert.rejects(stopped.page('trips',queryOf(dateLink)),/fixture-not-found/);
    assert.equal(apiChoice(stopped,'/trip-window').length,0);
    assert.equal(apiChoice(stopped,'/trips?day='+schoolDate).length,0);
  }
});

test('authorized records require the selected school date and its exact timezone to agree',async()=>{
  const selection=await tripTicket.sealTransportTripSelection(key,session,schoolId,exact);
  for(const query of [{view:'self',day:schoolDate},{view:'children',selection,day:schoolDate}]){
    const self=query.view==='self';
    const malformed=fixture({self,tripTimezone:'America/Los_Angeles'});
    const uncertain=await malformed.page('trips',query);
    assert.match(uncertain,/Trip history is unavailable right now/);
    assert.match(uncertain,/Recorded trips for <time/);
    assert.match(uncertain,/Available dates: .+Asia\/Kolkata/);
    assert.doesNotMatch(uncertain,/America\/Los_Angeles|Recorded exact day route|Recorded exact day stop|Recorded as ended|Dropped off|No recorded trips were found/);
    assert.ok(uncertain.includes('name="day"')&&uncertain.includes('value="'+schoolDate+'"'));
    if(!self)assert.ok(uncertain.includes('name="selection" value="'+selection+'"'));
    const exactPath='/api/v1/schools/'+schoolId+'/my-transport'+
      (self?'':'/children/'+selectedId)+'/trips?day='+schoolDate;
    assert.deepEqual(apiChoice(malformed,'/trips?day='+schoolDate),[['api',exactPath,session]]);

    const complete=fixture({self});
    const recorded=await complete.page('trips',query);
    assert.match(recorded,/Recorded exact day stop/);
    assert.match(recorded,/Recorded as ended/);
    assert.match(recorded,/Dropped off/);
    assert.deepEqual(complete.calls,malformed.calls);

    const empty=fixture({self,tripEnvelope:{status:200,empty:true}});
    assert.match(await empty.page('trips',query),/No recorded trips were found for this date/);
    assert.deepEqual(empty.calls,malformed.calls);
    for(const tripStatus of [401,403,404] as const) {
      const denied=fixture({self,tripStatus,tripTimezone:'America/Los_Angeles'});
      await assert.rejects(denied.page('trips',query),tripStatus===401?/fixture-redirect \/workspace/:/fixture-not-found/);
      assert.deepEqual(apiChoice(denied,'/trips?day='+schoolDate),[['api',exactPath,session]]);
    }
  }
});

test('the exact school-date shortcut appears only for a verified owner and a complete date window',async()=>{
  const self=await fixture({self:true}).page('trips',{view:'self'});
  assert.deepEqual(queryOf(fromHtml(self,'Show records for '+schoolDate)),{view:'self',day:schoolDate});
  for(const windowReply of [206,503]){
    const incomplete=await fixture({self:true,windowReply}).page('trips',{view:'self'});
    assert.doesNotMatch(incomplete,/Show records for /);
  }
  const chooser=fixture();
  assert.doesNotMatch(await chooser.page('trips',{view:'children'}),/Show records for /);
  assert.deepEqual(apiChoice(chooser,'/trip-window'),[]);
});

test('a directly opened guardian date requires a complete school-local window before reading that child',async()=>{
  const selection=await tripTicket.sealTransportTripSelection(key,session,schoolId,exact);
  const query={view:'children',selection,day};
  for(const options of [{windowReply:206},{windowReply:202},{windowRange:'items 0-0/1'},{windowRange:''}]){
    const f=fixture(options);
    const html=await f.page('trips',query);
    assert.match(html,/date window is unavailable/);
    assert.doesNotMatch(html,/Available dates:|Show records for |Recorded trips for |Past stop|No recorded trips/);
    assert.equal(apiChoice(f,'/trip-window').length,1);
    assert.equal(apiChoice(f,'/trips?day='+day).length,0);
    assert.equal(apiChoice(f,'/assignment').length,0);
    assert.ok(f.calls.some(([kind,,,after])=>kind==='links'&&after===cursor));
  }
  const restored=fixture();
  assert.match(await restored.page('trips',query),/Past stop/);
  assert.deepEqual(apiChoice(restored,'/trips?day='+day),[['api',
    '/api/v1/schools/'+schoolId+'/my-transport/children/'+selectedId+'/trips?day='+day,session]]);
});

test('an incomplete guardian trip result is neither a record nor an empty day and never retries elsewhere',async()=>{
  const selection=await tripTicket.sealTransportTripSelection(key,session,schoolId,exact);
  const query={view:'children',selection,day};
  const exactGet=[['api','/api/v1/schools/'+schoolId+'/my-transport/children/'+selectedId+'/trips?day='+day,session]];
  for(const envelope of [{status:206},{status:202},{status:200,range:'items 0-0/1'},{status:200,range:''}]){
    for(const empty of [false,true]){
      const f=fixture({tripEnvelope:{...envelope,empty}});
      const html=await f.page('trips',query);
      assert.match(html,/Trip history is unavailable/);
      assert.doesNotMatch(html,/Past stop|Past route|No recorded trips|Current stop/);
      assert.deepEqual(apiChoice(f,'/trips?day='+day),exactGet);
      assert.deepEqual(apiChoice(f,'/assignment'),[]);
      assert.equal(f.calls.filter(([kind])=>kind==='own').length,0);
      assert.ok(html.includes('name="selection" value="'+selection+'"'));
      assert.ok(html.includes('value="'+day+'"'));
    }
  }
  const empty=fixture({tripEnvelope:{status:200,empty:true}});
  assert.match(await empty.page('trips',query),/No recorded trips were found for this date/);
  assert.deepEqual(apiChoice(empty,'/trips?day='+day),exactGet);
});

test('an own learner cannot open an exact date with an incomplete school-local trip window',async()=>{
  const input={view:'self',day};
  for(const options of [{windowReply:206},{windowReply:202},{windowRange:'items 0-0/1'},{windowRange:''}]){
    const f=fixture({self:true,...options});
    const html=await f.page('trips',input);
    assert.match(html,/date window is unavailable/);
    assert.doesNotMatch(html,/Available dates:|Show records for |Recorded trips for |Past stop|No recorded trips/);
    assert.deepEqual(apiChoice(f,'/trip-window'),[['api',windowPath,session]]);
    assert.deepEqual(apiChoice(f,'/trips?day='+day),[]);
    assert.deepEqual(apiChoice(f,'/assignment'),[]);
    assert.equal(f.calls.filter(([kind])=>kind==='links').length,0);
    assert.ok(html.includes('name="view" value="self"')&&html.includes('value="'+day+'"'));
  }
  const restored=fixture({self:true});
  const confirmed=await restored.page('trips',input);
  assert.match(confirmed,/Past stop/);
  assert.doesNotMatch(confirmed,/Current stop|Synthetic linked child/);
  assert.deepEqual(apiChoice(restored,'/trips?day='+day),[['api',
    '/api/v1/schools/'+schoolId+'/my-transport/trips?day='+day,session]]);
});

test('an incomplete learner trip result is not a record or an empty day',async()=>{
  const input={view:'self',day};
  const exactGet=[['api','/api/v1/schools/'+schoolId+'/my-transport/trips?day='+day,session]];
  for(const envelope of [{status:206},{status:202},{status:200,range:'items 0-0/1'},{status:200,range:''}]){
    for(const empty of [false,true]){
      const f=fixture({self:true,tripEnvelope:{...envelope,empty}});
      const html=await f.page('trips',input);
      assert.match(html,/Trip history is unavailable/);
      assert.doesNotMatch(html,/Past stop|Past route|No recorded trips|Current stop/);
      assert.deepEqual(apiChoice(f,'/trips?day='+day),exactGet);
      assert.deepEqual(apiChoice(f,'/assignment'),[]);
      assert.equal(f.calls.filter(([kind])=>kind==='links').length,0);
      assert.ok(html.includes('name="view" value="self"')&&html.includes('value="'+day+'"'));
    }
  }
  const empty=fixture({self:true,tripEnvelope:{status:200,empty:true}});
  assert.match(await empty.page('trips',input),/No recorded trips were found for this date/);
  assert.deepEqual(apiChoice(empty,'/trips?day='+day),exactGet);
});
