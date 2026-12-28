import assert from 'node:assert/strict';
import {existsSync,readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {dirname,resolve} from 'node:path';
import {test} from 'node:test';
import {fileURLToPath} from 'node:url';
import {compileFunction} from 'node:vm';
import {Children,isValidElement,type ReactElement,type ReactNode} from 'react';
import {renderToStaticMarkup} from 'react-dom/server';
import ts from 'typescript';

const web=fileURLToPath(new URL('../',import.meta.url)),external=createRequire(import.meta.url);
const id=(n:number)=>'bd8904ab-1ac2-4d46-a633-'+String(n).padStart(12,'0');
const school={id:id(1),slug:'synthetic-leave',displayName:'Synthetic school'},ref=id(10);
const member='/api/v1/me/schools',caps='/api/v1/schools/'+school.id+'/staff-leave/capabilities';
const exact='/api/v1/schools/'+school.id+'/my-staff-leave/requests/';
const base='/workspace/'+school.id+'/my-staff-leave';
const item={id:ref,categoryId:id(11),categoryLabel:'Synthetic category',startsOn:'2026-12-02',endsOn:'2026-12-03',state:'APPROVED',revision:1};
const origin='http://127.0.0.1:8080',app='http://127.0.0.1:3000',header={'Cache-Control':'no-store'};
const denied=new Error('Synthetic scope denied');
class Navigation extends Error{
  readonly target:string;
  constructor(target:string){super('Synthetic redirect');this.target=target;}
}

function fixture(options:{
  byReference?:(value:string)=>Response;
  mutation?:(method:string,path:string,body:unknown)=>Response;
  observation?:(body:unknown)=>Response;
  observationLosesGrant?:boolean;
  observationRotates?:boolean;
  capabilityRotates?:boolean;
  mutationRotates?:boolean;
  capabilityUnavailable?:boolean;
}={}){
  const modules=new Map<string,Record<string,unknown>>(),calls:string[]=[],writes:unknown[]=[],observations:unknown[]=[];
  const secret=new Uint8Array(32).fill(8);
  let canRequest=true,token='synthetic-own-leave',requestOrigin=app;
  const fetchFixture:typeof fetch=async(url,opt)=>{
    assert.ok(url instanceof URL);assert.equal(url.origin,origin);
    assert.equal(opt?.cache,'no-store');
    assert.equal(new Headers(opt?.headers).get('Authorization'),'Bearer '+token);
    if(opt?.method==='POST'&&url.pathname===exact+'recorded-observation'){
      assert.ok(options.observation&&typeof opt.body==='string');assert.equal(url.search,'');
      const input:unknown=JSON.parse(opt.body);observations.push(input);calls.push('POST '+url.pathname);
      const result=options.observation(input);
      if(options.observationLosesGrant)canRequest=false;
      if(options.observationRotates)token='different token';
      return result;
    }
    if(opt?.method==='POST'||opt?.method==='PUT'){
      assert.ok(options.mutation&&typeof opt.body==='string');
      const input:unknown=JSON.parse(opt.body);writes.push(input);
      calls.push(opt.method+' '+url.pathname);
      const result=options.mutation(opt.method,url.pathname,input);
      if(options.mutationRotates)token="different token";
      return result;
    }
    assert.equal(opt?.method,'GET');assert.equal(opt?.body,undefined);
    calls.push(url.pathname+url.search);
    if(url.pathname===member)return Response.json([{...school,permissions:canRequest?['leave.request']:[]}],{headers:header});
    if(url.pathname===caps){
      if(options.capabilityUnavailable)return new Response(null,{status:503});
      if(options.capabilityRotates)token='different token';
      return Response.json({canRequest,canReview:false,canConfigure:false,schoolToday:'2026-12-02'},{headers:header});
    }
    assert.ok(url.pathname.startsWith(exact)&&url.search==='','no listing, reviewer, or write route is allowed');
    const target=url.pathname.slice(exact.length);
    return options.byReference?.(target)??(target===ref?Response.json(item,{headers:header}):new Response(null,{status:404,headers:header}));
  };
  function load(file:string):Record<string,unknown>{
    const cached=modules.get(file);if(cached)return cached;
    const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,
        esModuleInterop:true,ignoreDeprecations:'6.0'}});
    assert.deepEqual(diagnostics,[]);
    const module={exports:{}};modules.set(file,module.exports);
    const locate=(name:string):unknown=>{
      if(name==='server-only')return {};
      if(name==='next/navigation')return {notFound:()=>{throw denied;},redirect:(path:string)=>{throw new Navigation(path);}};
      if(name==='next/headers')return {headers:async()=>new Headers(requestOrigin?{origin:requestOrigin}:{})};
      if(name.endsWith('/homework/frame'))return {HomeworkFrame:({children}:{children:ReactNode})=>children};
      if(name.endsWith('/print-controls'))return {RevalidatePrivatePage:()=>null};
      if(name.endsWith('.module.css'))return {};
      if(name==='./forms')return {StaffLeaveDraftForm:()=>null,StaffLeaveWithdrawalForm:()=>null};
      if(!name.startsWith('.'))return external(name);
      const path=resolve(dirname(file),name);
      if(path===resolve(web,'lib/auth'))return {sessionToken:async()=>token,key:()=>secret,appOrigin:()=>app};
      return load([path,path+'.ts',path+'.tsx'].find(existsSync)??path);
    };
    compileFunction(outputText,['require','module','exports','fetch','process'],{filename:file})(
      locate,module,module.exports,fetchFixture,{env:{EDUVERSE_API_ORIGIN:origin}});
    return module.exports;
  }
  const dir=resolve(web,'app/workspace/[schoolId]/my-staff-leave');
  const action=load(resolve(dir,'reference-action.ts')) as typeof import('../app/workspace/[schoolId]/my-staff-leave/reference-action.ts');
  const page=load(resolve(dir,'page.tsx')) as typeof import('../app/workspace/[schoolId]/my-staff-leave/page.tsx');
  const selection=load(resolve(web,'lib/my-staff-leave-ticket.ts')) as typeof import('../lib/my-staff-leave-ticket.ts');
  const confirm=load(resolve(dir,'actions.ts')) as typeof import('../app/workspace/[schoolId]/my-staff-leave/actions.ts');
  return {calls,writes,observations,
    async seal(review:Parameters<typeof selection.sealMyStaffLeave>[3]){return selection.sealMyStaffLeave(secret,token,school.id,review);},
    async confirm(selection:string){return confirm.confirmMyStaffLeave({school:school.id,selection,confirmed:true});},
    async observe(selection:string,schoolId=school.id){return confirm.checkRecordedMyStaffLeave({school:schoolId,selection});},
    origin:(v:string)=>{requestOrigin=v;},deny:()=>{canRequest=false;},rotate:()=>{token='different token';},
    async open(values:string[],schoolId=school.id){
      const data=new FormData();
      for(const v of values)data.append('reference',v);
      try{await action.openKnownOwnLeave(schoolId,data);assert.fail('expected navigation');}
      catch(e){if(e instanceof Navigation)return e.target;throw e;}
    },
    async render(href=base,schoolId=school.id){
      const q=Object.fromEntries(new URL(href,app).searchParams);
      return renderToStaticMarkup(await page.default({params:Promise.resolve({schoolId}),searchParams:Promise.resolve(q)}));
    }};
}
function knownHref(html:string){
  const href=html.match(/href="([^"]+)">Check a known request reference<\/a>/)?.[1];
  assert.ok(href);return href;
}

