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
import { openStockRegister, sealStockRegister } from '../lib/stock-register-ticket.ts';

type Query = Record<string, string | string[] | undefined>;
const web = fileURLToPath(new URL('../', import.meta.url)), requireExternal = createRequire(import.meta.url);
const id = (n:number)=>'96e0be19-f7e2-4bf8-bbb3-'+String(n).padStart(12,'0');
const school = {id:id(100), slug:'synthetic-school', displayName:'Synthetic school'};
const membershipsApi = '/api/v1/me/schools';
const inventory='/api/v1/schools/'+school.id+'/inventory/stock', stockApi=inventory+'/low-stock';
const cutoffItem=id(20), exactItem=inventory+'/items/'+cutoffItem, exactThreshold=exactItem+'/low-stock-threshold';
const registerKey=new Uint8Array(32).fill(53);
const base = '/workspace/'+school.id+'/stock-alerts';
const denied = new Error('Synthetic school unavailable'), signIn = new Error('Synthetic session required');
const levels = [
  {itemId:id(20), code:'EMPTY', label:'Empty cartons', unitLabel:'cartons', quantity:0, threshold:1_000_000_000},
  {itemId:id(21), code:'LOW', label:'Low chalk', unitLabel:'boxes', quantity:8, threshold:12},
  {itemId:id(22), code:'INCLUSIVE', label:'At-cutoff books', unitLabel:'copies', quantity:5, threshold:5},
  {itemId:id(23), code:'ZERO-AT-CUTOFF', label:'Zero-cutoff clips', unitLabel:'packs', quantity:0, threshold:0},
];

function fixture({permissions = [STOCK_ALERT_READ], canRead = true, canManage = true, rows = levels, signedIn = true, itemActive = false, stockCanRead = true, readQueue}: {
  permissions?:string[]; canRead?:boolean; canManage?:boolean; rows?:typeof levels; signedIn?:boolean; itemActive?:boolean; stockCanRead?:boolean;
  readQueue?:() => Response;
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
    const noStore={headers:{'Cache-Control':'no-store'}};
    if(url.pathname===inventory+'/capabilities')return Response.json({canRead:stockCanRead,canManage:false},noStore);
    if(url.pathname===exactItem)return Response.json({id:cutoffItem,code:'CARTONS',label:'Synthetic cartons',unitLabel:'cartons',
      quantity:0,revision:1,active:itemActive},noStore);
    if(url.pathname===exactThreshold)return Response.json({itemId:cutoffItem,threshold:5,revision:2});
    assert.equal(url.pathname,stockApi);
    return readQueue?.() ?? Response.json(rows);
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
      if(path===resolve(web,'lib/auth')) return {sessionToken:async()=>signedIn?'synthetic-only':null,key:()=>registerKey};
      if(name==='../threshold-form')return {ReviewedStockThreshold:()=>createElement('form',{'aria-label':'Synthetic cutoff editor'})};
      if(name==='./write-form')return {StockWriteForm:()=>assert.fail('Inventory browse cannot write')};
      return load([path,path+'.ts',path+'.tsx'].find(existsSync)??path);
    };
    compileFunction(outputText,['require','module','exports','fetch','process'],{filename:file})(
      importPath,module,module.exports,fetchFixture,{env:{EDUVERSE_API_ORIGIN:'http://127.0.0.1:8080'}});
    return module.exports;
  }
  const route=load(resolve(web,'app/workspace/[schoolId]/stock-alerts/page.tsx')) as {
    default:(args:{params:Promise<{schoolId:string}>;searchParams:Promise<Query>})=>Promise<ReactNode>;
  };
  return {calls,async renderRegister(target?:string){
    const entry=load(resolve(web,'app/workspace/[schoolId]/inventory-stock/page.tsx')) as typeof import('../app/workspace/[schoolId]/inventory-stock/page.tsx');
    const selection=target??await sealStockRegister(registerKey,'synthetic-only',school.id,{kind:'item',item:cutoffItem});
    return renderToStaticMarkup(await entry.default({params:Promise.resolve({schoolId:school.id}),searchParams:Promise.resolve({selection})}));
  },async renderThreshold(query:Query={},schoolId=school.id){
    // The stock baseline did not declare searchParams on this entry point.
    const entry=load(resolve(web,'app/workspace/[schoolId]/stock-alerts/[itemId]/page.tsx')) as {
      default:(args:{params:Promise<{schoolId:string;itemId:string}>;searchParams:Promise<Query>})=>Promise<ReactNode>;
    };
    return renderToStaticMarkup(await entry.default({params:Promise.resolve({schoolId,itemId:cutoffItem}),searchParams:Promise.resolve(query)}));
  },async render(query:Query={},schoolId=school.id){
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
  assert.doesNotMatch(html,/Configure cutoff for|Known stock item ID|Bearer synthetic|Check current stock|Review movement history/);
  assert.deepEqual(f.calls,callsForList());
});

