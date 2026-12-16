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
import { disabledModulePrerequisites, filterSchoolModules, moduleOverviewQuery } from '../lib/module-overview-contracts.ts';

const web=fileURLToPath(new URL('../',import.meta.url)), requireExternal=createRequire(import.meta.url);
const school={id:'96e0be19-f7e2-4bf8-bbb3-0a546a100001',slug:'synthetic-school',displayName:'Synthetic school'};
const modulePath='/api/v1/schools/'+school.id+'/modules';
const rows=[{key:'calendar_events',enabled:true,revision:4},{key:'family_notices',enabled:false,revision:0}];
const noSchool=new Error('Exact school unavailable'), signIn=new Error('Sign-in needed');
type Query=Record<string,string|string[]|undefined>;

function fixture({granted=true, auditGranted=false, signedIn=true, status=200, data=rows, settingsReplies, memberships, additionalSchools=[]}: {
  granted?:boolean;auditGranted?:boolean;signedIn?:boolean;status?:number;data?:typeof rows;settingsReplies?:(Response|Error)[];memberships?:boolean[];
  additionalSchools?:{membership:typeof school&{permissions:string[]};settings?:typeof rows}[];
}={}) {
  const calls:string[]=[];
  const modules=new Map<string,Record<string,unknown>>();
  const fetchFixture:typeof fetch=async(url,options)=>{
    assert.ok(url instanceof URL);assert.equal(url.origin,'http://127.0.0.1:8080');
    assert.equal(options?.method,'GET');assert.equal(options?.cache,'no-store');
    assert.equal(new Headers(options?.headers).get('Authorization'),'Bearer synthetic-only');
    calls.push(url.pathname);
    if(url.pathname==='/api/v1/me/schools')return Response.json([
      {...school,permissions:[...((memberships?.shift()??granted)?['schools.modules.manage']:[]),...(auditGranted?['audit.events.read']:[])]},
      ...additionalSchools.map(({membership})=>membership),
    ]);
    assert.equal(url.search,'');
    const exactOther=additionalSchools.find(({membership})=>url.pathname==='/api/v1/schools/'+membership.id+'/modules');
    if(exactOther){
      assert.ok(exactOther.settings,'a role without settings read must not reach this handler');
      return Response.json(exactOther.settings);
    }
    assert.equal(url.pathname,modulePath);
    const reply=settingsReplies?.shift();
    if(reply instanceof Error)throw reply;
    return reply??(status===200?Response.json(data):new Response(null,{status}));
  };
  function load(file:string):Record<string,unknown>{
    const cached=modules.get(file);
    if(cached)return cached;
    const compiled=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,esModuleInterop:true,ignoreDeprecations:'6.0'}});
    assert.deepEqual(compiled.diagnostics,[]);
    const module={exports:{}};modules.set(file,module.exports);
    const importPath=(name:string):unknown=>{
      if(name==='server-only')return {};
      if(name==='next/navigation')return {notFound:()=>{throw noSchool;},redirect:(where:string)=>{assert.equal(where,'/workspace');throw signIn;}};
      if(name==='next/link')return ({children,href,className}:{children?:ReactNode;href:string;className?:string})=>createElement('a',{href,className},children);
      if(name.endsWith('.module.css'))return {form:'form'};
      if(!name.startsWith('.'))return requireExternal(name);
      const path=resolve(dirname(file),name);
      if(path===resolve(web,'lib/auth'))return {sessionToken:async()=>signedIn?'synthetic-only':null};
      if(path===resolve(web,'app/workspace/[schoolId]/modules/form'))return {
        // Client controls are exercised separately by school-module-receipt.test.ts.
        ModuleForm:({school,label,module}:{school:string;label:string;module:{revision:number}})=>
          createElement('div',{'data-module-form':school,'data-current-revision':module.revision},label),
      };
      return load([path,path+'.ts',path+'.tsx'].find(existsSync)??path);
    };
    compileFunction(compiled.outputText,['require','module','exports','fetch','process'],{filename:file})(
      importPath,module,module.exports,fetchFixture,{env:{EDUVERSE_API_ORIGIN:'http://127.0.0.1:8080'}});
    return module.exports;
  }
  const route=load(resolve(web,'app/workspace/[schoolId]/modules/overview/page.tsx')) as {
    default:(args:{params:Promise<{schoolId:string}>;searchParams:Promise<Query>})=>Promise<ReactNode>;
  };
  return {calls,async render(query:Query={},schoolId=school.id){
    return renderToStaticMarkup(await route.default({params:Promise.resolve({schoolId}),searchParams:Promise.resolve(query)}));
  },async renderEditor(schoolId=school.id) {
    const editor=load(resolve(web,'app/workspace/[schoolId]/modules/page.tsx')) as {
      default:(args:{params:Promise<{schoolId:string}>})=>Promise<ReactNode>;
    };
    return renderToStaticMarkup(await editor.default({params:Promise.resolve({schoolId})}));
  }};
}

