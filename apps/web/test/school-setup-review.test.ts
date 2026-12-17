import assert from 'node:assert/strict';
import test from 'node:test';
import {existsSync,readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {dirname,resolve} from 'node:path';
import {fileURLToPath} from 'node:url';
import {compileFunction} from 'node:vm';
import {createElement,type ReactNode} from 'react';
import {renderToStaticMarkup} from 'react-dom/server';
import ts from 'typescript';

const web=fileURLToPath(new URL('../',import.meta.url)),external=createRequire(import.meta.url);
const origin='http://127.0.0.1:8080',token='synthetic-setup-session',missing=new Error('not-found'),signedOut=new Error('sign-in');
const id=(n:number)=>'cc360ee7-c8fb-4bc9-8e06-'+n.toString(16).padStart(12,'0');
const school=id(1),second=id(2),year=id(3),otherYear=id(4);
const suffix='/api/v1/schools/'+school;
const schoolB='/api/v1/schools/'+second;
const manage=['academics.manage','academics.read','schools.brand.configure','website.homepage.draft','schools.modules.manage','campuses.directory.read','campuses.directory.manage'];
const yearRow={id:year,label:'Reviewed school year',startsOn:'2092-01-01',endsOn:'2092-12-30'};
const brand={slug:'sample-school',displayName:'Sample School',brandColor:'#112233',timezone:'Asia/Kolkata',locale:'en-IN',publicEnabled:true,brandRevision:3};
const block={kind:'ADMISSIONS',heading:'Synthetic admission detail',body:'A private preview string.'};
const snapshot={id:id(5),blocks:[block]};
const saved={revision:2,canDraft:true,canPublish:false,canWithdraw:false,draft:snapshot,published:snapshot};
const urls={years:'/academic-years',brand:'/branding',homepage:'/website/homepage',modules:'/modules',campus:'/campuses?limit=31',
  terms:'/academic-years/'+year+'/terms',classes:'/academic-years/'+year+'/classes',subjects:'/academic-years/'+year+'/subjects'};
const defaults:Record<string,unknown>={
  [urls.years]:[yearRow],[urls.brand]:brand,[urls.homepage]:saved,
  [urls.modules]:[{key:'transport',enabled:true,revision:2},{key:'hostel',enabled:false,revision:0}],
  [urls.campus]:[{id:id(10),code:'MAIN',label:'Do not render campus labels',state:'ACTIVE',revision:0}],
  [urls.classes]:[{id:id(20),yearId:year,label:'Private catalogue class',section:'A'}],
  [urls.terms]:[{id:id(30),label:'Private term label',startsOn:'2092-01-01',endsOn:'2092-03-30'}],
  [urls.subjects]:[{id:id(40),label:'Private subject label',code:'CODE'}],
};
function fixture({grants=manage,childGrants=['schools.brand.configure'],authenticated=true,overrides={}}:{
  grants?:string[];childGrants?:string[];authenticated?:boolean;overrides?:Record<string,unknown>;
}={}){
  const calls:string[]=[]; const cache=new Map<string,Record<string,unknown>>();
  const fetchFixture:typeof fetch=async(url,options)=>{
    assert.ok(url instanceof URL);assert.equal(url.origin,origin);
    assert.equal(options?.method,'GET');assert.equal(options.body,undefined);assert.equal(options.cache,'no-store');
    assert.equal(new Headers(options.headers).get('Authorization'),'Bearer '+token);
    const full=url.pathname+url.search;calls.push(full);
    if(full==='/api/v1/me/schools')return Response.json([
      {id:school,slug:brand.slug,displayName:brand.displayName,permissions:grants},
      {id:second,slug:'second-school',displayName:'Sample Second School',permissions:childGrants},
    ]);
    const isB=full.startsWith(schoolB);assert.ok(isB||full.startsWith(suffix),'Unexpected API path '+full);
    const path=full.slice((isB?schoolB:suffix).length);
    const override=overrides[full]??overrides[path];
    if(override instanceof Error)throw override;
    if(override instanceof Response)return override;
    return Response.json(override??(isB?{...brand,slug:'second-school',publicEnabled:false}:defaults[path]));
  };
  function load(file:string):Record<string,unknown>{
    const cached=cache.get(file);if(cached)return cached;
    const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,esModuleInterop:true,ignoreDeprecations:'6.0'}});
    assert.deepEqual(diagnostics,[]);const m={exports:{}};cache.set(file,m.exports);
    const loadImport=(name:string):unknown=>{
      if(name==='server-only'||name.endsWith('.module.css'))return {};
      if(name==='next/navigation')return {notFound:()=>{throw missing;},redirect:()=>{throw signedOut;}};
      if(name==='next/link')return ({children,href}:{children:ReactNode;href:string})=>createElement('a',{href},children);
      if(!name.startsWith('.'))return external(name);
      const path=resolve(dirname(file),name);
      if(path===resolve(web,'lib/auth'))return {sessionToken:async()=>authenticated?token:null};
      return load([path,path+'.ts',path+'.tsx'].find(existsSync)??path);
    };
    compileFunction(outputText,['require','module','exports','fetch','process'],{filename:file})(
      loadImport,m,m.exports,fetchFixture,{env:{EDUVERSE_API_ORIGIN:origin}});
    return m.exports;
  }
  const {default:Page}=load(resolve(web,'app/workspace/[schoolId]/setup-review/page.tsx')) as {
    default:(props:{params:Promise<{schoolId:string}>;searchParams:Promise<Record<string,string|string[]>>})=>Promise<ReactNode>;
  };
  return {calls,render:(query:Record<string,string|string[]>={},which=school)=>
    Page({params:Promise.resolve({schoolId:which}),searchParams:Promise.resolve(query)}).then(renderToStaticMarkup)};
}
const started=['/api/v1/me/schools',...Object.values(urls).slice(0,5).map(path=>suffix+path)];
test('guide lists actual independent configuration without choosing a year or rendering private draft or records',async()=>{
  const f=fixture();
  const html=await f.render();
  assert.match(html,/Review school setup/);
  assert.match(html,/Choose the recorded year you want to review/);
  assert.match(html,/Review saved setup for this school/);
  assert.match(html,/Saved timezone: Asia\/Kolkata/);
  assert.match(html,/Public school page setting: <strong>Enabled/);
  assert.match(html,/1 section in the saved draft/);
  assert.match(html,/saved draft matches that snapshot/);
  assert.match(html,/does not prove that the public page or a custom domain is reachable/);
  assert.match(html,/At least one active campus was verified/);
  assert.match(html,/Hostel: <strong>Disabled<\/strong> · Catalog default/);
  assert.match(html,/Transport: <strong>Enabled<\/strong> · School setting/);
  assert.doesNotMatch(html,/Synthetic admission detail|A private preview string|Do not render campus labels|Current year|Messages sent/);
  assert.deepEqual(f.calls,started);
});

