import assert from 'node:assert/strict';
import {test} from 'node:test';
import {readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {compileFunction} from 'node:vm';
import ts from 'typescript';
import {createElement} from 'react';
import {renderToStaticMarkup} from 'react-dom/server';
import * as model from '../lib/custom-public-page-contracts.ts';
import * as contracts from '../lib/contracts.ts';
const {customPageLinkPath,customPublicPageDocument}=model;
// Ordinary Node tests strip TS, not TSX; use the existing instrumented
// SSR approach with exact model dependencies and no app/network imports.
const file=new URL('../lib/custom-public-page-renderer.tsx',import.meta.url);
const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file.pathname,reportDiagnostics:true,
  compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,esModuleInterop:true,ignoreDeprecations:'6.0'}});
assert.deepEqual(diagnostics,[]);
const external=createRequire(import.meta.url),compiled={exports:{}};
compileFunction(outputText,['require','module','exports'],{filename:file.pathname})((name:string)=>{
  if(name==='./custom-public-page-contracts.ts')return model;
  if(name==='./contracts.ts')return contracts;
  if(!name.startsWith('.'))return external(name);
  assert.fail('Unexpected renderer dependency: '+name);
},compiled,compiled.exports);
const {CustomPublicPageRenderer}=compiled.exports as typeof import('../lib/custom-public-page-renderer');

