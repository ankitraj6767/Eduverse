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

type Actions=typeof import('../app/workspace/[schoolId]/students/[studentId]/hostel/actions.ts');
type Page=typeof import('../app/workspace/[schoolId]/students/[studentId]/hostel/allocation-check/page.tsx');
type State=Awaited<ReturnType<Actions['allocateReviewedBed']>>;
const web=fileURLToPath(new URL('../',import.meta.url)),nativeRequire=createRequire(import.meta.url);
const prefix='app/workspace/[schoolId]/students/[studentId]/hostel';
const id=(n:number)=>'a410f4f6-4d25-4811-835b-'+String(n).padStart(12,'0');
const origin='http://127.0.0.1:8080';
const school={id:id(101),displayName:'Synthetic School',slug:'synthetic-school'};
const learner={displayName:'Synthetic Learner',studentNumber:'FIX-001',revision:7};
const student={id:id(102),...learner};
const selection={buildingId:id(103),roomId:id(104),bedId:id(105)};
const bed={...selection,buildingLabel:'North Hall',roomLabel:'Room Ten',bedCode:'A-4'};
const exact={...bed,id:id(106),active:true,releasedOn:null,allocatedOn:'2026-12-02'};
const base='/workspace/'+school.id+'/students/'+student.id+'/hostel';
const api='/api/v1/schools/'+school.id+'/hostel';
const currentRoute=api+'/students/'+student.id+'/allocation';
const allocateQuery={operation:'allocate',...selection};
const releaseQuery={operation:'release',allocationId:exact.id};
const checkHref=(query:Record<string,string>)=>base+'/allocation-check?'+new URLSearchParams(query);
const boarding=['students.read','hostel.allocations.manage'];
const inventoryRoot=api+'/buildings/'+selection.buildingId;
const inventoryRoom=inventoryRoot+'/rooms/'+selection.roomId;
const inventoryBed=inventoryRoom+'/beds/'+selection.bedId;
const inventoryHref='/workspace/'+school.id+'/hostel-inventory/'+
  [selection.buildingId,selection.roomId,selection.bedId].join('/');
const attendanceHref='/workspace/'+school.id+'/hostel-attendance/'+selection.buildingId+'/'+selection.roomId+'?mode=history';
const attendanceApi=inventoryRoom+'/attendance';
const attendanceDay='2026-12-02';
const privateCurrent=(status=200,overrides:Record<string,string>={})=>Response.json(exact,{status,
  headers:{'Cache-Control':'no-store',...overrides}});
const notFound=new Error('Exact record not found'),signIn=new Error('Sign in required');
const absent=()=>new Response(null,{status:404});
const timeout=()=>{throw new DOMException('Synthetic private timeout detail','TimeoutError');};

