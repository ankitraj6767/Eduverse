import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { resolve } from 'node:path';
import { test } from 'node:test';
import { fileURLToPath } from 'node:url';
import { compileFunction } from 'node:vm';
import { renderToStaticMarkup } from 'react-dom/server';
import ts from 'typescript';
import type { SyntheticSlotResult } from '../app/workspace/[schoolId]/admissions/[caseId]/test-documents/actions.ts';

const web=fileURLToPath(new URL('../',import.meta.url)),requireModule=createRequire(import.meta.url);
const scope='app/workspace/[schoolId]/admissions/[caseId]/test-documents';
const id=(n:number)=>'c4ec523b-f5cb-4750-9ebf-'+String(n).padStart(12,'0');
const schoolId=id(1),admission=id(2),slot=id(3),token='synthetic-configurator';
const documentsUrl='/workspace/'+schoolId+'/admissions/'+admission+'/test-documents';
const intent='/api/v1/schools/'+schoolId+'/admission-cases/'+admission+'/document-intents';
const idle:SyntheticSlotResult={kind:'idle',message:''};
const router=requireModule('next/navigation') as typeof import('next/navigation');
const browserRouter=requireModule('next/dist/client/components/unstable-rethrow.browser.js') as
  Pick<typeof import('next/navigation'),'unstable_rethrow'>;
const {isRedirectError}=requireModule('next/dist/client/components/redirect-error.js') as typeof import('next/dist/client/components/redirect-error');
const redirectTools=requireModule('next/dist/client/components/redirect.js') as typeof import('next/dist/client/components/redirect');

class FixtureApiError extends Error {
  readonly status:number;
  constructor(status:number){super('Synthetic API refusal');this.status=status;}
}
function formFields(isConfirmed=true){
  const form=new FormData();
  form.set('label','Fictional internal test slot');
  if(isConfirmed)form.set('synthetic','yes');
  return form;
}

function fixture(reply:()=>Response,params:{browserLost?:boolean;caseDenied?:boolean;hydrated?:boolean;caseListAfter?:string}={}){
  const modules=new Map<string,unknown>();
  const calls:unknown[][]=[];
  let portalCalls=0,checks=0,viewState=idle;
  let dispatch:((prior:SyntheticSlotResult,fields:FormData)=>Promise<SyntheticSlotResult>)|undefined;
  function load(path:string):unknown{
    if(modules.has(path))return modules.get(path);
    const file=resolve(web,path);
    const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,ignoreDeprecations:'6.0'}});
    assert.deepEqual(diagnostics,[]);
    const module={exports:{}};
    const imports=(name:string):unknown=>{
      if(name==='server-only')return {};
      if(name==='next/navigation')return {...router,...browserRouter};
      if(name==='react'&&path===scope+'/slot-form.tsx')return {
        useSyncExternalStore:(_subscribe:unknown,client:()=>boolean,server:()=>boolean)=>params.hydrated===false?server():client(),
        useActionState:(handler:(p:unknown,f:FormData)=>Promise<SyntheticSlotResult>,initial:unknown)=>{
          const original=typeof initial==='string';
          dispatch=(prior,form)=>handler(original?prior.message:prior,form);
          return [original?viewState.message:viewState,()=>{},false];
        },
      };
      if(name==='./access')return {syntheticCase:async(school:string,caseId:string)=>{
        checks++;
        assert.deepEqual([school,caseId],[schoolId,admission]);
        if(params.caseDenied)router.notFound();
        return {school:{id:schoolId},caseId:admission,token,documentsUrl};
      }};
      if(name.endsWith('/lib/contracts'))return {schoolIdSchema:requireModule('zod').z.uuid()};
      if(name.endsWith('/admission-document-content-contracts')||name==='./admission-document-content-contracts')
        return load('lib/admission-document-content-contracts.ts');
      if(name.endsWith('/admission-document-content-api'))return load('lib/admission-document-content-api.ts');
      if(name==='./api'||name.endsWith('/api'))return {ApiError:FixtureApiError,
        response:async(path:string,access:string,body:unknown,method:string)=>{
          assert.deepEqual([path,access,body,method],[intent,token,{label:'Fictional internal test slot'},'POST']);
          calls.push([path,method,body]);
          const res=reply();
          if(!res.ok)throw new FixtureApiError(res.status);
          return res;
        }};
      if(name==='./actions')return {createSyntheticSlot:async(...args:Parameters<typeof import('../app/workspace/[schoolId]/admissions/[caseId]/test-documents/actions.ts').createSyntheticSlot>)=>{
        portalCalls++;
        if(params.browserLost)throw new TypeError('Private browser fetch detail');
        const server=load(scope+'/actions.ts') as typeof import('../app/workspace/[schoolId]/admissions/[caseId]/test-documents/actions.ts');
        return server.createSyntheticSlot(...args);
      }};
      return requireModule(name);
    };
    compileFunction(outputText,['require','module','exports'],{filename:file})(imports,module,module.exports);
    modules.set(path,module.exports);
    return module.exports;
  }
  const form=load(scope+'/slot-form.tsx') as typeof import('../app/workspace/[schoolId]/admissions/[caseId]/test-documents/slot-form.tsx');
  return {calls,portalCalls:()=>portalCalls,checks:()=>checks,render(state=idle){
    viewState=state;
    const tree=form.SyntheticSlotForm({school:schoolId,caseId:admission,documentsUrl,caseListAfter:params.caseListAfter});
    let prevented=false;
    tree.props.onSubmit?.({preventDefault:()=>{prevented=true;}});
    return {html:renderToStaticMarkup(tree),prevented,dispatch:dispatch!};
  }};
}

