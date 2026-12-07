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
const token='synthetic-library-staff',origin='http://127.0.0.1:8080';
const route='/workspace/'+school.id+'/library-circulation';
const member='/api/v1/me/schools',lib='/api/v1/schools/'+school.id+'/library';
const caps=lib+'/loan-capabilities',loanApi=lib+'/loans';
const bookApi=lib+'/books', catalogCap='/api/v1/schools/'+school.id+'/my-library/capability';
const title='Fictional Atlas',issuedOn='2026-11-20',today='2026-11-28';
const missing=new Error('Synthetic not found');
function loan(n:number,accessionCode:string,returnedOn:string|null=null){
  return {id:id(n),bookId:id(100),copyId:id(101),studentId:id(102),title,accessionCode,studentName:'Synthetic borrower '+n,
    issuedOn,dueOn:'2026-11-27',returnedOn};
}

type FixtureBook={id:string;title:string;author:string;isbn:string|null;state:'PUBLISHED'|'ARCHIVED';revision:number;activeCopies:number};
function fixture({loans,permission='library.loans.read',canRead=true,canIssue=false,exactStatus=200,exactReply,catalogGrant,books=[],bookStatus=200,catalogEnabled=true,ledgerEnvelope}:{
  loans:ReturnType<typeof loan>[];permission?:string;canRead?:boolean;canIssue?:boolean;exactStatus?:number;exactReply?:(row:ReturnType<typeof loan>)=>Response;
  catalogGrant?:string;books?:FixtureBook[];bookStatus?:number;catalogEnabled?:boolean;ledgerEnvelope?:ResponseInit;
}){
  const calls:{path:string;query:Record<string,string>}[]=[];
  const cache=new Map<string,Record<string,unknown>>();
  const fetchFixture:typeof fetch=async (url,options)=>{
    assert.ok(url instanceof URL);
    assert.equal(url.origin,origin);
    assert.equal(options?.method,'GET');
    assert.equal(options?.cache,'no-store');
    assert.equal(options?.body,undefined);
    assert.equal(new Headers(options?.headers).get('Authorization'),'Bearer '+token);
    const path=url.pathname;
    calls.push({path,query:Object.fromEntries(url.searchParams)});
    if(path===member)return Response.json([{...school,permissions:[permission,...(catalogGrant?[catalogGrant]:[])]}]);
    if(path===catalogCap)return Response.json({enabled:catalogEnabled});
    if(path.startsWith(bookApi+'/')){
      const selected=books.find(book=>path===bookApi+'/'+book.id||path===bookApi+'/'+book.id+'/copies');
      assert.ok(selected,'must not read an unrelated edition');
      if(path.endsWith('/copies')){
        assert.equal(url.searchParams.get('limit'),'25');
        return Response.json([{id:id(900),accessionCode:'ACTUAL-INVENTORY-COPY',status:'RETIRED',revision:1}]);
      }
      assert.equal(url.search,'');
      return bookStatus===200?Response.json(selected):new Response(null,{status:bookStatus});
    }
    if(path===caps)return Response.json({canRead,canIssue,schoolToday:today});
    if(path===loanApi){
      const after=url.searchParams.get('after')??'';
      return Response.json(loans.filter((row)=>row.id>after).slice(0,Number(url.searchParams.get('limit'))),ledgerEnvelope);
    }
    assert.ok(path.startsWith(loanApi+'/'));
    assert.equal(url.search,'','the exact loan read must never receive a list cursor');
    const selected=loans.find((row)=>path===loanApi+'/'+row.id);
    assert.ok(selected);
    return exactReply?exactReply(selected):exactStatus===200?Response.json(selected):new Response(null,{status:exactStatus});
  };
  function load(file:string):Record<string,unknown>{
    const cached=cache.get(file);
    if(cached)return cached;
    const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,esModuleInterop:true,
        ignoreDeprecations:'6.0'}});
    assert.deepEqual(diagnostics,[]);
    const module={exports:{}};
    cache.set(file,module.exports);
    const importPath=(name:string):unknown=>{
      if(name==='server-only')return {};
      if(name==='next/navigation')return {notFound:()=>{throw missing;},redirect:()=>{throw missing;}};
      if(name==='next/link')return ({children,prefetch,...props}:{children?:ReactNode;prefetch?:boolean;href:string})=>
        createElement('a',{...props,'data-prefetch':prefetch===false?'off':undefined},children);
      if(name.endsWith('.module.css'))return {items:'items',item:'item',panel:'panel'};
      if(!name.startsWith('.'))return external(name);
      const path=resolve(dirname(file),name);
      if(path===resolve(web,'lib/auth'))return {sessionToken:async()=>token};
      return load([path,path+'.ts',path+'.tsx'].find(existsSync)??path);
    };
    compileFunction(outputText,['require','module','exports','fetch','process'],{filename:file})(
      importPath,module,module.exports,fetchFixture,{env:{EDUVERSE_API_ORIGIN:origin}});
    return module.exports;
  }
  const entry=load(resolve(web,'app/workspace/[schoolId]/library-circulation/page.tsx')) as {
    default:(props:{params:Promise<{schoolId:string}>;searchParams:Promise<{after?:string|string[];focus?:string|string[]}>})=>Promise<ReactNode>;
  };
  return {calls,async render(after?:string|string[],focus?:string|string[]){
    return renderToStaticMarkup(await entry.default({params:Promise.resolve({schoolId:school.id}),searchParams:Promise.resolve({...(after?{after}:{}),...(focus?{focus}:{})})}));
  },async detail(loanId:string,after?:string|string[],focus?:string|string[]){
    const page=load(resolve(web,'app/workspace/[schoolId]/library-circulation/[loanId]/page.tsx')) as {
      default:(props:{params:Promise<{schoolId:string;loanId:string}>;searchParams:Promise<{after?:string|string[];focus?:string|string[]}>})=>Promise<ReactNode>;
    };
    return renderToStaticMarkup(await page.default({params:Promise.resolve({schoolId:school.id,loanId}),
      searchParams:Promise.resolve({...(after?{after}:{}),...(focus?{focus}:{})})}));
  },async book(bookId:string,schoolId=school.id){
    const page=load(resolve(web,'app/workspace/[schoolId]/library/[bookId]/page.tsx')) as typeof import('../app/workspace/[schoolId]/library/[bookId]/page.tsx');
    return renderToStaticMarkup(await page.default({params:Promise.resolve({schoolId,bookId}),searchParams:Promise.resolve({})}));
  }};
}