function fixture({permissions=['students.read','hostel.allocations.manage'],signed=true,canManage=true,studentId=student.id,
  current=absent,beds=()=>Response.json([bed]),write=timeout,formState,referrerOrigin=origin,
  canReadInventory=permissions.includes('hostel.inventory.read'),bedMissing=false,
  canReadAttendance=permissions.includes('hostel.attendance.read')}:{
  permissions?:string[];signed?:boolean;canManage?:boolean;studentId?:string;current?:()=>Response;beds?:()=>Response;write?:()=>Response;
  formState?:State;referrerOrigin?:string;canReadInventory?:boolean;bedMissing?:boolean;canReadAttendance?:boolean;
}={}){
  const calls:{method:string;path:string;body:unknown}[]=[],invalidations:string[]=[];
  const modules=new Map<string,Record<string,unknown>>();
  let queuedAction:((previous:State,data:FormData)=>Promise<State>)|undefined;
  const stubFetch:typeof fetch=async(url,options)=>{
    assert(url instanceof URL);
    assert.equal(url.origin,origin);
    assert.equal(options?.cache,'no-store');
    assert.equal(options?.redirect,'error');
    assert.equal(new Headers(options?.headers).get('authorization'),'Bearer synthetic-only');
    const method=options?.method??'GET',path=url.pathname,body=options?.body?JSON.parse(String(options.body)):undefined;
    calls.push({method,path,body});
    if(method!=='GET'){
      if(method==='POST'){
        assert.equal(path,currentRoute);
        assert.deepEqual(body,selection);
      }else{
        assert.equal(method,'PUT');
        assert.equal(path,currentRoute+'/'+exact.id+'/release');
        assert.equal(body,undefined);
      }
      return write();
    }
    if(path==='/api/v1/me/schools')return Response.json([{...school,permissions}]);
    if(path===api+'/allocation-capabilities')return Response.json({canManage});
    if(path==='/api/v1/schools/'+school.id+'/students/'+student.id)return Response.json({...student,id:studentId});
    if(path===currentRoute)return current();
    if(path===currentRoute+'-options')return Response.json({eligible:true});
    if(path===api+'/available-beds'){
      assert.equal(url.searchParams.get('limit'),'21');
      return beds();
    }
    const entry={active:true,revision:0};
    if(path===api+'/inventory-capabilities')return Response.json({canRead:canReadInventory,canManage:permissions.includes('hostel.inventory.manage')});
    if(path===inventoryRoot)return Response.json({...entry,id:selection.buildingId,code:'H-1',label:'Synthetic Hall'});
    if(path===inventoryRoom)return Response.json({...entry,id:selection.roomId,buildingId:selection.buildingId,
      code:'R-1',label:'Synthetic Room',floorLabel:'First floor',capacity:3});
    if(path===inventoryBed&&!bedMissing)return Response.json({...entry,id:selection.bedId,buildingId:selection.buildingId,
      roomId:selection.roomId,code:'A-4'});
    if(path===attendanceApi+'/capabilities'){
      assert.equal(url.search,'');
      return Response.json({canRead:canReadAttendance,canManage:permissions.includes('hostel.attendance.manage'),
        schoolToday:attendanceDay,earliestDay:'2026-11-02',timezone:'Asia/Kolkata'});
    }
    if(path===attendanceApi){
      assert.deepEqual(Object.fromEntries(url.searchParams),{limit:'21',day:attendanceDay});
      return Response.json([{id:id(801),allocationId:id(802),bedCode:'HISTORICAL-A',
        attendanceDay,status:'ABSENT',recordedAt:'2026-12-02T08:00:00Z'}],{headers:{'Cache-Control':'no-store'}});
    }
    if(path.endsWith('/attendance/roster'))assert.fail('Recorded room history must not read a roster');
    if(path.startsWith(inventoryRoot+'/rooms/'))return absent();
    throw new Error('Unexpected native path '+path);
  };
  function load(file:string):Record<string,unknown>{
    const cached=modules.get(file);
    if(cached)return cached;
    const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{
      fileName:file,reportDiagnostics:true,compilerOptions:{
        module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,
        esModuleInterop:true,ignoreDeprecations:'6.0',
      },
    });
    assert.deepEqual(diagnostics,[]);
    const module={exports:{}};
    modules.set(file,module.exports);
    const importPath=(name:string):unknown=>{
      if(name==='server-only')return {};
      if(name==='./form'&&file.includes('/hostel-attendance/'))return {MarkHostelAttendanceForm:()=>assert.fail('Room history cannot render a writer')};
      if(name==='next/headers')return {headers:async()=>new Headers({origin:referrerOrigin})};
      if(name==='next/cache')return {revalidatePath:(p:string)=>invalidations.push(p)};
      if(name==='next/navigation')return {notFound:()=>{throw notFound;},redirect:()=>{throw signIn;}};
      if(name==='next/link')return ({children,href}:{children?:ReactNode;href:string})=>createElement('a',{href},children);
      if(name.endsWith('.module.css'))return {panel:'panel',form:'form'};
      if(name==='react'&&file.endsWith('/forms.tsx')&&formState)
        return {useState:()=>[true,()=>{}],useActionState:(callback:typeof queuedAction)=>{
          queuedAction=callback;
          return [formState,()=>{},false];
        }};
      if(!name.startsWith('.'))return nativeRequire(name);
      const path=resolve(dirname(file),name);
      if(path===resolve(web,'lib/auth'))return {sessionToken:async()=>signed?'synthetic-only':null,appOrigin:()=>origin};
      return load([path,path+'.ts',path+'.tsx'].find(existsSync)??path);
    };
    compileFunction(outputText,['require','module','exports','fetch','process'],{filename:file})(
      importPath,module,module.exports,stubFetch,{env:{EDUVERSE_API_ORIGIN:origin}});
    return module.exports;
  }
  async function submit(mode:'allocate'|'release',confirmed=true,after?:string){
    const action=load(resolve(web,prefix,'actions.ts')) as Actions;
    const form=new FormData();
    if(confirmed)form.set('confirmed','yes');
    return mode==='allocate'?action.allocateReviewedBed(school.id,student.id,learner,bed,after,form):
      action.releaseReviewedBed(school.id,student.id,learner,exact,form);
  }
  async function render(query:Record<string,string|string[]|undefined>=allocateQuery,ids={schoolId:school.id,studentId:student.id}){
    const page=load(resolve(web,prefix,'allocation-check/page.tsx')) as Page;
    return renderToStaticMarkup(await page.default({params:Promise.resolve(ids),searchParams:Promise.resolve(query)}));
  }
  async function renderChooser(query:Record<string,string|undefined>={}){
    const page=load(resolve(web,prefix,'page.tsx')) as typeof import('../app/workspace/[schoolId]/students/[studentId]/hostel/page.tsx');
    return renderToStaticMarkup(await page.default({params:Promise.resolve({schoolId:school.id,studentId:student.id}),searchParams:Promise.resolve(query)}));
  }
  async function renderInventory(path=[selection.buildingId,selection.roomId,selection.bedId]){
    const page=load(resolve(web,'app/workspace/[schoolId]/hostel-inventory/[[...inventoryPath]]/page.tsx')) as
      typeof import('../app/workspace/[schoolId]/hostel-inventory/[[...inventoryPath]]/page.tsx');
    return renderToStaticMarkup(await page.default({params:Promise.resolve({schoolId:school.id,inventoryPath:path}),searchParams:Promise.resolve({})}));
  }
  async function renderAttendance(href=attendanceHref){
    const url=new URL(href,origin),parts=url.pathname.split('/');
    const page=load(resolve(web,'app/workspace/[schoolId]/hostel-attendance/[buildingId]/[roomId]/page.tsx')) as
      typeof import('../app/workspace/[schoolId]/hostel-attendance/[buildingId]/[roomId]/page.tsx');
    return renderToStaticMarkup(await page.default({
      params:Promise.resolve({schoolId:parts[2],buildingId:parts[4],roomId:parts[5]}),
      searchParams:Promise.resolve(Object.fromEntries(url.searchParams)),
    }));
  }
  function form(mode:'allocate'|'release'='release'){
    const forms=load(resolve(web,prefix,'forms.tsx')) as typeof import('../app/workspace/[schoolId]/students/[studentId]/hostel/forms.tsx');
    const context={school:school.id,student:student.id,learner,url:base};
    return renderToStaticMarkup(createElement(forms.ReviewedHostelBed,mode==='allocate'?
      {...context,mode,bed}:{...context,mode,bed:exact}));
  }
  async function queued(previous:State,confirmed=true){
    assert(queuedAction,'Mount the same synthetic review before passing a queued action');
    const data=new FormData();
    if(confirmed)data.set('confirmed','yes');
    return queuedAction(previous,data);
  }
  return {calls,invalidations,submit,render,renderChooser,renderInventory,renderAttendance,form,queued,writes:()=>calls.filter(call=>call.method!=='GET')};
}

