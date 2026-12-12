import assert from 'node:assert/strict';
import { existsSync, readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { dirname, resolve } from 'node:path';
import { test } from 'node:test';
import { fileURLToPath } from 'node:url';
import { compileFunction } from 'node:vm';
import ts from 'typescript';
import { isValidElement, type ReactElement, type ReactNode } from 'react';
import type { AccessionLookupOutcome } from '../lib/library-circulation-contracts.ts';

const root = fileURLToPath(new URL('../', import.meta.url));
const external = createRequire(import.meta.url);
const id = (n: number) => '516bed02-c483-4e20-a471-' + String(n).padStart(12, '0');
const school = { id: id(1), slug: 'synthetic-library', displayName: 'Synthetic library school' };
const origin = 'http://127.0.0.1:8080';
const base = '/api/v1/schools/' + school.id + '/library';
const books = base + '/lendable-copies';
const borrower = { studentId: id(31), studentName: 'Synthetic borrower' };
const today = '2027-01-30', dueOn = '2027-01-31';
const exact = { bookId: id(400), copyId: id(121), title: 'Exact synthetic book', accessionCode: 'A' };
const noise = (n: number) => ({ bookId: id(401), copyId: id(n), title: 'A prefix noise ' + n, accessionCode: 'A.' + n });
const actionPath = 'app/workspace/[schoolId]/library-circulation/actions.ts';
const clientPath = 'app/workspace/[schoolId]/library-circulation/issue/review.tsx';
const scan = { mode: 'accession' as const, accessionCode: 'a' };
const input = { copyPage: scan, borrowerPage: { search: 'Synthetic' }, bookId: exact.bookId, copyId: exact.copyId,
  studentId: borrower.studentId, dueOn };
type Call = { path: string; method: string; query: Record<string, string>; body: unknown };
const privateCopies=(body:unknown,init:ResponseInit={})=>{
  const headers=new Headers(init.headers);
  if(!headers.has('Cache-Control'))headers.set('Cache-Control','no-store');
  return Response.json(body,{...init,headers});
};

function fixture({
  permissions=['library.loans.manage'], canIssue=true, requestOrigin=origin,
  copies=()=>privateCopies([noise(112), exact]),
  issue=()=>privateCopies({id:id(600),...exact,...borrower,issuedOn:today,dueOn,returnedOn:null},{status:201}),
}: {
  permissions?: string[]; canIssue?: boolean; requestOrigin?: string;
  copies?: (query: Record<string,string>)=>Response; issue?:()=>Response;
} = {}) {
  const modules=new Map<string,Record<string,unknown>>();
  const calls:Call[]=[]; const revalidations:string[]=[];
  const fetchFixture:typeof fetch=async(url,options)=>{
    assert.ok(url instanceof URL);
    assert.equal(url.origin,origin);
    assert.equal(options?.cache,'no-store');
    assert.equal(new Headers(options?.headers).get('Authorization'),'Bearer synthetic-library-only');
    const path=url.pathname,query=Object.fromEntries(url.searchParams),method=options?.method??'GET';
    const body=options?.body?JSON.parse(String(options.body)):undefined;
    calls.push({path,method,query,body});
    if(path==='/api/v1/me/schools')return Response.json([{...school,permissions}]);
    if(path===base+'/loan-capabilities')return Response.json({canRead:true,canIssue,schoolToday:today});
    if(path===base+'/borrowers'){
      assert.deepEqual(query,{limit:'21',search:'Synthetic'});
      return Response.json([borrower]);
    }
    if(path===books){
      assert.equal(method,'GET');
      assert.equal(body,undefined);
      return copies(query);
    }
    assert.equal(path,base+'/books/'+exact.bookId+'/copies/'+exact.copyId+'/loans');
    assert.equal(method,'POST');
    assert.deepEqual({...body,operationId:undefined},{studentId:borrower.studentId,dueOn,operationId:undefined});
    assert.match(body.operationId,/^[a-f0-9-]+$/);
    return issue();
  };
  function load(file:string):Record<string,unknown>{
    const old=modules.get(file);
    if(old)return old;
    const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{
      fileName:file,reportDiagnostics:true,compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,
        target:ts.ScriptTarget.ES2022,esModuleInterop:true,ignoreDeprecations:'6.0'},
    });
    assert.deepEqual(diagnostics,[]);
    const module={exports:{}};
    modules.set(file,module.exports);
    const local=(name:string)=>{
      if(name==='server-only')return {};
      if(name==='next/headers')return {headers:async()=>new Headers({origin:requestOrigin})};
      if(name==='next/navigation')return {redirect:()=>{throw Error('Unauthorized');},notFound:()=>{throw Error('Not found');}};
      if(name==='next/cache')return {revalidatePath:(path:string)=>revalidations.push(path)};
      if(!name.startsWith('.'))return external(name);
      const path=resolve(dirname(file),name);
      if(path===resolve(root,'lib/auth'))return {key:()=>new Uint8Array(32).fill(8),sessionToken:async()=>'synthetic-library-only',appOrigin:()=>origin};
      return load([path,path+'.ts',path+'.tsx'].find(existsSync)??path);
    };
    compileFunction(outputText,['require','module','exports','fetch','process'],{filename:file})(
      local,module,module.exports,fetchFixture,{env:{EDUVERSE_API_ORIGIN:origin}});
    return module.exports;
  }
  const action=load(resolve(root,actionPath)) as typeof import('../app/workspace/[schoolId]/library-circulation/actions.ts');
  return { action, calls, revalidations, copyReads:()=>calls.filter(({path})=>path===books), writes:()=>calls.filter(({method})=>method!=='GET') };
}

