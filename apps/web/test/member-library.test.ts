import assert from 'node:assert/strict';
import test from 'node:test';
import { existsSync, readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { compileFunction } from 'node:vm';
import { createElement, type ReactNode } from 'react';
import { renderToStaticMarkup } from 'react-dom/server';
import ts from 'typescript';
import {
  memberLibraryBookSchema, memberLibraryPageSchema, memberLibrarySelection, memberLibraryUrl, orderedMemberLibraryPage,
} from '../lib/member-library-contracts.ts';

const school = 'e444dc7a-606e-44f3-91d8-7d7f98761ed2';
const id = (n: number) => '9d6746f1-38a4-4c50-be6c-' + String(n).padStart(12, '0');
const row = (n: number) => ({ cursor: id(n), title: 'Synthetic book', author: null, isbn: null, activeCopies: n,
  accessionCode: 'hidden', state: 'PUBLISHED', internalNotes: 'not for members' });

test('landing never implies a catalog query; browse and prefix search are explicit and independently validated', () => {
  assert.deepEqual(memberLibrarySelection({}), { kind: 'landing' });
  assert.deepEqual(memberLibrarySelection({ search: '' }), { kind: 'query', query: { search: '' } });
  assert.deepEqual(memberLibrarySelection({ search: '  Long title ', after: id(2) }), { kind: 'query', query: { search: 'Long title', after: id(2) } });
  for (const invalid of [{ after: id(2) }, { search: 'a'.repeat(81) }, { search: 'Hi\u200F' },
    { search: ['One', 'Two'] }, { search: '', after: id(2).toUpperCase() },
    { search: '', after: ['not a cursor'] }]) {
    assert.equal(memberLibrarySelection(invalid).kind, 'invalid');
  }
  assert.equal(memberLibraryUrl(school, { search: '<Title>&/A', after: id(2) }),
    '/workspace/' + school + '/my-library?search=%3CTitle%3E%26%2FA&after=' + id(2));
});
test('bounded public-to-member projection does not retain inventory details and enforces cursor order', () => {
  const books = memberLibraryPageSchema.parse([row(1), row(2), row(3)]);
  assert.deepEqual(books[0], { cursor: id(1), title: 'Synthetic book', author: null, isbn: null, activeCopies: 1 });
  assert.equal(orderedMemberLibraryPage(books), true);
  assert.equal(orderedMemberLibraryPage(books, id(1)), false);
  assert.equal(orderedMemberLibraryPage([...books, books[2]]), false);
  assert.equal(orderedMemberLibraryPage(books.toReversed()), false);
  assert.equal(memberLibraryPageSchema.safeParse(Array.from({ length: 26 }, (_, n) => row(n))).success, false);
  for (const wrong of [{ activeCopies: -1 }, { activeCopies: 1.1 }, { isbn: 'slot 2' }, { title: '  ' }])
    assert.equal(memberLibraryBookSchema.safeParse({ ...row(1), ...wrong }).success, false);
});


test('blank typed search never silently browses the authenticated school catalogue', async () => {
  const web=fileURLToPath(new URL('../',import.meta.url)), external=createRequire(import.meta.url);
  const files=new Map<string,Record<string,unknown>>();
  const member='/api/v1/me/schools', catalog='/api/v1/schools/'+school+'/my-library';
  const htmlPath='/workspace/'+school+'/my-library', token='synthetic-library-reader';
  const rootReads=[member,catalog+'/capability'];
  const reads:string[]=[];
  const http:typeof fetch=async(url,options)=>{
    assert.ok(url instanceof URL);
    assert.equal(url.origin,'http://127.0.0.1:8080');
    assert.equal(options?.method,'GET');
    assert.equal(options?.cache,'no-store');
    assert.equal(new Headers(options?.headers).get('Authorization'),'Bearer '+token);
    reads.push(url.pathname+url.search);
    if(url.pathname===member)return Response.json([{id:school,slug:'fixture-school',displayName:'Fixture school'}]);
    if(url.pathname===catalog+'/capability')return Response.json({enabled:true});
    assert.equal(url.pathname,catalog);
    return Response.json([row(3)]);
  };
  function load(file:string):Record<string,unknown>{
    const cached=files.get(file);
    if(cached)return cached;
    const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,target:ts.ScriptTarget.ES2022,jsx:ts.JsxEmit.ReactJSX,esModuleInterop:true}});
    assert.deepEqual(diagnostics,[]);
    const mod={exports:{}};
    files.set(file,mod.exports);
    const requireFixture=(name:string):unknown=>{
      if(name==='server-only'||name.endsWith('.module.css'))return {};
      if(name==='next/navigation')return {notFound(){throw new Error('fixture not found');},redirect(){throw new Error('fixture redirect');}};
      if(name==='next/link')return ({href,children}:{href:string;children:ReactNode})=>createElement('a',{href},children);
      if(!name.startsWith('.'))return external(name);
      const path=resolve(dirname(file),name);
      if(path===resolve(web,'lib/auth'))return {sessionToken:async()=>token,key:()=>assert.fail('No reservation ticket')};
      if(path===resolve(web,'lib/member-library-reservation-api'))return {getMemberLibraryReservationCapability:async()=>null};
      if(path.endsWith('/my-library/loans/entry'))return {LibraryLoanHistoryEntry:()=>null};
      return load([path,path+'.ts',path+'.tsx'].find(existsSync)??path);
    };
    compileFunction(outputText,['require','module','exports','fetch','process'],{filename:file})(
      requireFixture,mod,mod.exports,http,{env:{EDUVERSE_API_ORIGIN:'http://127.0.0.1:8080'}});
    return mod.exports;
  }
  const {default:Page}=load(resolve(web,'app/workspace/[schoolId]/my-library/page.tsx')) as
    typeof import('../app/workspace/[schoolId]/my-library/page.tsx');
  const render=(query:Record<string,string|string[]>)=>Page({params:Promise.resolve({schoolId:school}),
    searchParams:Promise.resolve(query)}).then(renderToStaticMarkup);
  const blank=await render({search:'   '});
  assert.doesNotMatch(blank,/Published books|Synthetic book|Search results/);
  assert.match(blank,/role="alert"/);
  assert.deepEqual(reads.splice(0),rootReads);
  const browse=blank.match(/href="([^"]+)">Browse all books<\/a>/)?.[1];
  assert.ok(browse);
  const target=new URL(browse,'https://fixture.example');
  assert.equal(target.pathname,htmlPath);
  assert.deepEqual(Object.fromEntries(target.searchParams),{search:''});
  assert.match(await render(Object.fromEntries(target.searchParams)),/Published books.*Synthetic book/);
  assert.deepEqual(reads.splice(0),[...rootReads,catalog+'?limit=25']);

  // Preserve the configured prefix/complete-ISBN search terms and current pagination.
  for(const search of ['Synthetic','0-306-40615-2']){
    assert.match(await render({search,after:id(2)}),/Search results.*Synthetic book/);
    assert.deepEqual(reads.splice(0),[...rootReads,catalog+'?'+new URLSearchParams({limit:'25',search,after:id(2)})]);
  }
  assert.doesNotMatch(await render({search:'  ',after:id(2)}),/Published books|Synthetic book/);
  assert.deepEqual(reads,rootReads);
});
