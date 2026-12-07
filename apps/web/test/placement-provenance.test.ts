import assert from 'node:assert/strict';
import {createHash,randomBytes} from 'node:crypto';
import {EncryptJWT} from 'jose';
import test from 'node:test';
import { existsSync, readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { compileFunction } from 'node:vm';
import { createElement, type ReactNode } from 'react';
import { renderToStaticMarkup } from 'react-dom/server';
import ts from 'typescript';

import {canReadPlacementProvenance,placementProvenance,placementProvenancePath,placementProvenanceQuery,recordedInstantLabel} from '../lib/placement-provenance-contracts.ts';
import {openPlacementProvenance,sealPlacementProvenance} from '../lib/placement-provenance-ticket.ts';

const id=(n:number)=>'f86a0000-0000-4000-8000-'+String(n).padStart(12,'0');
const scope={school:id(1),year:id(2),cls:id(3),student:id(4)};
const roles=['placement_provenance.read','academics.manage','students.read'];
const present={schoolToday:'2026-11-27',timezone:'Asia/Kolkata',academicYearStartsOn:'2026-10-01',academicYearEndsOn:'2026-12-31',
  placementRecordedAt:'2026-09-27T13:05:02.123456+05:30',outgoingPromotionRecordedAt:'2026-11-27T08:29:01.001-03:30'};

test('all three effective grants are necessary and independent',()=>{
  assert.equal(canReadPlacementProvenance(roles),true);
  roles.forEach((_,i)=>assert.equal(canReadPlacementProvenance(roles.filter((_,idx)=>i!==idx)),false));
  assert.equal(canReadPlacementProvenance(['academics.read','students.read']),false);
});

test('strict read projection retains exact offsets, precision, dates and explicit null',()=>{
  assert.deepEqual(placementProvenance.parse(present),present);
  assert.equal(recordedInstantLabel(present.placementRecordedAt),'2026-09-27 13:05:02.123456+05:30');
  assert.equal(recordedInstantLabel(present.outgoingPromotionRecordedAt),'2026-11-27 08:29:01.001-03:30');
  assert.equal(recordedInstantLabel('2026-11-27T00:00:00Z'),'2026-11-27 00:00:00Z');
  assert.deepEqual(placementProvenance.parse({...present,outgoingPromotionRecordedAt:null}),{...present,outgoingPromotionRecordedAt:null});
  assert.equal(placementProvenance.safeParse({...present,outgoingPromotionRecordedAt:undefined}).success,false);
  for(const extra of [{student:'hidden'},{targetClass:'hidden'},{status:'ACTIVE'},{actor:'hidden'},{placementRecordedAt:'2026-11-27T00:00:00'},
    {academicYearEndsOn:'2026-09-30'}]) assert.equal(placementProvenance.safeParse({...present,...extra}).success,false);
});

test('opaque link binds current actor and exact school/year/class/learner tuple only',async()=>{
  const key=randomBytes(32);
  const ticket=await sealPlacementProvenance(key,'synthetic-a',scope);
  const path=placementProvenancePath(scope.school,ticket);
  assert.equal(path.includes(scope.student),false);
  assert.equal(path.includes(scope.cls),false);
  assert.equal(placementProvenanceQuery.safeParse({selection:ticket,student:scope.student}).success,false);
  assert.deepEqual(await openPlacementProvenance(key,'synthetic-a',scope.school,ticket),scope);
  assert.equal(await openPlacementProvenance(key,'synthetic-a',id(9),ticket),null);
  assert.equal(await openPlacementProvenance(key,'synthetic-b',scope.school,ticket),null);
  assert.equal(await openPlacementProvenance(key,'synthetic-a',scope.school,ticket+'change'),null);
});

test('case navigation stays opaque and bound to the same provenance school, actor and expiry',async()=>{
  const key=randomBytes(32),token='synthetic-admission-provenance';
  const admissionReturn={caseId:id(12),caseListAfter:id(13)};
  const ticket=await sealPlacementProvenance(key,token,scope,admissionReturn);
  assert.ok(ticket.length<1800);
  assert.ok(!placementProvenancePath(scope.school,ticket).includes(admissionReturn.caseId));
  assert.ok(!placementProvenancePath(scope.school,ticket).includes(admissionReturn.caseListAfter));
  assert.deepEqual(await openPlacementProvenance(key,token,scope.school,ticket),{...scope,admissionReturn});
  assert.equal(await openPlacementProvenance(key,token,id(14),ticket),null);
  assert.equal(await openPlacementProvenance(key,'synthetic-other-actor',scope.school,ticket),null);
  assert.equal(placementProvenanceQuery.safeParse({selection:ticket,admissionReturn}).success,false);
  const now=Math.floor(Date.now()/1000),actor=createHash('sha256').update(token).digest('hex');
  const old=await new EncryptJWT({actor,scope,admissionReturn}).setProtectedHeader({alg:'dir',enc:'A256GCM'})
    .setIssuer('eduverse-web').setAudience('eduverse-placement-provenance-v1')
    .setIssuedAt(now-600).setExpirationTime(now+60).encrypt(key);
  assert.equal(await openPlacementProvenance(key,token,scope.school,old),null);
});

test('roster continuation is optional, bounded and opaque alongside an existing case Back',async()=>{
  const key=randomBytes(32),rosterAfter='S-STUDENT.040',admissionReturn={caseId:id(12),caseListAfter:id(13)};
  const ticket=await sealPlacementProvenance(key,'synthetic-a',scope,admissionReturn,rosterAfter);
  assert.ok(ticket.length<=1800);
  assert.ok(!placementProvenancePath(scope.school,ticket).includes(rosterAfter));
  assert.deepEqual(await openPlacementProvenance(key,'synthetic-a',scope.school,ticket),{...scope,admissionReturn,rosterAfter});
  assert.deepEqual(await openPlacementProvenance(key,'synthetic-a',scope.school,
    await sealPlacementProvenance(key,'synthetic-a',scope)),scope);
  for(const cursor of ['','a'.repeat(41),'a&studentAfter=b']){
    await assert.rejects(sealPlacementProvenance(key,'synthetic-a',scope,undefined,cursor));
  }
});

const web = fileURLToPath(new URL('../', import.meta.url)), external = createRequire(import.meta.url);
const actor = 'fictional-placement-reader', routeKey = Buffer.alloc(32, 43);
const membership = '/api/v1/me/schools', exact = '/api/v1/schools/' + scope.school + '/academic-years/' + scope.year
  + '/classes/' + scope.cls + '/students/' + scope.student + '/placement-provenance';
const rosterAfter = 'S-STUDENT.040';
const roster = '/workspace/' + scope.school + '/academics?' + new URLSearchParams({year:scope.year,class:scope.cls,after:rosterAfter});
const noAccess = new Error('synthetic not found'), signIn = new Error('synthetic sign-in');

function fixture({status = 200, headers, grants = roles, body = present}: {
  status?:number;headers?:HeadersInit;grants?:string[];body?:unknown;
} = {}) {
  const requests: string[] = [];
  const g = new Map<string, Record<string, unknown>>();
  const fetchFixture: typeof fetch = async (url, opts) => {
    assert.ok(url instanceof URL);
    assert.equal(url.origin, 'http://127.0.0.1:8080');
    assert.equal(opts?.cache, 'no-store');
    assert.equal(opts?.method, 'GET');
    assert.equal(new Headers(opts?.headers).get('Authorization'), 'Bearer ' + actor);
    requests.push(url.pathname + url.search);
    if (url.pathname === membership)
      return Response.json([{ id: scope.school, slug: 'synthetic-school', displayName: 'Synthetic school',permissions:grants }]);
    assert.equal(url.pathname + url.search, exact);
    return status >= 200 && status < 300 ? Response.json(body,{status,headers}) : new Response(null,{status});
  };
  function load(file:string):Record<string,unknown>{
    const prior=g.get(file);if(prior)return prior;
    const compiled=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,esModuleInterop:true,ignoreDeprecations:'6.0'}});
    assert.deepEqual(compiled.diagnostics,[]);
    const mod={exports:{}};g.set(file,mod.exports);
    const importer=(name:string):unknown=>{
      if(name==='server-only')return {};
      if(name==='next/navigation')return {notFound:()=>{throw noAccess;},redirect:(value:string)=>{assert.equal(value,'/workspace');throw signIn;}};
      if(name==='next/link')return ({children,href,className}:{children?:ReactNode;href:string;className?:string})=>createElement('a',{href,className},children);
      if(name.endsWith('.module.css'))return {form:'form',panel:'panel',results:'results',table:'table'};
      if(!name.startsWith('.'))return external(name);
      const path=resolve(dirname(file),name);
      if(path===resolve(web,'lib/auth'))return {sessionToken:async()=>actor,key:()=>routeKey};
      return load([path,path+'.ts',path+'.tsx'].find(existsSync)??path);
    };
    compileFunction(compiled.outputText,['require','module','exports','fetch','process'],{filename:file})(
      importer,mod,mod.exports,fetchFixture,{env:{EDUVERSE_API_ORIGIN:'http://127.0.0.1:8080'}});
    return mod.exports;
  }


  function render(path: 'placement-provenance'|'promotion', selection: string) {
    const {default: Page} = load(resolve(web, 'app/workspace/[schoolId]/academics', path, 'page.tsx')) as {
      default: (props: {params: Promise<{schoolId: string}>; searchParams: Promise<Record<string, string>>}) => Promise<ReactNode>;
    };
    return Page({
      params: Promise.resolve({schoolId: scope.school}), searchParams: Promise.resolve({selection}),
    }).then(renderToStaticMarkup);
  }
  return { requests, render: (selection: string) => render('placement-provenance',selection),
    renderPromotion: (selection: string) => render('promotion',selection) };
}

