import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {existsSync,readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {dirname,resolve} from 'node:path';
import test from 'node:test';
import {fileURLToPath} from 'node:url';
import {compileFunction} from 'node:vm';
import {EncryptJWT} from 'jose';
import {createElement,type ReactNode} from 'react';
import {renderToStaticMarkup} from 'react-dom/server';
import ts from 'typescript';
import {type FacilityChoice} from '../lib/facility-contracts.ts';
import {openFacility,sealFacility} from '../lib/facility-ticket.ts';

const web=fileURLToPath(new URL('../',import.meta.url)),external=createRequire(import.meta.url);
const school='8bbfd343-b613-49bd-a418-000000000001',foreign='8bbfd343-b613-49bd-a418-000000000002';
const category='8bbfd343-b613-49bd-a418-000000000003',facility='8bbfd343-b613-49bd-a418-000000000004';
const reservation='8bbfd343-b613-49bd-8000-000000000000';
const predecessor='8bbfd343-b613-49bd-7fff-ffffffffffff';
const after='8bbfd343-b613-49bc-a418-000000000001';
const origin='http://127.0.0.1:8080',token='synthetic-facility-schedule-reader';
const serverKey=new Uint8Array(32).fill(112);
const member='/api/v1/me/schools',base='/api/v1/schools/'+school+'/facilities';
const cap=base+'/capabilities',schedule=base+'/categories/'+category+'/items/'+facility+'/reservations';
const navigationOnly=[member,cap];
const maintenanceRead='facilities.maintenance.read',maintenanceManage='facilities.maintenance.manage';
const maintenanceHref='/workspace/'+school+'/facility-maintenance/'+category+'/'+facility+'?view=closed';
const maintenanceCap=base+'/maintenance/capabilities';
const maintenanceQueue=base+'/categories/'+category+'/items/'+facility+'/maintenance/requests';
const denied=new Error('Synthetic private not found');
const selected={
  kind:'schedule-reservation',category,facility,reservation,after,from:'2027-11-06',to:'2027-11-08',
  startsAt:'2027-11-07T01:45:00-04:00',endsAt:'2027-11-07T01:15:00-05:00',recordedZone:'America/New_York',
} satisfies Extract<FacilityChoice,{kind:'schedule-reservation'}>;

type ScheduleFixtureOptions = {
  actor?: string;
  schoolToday?: string;
  permissions?: string[];
  maintenanceCanRead?: boolean;
  exactReservation?: boolean;
  partial?: boolean;
};

function fixture({actor=token,schoolToday='2027-10-01',permissions=[],maintenanceCanRead=permissions.includes(maintenanceRead),
  exactReservation=true,partial=false}:ScheduleFixtureOptions={}){
  const calls:string[]=[];
  const modules=new Map<string,Record<string,unknown>>();
  const request:typeof fetch=async(url,opts)=>{
    assert.ok(url instanceof URL);
    assert.equal(url.origin,origin);
    assert.equal(opts?.method,'GET');
    assert.equal(opts?.cache,'no-store');
    assert.equal(opts?.body,undefined);
    assert.equal(new Headers(opts?.headers).get('Authorization'),'Bearer '+actor);
    calls.push(url.pathname+url.search);
    if(url.pathname===member)return Response.json([{id:school,displayName:'Synthetic school',slug:'synthetic-school',permissions}]);
    if(url.pathname===cap)return Response.json({canReadCatalogue:false,canManageCatalogue:false,canReadReservations:true,
      canBook:false,canManageReservations:false,schoolToday,timezone:selected.recordedZone});
    if(url.pathname===maintenanceCap)return Response.json({canRead:maintenanceCanRead,
      canManage:permissions.includes(maintenanceManage),canReport:false});
    if(url.pathname===maintenanceQueue){
      assert.deepEqual(Object.fromEntries(url.searchParams),{limit:'21'});
      return Response.json([
        {id:'8bbfd343-b613-49bd-a418-000000000071',kind:'LIGHTING',summary:'Historical closed light issue',
          reportedAt:'2027-10-10T10:00:00Z',changedAt:'2027-10-11T10:00:00Z',state:'RESOLVED',revision:3},
        {id:'8bbfd343-b613-49bd-a418-000000000072',kind:'FURNISHINGS',summary:'Separate unclosed issue',
          reportedAt:'2027-10-10T10:00:00Z',changedAt:'2027-10-10T10:00:00Z',state:'OPEN',revision:0},
      ],{headers:{'Cache-Control':'no-store'}});
    }
    if(url.pathname.endsWith('/maintenance/requests'))return new Response(null,{status:404});
    assert.equal(url.pathname,schedule);
    const query=Object.fromEntries(url.searchParams);
    if(query.from===selected.startsAt.slice(0,10))assert.deepEqual(query,{
      from:selected.startsAt.slice(0,10),to:selected.startsAt.slice(0,10),limit:'1',after:predecessor,
    });
    else assert.deepEqual(query,{from:selected.from,to:selected.to,limit:'1',after:predecessor});
    return Response.json(exactReservation?[{id:reservation,startsAt:selected.startsAt,endsAt:selected.endsAt,state:'BOOKED',
      revision:0,timezone:selected.recordedZone}]:[],{status:partial?206:200,headers:{'Cache-Control':'no-store'}});
  };
  function load(file:string):Record<string,unknown>{
    const previous=modules.get(file);
    if(previous)return previous;
    const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,target:ts.ScriptTarget.ES2022,jsx:ts.JsxEmit.ReactJSX,esModuleInterop:true}});
    assert.deepEqual(diagnostics,[]);
    const mod:{exports:Record<string,unknown>}={exports:{}};
    modules.set(file,mod.exports);
    compileFunction(outputText,['require','module','exports','fetch','process'])((name:string)=>{
      if(name==='server-only'||name.endsWith('.module.css'))return {};
      if(name==='next/navigation')return {notFound:()=>{throw denied;},redirect:()=>{throw denied;}};
      if(!name.startsWith('.'))return external(name);
      const path=resolve(dirname(file),name);
      if(path===resolve(web,'lib/auth'))return {sessionToken:async()=>actor,key:()=>serverKey};
      if(name.endsWith('/homework/frame'))return {HomeworkFrame:({children}:{children:ReactNode})=>createElement('main',null,children)};
      if(name.endsWith('/print-controls'))return {RevalidatePrivatePage:()=>null};
      if(name==='../../form'&&file.includes('/facility-maintenance/'))return {MaintenanceTriageForm:()=>assert.fail('Closed maintenance must not render triage controls')};
      if(name==='./proposed-start-form')return {ProposedStartTime:()=>assert.fail('No time drafting inside status')};
      if(name==='./controls')return Object.fromEntries(['BookingControls','CancellationControls','CatalogueControls','ScheduleControls']
        .map(key=>[key,()=>assert.fail('No booking or cancellation controls inside status')]));
      return load([path,path+'.ts',path+'.tsx'].find(existsSync)??path);
    },mod,mod.exports,request,{env:{EDUVERSE_API_ORIGIN:origin}});
    return mod.exports;
  }
  const route=load(resolve(web,'app/workspace/[schoolId]/facilities/page.tsx')) as typeof import('../app/workspace/[schoolId]/facilities/page.tsx');
  async function renderHistory(href:string){
    const url=new URL(href,origin),[, ,schoolId,,categoryId,facilityId]=url.pathname.split('/');
    const history=load(resolve(web,'app/workspace/[schoolId]/facility-maintenance/[categoryId]/[facilityId]/page.tsx')) as
      typeof import('../app/workspace/[schoolId]/facility-maintenance/[categoryId]/[facilityId]/page.tsx');
    return renderToStaticMarkup(await history.default({params:Promise.resolve({schoolId,categoryId,facilityId}),
      searchParams:Promise.resolve(Object.fromEntries(url.searchParams))}));
  }
  return {calls,renderHistory,async render(selection:string,schoolId=school){
    calls.length=0;
    return renderToStaticMarkup(await route.default({params:Promise.resolve({schoolId}),searchParams:Promise.resolve({selection})}));
  }};
}

