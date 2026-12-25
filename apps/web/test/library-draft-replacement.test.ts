import assert from 'node:assert/strict';
import test from 'node:test';
import {existsSync,readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {dirname,resolve} from 'node:path';
import {fileURLToPath} from 'node:url';
import {compileFunction} from 'node:vm';
import ts from 'typescript';
import type {DraftTitle,ReplacementPrepared,ReplacementOutcome,ReplacementReview} from '../lib/library-draft-replacement-contracts';

const web=fileURLToPath(new URL('../',import.meta.url)),external=createRequire(import.meta.url);
const id='1e410bc0-df03-4dc6-ad1f-9a7fd86eed01',book='1e410bc0-df03-4dc6-ad1f-9a7fd86eed02',replacement='1e410bc0-df03-4dc6-ad1f-9a7fd86eed03',foreign='1e410bc0-df03-4dc6-ad1f-9a7fd86eed04';
const scope={school:id,book},origin='http://127.0.0.1:8080',token='synthetic-library-review';
const member='/api/v1/me/schools',root='/api/v1/schools/'+id+'/library/books/'+book,reviewPath=root+'/draft-replacement-review',postPath=root+'/reviewed-draft-replacement';
const original={title:'Original title',author:'Original author',isbn:'9780306406157'};
const reviewed:ReplacementReview={schoolId:id,originalId:book,revision:0,original};
const target:DraftTitle={title:'Corrected title',author:null,isbn:null};
const receipt={schoolId:id,originalId:book,originalRevision:1,replacementId:replacement,replacementRevision:0,original,replacement:target};
const json=(body:unknown,status=200)=>Response.json(body,{status,headers:{'Cache-Control':'no-store'}});
function fixture({grant=true,eligible=true,postStatus=201,lost=false,wrongReceipt=false,denyAt=0,race=false,wire}:{
  grant?:boolean;eligible?:boolean;postStatus?:number;lost?:boolean;wrongReceipt?:boolean;denyAt?:number;race?:boolean;
  wire?:(kind:'member'|'review'|'receipt',value:unknown)=>Response|undefined;
}={}){
  let reads=0,posts=0,mutations=0,available=eligible,session=token;const calls:string[]=[],bodies:unknown[]=[],cache=new Map<string,Record<string,unknown>>();
  let release!:()=>void;const queue=new Promise<void>(r=>{release=r;});
  const fetchFixture:typeof fetch=async(url,options)=>{
    assert.ok(url instanceof URL);assert.equal(url.origin,origin);assert.equal(url.search,'');assert.equal(options?.cache,'no-store');assert.equal(options?.redirect,'error');
    assert.equal(new Headers(options?.headers).get('Authorization'),'Bearer '+session);calls.push(options?.method+' '+url.pathname);
    if(url.pathname===member){assert.equal(options?.method,'GET');reads++;
      const rows=[{id,slug:'fictional-library',displayName:'Fictional library',permissions:grant&&reads!==denyAt?['library.manage']:['library.read']},
        {id:foreign,slug:'foreign-library',displayName:'Foreign library',permissions:['library.manage']}];
      return wire?.('member',rows)??json(rows);}
    if(url.pathname===reviewPath){assert.equal(options?.method,'GET');assert.equal(options?.body,undefined);return available?(wire?.('review',reviewed)??json(reviewed)):json({},409);}
    assert.equal(url.pathname,postPath);assert.equal(options?.method,'POST');posts++;
    const body=JSON.parse(String(options?.body));bodies.push(body);
    if(postStatus!==201)return json({},postStatus);
    if(race){if(posts===2)release();await queue;}
    if(!available)return json({},409);available=false;mutations++;
    if(lost)throw new TypeError('Synthetic lost response');
    const saved=wrongReceipt?{...receipt,replacementId:book}:receipt;
    return wire?.('receipt',saved)??json(saved,201);
  };
  function load(file:string):Record<string,unknown>{
    const cached=cache.get(file);if(cached)return cached;
    const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,target:ts.ScriptTarget.ES2022,esModuleInterop:true,ignoreDeprecations:'6.0'}});
    assert.deepEqual(diagnostics,[]);const m={exports:{}};cache.set(file,m.exports);
    const importer=(name:string):unknown=>{
      if(name==='server-only')return {};
      if(name==='next/headers')return {headers:async()=>new Headers({origin})};
      if(!name.startsWith('.'))return external(name);
      const target=resolve(dirname(file),name);
      if(target===resolve(web,'lib/auth'))return {sessionToken:async()=>session,appOrigin:()=>origin,key:()=>new Uint8Array(32).fill(23)};
      return load([target,target+'.ts'].find(existsSync)??target);
    };
    compileFunction(outputText,['require','module','exports','fetch','process'],{filename:file})(importer,m,m.exports,fetchFixture,{env:{EDUVERSE_API_ORIGIN:origin}});
    return m.exports;
  }
  const a=load(resolve(web,'app/workspace/[schoolId]/library/[bookId]/draft-replacement/actions.ts')) as {
    prepareReplacement:(raw:unknown)=>Promise<ReplacementPrepared>;confirmReplacement:(raw:unknown)=>Promise<ReplacementOutcome>;
  };
  return {calls,bodies,posts:()=>posts,mutations:()=>mutations,rotate:()=>{session='changed';},revoke:()=>{available=false;},
    prepare:(proposed=target,previous=reviewed,selected=scope)=>a.prepareReplacement({scope:selected,selection:{review:previous,target:proposed}}),
    confirm:(ticket:string,selected=scope,confirmed=true)=>a.confirmReplacement({scope:selected,ticket,confirmed})};
}
async function ticket(f:ReturnType<typeof fixture>){
  const outcome=await f.prepare();if(outcome.kind!=='review')throw Error('Expected reviewed draft');return outcome.ticket;
}
test('exact reviewed title replacement sends no scan, exact originals and explicit target once',async()=>{
  const f=fixture(),t=await ticket(f);assert.equal(f.posts(),0);
  assert.equal((await f.confirm(t,scope,false)).kind,'unavailable');
  assert.equal((await f.confirm(t,{school:id,book:foreign})).kind,'stale');
  assert.deepEqual(await f.confirm(t),{kind:'recorded',receipt});
  assert.equal(f.posts(),1);assert.equal(f.mutations(),1);
  assert.deepEqual(f.bodies,[{expectedRevision:0,expectedTitle:original.title,expectedAuthor:original.author,expectedIsbn:original.isbn,...target}]);
  assert.ok(f.calls.every(p=>['GET '+member,'GET '+reviewPath,'POST '+postPath].includes(p)));
});
test('same reserved ISBN, unchanged target, wrong school or noncanonical wire cannot be reviewed',async()=>{
  const f=fixture();
  assert.equal((await f.prepare({...target,isbn:original.isbn})).kind,'unavailable');
  assert.equal((await f.prepare(original)).kind,'unavailable');
  assert.equal((await f.prepare(target,{...reviewed,schoolId:foreign})).kind,'unavailable');
  assert.equal((await f.prepare({...target,isbn:'9780306406158'})).kind,'unavailable');
  assert.equal(f.calls.length,0);
});
test('lack of management, ineligible history, stale reviewed draft and rotated session prevent POST',async()=>{
  const no=fixture({grant:false});assert.equal((await no.prepare()).kind,'unavailable');assert.deepEqual(no.calls,['GET '+member]);
  const bad=fixture({eligible:false});assert.equal((await bad.prepare()).kind,'unavailable');assert.equal(bad.posts(),0);
  const f=fixture(),t=await ticket(f);f.revoke();assert.equal((await f.confirm(t)).kind,'stale');assert.equal(f.posts(),0);
  const r=fixture(),old=await ticket(r);r.rotate();assert.equal((await r.confirm(old)).kind,'stale');assert.equal(r.posts(),0);
  const late=fixture({denyAt:4}),l=await ticket(late);assert.equal((await late.confirm(l)).kind,'unavailable');assert.equal(late.posts(),0);
});
test('strict receipt refuses absent no-store, partial, foreign ID, duplicate field or wrong exact metadata',async()=>{
  for(const opt of [{wrongReceipt:true},{wire:(kind:string,value:unknown)=>kind==='receipt'?Response.json(value,{status:201}):undefined},
    {wire:(kind:string,value:unknown)=>kind==='receipt'?Response.json(value,{status:206,headers:{'Cache-Control':'no-store'}}):undefined},
    {wire:(kind:string)=>kind==='receipt'?json({...receipt,replacement:{...target,title:'Other title'}},201):undefined},
    {wire:(kind:string)=>kind==='receipt'?new Response(JSON.stringify(receipt).replace('"originalRevision":1','"originalRevision":1,"originalRevision":1'),{status:201,headers:{'Cache-Control':'no-store','Content-Type':'application/json'}}):undefined}]){
    const f=fixture(opt),t=await ticket(f);assert.equal((await f.confirm(t)).kind,'uncertain');assert.equal(f.posts(),1);
  }
  const denied=fixture({denyAt:5}),t=await ticket(denied);assert.equal((await denied.confirm(t)).kind,'uncertain');assert.equal(denied.posts(),1);
});
test('same-session racing review may dispatch twice but native CAS mutates once; lost response does not scan or retry',{timeout:5000},async()=>{
  const race=fixture({race:true}),t=await ticket(race);
  const outcomes=await Promise.all([race.confirm(t),race.confirm(t)]);
  assert.deepEqual(outcomes.map(x=>x.kind).sort(),['recorded','stale']);assert.equal(race.posts(),2);assert.equal(race.mutations(),1);
  const lost=fixture({lost:true}),l=await ticket(lost);
  assert.equal((await lost.confirm(l)).kind,'uncertain');assert.equal(lost.posts(),1);assert.equal(lost.mutations(),1);
  assert.equal(lost.calls.at(-1),'POST '+postPath);
});
