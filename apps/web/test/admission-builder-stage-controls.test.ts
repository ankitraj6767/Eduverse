import assert from 'node:assert/strict';
import {existsSync, readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {dirname, resolve} from 'node:path';
import {test} from 'node:test';
import {fileURLToPath} from 'node:url';
import {compileFunction} from 'node:vm';
import {isValidElement, type ReactElement, type ReactNode} from 'react';
import {renderToStaticMarkup} from 'react-dom/server';
import ts from 'typescript';

const web = fileURLToPath(new URL('../', import.meta.url)), external = createRequire(import.meta.url);
const source = 'app/workspace/[schoolId]/admissions/pipelines/new/form.tsx';
const schoolId = '37c941f3-cc20-4cf1-8031-000000000101';
const stage = [
  {id:1,key:'intake',label:'Intake',outcome:'OPEN'},
  {id:2,key:'review',label:'Review',outcome:'OPEN'},
  {id:3,key:'approved',label:'Approved',outcome:'ADMITTED'},
];
const edge = [
  {id:4,from:'1',to:'2'},
  {id:5,from:'2',to:'3'},
  {id:6,from:'2',to:'1'},
];
type Element = ReactElement<Record<string,unknown>>;
function every(value: ReactNode): Element[] {
  if (Array.isArray(value)) return value.flatMap(child=>every(child));
  if (!isValidElement(value)) return [];
  const element = value as Element;
  return [element,...every(element.props.children as ReactNode)];
}
function fixture() {
  const states: unknown[] = ['Fictional workflow',stage,edge,1,[],undefined,null];
  const modules = new Map<string,unknown>();
  let cursor = 0;
  function load(path: string): unknown {
    if (modules.has(path)) return modules.get(path);
    const {outputText,diagnostics} = ts.transpileModule(readFileSync(path,'utf8'),{fileName:path,reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,
        esModuleInterop:true,ignoreDeprecations:'6.0'}});
    assert.deepEqual(diagnostics,[]);
    const module = {exports:{}};
    const from = (name: string):unknown => {
      if (name.endsWith('.module.css')) return {};
      if (name === './actions') return {publishPipeline:()=>assert.fail('Editing must not publish')};
      if (name === 'react') return {
        useRef:(current:unknown)=>({current}),useSyncExternalStore:()=>true,useActionState:()=>[{errors:[]},()=>{},false],
        useState(initial:unknown){
          const position=cursor++;
          if(position>=states.length) states[position]=initial;
          return [states[position],(next:unknown)=>{states[position]=typeof next==='function'?next(states[position]):next;}];
        },
      };
      if (!name.startsWith('.')) return external(name);
      const local=resolve(dirname(path),name);
      return load([local,local+'.ts',local+'.tsx'].find(existsSync)??local);
    };
    compileFunction(outputText,['require','module','exports','requestAnimationFrame'],{filename:path})(
      from,module,module.exports,()=>{});
    modules.set(path,module.exports);
    return module.exports;
  }
  const {PipelineBuilder}=load(resolve(web,source)) as typeof import('../app/workspace/[schoolId]/admissions/pipelines/new/form');
  return function render() {
    cursor=0;
    const view=PipelineBuilder({schoolId});
    const elements=every(view);
    const node=(id:string)=>{
      const match=elements.find(element=>element.props.id===id);
      assert.ok(match,'Missing '+id);
      return match;
    };
    const radio=(value:number)=>{
      const match=elements.find(element=>element.type==='input'&&element.props.name==='entry'&&element.props.value===value);
      assert.ok(match,'Missing entry choice '+value);
      return match.props;
    };
    return {
      html:renderToStaticMarkup(view),radio,
      value:(id:string)=>node(id).props.value,
      choices:(id:string)=>every(node(id).props.children as ReactNode).filter(item=>item.type==='option').map(option=>option.props.value),
      change(id:string,value:string){
        const cb=node(id).props.onChange as (event:{target:{value:string}})=>void;
        cb({target:{value}});
      },
      chooseEntry(value:number){(radio(value).onChange as ()=>void)();},
      review(){
        const form=elements.find(element=>element.type==='form');
        assert.ok(form);
        (form.props.onSubmit as (event:{preventDefault:()=>void})=>void)({preventDefault:()=>{}});
      },
    };
  };
}

