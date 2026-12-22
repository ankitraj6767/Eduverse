import assert from 'node:assert/strict';
import {test} from 'node:test';
import {readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {compileFunction} from 'node:vm';
import * as React from 'react';
import {renderToStaticMarkup} from 'react-dom/server';
import ts from 'typescript';

const external=createRequire(import.meta.url);
const schoolId='4b015a56-bceb-48ae-bdcd-536e529ee9e6';
const initial={slug:'orchard',displayName:'Orchard Learning School',brandColor:'#2b4c6b',brandRevision:0,timezone:'Asia/Kolkata',locale:'en-IN',publicEnabled:true};
function render(hydrated?:boolean){
  const file=new URL('../app/workspace/[schoolId]/branding/form.tsx',import.meta.url);
  const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file.pathname,reportDiagnostics:true,
    compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,esModuleInterop:true,ignoreDeprecations:'6.0'}});
  assert.deepEqual(diagnostics,[]);
  const m={exports:{}};
  const deps:Record<string,unknown>={
    'react':hydrated===undefined?React:{...React,useSyncExternalStore:()=>hydrated},
    'next/link':({href,children}:{href:string;children:React.ReactNode})=>React.createElement('a',{href},children),
    '../../../../lib/school-timezone-review':{schoolTimezoneChange:()=>null},
    './draft-preview':{BrandingDraftPreview:()=>React.createElement('div',{},'Synthetic preview')},
    './actions':{saveBranding:()=>assert.fail('SSR must not dispatch a save')},
  };
  compileFunction(outputText,['require','module','exports'],{filename:file.pathname})((name:string)=>{
    if(name in deps)return deps[name];if(!name.startsWith('.'))return external(name);assert.fail('Unexpected dependency '+name);
  },m,m.exports);
  const {BrandingForm}=m.exports as typeof import('../app/workspace/[schoolId]/branding/form');
  return renderToStaticMarkup(React.createElement(BrandingForm,{schoolId,initial}));
}
test('branding controlled fields and save remain disabled through real server rendering, including a reload',()=>{
  for(let i=0;i<2;i++){
    const html=render();
    assert.match(html,/<fieldset[^>]+disabled=""/);
    assert.match(html,/<button[^>]+disabled=""[^>]*>Save branding<\/button>/);
    assert.match(html,/value="Orchard Learning School"/);
    assert.match(html,/name="expectedRevision" value="0"|value="0" name="expectedRevision"/);
  }
});
test('hydrated readiness enables current editable fields and ordinary save without changing saved values',()=>{
  const html=render(true);
  assert.doesNotMatch(html,/<fieldset[^>]+disabled=""/);
  assert.match(html,/<button[^>]*>Save branding<\/button>/);
  assert.doesNotMatch(html,/<button[^>]+disabled=""[^>]*>Save branding<\/button>/);
  assert.match(html,/value="Orchard Learning School"/);
});
