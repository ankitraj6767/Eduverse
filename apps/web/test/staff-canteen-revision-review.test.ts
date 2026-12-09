import assert from 'node:assert/strict';
import {existsSync,readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {dirname,resolve} from 'node:path';
import test from 'node:test';
import {fileURLToPath} from 'node:url';
import {compileFunction} from 'node:vm';
import * as react from 'react';
import ts from 'typescript';
import type {CanteenSave} from '../app/workspace/[schoolId]/staff-canteen/actions.ts';

const web=fileURLToPath(new URL('../',import.meta.url)),external=createRequire(import.meta.url);
const folder=resolve(web,'app/workspace/[schoolId]/staff-canteen');
const school='cfec915e-9d06-4064-bf68-19cec8400001',categoryId='cfec915e-9d06-4064-bf68-19cec8400002';
const menuId='cfec915e-9d06-4064-bf68-19cec8400003',foreignMenu='cfec915e-9d06-4064-bf68-19cec8400004';
const origin='http://127.0.0.1:8080',token='synthetic-canteen-editor',member='/api/v1/me/schools';
const api='/api/v1/schools/'+school+'/canteen';
const context=api+'/categories/'+categoryId+'/context', exact=api+'/categories/'+categoryId+'/menus/'+menuId;
const category={id:categoryId,label:'Synthetic meals',enabled:true};
const draft={id:menuId,categoryLabel:category.label,servingOn:'2026-12-08',startsAt:'11:00',endsAt:'13:00',
  timezone:'Asia/Kolkata',foods:['Synthetic lunch'],state:'DRAFT' as const,revision:1};
const permissions=['canteen.read','canteen.menus.manage','canteen.menus.publish'];
type Reducer=(prior:CanteenSave,form:FormData)=>Promise<CanteenSave>;
type Element=react.ReactElement<Record<string,unknown>>;
const denied=new Error('Synthetic not found');

function childElements(node:unknown):Element[]{
  if(Array.isArray(node))return node.flatMap(childElements);
  if(!react.isValidElement<Record<string,unknown>>(node))return [];
  return [node,...childElements(node.props.children)];
}

function fixture({writeStatus=200,wrongReceipt=false,noWriteGrant=false,writeRange=false,writeMedia,actionsResponse}:{
  writeStatus?:number;wrongReceipt?:boolean;noWriteGrant?:boolean;writeRange?:boolean;writeMedia?:string|null;
  actionsResponse?:{status:200|206;range:boolean;afterWhole?:boolean};
}={}){
  let actionReads=0;
  const calls:{method:string;path:string;body:unknown}[]=[],modules=new Map<string,Record<string,unknown>>();
  let record:{state:'DRAFT'|'PUBLISHED'|'WITHDRAWN';revision:number}&Omit<typeof draft,'state'|'revision'>={...draft};
  let releaseWrite:()=>void=()=>assert.fail('write did not start');
  let enteredWrite:()=>void;
  const started=new Promise<void>(resolve=>{enteredWrite=resolve;});
  type Hooks={stateIndex:number; preview:boolean; values:unknown[]; reducer?:Reducer; context:unknown; ref?:{current:unknown}};
  let active:Hooks|undefined;
  const hooks={
    ...react,
    useSyncExternalStore:()=>true,
    useContext:()=>active?.context??null,
    useRef:(value:unknown)=>{
      assert.ok(active);
      return active.ref??={current:value};
    },
    useState:(initial:unknown)=>{
      assert.ok(active);
      const position=active.stateIndex++;
      if(!(position in active.values))active.values[position]=active.preview&&position===4
        ? {servingOn:draft.servingOn,startsAt:'11:30',endsAt:draft.endsAt,foods:draft.foods}:initial;
      const values=active.values;
      return [values[position],(next:unknown)=>{values[position]=next;}];
    },
    useActionState:(reducer:Reducer)=>{
      assert.ok(active);
      active.reducer=reducer;
      return [{kind:'idle'},()=>{},false];
    },
  };
  const fetchFixture:typeof fetch=async(url,options)=>{
    assert.ok(url instanceof URL);
    assert.equal(url.origin,origin);
    assert.equal(options?.cache,'no-store');
    assert.equal(new Headers(options?.headers).get('Authorization'),'Bearer '+token);
    const path=url.pathname;
    const body=typeof options?.body==='string'?JSON.parse(options.body) as Record<string,unknown>:undefined;
    calls.push({method:options?.method??'',path,body});
    if(path===member)return Response.json([{id:school,slug:'synthetic-school',displayName:'Synthetic school',
      permissions:noWriteGrant?permissions.slice(0,1):permissions}]);
    if(path===api+'/capabilities')return Response.json({canRead:true,canConfigureCategories:false,canDraft:!noWriteGrant,
      canPublish:!noWriteGrant,schoolToday:'2026-12-01',timezone:draft.timezone,guidance:'Synthetic names only'});
    if(path===context)return Response.json(category);
    if(path===exact+'/actions'){
      const count=++actionReads;
      return Response.json({canEdit:record.state==='DRAFT',canPublish:record.state==='DRAFT',
        canAbandon:record.state==='DRAFT',canWithdraw:record.state==='PUBLISHED'},
        actionsResponse&&(!actionsResponse.afterWhole||count>1)?{status:actionsResponse.status,
          headers:actionsResponse.range?{'content-range':'bytes 0-72/90'}:{}}:{});
    }
    if(options?.method==='GET'&&path===exact)return Response.json(record);
    assert.equal(options?.method,'PUT');
    assert.ok(path===exact||path===exact+'/state');
    if(body?.expectedRevision!==record.revision)return new Response(null,{status:409});
    const state=path===exact?record.state:body?.state;
    assert.ok(state==='DRAFT'||state==='PUBLISHED'||state==='WITHDRAWN');
    record={...record,state,revision:record.revision+1};
    if(state==='PUBLISHED'){
      const held=new Promise<void>(resolve=>{releaseWrite=resolve;});
      enteredWrite!();
      await held;
    }
    if(writeStatus!==200)return new Response(null,{status:writeStatus});
    const receipt={id:wrongReceipt?foreignMenu:menuId,state:record.state,revision:record.revision};
    if(writeMedia!==undefined){
      const headers=new Headers(writeMedia===null?{}:{'content-type':writeMedia});
      return new Response(new TextEncoder().encode(JSON.stringify(receipt)),{headers});
    }
    return Response.json(receipt,writeRange?{headers:{'content-range':'bytes 0-72/90'}}:{});
  };
  function load(file:string):Record<string,unknown>{
    const cached=modules.get(file);if(cached)return cached;
    const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,esModuleInterop:true,ignoreDeprecations:'6.0'}});
    assert.deepEqual(diagnostics,[]);
    const mod={exports:{}};modules.set(file,mod.exports);
    compileFunction(outputText,['require','module','exports','fetch','process'],{filename:file})((name:string)=>{
      if(name==='server-only'||name.endsWith('.module.css'))return {};
      if(name==='react')return hooks;
      if(name==='next/navigation')return {notFound:()=>{throw denied;},redirect:()=>{throw denied;}};
      if(name==='next/headers')return {headers:async()=>new Headers({origin})};
      if(!name.startsWith('.'))return external(name);
      const path=resolve(dirname(file),name);
      if(path===resolve(web,'lib/auth'))return {sessionToken:async()=>token,appOrigin:()=>origin};
      return load([path,path+'.ts',path+'.tsx'].find(existsSync)??path);
    },mod,mod.exports,fetchFixture,{env:{EDUVERSE_API_ORIGIN:origin}});
    return mod.exports;
  }
  async function bind(){
    const page=load(resolve(folder,'[categoryId]/[menuId]/page.tsx')) as typeof import('../app/workspace/[schoolId]/staff-canteen/[categoryId]/[menuId]/page.tsx');
    const client=load(resolve(folder,'forms.tsx'));
    const tree=await page.default({params:Promise.resolve({schoolId:school,categoryId,menuId}),searchParams:Promise.resolve({})});
    const nodes=childElements(tree);
    const coordinator=nodes.find(node=>node.type===client.CanteenExactMenuReview);
    const coordinatorHooks:Hooks={stateIndex:0,values:[],preview:false,context:null};
    const controls=nodes.filter(node=>node.type===client.CanteenTransitionForm||node.type===client.CanteenMenuDraftForm);
    function renderControls(){
      let shared:unknown=null, banner:unknown;
      if(coordinator){
        active=coordinatorHooks;
        active.stateIndex=0;
        const boundary=(coordinator.type as (props:Element['props'])=>Element)(coordinator.props);
        active=undefined;
        shared=boundary.props.value;
        banner=childElements(boundary).filter(node=>node.type==='p').map(node=>node.props.children);
        assert.ok(shared);
      }
      const rendered=controls.map(control=>{
        active={stateIndex:0,values:[],preview:control.type===client.CanteenMenuDraftForm,context:shared};
        const view=(control.type as (props:Element['props'])=>react.ReactNode)(control.props);
        const reducer=active.reducer;
        active=undefined;
        assert.ok(reducer);
        const fieldset=childElements(view).find(node=>node.type==='fieldset');
        assert.ok(fieldset);
        return {target:control.props.target??'EDIT',reducer,disabled:fieldset.props.disabled};
      });
      return {rendered,banner};
    }
    const {rendered}=renderControls();
    return {reducers:new Map(rendered.map(({target,reducer})=>[target,reducer])), coordinatorKey:coordinator?.key,renderControls};
  }
  return {calls,bind,started,release:()=>releaseWrite()};
}
function form(target?:string,confirmed=true){
  const data=new FormData();
  if(confirmed)data.set('confirmed','yes');
  if(target)data.set('target',target);
  return data;
}