function encrypted(choice:unknown,iat:number,exp:number,{audience='eduverse-facilities'}={}){
  const hash=createHash('sha256').update(token).digest('hex');
  return new EncryptJWT({school,hash,choice}).setProtectedHeader({alg:'dir',enc:'A256GCM'})
    .setIssuer('eduverse-web').setAudience(audience).setIssuedAt(iat).setExpirationTime(exp).encrypt(serverKey);
}

async function assertDenied(f:ReturnType<typeof fixture>,selection:string){
  await assert.rejects(f.render(selection),cause=>cause===denied);
  assert.deepEqual(f.calls,navigationOnly);
}

test('real signed schedule status reads the exact UUID once and only Back uses the schedule cursor',async()=>{
  const f=fixture(),valid=await sealFacility(serverKey,token,school,selected);
  const html=await f.render(valid);
  assert.match(html,/Booked in Eduverse/);
  assert.match(html,/2027-11-07 01:15 UTC-05:00/);
  const exact=schedule+'?'+new URLSearchParams({from:selected.from,to:selected.to,limit:'1',after:predecessor});
  assert.deepEqual(f.calls,[...navigationOnly,exact]);
  const href=html.match(/<a[^>]*href="([^"]+)">Back to schedule<[\/]a>/)?.[1];
  assert.ok(href);
  const url=new URL(href.replaceAll('&amp;','&'),origin);
  assert.equal(url.pathname,'/workspace/'+school+'/facilities');
  assert.deepEqual([...url.searchParams.keys()],['selection']);
  const back=url.searchParams.get('selection');
  assert.ok(back);
  assert.deepEqual(await openFacility(serverKey,back,token,school),
    {kind:'schedule',category,facility,from:selected.from,to:selected.to,after});
  assert.ok(!href.includes(after)&&!href.includes(reservation));
});

