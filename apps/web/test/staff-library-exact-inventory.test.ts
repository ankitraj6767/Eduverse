import assert from 'node:assert/strict';
import {existsSync,readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {dirname,resolve} from 'node:path';
import {test} from 'node:test';
import {fileURLToPath} from 'node:url';
import {compileFunction} from 'node:vm';
import {isValidElement,type ReactElement,type ReactNode} from 'react';
import {renderToStaticMarkup} from 'react-dom/server';
import ts from 'typescript';

const web=fileURLToPath(new URL('../',import.meta.url)),external=createRequire(import.meta.url);
const id=(n:number)=>'1bfcfcea-870d-4989-a071-'+String(n).padStart(12,'0');
const school=id(1),book=id(2),other=id(3),token='synthetic-library-inventory';
const origin='http://127.0.0.1:8080',member='/api/v1/me/schools',api='/api/v1/schools/'+school;
const cap=api+'/my-library/capability',lookup=api+'/library/books/'+book+'/copies/lookup';
const notFound=new Error('Synthetic not found');
const stored={bookId:book,accessionCode:'ABC-1',status:'RETIRED',revision:3};
const privateJson=(body:unknown)=>Response.json(body,{headers:{'Cache-Control':'no-store'}});
function query(code:string){const form=new FormData();form.set('accessionCode',code);return form;}

function fixture({grant='library.read',capability=true,requestOrigin=origin,reply=()=>privateJson(stored)}:{
  grant?:string;capability?:boolean;requestOrigin?:string;reply?:()=>Response;
}={}){
  const calls:Array<{path:string; method:string; body:unknown}>=[],modules=new Map<string,Record<string,unknown>>();
  const syntheticFetch:typeof fetch=async(url,init)=>{
    assert.ok(url instanceof URL);
    assert.equal(url.origin,origin);assert.equal(url.search,'');
    assert.equal(new Headers(init?.headers).get('Authorization'),'Bearer '+token);
    assert.equal(init?.cache,'no-store');
    const body=typeof init?.body==='string'?JSON.parse(init.body) as unknown:null;
    const method=init?.method??'unknown';
    calls.push({path:url.pathname,method,body});
    if(url.pathname===member)return Response.json([{id:school,slug:'synthetic-school',displayName:'Synthetic school',permissions:[grant]}]);
    if(url.pathname===cap)return Response.json({enabled:capability});
    assert.equal(url.pathname,lookup);assert.equal(method,'POST');assert.deepEqual(body,{accessionCode:'ABC-1'});
    return reply();
  };
  function load(file:string):Record<string,unknown>{
    const cached=modules.get(file);if(cached)return cached;
    const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,esModuleInterop:true,ignoreDeprecations:'6.0'}});
    assert.deepEqual(diagnostics,[]);
    const module={exports:{}};modules.set(file,module.exports);
    const importer=(name:string):unknown=>{
      if(name==='server-only')return {};
      if(name==='next/navigation')return {notFound:()=>{throw notFound;},redirect:()=>{throw notFound;}};
      if(name==='next/cache')return {revalidatePath:()=>assert.fail('No revalidation follows a read')};
      if(name==='next/headers')return {headers:async()=>new Headers({origin:requestOrigin})};
      if(!name.startsWith('.'))return external(name);
      const path=resolve(dirname(file),name);
      if(path===resolve(web,'lib/auth'))return {sessionToken:async()=>token,appOrigin:()=>origin};
      return load([path,path+'.ts',path+'.tsx'].find(existsSync)??path);
    };
    compileFunction(outputText,['require','module','exports','fetch','process'],{filename:file})(
      importer,module,module.exports,syntheticFetch,{env:{EDUVERSE_API_ORIGIN:origin}});
    return module.exports;
  }
  const action=load(resolve(web,'app/workspace/[schoolId]/library/actions.ts')) as
    typeof import('../app/workspace/[schoolId]/library/actions.ts');
  return {calls,inspect:(code='abc-1',tenant=school,item=book)=>action.inspectLibraryCopy(tenant,item,query(code)),
    inspectForm:(form:FormData)=>action.inspectLibraryCopy(school,book,form)};
}
const readTrace=[{path:member,method:'GET',body:null},{path:cap,method:'GET',body:null},
  {path:lookup,method:'POST',body:{accessionCode:'ABC-1'}}];