const loanLinks=(html:string)=>Array.from(html.matchAll(/<h3><a class="text-link" href="([^"]+)"(?: aria-label="([^"]+)")? data-prefetch="off">([^<]+)<\/a><\/h3>/g),
  ([,href,label,visible])=>({href,label,visible}));
const link=(n:number,label:string,visible=title,after?:string)=>({href:route+'/'+id(n)+(after?'?after='+after:''),label,visible});

test('same visible title uses distinct accessible copy, issue date and status per exact existing destination',async()=>{
  const f=fixture({loans:[loan(21,'COPY-A'),loan(22,'COPY-B','2026-11-26')]});
  const html=await f.render(id(20));
  assert.deepEqual(loanLinks(html),[
    link(21,title+', copy COPY-A, issued '+issuedOn+', past due',title,id(20)),
    link(22,title+', copy COPY-B, issued '+issuedOn+', returned 2026-11-26',title,id(20)),
  ]);
  assert.match(html,/Synthetic borrower 21/); // Existing visible record, not a link label.
  assert.doesNotMatch(html,/Review a new loan/);
  assert.deepEqual(f.calls,[{path:member,query:{}},{path:caps,query:{}},{path:loanApi,query:{limit:'21',after:id(20)}}]);
});

test('equivalent same-day same-copy history is still distinguishable by visible-page ordinal without borrower or internal IDs in names',async()=>{
  const loans=[loan(21,'COPY-A','2026-11-26'),{...loan(22,'COPY-A','2026-11-26'),title:'FICTIONAL  ATLAS'},loan(23,'COPY-A')];
  const links=loanLinks(await fixture({loans}).render());
  assert.deepEqual(links,[
    link(21,title+', copy COPY-A, issued '+issuedOn+', returned 2026-11-26, loan 1 on this page'),
    link(22,'FICTIONAL  ATLAS, copy COPY-A, issued '+issuedOn+', returned 2026-11-26, loan 2 on this page','FICTIONAL  ATLAS'),
    link(23,title+', copy COPY-A, issued '+issuedOn+', past due'),
  ]);
  assert.ok(links.every(({label})=>label && !label.includes('Synthetic borrower') && !label.includes(id(102)) && !label.includes(id(101))));
});

test('lookahead rows do not affect link labels or change the existing pagination cursor',async()=>{
  const loans=Array.from({length:21},(_,i)=>loan(21+i,i===20?'COPY-1':'COPY-'+(i+1)));
  const html=await fixture({loans}).render(id(20));
  assert.equal(loanLinks(html).length,20);
  assert.deepEqual(loanLinks(html)[0],link(21,title+', copy COPY-1, issued '+issuedOn+', past due',title,id(20)));
  assert.doesNotMatch(html,new RegExp(route+'/'+id(41)));
  assert.ok(html.includes('href="'+route+'?after='+id(40)+'"'));
});