test('an uncertain allocation or release offers an exact manual check and never resends or automatically reads afterward',async()=>{
  for(const mode of ['allocate','release'] as const){
    for(const write of [timeout,()=>new Response(null,{status:409}),()=>Response.json({wrong:'synthetic body'},{status:mode==='allocate'?201:200})]){
      const f=fixture({current:mode==='allocate'?absent:()=>Response.json(exact),write});
      const result=await f.submit(mode);
      assert.equal(result.kind,'unconfirmed');
      assert.equal(result.checkHref,checkHref(mode==='allocate'?allocateQuery:releaseQuery));
      assert.equal(f.writes().length,1);
      assert.equal(f.calls.at(-1)?.method,mode==='allocate'?'POST':'PUT');
      assert.deepEqual(f.invalidations,[]);
    }
  }
});

test('the form disables all further writes until staff deliberately opens the GET-only check',()=>{
  const f=fixture({formState:{kind:'unconfirmed',checkHref:checkHref(releaseQuery),message:'The response did not confirm this change.'}});
  const html=f.form();
  assert.match(html,/<fieldset disabled=""/);
  assert.match(html,/Check the current allocation without resending/);
  assert.match(html,new RegExp(checkHref(releaseQuery).replace(/[?]/g,'\\?').replaceAll('&','&amp;')));
  assert.deepEqual(f.calls,[]);
});