test('a pending or settled publication must not leave stale sibling reviews able to call the server',async()=>{
  const f=fixture(),{reducers,renderControls,coordinatorKey}=await f.bind();
  assert.deepEqual([...reducers.keys()],['PUBLISHED','WITHDRAWN','EDIT']);
  const publish=reducers.get('PUBLISHED')!,abandon=reducers.get('WITHDRAWN')!,edit=reducers.get('EDIT')!;
  const initial:CanteenSave={kind:'idle'};
  const publishing=publish(initial,form('PUBLISHED'));
  await f.started;
  const pendingCalls=f.calls.length;
  const pendingControls=renderControls();
  const [abandoned,edited]=await Promise.all([abandon(initial,form('WITHDRAWN')),edit(initial,form())]);
  f.release();
  const saved=await publishing;
  assert.equal(saved.kind,'saved');
  assert.deepEqual(saved.receipt,{id:menuId,revision:2,state:'PUBLISHED'});
  assert.equal(f.calls.length,pendingCalls,'stale sibling review must not reach an action server while publication is pending');
  assert.deepEqual([abandoned,edited],[initial,initial]);
  assert.ok(pendingControls.rendered.every(control=>control.disabled));
  assert.match(String(pendingControls.banner),/Other actions on this revision are paused/);
  assert.equal(coordinatorKey,[school,categoryId,menuId,1].join(':'));
  assert.ok(renderControls().rendered.every(control=>control.disabled));
  assert.match(String(renderControls().banner),/details below are from before the action/);
  assert.equal(await publish(saved,form('PUBLISHED')),saved,'a queued old confirmation cannot replace a successful receipt');
  assert.equal(await abandon(initial,form('WITHDRAWN')),initial);
  assert.equal(f.calls.length,pendingCalls,'settled old revision must not make another request');
  assert.deepEqual(f.calls.filter(({method})=>method==='PUT'),[{method:'PUT',path:exact+'/state',
    body:{state:'PUBLISHED',expectedRevision:1}}]);
  const next=await f.bind();
  assert.deepEqual([...next.reducers.keys()],['WITHDRAWN']);
  assert.equal(next.coordinatorKey,[school,categoryId,menuId,2].join(':'));
  assert.equal(next.renderControls().rendered[0]?.disabled,false);
  assert.equal((await next.reducers.get('WITHDRAWN')!(initial,form('WITHDRAWN'))).kind,'saved');
  assert.equal(f.calls.filter(({method})=>method==='PUT').at(-1)?.path,exact+'/state');
});

