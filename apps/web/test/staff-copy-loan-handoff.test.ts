import assert from 'node:assert/strict';
import {existsSync,readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {dirname,resolve} from 'node:path';
import {test} from 'node:test';
import {fileURLToPath} from 'node:url';
import {compileFunction} from 'node:vm';
import {createElement,type ReactNode} from 'react';
import {renderToStaticMarkup} from 'react-dom/server';
import ts from 'typescript';

const web=fileURLToPath(new URL('../',import.meta.url)),external=createRequire(import.meta.url);
const id=(n:number)=>'bd8904ab-1ac2-4d46-a633-'+String(n).padStart(12,'0');
const school={id:id(1),slug:'synthetic-school',displayName:'Synthetic school'};
const book=id(10),after=id(20),copy=id(21),sibling=id(23),loan=id(40),member='/api/v1/me/schools';
const base='/workspace/'+school.id+'/library/'+book,schoolApi='/api/v1/schools/'+school.id;
const catalogue=schoolApi+'/my-library/capability',circulation=schoolApi+'/library/loan-capabilities';
const copies=schoolApi+'/library/books/'+book+'/copies',pointer=copies+'/'+copy+'/current-loan';
const notFound=new Error('Synthetic not found');
const memberPayload={...school,permissions:['library.read','library.loans.read']};
const success=()=>Response.json({loanId:loan},{headers:{'Cache-Control':'no-store'}});
function fixture(opt:{pointer?:()=>Response; page?:()=>Response}={}){
  const calls:string[]=[];
  let token='synthetic-copy-loan-reader',p=memberPayload.permissions,cap=true;
  const key=new Uint8Array(32).fill(7);
  const modules=new Map<string,Record<string,unknown>>();
  const fetchFixture:typeof fetch=async (url,options)=>{
    assert.ok(url instanceof URL);
    assert.equal(url.origin,'http://127.0.0.1:8080');
    assert.equal(options?.method,'GET');
    assert.equal(options?.cache,'no-store');
    assert.equal(options?.body,undefined);
    assert.equal(new Headers(options?.headers).get('Authorization'),'Bearer '+token);
    const path=url.pathname;
    calls.push(path+url.search);
    if(path===member)return Response.json([{...school,permissions:p}]);
    if(path===catalogue)return Response.json({enabled:true});
    if(path===circulation)return Response.json({canRead:cap,canIssue:false,schoolToday:'2026-12-02'});
    if(path===schoolApi+'/library/books/'+book)
      return Response.json({id:book,title:'Synthetic book',author:null,isbn:null,state:'PUBLISHED',revision:1,activeCopies:2});
    if(path===copies){
      assert.equal(url.search,'?limit=25&after='+after);
      return opt.page?.()??Response.json([
        {id:copy,accessionCode:'SYN-EXACT',status:'ACTIVE',revision:0},
        {id:sibling,accessionCode:'SYN-SIBLING',status:'ACTIVE',revision:0},
      ],{headers:{'Cache-Control':'no-store'}});
    }
    assert.equal(path,pointer,'no sibling, history lookup or whole circulation list is allowed');
    assert.equal(url.search,'');
    return (opt.pointer??success)();
  };
  function load(file:string):Record<string,unknown>{
    const cached=modules.get(file);
    if(cached)return cached;
    const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,
        esModuleInterop:true,ignoreDeprecations:'6.0'}});
    assert.deepEqual(diagnostics,[]);
    const module={exports:{}};
    modules.set(file,module.exports);
    function resolveDep(name:string):unknown{
      if(name==='server-only')return {};
      if(name==='next/navigation')return {notFound:()=>{throw notFound;},redirect:()=>{throw notFound;}};
      if(name==='next/link')return ({children,prefetch,...props}:{children?:ReactNode;prefetch?:boolean;href:string})=>
        createElement('a',{...props,'data-prefetch':prefetch===false?'off':undefined},children);
      if(name.endsWith('/homework/frame'))return {HomeworkFrame:({children}:{children:ReactNode})=>children};
      if(name.endsWith('/print-controls'))return {RevalidatePrivatePage:()=>null};
      if(name.endsWith('.module.css'))return {items:'items',item:'item',panel:'panel'};
      if(name==='./forms')return {LibraryCopyLookupForm:()=>null};
      if(!name.startsWith('.'))return external(name);
      const path=resolve(dirname(file),name);
      if(path===resolve(web,'lib/auth'))return {sessionToken:async()=>token,key:()=>key};
      return load([path,path+'.ts',path+'.tsx'].find(existsSync)??path);
    }
    compileFunction(outputText,['require','module','exports','fetch','process'],{filename:file})(
      resolveDep,module,module.exports,fetchFixture,{env:{EDUVERSE_API_ORIGIN:'http://127.0.0.1:8080'}});
    return module.exports;
  }
  const dir=resolve(web,'app/workspace/[schoolId]/library/[bookId]');
  type Page=typeof import('../app/workspace/[schoolId]/library/[bookId]/page.tsx');
  type Handoff=typeof import('../app/workspace/[schoolId]/library/[bookId]/current-copy-loan/page.tsx');
  const pages=load(resolve(dir,'page.tsx')) as Page,handoff=load(resolve(dir,'current-copy-loan/page.tsx')) as Handoff;
  const params=(schoolId=school.id,bookId=book)=>Promise.resolve({schoolId,bookId});
  return {
    calls,revoke:(value:string[])=>{p=value;}, rotate:()=>{token='different signed session';},
    denyCap:()=>{cap=false;}, async inventory(){
      return renderToStaticMarkup(await pages.default({params:params(),searchParams:Promise.resolve({after})}));
    },
    async review(selection:string,bookId=book,schoolId=school.id){
      return renderToStaticMarkup(await handoff.default({params:params(schoolId,bookId),searchParams:Promise.resolve({selection})}));
    },
  };
}
function link(html:string,label:string){
  const opening=Array.from(html.matchAll(/<a ([^>]+)>/g)).map(m=>m[1]!);
  const tagged=opening.find(attrs=>attrs.includes('aria-label="'+label+'"'));
  const href=tagged?.match(/href="([^"]+)"/)?.[1];
  assert.ok(href&&tagged?.includes('data-prefetch="off"'));
  return new URL(href,'https://fixture.test');
}

