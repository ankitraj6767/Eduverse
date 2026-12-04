import assert from 'node:assert/strict';
import {existsSync,readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {dirname,resolve} from 'node:path';
import {test} from 'node:test';
import {fileURLToPath} from 'node:url';
import {compileFunction} from 'node:vm';
import {renderToStaticMarkup} from 'react-dom/server';
import ts from 'typescript';
import type {HelpdeskSave} from '../app/workspace/[schoolId]/helpdesk/actions.ts';

const web=fileURLToPath(new URL('../',import.meta.url)),external=createRequire(import.meta.url);
const schoolId='e278c001-0000-4000-8000-000000000001',ticketId='e278c001-0000-4000-8000-000000000002';
const origin='http://127.0.0.1:8080',membership='/api/v1/me/schools';
const api='/api/v1/schools/'+schoolId+'/helpdesk',ticket=api+'/queue/'+ticketId;
const notFound=new Error('Synthetic reauthorization refusal');
type Reducer=(previous:HelpdeskSave,fields:FormData)=>Promise<HelpdeskSave>;
type Operation='claim'|'resolution';

function selected(operation:Operation){
  const form=new FormData();
  form.set('confirmed','yes');form.set('ticketId',ticketId);form.set('operation',operation);
  form.set('expectedRevision',operation==='claim'?'0':'1');
  if(operation==='resolution')form.set('resolution','Reviewed synthetic resolution');
  return form;
}

function fixture({action='claim',guided=false,status=200,ranged=false,uncertain=false,browserLoss,lookup,preflight}:{
  action?:Operation;guided?:boolean;status?:number;ranged?:boolean;uncertain?:boolean;browserLoss?:'fetch'|'timeout'|'abort';lookup?:()=>Response;preflight?:()=>Response;
}={}){
  const permissions=guided?['helpdesk.queue.read','helpdesk.queue.manage']:['helpdesk.queue.manage'];
  let permitted=true,readable=true,seen=0,session='synthetic-ticket-actor';
  const signingKey=new Uint8Array(32).fill(35);
  let state:HelpdeskSave={kind:'idle'},reduce:Reducer|undefined;
  const events:{method:string;path:string;body?:unknown}[]=[],paths:string[]=[];
  const modules=new Map<string,Record<string,unknown>>();
  const transport:typeof fetch=async(url,options)=>{
    assert.ok(url instanceof URL);assert.equal(url.origin,origin);assert.equal(url.search,'');
    assert.equal(options?.cache,'no-store');assert.equal(options?.redirect,'error');
    assert.equal(new Headers(options?.headers).get('Authorization'),'Bearer '+session);
    const method=options?.method??'GET',body=typeof options?.body==='string'?JSON.parse(options.body) as unknown:undefined;
    events.push({method,path:url.pathname,body});
    if(url.pathname===membership)return Response.json([{id:schoolId,slug:'synthetic-school',displayName:'Synthetic school',permissions}]);
    if(url.pathname===api+'/capabilities')return Response.json({canRead:guided&&readable,canManage:permitted,canConfigure:false});
    if(url.pathname===ticket){
      assert.ok(guided);assert.equal(method,'GET');
      if(seen&&lookup)return lookup();
      if(!seen&&preflight)return preflight();
      return Response.json({id:ticketId,categoryId:schoolId,categoryLabel:'Category',title:'Synthetic ticket',body:'Synthetic body',
        state:seen||action==='resolution'?'IN_PROGRESS':'OPEN',revision:seen||action==='resolution'?1:0,
        assignedToMe:Boolean(seen)||action==='resolution',resolution:null,createdAt:'2026-11-29T04:30:00Z',closedAt:null},
        {headers:{'Cache-Control':'no-store'}});
    }
    assert.equal(url.pathname,ticket+'/'+action);assert.equal(method,'PUT');
    if(++seen>1)return new Response(null,{status:409});
    const receipt={id:ticketId,state:action==='claim'?'IN_PROGRESS':'RESOLVED',revision:action==='claim'?1:2,assignedToMe:true};
    return uncertain?Promise.reject(new DOMException('Synthetic uncertain write','TimeoutError')):
      Response.json(receipt,{status,headers:ranged?{'Content-Range':'bytes 0-128/256'}:{}});
  };
  function load(file:string):Record<string,unknown>{
    const cached=modules.get(file);
    if(cached)return cached;
    const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,target:ts.ScriptTarget.ES2022,
        jsx:ts.JsxEmit.ReactJSX,esModuleInterop:true,ignoreDeprecations:'6.0'}});
    assert.deepEqual(diagnostics,[]);
    const mod={exports:{}};
    modules.set(file,mod.exports);
    const from=(name:string):unknown=>{
      if(name==='server-only'||name.endsWith('.module.css'))return {};
      if(name==='next/navigation')return {notFound:()=>{throw notFound;},redirect:()=>{throw notFound;}};
      if(name==='next/headers')return {headers:async()=>new Headers({Origin:origin})};
      if(name==='next/cache')return {revalidatePath:(path:string)=>paths.push(path)};
      if(name==='react'&&file.endsWith('/forms.tsx'))return {
        useSyncExternalStore:()=>true,useState:(value:unknown)=>[value,()=>{}],
        useActionState:(callback:Reducer)=>{reduce=callback;return [state,()=>{},false];},
      };
      if(!name.startsWith('.'))return external(name);
      const path=resolve(dirname(file),name);
      if(browserLoss&&name==='./actions'&&file.endsWith('/forms.tsx')){
        const original=load(path+'.ts') as typeof import('../app/workspace/[schoolId]/helpdesk/actions.ts');
        return {...original,performReviewedHelpdeskAction:async(...args:Parameters<typeof original.performReviewedHelpdeskAction>)=>{
          await original.performReviewedHelpdeskAction(...args);
          if(browserLoss==='fetch')throw new TypeError('Synthetic browser action response lost; do not display raw error');
          throw new DOMException('Synthetic browser action response lost; do not display raw error',
            browserLoss==='timeout'?'TimeoutError':'AbortError');
        }};
      }
      if(path===resolve(web,'lib/auth'))return {sessionToken:async()=>session,appOrigin:()=>origin,key:()=>signingKey};
      return load([path,path+'.ts',path+'.tsx'].find(existsSync)??path);
    };
    compileFunction(outputText,['require','module','exports','fetch','process'],{filename:file})(
      from,mod,mod.exports,transport,{env:{EDUVERSE_API_ORIGIN:origin}});
    return mod.exports;
  }
  const form=load(resolve(web,'app/workspace/[schoolId]/helpdesk/forms.tsx')) as
    typeof import('../app/workspace/[schoolId]/helpdesk/forms.tsx');
  function render(){
    return renderToStaticMarkup(form.HelpdeskActionForm({school:schoolId,
      ...(guided?{guided:{id:ticketId,operation:action,revision:action==='claim'?0:1}}:{})}));
  }
  render();
  return {events,paths,render,revokeRead:()=>{readable=false;},switchSession:()=>{session='another-synthetic-staff';},
    async check(href:string,replacementTicket=ticketId){
      const url=new URL(href,origin);
      const checkPage=url.pathname.endsWith('/claim-check')?'claim-check':'resolution-check';
      const route=load(resolve(web,'app/workspace/[schoolId]/helpdesk/queue/[ticketId]',checkPage,'page.tsx')) as
        typeof import('../app/workspace/[schoolId]/helpdesk/queue/[ticketId]/resolution-check/page.tsx');
      const query:Record<string,string|string[]>={};
      for(const [key,value] of url.searchParams){
        const prior=query[key];
        query[key]=prior===undefined?value:[...(Array.isArray(prior)?prior:[prior]),value];
      }
      return renderToStaticMarkup(await route.default({params:Promise.resolve({schoolId,ticketId:replacementTicket}),
        searchParams:Promise.resolve(query)}));
    },
    deny:()=>{permitted=false;},keyFor:(props:Parameters<typeof form.HelpdeskActionForm>[0])=>form.HelpdeskActionForm(props).key,
    async submit(fields=selected(action)){
      assert.ok(reduce);
      // Match action-state queue: each scheduled reducer receives the prior settled state.
      state=await reduce(state,fields);return state;
    }};
}

