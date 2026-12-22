import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {compileFunction} from 'node:vm';
import {test} from 'node:test';
import {createElement,type ReactNode} from 'react';
import {renderToStaticMarkup} from 'react-dom/server';
import ts from 'typescript';
import * as contracts from '../lib/reviewed-module-change-contracts.ts';
import * as ticket from '../lib/reviewed-module-change-ticket.ts';
import * as modules from '../lib/school-module-contracts.ts';
import {createModuleEpochFence} from '../lib/module-epoch-fence.ts';

const external=createRequire(import.meta.url),denied=new Error('Synthetic not found');
const school='31c190a2-1cd1-4d09-aadc-000000000001',scope={school,module:'attendance'},token='synthetic-operator',actor='synthetic';
const review={module:scope.module,beforeEnabled:true,beforeRevision:0,targetEnabled:false,operationId:contracts.moduleOperationId(actor,scope,0,true,false)};
function fixture(){
  let current=token,allowed=true,mismatch=false,changed=false,calls:string[]=[];
  const fence=createModuleEpochFence();
  const file=new URL('../app/workspace/[schoolId]/modules/reviewed-change/page.tsx',import.meta.url);
  const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file.pathname,reportDiagnostics:true,
    compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,esModuleInterop:true,ignoreDeprecations:'6.0'}});
  assert.deepEqual(diagnostics,[]);
  const lib='../../../../../lib/';
  const deps:Record<string,unknown>={
    'next/navigation':{notFound:()=>{throw denied;},redirect:()=>{throw denied;}},
    'next/link':({href,children}:{href:string;children:ReactNode})=>createElement('a',{href},children),
    [lib+'auth']:{key:()=>new Uint8Array(32).fill(13),sessionToken:async()=>current},
    [lib+'reviewed-module-change-contracts']:contracts,[lib+'reviewed-module-change-ticket']:ticket,
    [lib+'school-module-contracts']:modules,[lib+'module-epoch-fence']:{moduleEpochFence:fence},
    [lib+'reviewed-module-change-api']:{
      currentReviewedModuleManager:async(_t:string,s:string)=>{calls.push('manager');assert.equal(s,school);return allowed?{id:school}:null;},
      knownModuleSetting:async(_t:string,s:contracts.ReviewedModuleScope)=>{calls.push('known');assert.deepEqual(s,scope);return {key:scope.module,enabled:true,revision:mismatch?1:0};},
      moduleReviewActor:()=>actor,readReviewedModule:async(_t:string,s:contracts.ReviewedModuleScope)=>{
        calls.push('review');assert.deepEqual(s,scope);if(changed)current='changed';return review;
      }
    },
    '../../../../mark':{EduverseMark:()=>null},
    './form':{ReviewedModuleForm:()=>createElement('section',{'aria-label':'Exact reviewed confirmation'}),
      CheckKnownModuleHistoryForm:()=>createElement('section',{'aria-label':'Exact manual history check'})}
  };
  const module={exports:{}};
  compileFunction(outputText,['require','module','exports'],{filename:file.pathname})((name:string)=>{
    if(name in deps)return deps[name];if(!name.startsWith('.'))return external(name);
    assert.fail('Uninstrumented relative module: '+name);
  },module,module.exports);
  const Page=(module.exports as typeof import('../app/workspace/[schoolId]/modules/reviewed-change/page')).default;
  return {calls,fence,deny:()=>{allowed=false;},mismatch:()=>{mismatch=true;},change:()=>{changed=true;},
    render:async(query:Record<string,string|string[]>)=>renderToStaticMarkup(await Page({params:Promise.resolve({schoolId:school}),searchParams:Promise.resolve(query)}))};
}
test('conditional exact known module requires current scoped manager and matching native review',async()=>{
  const f=fixture(),html=await f.render({module:'attendance'});
  assert.match(html,/Exact reviewed confirmation/);assert.deepEqual(f.calls,['manager','known','review','manager','manager']);
  const stale=fixture();stale.mismatch();
  assert.doesNotMatch(await stale.render({module:'attendance'}),/Exact reviewed confirmation/);
  const deniedScope=fixture();deniedScope.deny();await assert.rejects(deniedScope.render({module:'attendance'}),denied);
  assert.deepEqual(deniedScope.calls,['manager']);
  const changed=fixture();changed.change();await assert.rejects(changed.render({module:'attendance'}),denied);
  const invalid=fixture();await assert.rejects(invalid.render({module:['attendance','exams']}),denied);assert.deepEqual(invalid.calls,[]);
});
test('unknown held legacy operation cannot reopen reviewed confirmation on unchanged native revision',async()=>{
  const f=fixture(),a=f.fence.begin(school,'attendance',0)!;f.fence.settle(a,'uncertain');
  const html=await f.render({module:'attendance'});
  assert.match(html,/earlier local change remains unconfirmed/);
  assert.doesNotMatch(html,/Exact reviewed confirmation/);assert.match(html,/Exact manual history check/);
});