test('an own known reference can be submitted privately and reads only the established exact owner-protected GET',async()=>{
  const f=fixture();
  const form=await f.render(knownHref(await f.render()));
  assert.match(form,/aria-label="Check my exact leave reference"/);
  assert.match(form,/name="reference"/);
  assert.doesNotMatch(form,/method="get"|Synthetic category/);
  assert.deepEqual(f.calls,[member,caps,member,caps]);
  f.calls.length=0;
  const href=await f.open([' '+ref.toUpperCase()+' ']);
  assert.equal(new URL(href,app).pathname,base);
  assert.deepEqual([...new URL(href,app).searchParams.keys()],['selection']);
  assert.ok(!href.includes(ref));
  assert.deepEqual(f.calls,[member,caps]);
  f.calls.length=0;
  const output=await f.render(href);
  assert.deepEqual(f.calls,[member,caps,exact+ref]);
  assert.match(output,/Synthetic category/);
  assert.match(output,/Approved/);
  assert.match(output,/2026-12-03/);
  assert.doesNotMatch(output,/Confirm withdrawal|Review withdrawal|Staff label|Medical|No requests are available/);
});

test('unknown or another request is indistinguishable, does not fall back, and can only retry the same selection',async()=>{
  for(const candidate of [id(12),id(13)]){
    const f=fixture(),href=await f.open([candidate]),output=await f.render(href);
    assert.deepEqual(f.calls,[member,caps,member,caps,exact+candidate]);
    assert.ok(!href.includes(candidate)&&!output.includes(candidate));
    assert.ok(output.includes('href="'+href+'">Check this reference again</a>'));
    assert.match(output,/could not be verified in your current workspace/);
    assert.doesNotMatch(output,/No requests are available|Approved|Synthetic category|Review withdrawal/);
  }
});