test('a queued old manage-only claim does not erase the exact successful claim or send another write',async()=>{
  const f=fixture();
  const first=await f.submit();
  assert.equal(first.kind,'saved');
  assert.match(f.render(),/Ticket claimed by your account/);
  const duplicate=await f.submit();
  assert.equal(duplicate,first);
  assert.match(f.render(),/Ticket claimed by your account/);
  assert.doesNotMatch(f.render(),/exact record or revision changed/);
  assert.deepEqual(f.events.map(({method,path})=>[method,path]),[
    ['GET',membership],['GET',api+'/capabilities'],['PUT',ticket+'/claim'],
  ]);
  assert.deepEqual(f.paths,[]);
});

test('a guided resolve keeps the exact acknowledged receipt while freshly scoped next operations remain usable',async()=>{
  const f=fixture({action:'resolution',guided:true});
  const first=await f.submit();
  assert.deepEqual(first.receipt,{id:ticketId,state:'RESOLVED',revision:2,assignedToMe:true});
  assert.match(f.render(),/Ticket resolved with an in-app note/);
  assert.equal(await f.submit(),first);
  assert.deepEqual(f.events.map(({method,path})=>[method,path]),[
    ['GET',membership],['GET',api+'/capabilities'],['GET',ticket],['PUT',ticket+'/resolution'],
  ]);
  assert.deepEqual(f.events.at(-1)?.body,{expectedRevision:1,resolution:'Reviewed synthetic resolution'});
  assert.equal(f.paths.length,2);

  const reopened=fixture({action:'claim',guided:true});
  assert.equal((await reopened.submit()).kind,'saved');
  const latest=fixture({action:'resolution',guided:true});
  latest.deny();
  await assert.rejects(latest.submit(),notFound);
  assert.equal(latest.events.filter(({method})=>method==='PUT').length,0);
});