test('filters recorded flags and both display names and keys without evaluating entitlement',()=>{
  assert.deepEqual(filterSchoolModules(rows,moduleOverviewQuery.parse({q:' Calendar Events ',state:'enabled'})),[rows[0]]);
  assert.deepEqual(filterSchoolModules(rows,moduleOverviewQuery.parse({q:'family_not',state:'disabled'})),[rows[1]]);
  assert.deepEqual(filterSchoolModules(rows,{state:'disabled',q:'calendar'}),[]);
  for(const query of [{q:['calendar','family']},{q:'x'.repeat(65)},{q:'<private>'},{state:'paused'},{school:'other'}])
    assert.equal(moduleOverviewQuery.safeParse(query).success,false);
});

test('read-only school overview renders enabled vs disabled and filters without submitting upstream query or mutation',async()=>{
  const f=fixture();
  const all=await f.render();
  assert.match(all,/Calendar Events/);assert.match(all,/Family Notices/);
  assert.match(all,/Enabled by this school/);assert.match(all,/Disabled by default/);
  assert.match(all,/does not give anyone permission to use it/);
  assert.doesNotMatch(all,/type="checkbox"|expectedRevision|Save module|Bearer synthetic/);
  const filtered=await f.render({state:'disabled',q:'family_notices'});
  assert.match(filtered,/Showing 1 of 2/);assert.match(filtered,/Family Notices/);
  assert.doesNotMatch(filtered,/Calendar Events/);
  assert.deepEqual(f.calls,['/api/v1/me/schools',modulePath,'/api/v1/me/schools',modulePath]);
});

test('malformed filters do not read settings or reflect an unsafe search',async()=>{
  const f=fixture();
  const html=await f.render({q:'<private>',state:['all','disabled']});
  assert.match(html,/No module results were requested/);
  assert.doesNotMatch(html,/&lt;private|Current school module settings/);
  assert.deepEqual(f.calls,['/api/v1/me/schools']);
});

test('keeps empty catalog distinct from zero matches, and preserves current scope/role/401/403 denial',async()=>{
  assert.match(await fixture({data:[]}).render(),/No optional modules/);
  assert.match(await fixture().render({q:'nonexistent'}),/No module settings match/);
  const ungranted=fixture({granted:false}), foreign=fixture(), anon=fixture({signedIn:false});
  await assert.rejects(ungranted.render(),(error)=>error===noSchool);
  await assert.rejects(foreign.render({},'96e0be19-f7e2-4bf8-bbb3-0a546a100002'),(error)=>error===noSchool);
  await assert.rejects(anon.render(),(error)=>error===signIn);
  assert.deepEqual(ungranted.calls,['/api/v1/me/schools']);assert.deepEqual(foreign.calls,['/api/v1/me/schools']);
  assert.deepEqual(anon.calls,[]);
  for(const status of [401,403,404])await assert.rejects(fixture({status}).render(),(error)=>error===(status===401?signIn:noSchool));
});


test('annotations include only verified disabled prerequisite pairs from one unfiltered settings response',()=>{
  const item=(key:string,enabled:boolean)=>({key,enabled,revision:1});
  const reservation=item('library_reservations',true), library=item('library',false);
  const registration=item('event_registration',true), calendar=item('calendar',false);
  const unrelated=item('calendar_events',true);
  assert.deepEqual([...disabledModulePrerequisites([registration,library,unrelated,reservation,calendar])],
    [['library_reservations','library'],['event_registration','calendar']]);
  for(const rows of [
    [unrelated,calendar], [reservation], [library], [reservation,item('library',true)],
    [item('library_reservations',false),library], [reservation,library,library],
    [reservation,reservation,library],
  ]) assert.equal(disabledModulePrerequisites(rows).size,0);
});

test('filtered SSR distinguishes a configured switch from a blocked feature without any extra request',async()=>{
  const f=fixture({data:[
    {key:'library_reservations',enabled:true,revision:1},
    {key:'library',enabled:false,revision:2},
    {key:'event_registration',enabled:true,revision:3},
    {key:'calendar',enabled:true,revision:1},
  ]});
  const selected=await f.render({q:'library_reservations',state:'enabled'});
  assert.match(selected,/Showing 1 of 4/);
  assert.match(selected,/Enabled by this school/);
  assert.match(selected,/Unavailable while Library is disabled/);
  assert.doesNotMatch(selected,/Disabled by|Event Registration/);
  assert.deepEqual(f.calls,['/api/v1/me/schools',modulePath]);
  const openFlag=await f.render({q:'event_registration',state:'enabled'});
  assert.match(openFlag,/Event Registration/);
  assert.doesNotMatch(openFlag,/Unavailable while|ready to use/);
});

