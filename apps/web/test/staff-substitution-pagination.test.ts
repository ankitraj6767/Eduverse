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

const web = fileURLToPath(new URL('../',import.meta.url));
const requireExternal = createRequire(import.meta.url);
const id = (n:number) => '052bc321-0022-4f96-929d-' + String(n).padStart(12,'0');
const school = {id:id(101),displayName:'Synthetic school'};
const occurrence = {year:id(102),cls:id(103),term:id(104),period:id(105),date:'2090-02-03'};
const base = '/workspace/' + school.id + '/staff-timetable-substitutions/occurrence';
const api = '/api/v1/schools/' + school.id + '/academic-years/' + occurrence.year + '/classes/' + occurrence.cls
  + '/terms/' + occurrence.term + '/timetable/' + occurrence.period + '/substitutions/' + occurrence.date;
const coverAfter = id(1020), candidateAfter = id(2020);
const recordRows = Array.from({length:42},(_,index) => {
  const number = index + 1;
  return {id:id(1000 + number),state:'DRAFT',revision:0,candidateId:id(2000 + number),
    candidateLabel:'Record ' + number,coverOn:occurrence.date,timezone:'Asia/Kolkata'};
});
const candidateRows = Array.from({length:42},(_,index) => {
  const number = index + 1;
  return {id:id(2000 + number),label:'Candidate ' + number};
});

function fixture(canRead = true, canDraft = true) {
  const modules = new Map<string, Record<string, unknown>>();
  const calls: string[] = [];
  const access = resolve(web,'app/workspace/[schoolId]/staff-timetable-substitutions/access');
  const form = resolve(web,'app/workspace/[schoolId]/staff-timetable-substitutions/forms');
  const token = 'synthetic-same-school-session';
  class FixtureApiError extends Error {
    readonly status:number;
    constructor(status:number) {super('Synthetic API response rejected');this.status=status;}
  }

  // Evaluate the actual occurrence route, exact API paths, DTO/cursor parser and
  // frame. The staff decision, mutation form and upstream I/O are test stand-ins.
  function load(file: string): Record<string, unknown> {
    const cached = modules.get(file);
    if (cached) return cached;
    const {outputText,diagnostics} = ts.transpileModule(readFileSync(file,'utf8'),{
      fileName:file,reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,esModuleInterop:true,ignoreDeprecations:'6.0'},
    });
    assert.deepEqual(diagnostics,[]);
    const module = {exports:{}};
    modules.set(file,module.exports);
    const imports = (name:string): unknown => {
      if (name === 'server-only') return {};
      if (name === 'next/navigation') return {notFound:() => {throw new Error('Unexpected notFound');}};
      if (name === 'next/link') return ({children,href,className}: {children?:ReactNode;href:string;className?:string}) =>
        createElement('a',{href,className},children);
      if (name.endsWith('.module.css')) return {items:'items',item:'item'};
      if (!name.startsWith('.')) return requireExternal(name);
      const path = resolve(dirname(file),name);
      if (path === access) return {staffSubstitutionAccess:async (id:string, required?:string) => {
        assert.equal(id,school.id);
        if(required==='canRead'&&!canRead)throw new Error('Unexpected notFound');
        return {school,token,grants:{canRead,canDraft,canPublish:false,canCover:false}};
      }};
      if (path === form) return {ProposeTeacherCover:({candidates}: {candidates:{label:string}[]}) =>
        createElement('p',{'data-candidate-page':true},candidates.map(({label}) => label).join(' / ')),
        ChangeTeacherCover:()=>assert.fail('A browse test must not offer an unverified action')};
      if (path === resolve(web,'lib/academic-view')) return {academicView:(value:Promise<unknown>) => value};
      if (path === resolve(web,'lib/api')) return {ApiError:FixtureApiError,response:async (request:string, bearer:string, body?:unknown, method?:string) => {
        assert.equal(bearer,token);
        assert.equal(body,undefined);
        assert.equal(method,undefined);
        calls.push(request);
        if (request === api + '/context') return Response.json({coverOn:occurrence.date,startsAt:'12:00',endsAt:'13:00',
          timezone:'Asia/Kolkata',classLabel:'Synthetic class',subjectLabel:'Synthetic algebra',canDraftHere:true},{headers:{'Cache-Control':'no-store'}});
        if(request===api+'/'+recordRows[20].id){
          assert.ok(canRead);
          return Response.json(recordRows[20],{headers:{'Cache-Control':'no-store'}});
        }
        if(request===api+'/'+recordRows[20].id+'/actions'){
          assert.ok(canDraft);
          return Response.json({canAssign:false,canCancel:false},{headers:{'Cache-Control':'no-store'}});
        }
        const url = new URL(request,'http://127.0.0.1');
        assert.ok(url.pathname === api || url.pathname === api + '/candidates');
        if (url.pathname === api) assert.ok(canRead,'Draft-only rendered path cannot read records');
        assert.equal(url.searchParams.get('limit'),'21');
        const after = url.searchParams.get('after') ?? '';
        const rows = url.pathname === api ? recordRows : candidateRows;
        return Response.json(rows.filter(row => row.id > after).slice(0,21));
      }};
      return load([path,path + '.ts',path + '.tsx'].find(existsSync) ?? path);
    };
    compileFunction(outputText,['require','module','exports'],{filename:file})(imports,module,module.exports);
    return module.exports;
  }

  const route = load(resolve(web,'app/workspace/[schoolId]/staff-timetable-substitutions/occurrence/page.tsx')) as {
    default:(props:{params:Promise<{schoolId:string}>;searchParams:Promise<Record<string,string>>}) => Promise<ReactNode>;
  };
  return {
    calls,
    async detail(query:Record<string,string|string[]>) {
      calls.length = 0;
      const detail = load(resolve(web,'app/workspace/[schoolId]/staff-timetable-substitutions/occurrence/[substitutionId]/page.tsx')) as
        typeof import('../app/workspace/[schoolId]/staff-timetable-substitutions/occurrence/[substitutionId]/page.tsx');
      return renderToStaticMarkup(await detail.default({params:Promise.resolve({schoolId:school.id,substitutionId:recordRows[20].id}),
        searchParams:Promise.resolve(query)}));
    },
    async render(query:Record<string,string>) {
      calls.length = 0;
      return renderToStaticMarkup(await route.default({params:Promise.resolve({schoolId:school.id}),searchParams:Promise.resolve(query)}));
    },
  };
}