test('an unknown or mismatched outcome pauses sibling actions and shows no receipt',async()=>{
  for(const options of [{writeStatus:502},{wrongReceipt:true}]){
    const f=fixture(options),review=await f.bind(),initial:CanteenSave={kind:'idle'};
    const pending=review.reducers.get('PUBLISHED')!(initial,form('PUBLISHED'));
    await f.started;
    f.release();
    const result=await pending;
    assert.equal(result.kind,'uncertain');
    assert.equal(result.receipt,undefined);
    const count=f.calls.length;
    assert.ok(review.renderControls().rendered.every(control=>control.disabled));
    assert.equal(await review.reducers.get('WITHDRAWN')!(initial,form('WITHDRAWN')),initial);
    assert.equal(await review.reducers.get('PUBLISHED')!(result,form('PUBLISHED')),result);
    assert.equal(f.calls.length,count);
    assert.equal(f.calls.filter(({method})=>method==='PUT').length,1);
  }
});

test('an invalid preflight does not disable other legitimate controls; a current read-only account has none',async()=>{
  const f=fixture(),review=await f.bind(),initial:CanteenSave={kind:'idle'};
  const initialCalls=f.calls.length;
  const result=await review.reducers.get('PUBLISHED')!(initial,form('PUBLISHED',false));
  assert.equal(result.kind,'invalid');
  assert.equal(f.calls.length,initialCalls);
  assert.ok(review.renderControls().rendered.every(control=>!control.disabled));
  const checked=await review.reducers.get('WITHDRAWN')!(initial,form('WITHDRAWN'));
  assert.deepEqual(checked.receipt,{id:menuId,revision:2,state:'WITHDRAWN'});
  const readOnly=fixture({noWriteGrant:true});
  const reader=await readOnly.bind();
  assert.equal(reader.reducers.size,0);
  assert.equal(reader.coordinatorKey,undefined);
  assert.deepEqual(readOnly.calls.map(({method,path})=>[method,path]),
    [['GET',member],['GET',api+'/capabilities'],['GET',context],['GET',exact]]);
});

