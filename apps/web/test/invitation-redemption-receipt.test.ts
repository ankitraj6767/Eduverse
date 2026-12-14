import assert from 'node:assert/strict';
import { existsSync, readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { dirname, resolve } from 'node:path';
import { test } from 'node:test';
import { fileURLToPath } from 'node:url';
import { compileFunction } from 'node:vm';
import { createElement, type ReactNode } from 'react';
import { renderToStaticMarkup } from 'react-dom/server';
import ts from 'typescript';
import type { JoinState } from '../app/join-school/actions.ts';

const web=fileURLToPath(new URL('../',import.meta.url)), external=createRequire(import.meta.url);
const school='c924c358-da6a-47ec-a02e-15ef456f610a', other='c924c358-da6a-47ec-a02e-15ef456f610b';
const origin='https://eduverse.test', apiOrigin='http://127.0.0.1:8080', scope='app/join-school';
const code='a'.repeat(43), syntheticSession='synthetic-session';
const exact='/api/v1/schools/'+school+'/member-invites/redeem';
const member='/api/v1/me/schools';
const selectedSchool={id:school,slug:'synthetic-selected',displayName:'Synthetic selected school',permissions:[]};
const otherSchool={id:other,slug:'synthetic-other',displayName:'Synthetic other school',permissions:[]};
const ready={kind:'ready',message:''} as JoinState;

function fixture(reply:Response|Error, options:{origin?:string; noSession?:boolean; memberships?:typeof selectedSchool[]; membershipStatus?:number; membershipReplies?: (Response | Error)[]}={}) {
  const fetches:string[]=[], landings:string[]=[];
  const redirected=new Error('Ordinary workspace handoff');
  let rendered=ready;
  const modules=new Map<string,Record<string,unknown>>();
  const fetchFixture:typeof fetch=async(url,request)=>{
    assert.ok(url instanceof URL);
    assert.equal(url.origin,apiOrigin);
    assert.equal(url.search,'');
    assert.equal(request?.cache,'no-store');
    assert.equal(new Headers(request?.headers).get('Authorization'),'Bearer '+syntheticSession);
    if(url.pathname===member){
      assert.equal(request?.method,'GET');
      assert.equal(request?.body,undefined);
      fetches.push(url.pathname);
      const reply = options.membershipReplies?.shift();
      if (reply instanceof Error) throw reply;
      if (reply) return reply;
      return options.membershipStatus?new Response(null,{status:options.membershipStatus}):Response.json(options.memberships??[]);
    }
    assert.equal(url.pathname,exact);
    assert.equal(request?.method,'POST');
    assert.deepEqual(JSON.parse(String(request?.body)),{token:code});
    fetches.push(url.pathname);
    if(reply instanceof Error)throw reply;
    return reply;
  };
  function load(file:string):Record<string,unknown>{
    const existing=modules.get(file);
    if(existing)return existing;
    const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{
      fileName:file,reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,esModuleInterop:true,ignoreDeprecations:'6.0'},
    });
    assert.deepEqual(diagnostics,[]);
    const module={exports:{}};
    modules.set(file,module.exports);
    compileFunction(outputText,['require','module','exports','fetch','process'],{filename:file})((name:string)=>{
      if(name==='server-only')return {};
      if(name==='next/link')return ({children,href}:{children?:ReactNode;href:string})=>createElement('a',{href},children);
      if(name==='next/headers')return {headers:async()=>new Headers({Origin:options.origin??origin})};
      if(name==='next/navigation')return {redirect:(path:string)=>{landings.push(path);throw redirected;}};
      if(name==='react')return {useActionState:()=>[rendered,()=>{},false]};
      if(!name.startsWith('.'))return external(name);
      const path=resolve(dirname(file),name);
      if(path===resolve(web,'lib/auth'))return {appOrigin:()=>origin,sessionToken:async()=> options.noSession?null:syntheticSession};
      return load([path,path+'.ts',path+'.tsx'].find(existsSync)??path);
    },module,module.exports,fetchFixture,{env:{EDUVERSE_API_ORIGIN:apiOrigin}});
    return module.exports;
  }
  const {joinSchool}=load(resolve(web,scope,'actions.ts')) as typeof import('../app/join-school/actions');
  const {JoinForm}=load(resolve(web,scope,'form.tsx')) as typeof import('../app/join-school/form');
  const {default:JoinSchoolPage}=load(resolve(web,scope,'page.tsx')) as typeof import('../app/join-school/page');
  const {default:Workspace}=load(resolve(web,'app/workspace/page.tsx')) as typeof import('../app/workspace/page');
  return {fetches,landings,redirected,async workspace(joined?:string|string[]){
    const page=await Workspace({searchParams:Promise.resolve({joined} as Awaited<Parameters<typeof Workspace>[0]['searchParams']>)});
    return renderToStaticMarkup(page);
  },async submit(previous=ready,schoolId=school,selection?:string){
    const fields=new FormData();
    fields.set('school',schoolId);
    fields.set('token',code);
    return joinSchool(selection,previous,fields);
  },async page(query:Record<string,string|string[]>={}){
    const page=await JoinSchoolPage({searchParams:Promise.resolve(query)});
    return renderToStaticMarkup(page);
  },render(state:JoinState){
    rendered=state;
    return renderToStaticMarkup(JoinForm());
  }};
}