test('incomplete exact placement read cannot certify no outgoing promotion and retries only the same signed selection', async () => {
  const selection=await sealPlacementProvenance(routeKey,actor,scope,undefined,rosterAfter);
  const expected=placementProvenancePath(scope.school,selection);
  const body={...present,outgoingPromotionRecordedAt:null};
  for(const settings of [{status:200,headers:{'Content-Range':'items 0-0/2'}},{status:202},{status:206}]){
    const f=fixture({...settings,body});
    const unverified=await f.render(selection);
    assert.doesNotMatch(unverified,/No outgoing promotion recorded|Recorded evidence|13:05:02|Asia\/Kolkata/);
    assert.match(unverified,/Placement evidence could not be verified/);
    const retry=unverified.match(/href="([^"]+)"[^>]*>Retry this placement read<[/]a>/)?.[1];
    assert.equal(retry,expected);
    const back=unverified.match(/href="([^"]+)"[^>]*>Back to selected class<[/]a>/)?.[1].replaceAll('&amp;','&');
    assert.equal(back,roster);
    assert.deepEqual(f.requests,[membership,exact]);

    const restored=fixture();
    const restoredSelection=new URL(retry!,'https://fictional.example').searchParams.get('selection')!;
    const valid=await restored.render(restoredSelection);
    assert.match(valid,/2026-11-27 08:29:01\.001-03:30/);
    assert.doesNotMatch(valid,/Retry this placement read|No outgoing promotion recorded/);
    assert.deepEqual(restored.requests,[membership,exact]);
  }
  assert.match(await fixture({body}).render(selection),/No outgoing promotion recorded for this placement/);
  for(const status of [401,403,404,503]){
    const f=fixture({status});
    await assert.rejects(f.render(selection),status===401?signIn:status===503?{status}:noAccess);
    assert.deepEqual(f.requests,[membership,exact]);
  }
  const missing=fixture({grants:[]});
  await assert.rejects(missing.render(selection),noAccess);
  assert.deepEqual(missing.requests,[membership]);
  const wrong=fixture();
  await assert.rejects(wrong.render(await sealPlacementProvenance(routeKey,'other session',scope)),noAccess);
  assert.deepEqual(wrong.requests,[membership]);
});


