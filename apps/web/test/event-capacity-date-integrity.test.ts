import assert from 'node:assert/strict';
import {existsSync,readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {dirname,resolve} from 'node:path';
import {test} from 'node:test';
import {fileURLToPath} from 'node:url';
import {compileFunction} from 'node:vm';
import {createElement,type ReactNode} from 'react';
import {renderToStaticMarkup} from 'react-dom/server';
import ts from 'typescript';

const web=fileURLToPath(new URL('../',import.meta.url)),external=createRequire(import.meta.url);
const id=(n:number)=>'b2e1dc71-2694-4682-ac0c-'+String(n).padStart(12,'0');
const school={id:id(1),slug:'synthetic-school',displayName:'Synthetic school'},eventId=id(2),startsOn='2026-12-15';
const event={eventId,startsOn,title:'Synthetic published event'};
const today='2026-11-28',defaultConfig={enabled:true,capacity:32,reserved:17,opensOn:'2026-12-01',
  closesOn:'2026-12-14',revision:3,schoolToday:today};
const noConfiguration={enabled:false,capacity:null,reserved:0,opensOn:null,closesOn:null,revision:0,schoolToday:today};
const origin='http://127.0.0.1:8080',token='synthetic-capacity-staff',denied=new Error('Synthetic unavailable');
const member='/api/v1/me/schools',schoolApi='/api/v1/schools/'+school.id,caps=schoolApi+'/calendar-event-registration/capabilities';
const exact=schoolApi+'/calendar-events/'+eventId+'/registration-capacity';
const regressionWarning=/Registration details could not be verified against this event date/;

function fixture({role='read',config=defaultConfig,context=event,configStatus=200}:{
  role?:'read'|'manage'|'both'|'none';config?:typeof defaultConfig|typeof noConfiguration;
  context?:typeof event;configStatus?:number;
}={}){
  const calls:string[]=[];
  const cache=new Map<string,Record<string,unknown>>();
  const read=role==='read'||role==='both',manage=role==='manage'||role==='both';
  const fetchFixture:typeof fetch=async(url,options)=>{
    assert.ok(url instanceof URL);
    assert.equal(url.origin,origin);
    assert.equal(url.search,'');
    assert.equal(options?.method,'GET');
    assert.equal(options?.cache,'no-store');
    assert.equal(options?.body,undefined);
    assert.equal(new Headers(options?.headers).get('Authorization'),'Bearer '+token);
    const path=url.pathname;
    calls.push(path);
    if(path===member)return Response.json([{...school,permissions:[...(read?['event_registration.capacity.read']:[]),
      ...(manage?['event_registration.capacity.manage']:[])]}]);
    if(path===caps)return Response.json({canReadCapacity:read,canManageCapacity:manage,canRegisterSelf:false,
      canReadLinkedChildren:false,schoolToday:today});
    if(path===exact+'/context')return Response.json(context);
    assert.equal(path,exact);
    assert.ok(read,'Manage-only view must not fetch private configuration');
    return configStatus!==200?new Response(null,{status:configStatus}):Response.json(config);
  };
  function load(file:string):Record<string,unknown>{
    const cached=cache.get(file);
    if(cached)return cached;
    const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,
        esModuleInterop:true,ignoreDeprecations:'6.0'}});
    assert.deepEqual(diagnostics,[]);
    const module={exports:{}};
    cache.set(file,module.exports);
    const importPath=(name:string):unknown=>{
      if(name==='server-only')return {};
      if(name==='next/navigation')return {notFound:()=>{throw denied;},redirect:()=>{throw denied;}};
      if(name==='next/link')return ({children,href}:{children?:ReactNode;href:string})=>createElement('a',{href},children);
      if(name.endsWith('.module.css'))return {};
      if(!name.startsWith('.'))return external(name);
      const path=resolve(dirname(file),name);
      if(path===resolve(web,'lib/auth'))return {sessionToken:async()=>token};
      if(path===resolve(web,'app/workspace/[schoolId]/calendar-event-capacity/form')){
        return {CapacityForm:({config:current}:{config:null|{revision:number}})=>
          createElement('p',{'data-form-revision':current?.revision??'not-visible'},'Existing capacity form')};
      }
      return load([path,path+'.ts',path+'.tsx'].find(existsSync)??path);
    };
    compileFunction(outputText,['require','module','exports','fetch','process'],{filename:file})(
      importPath,module,module.exports,fetchFixture,{env:{EDUVERSE_API_ORIGIN:origin}});
    return module.exports;
  }
  const entry=load(resolve(web,'app/workspace/[schoolId]/calendar-event-capacity/[eventId]/page.tsx')) as {
    default:(request:{params:Promise<{schoolId:string;eventId:string}>})=>Promise<ReactNode>;
  };
  return {calls,async render(){
    return renderToStaticMarkup(await entry.default({params:Promise.resolve({schoolId:school.id,eventId})}));
  }};
}

test('an impossible same-day or late registration closing date is not displayed or passed to existing controls',async()=>{
  for(const [closesOn,enabled,role] of [[startsOn,true,'both'],['2026-12-16',false,'read']] as const){
    const f=fixture({role,config:{...defaultConfig,closesOn,enabled}});
    const html=await f.render();
    assert.match(html,regressionWarning);
    assert.match(html,/Synthetic published event/);
    assert.doesNotMatch(html,/Occupied seats|Capacity revision|Intake setting|Existing capacity form|No seat registration settings/);
    assert.deepEqual(f.calls,[member,caps,exact+'/context',exact]);
  }
});

test('legitimate paused and elapsed windows remain readable without inventing any permission or time-based inconsistency',async()=>{
  const f=fixture({config:{...defaultConfig,enabled:false,schoolToday:'2026-12-16'}});
  const html=await f.render();
  assert.match(html,/<dt>Occupied seats<\/dt><dd>17 of 32<\/dd>/);
  assert.match(html,/<dt>Intake setting<\/dt><dd>Disabled<\/dd>/);
  assert.match(html,/2026-12-01 to 2026-12-14/);
  assert.doesNotMatch(html,regressionWarning);
  assert.doesNotMatch(html,/Existing capacity form/);
  assert.deepEqual(f.calls,[member,caps,exact+'/context',exact]);
});

test('ordinary valid, never-configured, and management-only states retain their original forms and read scopes',async()=>{
  const both=fixture({role:'both'});
  const full=await both.render();
  assert.match(full,/data-form-revision="3"/);
  assert.match(full,/Enabled during the registration window/);
  assert.doesNotMatch(full,regressionWarning);
  const empty=fixture({config:noConfiguration});
  assert.match(await empty.render(),/No seat registration settings have been created/);
  const manage=fixture({role:'manage'});
  const write=await manage.render();
  assert.match(write,/data-form-revision="not-visible"/);
  assert.doesNotMatch(write,/No seat registration settings|Occupied seats|could not be verified/);
  assert.deepEqual(manage.calls,[member,caps,exact+'/context']);
});

test('role denial, wrong exact event identity, and denied settings remain fail-closed',async()=>{
  const foreign=fixture({context:{...event,eventId:id(3)}});
  await assert.rejects(foreign.render(),/Unexpected event capacity context/);
  assert.deepEqual(foreign.calls,[member,caps,exact+'/context']);
  const forbidden=fixture({configStatus:403});
  await assert.rejects(forbidden.render(),denied);
  const noRole=fixture({role:'none'});
  await assert.rejects(noRole.render(),denied);
  assert.deepEqual(noRole.calls,[member]);
});