test('an already-queued review cannot take another action after an unconfirmed, saved or stale state',async()=>{
  for(const mode of ['allocate','release'] as const){
    const result=()=>mode==='allocate'?Response.json(exact,{status:201}):
      Response.json({...exact,active:false,releasedOn:'2026-12-02'});
    for(const [write,kind] of [[timeout,'unconfirmed'],[result,'saved']] as const){
      const f=fixture({formState:{kind:'idle'},current:mode==='allocate'?absent:()=>Response.json(exact),write});
      f.form(mode);
      const first=await f.queued({kind:'idle'});
      assert.equal(first.kind,kind);
      assert.equal(f.writes().length,1);
      const requests=f.calls.length;
      const invalidations=f.invalidations.length;
      assert.equal(await f.queued(first),first);
      assert.equal(f.calls.length,requests,'The old queue must not even recheck authority or reactivate a review');
      assert.equal(f.invalidations.length,invalidations);
    }
    const blocked=fixture({formState:{kind:'idle'},current:()=>Response.json({...exact,id:id(107)})});
    blocked.form(mode);
    const stale=await blocked.queued({kind:'idle'});
    assert.equal(stale.kind,'stale');
    assert.equal(blocked.writes().length,0);
    const reads=blocked.calls.length;
    assert.equal(await blocked.queued(stale),stale);
    assert.equal(blocked.calls.length,reads);

    const editable=fixture({formState:{kind:'idle'},current:mode==='allocate'?absent:()=>Response.json(exact),write:result});
    editable.form(mode);
    const missing=await editable.queued({kind:'idle'},false);
    assert.equal(missing.kind,'error');
    assert.equal(editable.calls.length,0);
    assert.equal((await editable.queued(missing)).kind,'saved');
    assert.equal(editable.writes().length,1);
  }
});

test('unconfirmed input and access errors do not provide a link from the write path',async()=>{
  const unconfirmed=fixture();
  const wrongOrigin=fixture({referrerOrigin:'https://synthetic.invalid'});
  const denied=fixture({write:()=>new Response(null,{status:403})});
  for(const [f,confirmed] of [[unconfirmed,false],[wrongOrigin,true],[denied,true]] as const){
    const result=await f.submit('allocate',confirmed);
    assert.equal(result.kind,'error');
    assert.equal(result.checkHref,undefined);
  }
  assert.deepEqual(unconfirmed.writes(),[]);
  assert.deepEqual(wrongOrigin.writes(),[]);
  assert.equal(denied.writes().length,1);
});