function urlFor(html:string, label:string, expectedPath = base) {
  const tag = html.match(new RegExp('<a href="([^"]+)">' + label + '</a>'));
  assert.ok(tag,label);
  const url = new URL(tag[1].replaceAll('&amp;','&'),'http://127.0.0.1');
  assert.equal(url.pathname,expectedPath);
  for (const [key,value] of Object.entries(occurrence)) assert.equal(url.searchParams.get(key),value);
  return url;
}

test('resetting record pagination preserves the current eligible-candidate page for the exact dated occurrence',async () => {
  const {render,calls} = fixture();
  const current = await render({...occurrence,coverAfter,candidateAfter});
  assert.match(current,/Record 21 · Draft/);
  assert.match(current,/Candidate 21 \/ Candidate 22/);
  const first = urlFor(current,'First records page');
  assert.equal(first.searchParams.get('coverAfter'),null);
  assert.equal(first.searchParams.get('candidateAfter'),candidateAfter);
  const reset = await render(Object.fromEntries(first.searchParams));
  assert.match(reset,/Record 1 · Draft/);
  assert.match(reset,/Candidate 21 \/ Candidate 22/);
  assert.deepEqual(calls,[api + '/context',api + '?limit=21',api + '/candidates?limit=21&after=' + candidateAfter]);
});

test('first and next candidate pages and next record page only change their own cursor',async () => {
  const {render} = fixture();
  const html = await render({...occurrence,coverAfter,candidateAfter});
  for (const [label,records,candidates] of [
    ['First candidates page',coverAfter,null],['Next candidates page',coverAfter,id(2040)],['Next records page',id(1040),candidateAfter],
  ] as const) {
    const link = urlFor(html,label);
    assert.equal(link.searchParams.get('coverAfter'),records);
    assert.equal(link.searchParams.get('candidateAfter'),candidates);
  }
});