test('only an explicitly selected, locally returned school year can read its terms, class counts and subjects',async()=>{
  const f=fixture();
  const html=await f.render({year});
  assert.match(html,/1 term recorded for this year/);
  assert.match(html,/1 class\/section record recorded for this year/);
  assert.match(html,/1 subject recorded for this year/);
  assert.doesNotMatch(html,/Private catalogue class|Private term label|Private subject label/);
  assert.ok(html.includes('/curriculum?year='+year));
  assert.deepEqual(f.calls,[...started,...Object.values(urls).slice(5).map(path=>suffix+path)]);
  const other=fixture();
  await assert.rejects(other.render({year:otherYear}),missing);
  assert.deepEqual(other.calls,started);
});

test('no owner inference from role titles or manage-only permission; other tenant is isolated',async()=>{
  const no=fixture({grants:['academics.read','schools.roles.manage','owner','campuses.directory.read']});
  await assert.rejects(no.render(),missing);
  assert.deepEqual(no.calls,started.slice(0,1));
  const manageOnly=fixture({grants:['academics.manage','campuses.directory.manage']});
  assert.match(await manageOnly.render(),/This account cannot verify these settings/);
  assert.doesNotMatch(await manageOnly.render(),/No campus records were returned|No academic-year records were returned/);
  assert.deepEqual(manageOnly.calls,[started[0],started[0]]);
  const another=fixture();
  const html=await another.render({},second);
  assert.match(html,/Public school page setting: <strong>Disabled/);
  assert.doesNotMatch(html,/configured Eduverse page|Reviewed school year|active campus was verified|Transport: <strong>Enabled/);
  assert.deepEqual(another.calls,[started[0],schoolB+urls.brand]);
  const strangers=fixture();
  await assert.rejects(strangers.render({},id(1000)),missing);
  assert.deepEqual(strangers.calls,started.slice(0,1));
  const unauth=fixture({authenticated:false});
  await assert.rejects(unauth.render(),signedOut);
  assert.deepEqual(unauth.calls,[]);
});

