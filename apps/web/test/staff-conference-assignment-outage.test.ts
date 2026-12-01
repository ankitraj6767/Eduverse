import assert from 'node:assert/strict';
import test from 'node:test';
import {existsSync,readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {dirname,resolve} from 'node:path';
import {fileURLToPath} from 'node:url';
import {compileFunction} from 'node:vm';
import {createElement,type ReactNode} from 'react';
import {renderToStaticMarkup} from 'react-dom/server';
import ts from 'typescript';

const web=fileURLToPath(new URL('../',import.meta.url)),external=createRequire(import.meta.url);
const origin='http://127.0.0.1:8080',token='synthetic-conference-session';
const school='e2b560e9-d725-4763-a365-000000000001',year='e2b560e9-d725-4763-a365-000000000002';
const cls='e2b560e9-d725-4763-a365-000000000003',other='e2b560e9-d725-4763-a365-000000000004';
const slotId='e2b560e9-d725-4763-a365-000000000005';
const window={startsOn:'2098-07-01',endsOn:'2099-06-30'};
const slot={id:slotId,label:'Synthetic reserved slot',facilitatorLabel:'Synthetic facilitator',timezone:'UTC',
  startsAt:'2098-11-26T03:30:00Z',endsAt:'2098-11-26T04:00:00Z',state:'OPEN',revision:4,reserved:true};
const scope={school,year,cls};
const membership='/api/v1/me/schools',base='/api/v1/schools/'+school,capability=base+'/conference-capabilities';
const assigned=base+'/my-classes',years=base+'/academic-years',classes=years+'/'+year+'/classes';
const slots=classes+'/'+cls+'/conference-slots',release=slots+'/'+slotId+'/release-reservation';
const exactReads=[membership,capability,assigned,years,classes,slots+'?limit=21'].map(path=>'GET '+path);
const denied=new Error('synthetic page not found'),signIn=new Error('synthetic sign-in');

function fixture({assignment=503,manage=true,catalogue=true,broad=manage,listed=true,member=true,slotStatus=200,current=slot}:{
  assignment?:number|Error|unknown[];manage?:boolean;catalogue?:boolean;broad?:boolean;listed?:boolean;member?:boolean;
  slotStatus?:number;current?:typeof slot;
}={}){
  const calls:string[]=[],invalidations:string[]=[];
  const cache=new Map<string,Record<string,unknown>>();
  const fetchFixture:typeof fetch=async(url,options)=>{
    assert.ok(url instanceof URL);
    assert.equal(url.origin,origin);
    assert.equal(options?.cache,'no-store');
    assert.equal(new Headers(options?.headers).get('Authorization'),'Bearer '+token);
    calls.push(options?.method+' '+url.pathname+url.search);
    if(url.pathname===release){
      assert.equal(options?.method,'PUT');
      assert.deepEqual(JSON.parse(String(options.body)),{expectedRevision:4});
      return Response.json({...slot,reserved:false,revision:5});
    }
    assert.equal(options?.method,'GET');
    assert.equal(options.body,undefined);
    if(url.pathname===membership)return Response.json(member?[{id:school,slug:'synthetic-school',displayName:'Synthetic School',
      permissions:[manage?'conferences.slots.manage':'conferences.slots.assigned',...(catalogue?['academics.read']:[])]}]:[]);
    if(url.pathname===capability)return Response.json({canPlanForOthers:broad,timezone:'UTC'});
    if(url.pathname===assigned){
      if(assignment instanceof Error)throw assignment;
      return Array.isArray(assignment)?Response.json(assignment):new Response(null,{status:assignment});
    }
    if(url.pathname===years)return Response.json([{id:year,label:'Synthetic year',...window}]);
    if(url.pathname===classes)return Response.json(listed?[{id:cls,yearId:year,label:'Configured class',section:'A'}]:[]);
    assert.equal(url.pathname,slots);
    assert.equal(url.search,'?limit=21');
    return slotStatus===200?Response.json([current]):new Response(null,{status:slotStatus});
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
      if(name==='server-only'||name.endsWith('.module.css'))return {};
      if(name==='next/navigation')return {notFound:()=>{throw denied;},redirect:()=>{throw signIn;}};
      if(name==='next/link')return ({children,href}:{children?:ReactNode;href:string})=>createElement('a',{href},children);
      if(name==='next/headers')return {headers:async()=>new Headers({origin})};
      if(name==='next/cache')return {revalidatePath:(path:string)=>invalidations.push(path)};
      if(!name.startsWith('.'))return external(name);
      const path=resolve(dirname(file),name);
      if(path===resolve(web,'lib/auth'))return {sessionToken:async()=>token,appOrigin:()=>origin};
      return load([path,path+'.ts',path+'.tsx'].find(existsSync)??path);
    };
    compileFunction(outputText,['require','module','exports','fetch','process'],{filename:file})(
      importPath,module,module.exports,fetchFixture,{env:{EDUVERSE_API_ORIGIN:origin}});
    return module.exports;
  }
  const directory=resolve(web,'app/workspace/[schoolId]/conference-slots');
  const {default:Page}=load(resolve(directory,'page.tsx')) as {
    default:(props:{params:Promise<{schoolId:string}>;searchParams:Promise<Record<string,string>>})=>Promise<ReactNode>;
  };
  const {changeReviewedConference,planReviewedConference}=load(resolve(directory,'actions.ts')) as {
    changeReviewedConference:(scope:unknown,operation:string,slot:unknown,after:undefined,form:FormData)=>Promise<unknown>;
    planReviewedConference:(scope:unknown,zone:string,form:FormData)=>Promise<unknown>;
  };
  function confirmed(){
    const form=new FormData();
    form.set('confirmed','yes');
    return form;
  }
  return {calls,invalidations,render:(query:Record<string,string>={year,class:cls})=>
    Page({params:Promise.resolve({schoolId:school}),searchParams:Promise.resolve(query)}).then(renderToStaticMarkup),
    release:()=>changeReviewedConference(scope,'release-reservation',slot,undefined,confirmed()),
    plan:()=>{const form=confirmed();for(const [name,value] of Object.entries({label:'Synthetic slot',facilitatorLabel:'Synthetic facilitator',
      day:'2098-11-26',start:'11:00',end:'11:30',startOffset:'+00:00',endOffset:''}))form.set(name,value);
      return planReviewedConference(scope,'UTC',form);}};
}