test('scanner lookup selects only the exact school accession, including a configured single-character code',async()=>{
  const f=fixture();
  assert.equal(typeof f.action.searchLibraryAccession,'function','the checkout needs an exact scanner lookup action');
  const result=await f.action.searchLibraryAccession(school.id,scan);
  assert.deepEqual(result,{kind:'found',row:exact,scope:{mode:'accession',accessionCode:'A'}});
  assert.deepEqual(f.copyReads(),[{path:books,method:'GET',query:{limit:'21',search:'A'},body:undefined}]);
  assert.equal(f.calls.some(({path})=>path.endsWith('/borrowers')),false);
  assert.deepEqual(f.writes(),[]);
});

test('mixed title/prefix pages return no other book, and a lookahead row needs explicit next-page review',async()=>{
  const f=fixture({copies:query=>query.after
    ?privateCopies([exact])
    :privateCopies([...Array.from({length:20},(_,i)=>noise(i+101)),exact])});
  const first=await f.action.searchLibraryAccession(school.id,scan);
  assert.deepEqual(first,{kind:'more',scope:{mode:'accession',accessionCode:'A',after:id(120)}});
  assert.equal(f.copyReads().length,1);
  assert.equal(JSON.stringify(first).includes('prefix noise'),false);
  assert.equal(first.kind,'more');
  if(first.kind!=='more')assert.fail('Expected next result window');
  assert.deepEqual(await f.action.searchLibraryAccession(school.id,first.scope),{kind:'found',row:exact,scope:first.scope});
  assert.deepEqual(f.copyReads().at(-1)?.query,{limit:'21',search:'A',after:id(120)});
  const without=fixture({copies:()=>privateCopies([noise(112)])});
  assert.deepEqual(await without.action.searchLibraryAccession(school.id,scan),{kind:'not-found'});
  assert.deepEqual(f.writes(),[]);
});

test('accession authority independently denies invalid payloads, foreign school, read-only and native revocation',async()=>{
  for(const raw of ['https://external.example',' A','A\n','Ａ','a_b','a'.repeat(41),'',null]){
    const f=fixture();
    assert.equal((await f.action.searchLibraryAccession(school.id,{mode:'accession',accessionCode:raw})).kind,'error');
    assert.deepEqual(f.calls,[]);
  }
  const denied=[fixture({permissions:['library.loans.read']}),fixture({canIssue:false}),fixture({requestOrigin:'https://external.example'})];
  for(const f of denied){
    assert.equal((await f.action.searchLibraryAccession(school.id,scan)).kind,'error');
    assert.deepEqual(f.copyReads(),[]);
  }
  const foreign=fixture();
  assert.equal((await foreign.action.searchLibraryAccession(id(900),scan)).kind,'error');
  assert.deepEqual(foreign.copyReads(),[]);
  const independentlyDenied=fixture({copies:()=>new Response(null,{status:403})});
  assert.equal((await independentlyDenied.action.searchLibraryAccession(school.id,scan)).kind,'error');
  assert.equal(independentlyDenied.copyReads().length,1);
});

