import assert from 'node:assert/strict';
import {randomBytes} from 'node:crypto';
import test from 'node:test';
import {existsSync,readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {dirname,resolve} from 'node:path';
import {fileURLToPath} from 'node:url';
import {compileFunction} from 'node:vm';
import {createElement,type ReactNode} from 'react';
import {renderToStaticMarkup} from 'react-dom/server';
import ts from 'typescript';
import {checklistCodeLabels,checklistDayPath,operationalChecklistDay,operationalChecklistDayChoice,operationalChecklistKind,operationalChecklistTemplates,
  type ChecklistDaySelection} from '../lib/operational-checklist-day-contracts.ts';
import {openOperationalChecklistDay,sealOperationalChecklistDay} from '../lib/operational-checklist-day-ticket.ts';

const id='e2b560e9-d725-4763-a365-000000000008';
const day='2026-11-27';
const code='SHARED_AREAS_READY';
const kind='OPENING';
const record={id,kind,day,templateVersion:2,state:'OPEN',revision:4,items:[{code,checked:false}]};

test('checklist scopes accept only fixed routine codes and exact dates',()=>{
  assert.deepEqual(operationalChecklistKind.options,['OPENING','CLOSING','FACILITY_READINESS','SUPPLIES_REVIEW']);
  assert.equal(checklistCodeLabels[code],'Shared areas ready');
  assert.equal(checklistDayPath(id,kind,day),'/workspace/'+id+'/operational-checklists/OPENING/'+day);
  for(const raw of [{kind:'WORKFLOW',day},{kind,day:'2026-02-30'},{kind,day,student:'private'},{kind,day:[day,day]}])
    assert.equal(operationalChecklistDayChoice.safeParse(raw).success,false);
});

test('day projections are minimal, bounded and reject unsafe extra or duplicate records',()=>{
  assert.deepEqual(operationalChecklistDay.parse(record),record);
  for(const unsafe of [{...record,student:'hidden'},{...record,items:[{code,checked:false,actor:'hidden'}]},
    {...record,items:[{code,checked:false},{code,checked:true}]},{...record,state:'CLOSED'},
    {...record,items:[]},{...record,items:[{code:'CUSTOM_MESSAGE',checked:true}]}])
    assert.equal(operationalChecklistDay.safeParse(unsafe).success,false);
  const row={id,kind,revision:2,version:2,state:'ACTIVE',itemCodes:[code]};
  assert.equal(operationalChecklistTemplates.safeParse([row]).success,true);
  assert.equal(operationalChecklistTemplates.safeParse([row,row]).success,false);
});

test('review binds original current school day, item, explicit undo, actor and exact revision',async()=>{
  const key=randomBytes(32);
  const scope={school:id,kind,day} as const;
  const choice:ChecklistDaySelection={operation:'item',id,revision:4,code,state:'UNCHECKED'};
  const ticket=await sealOperationalChecklistDay(key,'synthetic-a',scope,choice);
  assert.equal(ticket.includes(id),false);
  assert.deepEqual(await openOperationalChecklistDay(key,'synthetic-a',ticket),{scope,choice});
  assert.equal(await openOperationalChecklistDay(key,'synthetic-b',ticket),null);
  assert.equal(await openOperationalChecklistDay(randomBytes(32),'synthetic-a',ticket),null);
  assert.equal(await openOperationalChecklistDay(key,'synthetic-a',ticket+'tampered'),null);
});

const web=fileURLToPath(new URL('../',import.meta.url)),external=createRequire(import.meta.url);
const origin='http://127.0.0.1:8080',token='synthetic-checklist-staff',key=new Uint8Array(32).fill(71);
const school='e2b560e9-d725-4763-a365-000000000001',schoolToday='2026-11-28';
const root='/workspace/'+school+'/operational-checklists';
const membership='/api/v1/me/schools',base='/api/v1/schools/'+school+'/operational-checklists';
const exact=(value:string)=>base+'/templates/'+kind+'/days/'+value;
const denied=new Error('synthetic not found'),signIn=new Error('synthetic sign-in');

function fixture({status=200,read=true,allowed=true,body=record}:{
  status?:number|DOMException;read?:boolean;allowed?:boolean;body?:unknown;
}={}){
  const calls:string[]=[];
  const cache=new Map<string,Record<string,unknown>>();
  const fetchFixture:typeof fetch=async(url,options)=>{
    assert.ok(url instanceof URL);
    assert.equal(url.origin,origin);
    assert.equal(options?.method,'GET');
    assert.equal(options?.cache,'no-store');
    assert.equal(options?.body,undefined);
    assert.equal(new Headers(options?.headers).get('Authorization'),'Bearer '+token);
    assert.equal(url.search,'');
    calls.push(url.pathname);
    if(url.pathname===membership)return Response.json(allowed?
      [{id:school,slug:'synthetic-school',displayName:'Synthetic school',permissions:['operational_checklists.read']}]:[]);
    if(url.pathname===base+'/capabilities')
      return Response.json({canRead:read,canConfigure:false,canComplete:false,canClose:false,schoolToday});
    assert.ok([exact(day),exact(schoolToday)].includes(url.pathname));
    if(status instanceof DOMException)throw status;
    return status===200?Response.json(body):new Response(null,{status});
  };
  function load(file:string):Record<string,unknown>{
    const cached=cache.get(file);
    if(cached)return cached;
    const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,esModuleInterop:true,
        ignoreDeprecations:'6.0'}});
    assert.deepEqual(diagnostics,[]);
    const module={exports:{}};
    cache.set(file,module.exports);
    const importPath=(name:string):unknown=>{
      if(name==='server-only')return {};
      if(name==='next/navigation')return {notFound:()=>{throw denied;},redirect:()=>{throw signIn;}};
      if(name==='next/link')return ({children,href}:{children?:ReactNode;href:string})=>createElement('a',{href},children);
      if(name.endsWith('.module.css'))return {helpdesk:'helpdesk',plain:'plain'};
      if(!name.startsWith('.'))return external(name);
      const path=resolve(dirname(file),name);
      if(path===resolve(web,'lib/auth'))return {key:()=>key,sessionToken:async()=>token};
      if(path.endsWith('/[day]/review'))return {ChecklistReview:()=>assert.fail('historical checklist must not review a mutation')};
      return load([path,path+'.ts',path+'.tsx'].find(existsSync)??path);
    };
    compileFunction(outputText,['require','module','exports','fetch','process'],{filename:file})(
      importPath,module,module.exports,fetchFixture,{env:{EDUVERSE_API_ORIGIN:origin}});
    return module.exports;
  }

  const {default:Page}=load(resolve(web,'app/workspace/[schoolId]/operational-checklists/[kind]/[day]/page.tsx')) as {
    default:(props:{params:Promise<{schoolId:string;kind:string;day:string}>})=>Promise<ReactNode>;
  };
  return {calls,render:(value=day)=>Page({params:Promise.resolve({schoolId:school,kind,day:value})}).then(renderToStaticMarkup)};
}