test('queued, partial, or lost exact receipt is never success and cannot cause a second send',async()=>{
  for(const setup of [{status:202},{status:206},{ranged:true},{uncertain:true}]){
    const f=fixture(setup);
    const first=await f.submit();
    assert.equal(first.kind,'stale');
    assert.equal(first.receipt,undefined);
    assert.match(f.render(),/Reload exact helpdesk work/);
    assert.doesNotMatch(f.render(),/Ticket claimed by your account/);
    assert.equal(await f.submit(),first);
    assert.equal(f.events.filter(({method})=>method==='PUT').length,1);
  }
});

test('invalid input remains correctable before any write',async()=>{
  const f=fixture();
  const absentConsent=selected('claim');
  absentConsent.delete('confirmed');
  assert.equal((await f.submit(absentConsent)).kind,'error');
  assert.deepEqual(f.events,[]);
  assert.equal((await f.submit()).kind,'saved');
  assert.equal(f.events.filter(({method})=>method==='PUT').length,1);
});

test('settled form identity does not cross schools or distinct guided revisions',()=>{
  const f=fixture();
  const otherSchool='e278c001-0000-4000-8000-000000000003';
  const guided={id:ticketId,operation:'claim' as const,revision:0};
  const exact=f.keyFor({school:schoolId,guided});
  assert.notEqual(exact,f.keyFor({school:otherSchool,guided}));
  assert.notEqual(exact,f.keyFor({school:schoolId,guided:{...guided,operation:'resolution',revision:1}}));
  assert.notEqual(exact,f.keyFor({school:schoolId}));
  assert.notEqual(f.keyFor({school:schoolId}),f.keyFor({school:otherSchool}));
});


const note='Reviewed synthetic resolution';
const resultTicket={id:ticketId,categoryId:schoolId,categoryLabel:'Category',title:'Hidden synthetic ticket',
  body:'Hidden synthetic private ticket text',state:'RESOLVED',revision:2,assignedToMe:true,resolution:note,
  createdAt:'2026-11-29T04:30:00Z',closedAt:'2026-11-29T04:31:00Z'};