test('malformed/duplicate input, cross origin, lost authority, or rotated session cannot read an exact request',async()=>{
  for(const invalid of [[],['invalid'],[ref,ref]]){
    const f=fixture(),output=await f.render(await f.open(invalid));
    assert.deepEqual(f.calls,[member,caps,member,caps]);
    assert.match(output,/Enter one full request reference/);
  }
  const origin=fixture();origin.origin('https://cross.test');
  await assert.rejects(origin.open([ref]),error=>error===denied);
  assert.deepEqual(origin.calls,[]);
  const revoked=fixture(),url=await revoked.open([ref]);revoked.deny();
  await assert.rejects(revoked.render(url),error=>error===denied);
  assert.deepEqual(revoked.calls,[member,caps,member,caps]);
  const rotated=fixture(),stale=await rotated.open([ref]);rotated.rotate();
  await assert.rejects(rotated.render(stale),error=>error===denied);
  assert.deepEqual(rotated.calls,[member,caps,member,caps]);
});

test('mismatched, partial, ranged or nonprivate own decision responses never render a detail',async()=>{
  for(const byReference of [
    ()=>Response.json({...item,id:id(99)},{headers:header}),
    ()=>Response.json(item,{status:206,headers:header}),
    ()=>Response.json(item,{headers:{...header,'Content-Range':'items 0-0/2'}}),
    ()=>Response.json(item),
    ()=>new Response('not JSON',{headers:{...header,'Content-Type':'application/json'}}),
  ]){
    const f=fixture({byReference}),html=await f.render(await f.open([ref]));
    assert.match(html,/Request not verified/);
    assert.doesNotMatch(html,/Approved|Synthetic category|Leave request details/);
    assert.equal(f.calls.filter(x=>x===exact+ref).length,1);
  }
  const pending=fixture({byReference:()=>Response.json({...item,state:'PENDING',revision:0},{headers:header})});
  const output=await pending.render(await pending.open([ref]));
  assert.match(output,/Pending review/);
  assert.doesNotMatch(output,/Review withdrawal|Confirm withdrawal/);
});

const createReview={kind:'submit-review',category:item.categoryId,operation:id(21),startsOn:item.startsOn,endsOn:item.endsOn} as const;
const pending={...item,state:'PENDING',revision:0};
const withdrawReview={kind:'withdraw-review',leave:ref,revision:1} as const;
const withdrawn={...item,state:'WITHDRAWN',revision:2};
const jsonHeader={'Content-Type':'application/json; charset=utf-8',...header};
function observationTicket(result:Awaited<ReturnType<ReturnType<typeof fixture>['confirm']>>){
  assert.equal(result.kind,'uncertain');
  assert.ok(result.kind==='uncertain'&&result.observation);
  assert.equal(result.message,'We could not verify the result. Do not resend. Check this exact recorded request only.');
  return result.observation;
}
const uncertainMutation=()=>Response.json(pending,{status:201,headers:{...jsonHeader,'Content-Range':'items 0-0/2'}});
const malformedHeaders: Record<string, string>[]=[
  {'Cache-Control':'no-store','Content-Type':'text/html'},
  {'Cache-Control':'no-store','Content-Type':'application/json; charset=utf-8, text/html'},
  {'Cache-Control':'no-store','Content-Range':'items 0-0/2'},
  {'Cache-Control':'private'},
  {'Cache-Control':'private="x,no-store,y"'},
  {'Cache-Control':'no-store="field"'},
];