test('conference managers can select and read an exact class when only own assignments are temporarily unavailable',async()=>{
  for(const assignment of [502,503,504,new DOMException('Synthetic deadline','TimeoutError')]){
    const picker=fixture({assignment});
    assert.match(await picker.render({year}),/Open conference slots for Configured class/);
    assert.deepEqual(picker.calls,exactReads.slice(0,-1));
    const f=fixture({assignment});
    const html=await f.render();
    assert.match(html,/Synthetic reserved slot/);
    assert.match(html,/Review reservation release/);
    assert.match(html,/Could not check your own class assignment/);
    assert.doesNotMatch(html,/Plan a slot for yourself|Planning a slot here requires your own exact class assignment/);
    assert.deepEqual(f.calls,exactReads);
  }
});

test('temporary own-assignment outage does not prevent an exact manager release, or permit planning or stale changes',async()=>{
  const manager=fixture();
  assert.deepEqual(await manager.release(),{kind:'saved',message:'The exact reservation was released. The slot may be booked again. No notification was sent.'});
  assert.deepEqual(manager.calls,[...exactReads,'PUT '+release]);
  assert.deepEqual(manager.invalidations,['/workspace/'+school+'/conference-slots']);
  const stale=fixture({current:{...slot,revision:5}});
  assert.match(String((await stale.release() as {message:string}).message),/slot or reservation changed/);
  assert.deepEqual(stale.calls,exactReads);
  const selfPlan=fixture();
  assert.deepEqual(await selfPlan.plan(),{kind:'error',message:'This exact class conference action is unavailable.'});
  assert.deepEqual(selfPlan.calls,exactReads.slice(0,-1));
});

test('only independently authorized managers continue; exact class, current scope and definitive errors still bind',async()=>{
  for(const settings of [{manage:false},{catalogue:false}]){
    const f=fixture(settings);
    await assert.rejects(f.render(),{status:503});
    assert.deepEqual(f.calls,exactReads.slice(0,3));
  }
  const nongranted=fixture({broad:false});
  await assert.rejects(nongranted.render(),denied);
  assert.deepEqual(nongranted.calls,exactReads.slice(0,2));
  const foreign=fixture({member:false});
  await assert.rejects(foreign.render(),denied);
  assert.deepEqual(foreign.calls,exactReads.slice(0,1));
  for(const assignment of [401,403,404]){
    const f=fixture({assignment});
    await assert.rejects(f.render(),assignment===401?signIn:denied);
    assert.deepEqual(f.calls,exactReads.slice(0,3));
  }
  const malformed=fixture({assignment:[{classId:cls}]});
  await assert.rejects(malformed.render(),{name:'ZodError'});
  assert.deepEqual(malformed.calls,exactReads.slice(0,3));
  const notCatalogue=fixture({listed:false});
  await assert.rejects(notCatalogue.release(),denied);
  assert.deepEqual(notCatalogue.calls,exactReads.slice(0,-1));
  const sibling=fixture();
  await assert.rejects(sibling.render({year,class:other}),denied);
  assert.deepEqual(sibling.calls,exactReads.slice(0,-1));
  const deniedSlots=fixture({slotStatus:403});
  await assert.rejects(deniedSlots.render(),denied);
  assert.deepEqual(deniedSlots.calls,exactReads);
});

test('a verified own assignment still enables planning and a valid empty assignment retains the existing explanation',async()=>{
  const own=[{yearId:year,yearLabel:'Synthetic year',...window,classId:cls,label:'Configured class',section:'A',
    attendanceAvailable:false,canMarkAttendance:false}];
  const allowed=fixture({assignment:own});
  assert.match(await allowed.render(),/Plan a slot for yourself/);
  assert.deepEqual(allowed.calls,exactReads);
  const absent=fixture({assignment:[]});
  const html=await absent.render();
  assert.match(html,/Planning a slot here requires your own exact class assignment/);
  assert.doesNotMatch(html,/Could not check your own class assignment|Plan a slot for yourself/);
  assert.deepEqual(absent.calls,exactReads);
});