test('an invalid or incomplete lookup is never an exact result or negative proof',async()=>{
  for(const copies of [
    ()=>privateCopies([], {status:206}),()=>privateCopies([], {headers:{'Content-Range':'items 0-0/100'}}),
    ()=>privateCopies([exact,{...exact,copyId:id(122)}]),()=>privateCopies([exact,noise(112)]),
    ()=>privateCopies([noise(112),noise(112)]),
    ()=>new Response('unreadable',{status:200,headers:{'Cache-Control':'no-store','Content-Type':'application/json'}}),
  ]){
    const f=fixture({copies});
    assert.equal((await f.action.searchLibraryAccession(school.id,scan)).kind,'error');
    assert.deepEqual(f.writes(),[]);
  }
});

test('review independently rechecks the scanned accession, book, physical copy and eligible borrower, with no scan write',async()=>{
  const f=fixture();
  const first=await f.action.searchLibraryAccession(school.id,scan);
  assert.equal(first.kind,'found');
  const reviewed=await f.action.reviewLibraryIssue(school.id,input);
  assert.equal(reviewed.kind,'review');
  if(reviewed.kind!=='review')assert.fail('Expected exact review');
  assert.equal(reviewed.summary.accessionCode,'A');
  assert.equal(reviewed.summary.title,exact.title);
  assert.equal(f.copyReads().length,2);
  assert.deepEqual(f.writes(),[]);
  assert.equal((await f.action.issueLibraryLoan(school.id,reviewed.ticket,'no')).kind,'error');
  assert.deepEqual(f.writes(),[]);
  assert.equal((await f.action.issueLibraryLoan(school.id,reviewed.ticket,'yes')).kind,'success');
  assert.equal(f.writes().length,1);
  for(const wrong of [{copyId:id(112)},{bookId:id(401)},{copyPage:{...scan,accessionCode:'A.112'}},{studentId:id(901)}]){
    const other=fixture();
    assert.equal((await other.action.reviewLibraryIssue(school.id,{...input,...wrong})).kind,'error');
    assert.deepEqual(other.writes(),[]);
  }
  const stale=fixture({copies:()=>privateCopies([noise(112)])});
  assert.equal((await stale.action.reviewLibraryIssue(school.id,input)).kind,'error');
  assert.deepEqual(stale.writes(),[]);
});

type ElementProps={children?:ReactNode;name?:string;'aria-label'?:string;onChange?:(e:{target:{value:string}})=>void;
  onSubmit?:(e:{preventDefault:()=>void})=>void;onClick?:()=>void};
function find(tree:ReactNode,predicate:(node:ReactElement<ElementProps>)=>boolean):ReactElement<ElementProps>|undefined{
  if(Array.isArray(tree))return tree.map(row=>find(row,predicate)).find(Boolean);
  if(!isValidElement<ElementProps>(tree))return undefined;
  return predicate(tree)?tree:find(tree.props.children,predicate);
}