test('malformed cursors, missing loan grants or denied capability never request loan records',async()=>{
  const invalid=fixture({loans:[]});
  await assert.rejects(invalid.render([id(21),id(22)]),missing);
  assert.deepEqual(invalid.calls,[]);
  const noGrant=fixture({loans:[],permission:'library.read'});
  await assert.rejects(noGrant.render(),missing);
  assert.deepEqual(noGrant.calls.map(({path})=>path),[member]);
  const denied=fixture({loans:[],canRead:false});
  await assert.rejects(denied.render(),missing);
  assert.deepEqual(denied.calls.map(({path})=>path),[member,caps]);
});

function exactAnchor(html:string,text:string){
  const href=[...html.matchAll(/<a [^>]*href="([^"]+)"[^>]*>([^<]+)<[/]a>/g)]
    .find(([, ,label])=>label===text)?.[1];
  assert.ok(href,'missing '+text);
  return new URL(href.replaceAll('&amp;','&'),origin);
}

test('read-only exact loan returns to the original second page after fresh independent reads',async()=>{
  const loans=Array.from({length:23},(_,i)=>loan(i+20,'COPY-'+(i+1),'2026-11-26'));
  const later=loans[20]!, anchor=loans[19]!.id;
  const f=fixture({loans});
  const first=await f.render();
  const next=exactAnchor(first,'Next page');
  assert.equal(next.pathname,route);
  assert.equal(next.searchParams.get('after'),anchor);
  const second=await f.render(next.searchParams.get('after')!);
  const selected=loanLinks(second)[0]!;
  const exact=new URL(selected.href,origin);
  assert.equal(exact.pathname,route+'/'+later.id);
  const detail=await f.detail(later.id,exact.searchParams.get('after')??undefined);
  assert.match(detail,/Synthetic borrower 40/);
  assert.doesNotMatch(detail,/Review physical return|Record this physical return/);
  const back=exactAnchor(detail,'Back to circulation');
  assert.equal(back.href,next.href);
  const returned=await f.render(back.searchParams.get('after')!);
  assert.match(returned,/Synthetic borrower 40/);
  assert.doesNotMatch(returned,/Synthetic borrower 20/);
  assert.deepEqual(f.calls.filter(({path})=>path.startsWith(loanApi)),[
    {path:loanApi,query:{limit:'21'}},
    {path:loanApi,query:{limit:'21',after:anchor}},
    {path:loanApi+'/'+later.id,query:{}},
    {path:loanApi,query:{limit:'21',after:anchor}},
  ]);
});

test('invalid optional loan return hints do not deny exact reads or change authoritative routes',async()=>{
  const current=loan(40,'RETURNED','2026-11-26');
  for(const hint of [undefined,'//foreign.example',[id(39),id(39)],id(40),id(41)]){
    const f=fixture({loans:[current]});
    const html=await f.detail(current.id,hint);
    assert.match(html,/Exact loan record/);
    assert.equal(exactAnchor(html,'Back to circulation').href,origin+route);
    assert.deepEqual(f.calls,[{path:member,query:{}},{path:caps,query:{}},{path:loanApi+'/'+current.id,query:{}}]);
  }
  for(const options of [{permission:'library.read'},{canRead:false},{exactStatus:403},{exactStatus:404}]){
    const f=fixture({loans:[current],...options});
    await assert.rejects(f.detail(current.id,id(39)),missing);
    assert.deepEqual(f.calls.map(({path})=>path),options.permission?[member]:
      options.canRead===false?[member,caps]:[member,caps,loanApi+'/'+current.id]);
  }
});

