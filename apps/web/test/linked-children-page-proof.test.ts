import assert from 'node:assert/strict';
import {existsSync,readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {dirname,resolve} from 'node:path';
import {fileURLToPath} from 'node:url';
import {compileFunction} from 'node:vm';
import {renderToStaticMarkup} from 'react-dom/server';
import test from 'node:test';
import ts from 'typescript';

const web=fileURLToPath(new URL('../',import.meta.url)),external=createRequire(import.meta.url);
const school='4b015a56-bceb-48ae-bdcd-536e529ee9e6',origin='http://127.0.0.1:8080',token='synthetic-linked-guardian';
const childId=(n:number)=>'045c8dee-3dc9-47a2-9ae3-'+String(n).padStart(12,'0');
const child=(n:number,name='Synthetic linked student '+n)=>({studentId:childId(n),displayName:name});
const root='/workspace/'+school+'/my-children',api='/api/v1/schools/'+school,member='/api/v1/me/schools';
const cursor=childId(1),query=api+'/my-children?limit=25&after='+cursor;
const noAccess=new Error('Synthetic not found'),redirected=new Error('Synthetic redirect');
const capabilityCalls=[api+'/my-transport/capabilities',api+'/my-library/reservations/capabilities',
  api+'/my-recognition/capabilities',api+'/my-conferences/capabilities'];
const json=(value:unknown,status=200,headers?:Record<string,string>)=>Response.json(value,{status,headers:{'cache-control':'no-store',...headers}});
type Source=()=>Response;
function fixture(first:Source,second?:Source){
  let reads=0,keys=0;
  const calls:string[]=[],redirects:string[]=[],modules=new Map<string,Record<string,unknown>>();
  const http:typeof fetch=async(url,options)=>{
    assert.ok(url instanceof URL);
    assert.equal(url.origin,origin);assert.equal(options?.method,'GET');
    assert.equal(options?.body,undefined);assert.equal(options?.cache,'no-store');
    assert.equal(options?.redirect,'error');
    assert.equal(new Headers(options?.headers).get('Authorization'),'Bearer '+token);
    calls.push(url.pathname+url.search);
    if(url.pathname===member)return json([{id:school,slug:'fixture-school',displayName:'Fixture school',permissions:[]}]);
    if(url.pathname===api+'/my-children'){
      assert.equal(url.searchParams.get('limit'),'25');
      return (++reads===1?first:(second??first))();
    }
    if(capabilityCalls.includes(url.pathname))
      return json({enabled:true,canReadLinkedChildren:true,canReadSelf:false});
    throw Error('Unexpected native private read');
  };
  function load(file:string):Record<string,unknown>{
    const prior=modules.get(file);if(prior)return prior;
    const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,target:ts.ScriptTarget.ES2022,jsx:ts.JsxEmit.ReactJSX,
        esModuleInterop:true,ignoreDeprecations:'6.0'}});
    assert.deepEqual(diagnostics,[]);
    const mod={exports:{}};modules.set(file,mod.exports);
    compileFunction(outputText,['require','module','exports','fetch','process'],{filename:file})((name:string)=>{
      if(name==='server-only'||name.endsWith('.module.css'))return {};
      if(name==='next/navigation')return {notFound(){throw noAccess;},redirect(location:string){redirects.push(location);throw redirected;}};
      if(!name.startsWith('.'))return external(name);
      const path=resolve(dirname(file),name);
      if(path===resolve(web,'lib/auth'))return {sessionToken:async()=>token,key:()=>{keys++;return new Uint8Array(32).fill(21);}};
      return load([path,path+'.ts',path+'.tsx'].find(existsSync)??path);
    },mod,mod.exports,http,{env:{EDUVERSE_API_ORIGIN:origin}});
    return mod.exports;
  }
  const {default:Page}=load(resolve(web,'app/workspace/[schoolId]/my-children/page.tsx')) as typeof import('../app/workspace/[schoolId]/my-children/page.tsx');
  return {calls,redirects,keys:()=>keys,render:async(after?:string)=>renderToStaticMarkup(await Page({
    params:Promise.resolve({schoolId:school}),searchParams:Promise.resolve(after===undefined?{}:{after}),
  }))};
}
function noPrivate(html:string){
  assert.match(html,/Reload linked students/);
  assert.doesNotMatch(html,/Synthetic linked student|Synthetic altered student|Synthetic hidden child|View positive recognition|View library reservations|View conferences|View transport stop|View released reports|Next page|First page/);
  assert.ok(html.includes('href="'+root+'?after='+cursor+'"'));
}
const validPage=()=>Array.from({length:25},(_,i)=>child(i+2));
const backwards=()=>[child(3),child(2)];
const alias=()=>[child(2),{...child(3),studentId:childId(2).toUpperCase()}];
const invalidLookahead=()=>[...validPage().slice(0,24),child(25,'Synthetic hidden child')];
const invalidReplies:Source[]=[
  ()=>json(backwards()),()=>json(alias()),()=>json([child(1)]),()=>json(invalidLookahead()),
  ()=>json([...validPage(),child(27)]),()=>json([{studentId:childId(2)}]),
  ()=>new Response('not-json',{status:200,headers:{'content-type':'application/json','cache-control':'no-store'}}),
  ()=>json([child(2)],206),()=>json([child(2)],200,{'Content-Range':'items 0-0/1'}),
  ()=>json([child(2)],503),()=>{throw new DOMException('Synthetic upstream timeout','TimeoutError');},
];
test('invalid initial linked roster including hidden lookahead cannot yield names, private shortcut reads, tickets or pagination',async()=>{
  for(const bad of invalidReplies){
    const f=fixture(bad);noPrivate(await f.render(cursor));
    assert.deepEqual(f.calls,[member,query]);assert.equal(f.keys(),0);
  }
});
test('invalid final linked roster retires all names, links and tickets even after valid initial capability results',async()=>{
  for(const bad of invalidReplies){
    const f=fixture(()=>json(validPage()),bad);noPrivate(await f.render(cursor));
    assert.deepEqual(f.calls,[member,query,...capabilityCalls,query]);assert.equal(f.keys(),0);
  }
});
test('complete ordered pages render only visible rows and shortcuts from the same current roster, with exact cursor',async()=>{
  const f=fixture(()=>json(validPage())),html=await f.render(cursor);
  assert.match(html,/Synthetic linked student 2</);
  assert.match(html,/Synthetic linked student 25</);
  assert.doesNotMatch(html,/Synthetic linked student 26</);
  assert.ok(html.includes('href="'+root+'?after='+childId(25)+'"'));
  assert.ok(html.includes('href="'+root+'">First page'));
  for(const action of ['View positive recognition','View library reservations','View conferences','View transport stop','View released reports'])
    assert.equal([...html.matchAll(new RegExp('aria-label="'+action+' for ','g'))].length,24);
  assert.equal(f.keys(),4*24);
  assert.deepEqual(f.calls,[member,query,...capabilityCalls,query]);
});
test('current valid changed roster shows its own names but no earlier shortcuts, and true empty remains an empty page',async()=>{
  const f=fixture(()=>json([child(2)]),()=>json([child(3,'Synthetic altered student')]));
  const html=await f.render(cursor);
  assert.match(html,/Synthetic altered student/);assert.doesNotMatch(html,/Synthetic linked student 2|View positive recognition|View library reservations|View conferences|View transport stop|View released reports/);
  assert.match(html,/The linked students changed/);assert.equal(f.keys(),0);
  assert.deepEqual(f.calls,[member,query,...capabilityCalls,query]);
  const empty=fixture(()=>json([]));
  assert.match(await empty.render(cursor),/No additional students are linked on this page/);
  assert.deepEqual(empty.calls,[member,query]);assert.equal(empty.keys(),0);
  const firstEmpty=fixture(()=>json([]));
  assert.match(await firstEmpty.render(),/No students are linked to your account in this school/);
  assert.deepEqual(firstEmpty.calls,[member,api+'/my-children?limit=25']);assert.equal(firstEmpty.keys(),0);
});
test('explicit authorization refusals and unforeseen errors preserve prior redirect/not-found or error behavior on either read',async()=>{
  for(const status of [401,403,404]){
    for(const final of [false,true]){
      const bad=()=>json([],status),f=fixture(final?()=>json([child(2)]):bad,final?bad:undefined);
      await assert.rejects(f.render(cursor),cause=>cause===(status===401?redirected:noAccess));
      assert.deepEqual(f.redirects,status===401?['/workspace']:[]);
      assert.deepEqual(f.calls,final?[member,query,...capabilityCalls,query]:[member,query]);
      assert.equal(f.keys(),0);
    }
  }
  const unexpected=new Error('Synthetic unexpected error');
  for(const final of [false,true]){
    const bad=()=>{throw unexpected;},f=fixture(final?()=>json([child(2)]):bad,final?bad:undefined);
    await assert.rejects(f.render(cursor),cause=>cause===unexpected);assert.equal(f.keys(),0);
  }
});
