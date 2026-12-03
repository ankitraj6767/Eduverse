import assert from 'node:assert/strict';
import {existsSync,readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {dirname,resolve} from 'node:path';
import test from 'node:test';
import {fileURLToPath} from 'node:url';
import {compileFunction} from 'node:vm';
import * as react from 'react';
import ts from 'typescript';
import type {SurveySave} from '../app/workspace/[schoolId]/staff-surveys/actions';

const web=fileURLToPath(new URL('../',import.meta.url)),external=createRequire(import.meta.url);
const school='0a30c4a2-9d34-4df3-9c46-d34b2e50a024',survey='df62e984-fa6c-4982-b3e2-77385dae6ac7';
const token='unrelated-synthetic-staff-scope',origin='http://127.0.0.1:8080';
const api='/api/v1/schools/'+school+'/staff-surveys',exact=api+'/'+survey;
const folder=resolve(web,'app/workspace/[schoolId]/staff-surveys');
const draft={id:survey,title:'Synthetic definition',questions:[{prompt:'Fixture meeting time?',choices:['First','Second']}],
  state:'DRAFT' as 'DRAFT'|'OPEN'|'CLOSED',revision:4};
const updated={title:draft.title,questions:[{prompt:draft.questions[0].prompt,choices:['First','Third']}]};
const idle={kind:'idle' as const};
type Reducer=(prior:SurveySave,form:FormData)=>Promise<SurveySave>;
type Node=react.ReactElement<Record<string,unknown>>;
type Hooks={index:number;values:unknown[];context?:unknown;reducer?:Reducer;ref?:{current:unknown};edit?:boolean};
function nodes(value:unknown):Node[]{
  if(Array.isArray(value))return value.flatMap(nodes);
  if(!react.isValidElement<Record<string,unknown>>(value))return [];
  return [value,...nodes(value.props.children)];
}
function form(confirmed=true){
  const body=new FormData();
  if(confirmed)body.set('confirmed','yes');
  body.set('target','OPEN');
  return body;
}
function fixture(publishStatus=200){
  const calls:{method:string;path:string;body:unknown}[]=[],modules=new Map<string,Record<string,unknown>>();
  let record={...draft},active:Hooks|undefined;
  let began=()=>{},finish=()=>{};
  const started=new Promise<void>(resolve=>{began=resolve;});
  const pause=new Promise<void>(resolve=>{finish=resolve;});
  const hooks={
    ...react,useSyncExternalStore:()=>true,useContext:()=>active?.context??null,
    useRef:(value:unknown)=>{assert.ok(active); return active.ref??={current:value};},
    useState:(initial:unknown)=>{
      assert.ok(active);const index=active.index++,values=active.values;
      if(!(index in values))values[index]=active.edit&&index===3?updated:typeof initial==='function'?initial():initial;
      return [values[index],(next:unknown)=>{values[index]=next;}];
    },
    useActionState:(reducer:Reducer)=>{assert.ok(active);active.reducer=reducer;return [idle,()=>{},false];},
  };
  const transport:typeof fetch=async(url,options)=>{
    assert.ok(url instanceof URL);
    assert.equal(url.origin,origin);
    assert.equal(options?.cache,'no-store');
    assert.equal(new Headers(options?.headers).get('Authorization'),'Bearer '+token);
    const path=url.pathname,method=options?.method??'',body=options?.body?JSON.parse(String(options.body)):undefined;
    assert.equal(url.search,'');
    calls.push({method,path,body});
    if(path==='/api/v1/me/schools')return Response.json([{id:school,slug:'synthetic-school',displayName:'Synthetic school',
      permissions:['surveys.manage']}]);
    if(path===api+'/capabilities')return Response.json({canManage:true,canRespond:false,canReadResults:false,
      privacyNotice:'Synthetic notice',authorGuidance:'Synthetic question guidance'});
    if(method==='GET'&&path===exact)return Response.json(record);
    assert.equal(method,'PUT');
    assert.equal(body.expectedRevision,record.revision);
    if(path===exact+'/state'){
      assert.equal(body.state,'OPEN');
      began();await pause;
      record={...record,state:'OPEN',revision:record.revision+1};
      return publishStatus===200?Response.json({id:survey,state:record.state,revision:record.revision}):new Response(null,{status:publishStatus});
    }
    assert.equal(path,exact);
    assert.deepEqual(body.questions,updated.questions);
    record={...record,...updated,revision:record.revision+1};
    return Response.json({id:survey,state:record.state,revision:record.revision});
  };
  function load(file:string):Record<string,unknown>{
    const cached=modules.get(file);
    if(cached)return cached;
    const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,esModuleInterop:true}});
    assert.deepEqual(diagnostics,[]);
    const mod={exports:{}};modules.set(file,mod.exports);
    compileFunction(outputText,['require','module','exports','fetch','process'],{filename:file})((name:string)=>{
      if(name==='server-only'||name.endsWith('.module.css'))return {};
      if(name==='react')return hooks;
      if(name==='next/navigation')return {notFound:()=>{throw Error('Synthetic not found');},redirect:()=>{throw Error('Synthetic redirect');}};
      if(name==='next/headers')return {headers:async()=>new Headers({Origin:origin})};
      if(!name.startsWith('.'))return external(name);
      const path=resolve(dirname(file),name);
      if(path===resolve(web,'lib/auth'))return {sessionToken:async()=>token,appOrigin:()=>origin};
      return load([path,path+'.ts',path+'.tsx'].find(existsSync)??path);
    },mod,mod.exports,transport,{env:{EDUVERSE_API_ORIGIN:origin}});
    return mod.exports;
  }
  async function bind(){
    const page=load(resolve(folder,'[surveyId]/page.tsx')) as typeof import('../app/workspace/[schoolId]/staff-surveys/[surveyId]/page');
    const forms=load(resolve(folder,'forms.tsx'));
    const elements=nodes(await page.default({params:Promise.resolve({schoolId:school,surveyId:survey})}));
    const boundary=elements.find(node=>node.type===forms.SurveyExactDraftReview);
    const controls=elements.filter(node=>node.type===forms.SurveyDraftForm||node.type===forms.SurveyStateForm);
    const boundaryHooks:Hooks={index:0,values:[]};
    function render(){
      let context:unknown;
      if(boundary){
        active=boundaryHooks;active.index=0;
        context=(boundary.type as (props:Node['props'])=>Node)(boundary.props).props.value;
        active=undefined;
      }
      return new Map(controls.map(control=>{
        const edit=control.type===forms.SurveyDraftForm;
        active={index:0,values:[],context,edit};
        const view=(control.type as (props:Node['props'])=>unknown)(control.props);
        const reducer=active.reducer;
        active=undefined;
        assert.ok(reducer);
        return [edit?'edit':'state',{reducer,disabled:nodes(view).find(node=>node.type==='fieldset')?.props.disabled}];
      }));
    }
    return {render,key:boundary?.key};
  }
  return {calls,bind,started,release:()=>finish()};
}

