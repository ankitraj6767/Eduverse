import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {compileFunction} from 'node:vm';
import {test} from 'node:test';
import {createElement,type ReactNode} from 'react';
import {renderToStaticMarkup} from 'react-dom/server';
import ts from 'typescript';
import * as contracts from '../lib/reviewed-exam-replacement-contracts.ts';
const external=createRequire(import.meta.url),denied=new Error('Synthetic not found');
const id=(n:number)=>'a132f0be-8f27-4018-8000-'+String(n).padStart(12,'0'),scope={school:id(1),original:id(2)};
function compile(relative:string,deps:Record<string,unknown>){
  const file=new URL(relative,import.meta.url);
  const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file.pathname,reportDiagnostics:true,
    compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,esModuleInterop:true,ignoreDeprecations:'6.0'}});
  assert.deepEqual(diagnostics,[]);
  const module={exports:{}};
  compileFunction(outputText,['require','module','exports'],{filename:file.pathname})((name:string)=>{
    if(name in deps)return deps[name];if(!name.startsWith('.'))return external(name);assert.fail('Uninstrumented relative module: '+name);
  },module,module.exports);
  return module.exports;
}
const path='../app/workspace/[schoolId]/exams/[examId]/replace/';
function fixture(){
  let enabled=true,allowed=true,switched=false,current='synthetic-token';const calls:string[]=[];
  const lib='../../../../../../lib/';
  const Page=(compile(path+'page.tsx',{
    'next/navigation':{notFound:()=>{throw denied;},redirect:()=>{throw denied;}},
    'next/link':({href,children}:{href:string;children:ReactNode})=>createElement('a',{href},children),
    [lib+'auth']:{sessionToken:async()=>current},[lib+'reviewed-exam-replacement-contracts']:contracts,
    [lib+'reviewed-exam-replacement-api']:{examReplacementEnabled:()=>enabled,
      currentExamManager:async(_t:string,school:string)=>{calls.push('manager');assert.equal(school,scope.school);if(switched)current='changed';return allowed?{id:school,displayName:'Synthetic school'}:null;}},
    '../../../homework/frame':{HomeworkFrame:({children,title}:{children:ReactNode;title:string})=>createElement('main',{},createElement('h1',{},title),children)},
    './form':{ReviewedReplacementForm:({scope:s}:{scope:contracts.ReplacementScope})=>{assert.deepEqual(s,scope);return createElement('section',{'aria-label':'Exact draft replacement form'});}}
  }) as typeof import('../app/workspace/[schoolId]/exams/[examId]/replace/page')).default;
  return {calls,off:()=>{enabled=false;},deny:()=>{allowed=false;},switch:()=>{switched=true;},
    render:async(q:Record<string,string|string[]>)=>renderToStaticMarkup(await Page({params:Promise.resolve({schoolId:scope.school,examId:scope.original}),searchParams:Promise.resolve(q)}))};
}
test('default-off route rejects before reads, current manager and unchanged session required',async()=>{
  const f=fixture(),html=await f.render({});assert.match(html,/Review future draft exam replacement/);assert.match(html,/Exact draft replacement form/);assert.deepEqual(f.calls,['manager']);
  const off=fixture();off.off();await assert.rejects(off.render({}),denied);assert.deepEqual(off.calls,[]);
  const reader=fixture();reader.deny();await assert.rejects(reader.render({}),denied);
  const changed=fixture();changed.switch();await assert.rejects(changed.render({}),denied);
  const bad=fixture();await assert.rejects(bad.render({query:'unknown'}),denied);assert.deepEqual(bad.calls,[]);
});
test('unhydrated review and known-history forms are POST-only and disabled, no mutation control',()=>{
  const fail=()=>assert.fail('No SSR action');
  const compiled=compile(path+'form.tsx',{'./actions':{prepareExamReplacement:fail,confirmExamReplacement:fail,checkExamReplacement:fail,checkKnownExamReplacement:fail}});
  const Form=(compiled as typeof import('../app/workspace/[schoolId]/exams/[examId]/replace/form')).ReviewedReplacementForm;
  const html=renderToStaticMarkup(createElement(Form,{scope}));
  assert.match(html,/Propose the new interval/);assert.match(html,/Check a known previous replacement/);
  assert.equal((html.match(/method="post"/g)??[]).length,2);assert.equal((html.match(/<fieldset[^>]+disabled=""/g)??[]).length,2);
  assert.equal((html.match(/<button[^>]+disabled=""/g)??[]).length,2);assert.doesNotMatch(html,/Confirm one replacement/);
});