test('only the synchronous exact 204 hands off to the ordinary authenticated workspace chooser',async()=>{
  const f=fixture(new Response(null,{status:204}),{memberships:[otherSchool,selectedSchool]});
  await assert.rejects(f.submit(),f.redirected);
  assert.deepEqual(f.fetches,[exact]);
  assert.deepEqual(f.landings,['/workspace?joined='+school]);
  assert.doesNotMatch(f.landings[0]!,/guardian|child|token/);
  assert.ok(!f.landings[0]!.includes(code));
  const landing=new URL(f.landings[0]!,origin);
  const html=await f.workspace(landing.searchParams.get('joined')??undefined);
  assert.match(html,/Choose a school/);
  assert.match(html,/>Selected school<\/span>/);
  assert.doesNotMatch(html,/role="status"|Invitation (?:used|confirmed)|role granted|joined=|Open your school below/);
  const href='/workspace/'+school;
  assert.equal(html.split('href="'+href+'"').length,2,'selected school still has exactly one workspace link');
  assert.ok(html.indexOf(selectedSchool.displayName)<html.indexOf(otherSchool.displayName));
  assert.deepEqual(f.fetches,[exact,member]);
});

test('unexpected or lost redeem response preserves uncertainty, with a read-only tokenless exact-school link and no repeated POST',async()=>{
  for(const reply of [new Response('Private upstream diagnostic',{status:200}), new Response(null,{status:202}),
    new Response(null,{status:204,headers:{'Content-Range':'items 0-0/2'}}),
    new Response('Private upstream diagnostic',{status:503}), new DOMException('Private timeout diagnostic','TimeoutError')]){
    const f=fixture(reply);
    const unresolved=await f.submit();
    assert.equal(unresolved.kind,'unconfirmed');
    assert.deepEqual(f.landings,[]);
    const html=f.render(unresolved);
    assert.match(html,/could not confirm/);
    assert.equal(html.match(/href="([^"]+)"[^>]*>Check school access<[/]a>/)?.[1],'/workspace/'+school);
    assert.doesNotMatch(html,/name="token"|Join school|Private (?:upstream|timeout)|linked guardian|relationship confirmed|https?:\/\//);
    assert.ok(!html.includes(code));
    assert.deepEqual(await f.submit(unresolved,other),unresolved);
    assert.deepEqual(f.fetches,[exact]);
    assert.deepEqual(f.landings,[]);
  }
});

test('401, 403 and 404 preserve definite refusal and never claim guardian access',async()=>{
  for(const [status,message] of [[401,/Sign in again/],[403,/verified email/],[404,/can’t be used/]] as const){
    const f=fixture(new Response(null,{status}));
    const result=await f.submit();
    assert.match(result.message,message);
    assert.match(f.render(result),/Join school/);
    assert.doesNotMatch(f.render(result),/Check school access/);
    assert.deepEqual(f.landings,[]);
    assert.deepEqual(f.fetches,[exact]);
  }
  const noSession=fixture(new Response(null,{status:204}),{noSession:true});
  assert.match((await noSession.submit()).message,/Sign in again/);
  const badOrigin=fixture(new Response(null,{status:204}),{origin:'https://another.test'});
  assert.match((await badOrigin.submit()).message,/Request not allowed/);
  const badRoute=fixture(new Response(null,{status:204}));
  assert.match((await badRoute.submit(ready,'https://another.test')).message,/Check the school ID/);
  for(const f of [noSession,badOrigin,badRoute])assert.deepEqual(f.fetches,[]);
});

test('a tampered previous UI state cannot inject a destination into the retry or make a write',async()=>{
  const f=fixture(new Response(null,{status:204}));
  const value=await f.submit({kind:'unconfirmed',message:'Forger string',schoolId:'//another.test'} as JoinState);
  const html=f.render(value);
  assert.doesNotMatch(html,/Forger string|another.test/);
  assert.deepEqual(f.landings,[]);
  assert.deepEqual(f.fetches,[]);
});

test('a valid mixed-case school UUID still uses the canonical exact workspace scope after an unknown result',async()=>{
  const f=fixture(new Response(null,{status:503}));
  const unresolved=await f.submit(ready,school.toUpperCase());
  assert.deepEqual(f.fetches,[exact]);
  assert.doesNotMatch(f.render(unresolved),new RegExp(school.toUpperCase()));
  assert.equal(f.render(unresolved).match(/href="([^"]+)"[^>]*>Check school access<[/]a>/)?.[1],'/workspace/'+school);
});


test('a stale, expired, invalid or repeated invitation landing never claims or selects school access',async()=>{
  for(const [memberships,query] of [
    [[], '1'], [[],school], [[otherSchool],school], [[otherSchool,selectedSchool],[school,school]],
    [[otherSchool,selectedSchool],'https://foreign.example/'],
  ] as const){
    const f=fixture(new Response(null,{status:204}),{memberships:[...memberships]});
    const html=await f.workspace(typeof query==='string'?query:[...query]);
    assert.doesNotMatch(html,/>Selected school<|role="status"|Open your school below|foreign.example/);
    assert.deepEqual(f.fetches,[member]);
    if(!memberships.length)assert.match(html,/No schools are linked yet/);
    if(memberships.length===2)assert.ok(html.indexOf(otherSchool.displayName)<html.indexOf(selectedSchool.displayName));
    if(memberships.length===1)assert.doesNotMatch(html,new RegExp(school));
  }
  const noSession=fixture(new Response(null,{status:204}),{noSession:true,memberships:[selectedSchool]});
  const expired=fixture(new Response(null,{status:204}),{membershipStatus:401,memberships:[selectedSchool]});
  for(const f of [noSession,expired]){
    const html=await f.workspace(school);
    assert.match(html,/Sign in to Eduverse/);
    assert.doesNotMatch(html,/>Selected school<|role="status"|Synthetic selected school/);
  }
  assert.deepEqual(noSession.fetches,[]);
  assert.deepEqual(expired.fetches,[member]);
});


test('a temporary membership failure after verified redemption retains only a manual same-chooser access check',async()=>{
  for (const failure of [
    new Response('Private membership response',{status:502}), new Response('Private membership response',{status:503}),
    new Response('Private membership response',{status:504}), new DOMException('Private timeout diagnostic','TimeoutError'),
  ]) {
    const f=fixture(new Response(null,{status:204}),{membershipReplies:[failure,Response.json([otherSchool,selectedSchool])]});
    await assert.rejects(f.submit(),f.redirected);
    const handoff = new URL(f.landings[0]!,origin);
    const html = await f.workspace(handoff.searchParams.get('joined')??undefined);
    assert.match(html, /<h1>School access could not be checked<[/]h1>/);
    assert.match(html, /id="school-access-unavailable" role="alert"/);
    const retry = html.match(/<a [^>]*aria-describedby="school-access-unavailable" href="([^"]+)"[^>]*>Check school access again<[/]a>/)?.[1];
    assert.equal(retry,handoff.pathname+handoff.search);
    assert.doesNotMatch(html, /Synthetic (?:selected|other) school|Selected school|No schools are linked|Invitation (?:used|confirmed)|Private (?:membership|timeout)|Sign in to Eduverse|name="token"/);
    assert.ok(!html.includes(code));
    assert.doesNotMatch(html, /href="\/join-school"/);
    assert.deepEqual(f.fetches,[exact,member]);
    const restored = await f.workspace(new URL(retry!,origin).searchParams.get('joined')??undefined);
    assert.match(restored,/>Selected school<[/]span>/);
    assert.ok(restored.indexOf(selectedSchool.displayName)<restored.indexOf(otherSchool.displayName));
    assert.deepEqual(f.fetches,[exact,member,member]);
    assert.deepEqual(f.landings,[handoff.pathname+handoff.search]);
  }
});

