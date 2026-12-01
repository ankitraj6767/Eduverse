import assert from 'node:assert/strict';
import {existsSync,readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {dirname,resolve} from 'node:path';
import {test} from 'node:test';
import {fileURLToPath} from 'node:url';
import {compileFunction} from 'node:vm';
import {createElement,isValidElement,type ReactElement,type ReactNode} from 'react';
import {renderToStaticMarkup} from 'react-dom/server';
import ts from 'typescript';
import type {ProgramsDraftResult} from '../app/workspace/[schoolId]/academic-programs-draft/actions.ts';
import type {AcademicProgramsContent} from '../lib/academic-programs-draft-contracts.ts';

const web=fileURLToPath(new URL('../',import.meta.url)), external=createRequire(import.meta.url);
const school='21284193-85cd-47a5-93d3-000000000001',other='21284193-85cd-47a5-93d3-000000000002';
const path='/workspace/'+school+'/academic-programs-draft', route='app/workspace/[schoolId]/academic-programs-draft';
const api='/api/v1/schools/'+school+'/website/pages/academic-programs/draft', member='/api/v1/me/schools';
const origin='https://eduverse.example', bearer='fixture-programs-drafter', cryptoKey=new Uint8Array(32).fill(19);
const source:AcademicProgramsContent={title:'Saved synthetic draft',blocks:[
  {kind:'PROGRAMS',heading:'Programmes',items:[{title:'B.Tech (Synthetic)',summary:'Original summary.'}]},
  {kind:'OVERVIEW',heading:'Overview',body:'Synthetic policy.'},
]};
const revised:AcademicProgramsContent={...source,title:'Reviewed replacement',blocks:[source.blocks[1]!,source.blocks[0]!]};
const json=(body:unknown,init?:ResponseInit)=>Response.json(body,{headers:{'cache-control':'no-store'},...init});
const denied=new Error('synthetic denied'),renew=new Error('synthetic renewal');
type Submit=(previous:ProgramsDraftResult,data:FormData)=>Promise<ProgramsDraftResult>;
type Props={children?:ReactNode;[key:string]:unknown};
function elements(value:ReactNode):ReactElement<Props>[]{
  if(Array.isArray(value))return value.flatMap(elements);
  if(!isValidElement<Props>(value))return [];
  return [value,...elements(value.props.children)];
}

function fixture({revision=2,draft=source,readyInitial=true,write,browserFailure}:{
  revision?:number;draft?:AcademicProgramsContent|null;readyInitial?:boolean;
  write?:(expected:number)=>Response;browserFailure?:Error;
}={}){
  let latest={revision,draft},grant=true,token=bearer,originHeader=origin,ready=readyInitial;
  const calls:{method:string;path:string;payload?:unknown}[]=[];
  const fetchFixture:typeof fetch=async(url,options)=>{
    assert.ok(url instanceof URL);assert.equal(url.origin,'http://127.0.0.1:8080');assert.equal(url.search,'');
    assert.equal(options?.cache,'no-store');assert.equal(options?.redirect,'error');
    assert.equal(new Headers(options?.headers).get('Authorization'),'Bearer '+token);
    const method=String(options?.method),payload=typeof options?.body==='string'?JSON.parse(options.body) as unknown:undefined;
    calls.push({method,path:url.pathname,...(payload===undefined?{}:{payload})});
    if(url.pathname===member){
      assert.equal(method,'GET');
      return Response.json([school,other].map(id=>({id,displayName:'Synthetic school',slug:'synthetic-school',permissions:grant?['website.pages.draft']:[]})));
    }
    assert.equal(url.pathname,api);
    if(method==='GET')return json(latest);
    assert.equal(method,'PUT');
    assert.ok(payload&&typeof payload==='object'&&'expectedRevision' in payload&&typeof payload.expectedRevision==='number');
    const {expectedRevision,...content}=payload;
    if(write)return write(expectedRevision);
    latest={revision:expectedRevision+1,draft:content as AcademicProgramsContent};
    return json({revision:latest.revision});
  };
  const modules=new Map<string,Record<string,unknown>>();
  let state:(unknown[]) = [],cursor=0,result:ProgramsDraftResult={kind:'idle'},dispatch:Submit|undefined;
  function load(file:string):Record<string,unknown>{
    const prior=modules.get(file);if(prior)return prior;
    const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,target:ts.ScriptTarget.ES2022,jsx:ts.JsxEmit.ReactJSX,esModuleInterop:true}});
    assert.deepEqual(diagnostics,[]);
    const mod:{exports:Record<string,unknown>}={exports:{}};modules.set(file,mod.exports);
    compileFunction(outputText,['require','module','exports','fetch','process'])((name:string)=>{
      if(name==='server-only'||name.endsWith('.module.css'))return {};
      if(name==='next/navigation')return {notFound:()=>{throw denied;},redirect:()=>{throw renew;}};
      if(name==='next/headers')return {headers:async()=>new Headers({origin:originHeader})};
      if(name==='next/link')return ({children,href}:{children?:ReactNode;href:string})=>createElement('a',{href},children);
      if(name==='react'&&file.endsWith('/edit/editor.tsx'))return {
        useState:(initial:unknown)=>{const i=cursor++;if(!(i in state))state[i]=initial;
          return [state[i],(value:unknown)=>{state[i]=typeof value==='function'?value(state[i]):value;}];},
        useActionState:(callback:Submit)=>{dispatch=callback;return [result,()=>{},false];},
        useSyncExternalStore:()=>ready,
      };
      if(!name.startsWith('.'))return external(name);
      const absolute=resolve(dirname(file),name);
      if(absolute===resolve(web,'lib/auth'))return {sessionToken:async()=>token,appOrigin:()=>origin,key:()=>cryptoKey};
      if(browserFailure&&file.endsWith('/edit/editor.tsx')&&name==='../actions')return {
        saveReviewedProgramsDraft:async()=>{throw browserFailure;},
      };
      return load([absolute,absolute+'.ts',absolute+'.tsx'].find(existsSync)??absolute);
    },mod,mod.exports,fetchFixture,{env:{EDUVERSE_API_ORIGIN:'http://127.0.0.1:8080'}});
    return mod.exports;
  }
  type Route={default:(input:{params:Promise<{schoolId:string}>})=>Promise<ReactNode>};
  const loadRoute=(file:string)=>load(resolve(web,route,file)) as Route;
  const actions=()=>load(resolve(web,route,'actions.ts')) as typeof import('../app/workspace/[schoolId]/academic-programs-draft/actions.ts');
  const editor=()=>load(resolve(web,route,'edit/editor.tsx')) as typeof import('../app/workspace/[schoolId]/academic-programs-draft/edit/editor.tsx');
  type EditorProps=Parameters<ReturnType<typeof editor>['ProgramsDraftEditor']>[0];
  const renderEditor=(props:EditorProps)=>{cursor=0;return editor().ProgramsDraftEditor(props);};
  const call=(tree:ReactNode,text:string,method:'onClick'|'onChange',argument?:unknown)=>{
    const content=(value:ReactNode):string=>Array.isArray(value)?value.map(content).join(''):typeof value==='string'||typeof value==='number'?String(value):'';
    const candidate=elements(tree).find(node=>node.type==='button'&&content(node.props.children)===text);
    assert.ok(candidate,'missing '+text);assert.equal(typeof candidate.props[method],'function');
    (candidate.props[method] as (arg:unknown)=>void)(argument);
  };
  const fill=(tree:ReactNode,label:string,value:string)=>{
    const field=elements(tree).find(node=>node.type==='label'&&
      (Array.isArray(node.props.children)?node.props.children.filter(part=>typeof part==='string'||typeof part==='number').join(''):node.props.children)===label);
    assert.ok(field,'missing '+label);
    const input=elements(field.props.children).find(node=>node.type==='input');
    assert.ok(input);assert.equal(typeof input.props.onChange,'function');
    (input.props.onChange as (arg:unknown)=>void)({target:{value}});
  };
  return {calls,renderEditor,call,fill,enable(){ready=true;},setRevision(value:number){latest={...latest,revision:value};},
    revoke(){grant=false;},switchToken(){token='different-synthetic-bearer';},wrongOrigin(){originHeader='https://elsewhere.example';},
    read:async()=>renderToStaticMarkup(await loadRoute('page.tsx').default({params:Promise.resolve({schoolId:school})})),
    async openEditor(){
      const page=await loadRoute('edit/page.tsx').default({params:Promise.resolve({schoolId:school})});
      const mounted=elements(page).find(node=>node.type===editor().ProgramsDraftEditor);
      assert.ok(mounted,'exact edit route passes verified props to actual editor');
      state=[];result={kind:'idle'};
      return mounted.props as unknown as EditorProps;
    },
    async submit(confirmed:boolean){
      assert.ok(dispatch);
      const data=new FormData();
      if(confirmed)data.set('confirm','yes');
      result=await dispatch(result,data);
      return result;
    },
    invoke:(target:string,ticket:string,content:unknown,confirm:boolean)=>actions().saveReviewedProgramsDraft(target,ticket,content,confirm),
  };
}
const writes=(f:ReturnType<typeof fixture>)=>f.calls.filter(({method})=>method==='PUT');

