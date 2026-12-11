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
const current={...saved,brandRevision:reviewed.expectedRevision};
const readCalls=['GET '+memberships,'GET '+branding];
const standardCalls=[...readCalls,'PUT '+branding];

function fixture({result=saved,stored=current,status=200,range=false,readStatus=200,readRange=false,permission=true,race=false,displayName=reviewed.displayName}:
  {result?:typeof saved;stored?:typeof saved;status?:number;range?:boolean;readStatus?:number;readRange?:boolean;permission?:boolean;race?:boolean;displayName?:string}={}){
  const calls:string[]=[],refreshes:string[]=[],modules=new Map<string,Record<string,unknown>>();
  let release!:()=>void;
  const queued=new Promise<void>(resolve=>{release=resolve;});
  let currentRevision=stored.brandRevision,persisted=0,contenders=0;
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
    if(options?.method==='GET'){
      assert.equal(options?.body,undefined);
      const snapshot=race&&persisted?{...result,brandRevision:currentRevision}:stored;
      return Response.json(snapshot,{status:readStatus,headers:readRange?{'Content-Range':'bytes 0-99/300'}:{}});
    }
    assert.equal(options?.method,'PUT');
    assert.deepEqual(JSON.parse(String(options?.body)),{...reviewed,displayName:displayName.trim()});
    if(race){
      contenders++;
      if(contenders===2)release();
      await queued;
      if(currentRevision!==reviewed.expectedRevision)return Response.json({},{status:409});
      currentRevision++;
      persisted++;
    }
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
  return {calls,refreshes,persisted:()=>persisted,save:(confirmations:string[]=[])=>{
    const form=new FormData();
    for(const [key,value] of Object.entries(reviewed))if(key!=='publicEnabled')form.set(key,key==='displayName'?displayName:String(value));
    for(const confirmation of confirmations)form.append('schoolTimezoneReview',confirmation);
    return save(id,form);
  }};
}

for(const [label,init] of [
  ['a different school slug',{result:{...saved,slug:'different-synthetic-school'}}],
  ['an old or unrelated revision',{result:{...saved,brandRevision:4}}],
  ['opposite public visibility',{result:{...saved,publicEnabled:true}}],
  ['a different saved school timezone',{result:{...saved,timezone:'Europe/London'}}],
  ['a different saved school name',{result:{...saved,displayName:'Old synthetic name'}}],
  ['a different saved school color',{result:{...saved,brandColor:'#654321'}}],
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

test('an exact persisted name still confirms through the native strip and response parser',async()=>{
  const name='Śānti Vidyālaya';
  const f=fixture({displayName:' \u001c\u2003'+name+'\u2003\u001f ',result:{...saved,displayName:name}});
  assert.equal((await f.save()).kind,'success');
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

test('changing the institutional timezone requires specific fresh confirmation; native stored name confirms',async()=>{
  const prior={...current,timezone:'Europe/London'};
  const exact=JSON.stringify([id,current.brandRevision,prior.timezone,reviewed.timezone]);
  for(const receipt of [[],[exact,exact],
    [JSON.stringify(['059ac0fa-22a2-4c47-841a-f1993f35aa29',current.brandRevision,prior.timezone,reviewed.timezone])],
    [JSON.stringify([id,current.brandRevision,'UTC',reviewed.timezone])],
    [JSON.stringify([id,current.brandRevision,prior.timezone,'Asia/Tokyo'])],
    [JSON.stringify([id,current.brandRevision-1,prior.timezone,reviewed.timezone])]]){
    const f=fixture({stored:prior});
    assert.deepEqual(await f.save(receipt),{kind:'error',message:'Review and confirm the exact school timezone change before saving.'});
    assert.deepEqual(f.calls,readCalls);
    assert.deepEqual(f.refreshes,[]);
  }
  const f=fixture({stored:prior});
  assert.deepEqual(await f.save([exact]),{kind:'success',message:'Branding settings saved.',saved});
  assert.deepEqual(f.calls,standardCalls);
  const unchanged=fixture();
  assert.equal((await unchanged.save([exact])).kind,'error');
  assert.deepEqual(unchanged.calls,readCalls);
  assert.deepEqual(unchanged.refreshes,[]);
});

test('stale, denied, wrong-school or incomplete current setup evidence never enters a branding write',async()=>{
  const exact=JSON.stringify([id,current.brandRevision,'Europe/London',reviewed.timezone]);
  const obsolete=fixture({stored:{...current,brandRevision:current.brandRevision+1,timezone:'Europe/London'}});
  assert.equal((await obsolete.save([exact])).kind,'conflict');
  assert.deepEqual(obsolete.calls,readCalls);
  assert.deepEqual(obsolete.refreshes,[]);
  for(const init of [
    {readStatus:403},{readStatus:404},{readStatus:503},{readStatus:206},{readRange:true},
    {stored:{...current,slug:'unrelated-school'}},
  ]){
    const f=fixture(init);
    assert.equal((await f.save([exact])).kind,'error');
    assert.deepEqual(f.calls,readCalls);
    assert.deepEqual(f.refreshes,[]);
  }
});

test('two exact previews racing across tabs can commit only once, and a later old review does not reach PUT',{timeout:5000},async()=>{
  const prior={...current,timezone:'Europe/London'};
  const exact=JSON.stringify([id,current.brandRevision,prior.timezone,reviewed.timezone]);
  const f=fixture({stored:prior,race:true});
  const results=await Promise.all([f.save([exact]),f.save([exact])]);
  assert.deepEqual(results.map(result=>result.kind).sort(),['conflict','success']);
  assert.equal(f.persisted(),1);
  assert.equal(f.calls.filter(path=>path==='PUT '+branding).length,2);
  assert.deepEqual(f.refreshes,['/workspace','/workspace/'+id,'/schools/'+slug]);
  assert.equal((await f.save([exact])).kind,'conflict');
  assert.equal(f.calls.filter(path=>path==='PUT '+branding).length,2);
  assert.equal(f.persisted(),1);
});