const originalCase={caseId:id(12),caseListAfter:id(13),revisionAfter:17};
const linkedStaffGrants=[...roles,'academics.read','admissions.read'];
const linkedSelection=()=>sealPlacementProvenance(routeKey,actor,scope,originalCase,rosterAfter);
const falseAbsence={...present,outgoingPromotionRecordedAt:null};
const wrongMedia={'Content-Type':'text/plain; charset=utf-8'};

test('wrong-media provenance cannot offer promotion or hide a real outgoing record after linked staff retry', async () => {
  const selection=await linkedSelection();
  const f=fixture({headers:wrongMedia,body:falseAbsence,grants:linkedStaffGrants});
  const unverified=await f.render(selection);
  assert.match(unverified,/Placement evidence could not be verified/);
  assert.doesNotMatch(unverified,/No outgoing promotion recorded|Recorded evidence|Review student promotion|Back to this admission case/);
  const link=(markup:string,text:string)=>markup.match(new RegExp('href="([^"]+)"[^>]*>'+text+'<[/]a>'))?.[1].replaceAll('&amp;','&');
  const retry=link(unverified,'Retry this placement read');
  assert.equal(retry,placementProvenancePath(scope.school,selection));
  assert.equal(link(unverified,'Back to selected class'),roster);
  assert.deepEqual(f.requests,[membership,exact]);

  const receipt=fixture({headers:{'Content-Type':'Application/JSON; charset=UTF-8'},grants:linkedStaffGrants});
  const restored=await receipt.render(new URL(retry!,'https://fictional.example').searchParams.get('selection')!);
  assert.match(restored,/2026-11-27 08:29:01\.001-03:30/);
  assert.doesNotMatch(restored,/No outgoing promotion recorded|Review student promotion|Retry this placement read/);
  assert.equal(link(restored,'Back to this admission case'),
    '/workspace/'+scope.school+'/admissions/'+originalCase.caseId+'?'+new URLSearchParams({
      caseListAfter:originalCase.caseListAfter,revisionAfter:String(originalCase.revisionAfter),
    }));
  assert.equal(link(restored,'Back to selected class'),roster);
  assert.deepEqual(receipt.requests,[membership,exact]);

  const genuineAbsence=fixture({body:falseAbsence,grants:linkedStaffGrants});
  const healthy=await genuineAbsence.render(selection);
  assert.match(healthy,/No outgoing promotion recorded for this placement/);
  assert.equal(link(healthy,'Review student promotion'),
    '/workspace/'+scope.school+'/academics/promotion?'+new URLSearchParams({selection}));
  assert.deepEqual(genuineAbsence.requests,[membership,exact]);
});

test('a bookmarked promotion review stops at wrong-media source evidence without successor reads or actions', async () => {
  const selection=await linkedSelection();
  const f=fixture({headers:wrongMedia,body:falseAbsence,grants:linkedStaffGrants});
  const unavailable=await f.renderPromotion(selection);
  assert.match(unavailable,/The exact promotion review could not be verified. No promotion was sent./);
  assert.match(unavailable,/Check this exact selection again/);
  assert.doesNotMatch(unavailable,/Configured next academic year|Choose a class in|Review the exact destination|<form/);
  assert.deepEqual(f.requests,[membership,exact]);

  const receipt=fixture({grants:linkedStaffGrants});
  const restored=await receipt.renderPromotion(selection);
  assert.match(restored,/An outgoing promotion is already recorded for this source placement/);
  assert.doesNotMatch(restored,/Configured next academic year|Choose a class in|Review the exact destination|<form/);
  assert.deepEqual(receipt.requests,[membership,exact]);
});
