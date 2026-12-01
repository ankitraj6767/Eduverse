import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import test from 'node:test';
import {compileFunction} from 'node:vm';
import {isValidElement,type ReactElement,type ReactNode} from 'react';
import {renderToStaticMarkup} from 'react-dom/server';
import ts from 'typescript';
import * as contracts from '../lib/learning-staff-contracts.ts';
import type {CourseSave} from '../app/workspace/[schoolId]/learning-courses/actions.ts';

const external=createRequire(import.meta.url);
const id=(n:number)=>'5a8e0f38-8624-4aea-9496-'+String(n).padStart(12,'0');
const scope={schoolId:id(1),yearId:id(2),classId:id(3)},course=id(4),savedLesson=id(5);
const source=new URL('../app/workspace/[schoolId]/learning-courses/[courseId]/edit-forms.tsx',import.meta.url);
const {outputText,diagnostics}=ts.transpileModule(readFileSync(source,'utf8'),{fileName:source.pathname,reportDiagnostics:true,
  compilerOptions:{module:ts.ModuleKind.CommonJS,target:ts.ScriptTarget.ES2022,jsx:ts.JsxEmit.ReactJSX,esModuleInterop:true}});
assert.deepEqual(diagnostics,[]);
const savedTitle='Original fictional title',savedText='Original fictional private text.';
const newTitle='Updated fictional title',newText='New fictional text to retain.';
const transportMarker='Synthetic network failure details';
const idle:CourseSave={kind:'idle'};
type ControlProps={children?:ReactNode;name?:string;onChange?:(event:{target:{value:string}})=>void;onToggle?:(event:{currentTarget:{open:true}})=>void};

function find(node:ReactNode,selector:(element:ReactElement<ControlProps>)=>boolean):ReactElement<ControlProps>|undefined{
  if(Array.isArray(node))for(const child of node){
    const matching=find(child,selector);
    if(matching)return matching;
  }
  if(!isValidElement<ControlProps>(node))return undefined;
  return selector(node)?node:find(node.props.children,selector);
}

function fixture(kind:'course'|'lesson',reply:()=>Promise<CourseSave>){
  const mod={} as typeof import('../app/workspace/[schoolId]/learning-courses/[courseId]/edit-forms.tsx');
  const stateSlots:unknown[]=[];
  let slot=0,state=idle,handle:((previous:CourseSave,form:FormData)=>Promise<CourseSave>)|undefined;
  const calls:unknown[][]=[];
  const hooks={
    useState(seed:unknown){
      const index=slot++;
      if(!(index in stateSlots))stateSlots[index]=seed;
      return [stateSlots[index],(next:unknown)=>{stateSlots[index]=typeof next==='function'?next(stateSlots[index]):next;}];
    },
    useActionState(reducer:typeof handle){handle=reducer;return [state,()=>{},false];},
  };
  compileFunction(outputText,['require','exports'])((module:string)=>{
    if(module==='react')return hooks;
    if(module==='react/jsx-runtime')return external(module);
    if(module.endsWith('/learning-staff-contracts'))return contracts;
    if(module.endsWith('.module.css'))return {};
    assert.equal(module,'./edit-actions');
    const capture=(tag:string,args:unknown[])=>{
      const fields=args.pop();
      assert.ok(fields instanceof FormData);
      calls.push([tag,...args,Object.fromEntries(fields)]);
      return reply();
    };
    return {editCourseDraft:(...args:unknown[])=>capture('course',args),editCourseLesson:(...args:unknown[])=>capture('lesson',args)};
  },mod);
  const item=kind==='course'?{kind,title:savedTitle,text:savedText} as const:
    {kind,title:savedTitle,text:savedText,id:savedLesson,position:2} as const;
  const draw=()=>{slot=0;return mod.DraftEditForm({item,scope,course,revision:3});};
  const open=find(draw(),element=>element.type==='details')?.props.onToggle;
  assert.ok(open);
  open({currentTarget:{open:true}});
  const bodyKey=kind==='course'?'summary':'body';
  return {
    calls,bodyKey,
    input(){
      for(const [name,value] of [['title',newTitle],[bodyKey,newText]]){
        const onChange=find(draw(),element=>element.props.name===name)?.props.onChange;
        assert.ok(onChange);
        onChange({target:{value}});
      }
    },
    markup:()=>renderToStaticMarkup(draw()),
    async submit(){
      draw();
      assert.ok(handle);
      const form=new FormData();
      form.set('title',newTitle);form.set(bodyKey,newText);form.set('expectedRevision','3');
      state=await handle(state,form);
      return state;
    },
  };
}

