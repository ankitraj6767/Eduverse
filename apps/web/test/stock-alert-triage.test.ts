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
import { STOCK_ALERT_MANAGE, STOCK_ALERT_READ } from '../lib/stock-alert-contracts.ts';

type Query = Record<string, string | string[] | undefined>;
const web = fileURLToPath(new URL('../', import.meta.url)), requireExternal = createRequire(import.meta.url);
const id = (n:number)=>'96e0be19-f7e2-4bf8-bbb3-'+String(n).padStart(12,'0');
const school = {id:id(100), slug:'synthetic-school', displayName:'Synthetic school'};
const membershipsApi = '/api/v1/me/schools';
const stockApi = '/api/v1/schools/'+school.id+'/inventory/stock/low-stock';
const base = '/workspace/'+school.id+'/stock-alerts';
const denied = new Error('Synthetic school unavailable'), signIn = new Error('Synthetic session required');
const levels = [
  {itemId:id(20), code:'EMPTY', label:'Empty cartons', unitLabel:'cartons', quantity:0, threshold:1_000_000_000},
  {itemId:id(21), code:'LOW', label:'Low chalk', unitLabel:'boxes', quantity:8, threshold:12},
  {itemId:id(22), code:'INCLUSIVE', label:'At-cutoff books', unitLabel:'copies', quantity:5, threshold:5},
  {itemId:id(23), code:'ZERO-AT-CUTOFF', label:'Zero-cutoff clips', unitLabel:'packs', quantity:0, threshold:0},
];

function fixture({permissions = [STOCK_ALERT_READ], canRead = true, canManage = true, rows = levels, signedIn = true}: {
  permissions?:string[]; canRead?:boolean; canManage?:boolean; rows?:typeof levels; signedIn?:boolean;
} = {}) {
  const modules = new Map<string, Record<string, unknown>>();
  const calls: {path:string; query:Record<string,string>}[] = [];
  const fetchFixture:typeof fetch = async (url, options) => {
    assert.ok(url instanceof URL);
    assert.equal(url.origin,'http://127.0.0.1:8080');
    assert.equal(options?.method,'GET');
    assert.equal(options?.cache,'no-store');
    assert.equal(options?.body,undefined);
    assert.equal(new Headers(options?.headers).get('Authorization'),'Bearer synthetic-only');
    calls.push({path:url.pathname,query:Object.fromEntries(url.searchParams)});
    if(url.pathname===membershipsApi) return Response.json([{...school,permissions}]);
    if(url.pathname===stockApi+'/capabilities') return Response.json({canRead,canManage});
    assert.equal(url.pathname,stockApi);
    return Response.json(rows);
  };
  function load(file:string):Record<string, unknown> {
    const cached=modules.get(file);
    if(cached) return cached;
    const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,esModuleInterop:true,ignoreDeprecations:'6.0'}});
    assert.deepEqual(diagnostics,[]);
    const module={exports:{}};
    modules.set(file,module.exports);
    const importPath=(name:string):unknown=>{
      if(name==='server-only') return {};
      if(name==='next/navigation') return {notFound:()=>{throw denied;},redirect:(where:string)=>{assert.equal(where,'/workspace'); throw signIn;}};
      if(name==='next/link') return ({children,href,className}:{children?:ReactNode;href:string;className?:string})=>createElement('a',{href,className},children);
      if(name.endsWith('.module.css')) return {panel:'panel',items:'items',item:'item',form:'form'};
      if(!name.startsWith('.')) return requireExternal(name);
      const path=resolve(dirname(file),name);
      if(path===resolve(web,'lib/auth')) return {sessionToken:async()=>signedIn?'synthetic-only':null};
      return load([path,path+'.ts',path+'.tsx'].find(existsSync)??path);
    };
    compileFunction(outputText,['require','module','exports','fetch','process'],{filename:file})(
      importPath,module,module.exports,fetchFixture,{env:{EDUVERSE_API_ORIGIN:'http://127.0.0.1:8080'}});
    return module.exports;
  }
  const route=load(resolve(web,'app/workspace/[schoolId]/stock-alerts/page.tsx')) as {
    default:(args:{params:Promise<{schoolId:string}>;searchParams:Promise<Query>})=>Promise<ReactNode>;
  };
  return {calls,async render(query:Query={},schoolId=school.id){
    return renderToStaticMarkup(await route.default({params:Promise.resolve({schoolId}),searchParams:Promise.resolve(query)}));
  }};
}