test('a partial membership reply after redemption cannot select a school or claim there are none',async()=>{
  for (const first of [
    Response.json([], {status:206}),
    Response.json([selectedSchool], {headers:{'Content-Range':'items 0-0/2'}}),
  ]) {
    const f = fixture(new Response(null,{status:204}), {membershipReplies:[
      first, Response.json([otherSchool,selectedSchool]),
    ]});
    await assert.rejects(f.submit(),f.redirected);
    const handoff = new URL(f.landings[0]!,origin);
    const html = await f.workspace(handoff.searchParams.get('joined')??undefined);
    assert.match(html, /School access could not be checked/);
    assert.doesNotMatch(html, /Selected school|Synthetic selected school|Synthetic other school|No schools are linked|name="token"|href="\/join-school"/);
    assert.ok(!html.includes(code));
    assert.deepEqual(f.fetches,[exact,member]);
    const retry = html.match(/href="([^"]+)">Check school access again<[/]a>/)?.[1];
    assert.equal(retry,handoff.pathname+handoff.search);
    const restored = await f.workspace(new URL(retry!,origin).searchParams.get('joined')??undefined);
    assert.match(restored,/>Selected school<[/]span>/);
    assert.ok(restored.indexOf(selectedSchool.displayName)<restored.indexOf(otherSchool.displayName));
    assert.deepEqual(f.fetches,[exact,member,member]);
  }

  const empty = fixture(new Response(null,{status:204}),{memberships:[]});
  const html = await empty.workspace(school);
  assert.match(html,/No schools are linked yet/);
  assert.doesNotMatch(html,/Selected school|Check school access again/);
  assert.deepEqual(empty.fetches,[member]);
});