test('final stages can be destinations but cannot be selected as entries or transition origins',()=>{
  const render=fixture(), initial=render();
  assert.equal(initial.radio(3).disabled,true);
  assert.equal(initial.radio(1).disabled,false);
  assert.deepEqual(initial.choices('edge-from-4'),['',1,2]);
  assert.deepEqual(initial.choices('edge-to-4'),['',1,2,3]);
  initial.review();
  assert.match(render().html,/Review Fictional workflow/);
});

test('making a current stage terminal repairs only the affected source and entry selections',()=>{
  const render=fixture();
  render().change('stage-outcome-1','REJECTED');
  const edited=render();
  assert.equal(edited.radio(1).disabled,true);
  assert.equal(edited.radio(1).checked,false);
  assert.equal(edited.radio(2).checked,false);
  assert.equal(edited.value('edge-from-4'),'');
  assert.equal(edited.value('edge-to-4'),'2');
  assert.equal(edited.value('edge-from-5'),'2');
  assert.equal(edited.value('edge-to-6'),'1');
  assert.deepEqual(edited.choices('edge-from-4'),['',2]);
  assert.match(edited.html,/role="status">Entry point cleared. Choose an in-progress stage as the entry point. Reconnect 1 outgoing transition from an in-progress stage/);
  edited.chooseEntry(2);
  const resumed=render();
  assert.equal(resumed.radio(2).checked,true);
  resumed.change('stage-outcome-1','OPEN');
  const eligibleAgain=render();
  assert.equal(eligibleAgain.radio(1).disabled,false);
  assert.deepEqual(eligibleAgain.choices('edge-from-4'),['',1,2]);
  assert.equal(eligibleAgain.value('edge-from-4'),'');
  assert.equal(eligibleAgain.radio(2).checked,true);
});

test('making a non-entry stage terminal explains multiple outgoing changes and keeps the entry and incoming choice',()=>{
  const render=fixture();
  render().change('stage-outcome-2','WITHDRAWN');
  const edited=render();
  assert.equal(edited.radio(1).checked,true);
  assert.equal(edited.value('edge-to-4'),'2');
  assert.equal(edited.value('edge-from-5'),'');
  assert.equal(edited.value('edge-from-6'),'');
  assert.match(edited.html,/role="status">Reconnect 2 outgoing transitions from an in-progress stage/);
  assert.doesNotMatch(edited.html,/Entry point cleared/);
});

test('prepublication review distinguishes each exact direction between same-named stages',()=>{
  const render=fixture();
  render().change('stage-label-1','Review');
  render().review();
  const {html}=render();
  assert.match(html,/Review Fictional workflow/);
  assert.match(html,/<li>Review \(intake\) → Review \(review\)<\/li>/);
  assert.match(html,/<li>Review \(review\) → Approved<\/li>/);
  assert.match(html,/<li>Review \(review\) → Review \(intake\)<\/li>/);
  assert.doesNotMatch(html,/<li>Review → Review<\/li>/);
  assert.match(html,/<input(?=[^>]*name="confirmed")(?=[^>]*required="")[^>]*>/);
});

test('stage qualification handles spoken collisions and does not match a literal authored label',()=>{
  const render=fixture();
  render().change('stage-label-1','Réview   Group');
  render().change('stage-label-2','Re\u0301view Group');
  render().change('stage-label-3','Réview Group (intake)');
  render().review();
  const {html}=render();
  assert.match(html,/<li>Réview   Group \(intake\) → Re\u0301view Group \(review\)<\/li>/);
  assert.match(html,/<li>Re\u0301view Group \(review\) → Réview Group \(intake\) \(approved\)<\/li>/);
  assert.match(html,/<li>Re\u0301view Group \(review\) → Réview   Group \(intake\)<\/li>/);
});

test('distinct plain labels retain the existing reviewed transition text',()=>{
  const render=fixture();
  render().review();
  const {html}=render();
  assert.match(html,/<li>Intake → Review<\/li>/);
  assert.match(html,/<li>Review → Approved<\/li>/);
  assert.match(html,/<li>Review → Intake<\/li>/);
});
