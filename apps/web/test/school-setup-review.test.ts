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
function fixture({grants=manage,childGrants=['schools.brand.configure'],authenticated=true,overrides={},laterGrants,laterAt=3,laterMembership}:{
  grants?:string[];childGrants?:string[];authenticated?:boolean;overrides?:Record<string,unknown>;laterGrants?:string[];laterAt?:number;laterMembership?:Response;
}={}){
  let membershipReads=0;const calls:string[]=[]; const cache=new Map<string,Record<string,unknown>>();
  const fetchFixture:typeof fetch=async(url,options)=>{
    assert.ok(url instanceof URL);assert.equal(url.origin,origin);
    assert.equal(options?.method,'GET');assert.equal(options.body,undefined);assert.equal(options.cache,'no-store');
    assert.equal(new Headers(options.headers).get('Authorization'),'Bearer '+token);
    const full=url.pathname+url.search;calls.push(full);
    if(full==='/api/v1/me/schools'){
      membershipReads++;
      if(membershipReads>=laterAt&&laterMembership)return laterMembership;
      return Response.json([
        {id:school,slug:brand.slug,displayName:brand.displayName,permissions:membershipReads>=laterAt&&laterGrants?laterGrants:grants},
        {id:second,slug:'second-school',displayName:'Sample Second School',permissions:childGrants},
      ],{headers:{'Cache-Control':'private, no-store'}});
    }
    const isB=full.startsWith(schoolB);assert.ok(isB||full.startsWith(suffix),'Unexpected API path '+full);
    const path=full.slice((isB?schoolB:suffix).length);
    const override=overrides[full]??overrides[path];
    if(override instanceof Error)throw override;
    if(override instanceof Response)return override;
    return Response.json(override??(isB?{...brand,slug:'second-school',publicEnabled:false}:defaults[path]),{headers:{'Cache-Control':'private, no-store'}});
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
  assert.deepEqual(f.calls,[...started,started[0]]);
});