test('draft-only still receives candidates, never a records fetch, results or pager',async () => {
  const {render,calls} = fixture(false);
  const html = await render({...occurrence,coverAfter,candidateAfter});
  assert.match(html,/Candidate 21 \/ Candidate 22/);
  assert.doesNotMatch(html,/Substitutions for this occurrence|records page|Record 21/);
  assert.deepEqual(calls,[api + '/context',api + '/candidates?limit=21&after=' + candidateAfter]);
});


test('opening one exact record and going Back keeps both authorized occurrence pages',async()=>{
  const f=fixture();
  const original=await f.render({...occurrence,coverAfter,candidateAfter});
  const detail=urlFor(original,'Record 21 · Draft',base+'/'+recordRows[20].id);
  assert.deepEqual(Object.fromEntries(detail.searchParams),{...occurrence,coverAfter,candidateAfter});
  const read=await f.detail(Object.fromEntries(detail.searchParams));
  assert.match(read,/<h2 id="exact-cover-heading">Record 21<\/h2>/);
  assert.deepEqual(f.calls,[api+'/'+recordRows[20].id,api+'/context',api+'/'+recordRows[20].id+'/actions']);
  const back=urlFor(read,'Back to this dated occurrence');
  assert.deepEqual(Object.fromEntries(back.searchParams),{...occurrence,coverAfter,candidateAfter});
  const restored=await f.render(Object.fromEntries(back.searchParams));
  assert.match(restored,/Record 21 · Draft/);
  assert.match(restored,/Candidate 21 \/ Candidate 22/);
  assert.deepEqual(f.calls,[api+'/context',api+'?limit=21&after='+coverAfter,api+'/candidates?limit=21&after='+candidateAfter]);
});

test('a read-only return never carries a candidate cursor or uses hints for the exact read',async()=>{
  const f=fixture(true,false);
  const read=await f.detail({...occurrence,coverAfter,candidateAfter});
  const back=urlFor(read,'Back to this dated occurrence');
  assert.deepEqual(Object.fromEntries(back.searchParams),{...occurrence,coverAfter});
  assert.deepEqual(f.calls,[api+'/'+recordRows[20].id,api+'/context']);
  const denied=fixture(false,true);
  await assert.rejects(denied.detail({...occurrence,coverAfter,candidateAfter}),/Unexpected notFound/);
  assert.deepEqual(denied.calls,[]);
});

test('direct detail and malformed, repeated or nonpreceding return cursors leave the exact read unchanged',async()=>{
  const f=fixture(true,false);
  for(const hint of [undefined,'not-a-cursor',[coverAfter,coverAfter],recordRows[20].id,recordRows[21].id]){
    const read=await f.detail({...occurrence,...(hint===undefined?{}:{coverAfter:hint})});
    const back=urlFor(read,'Back to this dated occurrence');
    assert.deepEqual(Object.fromEntries(back.searchParams),occurrence);
    assert.deepEqual(f.calls,[api+'/'+recordRows[20].id,api+'/context']);
  }
});


test('malformed navigation hints fall back independently for staff with both current capabilities',async()=>{
  const f=fixture();
  for(const [hints,expected] of [
    [{coverAfter:[coverAfter,coverAfter],candidateAfter},{candidateAfter}],
    [{coverAfter,candidateAfter:[candidateAfter,candidateAfter]},{coverAfter}],
  ] satisfies [Record<string,string|string[]>,Record<string,string>][]) {
    const read=await f.detail({...occurrence,...hints});
    const back=urlFor(read,'Back to this dated occurrence');
    assert.deepEqual(Object.fromEntries(back.searchParams),{...occurrence,...expected});
    assert.deepEqual(f.calls,[api+'/'+recordRows[20].id,api+'/context',api+'/'+recordRows[20].id+'/actions']);
  }
});