test('an independently authorized librarian opens the exact edition from a loan without guessing from its title',async()=>{
  const checkedOut={...loan(40,'COPY-A','2026-11-26'),bookId:id(250)};
  const sameTitle:FixtureBook={id:id(100),title,author:'Other edition author',isbn:null,state:'PUBLISHED',revision:1,activeCopies:1};
  const edition:FixtureBook={...sameTitle,id:checkedOut.bookId,author:'Exact edition author',state:'ARCHIVED',activeCopies:0};
  for(const catalogGrant of ['library.read','library.manage']){
    const f=fixture({loans:[checkedOut],catalogGrant,books:[sameTitle,edition]});
    const html=await f.detail(checkedOut.id,id(39));
    const href=exactAnchor(html,'View book record and physical copies');
    assert.equal(href.href,origin+'/workspace/'+school.id+'/library/'+edition.id);
    assert.match(html,/data-prefetch="off">View book record and physical copies<[/]a>/);
    assert.deepEqual(f.calls,[{path:member,query:{}},{path:caps,query:{}},{path:loanApi+'/'+checkedOut.id,query:{}}]);
    const bookHtml=await f.book(href.pathname.split('/').at(-1)!);
    assert.match(bookHtml,/Exact edition author/);
    assert.match(bookHtml,/ACTUAL-INVENTORY-COPY/);
    assert.doesNotMatch(bookHtml,/Other edition author|Synthetic borrower|Add physical copy|Retire this copy/);
    assert.deepEqual(f.calls.slice(3),[{path:member,query:{}},{path:catalogCap,query:{}},
      {path:bookApi+'/'+edition.id,query:{}},{path:bookApi+'/'+edition.id+'/copies',query:{limit:'25'}}]);
  }
});

test('a loan-only role has no book handoff and saved navigation rechecks catalog access and exact school',async()=>{
  const checkedOut=loan(40,'COPY-A');
  const edition:FixtureBook={id:checkedOut.bookId,title,author:'Exact edition author',isbn:null,state:'PUBLISHED',revision:1,activeCopies:1};
  const absent=fixture({loans:[checkedOut]});
  assert.doesNotMatch(await absent.detail(checkedOut.id),/View book record and physical copies|\/library\/bd8904ab/);
  await assert.rejects(absent.book(edition.id),missing);
  assert.deepEqual(absent.calls.map(({path})=>path),[member,caps,loanApi+'/'+checkedOut.id,member]);
  const wrongSchool=fixture({loans:[checkedOut],catalogGrant:'library.read'});
  await assert.rejects(wrongSchool.book(edition.id,id(99)),missing);
  assert.deepEqual(wrongSchool.calls.map(({path})=>path),[member]);
  const off=fixture({loans:[checkedOut],catalogGrant:'library.read',catalogEnabled:false});
  await assert.rejects(off.book(edition.id),missing);
  assert.deepEqual(off.calls.map(({path})=>path),[member,catalogCap]);
  for(const status of [403,404]){
    const denied=fixture({loans:[checkedOut],catalogGrant:'library.read',bookStatus:status,books:[edition]});
    await assert.rejects(denied.book(edition.id),missing);
    assert.deepEqual(denied.calls.map(({path})=>path),[member,catalogCap,bookApi+'/'+edition.id]);
  }
});

test('checked-out and returned focus are page-local, preserve the native after cursor, and return from the exact loan',async()=>{
  const loans=Array.from({length:21},(_,i)=>loan(i+21,'KNOWN-COPY-'+i,i===1||i===20?null:'2026-11-26'));
  const after=id(20);
  const f=fixture({loans});
  const open=await f.render(after,'open');
  assert.match(open,/Other pages may contain matches/);
  assert.deepEqual(loanLinks(open).map(({href})=>href),[route+'/'+id(22)+'?after='+after+'&amp;focus=open']);
  assert.deepEqual(Object.fromEntries(exactAnchor(open,'Next page').searchParams),{after:id(40),focus:'open'});
  assert.deepEqual(Object.fromEntries(exactAnchor(open,'First page').searchParams),{focus:'open'});
  assert.deepEqual(Object.fromEntries(exactAnchor(open,'All loans').searchParams),{after});
  assert.deepEqual(f.calls,[{path:member,query:{}},{path:caps,query:{}},{path:loanApi,query:{limit:'21',after}}]);
  const detail=await f.detail(id(22),after,'open');
  assert.deepEqual(Object.fromEntries(exactAnchor(detail,'Back to circulation').searchParams),{after,focus:'open'});
  assert.deepEqual(f.calls.slice(-1),[{path:loanApi+'/'+id(22),query:{}}]);
  const returned=await f.render(after,'returned');
  assert.equal(loanLinks(returned).length,19);
  assert.doesNotMatch(returned,/KNOWN-COPY-20/); // Native lookahead not inspected.
});

test('filtered empty does not hide Next, and partial pages provide only a same-focus retry',async()=>{
  const loans=Array.from({length:21},(_,i)=>loan(i+21,'CHECK-COPY-'+i,i===20?null:'2026-11-26'));
  const after=id(20);
  const open=await fixture({loans}).render(after,'open');
  assert.match(open,/No checked-out loans on this page/);
  assert.equal(loanLinks(open).length,0);
  assert.deepEqual(Object.fromEntries(exactAnchor(open,'Next page').searchParams),{after:id(40),focus:'open'});
  const partial=await fixture({loans,ledgerEnvelope:{status:206}}).render(after,'open');
  assert.match(partial,/ledger page could not be verified/);
  assert.doesNotMatch(partial,/No checked-out loans|CHECK-COPY-|Next page/);
  assert.deepEqual(Object.fromEntries(exactAnchor(partial,'Retry this ledger page').searchParams),{after,focus:'open'});
});

