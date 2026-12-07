import assert from 'node:assert/strict';
import {existsSync,readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {dirname,resolve} from 'node:path';
import test from 'node:test';
import {fileURLToPath} from 'node:url';
import {compileFunction} from 'node:vm';
import {renderToStaticMarkup} from 'react-dom/server';
import ts from 'typescript';

const web=fileURLToPath(new URL('../',import.meta.url)), pkg=createRequire(import.meta.url);
const id=(n:number)=>'4930f0f9-69c4-43d2-9d60-'+String(n).padStart(12,'0');
const [school,building,room]=[id(1),id(2),id(3)];
const origin='http://127.0.0.1:8080',token='synthetic-hostel-reader';
const base='/api/v1/schools/'+school+'/hostel', buildingPath=base+'/buildings/'+building;
const roomPath=buildingPath+'/rooms/'+room;
const grants=['hostel.inventory.read','hostel.inventory.manage'];
const bed=(n:number)=>({id:id(n),buildingId:building,roomId:room,active:true,revision:0,code:'B-'+n});
const denied=new Error('Synthetic not found');
function make({read=true, latest=4, payload=()=>good([bed(4),bed(5)]),listAfter}:{
  read?:boolean;latest?:number;payload?:()=>Response;listAfter?:string;
}={}){
  const calls:string[]=[], cache=new Map<string,Record<string,unknown>>();
  let revisionReads=0;
  const fetchFixture:typeof fetch=async(url,opts)=>{
    assert.ok(url instanceof URL);
    assert.equal(url.origin,origin);assert.equal(opts?.method,'GET');assert.equal(opts?.cache,'no-store');
    assert.equal(new Headers(opts?.headers).get('Authorization'),'Bearer '+token);
    calls.push(url.pathname+url.search);
    const membership={id:school,slug:'synthetic-school',displayName:'Synthetic School',permissions:read?grants:[grants[1]]};
    if(url.pathname==='/api/v1/me/schools')return good([membership]);
    if(url.pathname===base+'/inventory-capabilities')return good({canRead:read,canManage:true});
    if(url.pathname===buildingPath)return good({id:building,code:'H-01',label:'Synthetic building',active:true,revision:0});
    if(url.pathname===roomPath)return good({id:room,buildingId:building,code:'R-01',label:'Synthetic exact room',floorLabel:'1',
      active:true,revision:revisionReads++===0?4:latest,capacity:3});
    if(url.pathname===roomPath+'/beds'){
      if(url.search==='?limit=31')return payload();
      assert.equal(url.search,'?limit=26'+(listAfter?'&after='+listAfter:''));
      return good([bed(4),bed(5)].filter(row=>!listAfter||row.id>listAfter));
    }
    throw new Error('Unexpected path');
  };
  function load(file:string):Record<string,unknown>{
    const prior=cache.get(file);if(prior)return prior;
    const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,esModuleInterop:true,ignoreDeprecations:'6.0'}});
    assert.deepEqual(diagnostics,[]);
    const mod={exports:{}};cache.set(file,mod.exports);
    compileFunction(outputText,['require','module','exports','fetch','process'],{filename:file})((name:string)=>{
      if(name==='server-only'||name.endsWith('.module.css'))return {};
      if(name==='next/navigation')return {notFound:()=>{throw denied;},redirect:()=>{throw denied;}};
      if(!name.startsWith('.'))return pkg(name);
      const path=resolve(dirname(file),name);
      if(path===resolve(web,'lib/auth'))return {sessionToken:async()=>token};
      if(name.endsWith('/homework/frame'))return {HomeworkFrame:({children}:{children:unknown})=>children};
      if(name==='../forms')return {HostelInventoryForm:()=>null};
      return load([path,path+'.ts',path+'.tsx'].find(existsSync)??path);
    },mod,mod.exports,fetchFixture,{env:{EDUVERSE_API_ORIGIN:origin}});
    return mod.exports;
  }
  const page=load(resolve(web,'app/workspace/[schoolId]/hostel-inventory/[[...inventoryPath]]/page.tsx')) as
    typeof import('../app/workspace/[schoolId]/hostel-inventory/[[...inventoryPath]]/page.tsx');
  const render=async(query:Record<string,string|string[]|undefined>={capacity:'check'}, parts=[building,room])=>
    renderToStaticMarkup(await page.default({params:Promise.resolve({schoolId:school,inventoryPath:parts}),searchParams:Promise.resolve(query)}));
  return {calls,render};
}
function good(payload:unknown, status=200){return Response.json(payload,{status,headers:{'Cache-Control':'no-store'}});}

test('ordinary room offers explicit capacity link without a capacity read; selected room performs only one bounded count read',async()=>{
  const ordinary=make();
  assert.match(await ordinary.render({}),/Check active bed capacity/);
  assert.ok(!ordinary.calls.some(path=>path.endsWith('limit=31')));
  const review=make();
  const html=await review.render();
  assert.match(html,/Configured room capacity<\/dt><dd>3/);
  assert.match(html,/Active bed records at this check<\/dt><dd>2/);
  assert.match(html,/Remaining capacity for bed records<\/dt><dd>1/);
  assert.match(html,/not vacancies or occupied beds/);
  assert.doesNotMatch(html,/B-4|B-5|Edit|Create/);
  assert.deepEqual(review.calls,['/api/v1/me/schools',base+'/inventory-capabilities',buildingPath,roomPath,roomPath+'/beds?limit=31',roomPath]);
});