test('confirmed or stale preconditions preserve current behavior; a replacement is never released',async()=>{
  const confirmed=fixture({write:()=>Response.json(exact,{status:201})});
  assert.equal((await confirmed.submit('allocate')).kind,'saved');
  assert.deepEqual(confirmed.invalidations,[base]);
  const released=fixture({current:()=>Response.json(exact),
    write:()=>Response.json({...exact,active:false,releasedOn:'2026-12-02'})});
  assert.equal((await released.submit('release')).kind,'saved');
  assert.deepEqual(released.invalidations,[base]);
  assert.equal(released.writes().length,1);
  const old=fixture({current:()=>Response.json({...exact,id:id(107)})});
  assert.equal((await old.submit('release')).kind,'stale');
  assert.deepEqual(old.writes(),[]);
});

test('explicit readback makes one authorized exact GET and distinguishes current match, replacement and absence without reporting history',async()=>{
  for(const c of [
    {query:allocateQuery,current:()=>Response.json(exact),message:/current allocation is to the bed you reviewed/},
    {query:releaseQuery,current:()=>Response.json(exact),message:/reviewed allocation is still active/},
    {query:releaseQuery,current:()=>Response.json({...exact,id:id(107)}),message:/A different allocation is now active/},
    {query:allocateQuery,current:()=>Response.json({...exact,roomId:id(110)}),message:/A different allocation is now active/},
    {query:releaseQuery,current:absent,message:/No current allocation was returned/},
  ]){
    const f=fixture({current:c.current});
    const html=await f.render(c.query);
    assert.match(html,c.message);
    assert.match(html,/does not establish whether your earlier request succeeded/);
    assert.doesNotMatch(html,/Release reviewed bed|Allocate reviewed bed|Available beds/);
    assert.deepEqual(f.calls.map(x=>x.path),['/api/v1/me/schools',api+'/allocation-capabilities',
      '/api/v1/schools/'+school.id+'/students/'+student.id,currentRoute]);
    assert.deepEqual(f.writes(),[]);
  }
});

test('unavailable, partial, inactive and malformed current responses never assert missing or show a returned label',async()=>{
  for(const current of [
    timeout,()=>new Response(null,{status:500}),()=>new Response(null,{status:429}),
    ()=>Response.json(exact,{status:206}),()=>Response.json(exact,{headers:{'Content-Range':'bytes 0-2/10'}}),
    ()=>Response.json({...exact,active:false,releasedOn:'2026-12-02'}),
    ()=>Response.json({...exact,extraPrivateValue:'synthetic private detail'}),
  ]){
    const f=fixture({current});
    const html=await f.render();
    assert.match(html,/Its status is unknown/);
    assert.doesNotMatch(html,/No current allocation|North Hall|Synthetic private timeout detail|extraPrivateValue/);
    assert.deepEqual(f.writes(),[]);
    assert.equal(f.calls.filter(call=>call.path===currentRoute).length,1);
  }
});

test('bad deep links and lost access never expose the readback; unauthorized current response redirects or fails closed',async()=>{
  for(const query of [{...allocateQuery,bedId:[selection.bedId,selection.bedId]},
    {...releaseQuery,bedId:selection.bedId},{...releaseQuery,allocationId:'untrusted'}]){
    const f=fixture();
    await assert.rejects(f.render(query),value=>value===notFound);
    assert.deepEqual(f.calls,[]);
  }
  for(const f of [fixture({permissions:['students.read']}),fixture({canManage:false})]){
    await assert.rejects(f.render(),value=>value===notFound);
    assert(!f.calls.some(call=>call.path===currentRoute));
  }
  const foreign=fixture();
  await assert.rejects(foreign.render(allocateQuery,{schoolId:id(144),studentId:student.id}),value=>value===notFound);
  assert.deepEqual(foreign.calls.map(call=>call.path),['/api/v1/me/schools']);
  const mismatch=fixture({studentId:id(145)});
  await assert.rejects(mismatch.render(),/Unexpected student record response/);
  assert(!mismatch.calls.some(call=>call.path===currentRoute));
  await assert.rejects(fixture({signed:false}).render(),value=>value===signIn);
  await assert.rejects(fixture({current:()=>new Response(null,{status:401})}).render(),value=>value===signIn);
  await assert.rejects(fixture({current:()=>new Response(null,{status:403})}).render(),value=>value===notFound);
});

