import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {compileFunction} from 'node:vm';
import {test} from 'node:test';
import {createElement,type ReactNode} from 'react';
import {renderToStaticMarkup} from 'react-dom/server';
import ts from 'typescript';
import * as contracts from '../lib/reviewed-calendar-replacement-contracts.ts';
import * as calendar from '../lib/calendar-event-contracts.ts';
import * as month from '../lib/staff-calendar-month.ts';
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
const path='../app/workspace/[schoolId]/calendar-events/[eventId]/replace/';
function fixture(){
  let enabled=true,allowed=true,switched=false,current='synthetic-token';const calls:string[]=[];
  const lib='../../../../../../lib/';
  const Page=(compile(path+'page.tsx',{
    'next/navigation':{notFound:()=>{throw denied;},redirect:()=>{throw denied;}},
    'next/link':({href,children}:{href:string;children:ReactNode})=>createElement('a',{href},children),
    [lib+'auth']:{sessionToken:async()=>current},[lib+'reviewed-calendar-replacement-contracts']:contracts,
    [lib+'reviewed-calendar-replacement-api']:{calendarReplacementEnabled:()=>enabled,
      currentCalendarManager:async(_t:string,school:string)=>{calls.push('manager');assert.equal(school,scope.school);if(switched)current='changed';return allowed?{id:school,displayName:'Synthetic school'}:null;}},
    '../../../homework/frame':{HomeworkFrame:({children,title}:{children:ReactNode;title:string})=>createElement('main',{},createElement('h1',{},title),children)},
    './form':{ReviewedReplacementForm:({scope:s}:{scope:contracts.ReplacementScope})=>{assert.deepEqual(s,scope);return createElement('section',{'aria-label':'Exact draft replacement form'});}}
  }) as typeof import('../app/workspace/[schoolId]/calendar-events/[eventId]/replace/page')).default;
  return {calls,off:()=>{enabled=false;},deny:()=>{allowed=false;},switch:()=>{switched=true;},
    render:async(q:Record<string,string|string[]>)=>renderToStaticMarkup(await Page({params:Promise.resolve({schoolId:scope.school,eventId:scope.original}),searchParams:Promise.resolve(q)}))};
}
test('default-off route rejects before reads, current manager and unchanged session required',async()=>{
  const f=fixture(),html=await f.render({});assert.match(html,/Review future draft class event replacement/);assert.match(html,/Exact draft replacement form/);assert.deepEqual(f.calls,['manager']);
  const off=fixture();off.off();await assert.rejects(off.render({}),denied);assert.deepEqual(off.calls,[]);
  const reader=fixture();reader.deny();await assert.rejects(reader.render({}),denied);
  const changed=fixture();changed.switch();await assert.rejects(changed.render({}),denied);
  const bad=fixture();await assert.rejects(bad.render({query:'unknown'}),denied);assert.deepEqual(bad.calls,[]);
});
test('unhydrated review and known-history forms are POST-only and disabled, no mutation control',()=>{
  const fail=()=>assert.fail('No SSR action');
  const compiled=compile(path+'form.tsx',{'./actions':{prepareCalendarReplacement:fail,confirmCalendarReplacement:fail,checkCalendarReplacement:fail,checkKnownCalendarReplacement:fail}});
  const Form=(compiled as typeof import('../app/workspace/[schoolId]/calendar-events/[eventId]/replace/form')).ReviewedReplacementForm;
  const html=renderToStaticMarkup(createElement(Form,{scope}));
  assert.match(html,/Propose the new interval/);assert.match(html,/Check a known previous replacement/);
  assert.equal((html.match(/method="post"/g)??[]).length,2);assert.equal((html.match(/name="start"/g)??[]).length,2);assert.equal((html.match(/name="end"/g)??[]).length,2);assert.equal((html.match(/<fieldset[^>]+disabled=""/g)??[]).length,2);
  assert.equal((html.match(/<button[^>]+disabled=""/g)??[]).length,2);assert.doesNotMatch(html,/Confirm one replacement/);
});