test('the manual chooser check never establishes membership or catches invalid scope, denial or malformed data',async()=>{
  const revoked=fixture(new Response(null,{status:204}),{membershipReplies:[
    new Response(null,{status:503}),Response.json([otherSchool]),
  ]});
  assert.match(await revoked.workspace(school),/Check school access again/);
  const restored = await revoked.workspace(school);
  assert.doesNotMatch(restored, /Selected school|Synthetic selected school/);
  assert.match(restored,/Synthetic other school/);
  assert.deepEqual(revoked.fetches,[member,member]);
  for (const query of [undefined,'https://foreign.example',[school,school]]) {
    const ordinary=fixture(new Response(null,{status:204}),{membershipStatus:503});
    await assert.rejects(ordinary.workspace(query),{status:503});
    assert.deepEqual(ordinary.fetches,[member]);
  }
  for (const status of [403,404,500]) {
    const rejected=fixture(new Response(null,{status:204}),{membershipStatus:status});
    await assert.rejects(rejected.workspace(school),{status});
    assert.deepEqual(rejected.fetches,[member]);
  }
  const invalid=fixture(new Response(null,{status:204}),{membershipReplies:[Response.json({private:'Malformed response'})]});
  await assert.rejects(invalid.workspace(school),{name:'ZodError'});
  assert.deepEqual(invalid.fetches,[member]);
});

test('a school-ID-only join link survives account selection without fetching school data or containing an invitation secret',async()=>{
  const anonymous=fixture(new Response(null,{status:204}),{noSession:true});
  const html=await anonymous.page({school:school.toUpperCase()});
  assert.match(html,/School ID selected/);
  assert.match(html,/separately shared invitation code is still required/);
  assert.ok(html.includes('/auth/login?join=1&amp;joinSchool='+school));
  assert.doesNotMatch(html,/name="token"|Synthetic selected school|School access is active/);
  assert.ok(!html.includes(code));
  assert.deepEqual(anonymous.fetches,[]);
  const signed=fixture(new Response(null,{status:204}));
  const ready=await signed.page({school});
  assert.match(ready,/readonly=""[^>]*value="/i);
  assert.ok(ready.includes('value="'+school+'"'));
  assert.match(ready,/<input[^>]*type="password"[^>]*name="token"/);
  assert.ok(!ready.includes(code));
  assert.deepEqual(signed.fetches,[]);
});

test('a different or malformed selection neither sends a code to a different school nor reflects arbitrary query data',async()=>{
  const rejected=fixture(new Response(null,{status:204}));
  assert.match((await rejected.submit(ready,school,other)).message,/link is for a different school/);
  assert.match((await rejected.submit(ready,school,'https://foreign.example')).message,/Check the school ID/);
  for(const query of [
    {school:[school,other]},{school:'//foreign.example'},{school,token:code},
  ] as Record<string,string|string[]>[]){
    const html=await rejected.page(query);
    assert.match(html,/school selection was not recognized/);
    assert.doesNotMatch(html,/joinSchool=|foreign.example|School ID selected/);
    assert.ok(!html.includes(code));
  }
  assert.deepEqual(rejected.fetches,[]);
  const confirmed=fixture(new Response(null,{status:204}),{memberships:[selectedSchool]});
  await assert.rejects(confirmed.submit(ready,school,school.toUpperCase()),confirmed.redirected);
  assert.deepEqual(confirmed.fetches,[exact]);
  assert.deepEqual(confirmed.landings,['/workspace?joined='+school]);
});