test('keyboard submission loads the selected exact code, never selects automatically, and ignores a pre-edit response',async()=>{
  const source=resolve(root,clientPath);
  const {outputText}=ts.transpileModule(readFileSync(source,'utf8'),{
    fileName:source,compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,
      esModuleInterop:true,ignoreDeprecations:'6.0'}});
  const exported={} as typeof import('../app/workspace/[schoolId]/library-circulation/issue/review.tsx');
  const outer:unknown[]=[true],scanner:unknown[]=[],outerRefs:{current:unknown}[]=[],scannerRefs:{current:unknown}[]=[];
  let current=outer,refs=outerRefs,next=0,ref=0,searches=0;
  let complete:(result:AccessionLookupOutcome)=>void=()=>assert.fail('No pending exact lookup');
  const selected:unknown[]=[];
  function setScope(scope:unknown[],references:{current:unknown}[]){
    current=scope;refs=references;next=0;ref=0;
  }
  compileFunction(outputText,['require','exports','module'])((name:string)=>{
    if(name==='react')return {useEffect:()=>{},useRef:(seed:unknown)=>{const index=ref++;return refs[index]??(refs[index]={current:seed});},
      useState:(seed:unknown)=>{const index=next++,active=current;if(!(index in active))active[index]=seed;
        return [active[index],(value:unknown)=>{active[index]=value;}];}};
    if(name==='next/link'||name.endsWith('.module.css'))return {};
    if(name==='../actions')return {searchLibraryAccession:async(_school:string,scope:{accessionCode:string})=>{
      assert.equal(_school,school.id);
      const expected=searches===0?'A':'B';
      assert.equal(scope.accessionCode,expected);
      searches++;
      return new Promise<AccessionLookupOutcome>(resolve=>{complete=resolve;});
    }};
    if(name.endsWith('/library-circulation-contracts'))return {loanDueWindow:()=>null,validLoanDue:()=>false};
    return external(name);
  },exported,{exports:exported});
  setScope(outer,outerRefs);
  const ready=exported.ReviewIssueForm({school:school.id,base:'/workspace/'+school.id+'/library-circulation',schoolToday:today});
  const inner=find(ready,node=>typeof node.type==='function'&&node.type.name==='ExactAccessionLookup');
  assert.ok(inner&&typeof inner.type==='function');
  const component=inner.type as (props:{school:string;select:(selection:unknown)=>void})=>ReactNode;
  const render=()=>{setScope(scanner,scannerRefs);return component({school:school.id,select:selection=>selected.push(selection)});};
  const field=()=>find(render(),node=>node.type==='input'&&node.props.name==='accession');
  const form=()=>find(render(),node=>node.type==='form'&&node.props['aria-label']==='Lookup exact library accession');
  const choose=()=>find(render(),node=>node.type==='button'&&node.props.children==='Select this exact copy');
  field()!.props.onChange!({target:{value:'A'}});
  form()!.props.onSubmit!({preventDefault:()=>{}});
  field()!.props.onChange!({target:{value:'B'}});
  complete({kind:'found',row:exact,scope:{mode:'accession',accessionCode:'A'}});
  await new Promise<void>(done=>setImmediate(done));
  assert.equal(choose(),undefined);
  assert.deepEqual(selected,[]);
  form()!.props.onSubmit!({preventDefault:()=>{}});
  const revised={...exact,accessionCode:'B'};
  const confirmed={kind:'found' as const,row:revised,scope:{mode:'accession' as const,accessionCode:'B'}};
  complete(confirmed);
  await new Promise<void>(done=>setImmediate(done));
  assert.deepEqual(selected,[]);
  choose()!.props.onClick!();
  assert.deepEqual(selected,[{row:revised,scope:confirmed.scope}]);
});

test('exact accession needs a complete native private JSON result before search or a loan review',async()=>{
  const noStore={'Cache-Control':'no-store'};
  const invalid=[
    ()=>new Response('[]',{headers:{...noStore,'Content-Type':'text/plain'}}),
    ()=>new Response(JSON.stringify([exact]),{headers:{...noStore,'Content-Type':'text/plain'}}),
    ()=>Response.json([]),
    ()=>privateCopies([exact],{headers:{'Cache-Control':'public, max-age=60'}}),
  ];
  for(const response of invalid){
    const f=fixture({copies:response});
    assert.equal((await f.action.searchLibraryAccession(school.id,scan)).kind,'error');
    assert.equal((await f.action.reviewLibraryIssue(school.id,input)).kind,'error');
    assert.equal(f.copyReads().length,2);
    assert.deepEqual(f.writes(),[]);
  }
  const genuine=fixture({copies:()=>privateCopies([])});
  assert.deepEqual(await genuine.action.searchLibraryAccession(school.id,scan),{kind:'not-found'});
  assert.deepEqual(genuine.writes(),[]);
});

const existingLoan={id:id(600),...exact,...borrower,issuedOn:today,dueOn,returnedOn:null as string|null};
test('reviewed library issue never confirms a mismatched physical accession or newly issued loan already returned',async()=>{
  for(const correction of [{accessionCode:'B.17'},{returnedOn:dueOn}]){
    const f=fixture({issue:()=>privateCopies({...existingLoan,...correction},{status:201})});
    const reviewed=await f.action.reviewLibraryIssue(school.id,input);
    if(reviewed.kind!=='review')assert.fail('Expected an exact synthetic physical review');
    const outcome=await f.action.issueLibraryLoan(school.id,reviewed.ticket,'yes');
    assert.equal(outcome.kind,'uncertain','Only the exact reviewed accession and a genuinely new unreturned loan can confirm 201');
    assert.ok(!('id' in outcome));
    assert.deepEqual(f.revalidations,[]);
    assert.equal(f.writes().length,1);
  }
});