test('one mounted survey revision blocks a sibling draft edit before repaint and after an unknown publication result',async()=>{
  const f=fixture(503);
  const draftView=await f.bind();
  const initial=draftView.render();
  const publish=initial.get('state')!,edit=initial.get('edit')!;
  assert.equal(publish.disabled,false);
  assert.equal(edit.disabled,false);
  const pending=publish.reducer(idle,form());
  await f.started;
  try{
    const callCount=f.calls.length;
    assert.deepEqual(await edit.reducer(idle,form()),idle);
    assert.equal(f.calls.length,callCount,'the sibling may not even dispatch its preflight');
    assert.equal(draftView.render().get('edit')!.disabled,true);
  }finally{f.release();}
  assert.equal((await pending).kind,'uncertain');
  assert.equal(draftView.key,[school,survey,draft.revision].join(':'));
  assert.equal(draftView.render().get('edit')!.disabled,true);
  const callCount=f.calls.length;
  assert.deepEqual(await publish.reducer(idle,form()),idle);
  assert.equal(f.calls.length,callCount);
  assert.deepEqual(f.calls.filter(call=>call.method==='PUT'),[
    {method:'PUT',path:exact+'/state',body:{state:'OPEN',expectedRevision:4}},
  ]);
  const reread=await f.bind();
  assert.equal(reread.render().has('edit'),false);
  assert.equal(reread.render().get('state')!.disabled,false);
});

test('an invalid review sends nothing and leaves valid sibling work available',async()=>{
  const f=fixture();
  const view=await f.bind();
  const controls=view.render();
  const before=f.calls.length;
  assert.equal((await controls.get('state')!.reducer(idle,form(false))).kind,'invalid');
  assert.equal(f.calls.length,before);
  assert.equal(view.render().get('edit')!.disabled,false);
  assert.equal((await controls.get('edit')!.reducer(idle,form())).kind,'saved');
  assert.equal(view.render().get('state')!.disabled,true);
  const after=f.calls.length;
  assert.deepEqual(await controls.get('state')!.reducer(idle,form()),idle);
  assert.equal(f.calls.length,after);
  assert.equal(f.calls.filter(call=>call.method==='PUT').length,1);
});
