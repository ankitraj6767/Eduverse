import assert from 'node:assert/strict';
import {existsSync,readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {dirname,resolve} from 'node:path';
import {test} from 'node:test';
import {fileURLToPath} from 'node:url';
import {compileFunction} from 'node:vm';
import {renderToStaticMarkup} from 'react-dom/server';
import ts from 'typescript';
import type {StudentEditState} from '../app/workspace/[schoolId]/students/[studentId]/actions';

const web=fileURLToPath(new URL('../',import.meta.url)),external=createRequire(import.meta.url);
const route='app/workspace/[schoolId]/students/[studentId]';
const school='31c190a2-1cd1-4d09-aadc-000000000001',id='31c190a2-1cd1-4d09-aadc-000000000002',other='31c190a2-1cd1-4d09-aadc-000000000003';
const membership='/api/v1/me/schools',recordPath='/api/v1/schools/'+school+'/students/'+id,origin='https://synthetic.example.test';
const before={id,studentNumber:'SYNTHETIC-01',displayName:'Synthetic learner',revision:4};
const after={...before,displayName:'Renamed learner',revision:5};
const cache={'Cache-Control':'no-store'},json=(body:unknown,status=200,headers:Record<string,string>={})=>Response.json(body,{status,headers:{...cache,...headers}});
const records=(body:unknown)=>json(body);
const reads=['GET '+membership,'GET '+recordPath];
const writes=[...reads,'GET '+membership,'PUT '+recordPath];
const confirmed=[...writes,'GET '+membership,'GET '+recordPath,'GET '+membership];
type Options={prior?:()=>Response;mutation?:()=>Response;readback?:()=>Response;lossAt?:number;duplicateAt?:number;
  partialAt?:number;tokenChangeAt?:number;name?:string};
type Submit=(state:StudentEditState,form:FormData)=>Promise<StudentEditState>;
function fixture({prior=()=>records(before),mutation=()=>records(after),readback=()=>records(after),lossAt=0,duplicateAt=0,
  partialAt=0,tokenChangeAt=0,name=after.displayName}:Options={}){
  const calls:string[]=[],invalidations:string[]=[],loaded=new Map<string,Record<string,unknown>>();
  let state:StudentEditState={kind:'idle'},submit:Submit|undefined,put=0,memberCalls=0,tokenCalls=0;
  const fetcher:typeof fetch=async(url,opts)=>{
    assert.ok(url instanceof URL);assert.equal(url.origin,origin);assert.equal(url.search,'');
    assert.equal(opts?.cache,'no-store');assert.equal(opts?.redirect,'error');
    assert.equal(new Headers(opts?.headers).get('authorization'),'Bearer synthetic-editor');
    calls.push(opts?.method+' '+url.pathname);
    if(url.pathname===membership){
      assert.equal(opts?.method,'GET');memberCalls++;
      const value={id:school,slug:'synthetic-school',displayName:'Synthetic School',
        permissions:memberCalls===lossAt?['students.read']:['students.read','students.update']};
      return Response.json(memberCalls===duplicateAt?[value,value]:[value],{status:memberCalls===partialAt?206:200});
    }
    assert.equal(url.pathname,recordPath);
    if(opts?.method==='GET')return put?readback():prior();
    assert.equal(opts?.method,'PUT');assert.deepEqual(JSON.parse(String(opts?.body)),{displayName:name.trim(),expectedRevision:4});
    put++;return mutation();
  };
  function load(file:string):Record<string,unknown>{
    const cached=loaded.get(file);if(cached)return cached;
    const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,target:ts.ScriptTarget.ES2022,jsx:ts.JsxEmit.ReactJSX,
        esModuleInterop:true,ignoreDeprecations:'6.0'}});
    assert.deepEqual(diagnostics,[]);
    const mod:{exports:Record<string,unknown>}={exports:{}};loaded.set(file,mod.exports);
    compileFunction(outputText,['require','module','exports','fetch','process'])((name:string)=>{
      if(name==='server-only')return {};
      if(name==='next/headers')return {headers:async()=>new Headers({origin})};
      if(name==='next/cache')return {revalidatePath:(p:string)=>invalidations.push(p)};
      if(name==='react')return {useSyncExternalStore:()=>true,useState:(initial:unknown)=>[initial,()=>{}],
        useActionState:(cb:Submit)=>{submit=cb;return [state,()=>{},false];}};
      if(!name.startsWith('.'))return external(name);
      const path=resolve(dirname(file),name);
      if(path===resolve(web,'lib/auth'))return {appOrigin:()=>origin,sessionToken:async()=>++tokenCalls===tokenChangeAt?'other-session':'synthetic-editor'};
      return load([path,path+'.ts',path+'.tsx'].find(existsSync)??path);
    },mod,mod.exports,fetcher,{env:{EDUVERSE_API_ORIGIN:origin}});
    return mod.exports;
  }
  const form=load(resolve(web,route,'form.tsx')) as typeof import('../app/workspace/[schoolId]/students/[studentId]/form.tsx');
  return {calls,invalidations,get writes(){return put;},render:()=>renderToStaticMarkup(form.StudentNameForm({schoolId:school,record:before})),
    async submit(extra=false,revision='4'){assert.ok(submit);const data=new FormData();data.set('displayName',name);data.set('expectedRevision',revision);
      if(extra)data.append('displayName','duplicate');state=await submit(state,data);return state;}};
}
test('exact student name change requires authorized prior record, one synchronous private PUT and matching authoritative readback',async()=>{
  const f=fixture();f.render();
  assert.deepEqual(await f.submit(),{kind:'success',message:'Display name saved.',saved:after});
  assert.deepEqual(f.calls,confirmed);assert.equal(f.writes,1);
  assert.deepEqual(f.invalidations,['/workspace/'+school,'/workspace/'+school+'/academics',
    '/workspace/'+school+'/attendance','/workspace/'+school+'/students/'+id]);
});
test('stale exact revision, foreign record, no grant, partial/duplicate membership and moved session make no save',async()=>{
  const stale=fixture({prior:()=>records({...before,revision:5})});stale.render();
  assert.equal((await stale.submit()).kind,'conflict');assert.deepEqual(stale.calls,reads);assert.equal(stale.writes,0);
  assert.match(stale.render(),/Reload student record/);
  await stale.submit();assert.deepEqual(stale.calls,reads);
  for(const extra of [{prior:()=>records({...before,id:other})},{lossAt:1},{lossAt:2},{duplicateAt:2},{partialAt:2},{tokenChangeAt:4},
      {prior:()=>Response.json(before)},{prior:()=>json(before,206)}]){
    const f=fixture(extra);f.render();assert.equal((await f.submit()).kind,'error');assert.equal(f.writes,0);assert.deepEqual(f.invalidations,[]);
  }
  const duplicate=fixture();duplicate.render();assert.equal((await duplicate.submit(true)).kind,'error');assert.equal(duplicate.writes,0);
  for(const raw of ['4\n','4\r','4.0','4e0','04','-0']){
    const f=fixture();f.render();assert.equal((await f.submit(false,raw)).kind,'error');assert.equal(f.writes,0);assert.deepEqual(f.calls,[]);
  }
  for(const raw of ['4.0','4e0','4.0000000000000001','9007199254740992','-0']){
    const f=fixture({prior:()=>new Response(JSON.stringify(before).replace('"revision":4','"revision":'+raw),{headers:{...cache,'Content-Type':'application/json'}})});
    f.render();assert.equal((await f.submit()).kind,'error');assert.equal(f.writes,0);
  }
});
test('unknown mutation response cannot confirm or submit again; exact number and name never altered by a mismatched reply',async()=>{
  const bad=[
    ()=>records({...after,id:other}),()=>records({...after,studentNumber:'OTHER-NUMBER'}),()=>records({...after,displayName:'Other learner'}),
    ()=>records({...after,revision:6}),()=>json(after,202),()=>json(after,206),()=>Response.json(after),
    ()=>json(after,200,{'Cache-Control':'public,no-store'}),()=>json(after,200,{'Content-Length':'1'}),
    ()=>new Response(JSON.stringify(after).replace('{','{"studentNumber":"other",'),{headers:{...cache,'Content-Type':'application/json'}}),
    ()=>json({...after,unknown:'unexpected'}),()=>{throw new TypeError('Synthetic transport lost');},
    ...['5.0','5e0','5.0000000000000001','9007199254740992'].map(raw=>()=>new Response(JSON.stringify(after).replace('"revision":5','"revision":'+raw),{headers:{...cache,'Content-Type':'application/json'}})),
  ];
  for(const mutation of bad){
    const f=fixture({mutation});f.render();const result=await f.submit();assert.equal(result.kind,'unconfirmed');
    assert.equal(f.writes,1);assert.deepEqual(f.calls,writes);assert.deepEqual(f.invalidations,[]);
    assert.match(f.render(),/Reload student record/);assert.doesNotMatch(f.render(),/Display name saved/);
    assert.equal(await f.submit(),result);assert.equal(f.writes,1);
  }
});
test('recorded 200 cannot confirm without exact fresh same number, name, revision, authorized session and complete role evidence',async()=>{
  for(const extra of [{readback:()=>records({...after,studentNumber:'changed'})},{readback:()=>records({...after,displayName:'Changed'})},
    {readback:()=>records({...after,revision:6})},{readback:()=>records({...after,id:other})},{readback:()=>json(after,206)},
    {readback:()=>Response.json(after)},{readback:()=>json(after,404)},{lossAt:3},{lossAt:4},{duplicateAt:3},{partialAt:4},{tokenChangeAt:9}]){
    const f=fixture(extra);f.render();const result=await f.submit();assert.equal(result.kind,'unconfirmed');
    assert.equal(f.writes,1);assert.deepEqual(f.invalidations,[]);await f.submit();assert.equal(f.writes,1);
  }
});
test('native CAS conflict is distinct; Java strip name and known decoded compression preserve exact proof',async()=>{
  const c=fixture({mutation:()=>json({},409)});c.render();assert.equal((await c.submit()).kind,'conflict');assert.equal(c.writes,1);
  const value='Śānti Learner',name=' \u001c\u2003'+value+'\u2003\u001f ',record={...after,displayName:value};
  const f=fixture({name,mutation:()=>json(record,200,{'Content-Encoding':'gzip','Content-Length':'20'}),readback:()=>records(record)});
  f.render();assert.equal((await f.submit()).kind,'success');assert.equal(f.writes,1);
});