test('a complete exact catalogue row offers a sealed handoff, followed by two fresh permission checks and only its pointer',async()=>{
  const f=fixture();
  const inventory=await f.inventory();
  const selected=link(inventory,'Check recorded loan for SYN-EXACT');
  const other=link(inventory,'Check recorded loan for SYN-SIBLING');
  assert.equal(selected.pathname,base+'/current-copy-loan');
  assert.notEqual(selected.search,other.search);
  assert.doesNotMatch(selected.href,new RegExp(copy+'|SYN-EXACT'));
  assert.deepEqual(f.calls,[member,catalogue,schoolApi+'/library/books/'+book,copies+'?limit=25&after='+after]);
  f.calls.length=0;
  const answer=await f.review(selected.searchParams.get('selection')!);
  assert.deepEqual(f.calls,[member,catalogue,member,circulation,pointer]);
  assert.ok(answer.includes('href="'+base+'?after='+after+'"'));
  assert.ok(answer.includes('href="/workspace/'+school.id+'/library-circulation/'+loan+'"'));
  assert.match(answer,/An unreturned loan was recorded when checked/);
  assert.doesNotMatch(answer,/SYN-EXACT|Synthetic book|Borrower|Return copy|<form|Check this copy again/);
});

test('plain misses and unverified pointer envelopes give only same exact retry; never unwrap extra fields',async()=>{
  const headers={'Cache-Control':'no-store'};
  const variants=[
    ()=>new Response(null,{status:404,headers}),
    ()=>Response.json({loanId:loan},{status:206,headers}),
    ()=>Response.json({loanId:loan},{status:202,headers}),
    ()=>Response.json({loanId:loan},{headers:{...headers,'Content-Range':'items 0-0/2'}}),
    ()=>Response.json({loanId:loan,studentName:'Synthetically private'},{headers}),
    ()=>Response.json({loanId:loan}),
    ()=>new Response(JSON.stringify({loanId:loan}),{headers:{...headers,'Content-Type':'text/html'}}),
    ()=>{throw new DOMException('test','TimeoutError');},
  ];
  for(const variant of variants){
    const f=fixture({pointer:variant}); const href=link(await f.inventory(),'Check recorded loan for SYN-EXACT');
    const answer=await f.review(href.searchParams.get('selection')!);
    assert.ok(answer.includes('href="'+href.pathname+href.search+'"'));
    assert.match(answer,/does not establish whether the copy is available/);
    assert.doesNotMatch(answer,/Open this exact loan record|Synthetically private|<form/);
    assert.equal(f.calls.filter(path=>path===pointer).length,1);
  }
});

test('lost catalogue or circulation access, invalid binding and wrong book cannot do a pointer GET',async()=>{
  for(const edit of ['catalogue','circulation','native-capability','session','book','tamper'] as const){
    const f=fixture();
    const raw=link(await f.inventory(),'Check recorded loan for SYN-EXACT').searchParams.get('selection')!;
    if(edit==='catalogue')f.revoke(['library.loans.read']);
    if(edit==='circulation')f.revoke(['library.read']);
    if(edit==='native-capability')f.denyCap();
    if(edit==='session')f.rotate();
    await assert.rejects(f.review(edit==='tamper'?'x'+raw:raw,edit==='book'?id(11):book),err=>err===notFound);
    assert.equal(f.calls.filter(path=>path===pointer).length,0);
  }
  const f=fixture();f.revoke(['library.read']);
  assert.doesNotMatch(await f.inventory(),/Check recorded loan/);
});

test('unverified source copy page may not mint a handoff',async()=>{
  const row={id:copy,accessionCode:'SYN-EXACT',status:'ACTIVE',revision:0},headers={'Cache-Control':'no-store'};
  for(const page of [
    ()=>Response.json([row],{status:206,headers}),
    ()=>Response.json([row],{headers:{...headers,'Content-Range':'items 0-0/2'}}),
    ()=>Response.json([row]),
    ()=>Response.json([row,row],{headers}),
    ()=>Response.json([{...row,id:after}],{headers}),
  ]){
    const f=fixture({page});
    assert.doesNotMatch(await f.inventory(),/Check recorded loan/);
    assert.equal(f.calls.filter(path=>path===pointer).length,0);
  }
});