test('authentic expired or over-age schedule tickets never make an exact lookup',async()=>{
  const now=Math.floor(Date.now()/1000);
  const fresh=await encrypted(selected,now-30,now+600);
  assert.deepEqual(await openFacility(serverKey,fresh,token,school),selected);
  const f=fixture();
  await assertDenied(f,await encrypted(selected,now-30,now-1)); // expiry, not max age
  await assertDenied(f,await encrypted(selected,now-601,now+600)); // max age, not expiry
});

test('current school/session binding and wrong ticket audience/type do not reach exact lookup',async()=>{
  const f=fixture(),valid=await sealFacility(serverKey,token,school,selected);
  await assertDenied(fixture({actor:'different synthetic reader'}),valid);
  await assertDenied(f,await sealFacility(serverKey,token,foreign,selected));
  await assert.rejects(f.render(valid,foreign),cause=>cause===denied);
  assert.deepEqual(f.calls,[member]);

  const now=Math.floor(Date.now()/1000);
  await assertDenied(f,await encrypted(selected,now-1,now+600,{audience:'eduverse-unrelated'}));
  const review=await sealFacility(serverKey,token,school,{
    kind:'review',change:{kind:'cancel',category,facility,reservation,expectedRevision:0},
  });
  assert.equal((await openFacility(serverKey,review,token,school))?.kind,'review');
  await assertDenied(f,review);
});

test('invalid signed date/cursor/resource variants and stale school window disclose no exact status',async()=>{
  const f=fixture(),now=Math.floor(Date.now()/1000);
  for(const invalid of [
    {...selected,from:selected.to,to:selected.from},
    {...selected,after:selected.reservation},
    {...selected,facility:'8bbfd343-b613-49bd-7418-000000000004'}, // not an RFC resource UUID
    {...selected,kind:'unknown-facilities-ticket'},
  ]){
    await assertDenied(f,await encrypted(invalid,now-1,now+600));
  }
  const expiredWindow=fixture({schoolToday:'2028-02-05'});
  const html=await expiredWindow.render(await sealFacility(serverKey,token,school,selected));
  assert.match(html,/outside the current school schedule window/);
  assert.doesNotMatch(html,/Booked in Eduverse|Back to schedule|Recheck this exact reservation/);
  assert.deepEqual(expiredWindow.calls,navigationOnly);
});

test('verified booking status opens only this room’s recorded closed maintenance with an independent read grant',async()=>{
  const f=fixture({permissions:[maintenanceRead]});
  const booked={kind:'booked-reservation',category,facility,reservation,
    startsAt:selected.startsAt,endsAt:selected.endsAt,recordedZone:selected.recordedZone} as const;
  for(const choice of [selected,booked]){
    const html=await f.render(await sealFacility(serverKey,token,school,choice));
    const href=/<a[^>]*href="([^"]+)"[^>]*referrerPolicy="no-referrer"[^>]*>View recorded closed maintenance for this facility<[/]a>/.exec(html)?.[1];
    assert.equal(href,maintenanceHref);
    assert(!href?.includes(reservation)&&!href?.includes(after)&&!href?.includes(selected.from));
    assert.doesNotMatch(html,/Historical closed light issue|Separate unclosed issue/);
    assert.deepEqual(f.calls.map(path=>path.split('?')[0]),[member,cap,schedule]);
    const history=await f.renderHistory(href!);
    assert.match(history,/Historical closed light issue/);
    assert.doesNotMatch(history,/Separate unclosed issue|Triage an already known request|Booked in Eduverse/);
    assert.deepEqual(f.calls.slice(3),[member,maintenanceCap,maintenanceQueue+'?limit=21']);
  }
});

test('uncertain or absent reservation and missing maintenance read never open room history',async()=>{
  const ticket=await sealFacility(serverKey,token,school,selected);
  for(const options of [
    {permissions:[maintenanceManage]}, {permissions:[]}, {permissions:[maintenanceRead],exactReservation:false},
    {permissions:[maintenanceRead],partial:true}, {permissions:[maintenanceRead],schoolToday:'2028-02-05'},
  ]){
    const f=fixture(options);
    const html=await f.render(ticket);
    assert.doesNotMatch(html,/View recorded closed maintenance|facility-maintenance\/[^"]*view=closed/);
    assert(!f.calls.includes(maintenanceCap));
  }

  const revoked=fixture({permissions:[maintenanceRead,maintenanceManage],maintenanceCanRead:false});
  await assert.rejects(revoked.renderHistory(maintenanceHref),cause=>cause===denied);
  assert.deepEqual(revoked.calls,[member,maintenanceCap]);
  const allowed=fixture({permissions:[maintenanceRead]});
  await assert.rejects(allowed.renderHistory(maintenanceHref.replace(facility,'8bbfd343-b613-49bd-a418-000000000092')),cause=>cause===denied);
  assert.deepEqual(allowed.calls,[member,maintenanceCap,maintenanceQueue.replace(facility,'8bbfd343-b613-49bd-a418-000000000092')+'?limit=21']);
});