test('ambiguous create receipt or lost browser response blocks a second allocation and points to the exact case list',async()=>{
  for(const [reply,browserLost] of [
    [()=>Response.json({id:slot,state:'PENDING'},{status:202}),false],
    [()=>Response.json({id:slot,state:'SCANNING'},{status:201}),false],
    [()=>{throw new Error('Private support detail');},false],
    [()=>Response.json({id:slot,state:'PENDING'},{status:201}),true],
  ] as const){
    const f=fixture(reply,{browserLost});
    const before=f.render();
    const unknown=await before.dispatch(idle,formFields());
    assert.equal(unknown.kind,'unconfirmed');
    assert.equal(f.calls.length,browserLost?0:1);
    const locked=f.render(unknown);
    assert.equal(locked.prevented,true);
    assert.match(locked.html,/<fieldset disabled=""/);
    assert.match(locked.html,/<p id="test-slot-create-result" role="alert">The test slot could not be confirmed/);
    assert.ok(locked.html.includes('href="'+documentsUrl+'" aria-describedby="test-slot-create-result">Check this case’s slots</a>'));
    assert.doesNotMatch(locked.html,/Private browser fetch detail|Private support detail|Download|clean verdict/);
    assert.equal(await locked.dispatch(unknown,formFields()),unknown);
    assert.equal(f.portalCalls(),1);
    assert.equal(f.calls.length,browserLost?0:1);
  }
});
test('exact created receipt redirects to that slot; routine invalid or forbidden forms do not create a recovery bypass',async()=>{
  const f=fixture(()=>Response.json({id:slot,state:'PENDING'},{status:201}));
  const submitted=f.render();
  assert.equal((await submitted.dispatch(idle,formFields(false))).kind,'error');
  assert.equal(f.checks(),0);
  assert.equal(f.calls.length,0);
  await assert.rejects(submitted.dispatch(idle,formFields()),(error:unknown)=>
    isRedirectError(error)&&redirectTools.getURLFromRedirectError(error)===documentsUrl+'/'+slot);
  assert.equal(f.calls.length,1);
  const denied=fixture(()=>assert.fail('denied cases cannot allocate'),{caseDenied:true});
  await assert.rejects(denied.render().dispatch(idle,formFields()),/NEXT_HTTP_ERROR_FALLBACK;404/);
  assert.equal(denied.calls.length,0);
  const unavailable=fixture(()=>new Response(null,{status:403}));
  const result=await unavailable.render().dispatch(idle,formFields());
  assert.equal(result.kind,'error');
  assert.doesNotMatch(unavailable.render(result).html,/Check this case’s slots/);
  const prerender=fixture(()=>assert.fail('unhydrated form cannot send'),{hydrated:false}).render();
  assert.equal(prerender.prevented,true);
  assert.match(prerender.html,/<fieldset disabled=""/);
});

test('an exact create receipt preserves the originating admissions queue cursor',async()=>{
  const caseListAfter=id(12);
  const f=fixture(()=>Response.json({id:slot,state:'PENDING'},{status:201}),{caseListAfter});
  const created=documentsUrl+'/'+slot+'?caseListAfter='+caseListAfter;
  await assert.rejects(f.render().dispatch(idle,formFields()),(error:unknown)=>
    isRedirectError(error)&&redirectTools.getURLFromRedirectError(error)===created);
  assert.equal(f.calls.length,1);
  const denied=fixture(()=>assert.fail('no request may be sent with an invalid return context'),{caseListAfter:'malformed'});
  assert.equal((await denied.render().dispatch(idle,formFields())).kind,'error');
  assert.equal(denied.checks(),0);
  assert.deepEqual(denied.calls,[]);
});
