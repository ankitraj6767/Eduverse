import assert from 'node:assert/strict';
import test from 'node:test';
import {readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {compileFunction} from 'node:vm';
import {createElement} from 'react';
import {renderToStaticMarkup} from 'react-dom/server';
import ts from 'typescript';
import {EncryptJWT} from 'jose';
import {createHash} from 'node:crypto';
import {sealMyMaintenance,openMyMaintenance} from '../lib/my-facility-maintenance-ticket.ts';
import {verifyOwnMaintenanceObservation,type MaintenanceObservation} from '../lib/my-facility-maintenance-observation.ts';

const school='4b015a56-bceb-48ae-bdcd-536e529ee9e6',category='09cbfc22-552a-4300-9ec3-000000000001',
  facility='cb0670ce-3647-4a76-8cbd-000000000001',id='45c8dee2-3dc9-47a2-9ae3-000000000001',
  operation='45c8dee2-3dc9-47a2-9ae3-000000000002',token='synthetic-reporter';
const review={kind:'review-report',category,facility,issue:'LIGHTING',summary:'Loose lamp housing',operation} as const;
const key=new Uint8Array(32).fill(19),origin='https://fixture.example',
  caps='/api/v1/schools/'+school+'/facilities/maintenance/capabilities',
  own='/api/v1/schools/'+school+'/facilities/categories/'+category+'/items/'+facility+'/maintenance/my-requests';
const receipt={id,state:'RESOLVED',revision:3};
const row={...receipt,kind:review.issue,summary:review.summary,reportedAt:'2026-12-01T00:00:00Z',changedAt:'2026-12-02T00:00:00Z'};
const json=(value:unknown)=>Response.json(value,{headers:{'cache-control':'no-store'}});
const wire=(value:string)=>new Response(value,{headers:{'cache-control':'no-store','content-type':'application/json'}});
async function fixture(){
  let current:string|null=token,authorized=true,grant=true,requestOrigin:string|null=origin;
  let observation=()=>json(receipt),point=()=>json(row);
  const calls:Array<{path:string;body?:unknown;method:string}>=[];
  const selection=await sealMyMaintenance(key,token,school,review);
  const input={school,selection,confirmed:true};
  const run=(raw:unknown=input)=>verifyOwnMaintenanceObservation({
    origin:()=>origin,requestOrigin:async()=>requestOrigin,key:()=>key,currentToken:async()=>current,
    memberships:async()=>[{id:school,permissions:authorized&&grant?['facilities.maintenance.report']:[]}],
    read:async(path,bearer,body,method='GET')=>{
      assert.equal(bearer,token);calls.push({path,body,method});
      if(path===caps)return json({canReport:authorized,canRead:false,canManage:false});
      if(path===own+'/recorded-observation')return observation();
      if(path===own+'/'+id)return point();
      throw Error('Unexpected read or mutation');
    },
  },raw);
  return {calls,run,input,revoke(){authorized=false;},stripGrant(){grant=false;},rotate(){current='different';},wrongOrigin(){requestOrigin=null;},
    observation(next:()=>Response){observation=next;},point(next:()=>Response){point=next;}};
}
test('reads exactly one original operation and one exact current private request, never creates or repeats',async()=>{
  const f=await fixture(),result=await f.run();
  assert.equal(result.kind,'observed');
  if(result.kind!=='observed')throw Error('Expected observation');
  assert.match(result.message,/Resolved/);assert.match(result.message,/not a new submission/);
  const selection=new URL(result.url,origin).searchParams.get('selection')!;
  assert.deepEqual(await openMyMaintenance(key,token,school,selection),{kind:'detail',category,facility,request:id});
  assert.deepEqual(f.calls.map(x=>[x.method,x.path]),[
    ['GET',caps],['POST',own+'/recorded-observation'],['GET',caps],['GET',own+'/'+id],['GET',caps]]);
  assert.deepEqual(f.calls[1]?.body,{kind:review.issue,summary:review.summary,operationId:operation});
  assert.ok(result.remainingMs>0&&result.remainingMs<=60_000);
});
test('wrong origin, wrong bearer, wrong school, expired review and unavailable authority do not dispatch',async()=>{
  for(const denial of ['origin','bearer','school','grant','literal','expired'] as const){
    const f=await fixture();let input:unknown=f.input;
    if(denial==='origin')f.wrongOrigin();
    if(denial==='bearer')f.rotate();
    if(denial==='school')input={...f.input,school:category};
    if(denial==='grant')f.revoke();
    if(denial==='literal')f.stripGrant();
    if(denial==='expired'){
      const sealed=await new EncryptJWT({school,binding:createHash('sha256').update(token).digest('hex'),selection:review})
        .setProtectedHeader({alg:'dir',enc:'A256GCM'}).setIssuer('eduverse-web')
        .setAudience('eduverse-my-facility-maintenance').setIssuedAt(Math.floor(Date.now()/1000)-660)
        .setExpirationTime(Math.floor(Date.now()/1000)-60).encrypt(key);
      input={...f.input,selection:sealed};
    }
    assert.equal((await f.run(input)).kind,'denied');assert.equal(f.calls.length,0);
  }
});
test('404, wrong response status, non-private, duplicate/extra keys, fractional revision, incorrect identity/current state remain unconfirmed',async()=>{
  const invalid=[()=>new Response(null,{status:404}),()=>new Response(JSON.stringify(receipt),{status:201,headers:{'content-type':'application/json','cache-control':'no-store'}}),
    ()=>Response.json(receipt),()=>wire('{"id":"'+id+'","state":"RESOLVED","revision":3,"revision":3}'),
    ()=>wire('{"id":"'+id+'","state":"RESOLVED","revision":3.0}'),()=>json({...receipt,actor:'not permitted'}),
    ()=>wire('{"id":"'+id+'","state":"RESOLVED","revision":3,"rev\\u0069sion":3}'),
    ()=>json({...receipt,state:'OPEN',revision:3}),()=>json({...receipt,id:operation}),
    ()=>wire('{"id":"'+id+'","state":"RESOLVED","revision":3}'+' '.repeat(513))];
  for(const invalidReply of invalid){
    const f=await fixture();f.observation(invalidReply);
    assert.equal((await f.run()).kind,'denied');assert.equal(f.calls.filter(x=>x.method==='POST').length,1);
    assert.ok(!f.calls.some(x=>x.path===own));
  }
  const f=await fixture();f.point(()=>json({...row,summary:'Different issue'}));
  assert.equal((await f.run()).kind,'denied');assert.equal(f.calls.filter(x=>x.method==='POST').length,1);
});
test('revocation or token rotation during observation and point read retires every result',async()=>{
  for(const phase of ['observation','point'] as const)for(const loss of ['revoke','rotate'] as const){
    const f=await fixture();
    f[phase](()=>{f[loss]();return json(phase==='point'?row:receipt);});
    assert.equal((await f.run()).kind,'denied');
    assert.equal(f.calls.filter(x=>x.method==='POST').length,1);
    assert.ok(!f.calls.some(x=>x.path===own));
  }
});

const external=createRequire(import.meta.url);
const settle=()=>new Promise<void>(resolve=>setImmediate(resolve));
function mounted(){
  const file=new URL('../app/workspace/[schoolId]/my-facility-maintenance/forms.tsx',import.meta.url);
  const compiled=ts.transpileModule(readFileSync(file,'utf8'),{reportDiagnostics:true,
    compilerOptions:{module:ts.ModuleKind.CommonJS,target:ts.ScriptTarget.ES2022,jsx:ts.JsxEmit.ReactJSX,esModuleInterop:true}});
  assert.deepEqual(compiled.diagnostics,[]);
  const states:unknown[]=[],refs:Array<{current:unknown}>=[],calls:string[]=[];
  let si=0,ri=0,installed=false,cleanup:(()=>void)|undefined,visibility='visible',now=1_800_000_000_000,mono=0,timerId=0;
  let finish:(value:MaintenanceObservation)=>void=()=>{throw Error('Observation not started');};
  const held=new Promise<MaintenanceObservation>(resolve=>{finish=resolve;});
  const events=new Map<string,()=>void>(),timers=new Map<number,()=>void>();
  const handler=new Map<string,(event:unknown)=>void>();
  const exports={} as typeof import('../app/workspace/[schoolId]/my-facility-maintenance/forms.tsx');
  const runtime=external('react/jsx-runtime');
  const capture=(type:unknown,props:Record<string,unknown>,key:unknown,kind:'jsx'|'jsxs')=>{
    if(type==='form')handler.set('submit',props.onSubmit as (event:unknown)=>void);
    if(type==='input'&&props.type==='checkbox')handler.set('check',props.onChange as (event:unknown)=>void);
    return runtime[kind](type,props,key);
  };
  const listen=(name:string,f:()=>void)=>events.set(name,f),unlisten=(name:string,f:()=>void)=>{if(events.get(name)===f)events.delete(name);};
  compileFunction(compiled.outputText,['require','exports','window','document','Date','performance','setTimeout','clearTimeout'])((name:string)=>{
    if(name==='react')return {...external('react'),useSyncExternalStore:()=>true,
      useTransition:()=>[false,(f:()=>Promise<void>)=>void f()],
      useState:(initial:unknown)=>{const i=si++;if(!(i in states))states[i]=initial;return [states[i],(v:unknown)=>{states[i]=v;}];},
      useRef:(initial:unknown)=>refs[ri++]??={current:initial},
      useEffect:(effect:()=>()=>void)=>{if(!installed){installed=true;cleanup=effect();}}};
    if(name==='react/jsx-runtime')return {...runtime,jsx:(t:unknown,p:Record<string,unknown>,k:unknown)=>capture(t,p,k,'jsx'),
      jsxs:(t:unknown,p:Record<string,unknown>,k:unknown)=>capture(t,p,k,'jsxs')};
    if(name.endsWith('.module.css'))return {};
    if(name==='./actions')return {
      confirmOwnMaintenanceChange:async()=>{calls.push('create');throw Error('Unknown first response');},
      observeOwnMaintenanceReport:async()=>{calls.push('observe');return held;},
    };
    if(name.endsWith('my-facility-maintenance-contracts'))return {maintenanceKindLabel:{}};
    return external(name);
  },exports,{addEventListener:listen,removeEventListener:unlisten},
    {get visibilityState(){return visibility;},addEventListener:listen,removeEventListener:unlisten},
    {now:()=>now},{now:()=>mono},(f:()=>void)=>{let i=++timerId;timers.set(i,f);return i;},(i:number)=>timers.delete(i));
  const render=()=>{si=0;ri=0;handler.clear();return renderToStaticMarkup(createElement(exports.MaintenanceReportConfirmation,
    {school,selection:'synthetic-review',cancel:false}));};
  const submit=()=>{render();handler.get('check')!({target:{checked:true}});render();
    const stale=handler.get('submit')!;stale({preventDefault(){}});return ()=>stale({preventDefault(){}});};
  return {calls,render,submit,finish,hide(){visibility='hidden';events.get('visibilitychange')?.();},
    pagehide(){events.get('pagehide')?.();},unmount(){cleanup?.();},advanceWall(ms:number){now+=ms;},advanceMono(ms:number){mono+=ms;},
    observed():MaintenanceObservation{return {kind:'observed',message:'Synthetic observed status',url:'/workspace/detail',deadline:now+5000,remainingMs:5000};}};
}
test('mounted report unknown permits exactly one explicit observation and never another creation, even stale handlers',async()=>{
  const f=mounted(),stale=f.submit();await settle();stale();
  assert.match(f.render(),/Check recorded report/);assert.doesNotMatch(f.render(),/Retry same report|Confirm report/);
  const staleObservation=f.submit();await settle();staleObservation();stale();
  assert.deepEqual(f.calls,['create','observe']);f.finish(f.observed());await settle();
  assert.match(f.render(),/Synthetic observed status/);assert.doesNotMatch(f.render(),/Check recorded report|Confirm report/);
  f.advanceWall(5001);assert.doesNotMatch(f.render(),/Synthetic observed status/);
  f.advanceWall(-5001);assert.doesNotMatch(f.render(),/Synthetic observed status/);staleObservation();
  assert.deepEqual(f.calls,['create','observe']);
});
test('mounted pending observation cannot display or resend after hide, pagehide or unmount',async()=>{
  for(const lose of ['hide','pagehide','unmount'] as const){
    const f=mounted(),stale=f.submit();await settle();const observation=f.submit();
    f[lose]();f.finish(f.observed());await settle();observation();stale();
    assert.doesNotMatch(f.render(),/Synthetic observed status|\/workspace\/detail/);
    assert.deepEqual(f.calls,['create','observe']);
  }
});