test('read-only overview distinguishes catalog defaults and school overrides without claiming feature or provider availability',async()=>{
  const f=fixture({data:[
    {key:'attendance',enabled:true,revision:0},
    {key:'placement_lifecycle',enabled:false,revision:0},
    {key:'library',enabled:true,revision:2},
    {key:'calendar',enabled:false,revision:1},
  ]});
  const html=await f.render();
  assert.match(html,/Showing 4 of 4 module settings/);
  const settings=html.match(/<li>.*?<[/]li>/g) ?? [];
  assert.equal(settings.length,4);
  for(const [i,name,label] of [
    [0,'Attendance','Enabled by default'],
    [1,'Placement Lifecycle','Disabled by default'],
    [2,'Library','Enabled by this school'],
    [3,'Calendar','Disabled by this school'],
  ] as const) {
    assert.ok(settings[i].includes('<h3>'+name+'</h3>') && settings[i].includes('<p>'+label+'</p>'));
  }
  assert.match(html,/These settings do not verify feature or provider availability/);
  assert.doesNotMatch(html,/configured modules|feature is available|provider is connected|ready to use/);
  assert.deepEqual(f.calls,['/api/v1/me/schools',modulePath]);
  const empty=fixture({data:[]});
  const emptyHtml=await empty.render();
  assert.match(emptyHtml,/No optional modules are listed for this school/);
  assert.doesNotMatch(emptyHtml,/Enabled by|Disabled by|Showing 0 of/);
  assert.deepEqual(empty.calls,['/api/v1/me/schools',modulePath]);
});


test('temporary post-change verification outage keeps a manual exact filtered read without guessing status',async()=>{
  for(const failure of [
    ...[502,503,504].map(status=>new Response('private upstream diagnostic',{status})),
    new DOMException('private timeout diagnostic','TimeoutError'),
  ]){
    const f=fixture({settingsReplies:[failure,Response.json(rows)]});
    const query={q:'  family_notices  ',state:'disabled'};
    const unavailable=await f.render(query);
    assert.match(unavailable,/id="module-settings-unavailable" role="alert"/);
    assert.doesNotMatch(unavailable,/Current school module settings|Enabled by|Disabled by|No optional modules|No module settings match|private .* diagnostic|expectedRevision|Save module/);
    const retry=unavailable.match(/aria-describedby="module-settings-unavailable" href="([^"]+)"/)?.[1];
    assert.equal(retry,'/workspace/'+school.id+'/modules/overview?q=family_notices&amp;state=disabled');
    assert.deepEqual(f.calls,['/api/v1/me/schools',modulePath]);
    const url=new URL(retry!.replaceAll('&amp;','&'),'https://eduverse.test');
    const restored=await f.render(Object.fromEntries(url.searchParams));
    assert.match(restored,/Family Notices/);
    assert.match(restored,/Disabled by default/);
    assert.doesNotMatch(restored,/Calendar Events|Reload module settings/);
    assert.deepEqual(f.calls,['/api/v1/me/schools',modulePath,'/api/v1/me/schools',modulePath]);
  }
});

test('module editor offers only a manual same-school retry until settings can be verified',async()=>{
  for(const failure of [
    ...[502,503,504].map(status=>new Response('fixture detail',{status})),
    new DOMException('fixture detail','TimeoutError'),
  ]){
    const f=fixture({settingsReplies:[failure,Response.json(rows)]});
    const blocked=await f.renderEditor();
    assert.match(blocked,/id="module-editor-unavailable" role="alert"/);
    assert.doesNotMatch(blocked,/data-module-form|No optional modules|fixture detail/);
    assert.equal(blocked.match(/aria-describedby="module-editor-unavailable" href="([^"]+)"/)?.[1],
      '/workspace/'+school.id+'/modules');
    assert.deepEqual(f.calls,['/api/v1/me/schools',modulePath]);
    const recovered=await f.renderEditor();
    assert.match(recovered,/data-module-form/);
    assert.ok(recovered.includes('data-module-form="'+school.id+'" data-current-revision="4"'));
    assert.ok(recovered.includes('data-module-form="'+school.id+'" data-current-revision="0"'));
    assert.doesNotMatch(recovered,/module-editor-unavailable/);
    assert.deepEqual(f.calls,['/api/v1/me/schools',modulePath,'/api/v1/me/schools',modulePath]);
  }
  // A still-manageable second school cannot replace the revoked retry target.
  const remaining={...school,id:'96e0be19-f7e2-4bf8-bbb3-0a546a100002',permissions:['schools.modules.manage']};
  const revoked=fixture({settingsReplies:[new Response(null,{status:503})],memberships:[true,false],
    additionalSchools:[{membership:remaining,settings:rows}]});
  assert.match(await revoked.renderEditor(),/Reload settings/);
  await assert.rejects(revoked.renderEditor(),error=>error===noSchool);
  assert.deepEqual(revoked.calls,['/api/v1/me/schools',modulePath,'/api/v1/me/schools']);
  await assert.rejects(fixture({status:401}).renderEditor(),error=>error===signIn);
  await assert.rejects(fixture({status:403}).renderEditor(),error=>error===noSchool);
  await assert.rejects(fixture({status:500}).renderEditor(),{status:500});
  await assert.rejects(fixture({settingsReplies:[Response.json({diagnostic:'opaque failure'})]}).renderEditor(),{name:'ZodError'});
});