test('an incomplete exact action read cannot offer or reach a menu mutation',async()=>{
  for(const response of [{status:206,range:false},{status:200,range:true}] as const){
    const initial=fixture({actionsResponse:response});
    await assert.rejects(initial.bind(),/Incomplete canteen response/);
    assert.equal(initial.calls.filter(({method})=>method==='PUT').length,0);
    const fresh=fixture({actionsResponse:{...response,afterWhole:true}});
    const review=await fresh.bind();
    const publish=review.reducers.get('PUBLISHED')!;
    const result=await publish({kind:'idle'},form('PUBLISHED'));
    assert.notEqual(result.kind,'saved');
    assert.equal(result.receipt,undefined);
    assert.equal(fresh.calls.filter(({method})=>method==='PUT').length,0);
  }
});

test('a schema-valid ranged edit or state response is uncertain, not a receipt or a second write',async()=>{
  for(const target of ['EDIT','WITHDRAWN','PUBLISHED']){
    const f=fixture({writeRange:true}),review=await f.bind(),initial:CanteenSave={kind:'idle'};
    const action=review.reducers.get(target)!;
    const exactForm=form(target==='EDIT'?undefined:target);
    const pending=action(initial,exactForm);
    if(target==='PUBLISHED'){
      await f.started;
      f.release();
    }
    const result=await pending;
    assert.equal(result.kind,'uncertain');
    assert.equal(result.receipt,undefined);
    assert.ok(review.renderControls().rendered.every(control=>control.disabled));
    assert.equal(await action(result,exactForm),result);
    const writes=f.calls.filter(({method})=>method==='PUT');
    assert.equal(writes.length,1);
    assert.equal(writes[0]?.path,target==='EDIT'?exact:exact+'/state');
  }
});

test('a committed transition without one exact JSON media type is unconfirmed and the old review cannot repeat it',async()=>{
  for(const target of ['PUBLISHED','WITHDRAWN']){
    for(const writeMedia of ['text/html',null,'application/problem+json','application/json; charset=utf-8, text/html']){
      const f=fixture({writeMedia}),review=await f.bind(),initial:CanteenSave={kind:'idle'};
      const action=review.reducers.get(target)!;
      const pending=action(initial,form(target));
      if(target==='PUBLISHED'){
        await f.started;
        f.release();
      }
      const result=await pending;
      assert.equal(result.kind,'uncertain',String(writeMedia));
      assert.equal(result.receipt,undefined);
      const count=f.calls.length;
      assert.ok(review.renderControls().rendered.every(control=>control.disabled));
      assert.equal(await action(result,form(target)),result);
      assert.equal(f.calls.length,count);
      assert.deepEqual(f.calls.filter(({method})=>method==='PUT'),[{method:'PUT',path:exact+'/state',
        body:{state:target,expectedRevision:1}}]);

      const refreshed=await f.bind();
      assert.deepEqual([...refreshed.reducers.keys()],target==='PUBLISHED'?['WITHDRAWN']:[]);
      assert.equal(f.calls.filter(({method})=>method==='PUT').length,1,'fresh read observes committed state without replay');
    }
  }
});

test('a complete parameterized application/json transition confirms the exact receipt',async()=>{
  const f=fixture({writeMedia:'Application/JSON; charset=UTF-8'}),review=await f.bind();
  const result=await review.reducers.get('WITHDRAWN')!({kind:'idle'},form('WITHDRAWN'));
  assert.equal(result.kind,'saved');
  assert.deepEqual(result.receipt,{id:menuId,state:'WITHDRAWN',revision:2});
  assert.deepEqual(f.calls.filter(({method})=>method==='PUT'),[{method:'PUT',path:exact+'/state',
    body:{state:'WITHDRAWN',expectedRevision:1}}]);
});
