import assert from 'node:assert/strict';
import {existsSync,readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {dirname,resolve} from 'node:path';
import {test} from 'node:test';
import {fileURLToPath} from 'node:url';
import {compileFunction} from 'node:vm';
import {renderToStaticMarkup} from 'react-dom/server';
import ts from 'typescript';
import type {ChecklistAdminSave} from '../app/workspace/[schoolId]/operational-checklist-admin/actions.ts';

const web=fileURLToPath(new URL('../',import.meta.url)),external=createRequire(import.meta.url);
const school='e278c001-0000-4000-8000-000000000001',id='e278c001-0000-4000-8000-000000000002';
const day={id,kind:'CLOSING',day:'2026-12-02',templateVersion:1,state:'OPEN',revision:4,
  items:[{code:'NEXT_DAY_SETUP_READY',checked:true}]} as const;
const scope={school,kind:day.kind,day:day.day};
const datePath='/workspace/'+school+'/operational-checklists/CLOSING/'+day.day;
const input=new FormData();input.set('confirmed','yes');

function fixture(action:()=>Promise<ChecklistAdminSave>){
  const modules=new Map<string,Record<string,unknown>>();
  const calls:unknown[][]=[];
  let reducer:((state:ChecklistAdminSave,form:FormData)=>Promise<ChecklistAdminSave>)|undefined;
  let state:ChecklistAdminSave={kind:'idle'};
  function load(file:string):Record<string,unknown>{
    const cached=modules.get(file);if(cached)return cached;
    const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,target:ts.ScriptTarget.ES2022,jsx:ts.JsxEmit.ReactJSX,ignoreDeprecations:'6.0'}});
    assert.deepEqual(diagnostics,[]);
    const module={exports:{}};modules.set(file,module.exports);
    const from=(name:string):unknown=>{
      if(name.endsWith('.module.css'))return {};
      if(name==='react')return {useState:(value:unknown)=>[value,()=>{}],useSyncExternalStore:()=>true,
        useActionState:(callback:typeof reducer)=>{reducer=callback;return [state,()=>{},false];}};
      if(name==='./actions')return {closeReviewedChecklist:async(...args:unknown[])=>{calls.push(args);return action();}};
      if(!name.startsWith('.'))return external(name);
      const target=resolve(dirname(file),name);
      return load([target,target+'.ts',target+'.tsx'].find(existsSync)??target);
    };
    compileFunction(outputText,['require','module','exports'],{filename:file})(from,module,module.exports);
    return module.exports;
  }
  const {ChecklistCloseForm}=load(resolve(web,'app/workspace/[schoolId]/operational-checklist-admin/forms.tsx')) as
    typeof import('../app/workspace/[schoolId]/operational-checklist-admin/forms.tsx');
  const shown={...day,items:day.items.map(item=>({...item}))};
  const render=()=>renderToStaticMarkup(ChecklistCloseForm({scope,day:shown}));
  render();
  return {render,calls,submit:async()=>{assert.ok(reducer);state=await reducer(state,input);return state;}};
}

test('saved, stale and uncertain closure lock queued submissions and link to the same dated read',async()=>{
  for(const kind of ['saved','stale','uncertain'] as const){
    const outcome={kind,message:'Synthetic disposition'};
    const f=fixture(async()=>outcome);
    assert.equal(await f.submit(),outcome);
    assert.equal(await f.submit(),outcome);
    assert.deepEqual(f.calls,[[scope,{...day,items:day.items.map(item=>({...item}))},input]]);
    assert.ok(f.render().includes('href="'+datePath+'">Reload this exact daily checklist'));
    assert.doesNotMatch(f.render(),/href="[^"]*operational-checklist-admin/);
  }
});

test('lost browser response is uncertain without an attribution claim, and never sends queued closure',async()=>{
  for(const cause of [new TypeError('synthetic hidden wire error'),
    new DOMException('synthetic hidden wire error','TimeoutError'),new DOMException('synthetic hidden wire error','AbortError')]){
    const f=fixture(async()=>{throw cause;});
    const result=await f.submit();
    assert.equal(result.kind,'uncertain');assert.equal(result.receipt,undefined);
    assert.equal(await f.submit(),result);assert.equal(f.calls.length,1);
    const html=f.render();
    assert.match(html,/We couldn’t confirm closure/);
    assert.ok(html.includes('href="'+datePath+'">Reload this exact daily checklist'));
    assert.doesNotMatch(html,/synthetic hidden wire error|closed permanently|Receipt/);
  }
});

test('unrecognized framework failure is preserved, and known unsubmitted validation can still be corrected',async()=>{
  const denial=Error('Synthetic routing denial'),refused=fixture(async()=>{throw denial;});
  await assert.rejects(refused.submit(),(cause)=>cause===denial);
  const invalid=fixture(async()=>({kind:'invalid'}));
  assert.equal((await invalid.submit()).kind,'invalid');
  assert.equal((await invalid.submit()).kind,'invalid');
  assert.equal(invalid.calls.length,2);
  assert.doesNotMatch(invalid.render(),/Reload this exact daily checklist/);
});