test('the ledger rejects an invalid or repeated focus before any school or loan read',async()=>{
  for(const focus of ['global',['open','returned']]){
    const f=fixture({loans:[]});
    await assert.rejects(f.render(undefined,focus),missing);
    assert.deepEqual(f.calls,[]);
  }
});

test('an uncertain exact loan read preserves the same loan and desk scope, then shows its current open or returned state',async()=>{
  const active=loan(40,'EXACT-LOAN-COPY'),other=loan(41,'UNRELATED-COPY'),after=id(39);
  for(const [initialFailure,returned] of [
    [()=>new Response(null,{status:429}),true],
    [()=>new Response(null,{status:503}),false],
    [()=>{throw new DOMException('Private fixture deadline','TimeoutError');},true],
    [()=>{throw new DOMException('Private fixture cancellation','AbortError');},false],
    [()=>{throw new TypeError('fetch failed',{cause:new Error('Private fixture socket')});},true],
  ] as const){
    let noReply=true;
    const f=fixture({loans:[active,other],permission:'library.loans.manage',canIssue:true,catalogGrant:'library.read',
      exactReply:row=>noReply?initialFailure():Response.json({...row,returnedOn:returned?'2026-11-26':null})});
    const paths=[member,caps,loanApi+'/'+active.id],initial=await f.detail(active.id,after,'open');
    assert.match(initial,/Loan details unavailable/);
    assert.match(initial,/This check did not record a return/);
    assert.doesNotMatch(initial,/Fictional Atlas|Synthetic borrower|EXACT-LOAN-COPY|UNRELATED-COPY|past due|Review physical return|<strong>Returned|View book record|Private fixture/i);
    const retry=exactAnchor(initial,'Retry this exact loan');
    const back=exactAnchor(initial,'Back to circulation');
    assert.equal(retry.pathname,route+'/'+active.id);
    assert.equal(back.pathname,route);
    for(const url of [retry,back])assert.deepEqual(Object.fromEntries(url.searchParams),{after,focus:'open'});
    assert.deepEqual(f.calls.map(({path})=>path),paths);
    noReply=false;
    const current=await f.detail(retry.pathname.split('/').at(-1)!,retry.searchParams.get('after')!,retry.searchParams.get('focus')!);
    assert.match(current,/Synthetic borrower 40/);
    assert.doesNotMatch(current,/Synthetic borrower 41|Loan details unavailable/);
    if(returned){
      assert.match(current,/<strong>Returned:<\/strong>/);
      assert.doesNotMatch(current,/Review physical return/);
    }else{
      assert.match(current,/Past due/i);
      assert.match(current,/Review physical return/);
    }
    assert.deepEqual(f.calls.map(({path})=>path),[...paths,...paths]);
    assert.ok(f.calls.every(({query})=>!Object.keys(query).length));
  }
});

test('exact loan transport recovery retains only validated hints and never masks identity or authorization refusal',async()=>{
  const active=loan(40,'EXACT-LOAN-COPY');
  const f=fixture({loans:[active],exactStatus:503});
  const unavailable=await f.detail(active.id,id(41),['open','returned']);
  assert.equal(exactAnchor(unavailable,'Retry this exact loan').href,origin+route+'/'+active.id);
  assert.equal(exactAnchor(unavailable,'Back to circulation').href,origin+route);
  for(const code of [401,403,404]){
    const failed=fixture({loans:[active],exactStatus:code});
    await assert.rejects(failed.detail(active.id),missing);
    assert.deepEqual(failed.calls.map(({path})=>path),[member,caps,loanApi+'/'+active.id]);
  }
  const wrong=fixture({loans:[active],exactReply:()=>Response.json(loan(41,'WRONG-COPY'))});
  await assert.rejects(wrong.detail(active.id),/Unexpected circulation record/);
  const partial=fixture({loans:[active],exactReply:()=>Response.json(active,{status:206})});
  await assert.rejects(partial.detail(active.id),/Incomplete exact circulation response/);
  const bug=fixture({loans:[active],exactReply:()=>{throw new TypeError('application bug');}});
  await assert.rejects(bug.detail(active.id),/application bug/);
});
