import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {compileFunction} from 'node:vm';
import {test} from 'node:test';
import {createElement,type ReactNode} from 'react';
import {renderToStaticMarkup} from 'react-dom/server';
import ts from 'typescript';
import * as contracts from '../lib/reviewed-pipeline-copy-contracts.ts';
import * as admissions from '../lib/admission-contracts.ts';
const external=createRequire(import.meta.url),denied=new Error('Synthetic not found');
const id=(n:number)=>'a132f0ad-8f27-4018-8000-'+String(n).padStart(12,'0');
const scope={school:id(1),source:id(8)};
const source=contracts.exactPipelineCopyGraph.parse({id:scope.source,label:'Source intake',createdAt:'2027-01-01T00:00:00Z',
  stages:[{key:'new',label:'Initial',entryPoint:true,outcome:'OPEN'},{key:'admitted',label:'Approved',entryPoint:false,outcome:'ADMITTED'}],
  transitions:[{fromStage:'new',toStage:'admitted'}]});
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
function fixture(){
  let current='synthetic-configurer',allowed=true,switched=false;const calls:string[]=[];
  const lib='../../../../../../../lib/';
  const Page=(compile('../app/workspace/[schoolId]/admissions/pipelines/[pipelineId]/copy/page.tsx',{
    'next/navigation':{notFound:()=>{throw denied;},redirect:()=>{throw denied;}},
    'next/link':({href,children}:{href:string;children:ReactNode})=>createElement('a',{href},children),
    [lib+'auth']:{sessionToken:async()=>current},[lib+'reviewed-pipeline-copy-contracts']:contracts,
    [lib+'reviewed-pipeline-copy-api']:{
      currentPipelineConfigurer:async(_t:string,school:string)=>{calls.push('configurer');assert.equal(school,scope.school);return allowed?{id:school,displayName:'Synthetic school'}:null;},
      readExactPipelineSource:async(_t:string,s:contracts.PipelineCopyScope)=>{calls.push('source');assert.deepEqual(s,scope);if(switched)current='changed';return source;}
    },'../../../../../../mark':{EduverseMark:()=>null},
    './form':{ReviewedPipelineCopyForm:()=>createElement('section',{'aria-label':'Exact configuration copy form'})}
  }) as typeof import('../app/workspace/[schoolId]/admissions/pipelines/[pipelineId]/copy/page')).default;
  return {calls,deny:()=>{allowed=false;},change:()=>{switched=true;},
    render:async(q:Record<string,string|string[]>)=>renderToStaticMarkup(await Page({params:Promise.resolve({schoolId:scope.school,pipelineId:scope.source}),searchParams:Promise.resolve(q)}))};
}
test('conditional existing source page only renders for current exact configurer and unchanged session',async()=>{
  const f=fixture(),html=await f.render({});
  assert.match(html,/Copy immutable pipeline as new/);assert.match(html,/Exact configuration copy form/);
  assert.match(html,/Nothing is reassigned here/);assert.deepEqual(f.calls,['configurer','source','configurer']);
  const reader=fixture();reader.deny();await assert.rejects(reader.render({}),denied);assert.deepEqual(reader.calls,['configurer']);
  const switched=fixture();switched.change();await assert.rejects(switched.render({}),denied);
  const unknown=fixture();await assert.rejects(unknown.render({unknown:'value'}),denied);assert.deepEqual(unknown.calls,[]);
});
test('unhydrated copy and history forms cannot submit or disclose a new action by URL',()=>{
  const fail=()=>assert.fail('No SSR action');
  const Form=(compile('../app/workspace/[schoolId]/admissions/pipelines/[pipelineId]/copy/form.tsx',{
    [('../../../../../../../lib/admission-contracts')]:admissions,
    './actions':{preparePipelineCopy:fail,confirmPipelineCopy:fail,checkPipelineCopy:fail,checkKnownPipelineCopy:fail}
  }) as typeof import('../app/workspace/[schoolId]/admissions/pipelines/[pipelineId]/copy/form')).ReviewedPipelineCopyForm;
  const html=renderToStaticMarkup(createElement(Form,{scope,initial:source}));
  assert.match(html,/Exact source configuration/);assert.match(html,/Check previous pipeline copy/);
  assert.equal((html.match(/method="post"/g)??[]).length,2);
  assert.equal((html.match(/<fieldset[^>]+disabled=""/g)??[]).length,2);
  assert.equal((html.match(/<button[^>]+disabled=""/g)??[]).length,2);
  assert.doesNotMatch(html,/Confirm one pipeline copy/);
});