test('incomplete available-bed page neither claims empty nor sends a reviewed allocation',async()=>{
  const after=id(100);
  const envelopes:ResponseInit[]=[{status:202},{status:206},{headers:{'Content-Range':'items 0-0/2'}},
    {headers:{'Content-Type':'text/plain'}}];
  for(const envelope of envelopes){
    const f=fixture({beds:()=>Response.json([bed],envelope)});
    const html=await f.renderChooser({after,bed:selection.bedId});
    assert.match(html,/Could not verify the available beds on this page/);
    assert.match(html,/Retry this available-bed page/);
    assert.ok(html.includes('href="'+base+'?after='+after+'"'));
    assert.doesNotMatch(html,/North Hall|No available beds|no longer shown as available|Review this exact allocation|Next page/);
    const result=await f.submit('allocate',true,after);
    assert.equal(result.kind,'stale');
    assert.equal(result.checkHref,undefined);
    assert.deepEqual(f.writes(),[]);
    assert.deepEqual(f.invalidations,[]);
  }
  const empty=fixture({beds:()=>Response.json([])});
  assert.match(await empty.renderChooser({after}),/No available beds on this page/);
  const restored=fixture({write:()=>Response.json(exact,{status:201})});
  assert.match(await restored.renderChooser({after}),/Review this bed/);
  assert.equal((await restored.submit('allocate',true,after)).kind,'saved');
  assert.equal(restored.writes().length,1);
});

test('partial exact current allocation on ordinary chooser offers only the same authorized school student and bed page retry',async()=>{
  const selected={after:id(104),bed:selection.bedId};
  let partial=()=>Response.json(exact,{status:206});
  const f=fixture({current:()=>partial()});
  const readSet=['/api/v1/me/schools',api+'/allocation-capabilities',
    '/api/v1/schools/'+school.id+'/students/'+student.id,currentRoute];
  for(const response of [
    ()=>Response.json(exact,{status:206}),
    ()=>Response.json(exact,{headers:{'Content-Range':'items 0-0/2'}}),
    ()=>Response.json(exact,{status:202}),
  ]) {
    partial=response;
    f.calls.length=0;
    const html=await f.renderChooser(selected);
    assert.match(html,/The current allocation could not be verified\. Its status is unknown/);
    assert.doesNotMatch(html,/North Hall|Room Ten|A-4|No active hostel allocation|Available beds|Review this exact allocation|Review release|Review a room transfer/);
    const href=html.match(/<a [^>]*href="([^"]+)"[^>]*>Retry this exact allocation<\/a>/)?.[1];
    assert.ok(href);
    assert.equal(href.replaceAll('&amp;','&'),base+'?'+new URLSearchParams(selected));
    assert.deepEqual(f.calls.map(({path})=>path),readSet);
    assert.deepEqual(f.writes(),[]);
  }

  partial=()=>Response.json(exact);
  f.calls.length=0;
  const restored=await f.renderChooser(selected);
  assert.match(restored,/North Hall · Room Ten · A-4/);
  assert.match(restored,/Review a room transfer|Review release/);
  assert.doesNotMatch(restored,/could not be verified|Available beds/);
  assert.deepEqual(f.calls.map(({path})=>path),[...readSet,currentRoute+'-options']);
  partial=absent;
  f.calls.length=0;
  const unassigned=await f.renderChooser(selected);
  assert.match(unassigned,/No active hostel allocation for this student/);
  assert.match(unassigned,/Available beds|Review this exact allocation/);
  assert.doesNotMatch(unassigned,/status is unknown|Review a room transfer/);
  assert.deepEqual(f.calls.map(({path})=>path),[...readSet,currentRoute+'-options',api+'/available-beds']);
  assert.deepEqual(f.writes(),[]);
});