test('calendar list navigation shows only known class EVENT DRAFT0 or CANCELLED1 when current flag and manager proof hold',async()=>{
  const lib='../../../../lib/',school={id:scope.school,slug:'synthetic-school',displayName:'Synthetic school',permissions:['calendar.manage']};
  const original={id:scope.original,yearId:id(3),classId:id(4),title:'Synthetic draft',kind:'EVENT' as const,state:'DRAFT' as const,
    startsOn:'2028-01-02',endsOn:'2028-01-03',revision:0};
  const rows=[original,{...original,id:id(5),title:'Synthetic cancelled',state:'CANCELLED' as const,revision:1},
    {...original,id:id(6),title:'Synthetic school-wide',classId:null},{...original,id:id(7),title:'Synthetic closure',kind:'CLOSURE' as const},
    {...original,id:id(8),title:'Synthetic published',state:'PUBLISHED' as const,revision:1},{...original,id:id(9),title:'Synthetic old draft',revision:2}];
  function listFixture({enabled=true,allowed=true,switched=false,reader=false}={}){
    let token='synthetic-token';const calls:string[]=[];
    const member=reader?{...school,permissions:['calendar.read']}:school;
    const page=(compile('../app/workspace/[schoolId]/calendar-events/page.tsx',{
      'next/navigation':{notFound:()=>{throw denied;}},
      'next/link':({href,children}:{href:string;children:ReactNode})=>createElement('a',{href},children),
      [lib+'academic-view']:{signedSchool:async()=>({school:member,token}),academicView:async(value:unknown)=>await value},
      [lib+'event-capacity-api']:{getEventCapacityCapability:()=>assert.fail('No capacity grant')},
      [lib+'event-capacity-contracts']:{EVENT_CAPACITY_GRANTS:[],eventCapacityGrants:()=>({}),eventCapacityPath:()=>''},
      [lib+'api']:{ApiError:class extends Error{}},
      [lib+'auth']:{sessionToken:async()=>token},
      [lib+'reviewed-calendar-replacement-api']:{calendarReplacementEnabled:()=>enabled,currentCalendarManager:async(t:string,s:string)=>{
        calls.push('manager');assert.equal(t,'synthetic-token');assert.equal(s,school.id);if(switched)token='changed';return allowed?school:null;
      }},
      [lib+'calendar-event-api']:{calendarEvents:async()=>rows,IncompleteCalendarEventPage:class extends Error{}},
      [lib+'calendar-event-contracts']:calendar,[lib+'staff-calendar-month']:month,
      '../homework/frame':{HomeworkFrame:({children}:{children:ReactNode})=>createElement('main',{},children)},
      './calendar.module.css':{},'./state-form':{CalendarStateForm:()=>null},
    }) as typeof import('../app/workspace/[schoolId]/calendar-events/page')).default;
    return {calls,render:async()=>renderToStaticMarkup(await page({params:Promise.resolve({schoolId:school.id}),searchParams:Promise.resolve({from:'2028-01-01',to:'2028-01-31'})}))};
  }
  const ready=listFixture(),html=await ready.render();
  assert.ok(html.includes('/calendar-events/'+original.id+'/replace'));assert.ok(html.includes('/calendar-events/'+id(5)+'/replace'));
  for(const n of [6,7,8,9])assert.equal(html.includes('/calendar-events/'+id(n)+'/replace'),false);
  assert.deepEqual(ready.calls,['manager']);
  for(const opts of [{enabled:false},{reader:true},{allowed:false},{switched:true}]){
    const f=listFixture(opts),value=await f.render();assert.doesNotMatch(value,/\/replace"/);
    assert.deepEqual(f.calls,opts.enabled===false||opts.reader?[]:['manager']);
  }
});