test('leave submission refuses misleading successful responses, without a fallback write or success link',async()=>{
  const rejected=[
    ...malformedHeaders.map(headers=>()=>Response.json(pending,{status:201,headers})),
    ()=>Response.json(pending,{status:202,headers:jsonHeader}),
    ()=>Response.json(pending,{status:206,headers:jsonHeader}),
    ()=>Response.json(item,{status:201,headers:jsonHeader}),
    ()=>Response.json({...pending,categoryId:id(91)},{status:201,headers:jsonHeader}),
    ()=>new Response('not JSON',{status:201,headers:jsonHeader}),
  ];
  for(const bad of rejected){
    const f=fixture({mutation:bad});
    observationTicket(await f.confirm(await f.seal(createReview)));
    assert.deepEqual(f.calls,[member,caps,'POST '+exact.slice(0,-1)]);
    assert.deepEqual(f.writes,[{categoryId:item.categoryId,operationId:createReview.operation,startsOn:item.startsOn,endsOn:item.endsOn}]);
  }
});

test('uncertain submission observes the same sealed exact operation, does not resend or infer causation',async()=>{
  const f=fixture({mutation:()=>Response.json(pending,{status:201,headers:{...jsonHeader,'Content-Range':'items 0-0/2'}}),
    observation:()=>Response.json(item,{headers:jsonHeader})});
  const ticket=await f.seal(createReview);
  assert.deepEqual(await f.observe(ticket),{kind:'denied'});
  const observation=observationTicket(await f.confirm(ticket));
  assert.notEqual(ticket,observation);
  assert.equal((await f.confirm(observation)).kind,'denied');
  assert.equal(f.writes.length,1);assert.equal(f.observations.length,0);
  const result=await f.observe(observation);
  assert.equal(result.kind,'found');
  if(result.kind==='found'){
    assert.equal(result.state,'APPROVED');assert.equal(result.revision,1);
    assert.equal(new URL(result.url,app).pathname,base);
    assert.ok(!result.url.includes(ref)&&!result.url.includes(createReview.operation));
  }
  assert.deepEqual(f.observations,f.writes);
  assert.deepEqual(f.calls,[member,caps,'POST '+exact.slice(0,-1),member,caps,'POST '+exact+'recorded-observation',member,caps]);
  assert.equal(f.writes.length,1);
});
test('exact recorded observation requires strict complete private seven fields, exact category and dates, no extra or duplicate data',async()=>{
  for(const observation of [
    ()=>new Response(null,{status:404,headers:header}),
    ()=>new Response('not empty',{status:404,headers:header}),
    ()=>new Response(null,{status:404,headers:{'Cache-Control':'public'}}),
    ()=>Response.json(item),
    ()=>Response.json(item,{status:206,headers:jsonHeader}),
    ()=>Response.json({...item,staffLabel:'not returned'},{headers:jsonHeader}),
    ()=>Response.json({...item,categoryId:id(91)},{headers:jsonHeader}),
    ()=>Response.json({...item,endsOn:'2026-12-04'},{headers:jsonHeader}),
    ()=>Response.json(item,{headers:{...jsonHeader,'Cache-Control':'no-store, public'}}),
    ()=>new Response(JSON.stringify(item).replace('"revision":1','"revision":1,"revision":1'),{headers:jsonHeader}),
  ]){
    const f=fixture({observation,mutation:uncertainMutation});const selection=observationTicket(await f.confirm(await f.seal(createReview)));
    assert.deepEqual(await f.observe(selection),{kind:'unavailable'});
    assert.equal(f.writes.length,1);assert.equal(f.observations.length,1);
  }
});
test('exact observation denies wrong ticket, lost literal grant, rotated session and cross origin without exposing any locator',async()=>{
  const valid=()=>Response.json(item,{headers:jsonHeader});
  for(const mode of ['deny','rotate','late-deny','late-rotate','origin','wrong-school','wrong-kind'] as const){
    const f=fixture({mutation:uncertainMutation,observation:valid,observationLosesGrant:mode==='late-deny',observationRotates:mode==='late-rotate'});
    const ticket=mode==='wrong-kind'?await f.seal(withdrawReview):observationTicket(await f.confirm(await f.seal(createReview)));
    if(mode==='deny')f.deny();
    if(mode==='rotate')f.rotate();
    if(mode==='origin')f.origin('https://cross.test');
    const result=await f.observe(ticket,mode==='wrong-school'?id(90):school.id);
    assert.deepEqual(result,{kind:'denied'});assert.equal(f.writes.length,mode==='wrong-kind'?0:1);
    assert.equal(f.observations.length,mode.startsWith('late-')?1:0);
  }
});
test('pre-dispatch unavailability and session rotation cannot mint an observation or submit a request',async()=>{
  for(const mode of ['capabilityUnavailable','capabilityRotates'] as const){
    const f=fixture({[mode]:true,mutation:uncertainMutation});
    const ticket=await f.seal(createReview),result=await f.confirm(ticket);
    assert.ok(result.kind==='error'||result.kind==='denied');
    assert.equal(f.writes.length,0);assert.deepEqual(await f.observe(ticket),{kind:'denied'});
  }
  for(const mutation of [uncertainMutation,()=>Response.json(pending,{status:201,headers:jsonHeader})]){
    const f=fixture({mutation,mutationRotates:true});
    assert.equal((await f.confirm(await f.seal(createReview))).kind,'denied');
    assert.equal(f.writes.length,1);
  }
});
test('definitive point authorization loss retires the observation while empty private 404 remains unresolved',async()=>{
  for(const status of [401,403,404]){
    const f=fixture({mutation:uncertainMutation,observation:()=>new Response(null,{status,headers:header})});
    const ticket=observationTicket(await f.confirm(await f.seal(createReview)));
    assert.deepEqual(await f.observe(ticket),{kind:status===404?'unavailable':'denied'});
    assert.equal(f.writes.length,1);assert.equal(f.observations.length,1);
  }
});
test('a complete canonical newly created leave stays confirmed',async()=>{
  const f=fixture({mutation:()=>Response.json(pending,{status:201,headers:jsonHeader})});
  const result=await f.confirm(await f.seal(createReview));
  assert.equal(result.kind,'success');
  if(result.kind==='success'){
    assert.equal(new URL(result.url,app).pathname,base);
    assert.equal(result.message,'Leave request recorded. Check its current status.');
  }
  assert.deepEqual(f.calls,[member,caps,'POST '+exact.slice(0,-1)]);
});

