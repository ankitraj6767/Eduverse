import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {compileFunction} from 'node:vm';
import {test} from 'node:test';
import {createElement,type ReactNode} from 'react';
import {renderToStaticMarkup} from 'react-dom/server';
import ts from 'typescript';

const external=createRequire(import.meta.url),denied=new Error('Synthetic not found'),redirected=new Error('Synthetic redirect');
function compile(relative:string,deps:Record<string,unknown>){
  const file=new URL(relative,import.meta.url);
  const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file.pathname,reportDiagnostics:true,
    compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,esModuleInterop:true,ignoreDeprecations:'6.0'}});
  assert.deepEqual(diagnostics,[]);
  const module={exports:{}};
  compileFunction(outputText,['require','module','exports'],{filename:file.pathname})((name:string)=>{
    if(name in deps)return deps[name];if(!name.startsWith('.'))return external(name);
    assert.fail('Uninstrumented relative module: '+name);
  },module,module.exports);
  return module.exports;
}
function fixture(){
  let token:string|null='synthetic-platform-operator',allowed=true,changed=false,calls=0;
  const Page=(compile('../app/platform/schools/owner-invites/reviewed/page.tsx',{
    'next/navigation':{notFound:()=>{throw denied;},redirect:()=>{throw redirected;}},
    'next/link':({href,children}:{href:string;children:ReactNode})=>createElement('a',{href},children),
    '../../../../../lib/auth':{sessionToken:async()=>token},
    '../../../../../lib/reviewed-owner-rotation-api':{currentRotationOperator:async()=>{calls++;if(changed)token='different';return allowed;}},
    '../../../../mark':{EduverseMark:()=>null},
    './form':{ReviewedOwnerRotationForm:()=>createElement('div',{'aria-label':'Exact review form'})}
  }) as typeof import('../app/platform/schools/owner-invites/reviewed/page')).default;
  return {render:async()=>renderToStaticMarkup(await Page()),deny:()=>{allowed=false;},logout:()=>{token=null;},change:()=>{changed=true;},calls:()=>calls};
}
test('private reviewed route requires native platform access and unchanged session, no tenant roster or owner discovery',async()=>{
  const f=fixture();
  const html=await f.render();
  assert.match(html,/Review exact pending owner code replacement/);assert.match(html,/Exact review form/);assert.equal(f.calls(),1);
  f.deny();await assert.rejects(f.render(),denied);
  const switched=fixture();switched.change();await assert.rejects(switched.render(),denied);
  const gone=fixture();gone.logout();await assert.rejects(gone.render(),redirected);assert.equal(gone.calls(),0);
});
test('SSR form without hydration cannot submit any owner email or operation, no secret in markup',()=>{
  const fail=()=>assert.fail('No SSR mutation or recovery');
  const Form=(compile('../app/platform/schools/owner-invites/reviewed/form.tsx',{
    './actions':{prepareOwnerRotation:fail,confirmOwnerRotation:fail,checkOwnerRotation:fail},
    '../../platform.module.css':{panel:'panel',fields:'fields',actions:'actions'}
  }) as typeof import('../app/platform/schools/owner-invites/reviewed/form')).ReviewedOwnerRotationForm;
  const html=renderToStaticMarkup(createElement(Form));
  assert.match(html,/Review known owner invitation/);assert.match(html,/Check earlier rotation without creating a code/);
  assert.equal((html.match(/method="post"/g)??[]).length,2);
  assert.equal((html.match(/<fieldset[^>]+disabled=""/g)??[]).length,2);
  assert.equal((html.match(/<button[^>]+disabled=""/g)??[]).length,2);
  assert.doesNotMatch(html,/Reveal replacement code|Confirm one rotation|localStorage|sessionStorage/);
});