test('ordinary current allocation never converts hard denial, transport or malformed payload into partial recovery',async()=>{
  for(const [status,error] of [[401,signIn],[403,notFound],[503,{status:503}]] as const){
    const f=fixture({current:()=>new Response(null,{status})});
    await assert.rejects(f.renderChooser(),error);
    assert.equal(f.calls.at(-1)?.path,currentRoute);
    assert.deepEqual(f.writes(),[]);
  }
  const invalid=fixture({current:()=>Response.json({id:exact.id})});
  await assert.rejects(invalid.renderChooser(),{name:'ZodError'});
  assert.equal(invalid.calls.at(-1)?.path,currentRoute);
  assert.deepEqual(invalid.writes(),[]);
});

test('assigned bed inventory starts only from a private exact current allocation and opens the exact physical record',async()=>{
  const f=fixture({permissions:[...boarding,'hostel.inventory.read'],current:()=>privateCurrent()});
  const html=await f.renderChooser();
  assert.match(html,new RegExp('href="'+inventoryHref+'"[^>]*referrerPolicy="no-referrer"'));
  assert.match(html,/View assigned bed in inventory/);
  assert(!inventoryHref.includes(student.id)&&!inventoryHref.includes(exact.id)&&!inventoryHref.includes('?'));
  assert.deepEqual(f.calls.filter(({path})=>path===currentRoute).map(({method})=>method),['GET']);
  assert(!f.calls.some(({path})=>path.startsWith(inventoryRoot)||path===api+'/inventory-capabilities'));
  const inventory=await f.renderInventory();
  assert.match(inventory,/<h2>Bed A-4<\/h2>/);
  assert.doesNotMatch(inventory,/Synthetic Learner|Release allocation|homeroom|roll call/i);
  assert.deepEqual(f.calls.filter(({path})=>path.startsWith(inventoryRoot)).map(({path})=>path),[
    inventoryRoot,inventoryRoom,inventoryBed,
  ]);
  assert(f.calls.every(({method})=>method==='GET'));
});

test('no assigned inventory handoff for manage-only, missing or incomplete current allocations',async()=>{
  for(const f of [
    fixture({permissions:[...boarding,'hostel.inventory.manage'],current:()=>privateCurrent()}),
    fixture({permissions:[...boarding,'hostel.inventory.read'],current:absent}),
    fixture({permissions:[...boarding,'hostel.inventory.read'],current:()=>privateCurrent(206)}),
    fixture({permissions:[...boarding,'hostel.inventory.read'],current:()=>privateCurrent(200,{'Content-Range':'bytes 0-30/110'})}),
    fixture({permissions:[...boarding,'hostel.inventory.read'],current:()=>privateCurrent(200,{'Cache-Control':'public'})}),
    fixture({permissions:[...boarding,'hostel.inventory.read'],current:()=>privateCurrent(200,{'Content-Type':'text/plain'})}),
  ]){
    assert.doesNotMatch(await f.renderChooser(),/View assigned bed in inventory/);
    assert(!f.calls.some(({path})=>path.startsWith(inventoryRoot)||path===api+'/inventory-capabilities'));
    assert(f.calls.every(({method})=>method==='GET'));
  }
});

test('assigned bed destination independently denies changed roles, forged ancestry and retired or missing beds',async()=>{
  const source=fixture({permissions:[...boarding,'hostel.inventory.read'],current:()=>privateCurrent()});
  assert.match(await source.renderChooser(),/View assigned bed in inventory/);
  const changed=fixture({permissions:[...boarding,'hostel.inventory.manage']});
  await assert.rejects(changed.renderInventory(),error=>error===notFound);
  assert(!changed.calls.some(({path})=>path.startsWith(inventoryRoot)));
  const revoked=fixture({permissions:[...boarding,'hostel.inventory.read'],canReadInventory:false});
  await assert.rejects(revoked.renderInventory(),error=>error===notFound);
  assert(!revoked.calls.some(({path})=>path.startsWith(inventoryRoot)));
  for(const options of [{bedMissing:true},{bedMissing:false}] as const){
    const f=fixture({permissions:[...boarding,'hostel.inventory.read'],...options});
    await assert.rejects(f.renderInventory(options.bedMissing?undefined:[selection.buildingId,id(999),selection.bedId]),
      error=>error===notFound);
    assert(f.calls.every(({method})=>method==='GET'));
  }
});