async function review(f:ReturnType<typeof fixture>){
  const props=await f.openEditor();
  f.fill(f.renderEditor(props),'Draft title','  Reviewed replacement  ');
  f.call(f.renderEditor(props),'Move Overview up','onClick');
  f.call(f.renderEditor(props),'Review private draft','onClick');
  f.renderEditor(props);
  return props;
}

test('ordinary scoped read opens the real editor and reviewed save sends only the exact new ordered private revision',async()=>{
  const f=fixture({readyInitial:false});
  const read=await f.read();
  assert.ok(read.includes('href="'+path+'/edit">Edit private draft</a>'),'missing exact private edit entry');
  const opened=await f.openEditor();
  const cold=renderToStaticMarkup(f.renderEditor(opened));
  assert.match(cold,/<fieldset disabled=""/);
  assert.doesNotMatch(cold,/Save private draft/);
  f.enable();
  const props=await review(f),preview=renderToStaticMarkup(f.renderEditor(props));
  assert.match(preview,/Reviewed replacement/);
  assert.match(preview,/Reviewed draft text/);
  assert.ok(preview.indexOf('Overview: Overview')<preview.indexOf('Programs: Programmes'));
  assert.deepEqual(writes(f),[]);
  assert.deepEqual(await f.submit(false),{kind:'idle'});
  assert.deepEqual(writes(f),[]);
  assert.deepEqual(await f.submit(true),{kind:'saved',revision:3});
  assert.deepEqual(writes(f),[{method:'PUT',path:api,payload:{expectedRevision:2,...revised}}]);
  assert.deepEqual(f.calls.slice(-3).map(({method,path})=>[method,path]),[['GET',member],['GET',api],['PUT',api]]);
  const result=renderToStaticMarkup(f.renderEditor(props));
  assert.match(result,/Private draft revision 3 saved\. Nothing was published/);
  assert.doesNotMatch(result,/Save private draft/);
  assert.deepEqual(await f.submit(true),{kind:'saved',revision:3});
  assert.equal(writes(f).length,1);
  assert.match(await f.read(),/Saved draft revision 3/);
});