test('only an explicitly selected, locally returned school year can read its terms, class counts and subjects',async()=>{
  const f=fixture();
  const html=await f.render({year});
  assert.match(html,/1 term recorded for this year/);
  assert.match(html,/1 class\/section record recorded for this year/);
  assert.match(html,/1 subject recorded for this year/);
  assert.doesNotMatch(html,/Private catalogue class|Private term label|Private subject label/);
  assert.ok(html.includes('/curriculum?year='+year));
  assert.deepEqual(f.calls,[...started,...Object.values(urls).slice(5).map(path=>suffix+path),started[0]]);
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
  assert.deepEqual(manageOnly.calls,[started[0],started[0],started[0],started[0]]);
  const another=fixture();
  const html=await another.render({},second);
  assert.match(html,/Public school page setting: <strong>Disabled/);
  assert.doesNotMatch(html,/configured Eduverse page|Reviewed school year|active campus was verified|Transport: <strong>Enabled/);
  assert.deepEqual(another.calls,[started[0],schoolB+urls.brand,started[0]]);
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
  assert.deepEqual(blocked.calls,[...started,...Object.values(urls).slice(5).map(path=>suffix+path),started[0]]);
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

const feeUrl='/fee-plans?limit=25',gradeUrl='/exam-grading-scales?limit=26';
const plan={id:id(50),yearId:year,classId:null,label:'Private fee plan name',currency:'INR',currencyMinorDigits:2,published:false,revision:1};
const scale={id:id(60),key:'private-scale',label:'Private grade label',version:2};
test('existing setup manager reviews bounded fee and grading counts only under exact grants',async()=>{
  const grants=[...manage,'fees.manage','exams.manage'];
  const f=fixture({grants,overrides:{
    [feeUrl]:Array.from({length:25},(_,i)=>({...plan,id:id(100+i)})),
    [gradeUrl]:[scale],
  }});
  const html=await f.render();
  assert.match(html,/At least 24 fee plans recorded on the checked page/);
  assert.match(html,/1 grading scale recorded on the checked page/);
  assert.ok(html.includes(suffix.replace('/api/v1/schools/','/workspace/')+'/fees'));
  assert.ok(html.includes(suffix.replace('/api/v1/schools/','/workspace/')+'/grading-scales'));
  assert.doesNotMatch(html,/Private fee plan name|Private grade label|private-scale|INR/);
  assert.deepEqual(f.calls,[...started,started[0],suffix+feeUrl,suffix+gradeUrl,started[0],started[0]]);
  assert.ok(!f.calls.some(path=>/invoices|payments|marks|students|grading-scales\//.test(path)));
});
test('fee read and exam read do not admit the setup review or financial configuration sections',async()=>{
  const no=fixture({grants:['fees.manage','exams.manage']});
  await assert.rejects(no.render(),missing);
  assert.deepEqual(no.calls,[started[0]]);
  const f=fixture({grants:[...manage,'fees.read','exams.read']});
  await f.render();
  assert.deepEqual(f.calls,[...started,started[0]]);
});
test('disabled examination setting remains a separately rechecked module fact with no grading read',async()=>{
  const f=fixture({grants:manage,overrides:{
    [urls.modules]:[{key:'exams',enabled:false,revision:2}],
  }});
  const html=await f.render();
  assert.match(html,/The configured module is disabled. No grading scales were requested/);
  assert.ok(!f.calls.some(path=>path.endsWith(gradeUrl)));
  assert.equal(f.calls.filter(path=>path===suffix+urls.modules).length,2);
});
test('late grant loss, malformed summaries and nonprivate response withhold counts and editor links',async()=>{
  const grants=[...manage,'fees.manage','exams.manage'];
  const lost=fixture({grants,laterGrants:manage,overrides:{[feeUrl]:[plan],[gradeUrl]:[scale]}});
  const html=await lost.render();
  assert.doesNotMatch(html,/1 fee plan recorded|1 grading scale recorded|Open fee plans|Open grading scales/);
  const policies=html.match(/<section[^>]*aria-labelledby="setup-policies"[^>]*>[\s\S]*?<\/section>/)?.[0];
  assert.ok(policies);
  assert.match(policies,/<h3>Configured fee plans<\/h3><p>This account cannot verify these settings\.<\/p>/);
  assert.match(policies,/<h3>Latest grading scale versions<\/h3><p>This account cannot verify these settings\.<\/p>/);
  const invalid=fixture({grants,overrides:{[feeUrl]:[plan,plan],
    [gradeUrl]:Response.json([scale],{headers:{'Cache-Control':'public'}})}});
  const refused=await invalid.render();
  assert.doesNotMatch(refused,/fee plans recorded|grading scales recorded|Open fee plans|Open grading scales|Private fee plan name|Private grade label/);
  assert.match(refused,/Could not verify the saved settings/);
  const empty=fixture({grants,overrides:{[feeUrl]:[],[gradeUrl]:[]}});
  const emptyHtml=await empty.render();
  assert.match(emptyHtml,/No fee plans were returned on the checked page/);
  assert.match(emptyHtml,/No grading scales were returned on the checked page/);
});

test('final membership after every awaited section redacts earlier grant loss with no upgrade',async()=>{
  const f=fixture({grants:[...manage,'fees.manage','exams.manage'],laterAt:4,
    laterGrants:['academics.manage','academics.read','schools.roles.manage','fees.read'],
    overrides:{[feeUrl]:[plan],[gradeUrl]:[scale]}});
  const html=await f.render({year});
  assert.match(html,/1 term recorded for this year/);
  assert.doesNotMatch(html,/Saved timezone:|configured Eduverse page|Open branding settings|saved draft matches|Open homepage content|active campus was verified|Open campus directory|Transport: <strong>|Open module settings|1 fee plan recorded|1 grading scale recorded|Open fee plans|Open grading scales/);
  assert.equal(f.calls.at(-1),started[0]);
  assert.ok(f.calls.indexOf(suffix+urls.terms)<f.calls.length-1);
  const lostYear=fixture({laterAt:2,laterGrants:['schools.brand.configure']});
  await assert.rejects(lostYear.render({year}),missing);
  assert.equal(lostYear.calls.at(-1),started[0]);
  const denied=fixture({laterAt:2,laterGrants:['fees.manage','exams.manage','academics.read']});
  await assert.rejects(denied.render(),missing);
  const gained=fixture({grants:['schools.brand.configure'],laterAt:2,laterGrants:[...manage,'fees.manage','exams.manage']});
  const gainedHtml=await gained.render();
  assert.match(gainedHtml,/Saved timezone:/);
  assert.doesNotMatch(gainedHtml,/Open academic setup|Open fee plans|Open grading scales|Open campus directory|Open module settings/);
  assert.deepEqual(gained.calls,[started[0],suffix+urls.brand,started[0]]);
});

test('strict private envelope and original duplicate keys fail neutral; final malformed membership denies page',async()=>{
  const grants=[...manage,'fees.manage','exams.manage'];
  const cases:HeadersInit[]=[
    {'Cache-Control':'no-store, public'},
    {'Cache-Control':'no-store, s-maxage=20'},
    {'Cache-Control':'no-store, no-store'},
    {'Cache-Control':'no-store','Age':'1'},
    {'Cache-Control':'no-store','Content-Type':'application/json, application/json'},
    {'Cache-Control':'no-store','Content-Range':'0-1/2'},
  ];
  for(const raw of cases){
    const headers=new Headers(raw);
    if(!headers.has('Content-Type'))headers.set('Content-Type','application/json');
    const bad=fixture({grants,overrides:{[feeUrl]:new Response(JSON.stringify([plan]),{headers}),[gradeUrl]:[scale]}});
    const html=await bad.render();
    assert.doesNotMatch(html,/1 fee plan recorded|Open fee plans/);
    assert.match(html,/1 grading scale recorded/);
  }
  const duplicate=fixture({grants,overrides:{
    [feeUrl]:new Response(JSON.stringify([plan]).replace('"revision":1','"revision":1,"revision":1'),{
      headers:{'Content-Type':'application/json','Cache-Control':'no-store'}}),
    [gradeUrl]:[scale],
    [urls.brand]:new Response(JSON.stringify(brand).replace('"locale":"en-IN"','"locale":"en-IN","locale":"hi-IN"'),{
      headers:{'Content-Type':'application/json','Cache-Control':'no-store'}}),
  }});
  const html=await duplicate.render();
  assert.doesNotMatch(html,/1 fee plan recorded|Open fee plans|Saved locale:|Saved timezone:/);
  const badFinal=fixture({laterAt:2,laterMembership:new Response(
    JSON.stringify([{id:school,slug:brand.slug,displayName:brand.displayName,permissions:manage}]).replace('"permissions":','"permissions":[],"permissions":'),
    {headers:{'Content-Type':'application/json','Cache-Control':'no-store'}})});
  await assert.rejects(badFinal.render(),missing);
});


const profileGrant='schools.profile.configure',profileUrl='/institution-profile';
const profileRow={schoolId:school,revision:5,institutionCategory:'PRESCHOOL',curriculumFramework:'ACTIVITY_BASED'};
test('setup links only the exact verified current private institution profile without revealing metadata',async()=>{
  const f=fixture({grants:['schools.brand.configure',profileGrant],overrides:{[profileUrl]:profileRow}});
  const html=await f.render();
  assert.match(html,new RegExp('href="/workspace/'+school+'/institution-profile">Open private institution profile'));
  assert.doesNotMatch(html,/PRESCHOOL|ACTIVITY_BASED|Revision 5|Not configured/);
  assert.deepEqual(f.calls,[started[0],suffix+urls.brand,started[0],suffix+profileUrl,started[0],started[0]]);
  const empty=fixture({grants:['schools.brand.configure',profileGrant],overrides:{[profileUrl]:{schoolId:school,revision:0,institutionCategory:null,curriculumFramework:null}}});
  assert.match(await empty.render(),/Open private institution profile/);
  const year=fixture({grants:[...manage,profileGrant],overrides:{[profileUrl]:profileRow}});
  assert.match(await year.render({year:id(3)}),/Open private institution profile/);
  assert.ok(year.calls.indexOf(suffix+urls.subjects)<year.calls.indexOf(suffix+profileUrl));
  assert.equal(year.calls.at(-1),started[0]);
});
test('profile grant alone cannot open setup and module management or late grant gain cannot discover profile',async()=>{
  const no=fixture({grants:[profileGrant],overrides:{[profileUrl]:profileRow}});
  await assert.rejects(no.render(),missing);assert.deepEqual(no.calls,[started[0]]);
  const modules=fixture({grants:['schools.modules.manage'],overrides:{[urls.modules]:[{key:'institution_profile',enabled:true,revision:2}],[profileUrl]:profileRow}});
  assert.doesNotMatch(await modules.render(),/Open private institution profile/);
  assert.ok(!modules.calls.includes(suffix+profileUrl));
  const gained=fixture({grants:['schools.brand.configure'],laterAt:2,laterGrants:['schools.brand.configure',profileGrant],overrides:{[profileUrl]:profileRow}});
  assert.doesNotMatch(await gained.render(),/Open private institution profile/);assert.ok(!gained.calls.includes(suffix+profileUrl));
});
test('unavailable, wrong school, malformed or nonprivate profile and late grant loss withhold the exact editor link',async()=>{
  for(const bad of [
    Response.json({}, {status:403,headers:{'Cache-Control':'no-store'}}),
    Response.json({}, {status:503,headers:{'Cache-Control':'no-store'}}),
    Response.json(profileRow),
    Response.json({...profileRow,schoolId:second},{headers:{'Cache-Control':'no-store'}}),
    Response.json({...profileRow,curriculumFramework:null},{headers:{'Cache-Control':'no-store'}}),
  ]){
    const f=fixture({grants:['schools.brand.configure',profileGrant],overrides:{[profileUrl]:bad}});
    const html=await f.render();assert.doesNotMatch(html,/Open private institution profile|PRESCHOOL|ACTIVITY_BASED/);
    assert.equal(f.calls.at(-1),started[0]);
  }
  for(const laterAt of [2,3,4]){
    const f=fixture({grants:['schools.brand.configure',profileGrant],laterGrants:['schools.brand.configure'],laterAt,overrides:{[profileUrl]:profileRow}});
    const html=await f.render();assert.doesNotMatch(html,/Open private institution profile|PRESCHOOL|ACTIVITY_BASED/);
    assert.equal(f.calls.at(-1),started[0]);
    if(laterAt===2)assert.ok(!f.calls.includes(suffix+profileUrl));
  }
});