test('staff exact book accession inspection returns only recorded status and revision after one bounded request',async()=>{
  for(const grant of ['library.read','library.manage']){
    const f=fixture({grant});
    assert.deepEqual(await f.inspect(' abc-1 '),{kind:'found',copy:{accessionCode:'ABC-1',status:'RETIRED',revision:3}});
    assert.deepEqual(f.calls,readTrace);
  }
});
test('unverified, ranged, malformed, wrong-scope and denied lookup never returns an inventory record',async()=>{
  for(const reply of [
    ()=>Response.json(stored,{status:202,headers:{'Cache-Control':'no-store'}}),
    ()=>Response.json(stored,{status:206,headers:{'Cache-Control':'no-store'}}),
    ()=>Response.json(stored,{headers:{'Cache-Control':'no-store','Content-Range':'items 0-0/2'}}),
    ()=>Response.json(stored),()=>privateJson({...stored,bookId:other}),()=>privateJson({...stored,accessionCode:'ABC-1.1'}),
    ()=>privateJson({...stored,borrowerName:'synthetic unintended field'}),
    ()=>new Response('{"broken":',{headers:{'Cache-Control':'no-store','Content-Type':'application/json'}}),
    ()=>new Response(null,{status:403}),()=>new Response(null,{status:404}),()=>new Response(null,{status:503}),
  ]){
    const f=fixture({reply});
    assert.deepEqual(await f.inspect(),{kind:'unavailable'});
    assert.deepEqual(f.calls,readTrace);
  }
});
test('cross-origin, malformed, duplicate, foreign school and office-only access cannot perform lookup',async()=>{
  const foreignOrigin=fixture({requestOrigin:'https://example.test'});
  assert.deepEqual(await foreignOrigin.inspect(),{kind:'unavailable'});
  assert.deepEqual(foreignOrigin.calls,[]);
  const invalid=fixture();
  for(const code of ['ABC*','A B','A/1','a'.repeat(41),''])assert.deepEqual(await invalid.inspect(code),{kind:'invalid'});
  const multiple=query('ABC-1');multiple.append('accessionCode','ABC-2');
  assert.deepEqual(await invalid.inspectForm(multiple),{kind:'invalid'});
  assert.deepEqual(invalid.calls,[]);
  const denied=fixture({grant:'library.loans.issue'}),disabled=fixture({capability:false}),foreign=fixture();
  await assert.rejects(denied.inspect(),notFound);
  await assert.rejects(disabled.inspect(),notFound);
  await assert.rejects(foreign.inspect('ABC-1',other),notFound);
  assert.deepEqual(denied.calls,readTrace.slice(0,1));
  assert.deepEqual(disabled.calls,readTrace.slice(0,2));
  assert.deepEqual(foreign.calls,readTrace.slice(0,1));
});

type FormTreeProps=Record<string,unknown>;
type LookupState={input:string;edit:string;outcome:{kind:'found';copy:{accessionCode:string;status:string;revision:number}}}|null;
function child(tree:ReactNode,name:string):ReactElement<FormTreeProps>|undefined{
  if(Array.isArray(tree))return tree.map(item=>child(item,name)).find(Boolean);
  if(!isValidElement<FormTreeProps>(tree))return undefined;
  if(tree.type==='input'&&tree.props.name===name)return tree;
  return child(tree.props.children as ReactNode,name);
}
test('editing away and back cannot revive or attach a late answer to an older accession check',async()=>{
  const path=resolve(web,'app/workspace/[schoolId]/library/[bookId]/forms.tsx');
  const {outputText,diagnostics}=ts.transpileModule(readFileSync(path,'utf8'),{fileName:path,reportDiagnostics:true,
    compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,esModuleInterop:true,
      ignoreDeprecations:'6.0'}});
  assert.deepEqual(diagnostics,[]);
  let input={value:'',edit:0},reply:LookupState=null;
  let dispatch:((before:LookupState,data:FormData)=>Promise<LookupState>)|undefined;
  const pending:Array<(outcome:NonNullable<LookupState>['outcome'])=>void>=[];
  const mod={exports:{}};
  const hooks={
    useState:()=>[input,(set:(state:typeof input)=>typeof input)=>{input=set(input);} ],
    useSyncExternalStore:()=>true,
    useActionState:(callback:typeof dispatch)=>{dispatch=callback;return [reply,()=>{},false];},
  };
  compileFunction(outputText,['require','module','exports'])((name:string)=>{
    if(name==='react')return hooks;
    if(name.endsWith('.module.css'))return {};
    if(name.endsWith('/staff-library-contracts'))return {};
    if(name==='../actions')return {inspectLibraryCopy:(_school:string,_book:string,form:FormData)=>{
      assert.equal(form.get('accessionCode'),'ABC-1');
      return new Promise(resolve=>pending.push(resolve));
    }};
    return external(name);
  },mod,mod.exports);
  const {LibraryCopyLookupForm}=mod.exports as {LibraryCopyLookupForm:(args:{school:string;book:string})=>ReactNode};
  const render=()=>LibraryCopyLookupForm({school,book});
  const change=(value:string)=>{
    const field=child(render(),'accessionCode');
    assert.ok(field);
    const onChange=field.props.onChange as (event:{target:{value:string}})=>void;
    onChange({target:{value}});
  };
  const begin=async()=>{
    const tree=render(),form=new FormData();
    assert.ok(dispatch);
    for(const name of ['accessionCode','lookupEdit']){
      const field=child(tree,name);assert.ok(field);form.set(name,String(field.props.value));
    }
    reply=await dispatch(reply,form);
  };
  const answer={kind:'found',copy:{accessionCode:'ABC-1',status:'RETIRED',revision:3}} as const;
  const shows=()=>renderToStaticMarkup(render()).includes('Retired permanently');
  change('ABC-1');
  const first=begin();pending.shift()!(answer);await first;
  assert.equal(shows(),true);
  change('ABC-2');assert.equal(shows(),false);
  change('ABC-1');assert.equal(shows(),false);
  const delayed=begin();
  change('ABC-2');change('ABC-1');
  pending.shift()!(answer);await delayed;
  assert.equal(shows(),false);
  const current=begin();pending.shift()!(answer);await current;
  assert.equal(shows(),true);
});
