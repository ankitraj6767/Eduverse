import assert from 'node:assert/strict';
import {test} from 'node:test';
import {readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {compileFunction} from 'node:vm';
import {createElement,type ReactNode} from 'react';
import {renderToStaticMarkup} from 'react-dom/server';
import ts from 'typescript';
import * as contracts from '../lib/custom-page-private-contracts.ts';
const external=createRequire(import.meta.url),denied=new Error('Synthetic unavailable');
const scope={school:'aa131000-0000-4000-8000-000000000001',page:'school-information'};
const prefix='../app/workspace/[schoolId]/custom-pages/[pageKey]/[mode]/',lib='../../../../../../lib/';
function compile(relative:string,deps:Record<string,unknown>){
  const f=new URL(relative,import.meta.url);
  const {outputText,diagnostics}=ts.transpileModule(readFileSync(f,'utf8'),{fileName:f.pathname,reportDiagnostics:true,
    compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,esModuleInterop:true,ignoreDeprecations:'6.0'}});
  assert.deepEqual(diagnostics,[]);const m={exports:{}};
  compileFunction(outputText,['require','module','exports'],{filename:f.pathname})((name:string)=>{
    if(name in deps)return deps[name];if(!name.startsWith('.'))return external(name);assert.fail('Unexpected dependency '+name);
  },m,m.exports);return m.exports;
}
function fixture(){
  let enabled=true,allowed=true,native=true,changed=false,token='synthetic-token';const calls:string[]=[];
  const member={id:scope.school,slug:'cedar-school',displayName:'Synthetic school'};
  const draft={schoolId:scope.school,pageKey:scope.page,revision:0,document:null};
  const publication={schoolId:scope.school,pageKey:scope.page,publicationRevision:0,publishedDraftRevision:null,publishedDocument:null,draftRevision:null,draftDocument:null,canPublish:false,canWithdraw:false};
  const module=compile(prefix+'page.tsx',{
    'next/navigation':{notFound:()=>{throw denied;},redirect:()=>{throw denied;}},
    [lib+'auth']:{sessionToken:async()=>token},[lib+'custom-page-private-contracts']:contracts,
    [lib+'custom-page-private-api']:{privatePagesEnabled:()=>enabled,currentPageMember:async(_token:string,s:contracts.Scope,mode:contracts.Mode)=>{
      calls.push('member:'+mode);assert.deepEqual(s,scope);return allowed?member:null;},
      readDraft:async()=>{calls.push('draft');if(!native)throw denied;if(changed)token='switched';return draft;},
      readPublication:async()=>{calls.push('review');if(!native)throw denied;return publication;}},
    '../../../homework/frame':{HomeworkFrame:({children}:{children:ReactNode})=>createElement('main',{},children)},
    './form':{CustomPagePrivateForm:({mode,verifiedSchoolSlug}:{mode:string;verifiedSchoolSlug:string})=>createElement('section',{'aria-label':mode+':'+verifiedSchoolSlug})}
  }) as typeof import('../app/workspace/[schoolId]/custom-pages/[pageKey]/[mode]/page');
  return {calls,off:()=>{enabled=false;},deny:()=>{allowed=false;},nativeOff:()=>{native=false;},switch:()=>{changed=true;},
    render:async(mode='draft',query:Record<string,string>={})=>renderToStaticMarkup(await module.default({params:Promise.resolve({schoolId:scope.school,pageKey:scope.page,mode}),searchParams:Promise.resolve(query)}))};
}
test('default off/unknown mode/current exact member/native proof and post-read session deny before rendering',async()=>{
  const f=fixture();assert.match(await f.render(),/draft:cedar-school/);assert.deepEqual(f.calls,['member:draft','draft','member:draft']);
  const review=fixture();assert.match(await review.render('review'),/review:cedar-school/);assert.deepEqual(review.calls,['member:review','review','member:review']);
  const off=fixture();off.off();await assert.rejects(off.render(),denied);assert.deepEqual(off.calls,[]);
  const unknown=fixture();await assert.rejects(unknown.render('publish'),denied);assert.deepEqual(unknown.calls,[]);
  const query=fixture();await assert.rejects(query.render('draft',{page:'other'}),denied);assert.deepEqual(query.calls,[]);
  const deny=fixture();deny.deny();await assert.rejects(deny.render(),denied);assert.deepEqual(deny.calls,['member:draft']);
  const native=fixture();native.nativeOff();await assert.rejects(native.render(),denied);assert.deepEqual(native.calls,['member:draft','draft','member:draft']);
  const switched=fixture();switched.switch();await assert.rejects(switched.render(),denied);
});
test('unhydrated known draft has disabled POST-only form, no publication or confirm control',()=>{
  const fail=()=>assert.fail('No SSR action');
  const module=compile(prefix+'form.tsx',{
    [lib+'custom-public-page-renderer']:{CustomPublicPageRenderer:()=>null},
    './actions':{preparePageDraft:fail,preparePagePublication:fail,confirmPageSelection:fail,checkKnownPagePublication:fail},
  }) as typeof import('../app/workspace/[schoolId]/custom-pages/[pageKey]/[mode]/form');
  const html=renderToStaticMarkup(createElement(module.CustomPagePrivateForm,{scope,mode:'draft',verifiedSchoolSlug:'cedar-school',initial:{schoolId:scope.school,pageKey:scope.page,revision:0,document:null}}));
  assert.match(html,/method="post"/);assert.match(html,/<textarea[^>]+disabled=""/);assert.match(html,/<button[^>]+disabled=""/);
  assert.doesNotMatch(html,/Review exact publish|Confirm one|Check a known historical event/);
});