test('canonical 201 and same-ticket 200 replay keep the operation and allow existing returned status and mutable labels',async()=>{
  let replay=false;
  const f=fixture({issue:()=>privateCopies({...existingLoan,title:'Renamed synthetic book',
    studentName:'Renamed synthetic borrower',returnedOn:replay?dueOn:null},{status:replay?200:201})});
  const review=await f.action.reviewLibraryIssue(school.id,input);
  if(review.kind!=='review')assert.fail('Expected exact synthetic review');
  assert.deepEqual(await f.action.issueLibraryLoan(school.id,review.ticket,'yes'),{
    kind:'success',id:existingLoan.id,message:'Loan issued for the reviewed copy and borrower.',
  });
  replay=true;
  assert.deepEqual(await f.action.issueLibraryLoan(school.id,review.ticket,'yes'),{
    kind:'success',id:existingLoan.id,message:'This exact loan was already recorded. No duplicate was created.',
  });
  assert.equal(f.writes().length,2);
  assert.deepEqual(f.writes()[0],f.writes()[1]);
});

test('the actual issue controller retains the exact review after contradiction, and only explicit replay clears it',async()=>{
  let replay=false;
  const f=fixture({issue:()=>replay?privateCopies({...existingLoan,returnedOn:dueOn},{status:200}):
    privateCopies({...existingLoan,accessionCode:'B.17'},{status:201})});
  const reviewed=await f.action.reviewLibraryIssue(school.id,input);
  if(reviewed.kind!=='review')assert.fail('Expected exact synthetic review');
  const values:unknown[]=[true,undefined,undefined,undefined,today,reviewed,true,false,false,false,undefined];
  const reads=new Map<string,string>(), removals:string[]=[];
  let stateIndex=0;
  let finished:()=>void=()=>assert.fail('No in-flight explicit reviewed issue');
  const ref={current:false};
  const file=resolve(root,clientPath);
  const {outputText}=ts.transpileModule(readFileSync(file,'utf8'),{
    fileName:file,compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,
      esModuleInterop:true,ignoreDeprecations:'6.0'}});
  const mod={exports:{} as typeof import('../app/workspace/[schoolId]/library-circulation/issue/review.tsx')};
  compileFunction(outputText,['require','exports','module','sessionStorage'],{filename:file})((name:string)=>{
    if(name==='react')return {useEffect:()=>{},useRef:()=>ref,useState:(initial:unknown)=>{
      const i=stateIndex++;
      if(!(i in values))values[i]=initial;
      return [values[i],(value:unknown)=>{values[i]=value;if(i===7&&value===false)finished();}];
    }};
    if(name==='../actions')return f.action;
    if(name.endsWith('.module.css'))return {};
    if(name==='next/link')return 'a';
    if(name.endsWith('/library-circulation-contracts'))return {loanDueWindow:()=>({first:today,last:dueOn}),validLoanDue:()=>true};
    return external(name);
  },mod.exports,mod,{
    getItem:(key:string)=>reads.get(key)??null,
    setItem:(key:string,value:string)=>reads.set(key,value),
    removeItem:(key:string)=>{removals.push(key);reads.delete(key);},
  });
  const render=()=>{stateIndex=0;return mod.exports.ReviewIssueForm({school:school.id,base,schoolToday:today});};
  async function submit(){
    const form=find(render(),element=>element.props['aria-label']==='Confirm exact library issue');
    assert.ok(form?.props.onSubmit);
    const settled=new Promise<void>(resolve=>{finished=resolve;});
    form.props.onSubmit({preventDefault:()=>{}});
    await settled;
  }
  await submit();
  assert.equal(f.writes().length,1);
  assert.deepEqual(f.revalidations,[]);
  assert.equal(reads.get('eduverse-library-pending:'+school.id),reviewed.ticket);
  assert.deepEqual(removals,[]);
  assert.ok(find(render(),element=>element.props.children==='Retry same issue'));
  assert.ok(!find(render(),element=>element.props.children==='Open exact recorded loan'));
  assert.equal(values[6],false,'Fresh deliberate re-confirmation is required');
  replay=true;
  values[6]=true;
  await submit();
  assert.equal(f.writes().length,2);
  assert.deepEqual(f.writes()[0],f.writes()[1]);
  assert.deepEqual(removals,['eduverse-library-pending:'+school.id]);
  assert.ok(find(render(),element=>element.props.children==='Open exact recorded loan'));
});
