import { existsSync, readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { compileFunction } from 'node:vm';
import { createElement, type ReactNode } from 'react';
import { renderToStaticMarkup } from 'react-dom/server';
import ts from 'typescript';
import { test } from 'node:test';
import assert from 'node:assert/strict';
import {
  canReviewHelpdeskCancellation, helpdeskCategory, helpdeskDraft, helpdeskQuery, helpdeskTicket,
  matchesHelpdeskCancellation, matchesHelpdeskOpening, orderedHelpdeskPage,
} from '../lib/member-helpdesk-contracts.ts';
import { openHelpdesk, sealHelpdesk } from '../lib/member-helpdesk-ticket.ts';

const school = '4b015a56-bceb-48ae-bdcd-536e529ee9e6';
const other = '18fb5383-c059-4782-b33f-052a73d8f850';
const category = 'b4a09a24-101c-4359-b22a-000000000001';
const ticket = 'b4a09a24-101c-4359-b22a-000000000002';
const operation = 'b4a09a24-101c-4359-b22a-000000000003';
const createdAt = '2026-11-27T08:00:00.381+00:00';
const row = { id: ticket, categoryId: category, categoryLabel: 'Support', title: 'Plain <b>summary</b>',
  body: 'First row\nSecond row', state: 'OPEN', resolution: null, createdAt, closedAt: null, revision: 0 };

test('helpdesk normalizes the reviewed plain-text body, rejects unsupported controls and ignores actor data', () => {
  assert.deepEqual(helpdeskDraft.parse({ title: '  Help  ', body: '\n Hello\r\nWorld\t  \n' }),
    { title: 'Help', body: 'Hello\nWorld' });
  for (const input of [
    { title: '\nHelp', body: 'Valid' }, { title: 'Help', body: 'Bad\u0001' }, { title: 'Help', body: 'Bad\rline' },
    { title: 'Help', body: '\t\n' }, { title: 'A'.repeat(161), body: 'Valid' }, { title: 'Help', body: 'X'.repeat(5001) },
  ]) assert.equal(helpdeskDraft.safeParse(input).success, false);
  assert.deepEqual(helpdeskTicket.parse({ ...row, creatorSubject: 'private', email: 'ignored' }), row);
  assert.equal(helpdeskCategory.safeParse({ id: category, label: 'Support', code: '../bad' }).success, false);
  assert.equal(orderedHelpdeskPage([{ id: category }], category), false);
  assert.equal(orderedHelpdeskPage([{ id: ticket }, { id: category }]), false);
  assert.equal(orderedHelpdeskPage([{ id: ticket }], category), true);
});

test('helpdesk review seals exact scope and stable retry content without URL plaintext', async () => {
  const key = new Uint8Array(32).fill(37);
  const review = { kind: 'open-review', category, body: row.body, title: row.title, operation } as const;
  const opaque = await sealHelpdesk(key, 'first session token', school, review);
  assert.ok(!opaque.includes(row.title) && !opaque.includes(operation));
  assert.deepEqual(await openHelpdesk(key, opaque, 'first session token', school), review);
  assert.equal(await openHelpdesk(key, opaque, 'second session token', school), null);
  assert.equal(await openHelpdesk(key, opaque, 'first session token', other), null);
  assert.equal(await openHelpdesk(key, 'A' + opaque, 'first session token', school), null);
  assert.equal(helpdeskQuery.safeParse({ ticket }).success, false);
  assert.equal(matchesHelpdeskOpening(review, helpdeskTicket.parse(row)), true);
  assert.equal(matchesHelpdeskOpening(review, helpdeskTicket.parse({ ...row, title: 'Wrong ticket' })), false);
});

test('cancellation only accepts an exact owned revision increment and genuine closed state', () => {
  const review = { kind: 'cancel-review', ticket, revision: 0, state: 'OPEN' } as const;
  assert.equal(canReviewHelpdeskCancellation(helpdeskTicket.parse(row)), true);
  const done = helpdeskTicket.parse({ ...row, state: 'CANCELLED', revision: 1, closedAt: createdAt });
  assert.equal(canReviewHelpdeskCancellation(done), false);
  assert.equal(matchesHelpdeskCancellation(review, done), true);
  assert.equal(matchesHelpdeskCancellation(review, { ...done, revision: 2 }), false);
  assert.equal(matchesHelpdeskCancellation(review, { ...done, id: other }), false);
  assert.equal(helpdeskTicket.safeParse({ ...row, state: 'RESOLVED', resolution: 'Response' }).success, false);
  assert.equal(helpdeskTicket.safeParse({ ...row, state: 'CANCELLED', resolution: 'Response', closedAt: createdAt }).success, false);
});


test('a vanished support category returns to its verified browse page without opening another draft', async () => {
  const web=fileURLToPath(new URL('../',import.meta.url)), external=createRequire(import.meta.url);
  const id=(number:number)=>'38819148-1a9f-43ca-a9e6-'+String(number).padStart(12,'0');
  const school=id(1), actor='synthetic-member-fixture', key=Buffer.alloc(32,18), origin='http://127.0.0.1:8080';
  const member='/api/v1/me/schools', api='/api/v1/schools/'+school+'/my-helpdesk', endpoint=api+'/categories';
  const app='/workspace/'+school+'/my-helpdesk';
  const preset=Array.from({length:26},(_,index)=>({id:id(index+10),code:'TOPIC'+index,label:'Fixture category '+(index+1)}));
  const anchor=preset[23]!.id, selected=preset[24]!, remaining=preset[25]!;
  const denied=new Error('synthetic not found'), signedOut=new Error('synthetic sign-in'), requests:string[]=[];
  let active=preset, status=200, enabled=true;
  const fetchFixture:typeof fetch=async(url,options)=>{
    assert.ok(url instanceof URL);
    assert.equal(url.origin,origin);
    assert.equal(options?.method,'GET');
    assert.equal(options?.cache,'no-store');
    assert.equal(new Headers(options?.headers).get('Authorization'),'Bearer '+actor);
    requests.push(url.pathname+url.search);
    if(url.pathname===member)return Response.json([{id:school,slug:'fictional-school',displayName:'Fixture school'}]);
    if(url.pathname===api+'/capabilities')return Response.json({enabled});
    assert.equal(url.pathname,endpoint);
    assert.equal(url.searchParams.get('limit'),'25');
    if(status!==200)return new Response(null,{status});
    const after=url.searchParams.get('after');
    return Response.json(active.filter(({id})=>!after||id>after).slice(0,25));
  };
  const files=new Map<string,Record<string,unknown>>();
  function load(file:string):Record<string,unknown>{
    const prior=files.get(file);
    if(prior)return prior;
    const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,target:ts.ScriptTarget.ES2022,jsx:ts.JsxEmit.ReactJSX,esModuleInterop:true}});
    assert.deepEqual(diagnostics,[]);
    const mod={exports:{}};
    files.set(file,mod.exports);
    const from=(name:string):unknown=>{
      if(name==='server-only'||name.endsWith('.module.css'))return {};
      if(name==='next/navigation')return {notFound(){throw denied;},redirect(){throw signedOut;}};
      if(name==='next/link')return ({href,children}:{href:string;children:ReactNode})=>createElement('a',{href},children);
      if(!name.startsWith('.'))return external(name);
      const path=resolve(dirname(file),name);
      if(path===resolve(web,'lib/auth'))return {sessionToken:async()=>actor,key:()=>key};
      if(path.endsWith('/my-helpdesk/forms'))return {HelpdeskDraftForm:({category}:{category:string})=>
        createElement('form',{'aria-label':'Existing draft editor'},category)};
      return load([path,path+'.ts',path+'.tsx'].find(existsSync)??path);
    };
    compileFunction(outputText,['require','module','exports','fetch','process'],{filename:file})(
      from,mod,mod.exports,fetchFixture,{env:{EDUVERSE_API_ORIGIN:origin}});
    return mod.exports;
  }
  const {default:Page}=load(resolve(web,'app/workspace/[schoolId]/my-helpdesk/page.tsx')) as
    typeof import('../app/workspace/[schoolId]/my-helpdesk/page.tsx');
  const render=(target:URL)=>Page({params:Promise.resolve({schoolId:school}),
    searchParams:Promise.resolve(Object.fromEntries(target.searchParams))}).then(renderToStaticMarkup);
  const follow=(html:string,label:string)=>{
    const link=[...html.matchAll(/<a [^>]*href="([^"]+)"[^>]*>([^<]+)<[/]a>/g)].find(([, ,text])=>text===label)?.[1];
    assert.ok(link,label);
    const target=new URL(link,origin);
    assert.equal(target.pathname,app);
    assert.deepEqual([...target.searchParams.keys()],['selection']);
    return target;
  };
  const home=await render(new URL(app,origin));
  const list=await render(follow(home,'Open a ticket'));
  const later=follow(list,'Next page');
  const exact=follow(await render(later),selected.label);
  assert.match(await render(exact),/Existing draft editor">Fixture category 25/);
  active=preset.filter(({id})=>id!==selected.id);

  const count=requests.length;
  const unavailable=await render(exact);
  assert.match(unavailable,/Selected support category unavailable/);
  assert.doesNotMatch(unavailable,/Existing draft editor|Draft a support ticket|Fixture category 25|Fixture category 26|Open a ticket/);
  const back=follow(unavailable,'Back to support categories');
  assert.ok(!back.href.includes(selected.id)&&!back.href.includes(anchor));
  assert.deepEqual(await openHelpdesk(key,back.searchParams.get('selection')!,actor,school),{kind:'categories',after:anchor});
  const reads=[member,api+'/capabilities',endpoint+'?limit=25&after='+anchor];
  assert.deepEqual(requests.slice(count),reads);
  const fresh=await render(back);
  assert.match(fresh,new RegExp(remaining.label));
  assert.doesNotMatch(fresh,/Fixture category 25|Existing draft editor/);
  assert.deepEqual(requests.slice(count+3),reads);

  for(const failure of [401,403,404]){
    status=failure;
    await assert.rejects(render(exact),failure===401?signedOut:denied);
    assert.deepEqual(requests.slice(-3),reads);
  }
  enabled=false;
  await assert.rejects(render(exact),denied);
  assert.deepEqual(requests.slice(-2),reads.slice(0,2));
});