const document={schemaVersion:1,title:'Synthetic school information',blocks:[
  {kind:'HERO',heading:'Welcome',body:'B.Tech and Ph.D. programs; learning & discovery'},
  {kind:'TEXT',heading:'Our approach',body:'Hindi हिन्दी and learning 📚'},
  {kind:'FAQ',heading:'Common questions',questions:[{question:'When are classes?',answer:'See the school calendar.'}]},
  {kind:'SCHOOL_LINK',heading:'School home',target:'HOME'},
  {kind:'SCHOOL_LINK',heading:'Admissions',target:'ADMISSIONS'},
]};
const render=(value:unknown,slug:unknown='cedar-school')=>renderToStaticMarkup(createElement(CustomPublicPageRenderer,{verifiedSchoolSlug:slug,document:value}));
test('canonical native v1 model and typed links render only school-local paths',()=>{
  assert.deepEqual(customPublicPageDocument.parse(document),document);
  const cedar=render(document),willow=render(document,'willow-school');
  assert.match(cedar,/<h1>Synthetic school information<\/h1>/);
  assert.match(cedar,/<dt>When are classes\?<\/dt><dd>See the school calendar\.<\/dd>/);
  assert.match(cedar,/href="\/schools\/cedar-school"/);
  assert.match(cedar,/href="\/schools\/cedar-school\/admission-forms"/);
  assert.doesNotMatch(cedar,/willow-school/);
  assert.match(willow,/href="\/schools\/willow-school\/admission-forms"/);
  assert.doesNotMatch(willow,/cedar-school/);
  assert.equal(customPageLinkPath('cedar-school','HOME'),'/schools/cedar-school');
  assert.equal(customPageLinkPath('cedar-school','ADMISSIONS'),'/schools/cedar-school/admission-forms');
  for(const slug of ['../willow','cedar/school','cedar%2fschool','CEDAR','cedar--school','cedar-school?x=1','https://foreign.invalid','cedar-school\n','cedar-school\r','',null])
    assert.equal(render(document,slug),'');
  for(const target of ['https://foreign.invalid','/schools/willow-school','javascript:evil','HOME#other',{},null])
    assert.equal(customPageLinkPath('cedar-school',target),null);
});
test('text remains escaped, never HTML decoded or auto-linked; untrusted HTML and links fail closed',()=>{
  const literal={schemaVersion:1,title:'A & B',blocks:[{kind:'TEXT',heading:'Quoted "example"',body:'&amp;lt;script&amp;gt; onerror="alert(1)" B.Tech'}]};
  const html=render(literal);
  assert.match(html,/A &amp; B/);
  assert.match(html,/Quoted &quot;example&quot;/);
  assert.match(html,/&amp;amp;lt;script&amp;amp;gt; onerror=&quot;alert\(1\)&quot; B\.Tech/);
  assert.doesNotMatch(html,/<script|<img|<a\b|<iframe|onerror="/);
  const attacks=['<script>alert(1)</script>','<img src=x onerror=alert(1)>','&lt;img&gt;','&#60;svg&#62;','&#x003C;script',
    'javascript:alert(1)','data:text/html,hello','HTTPS://foreign.invalid','www.example\u3002com','example\uff0ecom',
    '/schools/willow-school','//foreign.invalid','user@example.com','a1330000-0000-4000-8000-000000000001',
    'hidden\u200btext','bad\uD800','bad\nline',' leading','decomposed e\u0301','B.Tech/path'];
  for(const body of attacks){
    const bad={schemaVersion:1,title:'Synthetic',blocks:[{kind:'TEXT',heading:'Heading',body}]};
    assert.equal(customPublicPageDocument.safeParse(bad).success,false,body);
    assert.equal(render(bad),'');
  }
});
test('closed typed shapes, content bounds, ordering, uniqueness, wrong version and byte cap reject whole document',()=>{
  const text={kind:'TEXT',heading:'Heading',body:'Body'},faq={kind:'FAQ',heading:'FAQ',questions:[{question:'A question?',answer:'Answer'}]};
  const link={kind:'SCHOOL_LINK',heading:'Home',target:'HOME'},hero={kind:'HERO',heading:'Hero',body:'Body'};
  const withBlocks=(blocks:unknown[])=>({schemaVersion:1,title:'Synthetic',blocks});
  const tooLarge=withBlocks([
    {kind:'FAQ',heading:'FAQ',questions:Array.from({length:6},(_,i)=>({question:'📚'.repeat(159)+String(i),answer:'📚'.repeat(480)}))},
    ...Array.from({length:7},()=>({...text,body:'📚'.repeat(600)})),
  ]);
  assert.ok(new TextEncoder().encode(JSON.stringify(tooLarge)).byteLength>24*1024);
  const cases=[
    {...document,schemaVersion:2},{...document,schoolSlug:'willow-school'},{...document,schoolId:'private'},
    {...document,pageKey:'private'}, {...document,title:'x'.repeat(101)}, {...document,title:null},withBlocks([]),
    withBlocks(Array.from({length:9},()=>text)),withBlocks([link]),withBlocks([text,hero]),withBlocks([hero,hero]),
    withBlocks([text,faq,faq]),withBlocks([text,link,link]),withBlocks([{...text,html:'<b>raw</b>'}]),
    withBlocks([{...text,body:'📚'.repeat(601)}]),withBlocks([{...faq,questions:[]}]),
    withBlocks([{...faq,questions:[{question:'Same?',answer:'Yes'},{question:'sAME?',answer:'No'}]}]),
    withBlocks([{...faq,questions:Array.from({length:7},(_,i)=>({question:'Question '+i,answer:'Answer'}))}]),
    withBlocks([{...text,body:'Body',privateId:'private'}]),withBlocks([text,{...link,href:'/schools/willow-school'}]),
    withBlocks([text,{...link,target:'https://foreign.invalid'}]),withBlocks([text,{...link,target:null}]),
    withBlocks([{kind:'HTML',heading:'HTML',body:'Raw'}]),tooLarge,
  ];
  for(const [index,bad] of cases.entries()){
    assert.equal(customPublicPageDocument.safeParse(bad).success,false,'case '+index);
    assert.equal(render(bad),'','case '+index);
  }
});

test('verified public custom page has an exact school return link independent of document blocks',async()=>{
  const compile=(relative:string,deps:Record<string,unknown>)=>{
    const f=new URL(relative,import.meta.url);
    const {outputText,diagnostics}=ts.transpileModule(readFileSync(f,'utf8'),{fileName:f.pathname,reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,esModuleInterop:true,ignoreDeprecations:'6.0'}});
    assert.deepEqual(diagnostics,[]);const m={exports:{}};
    compileFunction(outputText,['require','module','exports'],{filename:f.pathname})((name:string)=>{
      if(name in deps)return deps[name];if(!name.startsWith('.'))return external(name);assert.fail('Unexpected dependency '+name);
    },m,m.exports);
    return m.exports;
  };
  const api=compile('../lib/custom-public-page-api.ts',{
    'server-only':{},'./custom-public-page-contracts.ts':model,
    './custom-page-private-wire.ts':{readPrivatePageJson:()=>assert.fail('No network in route test')},
  }) as typeof import('../lib/custom-public-page-api');
  const unavailable=new Error('Synthetic unavailable');
  const contentOnly={schemaVersion:1,title:'Synthetic school information',blocks:[{kind:'TEXT',heading:'Welcome',body:'Learning and discovery'}]};
  const fixture=(slug='cedar-school',direction:'valid'|'missing'|'mismatch'|'version'|'withdrawn'|'off'='valid',pageKey='school-information',query:Record<string,string>={})=>{
    let enabled=direction!=='off';const calls:unknown[]=[];
    const route=compile('../app/schools/[slug]/pages/[pageKey]/page.tsx',{
      'next/navigation':{notFound:()=>{throw unavailable;}},
      '../../../../../lib/custom-public-page-api':{publicPageScope:api.publicPageScope,customPublicPagesEnabled:()=>enabled,
        readPublishedPage:async(scope:Parameters<typeof api.verifyPublishedPage>[1])=>{
          calls.push(scope);
          if(direction==='missing')return null;
          if(direction==='withdrawn')enabled=false;
          try{return api.verifyPublishedPage({...contentOnly,slug:direction==='mismatch'?'other-school':slug,pageKey,
            schemaVersion:direction==='version'?2:1},scope);}catch{return null;}
        }},
      '../../../../../lib/custom-public-page-renderer':{CustomPublicPageRenderer},
      '../../../../../lib/custom-public-page-contracts':model,
    }) as typeof import('../app/schools/[slug]/pages/[pageKey]/page');
    return {calls,render:async()=>renderToStaticMarkup(await route.default({
      params:Promise.resolve({slug,pageKey}),searchParams:Promise.resolve(query)}))};
  };
  for(const slug of ['cedar-school','willow-school']){
    const f=fixture(slug);const html=await f.render();
    assert.match(html,new RegExp('<nav aria-label="School website"><a href="/schools/'+slug+'">Return to school website</a></nav>'));
    assert.match(html,/<h1>Synthetic school information<\/h1>/);
    assert.deepEqual(f.calls,[{slug,pageKey:'school-information'}]);
    assert.doesNotMatch(html,new RegExp('/schools/'+(slug==='cedar-school'?'willow-school':'cedar-school')));
  }
  for(const state of ['missing','mismatch','version','withdrawn','off'] as const){
    const f=fixture('cedar-school',state);await assert.rejects(f.render(),unavailable);
    assert.equal(f.calls.length,state==='off'?0:1);
  }
  for(const f of [fixture('../willow'),fixture('cedar-school','valid','home'),fixture('cedar-school','valid','school-information',{page:'other'})]){
    await assert.rejects(f.render(),unavailable);assert.deepEqual(f.calls,[]);
  }
  // Shared renderer remains the private-preview presentation, without route chrome.
  assert.doesNotMatch(render(contentOnly),/Return to school website|<nav|<a\b/);
});