test('ambiguous withdrawal reads at most the exact request once and never claims success from an incomplete read',async()=>{
  for(const byReference of [
    ...malformedHeaders.map(headers=>()=>Response.json(withdrawn,{headers})),
    ()=>Response.json(withdrawn,{status:206,headers:jsonHeader}),
    ()=>Response.json({...withdrawn,id:id(99)},{headers:jsonHeader}),
    ()=>Response.json({...withdrawn,revision:3},{headers:jsonHeader}),
  ]){
    const f=fixture({mutation:()=>Response.json(withdrawn,{headers:{...jsonHeader,'Content-Type':'text/plain'}}),byReference});
    assert.deepEqual(await f.confirm(await f.seal(withdrawReview)),{
      kind:'uncertain',message:'We could not verify the withdrawal. Check the current request without resending.',
    });
    assert.deepEqual(f.calls,[member,caps,'PUT '+exact+ref+'/withdrawal',exact+ref]);
    assert.deepEqual(f.writes,[{expectedRevision:1}]);
  }
});

test('withdrawal retains canonical direct success and distinguishes exact readback from definitive denial',async()=>{
  for(const viaReadback of [false,true]){
    const f=fixture({mutation:()=>Response.json(withdrawn,{status:viaReadback?202:200,headers:jsonHeader}),
      byReference:()=>Response.json(withdrawn,{headers:jsonHeader})});
    assert.equal((await f.confirm(await f.seal(withdrawReview))).kind,'success');
    assert.deepEqual(f.calls,[member,caps,'PUT '+exact+ref+'/withdrawal',...(viaReadback?[exact+ref]:[])]);
  }
  const f=fixture({mutation:()=>new Response(null,{status:403})});
  assert.equal((await f.confirm(await f.seal(withdrawReview))).kind,'denied');
  assert.deepEqual(f.calls,[member,caps,'PUT '+exact+ref+'/withdrawal']);
});

