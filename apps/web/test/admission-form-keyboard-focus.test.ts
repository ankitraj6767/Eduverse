import assert from 'node:assert/strict';
import {existsSync,readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {dirname,resolve} from 'node:path';
import {test} from 'node:test';
import {fileURLToPath} from 'node:url';
import {compileFunction} from 'node:vm';
import {isValidElement,type ReactElement,type ReactNode} from 'react';
import ts from 'typescript';

const web=fileURLToPath(new URL('../',import.meta.url)),external=createRequire(import.meta.url);
const source='app/workspace/[schoolId]/admissions/forms/editor.tsx';
const schoolId='37c941f3-cc20-4cf1-8031-000000000101';
type Node=ReactElement<Record<string,unknown>>;
function flatten(value:ReactNode):Node[]{
  if(Array.isArray(value))return value.flatMap(flatten);
  if(!isValidElement(value))return [];
  const node=value as Node;
  return [node,...flatten(node.props.children as ReactNode)];
}
function fixture(pipelines:Parameters<typeof import('../app/workspace/[schoolId]/admissions/forms/editor').FormEditor>[0]['pipelines']=[]){
  const modules=new Map<string,unknown>(),values:unknown[]=[], refs:{current:unknown}[]=[];
  const focus:string[]=[], frames:Array<()=>void>=[];
  let stateIndex=0,refIndex=0,layout:(()=>void)|undefined,committedIds=new Set<string>();
  const focusable=(id:string)=>committedIds.has(id)?{focus:()=>focus.push(id)}:null;
  const commitLayout=()=>layout?.();
  function load(path:string):unknown{
    if(modules.has(path))return modules.get(path);
    const {outputText,diagnostics}=ts.transpileModule(readFileSync(path,'utf8'),{fileName:path,reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,
        esModuleInterop:true,ignoreDeprecations:'6.0'}});
    assert.deepEqual(diagnostics,[]);
    const module={exports:{}};
    const from=(name:string):unknown=>{
      if(name.endsWith('.module.css'))return {};
      if(name==='./actions')return {saveNewForm:()=>assert.fail('Editing cannot submit the form')};
      if(name==='react')return {
        useSyncExternalStore:()=>true,useActionState:()=>[{kind:'idle',messages:[]},()=>{},false],
        useLayoutEffect:(after:()=>void)=>{layout=after;},
        useRef(initial:unknown){
          const index=refIndex++;
          return refs[index]??(refs[index]={current:initial});
        },
        useState(initial:unknown){
          const index=stateIndex++;
          if(index>=values.length)values[index]=initial;
          return [values[index],(next:unknown)=>{values[index]=typeof next==='function'?next(values[index]):next;}];
        },
      };
      if(!name.startsWith('.'))return external(name);
      const local=resolve(dirname(path),name);
      return load([local,local+'.ts',local+'.tsx'].find(existsSync)??local);
    };
    compileFunction(outputText,['require','module','exports','document','requestAnimationFrame'],{filename:path})(
      from,module,module.exports,{getElementById:focusable},(frame:()=>void)=>frames.push(frame));
    modules.set(path,module.exports);
    return module.exports;
  }
  const {FormEditor}=load(resolve(web,source)) as typeof import('../app/workspace/[schoolId]/admissions/forms/editor');
  return {focus,render(){
    stateIndex=0;refIndex=0;layout=undefined;
    const form=FormEditor({schoolId,pipelines}) as Node;
    const nodes=flatten(form);
    committedIds=new Set(nodes.flatMap(node=>typeof node.props.id==='string'?[node.props.id]:[]));
    const ref=form.props.ref as {current:unknown}|undefined;
    if(ref)ref.current={querySelector:(selector:string)=>focusable(selector.slice(1))};
    commitLayout();
    for(const pending of frames.splice(0))pending();
    const find=(id:string)=>nodes.find(node=>node.props.id===id);
    return {
      assigns:(id:string)=>Boolean(find(id)),
      value:(id:string)=>find(id)?.props.value,
      options:(id:string)=>flatten(find(id)?.props.children as ReactNode).map(({props})=>({value:props.value,label:props.children})),
      button:(label:string)=>nodes.find(node=>node.type==='button'&&
        (node.props['aria-label']===label||[node.props.children].flat().join('')===label)),
      click(label:string){
        const target=this.button(label);
        assert.ok(target,'Missing button '+label);
        (target.props.onClick as ()=>void)();
      },
      type(id:string,value:string){
        const target=find(id);
        assert.ok(target);
        (target.props.onChange as (event:{target:{value:string}})=>void)({target:{value}});
      },
    };
  }};
}