test('historical exact checklist retries only its existing date and routine after temporary item read failure',async()=>{
  const expected=[membership,base+'/capabilities',exact(day)];
  for(const status of [502,503,504,new DOMException('Synthetic deadline','TimeoutError')]){
    const f=fixture({status});
    const html=await f.render();
    assert.match(html,/Could not verify this historical checklist/);
    assert.doesNotMatch(html,/No routine was opened|Frozen template|Shared areas ready|Review start|Review closing/);
    const href=html.match(/href="([^"]+)"[^>]*>Retry this checklist<[/]a>/)?.[1];
    assert.equal(href,root+'/'+kind+'/'+day);
    assert.match(html,new RegExp('href="'+root+'">Daily operational checklists'));
    assert.deepEqual(f.calls,expected);

    const restored=fixture();
    const readback=await restored.render(new URL(href!,origin).pathname.split('/').at(-1)!);
    assert.match(readback,/Shared areas ready/);
    assert.match(readback,/This school day is in the past/);
    assert.doesNotMatch(readback,/Retry this checklist|Review start|Review closing/);
    assert.deepEqual(restored.calls,expected);
  }
  for(const status of [401,403]){
    const f=fixture({status});
    await assert.rejects(f.render(),status===401?signIn:denied);
    assert.deepEqual(f.calls,expected);
  }
  const deniedRead=fixture({read:false,status:503});
  await assert.rejects(deniedRead.render(),denied);
  assert.deepEqual(deniedRead.calls,expected.slice(0,2));
  const foreign=fixture({allowed:false,status:503});
  await assert.rejects(foreign.render(),denied);
  assert.deepEqual(foreign.calls,[membership]);
  const absent=fixture({status:404});
  assert.match(await absent.render(),/No routine was opened for this exact school date/);
  assert.deepEqual(absent.calls,expected);
  await assert.rejects(fixture({body:{...record,items:[]}}).render(),{name:'ZodError'});
  const current=fixture({status:503});
  await assert.rejects(current.render(schoolToday),{status:503});
  assert.deepEqual(current.calls,[membership,base+'/capabilities',exact(schoolToday)]);
});