test('zero or fully configured is a real complete count, not occupancy',async()=>{
  assert.match(await make({payload:()=>good([])}).render(),/Active bed records at this check<\/dt><dd>0/);
  assert.match(await make({payload:()=>good([bed(4),bed(5),bed(6)])}).render(),/Remaining capacity for bed records<\/dt><dd>0/);
});

test('partial or malformed envelopes, foreign/inactive beds, mismatched room revision and exceeding native bounds hide counts',async()=>{
  for(const payload of [
    ()=>good([bed(4)],206),
    ()=>Response.json([bed(4)],{headers:{'Cache-Control':'no-store','Content-Range':'items 0-0/5'}}),
    ()=>Response.json([bed(4)]),
    ()=>good([bed(5),bed(4)]),
    ()=>good([bed(4),bed(4)]),
    ()=>good([{...bed(4),active:false}]),
    ()=>good([{...bed(4),buildingId:id(7)}]),
    ()=>good([{...bed(4),roomId:id(7)}]),
    ()=>good([bed(4),bed(5),bed(6),bed(7)]),
    ()=>good(Array.from({length:31},(_,i)=>bed(i+4))),
    ()=>new Response(null,{status:503}),
  ]){
    const view=make({payload}); const html=await view.render();
    assert.match(html,/could not be confirmed/);
    assert.doesNotMatch(html,/Remaining capacity for bed records/);
  }
  assert.match(await make({latest:5}).render(),/could not be confirmed/);
});

test('manage-only, wrong ancestry, page cursor or inactive view cannot reach the count service',async()=>{
  for(const [read,query,paths] of [
    [false,{capacity:'check'},[building,room]],
    [true,{capacity:'check'},[building]],
    [true,{capacity:'check',after:id(5)},[building,room]],
    [true,{capacity:'check',includeInactive:'true'},[building,room]],
  ] as const){
    const view=make({read});
    await assert.rejects(view.render(query,[...paths]),denied);
    assert.ok(!view.calls.some(path=>path.endsWith('limit=31')));
  }
});

function href(html:string,label:string){
  const value=Array.from(html.matchAll(/<a ([^>]*)>([^<]*)/g)).find(([, ,text])=>text.trim()===label)?.[1]
    .match(/href="([^"]+)"/)?.[1];
  assert.ok(value,'Missing '+label);
  return new URL(value.replaceAll('&amp;','&'),origin);
}

test('capacity check returns to the originating later bed page without using its cursor to count',async()=>{
  const listAfter=id(4), f=make({listAfter});
  const initial=await f.render({after:listAfter});
  assert.match(initial,/B-5/);
  assert.doesNotMatch(initial,/B-4|Active bed records at this check/);
  const open=href(initial,'Check active bed capacity');
  const roomRoute='/workspace/'+school+'/hostel-inventory/'+building+'/'+room;
  assert.equal(open.pathname,roomRoute);
  assert.deepEqual(Object.fromEntries(open.searchParams),{capacity:'check',returnAfter:listAfter});
  const exact=await f.render(Object.fromEntries(open.searchParams));
  assert.match(exact,/Active bed records at this check<\/dt><dd>2/);
  assert.match(exact,/not vacancies or occupied beds/);
  assert.doesNotMatch(exact,/B-4|B-5|Create|Edit/);
  assert.equal(href(exact,'Recheck this room capacity').href,open.href);
  const back=href(exact,'Back to this room');
  assert.equal(back.pathname,roomRoute);
  assert.deepEqual(Object.fromEntries(back.searchParams),{after:listAfter});
  assert.match(await f.render(Object.fromEntries(back.searchParams)),/B-5/);
  assert.deepEqual(f.calls.filter(path=>path.includes('/beds?')),[
    roomPath+'/beds?limit=26&after='+listAfter,roomPath+'/beds?limit=31',roomPath+'/beds?limit=26&after='+listAfter,
  ]);
});

test('unchecked return parameters cannot become capacity filters or cross inventory scopes',async()=>{
  for(const query of [
    {returnAfter:id(4)}, {capacity:'check',returnAfter:'not-a-uuid'},
    {capacity:'check',returnAfter:[id(4),id(5)]},
    {capacity:'check',after:id(4),returnAfter:id(5)},
    {capacity:'check',includeInactive:'true',returnAfter:id(4)},
  ]){
    const f=make();
    await assert.rejects(f.render(query),denied);
    assert.ok(!f.calls.some(path=>path.includes('/beds?')));
  }
  const f=make({payload:()=>good([],206)});
  const unavailable=await f.render({capacity:'check',returnAfter:id(4)});
  assert.match(unavailable,/could not be confirmed/);
  assert.deepEqual(Object.fromEntries(href(unavailable,'Back to this room').searchParams),{after:id(4)});
  assert.deepEqual(f.calls.filter(path=>path.includes('/beds?')),[roomPath+'/beds?limit=31']);
});