test('a lost guided resolution can compare exact saved text and next revision only through an explicit fresh read',async()=>{
  const f=fixture({action:'resolution',guided:true,uncertain:true,lookup:()=>Response.json(resultTicket)});
  const outcome=await f.submit();
  assert.equal(outcome.kind,'stale');
  assert.equal(outcome.receipt,undefined);
  assert.ok(outcome.resolutionCheck);
  assert.match(f.render(),/Check whether this resolution was recorded/);
  assert.ok(!outcome.resolutionCheck.includes(note));
  assert.equal(new URL(outcome.resolutionCheck,origin).pathname,'/workspace/'+schoolId+'/helpdesk/queue/'+ticketId+'/resolution-check');
  assert.deepEqual(f.events.map(({method,path})=>[method,path]),[
    ['GET',membership],['GET',api+'/capabilities'],['GET',ticket],['PUT',ticket+'/resolution'],
  ]);
  assert.equal(await f.submit(),outcome);
  f.deny(); // existing queue read, not management, authorizes the readback.
  const checked=await f.check(outcome.resolutionCheck);
  assert.match(checked,/resolved at revision 2 and the saved note matches/);
  assert.match(checked,/Recorded close time/);
  assert.match(checked,/does not identify which request saved it or confirm delivery/);
  assert.doesNotMatch(checked,/Reviewed synthetic resolution|Hidden synthetic private ticket text|Resolve reviewed ticket/);
  assert.deepEqual(f.events.slice(-3).map(({method,path})=>[method,path]),[
    ['GET',membership],['GET',api+'/capabilities'],['GET',ticket],
  ]);
  assert.equal(f.events.filter(event=>event.method==='PUT').length,1);
  assert.equal(f.paths.length,0);
});

test('an unchanged, different or partial record cannot be mistaken for that resolution',async()=>{
  const unchanged={...resultTicket,state:'IN_PROGRESS',revision:1,resolution:null,closedAt:null};
  for(const [result,display] of [
    [()=>Response.json(unchanged),/still in progress, assigned to you/],
    [()=>Response.json({...resultTicket,revision:3}),/current ticket differs/],
    [()=>Response.json({...resultTicket,assignedToMe:false}),/current ticket differs/],
    [()=>Response.json({...resultTicket,resolution:'Another note'}),/current ticket differs/],
    [()=>Response.json({...resultTicket,closedAt:'2026-11-29T04:29:00Z'}),/current resolution could not be verified/],
    [()=>Response.json({...resultTicket,id:schoolId}),/current resolution could not be verified/],
    [()=>Response.json(resultTicket,{status:206}),/current resolution could not be verified/],
    [()=>Response.json(resultTicket,{headers:{'Content-Range':'bytes 0-128/256'}}),/current resolution could not be verified/],
    [()=>new Response(null,{status:503}),/current resolution could not be verified/],
  ] as const){
    const f=fixture({action:'resolution',guided:true,ranged:true,lookup:result});
    const outcome=await f.submit();
    assert.ok(outcome.resolutionCheck);
    const checked=await f.check(outcome.resolutionCheck);
    assert.match(checked,display);
    assert.doesNotMatch(checked,/saved note matches|Hidden synthetic private ticket text/);
    assert.equal(f.events.filter(event=>event.method==='PUT').length,1);
  }
});

test('an unavailable resolution read or unreadable body retains the same deliberate exact retry',async()=>{
  for (const failure of ['request','body'] as const) {
    let requests=0;
    const f=fixture({action:'resolution',guided:true,uncertain:true,lookup:()=>{
      if(++requests===1) {
        if(failure==='request')throw new TypeError('Hidden synthetic resolution transport failure');
        return new Response(new ReadableStream({
          start(controller){controller.error(new TypeError('Hidden synthetic resolution body failure'));}
        }),{headers:{'Content-Type':'application/json','Cache-Control':'no-store'}});
      }
      return Response.json(resultTicket,{headers:{'Cache-Control':'no-store'}});
    }});
    const pending=await f.submit();
    assert.ok(pending.resolutionCheck);
    const neutral=await f.check(pending.resolutionCheck);
    assert.match(neutral,/The current resolution could not be verified/);
    assert.doesNotMatch(neutral,/Hidden synthetic|saved note matches|Recorded close time|Resolve reviewed ticket|<textarea/);
    const retry=neutral.match(/href="([^"]+)">Check this exact resolution again<[/]a>/)?.[1];
    assert.equal(retry,pending.resolutionCheck);
    assert.ok(retry);
    const verified=await f.check(retry);
    assert.match(verified,/resolved at revision 2 and the saved note matches/);
    assert.doesNotMatch(verified,/Check this exact resolution again|Hidden synthetic|Reviewed synthetic resolution/);
    assert.equal(requests,2);
    assert.deepEqual(f.events.slice(-6).map(({method,path})=>[method,path]),[
      ['GET',membership],['GET',api+'/capabilities'],['GET',ticket],
      ['GET',membership],['GET',api+'/capabilities'],['GET',ticket],
    ]);
    assert.equal(f.events.filter(({method})=>method==='PUT').length,1);
  }
});