test('manual module check reauthorizes current manager and does not catch corruption or unclassified failures',async()=>{
  const f=fixture({settingsReplies:[new Response(null,{status:503})],memberships:[true,false]});
  assert.match(await f.render(),/Reload module settings/);
  await assert.rejects(f.render(),error=>error===noSchool);
  assert.deepEqual(f.calls,['/api/v1/me/schools',modulePath,'/api/v1/me/schools']);
  await assert.rejects(fixture({status:500}).render(),{status:500});
  await assert.rejects(fixture({settingsReplies:[Response.json({diagnostic:'opaque failure'})]}).render(),{name:'ZodError'});
});


test('same administrator session keeps each school’s configured/default status and permission independent on return',async()=>{
  const second={id:'96e0be19-f7e2-4bf8-bbb3-0a546a100008',slug:'synthetic-second-school',
    displayName:'Synthetic second school',permissions:['schools.modules.manage']};
  const otherRole={id:'96e0be19-f7e2-4bf8-bbb3-0a546a100009',slug:'synthetic-class-admin',
    displayName:'Synthetic class administration',permissions:['academics.manage']};
  const f=fixture({data:[{key:'calendar',enabled:true,revision:4}],
    additionalSchools:[{membership:second,settings:[{key:'calendar',enabled:false,revision:0}]},{membership:otherRole}]});
  const query={q:'calendar',state:'all'};
  for(const [which,state,notSeen] of [
    [school,'Enabled by this school','Disabled by default'],
    [second,'Disabled by default','Enabled by this school'],
  ] as const){
    const html=await f.render(query,which.id);
    assert.ok(html.includes(which.displayName));
    assert.match(html,/<h3>Calendar<[/]h3>/);
    assert.ok(html.includes(state));
    assert.ok(!html.includes(notSeen));
    assert.ok(html.includes('href="/workspace/'+which.id+'/modules">Back to manage modules</a>'));
    assert.match(html,/does not give anyone permission to use it/);
    assert.doesNotMatch(html,/Save module|expectedRevision/);
  }
  await assert.rejects(f.render(query,otherRole.id),noSchool);
  const returned=await f.render(query,school.id);
  assert.match(returned,/Enabled by this school/);
  assert.doesNotMatch(returned,/Disabled by default|Synthetic second school/);
  const member='/api/v1/me/schools';
  assert.deepEqual(f.calls,[member,modulePath,member,'/api/v1/schools/'+second.id+'/modules',member,member,modulePath]);
});

test('module settings link to the recorded changes for this exact school without reading audit events early',async()=>{
  const f=fixture({auditGranted:true});
  const html=await f.render({q:'calendar'});
  const href=html.match(/href="([^"]+)">View recorded module changes from the last 7 days<[/]a>/)?.[1];
  assert.ok(href,'both current grants should show the link to recorded module changes');
  const url=new URL(href.replaceAll('&amp;','&'),'https://eduverse.test');
  assert.equal(url.origin,'https://eduverse.test');
  assert.equal(url.pathname,'/workspace/'+school.id+'/audit-events');
  assert.equal(url.searchParams.get('prefix'),'school.module.');
  assert.equal(url.searchParams.size,3);
  const from=url.searchParams.get('from')!, to=url.searchParams.get('to')!;
  assert.ok(from.endsWith('Z')&&to.endsWith('Z'));
  assert.equal(Date.parse(to)-Date.parse(from),7*86400000);
  assert.deepEqual(f.calls,['/api/v1/me/schools',modulePath]);

  const settingsOnly=fixture();
  assert.doesNotMatch(await settingsOnly.render(),/View recorded module changes|school\.module\./);
  assert.deepEqual(settingsOnly.calls,['/api/v1/me/schools',modulePath]);
  const auditOnly=fixture({granted:false,auditGranted:true});
  await assert.rejects(auditOnly.render(),noSchool);
  assert.deepEqual(auditOnly.calls,['/api/v1/me/schools']);
});
