import assert from 'node:assert/strict';
import {test} from 'node:test';
import {readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {compileFunction} from 'node:vm';
import * as React from 'react';
import {renderToStaticMarkup} from 'react-dom/server';
import ts from 'typescript';
import * as contracts from '../lib/contracts.ts';
import * as capabilities from '../lib/role-capabilities.ts';
const external=createRequire(import.meta.url),schoolId='4b015a56-bceb-48ae-bdcd-536e529ee9e6';
const role={id:'22a2bc75-3b94-4427-bde4-cc46b70cfd58',label:'Synthetic Directory Reader',permissions:['students.read'],revision:7};
const catalog=[{key:'students.read',groupName:'Students',label:'View students'},{key:'calendar.read',groupName:'Calendar',label:'View calendar'}];
function render(mode:'create'|'edit',hydrated?:boolean){
  const file=new URL('../app/workspace/[schoolId]/roles/form.tsx',import.meta.url);
  const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file.pathname,reportDiagnostics:true,
    compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,esModuleInterop:true,ignoreDeprecations:'6.0'}});
  assert.deepEqual(diagnostics,[]);
  const m={exports:{}};
  const deps:Record<string,unknown>={
    react:hydrated===undefined?React:{...React,useSyncExternalStore:()=>hydrated},
    '../../../../lib/contracts':contracts,'../../../../lib/role-capabilities':capabilities,
    './actions':{saveRole:()=>assert.fail('SSR must not save role')},
  };
  compileFunction(outputText,['require','module','exports'],{filename:file.pathname})((name:string)=>{
    if(name in deps)return deps[name];if(!name.startsWith('.'))return external(name);assert.fail('Unexpected dependency '+name);
  },m,m.exports);
  const {RoleForm}=m.exports as typeof import('../app/workspace/[schoolId]/roles/form');
  return renderToStaticMarkup(React.createElement(RoleForm,{schoolId,catalog,role:mode==='edit'?role:undefined}));
}
test('new and exact existing role fields cannot collect or submit changes before hydration including reload',()=>{
  for(const mode of ['create','edit'] as const)for(let reload=0;reload<2;reload++){
    const html=render(mode);
    assert.match(html,/<fieldset[^>]*disabled=""[^>]*aria-label="Role fields"/);
    const submit=html.match(/<button[^>]*type="submit"[^>]*>[^<]*<\/button>/)?.[0];
    assert.ok(submit?.includes('disabled=""'));assert.ok(submit?.includes(mode==='edit'?'Save role':'Create role'));
    assert.match(html,/Included permissions/);assert.match(html,/name="permissions"/);
    if(mode==='edit'){
      assert.match(html,/value="Synthetic Directory Reader"/);assert.match(html,/name="expectedRevision" value="7"|value="7" name="expectedRevision"/);
      assert.match(html,/1 of 32 permissions selected/);
    }else assert.match(html,/0 of 32 permissions selected/);
  }
});
test('hydrated controls preserve keyboard-operable native labels, fieldset and existing permission selection',()=>{
  for(const mode of ['create','edit'] as const){
    const html=render(mode,true);
    assert.doesNotMatch(html,/<fieldset[^>]*disabled=""[^>]*aria-label="Role fields"/);
    const submit=html.match(/<button[^>]*type="submit"[^>]*>[^<]*<\/button>/)?.[0];
    assert.ok(submit?.includes(mode==='edit'?'Save role':'Create role'));assert.ok(!submit?.includes('disabled=""'));
    assert.match(html,/<label for="role-name">Role name<\/label>/);assert.match(html,/id="role-permission-count"[^>]*aria-live="polite"/);
    if(mode==='edit')assert.match(html,/1 of 32 permissions selected/);
  }
});