const callsForList=(after?:string)=>[
  {path:membershipsApi,query:{}},{path:stockApi+'/capabilities',query:{}},
  {path:stockApi,query:{limit:'21',...(after?{after}:{})}},
];

test('authorized queue clearly distinguishes empty stock, the exact gap, and inclusive cutoff using no additional requests',async()=>{
  const f=fixture();
  const html=await f.render();
  const rows=Object.fromEntries([...html.matchAll(/<li[^>]*><h3>([^<]+)<\/h3>(.*?)<\/li>/g)].map(([,name,contents])=>[name,contents]));
  assert.match(rows['Empty cartons'], /Out of stock.*1,000,000,000 below cutoff/);
  assert.match(rows['Low chalk'], /4 below cutoff/);
  assert.doesNotMatch(rows['Low chalk'], /Out of stock/);
  assert.match(rows['At-cutoff books'], /At cutoff/);
  assert.doesNotMatch(rows['At-cutoff books'], /below cutoff|Out of stock/);
  assert.match(rows['Zero-cutoff clips'], /Out of stock.*At cutoff/);
  assert.match(html,/still appears when its quantity equals the cutoff/);
  assert.doesNotMatch(html,/Configure cutoff for|Known stock item ID|Bearer synthetic/);
  assert.deepEqual(f.calls,callsForList());
});

test('an empty continuation does not imply school-wide stock is healthy and lets staff return to the first page',async()=>{
  const f=fixture({rows:[]});
  const initial=await f.render();
  assert.match(initial,/No active items with a configured cutoff are at or below it/);
  const after=id(25);
  const later=await f.render({after});
  assert.match(later,/No more low-stock alerts on this page/);
  assert.doesNotMatch(later,/No active items with a configured cutoff are at or below it/);
  assert.ok(later.includes('href="'+base+'">First page</a>'));
  assert.deepEqual(f.calls,[...callsForList(),...callsForList(after)]);
});

test('the new triage copy respects both the alert-reader grant and scoped capability',async()=>{
  for(const input of [
    {permissions:[STOCK_ALERT_MANAGE]},
    {permissions:[STOCK_ALERT_MANAGE,STOCK_ALERT_READ],canRead:false},
  ]) {
    const f=fixture(input);
    const html=await f.render();
    assert.match(html,/Known stock item ID/);
    assert.doesNotMatch(html,/Empty cartons|Out of stock|below cutoff|>At cutoff|>On hand/);
    assert.deepEqual(f.calls,callsForList().slice(0,2));
    await assert.rejects(f.render({after:id(25)}),error=>error===denied);
    assert.deepEqual(f.calls,[...callsForList().slice(0,2),...callsForList().slice(0,2)]);
  }
  const wrongSchool=fixture(), stockOnly=fixture({permissions:['inventory.stock.read']}), anonymous=fixture({signedIn:false});
  await assert.rejects(wrongSchool.render({},id(101)),error=>error===denied);
  await assert.rejects(stockOnly.render(),error=>error===denied);
  await assert.rejects(anonymous.render(),error=>error===signIn);
  assert.deepEqual(wrongSchool.calls,callsForList().slice(0,1));
  assert.deepEqual(stockOnly.calls,callsForList().slice(0,1));
  assert.deepEqual(anonymous.calls,[]);
});