test('different context or revoked authority does not read ticket data or permit resolution checking',async()=>{
  const f=fixture({action:'resolution',guided:true,uncertain:true,lookup:()=>assert.fail('Out of scope read')});
  const outcome=await f.submit();
  assert.ok(outcome.resolutionCheck);
  await assert.rejects(f.check(outcome.resolutionCheck,schoolId),notFound);
  await assert.rejects(f.check(outcome.resolutionCheck+'&review=duplicate'),notFound);
  f.switchSession();
  await assert.rejects(f.check(outcome.resolutionCheck),notFound);
  f.revokeRead();
  await assert.rejects(f.check(outcome.resolutionCheck),notFound);
  assert.equal(f.events.filter(({path})=>path===ticket).length,1);
  for(const choice of [{action:'claim',guided:true},{action:'resolution',guided:false}] as const){
    const other=fixture({...choice,uncertain:true});
    assert.equal((await other.submit()).resolutionCheck,undefined);
  }
  const conflict=fixture({action:'resolution',guided:true,status:409});
  assert.equal((await conflict.submit()).resolutionCheck,undefined);
});


test('a lost guided browser action receipt blocks queued resends and keeps the authorized exact read link',async()=>{
  for(const action of ['claim','resolution'] as const) {
    for(const browserLoss of ['fetch','timeout','abort'] as const) {
      const f=fixture({action,guided:true,browserLoss});
      const outcome=await f.submit();
      assert.equal(outcome.kind,'stale');
      assert.equal(outcome.receipt,undefined);
      assert.equal(outcome.resolutionCheck,undefined);
      assert.equal(await f.submit(),outcome);
      const markup=f.render();
      assert.match(markup,/Nothing was retried/);
      assert.ok(markup.includes('href="/workspace/'+schoolId+'/helpdesk/queue/'+ticketId+'">Reload exact helpdesk work'));
      assert.doesNotMatch(markup,/assigned to your account|Synthetic browser action|Check whether this resolution was recorded/i);
      assert.deepEqual(f.events.map(({method,path})=>[method,path]),[
        ['GET',membership],['GET',api+'/capabilities'],['GET',ticket],['PUT',ticket+'/'+action],
      ]);
    }
  }
});

test('a manage-only browser response failure does not acquire an exact read or guided recovery',async()=>{
  const f=fixture({browserLoss:'fetch'});
  await assert.rejects(f.submit(),TypeError);
  assert.deepEqual(f.events.map(({method,path})=>[method,path]),[
    ['GET',membership],['GET',api+'/capabilities'],['PUT',ticket+'/claim'],
  ]);
  assert.doesNotMatch(f.render(),/Reload exact helpdesk work|Check whether this resolution was recorded/);
});

const claimRow={id:ticketId,categoryId:schoolId,categoryLabel:'Do not render this category',title:'Unshown ticket title',
  body:'Unshown private ticket text',createdAt:'2026-11-29T04:30:00Z',state:'IN_PROGRESS',revision:1,
  assignedToMe:true,closedAt:null,resolution:null};
const privateClaim=(body:unknown)=>Response.json(body,{headers:{'Cache-Control':'no-store'}});
const openClaim={...claimRow,state:'OPEN',revision:0,assignedToMe:false};

test('one guided claim with a lost receipt gets only an explicit exact assignment check, never a second write',async()=>{
  const f=fixture({guided:true,uncertain:true,lookup:()=>privateClaim(claimRow)});
  const result=await f.submit();
  assert.equal(result.kind,'stale');assert.ok(result.claimCheck);assert.equal(result.resolutionCheck,undefined);
  assert.match(f.render(),/Check the current assignment for this claim/);
  assert.match(f.render(),/Reload exact helpdesk work/);
  assert.equal(await f.submit(),result);
  assert.deepEqual(f.events.map(({method,path})=>[method,path]),[
    ['GET',membership],['GET',api+'/capabilities'],['GET',ticket],['PUT',ticket+'/claim'],
  ]);
  const url=new URL(result.claimCheck,origin);
  assert.equal(url.pathname,'/workspace/'+schoolId+'/helpdesk/queue/'+ticketId+'/claim-check');
  assert.deepEqual([...url.searchParams.keys()],['review']);
  const checked=await f.check(result.claimCheck);
  assert.match(checked,/assigned to your account at the next revision/);
  assert.match(checked,/does not identify which request changed that record/);
  assert.doesNotMatch(checked,/Unshown|Claim reviewed ticket|In-app resolution note|<textarea/);
  assert.deepEqual(f.events.slice(4).map(({method,path})=>[method,path]),[
    ['GET',membership],['GET',api+'/capabilities'],['GET',ticket],
  ]);
});