test('unknown or conflicting receipts keep reviewed text in-tab, omit success and never retry',async()=>{
  for(const [write,kind] of [
    [()=>new Response(null,{status:409}),'reload'],
    [()=>new Response(null,{status:503}),'uncertain'],
    [()=>{throw new DOMException('synthetic lost receipt','TimeoutError');},'uncertain'],
    [()=>json({revision:3},{status:202,headers:{'cache-control':'no-store'}}),'uncertain'],
    [()=>json({revision:3},{headers:{'content-range':'bytes 0-4/7','cache-control':'no-store'}}),'uncertain'],
    [()=>json({revision:4}),'uncertain'],
    [()=>new Response('{"revision":4,"revision":3}',{headers:{'content-type':'application/json','cache-control':'no-store'}}),'uncertain'],
    [()=>json({revision:3,other:'not a receipt'}),'uncertain'],
  ] as const){
    const f=fixture({write}),props=await review(f);
    const result=await f.submit(true);assert.equal(result.kind,kind);
    const html=renderToStaticMarkup(f.renderEditor(props));
    assert.match(html,/Reviewed replacement/);
    assert.match(html,/Original summary/);
    assert.match(html,/target="_blank" rel="noopener noreferrer">Open saved draft in a new tab/);
    assert.doesNotMatch(html,/Private draft revision .* saved|Save private draft/);
    assert.equal(await f.submit(true),result);
    assert.equal(writes(f).length,1);
  }
});

