import assert from 'node:assert/strict';
import {existsSync,readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {dirname,resolve} from 'node:path';
import test from 'node:test';
import {fileURLToPath} from 'node:url';
import {compileFunction} from 'node:vm';
import * as react from 'react';
import {renderToStaticMarkup} from 'react-dom/server';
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
function fixture(publishStatus=200,results?:()=>Response,canReadResults=true){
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
      permissions:[results?'surveys.results.read':'surveys.manage']}]);
    if(path===api+'/capabilities')return Response.json({canManage:!results,canRespond:false,canReadResults:!!results&&canReadResults,
      privacyNotice:'Synthetic notice',authorGuidance:'Synthetic question guidance'});
    if(results&&method==='GET'&&path===exact+'/results')return results();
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
  async function readResults(){
    const page=load(resolve(folder,'results/[surveyId]/page.tsx')) as typeof import('../app/workspace/[schoolId]/staff-surveys/results/[surveyId]/page');
    const element=await page.default({params:Promise.resolve({schoolId:school,surveyId:survey})});
    return renderToStaticMarkup(react.createElement(react.Fragment,null,element.props.children));
  }
  return {calls,bind,readResults,started,release:()=>finish()};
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

const closed={id:survey,title:'Synthetic closed report',privacyNotice:'Confidential, not anonymous.',
  questions:[{status:'AVAILABLE',questionIndex:0,prompt:'Synthetic published prompt',
    counts:[{choiceIndex:0,label:'Fixture first choice',count:6},{choiceIndex:1,label:'Fixture second choice',count:5}]},
  {status:'SUPPRESSED',questionIndex:1,prompt:'Synthetic private tally',counts:null}]};
const closedReads=['/api/v1/me/schools',api+'/capabilities',exact+'/results']
  .map(path=>({path,method:'GET',body:undefined}));
const canonicalType={'Content-Type':'application/json; charset=utf-8'};
for(const [caseName,init] of [
  ['partial status',{status:206,headers:canonicalType}],
  ['ranged 200',{headers:{...canonicalType,'Content-Range':'bytes 0-50/200'}}],
  ['wrong MIME',{headers:{'Content-Type':'text/plain'}}],
  ['queued status',{status:202,headers:canonicalType}],
] as const){
  test('closed results never present aggregate data for '+caseName,async()=>{
    const f=fixture(200,()=>new Response(JSON.stringify(closed),init));
    const html=await f.readResults();
    assert.match(html,/Results temporarily unavailable/);
    assert.match(html,/A complete result could not be confirmed/);
    assert.ok(html.includes('href="/workspace/'+school+'/staff-surveys/results/'+survey+'">Check these results again</a>'));
    assert.doesNotMatch(html,/Synthetic closed report|Confidential, not anonymous|Synthetic published prompt|Fixture first choice|Synthetic private tally|<dl>/);
    assert.deepEqual(f.calls,closedReads);
  });
}
test('canonical closed result retains both available and suppressed states under result-only authority',async()=>{
  const f=fixture(200,()=>new Response(JSON.stringify(closed),{headers:canonicalType}));
  const html=await f.readResults();
  assert.match(html,/Synthetic closed report/);
  assert.match(html,/Fixture first choice<\/dt><dd>6<\/dd>/);
  assert.match(html,/Synthetic private tally<\/h3><p>Counts hidden under the survey privacy rules\./);
  assert.equal((html.match(/<dl>/g)??[]).length,1);
  assert.doesNotMatch(html,/Check these results again/);
  assert.deepEqual(f.calls,closedReads);
});
test('disabled capability and closed-result denial stay not found',async()=>{
  const disabled=fixture(200,()=>{throw Error('Unreachable aggregate');},false);
  await assert.rejects(disabled.readResults(),/Synthetic not found/);
  assert.deepEqual(disabled.calls,closedReads.slice(0,2));
  const denied=fixture(200,()=>new Response(null,{status:404}));
  await assert.rejects(denied.readResults(),/Synthetic not found/);
  assert.deepEqual(denied.calls,closedReads);
});

for(const [name,body] of [
  ['wrong survey ID',{...closed,id:'ab62e984-fa6c-4982-b3e2-77385dae6ac7'}],
  ['reordered questions',{...closed,questions:[...closed.questions].reverse()}],
  ['under-threshold tally',{...closed,questions:[{...closed.questions[0],counts:[
    {...closed.questions[0].counts![0],count:4},closed.questions[0].counts![1],
  ]},closed.questions[1]]}],
  ['counts on a suppressed question',{...closed,questions:[closed.questions[0],
    {...closed.questions[1],counts:[{choiceIndex:0,label:'Private fixture',count:4}]}]}],
] as const){
  test('closed results offer an exact retry without presenting data for '+name,async()=>{
    const f=fixture(200,()=>Response.json(body));
    assertUnavailableResults(await f.readResults());
    assert.deepEqual(f.calls,closedReads);
  });
}
test('closed results offer an exact retry after truncated JSON or a failed response body',async()=>{
  for(const response of [
    ()=>new Response(JSON.stringify(closed).slice(0,-1),{headers:canonicalType}),
    ()=>new Response(new ReadableStream({start(controller){controller.error(new TypeError('Synthetic interrupted body'));}}),
      {headers:canonicalType}),
  ]){
    const f=fixture(200,response);
    assertUnavailableResults(await f.readResults());
    assert.deepEqual(f.calls,closedReads);
  }
});
test('closed results project only authorized fields from an otherwise valid aggregate',async()=>{
  const f=fixture(200,()=>Response.json({...closed,total:4555567,ballots:[{subject:'Private Fixture Subject',picks:[0,1]}],
    questions:[closed.questions[0],{...closed.questions[1],raw:'Private fixture tally'}]}));
  const html=await f.readResults();
  assert.match(html,/Fixture first choice<\/dt><dd>6<\/dd>/);
  assert.doesNotMatch(html,/Private Fixture Subject|4555567|Private fixture tally/);
  assert.deepEqual(f.calls,closedReads);
});
function assertUnavailableResults(html:string){
  assert.match(html,/Results temporarily unavailable/);
  assert.ok(html.includes('href="/workspace/'+school+'/staff-surveys/results/'+survey+'">Check these results again</a>'));
  assert.doesNotMatch(html,/Synthetic closed report|Confidential, not anonymous|Synthetic published prompt|Fixture first choice|Synthetic private tally|Private fixture|<dl>/);
}