test('removing an option focuses the nearest surviving choice without moving its selected value or altering the minimum',()=>{
  const f=fixture();
  f.render().click('Add question');
  assert.deepEqual(f.focus,[]);
  f.render().click('Add option');
  const options=f.render();
  assert.deepEqual(f.focus,['question-label-1','choice-4']);
  options.type('choice-4','Fictional last option');
  f.render().click('Remove option 2');
  const following=f.render();
  assert.deepEqual(f.focus,['question-label-1','choice-4','choice-4']);
  assert.equal(following.assigns('choice-3'),false);
  assert.equal(following.value('choice-4'),'Fictional last option');
  assert.equal(following.button('Remove option 1'),undefined);

  following.click('Add option');
  f.render().click('Remove option 3');
  const previous=f.render();
  assert.equal(previous.assigns('choice-5'),false);
  assert.equal(f.focus.at(-1),'choice-4');
  assert.equal(previous.value('choice-4'),'Fictional last option');
});

test('removing a question focuses the next or previous question, or Add question when the list becomes empty',()=>{
  const f=fixture();
  f.render().click('Add question');
  f.render().click('Add question');
  const both=f.render();
  assert.deepEqual(f.focus,['question-label-1','question-label-4']);
  both.click('Remove question 1');
  const one=f.render();
  assert.equal(one.assigns('question-label-1'),false);
  assert.equal(f.focus.at(-1),'question-label-4');
  assert.equal(f.focus.length,3);
  one.click('Add question');
  f.render().click('Remove question 2');
  const prior=f.render();
  assert.equal(f.focus.at(-1),'question-label-4');
  assert.equal(f.focus.length,5);
  prior.click('Remove question 1');
  const none=f.render();
  assert.equal(f.focus.at(-1),'admission-add-question');
  assert.equal(f.focus.length,6);
  assert.equal(none.button('Add question')?.props.disabled,false);
  none.type('admission-form-title','Other fictional title');
  f.render();
  assert.equal(f.focus.length,6,'an unrelated edit must not pull focus back');
});


test('same authorized pipeline names remain different selectable form destinations',()=>{
  const base='37c941f3-cc20-4cf1-8031-',createdAt='2026-11-28T09:00:00Z';
  const first={id:base+'000000000201',label:'Shared name',createdAt};
  const second={id:base+'000000000202',label:'Shared name',createdAt};
  const unique={id:base+'000000000203',label:'Different name',createdAt};
  const f=fixture([first,unique,second]);
  const editor=f.render();
  assert.deepEqual(editor.options('admission-form-pipeline'),[
    {value:'',label:'Choose a pipeline'},
    {value:first.id,label:first.label+' (pipeline ID '+first.id+')'},
    {value:unique.id,label:unique.label},
    {value:second.id,label:second.label+' (pipeline ID '+second.id+')'},
  ]);
  editor.type('admission-form-pipeline',second.id);
  assert.equal(f.render().value('admission-form-pipeline'),second.id);
  const only=fixture([unique]).render();
  assert.deepEqual(only.options('admission-form-pipeline'),[{value:'',label:'Choose a pipeline'},{value:unique.id,label:unique.label}]);
});