test('claim recheck distinguishes unchanged, later revision and uncertain rows without private ticket contents',async()=>{
  for(const [lookup,expected] of [
    [()=>privateClaim(openClaim),/still open and unassigned at the reviewed revision/],
    [()=>privateClaim({...claimRow,assignedToMe:false}),/differs from the reviewed claim/],
    [()=>privateClaim({...claimRow,revision:3}),/differs from the reviewed claim/],
    [()=>privateClaim({...claimRow,state:'RESOLVED',resolution:'Unshown private resolution',closedAt:'2026-11-30T04:30:00Z'}),/differs from the reviewed claim/],
    [()=>Response.json(claimRow),/assignment could not be verified/],
    [()=>Response.json(claimRow,{headers:{'Cache-Control':'private="x,no-store,y"'}}),/assignment could not be verified/],
    [()=>Response.json(claimRow,{headers:{'Cache-Control':'private="x", no-store'}}),/assignment could not be verified/],
    [()=>{throw new TypeError('Unshown request failure');},/assignment could not be verified/],
    [()=>Response.json(claimRow,{status:206,headers:{'Cache-Control':'no-store'}}),/assignment could not be verified/],
    [()=>Response.json(claimRow,{headers:{'Cache-Control':'no-store','Content-Range':'items 0-0/2'}}),/assignment could not be verified/],
    [()=>new Response('bad JSON private contents',{headers:{'Cache-Control':'no-store','Content-Type':'application/json'}}),/assignment could not be verified/],
  ] as const){
    const f=fixture({guided:true,status:503,lookup});
    const review=(await f.submit()).claimCheck;
    assert.ok(review);
    const html=await f.check(review);
    assert.match(html,expected);
    assert.doesNotMatch(html,/assigned to your account at the next revision|Unshown|bad JSON private contents/);
    const retry=html.match(/href="([^"]+)">Check this exact claim again<\/a>/)?.[1];
    assert.equal(retry,expected.source.includes('could not be verified')?review:undefined);
    assert.equal(f.events.filter(({method})=>method==='PUT').length,1);
  }
});

test('no claim check is issued from an unproved prior state, a definite conflict, or write-only permission',async()=>{
  for(const setup of [
    {guided:true,preflight:()=>Response.json(openClaim,{status:206,headers:{'Cache-Control':'no-store'}})},
    {guided:true,preflight:()=>privateClaim({...openClaim,assignedToMe:true})},
    {guided:true,preflight:()=>Response.json(openClaim)},
    {guided:true,preflight:()=>Response.json(openClaim,{headers:{'Cache-Control':'private="x,no-store,y"'}})},
    {guided:true,preflight:()=>{throw new TypeError('Unshown request failure');}},
  ]){
    const f=fixture(setup);
    assert.equal((await f.submit()).claimCheck,undefined);
    assert.ok(f.events.every(({method})=>method==='GET'));
  }
  const conflict=fixture({guided:true,status:409}), blind=fixture({status:503});
  assert.equal((await conflict.submit()).claimCheck,undefined);
  assert.equal((await blind.submit()).claimCheck,undefined);
});

test('claim comparison cannot be replayed with another bearer, ticket or revoked manage/read grant',async()=>{
  for(const change of ['ticket','session','manage','read','duplicate-query','extra-query'] as const){
    const f=fixture({guided:true,uncertain:true,lookup:()=>assert.fail('No exact read after failed binding')});
    const review=(await f.submit()).claimCheck;
    assert.ok(review);
    if(change==='session')f.switchSession();
    if(change==='manage')f.deny();
    if(change==='read')f.revokeRead();
    const href=change==='duplicate-query'?review+'&review=another':change==='extra-query'?review+'&ticket=another':review;
    await assert.rejects(f.check(href,change==='ticket'?schoolId:ticketId),notFound);
    assert.deepEqual(f.events.slice(4).map(({method,path})=>[method,path]),
      change==='duplicate-query'||change==='extra-query'?[]:[['GET',membership],['GET',api+'/capabilities']]);
  }
});