test('verified active allocation links to exact room recorded marks with independent attendance READ and no prefetch',async()=>{
  const f=fixture({permissions:[...boarding,'hostel.attendance.read'],current:()=>privateCurrent()});
  const html=await f.renderChooser();
  const href=/<a [^>]*href="([^"]+)"[^>]*referrerPolicy="no-referrer"[^>]*>Open recorded attendance for this room<[/]a>/.exec(html)?.[1];
  assert.equal(href,attendanceHref);
  assert(!href?.includes(student.id)&&!href?.includes(exact.id)&&!href?.includes(exact.bedId));
  assert.doesNotMatch(html,/View assigned bed in inventory|HISTORICAL-A/);
  assert(!f.calls.some(({path})=>path.includes('/attendance')));
  const initial=f.calls.length;
  const history=await f.renderAttendance(href);
  assert.match(history,/Recorded marks for a school date|HISTORICAL-A/);
  assert.match(history,/Bed HISTORICAL-A/);
  assert.doesNotMatch(history,/Synthetic Learner|Current roll call by bed|Record a known allocation/);
  assert.deepEqual(f.calls.slice(initial).map(({path})=>path),['/api/v1/me/schools',attendanceApi+'/capabilities',attendanceApi]);
  assert.deepEqual(f.writes(),[]);
});

test('room history handoff withholds missing, partial, non-private or unauthorized allocation basis',async()=>{
  for(const current of [absent,()=>privateCurrent(206),
    ()=>privateCurrent(200,{'Content-Range':'bytes 0-30/110'}),
    ()=>privateCurrent(200,{'Cache-Control':'public'}),
    ()=>privateCurrent(200,{'Content-Type':'text/plain'})]){
    const f=fixture({permissions:[...boarding,'hostel.attendance.read'],current});
    assert.doesNotMatch(await f.renderChooser(),/Open recorded attendance for this room|\/hostel-attendance\//);
    assert(!f.calls.some(({path})=>path.includes('/attendance')));
    assert.deepEqual(f.writes(),[]);
  }
  const writer=fixture({permissions:[...boarding,'hostel.attendance.manage'],current:()=>privateCurrent()});
  assert.doesNotMatch(await writer.renderChooser(),/Open recorded attendance for this room/);
  await assert.rejects(writer.renderAttendance(),error=>error===notFound);
  assert(!writer.calls.some(({path})=>path===attendanceApi));
  const revoked=fixture({permissions:[...boarding,'hostel.attendance.read','hostel.attendance.manage'],canReadAttendance:false});
  await assert.rejects(revoked.renderAttendance(),error=>error===notFound);
  assert(!revoked.calls.some(({path})=>path===attendanceApi));
  const wrongRoom=fixture({permissions:[...boarding,'hostel.attendance.read']});
  await assert.rejects(wrongRoom.renderAttendance(attendanceHref.replace(selection.roomId,id(999))),error=>error===notFound);
  assert(!wrongRoom.calls.some(({path})=>path===attendanceApi));
  const wrongSchool=fixture({permissions:[...boarding,'hostel.attendance.read']});
  await assert.rejects(wrongSchool.renderAttendance(attendanceHref.replace(school.id,id(998))),error=>error===notFound);
  assert.deepEqual(wrongSchool.calls.map(({path})=>path),['/api/v1/me/schools']);
  assert.deepEqual([...writer.writes(),...revoked.writes(),...wrongRoom.writes(),...wrongSchool.writes()],[]);
});