test('stale scope, stale revision, unchanged normalized content, and missing confirmation never send a draft append',async()=>{
  const f=fixture(),{ticket}=await f.openEditor();
  const noPost=async(p:Promise<ProgramsDraftResult>,kind:string)=>{assert.equal((await p).kind,kind);assert.equal(writes(f).length,0);};
  await noPost(f.invoke(school,ticket,revised,false),'reload');
  await noPost(f.invoke(other,ticket,revised,true),'reload');
  await noPost(f.invoke(school,ticket+'x',revised,true),'reload');
  await noPost(f.invoke(school,ticket,{...source,title:' '+source.title+' '},true),'invalid');
  f.setRevision(3);
  await noPost(f.invoke(school,ticket,revised,true),'reload');
  f.revoke();
  await noPost(f.invoke(school,ticket,revised,true),'reload');
  f.switchToken();
  await noPost(f.invoke(school,ticket,revised,true),'reload');
  f.wrongOrigin();
  await noPost(f.invoke(school,ticket,revised,true),'reload');
  assert.equal(writes(f).length,0);
});

test('revision zero can append a first draft without publication and backend validation rejects rather than claiming success',async()=>{
  const f=fixture({revision:0,draft:null});
  const first=await f.openEditor();
  for(const [label,value] of [['Draft title','First draft'],['Programs heading','Programmes'],
    ['Program 1 name','B.Tech (Synthetic)'],['Program 1 summary','First summary.']])f.fill(f.renderEditor(first),label,value);
  f.call(f.renderEditor(first),'Review private draft','onClick');
  f.renderEditor(first);
  assert.deepEqual(await f.submit(true),{kind:'saved',revision:1});
  assert.deepEqual(writes(f),[{method:'PUT',path:api,payload:{expectedRevision:0,title:'First draft',
    blocks:[{kind:'PROGRAMS',heading:'Programmes',items:[{title:'B.Tech (Synthetic)',summary:'First summary.'}]}]}}]);
  const invalid=fixture({write:()=>new Response(null,{status:400})}),props=await review(invalid);
  assert.equal((await invalid.submit(true)).kind,'invalid');
  const rejected=renderToStaticMarkup(invalid.renderEditor(props));
  assert.match(rejected,/Reviewed replacement/);
  assert.match(rejected,/The draft was declined/);
  assert.doesNotMatch(rejected,/Private draft revision .* saved/);
});


test('a client transport failure preserves the in-tab review; unexpected framework errors are not swallowed',async()=>{
  const transport=fixture({browserFailure:new TypeError('synthetic client transport rejection')});
  const props=await review(transport);
  const pending=await transport.submit(true);
  assert.equal(pending.kind,'uncertain');
  assert.match(renderToStaticMarkup(transport.renderEditor(props)),/Reviewed replacement/);
  assert.deepEqual(await transport.submit(true),pending);
  assert.deepEqual(writes(transport),[]);
  const ordinary=new Error('synthetic framework sentinel'),framework=fixture({browserFailure:ordinary});
  await review(framework);
  await assert.rejects(framework.submit(true),error=>error===ordinary);
  assert.deepEqual(writes(framework),[]);
});


test('editorial NFC and permitted spacing are normalized before applying native lengths without dropping nonbreaking spaces',async()=>{
  const f=fixture(),{ticket}=await f.openEditor();
  const heading=('e\u0301').repeat(55),summary='Preserve nonbreaking space.\u00a0';
  const content={title:heading,blocks:[{kind:'PROGRAMS',heading:' Programmes ',items:[{title:'B.Tech (Synthetic)',summary}]}]};
  assert.deepEqual(await f.invoke(school,ticket,content,true),{kind:'saved',revision:3});
  assert.deepEqual(writes(f),[{method:'PUT',path:api,payload:{expectedRevision:2,title:'é'.repeat(55),
    blocks:[{kind:'PROGRAMS',heading:'Programmes',items:[{title:'B.Tech (Synthetic)',summary}]}]}}]);
});
