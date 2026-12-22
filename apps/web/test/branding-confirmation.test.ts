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
const writeCalls=[...readCalls,'GET '+memberships,'PUT '+branding];
const standardCalls=[...writeCalls,'GET '+memberships,'GET '+branding,'GET '+memberships];
const unconfirmed={kind:'unconfirmed',message:'We could not confirm the save. Reload the page to check the current settings.'};

function fixture({result=saved,stored=current,status=200,range=false,readStatus=200,readRange=false,permission=true,race=false,displayName=reviewed.displayName,
  locale=reviewed.locale,readback,readbackStatus=200,readbackRange=false,lost=false,roleLossAt=0,duplicateAt=0,partialAt=0,tokenChangeAt=0,wireWrite,wireRead}:
  {result?:typeof saved;stored?:typeof saved;status?:number;range?:boolean;readStatus?:number;readRange?:boolean;permission?:boolean;race?:boolean;displayName?:string;locale?:string;readback?:typeof saved;readbackStatus?:number;readbackRange?:boolean;
   lost?:boolean;roleLossAt?:number;duplicateAt?:number;partialAt?:number;tokenChangeAt?:number;wireWrite?:()=>Response;wireRead?:(body:typeof saved,after:boolean)=>Response}={}){
  const calls:string[]=[],refreshes:string[]=[],modules=new Map<string,Record<string,unknown>>();
  let release!:()=>void;
  const queued=new Promise<void>(resolve=>{release=resolve;});
  let currentRevision=stored.brandRevision,persisted=0,contenders=0,membershipReads=0,sessionChecks=0;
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
      membershipReads++;
      const row={id,slug,displayName:saved.displayName,permissions:permission&&membershipReads!==roleLossAt?['schools.brand.configure']:[]};
      return Response.json(membershipReads===duplicateAt?[row,row]:[row],{status:membershipReads===partialAt?206:200});
    }
    assert.equal(url.pathname,branding);
    if(options?.method==='GET'){
      assert.equal(options?.body,undefined);
      const snapshot=persisted?(readback??result):stored;
      if(wireRead)return wireRead(snapshot,persisted>0);
      return Response.json(snapshot,{status:persisted?readbackStatus:readStatus,
        headers:(persisted?readbackRange:readRange)?{'Content-Range':'bytes 0-99/300'}:{}});
    }
    assert.equal(options?.method,'PUT');
    assert.deepEqual(JSON.parse(String(options?.body)),{...reviewed,displayName:displayName.trim(),locale});
    if(race){
      contenders++;
      if(contenders===2)release();
      await queued;
      if(currentRevision!==reviewed.expectedRevision)return Response.json({},{status:409});
      currentRevision++;
    }
    if(status===200){persisted++;if(!race)currentRevision++;}
    if(lost)throw new TypeError('Synthetic response lost after dispatch');
    return wireWrite?wireWrite():Response.json(result,{status,headers:range?{'Content-Range':'bytes 0-99/300'}:{}});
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
      if(path===resolve(root,'lib/auth'))return {appOrigin:()=>origin,sessionToken:async()=>++sessionChecks===tokenChangeAt?'other-session':'synthetic-branding-manager'};
      return load([path,path+'.ts'].find(existsSync)??path);
    },mod,mod.exports,fetchFixture,{env:{EDUVERSE_API_ORIGIN:origin}});
    return mod.exports;
  }
  const save=load(resolve(root,'app/workspace/[schoolId]/branding/actions.ts')).saveBranding as
    (school:string,form:FormData)=>Promise<SaveState>;
  return {calls,refreshes,persisted:()=>persisted,save:(confirmations:string[]=[])=>{
    const form=new FormData();
    for(const [key,value] of Object.entries(reviewed))if(key!=='publicEnabled')form.set(key,key==='displayName'?displayName:key==='locale'?locale:String(value));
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
  ['an unrelated saved locale',{result:{...saved,locale:'hi-IN'}}],
  ['a queued success status',{status:202}],
  ['a partial success status',{status:206}],
  ['a 200 carrying partial metadata',{range:true}],
] as const){
  test('branding must not confirm '+label,async()=>{
    const f=fixture(init);
    assert.deepEqual(await f.save(),unconfirmed);
    assert.deepEqual(f.calls,writeCalls);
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
  assert.deepEqual(stale.calls,writeCalls);
  assert.deepEqual(stale.refreshes,[]);
  const denied=fixture({permission:false});
  assert.equal((await denied.save()).kind,'error');
  assert.deepEqual(denied.calls,readCalls.slice(0,1));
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

test('only canonical ASCII case normalization of the requested tag is confirmed; other alias remains unknown',async()=>{
  const f=fixture({locale:'iw-IL',result:{...saved,locale:'he-IL'}});
  assert.deepEqual(await f.save(),unconfirmed);assert.equal(f.persisted(),1);
  assert.deepEqual(f.calls,writeCalls);assert.deepEqual(f.refreshes,[]);
});
test('200 cannot confirm when a fresh exact current record is absent, partial, newer, or disagrees with any field',async()=>{
  for(const extra of [
    {readback:{...saved,brandRevision:6}},{readback:{...saved,slug:'foreign'}},
    {readback:{...saved,displayName:'Different'}},{readback:{...saved,brandColor:'#654321'}},
    {readback:{...saved,timezone:'Europe/London'}},{readback:{...saved,locale:'hi-IN'}},
    {readback:{...saved,publicEnabled:true}},{readbackStatus:206},{readbackRange:true},{readbackStatus:403},{readbackStatus:503}
  ]){
    const f=fixture(extra);assert.deepEqual(await f.save(),unconfirmed);assert.equal(f.persisted(),1);
    assert.equal(f.calls.filter(call=>call==='PUT '+branding).length,1);assert.deepEqual(f.refreshes,[]);
  }
});
test('loss of exact current membership or complete role evidence before dispatch never writes',async()=>{
  for(const extra of [{roleLossAt:2},{duplicateAt:2},{partialAt:2},{tokenChangeAt:4}]){
    const f=fixture(extra);assert.equal((await f.save()).kind,'error');assert.equal(f.persisted(),0);
    assert.equal(f.calls.filter(call=>call==='PUT '+branding).length,0);assert.deepEqual(f.refreshes,[]);
  }
});
test('role loss, incomplete or duplicated membership and changed token after dispatch cannot confirm or retry',async()=>{
  for(const extra of [{roleLossAt:3},{roleLossAt:4},{duplicateAt:3},{partialAt:4},{tokenChangeAt:6},{tokenChangeAt:9}]){
    const f=fixture(extra);assert.deepEqual(await f.save(),unconfirmed);assert.equal(f.persisted(),1);
    assert.equal(f.calls.filter(call=>call==='PUT '+branding).length,1);assert.deepEqual(f.refreshes,[]);
  }
});
test('lost write response does not issue a second write or claim success from a guessed receipt',async()=>{
  const f=fixture({lost:true});assert.deepEqual(await f.save(),unconfirmed);assert.equal(f.persisted(),1);
  assert.deepEqual(f.calls,writeCalls);assert.deepEqual(f.refreshes,[]);
});

test('strict exact branding wire rejects repeated keys, contradictory cache, unsupported encoding and bad length before or after one save',async()=>{
  const bad:[string,()=>Response][]=[
    ['duplicate',()=>new Response(JSON.stringify(saved).replace('{','{"locale":"hi-IN",'),{headers:{'Content-Type':'application/json'}})],
    ['escaped duplicate',()=>new Response(JSON.stringify(saved).replace('{','{"\\u006cocale":"hi-IN",'),{headers:{'Content-Type':'application/json'}})],
    ['extra',()=>Response.json({...saved,unknown:'unexpected'})],
    ['cache',()=>Response.json(saved,{headers:{'Cache-Control':'public,no-store'}})],
    ['duplicate cache',()=>Response.json(saved,{headers:{'Cache-Control':'no-store,no-store'}})],
    ['age',()=>Response.json(saved,{headers:{'Age':'1'}})],
    ['encoding',()=>Response.json(saved,{headers:{'Content-Encoding':'unknown'}})],
    ['identity length',()=>Response.json(saved,{headers:{'Content-Length':'1'}})],
    ['mime',()=>new Response(JSON.stringify(saved),{headers:{'Content-Type':'text/plain'}})],
    ['oversize',()=>new Response('x'.repeat(16385),{headers:{'Content-Type':'application/json'}})],
  ];
  for(const [label,wire] of bad){
    const before=fixture({wireRead:()=>wire()});assert.equal((await before.save()).kind,'error',label);
    assert.equal(before.calls.filter(c=>c==='PUT '+branding).length,0);assert.deepEqual(before.refreshes,[]);
    const put=fixture({wireWrite:wire});assert.deepEqual(await put.save(),unconfirmed,label);
    assert.equal(put.calls.filter(c=>c==='PUT '+branding).length,1);assert.deepEqual(put.refreshes,[]);
    const after=fixture({wireRead:(value,done)=>done?wire():Response.json(value)});assert.deepEqual(await after.save(),unconfirmed,label);
    assert.equal(after.calls.filter(c=>c==='PUT '+branding).length,1);assert.deepEqual(after.refreshes,[]);
  }
});
test('known transparently decoded compression preserves exact branding confirmation without equating encoded and decoded lengths',async()=>{
  const header={'Cache-Control':'private, no-store','Content-Encoding':'gzip','Content-Length':'20'};
  const f=fixture({wireWrite:()=>Response.json(saved,{headers:header}),wireRead:value=>Response.json(value,{headers:header})});
  assert.deepEqual(await f.save(),{kind:'success',message:'Branding settings saved.',saved});
  assert.equal(f.persisted(),1);assert.deepEqual(f.calls,standardCalls);
});
