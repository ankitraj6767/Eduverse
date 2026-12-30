import assert from 'node:assert/strict';
import {test} from 'node:test';
import {readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {compileFunction} from 'node:vm';
import {renderToStaticMarkup} from 'react-dom/server';
import ts from 'typescript';
import * as model from '../lib/custom-public-page-contracts.ts';
import * as wire from '../lib/custom-page-private-wire.ts';
import * as privateModel from '../lib/custom-page-private-contracts.ts';
const external=createRequire(import.meta.url),missing=new Error('Synthetic unavailable');
const cedar={slug:'cedar-school',pageKey:'school-information'},willow={slug:'willow-school',pageKey:'school-information'};
function published(scope:typeof cedar,title:string){return {...scope,schemaVersion:1,title,blocks:[
  {kind:'TEXT',heading:'Synthetic information',body:'School description'},
  {kind:'SCHOOL_LINK',heading:'Admissions',target:'ADMISSIONS'}
]};}
const a=published(cedar,'Cedar public page'),b=published(willow,'Willow public page');
const noStore={'Cache-Control':'no-store','Content-Type':'application/json'};
function compile(relative:string,deps:Record<string,unknown>,env:Record<string,string|undefined>,fetcher:typeof fetch){
  const f=new URL(relative,import.meta.url);
  const {outputText,diagnostics}=ts.transpileModule(readFileSync(f,'utf8'),{fileName:f.pathname,reportDiagnostics:true,
    compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,esModuleInterop:true,ignoreDeprecations:'6.0'}});
  assert.deepEqual(diagnostics,[]);
  const m={exports:{}};
  compileFunction(outputText,['require','module','exports','process','fetch'],{filename:f.pathname})((name:string)=>{
    if(name in deps)return deps[name];if(!name.startsWith('.'))return external(name);assert.fail('Unexpected public route dependency: '+name);
  },m,m.exports,{env},fetcher);
  return m.exports;
}
function fixture(){
  const env:Record<string,string|undefined>={EDUVERSE_API_ORIGIN:'http://synthetic.invalid:8080'};
  const calls:string[]=[];
  let override:((scope:typeof cedar)=>Response)|null=null,disableOnRead=false;
  const fetcher:typeof fetch=async(input,init)=>{
    const url=new URL(String(input)),headers=new Headers(init?.headers);
    assert.equal(url.origin,env.EDUVERSE_API_ORIGIN);assert.equal(url.search,'');
    assert.equal(init?.method,'GET');assert.equal(init?.credentials,'omit');assert.equal(init?.cache,'no-store');assert.equal(init?.redirect,'error');
    assert.equal(headers.get('Accept'),'application/json');assert.equal(headers.has('Authorization'),false);assert.equal(headers.has('Cookie'),false);
    assert.equal(init?.body,undefined);calls.push(url.pathname);
    const m=url.pathname.match(/^\/api\/v1\/public\/schools\/([^/]+)\/pages\/([^/]+)$/);
    assert.ok(m,'Only the exact anonymous projection is queried');
    const scope={slug:m[1],pageKey:m[2]};
    if(disableOnRead)env.EDUVERSE_CUSTOM_PUBLIC_PAGES_PUBLIC_ENABLED='false';
    return override?override(scope):Response.json(scope.slug===cedar.slug?a:b,{headers:noStore});
  };
  const api=compile('../lib/custom-public-page-api.ts',{'server-only':{},
    './custom-public-page-contracts.ts':model,'./custom-page-private-wire.ts':wire},env,fetcher) as typeof import('../lib/custom-public-page-api');
  const renderer=compile('../lib/custom-public-page-renderer.tsx',{'./custom-public-page-contracts.ts':model},env,fetcher) as typeof import('../lib/custom-public-page-renderer');
  const page=compile('../app/schools/[slug]/pages/[pageKey]/page.tsx',{
    'next/navigation':{notFound:()=>{throw missing;}},
    '../../../../../lib/custom-public-page-api':api,'../../../../../lib/custom-public-page-renderer':renderer,
    '../../../../../lib/custom-public-page-contracts':model
  },env,fetcher) as typeof import('../app/schools/[slug]/pages/[pageKey]/page');
  return {api,page,calls,flag:(value:string)=>{env.EDUVERSE_CUSTOM_PUBLIC_PAGES_PUBLIC_ENABLED=value;},
    disableOnRead:()=>{disableOnRead=true;},override:(f:(scope:typeof cedar)=>Response)=>{override=f;},
    render:async(scope=cedar,query:Record<string,string|string[]>={})=>renderToStaticMarkup(await page.default({params:Promise.resolve(scope),searchParams:Promise.resolve(query)}))};
}
test('explicit server flag only; invalid keys/slugs/query never access native projection',async()=>{
  const f=fixture();assert.equal(f.page.dynamic,'force-dynamic');assert.equal(f.page.revalidate,0);
  assert.deepEqual(f.page.metadata.robots,{index:false,follow:false});
  await assert.rejects(f.render(),missing);
  f.flag('TRUE');await assert.rejects(f.render(),missing);
  f.flag('true');
  for(const key of ['home','programs','admissions','admission-forms','apply','workspace','bad--key','bad-key-','bad\n','bad%2Fkey','../private','UPPER','']) {
    assert.equal(f.api.publicPageScope.safeParse({...cedar,pageKey:key}).success,false);
    assert.equal(privateModel.pageKey.safeParse(key).success,false);
    await assert.rejects(f.render({...cedar,pageKey:key}),missing);
  }
  for(const slug of ['../willow-school','cedar-school\n','cedar-school\r','cedar%2fschool','cedar-school?x=1','CEDAR',''])
    await assert.rejects(f.render({...cedar,slug}),missing);
  await assert.rejects(f.render(cedar,{page:'other'}),missing);assert.deepEqual(f.calls,[]);
});
test('exact two-school typed public pages, links stay within verified school and fresh withdrawal never falls back',async()=>{
  const f=fixture();f.flag('true');
  const c=await f.render(cedar),w=await f.render(willow);
  assert.match(c,/<h1>Cedar public page<\/h1>/);assert.match(c,/href="\/schools\/cedar-school\/admission-forms"/);assert.doesNotMatch(c,/willow-school|Willow public page/);
  assert.match(w,/<h1>Willow public page<\/h1>/);assert.match(w,/href="\/schools\/willow-school\/admission-forms"/);assert.doesNotMatch(w,/cedar-school|Cedar public page/);
  f.override(()=>new Response(null,{status:404,headers:{'Cache-Control':'no-store'}}));
  await assert.rejects(f.render(cedar),missing);
  assert.deepEqual(f.calls,['/api/v1/public/schools/cedar-school/pages/school-information','/api/v1/public/schools/willow-school/pages/school-information','/api/v1/public/schools/cedar-school/pages/school-information']);
  const disabled=fixture();disabled.flag('true');disabled.disableOnRead();await assert.rejects(disabled.render(),missing);
});
test('native gates/foreign page/private fields/unsafe source or envelope fail closed without fallback',async()=>{
  const f=fixture();f.flag('true');
  const bad=[b,{...a,pageKey:'other-page'},{...a,schoolId:'private'},{...a,draftDocument:{private:true}},
    {...a,publicationRevision:1},{...a,authorSubject:'private'}, {...a,schemaVersion:2}, {...a,blocks:[{kind:'TEXT',heading:'Bad',body:'<script>alert(1)</script>'}]},
    {...a,blocks:[{kind:'SCHOOL_LINK',heading:'Foreign',target:'https://foreign.invalid'}]}];
  for(const p of bad){f.override(()=>Response.json(p,{headers:noStore}));await assert.rejects(f.render(),missing);}
  for(const status of [400,401,403,404,409,503]){f.override(()=>new Response(null,{status,headers:noStore}));await assert.rejects(f.render(),missing);}
  for(const raw of [JSON.stringify(a).replace('"schemaVersion":1','"schemaVersion":1.0'),
    JSON.stringify(a).replace('"schemaVersion":1','"schemaVersion":1e0'),
    JSON.stringify(a).replace('"slug":"cedar-school"','"slug":"willow-school","\\u0073lug":"cedar-school"')]){
    f.override(()=>new Response(raw,{headers:noStore}));await assert.rejects(f.render(),missing);
  }
  f.override(()=>new Response(new Uint8Array([0xff]),{headers:noStore}));await assert.rejects(f.render(),missing);
  f.override(()=>Response.json(a,{headers:{...noStore,'Cache-Control':'public, no-store'}}));await assert.rejects(f.render(),missing);
  f.override(()=>Response.json(a,{headers:{...noStore,'Content-Range':'bytes 0-5/10'}}));await assert.rejects(f.render(),missing);
  f.override(()=>Response.json(a,{headers:{...noStore,'Content-Encoding':'unknown'}}));await assert.rejects(f.render(),missing);
  // Missing private cache directive, partial status even without Range,
  // redirect response, and false identity length must never render.
  f.override(()=>Response.json(a));await assert.rejects(f.render(),missing);
  f.override(()=>Response.json(a,{status:206,headers:noStore}));await assert.rejects(f.render(),missing);
  f.override(()=>new Response(null,{status:302,headers:{...noStore,Location:'https://foreign.invalid'}}));await assert.rejects(f.render(),missing);
  f.override(()=>Response.json(a,{headers:{...noStore,'Content-Length':'1'}}));await assert.rejects(f.render(),missing);
  // Fetch has decoded a known coding; encoded length is not a decoded cap.
  f.override(()=>new Response(' '.repeat(65_537)+JSON.stringify(a),{headers:{...noStore,'Content-Encoding':'gzip','Content-Length':'24'}}));
  await assert.rejects(f.render(),missing);
  assert.ok(f.calls.every(p=>p==='/api/v1/public/schools/cedar-school/pages/school-information'));
  // Fetch already decoded known gzip content; identity length is not the compressed length.
  f.override(()=>Response.json(a,{headers:{...noStore,'Content-Encoding':'gzip','Content-Length':'24'}}));
  assert.match(await f.render(),/Cedar public page/);
});