function expectedCall(kind:'course'|'lesson',field:string){
  return [kind,scope,course,...(kind==='lesson'?[savedLesson]:[]),{title:newTitle,[field]:newText,expectedRevision:'3'}];
}

test('an unreadable course or lesson edit response retains both fields, offers exact reload and blocks a queued repeat',async()=>{
  for(const kind of ['course','lesson'] as const){
    const f=fixture(kind,async()=>{throw new TypeError(transportMarker);});
    f.input();
    assert.match(f.markup(),/<textarea[^>]*>New fictional text to retain/);
    const unknown=await f.submit();
    assert.equal(unknown.kind,'stale');
    const recovery=f.markup();
    assert.match(recovery,/The edit could not be confirmed/);
    assert.match(recovery,/readOnly=""[^>]*value="Updated fictional title"|value="Updated fictional title"[^>]*readOnly=""/i);
    assert.match(recovery,/<textarea[^>]*readonly=""[^>]*>New fictional text to retain/i);
    assert.match(recovery,/<button[^>]*disabled=""[^>]*>Save /);
    const href=contracts.classLearningHref(scope,undefined,course).replaceAll('&','&amp;');
    assert.ok(recovery.includes('href="'+href+'">Reload current draft (discards unsaved edits)</a>'));
    assert.doesNotMatch(recovery,/Synthetic network failure details|saved in the private draft|updated\./);
    assert.equal(await f.submit(),unknown);
    assert.deepEqual(f.calls,[expectedCall(kind,f.bodyKey)]);
  }
});

test('a confirmed draft edit and a known retryable field error retain existing behavior',async()=>{
  const success=fixture('course',async()=>({kind:'success',message:'Confirmed fictional edit.'}));
  success.input();
  assert.equal((await success.submit()).kind,'success');
  assert.match(success.markup(),/Confirmed fictional edit/);
  assert.doesNotMatch(success.markup(),/Reload current draft|New fictional text to retain/);
  assert.deepEqual(success.calls,[expectedCall('course',success.bodyKey)]);

  const error=fixture('lesson',async()=>({kind:'error',message:'Check the plain-text fields and try again.'}));
  error.input();
  assert.equal((await error.submit()).kind,'error');
  assert.match(error.markup(),/Check the plain-text fields/);
  assert.match(error.markup(),/<textarea[^>]*>New fictional text to retain/);
  assert.doesNotMatch(error.markup(),/Reload current draft|<button[^>]*disabled/);
  assert.deepEqual(error.calls,[expectedCall('lesson',error.bodyKey)]);
});

test('a framework-style control-flow rejection or ordinary nontransport exception is not reclassified',async()=>{
  const redirect=Object.assign(new Error('Synthetic route control flow'),{digest:'SYNTHETIC_REDIRECT'});
  const notFound=Object.assign(new Error('Synthetic route not found'),{digest:'SYNTHETIC_NOT_FOUND'});
  const lookalike=Object.assign(new Error('Synthetic nontransport rejection'),{name:'TypeError'});
  for(const failure of [redirect,notFound,lookalike,new Error('Synthetic service fault'),new RangeError('Synthetic range fault')]){
    const f=fixture('course',async()=>{throw failure;});
    f.input();
    await assert.rejects(f.submit(),error=>error===failure);
    assert.doesNotMatch(f.markup(),/The edit could not be confirmed|Reload current draft/);
    assert.deepEqual(f.calls,[expectedCall('course',f.bodyKey)]);
  }
});