test('partial, ambiguous, or failed evidence stays unverified, not disabled, empty or configured',async()=>{
  const blocked=fixture({overrides:{[urls.brand]:{...brand,slug:'other-school'},
    [urls.modules]:new Response('[]',{status:206}),[urls.homepage]:new Response(null,{status:403}),
    [urls.campus]:new DOMException('arrived late','TimeoutError'),[urls.terms]:[{id:id(100),label:'Outside range',startsOn:'2000-01-01',endsOn:'2000-01-02'}],
    [urls.classes]:[{id:id(200),yearId:otherYear,label:'Wrong year',section:'A'}],[urls.subjects]:new Response('[]',{headers:{'Content-Range':'0-0/2'}}),
  }});
  const html=await blocked.render({year});
  assert.match(html,/Unavailable to this account or disabled for this school. No status was inferred/);
  assert.equal((html.match(/Could not verify these records/g)||[]).length,3);
  assert.doesNotMatch(html,/No module settings were returned|No campus records were returned|Enabled<\/strong>|No terms returned|Wrong year|other-school/);
  assert.deepEqual(blocked.calls,[...started,...Object.values(urls).slice(5).map(path=>suffix+path)]);
  const expired=fixture({overrides:{[urls.brand]:new Response(null,{status:401})}});
  await assert.rejects(expired.render(),signedOut);
});

test('a bounded retired campus page does not assert there are no active campuses; malformed query stops before data',async()=>{
  const missingCampus=fixture({overrides:{[urls.campus]:Array.from({length:31},(_,i)=>({id:id(300+i),code:'OLD'+i,
    label:'Synthetic campus '+i,state:i<30?'RETIRED':'ACTIVE',revision:1}))}});
  const html=await missingCampus.render();
  assert.match(html,/More campus records remain unchecked/);
  assert.doesNotMatch(html,/No active campus is recorded in the returned directory|Synthetic campus 30/);
  const bad=fixture();
  await assert.rejects(bad.render({year:[year,otherYear]}),missing);
  await assert.rejects(bad.render({arbitrary:year}),missing);
  assert.deepEqual(bad.calls,[]);
});

const terminologyPath='/staff-terminology';
const savedTerms={revision:2,schoolLocale:'en-IN',appliesToLocale:true,profile:{classTerm:'GRADE',sectionTerm:'DIVISION'},
  labels:{classSingular:'Grade',classPlural:'Grades',sectionSingular:'Division',sectionPlural:'Divisions'}};

test('setup verifies current selected-school terminology only with the independent established grant',async()=>{
  const ordinary=fixture({overrides:{[terminologyPath]:savedTerms}});
  assert.doesNotMatch(await ordinary.render(),/Current staff display labels|Open staff terminology/);
  assert.ok(!ordinary.calls.includes(suffix+terminologyPath));
  for(const grant of ['staff_terminology.read','staff_terminology.configure']){
    const f=fixture({grants:[...manage,grant],overrides:{[terminologyPath]:savedTerms}});
    const html=await f.render();
    assert.match(html,/Current staff display labels: Grade and Division/);
    assert.match(html,/School locale en-IN · Terminology revision 2/);
    assert.match(html,/These labels do not change any class, section, role or family view/);
    assert.ok(html.includes('href="/workspace/'+school+'/staff-terminology">Open staff terminology</a>'));
    assert.deepEqual(f.calls,[...started,suffix+terminologyPath]);
    const secondHtml=await f.render({},second);
    assert.doesNotMatch(secondHtml,/Current staff display labels|Open staff terminology/);
    assert.ok(!f.calls.includes(schoolB+terminologyPath));
  }
  const terminologyOnly=fixture({grants:['staff_terminology.configure']});
  await assert.rejects(()=>terminologyOnly.render(),error=>error===missing);
  assert.deepEqual(terminologyOnly.calls,['/api/v1/me/schools']);
});

test('setup uses only checked currently effective terminology and does not infer status when native evidence fails',async()=>{
  const f=fixture({grants:[...manage,'staff_terminology.read'],overrides:{[terminologyPath]:{...savedTerms,schoolLocale:'hi-IN',
    appliesToLocale:false,labels:{classSingular:'Class',classPlural:'Classes',sectionSingular:'Section',sectionPlural:'Sections'}}}});
  const html=await f.render();
  assert.match(html,/Current staff display labels: Class and Section/);
  assert.match(html,/The saved choices do not apply to this locale/);
  assert.doesNotMatch(html,/Grade and Division/);
  for(const response of [new Response(null,{status:403}),new Response(null,{status:503}),
    new Response(JSON.stringify(savedTerms),{status:206,headers:{'Content-Type':'application/json','Content-Range':'bytes 0-1/5'}}),
    {...savedTerms,schoolLocale:'hi-IN'}]){
    const denied=fixture({grants:[...manage,'staff_terminology.read'],overrides:{[terminologyPath]:response}});
    const page=await denied.render();
    assert.match(page,/No status was inferred/);
    assert.doesNotMatch(page,/Current staff display labels|Open staff terminology/);
    assert.deepEqual(denied.calls,[...started,suffix+terminologyPath]);
  }
});
