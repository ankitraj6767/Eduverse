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
const title='Fictional Atlas',issuedOn='2026-11-20',today='2026-11-28';
const missing=new Error('Synthetic not found');
function loan(n:number,accessionCode:string,returnedOn:string|null=null){
  return {id:id(n),bookId:id(100),copyId:id(101),studentId:id(102),title,accessionCode,studentName:'Synthetic borrower '+n,
    issuedOn,dueOn:'2026-11-27',returnedOn};
}

function fixture({loans,permission='library.loans.read',canRead=true,exactStatus=200}:{
  loans:ReturnType<typeof loan>[];permission?:string;canRead?:boolean;exactStatus?:number;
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
    if(path===member)return Response.json([{...school,permissions:[permission]}]);
    if(path===caps)return Response.json({canRead,canIssue:false,schoolToday:today});
    if(path===loanApi){
      const after=url.searchParams.get('after')??'';
      return Response.json(loans.filter((row)=>row.id>after).slice(0,Number(url.searchParams.get('limit'))));
    }
    assert.ok(path.startsWith(loanApi+'/'));
    assert.equal(url.search,'','the exact loan read must never receive a list cursor');
    const selected=loans.find((row)=>path===loanApi+'/'+row.id);
    assert.ok(selected);
    return exactStatus===200?Response.json(selected):new Response(null,{status:exactStatus});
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
    default:(props:{params:Promise<{schoolId:string}>;searchParams:Promise<{after?:string|string[]}>})=>Promise<ReactNode>;
  };
  return {calls,async render(after?:string|string[]){
    return renderToStaticMarkup(await entry.default({params:Promise.resolve({schoolId:school.id}),searchParams:Promise.resolve(after?{after}:{})}));
  },async detail(loanId:string,after?:string|string[]){
    const page=load(resolve(web,'app/workspace/[schoolId]/library-circulation/[loanId]/page.tsx')) as {
      default:(props:{params:Promise<{schoolId:string;loanId:string}>;searchParams:Promise<{after?:string|string[]}>})=>Promise<ReactNode>;
    };
    return renderToStaticMarkup(await page.default({params:Promise.resolve({schoolId:school.id,loanId}),
      searchParams:Promise.resolve(after?{after}:{})}));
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