test('dual readers can deliberately check the exact current item without changing history or stock',async()=>{
  const f=fixture({permissions:[STOCK_ALERT_READ,'inventory.stock.read']});
  const html=await f.render();
  const select=(row:string,kind:'current'|'history')=>{
    const label=kind==='current'?'Check current stock (read only)':'Review movement history';
    const link=new RegExp('<a href="([^"]+)" aria-label="'+label.replace(/[()]/g,'\\$&')+' for '+row+'">').exec(html)?.[1];
    assert.ok(link);
    const url=new URL(link,'http://127.0.0.1:8080');
    assert.equal(url.pathname,'/workspace/'+school.id+'/inventory-stock');
    const selection=url.searchParams.get('selection');
    assert.ok(selection);
    return selection;
  };
  for(const row of levels){
    assert.deepEqual(await openStockRegister(registerKey,select(row.code,'history'),'synthetic-only',school.id),
      {kind:'ledger',item:row.itemId});
    const selection=select(row.code,'current');
    assert.deepEqual(await openStockRegister(registerKey,selection,'synthetic-only',school.id),
      {kind:'code-item',item:row.itemId});
    assert.equal(await openStockRegister(registerKey,selection,'different-session',school.id),null);
    assert.equal(await openStockRegister(registerKey,selection,'synthetic-only',id(101)),null);
  }
  const capabilities=inventory+'/capabilities';
  assert.deepEqual(f.calls,[...callsForList(),{path:capabilities,query:{}}]);
  const selection=select('EMPTY','current');
  const current=await f.renderRegister(selection);
  assert.match(current,/>Synthetic cartons<\/dd>/);
  assert.match(current,/<dt>Balance<\/dt><dd>0 cartons<\/dd><dt>Status<\/dt><dd>Retired<\/dd>/);
  assert.doesNotMatch(current,/Review movement history|View movement history|retired item cutoff|Configure low-stock cutoff|Synthetic cutoff editor/);
  assert.deepEqual(f.calls.slice(4).map(c=>c.path),
    [membershipsApi,capabilities,capabilities,exactItem,capabilities]);
  assert.ok(f.calls.slice(4).every(c=>Object.keys(c.query).length===0));

  const revoked=fixture({permissions:[STOCK_ALERT_READ,'inventory.stock.read'],stockCanRead:false});
  await assert.rejects(revoked.renderRegister(selection),denied);
  assert.deepEqual(revoked.calls.map(c=>c.path),[membershipsApi,capabilities]);
  assert.doesNotMatch(await revoked.render(),/Check current stock|Review movement history/);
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

test('incomplete low-stock pages cannot prove absence, disclose a row or advance the selected cursor',async()=>{
  const after=id(25);
  const ordered=Array.from({length:21},(_,index)=>({...levels[0],itemId:id(26+index),label:'Synthetic incomplete item '+index}));
  for(const envelope of [
    {status:206},
    {status:200,headers:{'Content-Range':'items 0-20/50'}},
  ]) for(const rows of [[],ordered]){
    let incomplete=true, discarded=0;
    const f=fixture({permissions:[STOCK_ALERT_READ,STOCK_ALERT_MANAGE,'inventory.stock.read'],readQueue:()=>{
      if(!incomplete)return Response.json(ordered,{headers:{'Cache-Control':'no-store'}});
      return new Response(new ReadableStream({
        start(controller){controller.enqueue(new TextEncoder().encode(JSON.stringify(rows)));controller.close();},
        cancel(){discarded++;}
      }),envelope);
    }});
    const html=await f.render({after});
    assert.match(html,/role="alert">Could not verify this low-stock page/);
    assert.ok(html.includes('href="'+base+'?after='+after+'">Check this low-stock page again</a>'));
    assert.doesNotMatch(html,/No more low-stock alerts|No active items|Synthetic incomplete item|Next page|Review movement history|Check current stock|Configure cutoff for/);
    assert.equal(discarded,1);
    assert.deepEqual(f.calls,callsForList(after));
    incomplete=false;
    const confirmed=await f.render({after});
    assert.match(confirmed,/<h3>Synthetic incomplete item 0<\/h3>/);
    assert.match(confirmed,/Next page/);
    assert.doesNotMatch(confirmed,/Could not verify this low-stock page|Synthetic incomplete item 20/);
    assert.deepEqual(f.calls,[...callsForList(after),...callsForList(after),{path:inventory+'/capabilities',query:{}}]);
  }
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

const exactResultReads=[membershipsApi,stockApi+'/capabilities',exactThreshold];
test('viewing a retired item cutoff from its authorized exact stock record never shows editing controls',async()=>{
  const f=fixture({permissions:['inventory.stock.read',STOCK_ALERT_MANAGE]});
  const stock=await f.renderRegister();
  assert.match(stock,/<dd>Retired<\/dd>/);
  const href=stock.match(/href="([^"]+)"[^>]*>\s*View retired item cutoff\s*<\/a>/)?.[1];
  assert.ok(href);
  const url=new URL(href,'http://127.0.0.1:8080');
  assert.equal(url.pathname,base+'/'+cutoffItem);
  const read=await f.renderThreshold(Object.fromEntries(url.searchParams));
  assert.match(read,/Cutoff: 5\./);
  assert.doesNotMatch(read,/Synthetic cutoff editor|Review and confirm a change/);
  assert.match(read,/Read-only view/);
  assert.doesNotMatch(read,/This item is retired/);
  const proof=[membershipsApi,inventory+'/capabilities',membershipsApi];
  assert.deepEqual(f.calls.map(({path})=>path),[membershipsApi,inventory+'/capabilities',...proof,exactItem,...proof,
    stockApi+'/capabilities',...proof,...exactResultReads]);
  assert.ok(f.calls.every(({query})=>Object.keys(query).length===0));
});

test('active and direct cutoff reads keep existing behavior, while a display hint never supplies authority',async()=>{
  const f=fixture({permissions:['inventory.stock.read',STOCK_ALERT_MANAGE],itemActive:true});
  const page=await f.renderRegister();
  assert.ok(page.includes('href="'+base+'/'+cutoffItem+'">Configure low-stock cutoff</a>'));
  assert.doesNotMatch(page,/View retired item cutoff/);
  for(const query of [{},{view:['read-only','read-only']},{view:'unexpected'}]){
    assert.match(await f.renderThreshold(query),/Synthetic cutoff editor/);
  }
  const manageOnly=fixture({permissions:[STOCK_ALERT_MANAGE],canRead:false});
  const read=await manageOnly.renderThreshold({view:'read-only'});
  assert.match(read,/Cutoff: 5\./);
  assert.doesNotMatch(read,/Synthetic cutoff editor|Synthetic cartons|Balance/);
  assert.deepEqual(manageOnly.calls.map(({path})=>path),exactResultReads);
  const noGrant=fixture({permissions:[STOCK_ALERT_READ]});
  await assert.rejects(noGrant.renderThreshold({view:'read-only'}),denied);
  assert.deepEqual(noGrant.calls.map(({path})=>path),exactResultReads.slice(0,2));
  const foreign=fixture({permissions:[STOCK_ALERT_MANAGE]});
  await assert.rejects(foreign.renderThreshold({view:'read-only'},id(101)),denied);
  assert.deepEqual(foreign.calls.map(({path})=>path),[membershipsApi]);
});
