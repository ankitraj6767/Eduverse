import assert from 'node:assert/strict';
import {test} from 'node:test';
import {readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {compileFunction} from 'node:vm';
import * as React from 'react';
import {renderToStaticMarkup} from 'react-dom/server';
import ts from 'typescript';

const external=createRequire(import.meta.url);
const id=(n:number)=>'ac134000-0000-4000-8000-'+String(n).padStart(12,'0');
const scope={school:id(1),sourceYearId:id(2),targetYearId:id(3)};
const source={id:id(2),label:'Synthetic source',startsOn:'2030-01-01',endsOn:'2030-12-31'};
const target={id:id(3),label:'Synthetic target',startsOn:'2031-01-01',endsOn:'2031-12-31'};
const options={source,target,terms:[{id:id(4),label:'Term A',startsOn:'2030-01-01',endsOn:'2030-04-01'}]};
const termReview={source,target,terms:[{sourceTermId:id(4),label:'Term A',sourceStartsOn:'2030-01-01',sourceEndsOn:'2030-04-01',startsOn:'2031-02-01',endsOn:'2031-04-01'}],
  operationId:id(5),reviewedSchoolDay:'2030-09-01',reviewedTimezone:'UTC',expectedFingerprint:'a'.repeat(64)};
const subjectReview={source,target,subjects:[{id:id(6),code:'MATH',label:'Mathematics'}],
  operationId:id(7),reviewedSchoolDay:'2030-09-01',expectedFingerprint:'b'.repeat(64)};
function render(kind:'term-plan'|'subject-copy',component:string,props:Record<string,unknown>,hydrated?:boolean,terminal=false){
  const file=new URL('../app/workspace/[schoolId]/academic-configuration-comparison/'+kind+'/form.tsx',import.meta.url);
  const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file.pathname,reportDiagnostics:true,
    compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,esModuleInterop:true,ignoreDeprecations:'6.0'}});
  assert.deepEqual(diagnostics,[]);
  const m={exports:{}};
  let action=0;
  const react={...React,...(hydrated===undefined?{}:{useSyncExternalStore:()=>hydrated}),
    ...(terminal?{useActionState:()=>[{kind:action++===0?'uncertain':'idle'},()=>assert.fail('SSR must not dispatch'),false]}:{})};
  const deps:Record<string,unknown>={'react':react,'./actions':new Proxy({},{get:()=>()=>assert.fail('SSR must not dispatch an action')})};
  compileFunction(outputText,['require','module','exports'],{filename:file.pathname})((name:string)=>{
    if(name in deps)return deps[name];if(!name.startsWith('.'))return external(name);assert.fail('Unexpected dependency '+name);
  },m,m.exports);
  const Component=(m.exports as Record<string,React.ComponentType<Record<string,unknown>>>)[component];
  assert.ok(Component);
  return renderToStaticMarkup(React.createElement(Component,props));
}
const cases=[
  {kind:'term-plan' as const,component:'EnterExplicitTermDates',props:{scope,options},label:'Review explicit dates (no save)'},
  {kind:'term-plan' as const,component:'ConfirmTermCatalogue',props:{scope,review:termReview,ticket:'synthetic-ticket'},label:'Generate reviewed term plan'},
  {kind:'term-plan' as const,component:'KnownTermCatalogueReceipt',props:{scope},label:'Check exact receipt (read-only)'},
  {kind:'subject-copy' as const,component:'ConfirmSubjectCatalogue',props:{scope,review:subjectReview,ticket:'synthetic-ticket'},label:'Generate reviewed subject catalogue'},
  {kind:'subject-copy' as const,component:'KnownSubjectCatalogueReceipt',props:{scope},label:'Check exact receipt (read-only)'},
];
test('term and subject local action forms are inert through real server rendering and reload, enabled only when hydrated',()=>{
  for(const c of cases){
    for(let i=0;i<2;i++){
      const html=render(c.kind,c.component,c.props);
      assert.match(html,/<fieldset[^>]+disabled=""/);
      const button=html.match(/<button[^>]*>[^<]*<\/button>/)?.[0];
      assert.ok(button?.includes('disabled=""'));assert.ok(button?.includes(c.label));
      if(c.component==='EnterExplicitTermDates'){
        assert.match(html,/name="start-ac134000-0000-4000-8000-000000000004"/);assert.doesNotMatch(html,/name="start-ac134000-0000-4000-8000-000000000004"[^>]*value="/);
      }
    }
    const ready=render(c.kind,c.component,c.props,true);
    assert.doesNotMatch(ready,/<fieldset[^>]+disabled=""/);
    const button=ready.match(/<button[^>]*>[^<]*<\/button>/)?.[0];assert.ok(button?.includes(c.label));assert.ok(!button?.includes('disabled=""'));
  }
});
test('terminal uncertain receipt controls also wait for hydration; no confirmation is rendered',()=>{
  for(const c of cases.filter(c=>c.component.startsWith('Confirm'))){
    const html=render(c.kind,c.component,c.props,false,true);
    assert.doesNotMatch(html,/name="confirmed"/);
    assert.match(html,/<button[^>]+disabled=""[^>]*>Check recorded receipt \(read-only\)<\/button>/);
    const ready=render(c.kind,c.component,c.props,true,true);
    assert.doesNotMatch(ready,/name="confirmed"/);
    assert.match(ready,/<button[^>]*>Check recorded receipt \(read-only\)<\/button>/);
    assert.doesNotMatch(ready,/<button[^>]+disabled=""[^>]*>Check recorded receipt/);
  }
});