test('a definitive stale withdrawal is not reclassified by a temporary readback failure',async()=>{
  const f=fixture({mutation:()=>new Response(null,{status:409}),byReference:()=>new Response(null,{status:503})});
  assert.deepEqual(await f.confirm(await f.seal(withdrawReview)),{
    kind:'denied',message:'The leave request changed before withdrawal. Reopen it to check its latest status.',
  });
  assert.deepEqual(f.calls,[member,caps,'PUT '+exact+ref+'/withdrawal',exact+ref]);
  assert.deepEqual(f.writes,[{expectedRevision:1}]);
  const deniedRead=fixture({mutation:()=>new Response(null,{status:409}),byReference:()=>new Response(null,{status:403})});
  assert.deepEqual(await deniedRead.confirm(await deniedRead.seal(withdrawReview)),{
    kind:'denied',message:'This request or category is not available in your school workspace.',
  });
  assert.deepEqual(deniedRead.calls,[member,caps,'PUT '+exact+ref+'/withdrawal',exact+ref]);
});

type Outcome=Awaited<ReturnType<typeof import('../app/workspace/[schoolId]/my-staff-leave/actions.ts').confirmMyStaffLeave>>;
type Observation=Awaited<ReturnType<typeof import('../app/workspace/[schoolId]/my-staff-leave/actions.ts').checkRecordedMyStaffLeave>>;
type ConfirmationProps={school:string;selection:string;readbackUrl?:string;onRetire?:()=>void};
function controls(tree:ReactNode):ReactElement<Record<string,unknown>>[]{
  return Children.toArray(tree).flatMap(child=>isValidElement<Record<string,unknown>>(child)?
    [child,...controls(child.props.children as ReactNode)]:[]);
}
function confirmationFixture(){
  const values:unknown[]=[],refs:{current:unknown}[]=[],effects:{deps:unknown[];cleanup?:()=>void}[]=[];
  const pending:Promise<void>[]=[],commits:(()=>void)[]=[],writes:unknown[]=[],reads:unknown[]=[];
  let valueIndex=0,refIndex=0,effectIndex=0;
  let finishWrite:(result:Outcome)=>void=()=>assert.fail('No pending write');
  let finishRead:(result:Observation)=>void=()=>assert.fail('No pending observation');
  const source=resolve(web,'app/workspace/[schoolId]/my-staff-leave/forms.tsx');
  const {outputText,diagnostics}=ts.transpileModule(readFileSync(source,'utf8'),{fileName:source,reportDiagnostics:true,
    compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,ignoreDeprecations:'6.0'}});
  assert.deepEqual(diagnostics,[]);
  const mod={exports:{}};
  compileFunction(outputText,['require','module','exports'],{filename:source})((name:string)=>{
    if(name==='react')return{
      useRef:(initial:unknown)=>refs[refIndex++]??(refs[refIndex-1]={current:initial}),
      useState:(initial:unknown)=>{
        const i=valueIndex++;if(!(i in values))values[i]=initial;
        return [values[i],(next:unknown)=>{values[i]=typeof next==='function'?next(values[i]):next;}];
      },
      useLayoutEffect:(effect:()=>void|(()=>void),deps:unknown[])=>{
        const i=effectIndex++,previous=effects[i];
        if(!previous||deps.some((value,j)=>!Object.is(value,previous.deps[j])))commits.push(()=>{
          previous?.cleanup?.();const cleanup=effect();effects[i]={deps,cleanup:typeof cleanup==='function'?cleanup:undefined};
        });
      },
      useSyncExternalStore:(_:unknown,snapshot:()=>boolean)=>snapshot(),
      useTransition:()=>[false,(work:()=>Promise<void>)=>pending.push(work())],
    };
    if(name==='./actions')return{
      confirmMyStaffLeave:(input:unknown)=>{writes.push(input);return new Promise<Outcome>(resolve=>{finishWrite=resolve;});},
      checkRecordedMyStaffLeave:(input:unknown)=>{reads.push(input);return new Promise<Observation>(resolve=>{finishRead=resolve;});},
    };
    if(name.endsWith('.module.css'))return {};
    if(name.endsWith('/my-staff-leave-contracts'))return external(resolve(web,'lib/my-staff-leave-contracts.ts'));
    return external(name);
  },mod,mod.exports);
  const forms=mod.exports as typeof import('../app/workspace/[schoolId]/my-staff-leave/forms.tsx');
  const child=forms.StaffLeaveWithdrawalForm({school:school.id,selection:'synthetic',readbackUrl:'/synthetic'});
  const component=child.type as (props:ConfirmationProps)=>ReactNode;
  function render(props:ConfirmationProps){
    valueIndex=0;refIndex=0;effectIndex=0;
    const tree=component(props),nodes=controls(tree);
    for(const commit of commits.splice(0))commit();
    const onSubmit=nodes.find(x=>x.type==='form')?.props.onSubmit as ((event:{preventDefault():void})=>void)|undefined;
    const onChange=nodes.find(x=>x.type==='input')?.props.onChange as ((event:{target:{checked:boolean}})=>void)|undefined;
    const check=nodes.find(x=>x.type==='button'&&x.props.children==='Check exact recorded request only')?.props.onClick as (()=>void)|undefined;
    return {tree,check,submit:onSubmit?()=>onSubmit({preventDefault(){}}):undefined,confirm:onChange?()=>onChange({target:{checked:true}}):undefined};
  }
  return{render,writes,reads,
    async settleWrite(result:Outcome){finishWrite(result);await pending.shift();},
    async settleRead(result:Observation){finishRead(result);await pending.shift();},
  };
}
test('a mounted changed school or selection can never dispatch the former confirmed ticket',()=>{
  for(const changed of [{school:id(99),selection:'first'},{school:school.id,selection:'second'}]){
    const f=confirmationFixture(),props={school:school.id,selection:'first'};
    f.render(props).confirm!();const previous=f.render(props);
    const changedView=f.render(changed);
    assert.equal(changedView.submit,undefined);
    previous.submit!();assert.deepEqual(f.writes,[]);
    assert.equal(f.render(props).submit,undefined,'restoring old props cannot resurrect the confirmation');
  }
});
test('intentional retirement keeps the exact observation but changed review props retire it and discard late receipt',async()=>{
  const f=confirmationFixture(),props={school:school.id,selection:'first'};
  f.render(props).confirm!();const previous=f.render(props);previous.submit!();
  await f.settleWrite({kind:'uncertain',message:'unknown',observation:'observed-only'});
  const retired={...props,selection:''};
  const recovery=f.render(retired);
  assert.ok(recovery.check);previous.submit!();assert.equal(f.writes.length,1);
  recovery.check!();assert.deepEqual(f.reads,[{school:school.id,selection:'observed-only'}]);
  assert.equal(f.render({...retired,selection:'different'}).check,undefined);
  await f.settleRead({kind:'found',url:'/old-private',state:'PENDING',revision:0});
  recovery.check!();assert.equal(f.reads.length,1);
  assert.doesNotMatch(renderToStaticMarkup(f.render(retired).tree),/old-private|Check exact recorded request only/);
});
test('a write result after a changed review cannot expose its old observation proof',async()=>{
  const f=confirmationFixture(),props={school:school.id,selection:'first'};
  f.render(props).confirm!();f.render(props).submit!();
  const changed={school:id(99),selection:'second'};
  f.render(changed);
  await f.settleWrite({kind:'uncertain',message:'unknown',observation:'old-private-ticket'});
  assert.equal(f.render(changed).check,undefined);assert.equal(f.render(props).check,undefined);
  assert.equal(f.writes.length,1);assert.equal(f.reads.length,0);
});

test('a definitive observation denial synchronously retires its old handler before any new render',async()=>{
  const f=confirmationFixture(),props={school:school.id,selection:'first'};
  f.render(props).confirm!();f.render(props).submit!();
  await f.settleWrite({kind:'uncertain',message:'unknown',observation:'observed-only'});
  const retired={...props,selection:''},recovery=f.render(retired);
  recovery.check!();await f.settleRead({kind:'denied'});
  recovery.check!();assert.equal(f.reads.length,1);
  assert.equal(f.render(retired).check,undefined);
  assert.equal(f.writes.length,1);
});
