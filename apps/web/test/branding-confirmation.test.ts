import assert from 'node:assert/strict';
import {existsSync,readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {dirname,resolve} from 'node:path';
import test from 'node:test';
import {fileURLToPath} from 'node:url';
import {compileFunction} from 'node:vm';
import ts from 'typescript';
import type {SaveState} from '../app/workspace/[schoolId]/branding/actions';

const root=fileURLToPath(new URL('../',import.meta.url)),external=createRequire(import.meta.url);
const id='0e0684cd-761c-4898-8193-b02649ecf691',slug='synthetic-school',origin='http://127.0.0.1:8080';
const memberships='/api/v1/me/schools',branding='/api/v1/schools/'+id+'/branding';
const reviewed={displayName:'Synthetic school',brandColor:'#123456',timezone:'Asia/Kolkata',locale:'en-in',publicEnabled:false,expectedRevision:4};
const saved={slug,displayName:reviewed.displayName,brandColor:reviewed.brandColor,timezone:reviewed.timezone,
  locale:'en-IN',publicEnabled:reviewed.publicEnabled,brandRevision:5};
const standardCalls=['GET '+memberships,'PUT '+branding];

function fixture({result=saved,status=200,range=false,permission=true}:{result?:typeof saved;status?:number;range?:boolean;permission?:boolean}={}){
  const calls:string[]=[],refreshes:string[]=[],modules=new Map<string,Record<string,unknown>>();
  const fetchFixture:typeof fetch=async(url,options)=>{
    assert.ok(url instanceof URL);
    assert.equal(url.origin,origin);
    assert.equal(url.search,'');
    assert.equal(options?.cache,'no-store');
    assert.equal(new Headers(options?.headers).get('Authorization'),'Bearer synthetic-branding-manager');
    calls.push(options?.method+' '+url.pathname);
    if(url.pathname===memberships){
      assert.equal(options?.method,'GET');
      assert.equal(options?.body,undefined);
      return Response.json([{id,slug,displayName:saved.displayName,permissions:permission?['schools.brand.configure']:[]}]);
    }
    assert.equal(url.pathname,branding);
    assert.equal(options?.method,'PUT');
    assert.deepEqual(JSON.parse(String(options?.body)),reviewed);
    return Response.json(result,{status,headers:range?{'Content-Range':'bytes 0-99/300'}:{}});
  };
  function load(file:string):Record<string,unknown>{
    const current=modules.get(file);if(current)return current;
    const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,
      compilerOptions:{target:ts.ScriptTarget.ES2022,module:ts.ModuleKind.CommonJS,esModuleInterop:true,ignoreDeprecations:'6.0'}});
    assert.deepEqual(diagnostics,[]);
    const mod={exports:{}};modules.set(file,mod.exports);
    compileFunction(outputText,['require','module','exports','fetch','process'],{filename:file})((name:string)=>{
      if(name==='server-only')return {};
      if(name==='next/headers')return {headers:async()=>new Headers({origin})};
      if(name==='next/cache')return {revalidatePath:(path:string)=>{refreshes.push(path);}};
      if(!name.startsWith('.'))return external(name);
      const path=resolve(dirname(file),name);
      if(path===resolve(root,'lib/auth'))return {appOrigin:()=>origin,sessionToken:async()=>'synthetic-branding-manager'};
      return load([path,path+'.ts'].find(existsSync)??path);
    },mod,mod.exports,fetchFixture,{env:{EDUVERSE_API_ORIGIN:origin}});
    return mod.exports;
  }
  const save=load(resolve(root,'app/workspace/[schoolId]/branding/actions.ts')).saveBranding as
    (school:string,form:FormData)=>Promise<SaveState>;
  const form=new FormData();
  for(const [key,value] of Object.entries(reviewed))if(key!=='publicEnabled')form.set(key,String(value));
  return {calls,refreshes,save:()=>save(id,form)};
}

for(const [label,init] of [
  ['a different school slug',{result:{...saved,slug:'different-synthetic-school'}}],
  ['an old or unrelated revision',{result:{...saved,brandRevision:4}}],
  ['opposite public visibility',{result:{...saved,publicEnabled:true}}],
  ['a queued success status',{status:202}],
  ['a partial success status',{status:206}],
  ['a 200 carrying partial metadata',{range:true}],
] as const){
  test('branding must not confirm '+label,async()=>{
    const f=fixture(init);
    assert.deepEqual(await f.save(),{kind:'error',message:'We could not confirm the save. Reload the page to check the current settings.'});
    assert.deepEqual(f.calls,standardCalls);
    assert.deepEqual(f.refreshes,[]);
  });
}

test('correct whole response confirms, preserves Java canonical locale, and refreshes only the expected school',async()=>{
  const f=fixture();
  assert.deepEqual(await f.save(),{kind:'success',message:'Branding settings saved.',saved});
  assert.deepEqual(f.calls,standardCalls);
  assert.deepEqual(f.refreshes,['/workspace','/workspace/'+id,'/schools/'+slug]);
});

test('explicit revision conflict remains distinct and absent membership grant still makes no save request',async()=>{
  const stale=fixture({status:409});
  assert.equal((await stale.save()).kind,'conflict');
  assert.deepEqual(stale.calls,standardCalls);
  assert.deepEqual(stale.refreshes,[]);
  const denied=fixture({permission:false});
  assert.equal((await denied.save()).kind,'error');
  assert.deepEqual(denied.calls,standardCalls.slice(0,1));
  assert.deepEqual(denied.refreshes,[]);
});
