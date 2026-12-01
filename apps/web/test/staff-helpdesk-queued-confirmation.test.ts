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

function fixture({action='claim',guided=false,status=200,ranged=false,uncertain=false}:{
  action?:Operation;guided?:boolean;status?:number;ranged?:boolean;uncertain?:boolean;
}={}){
  const permissions=guided?['helpdesk.queue.read','helpdesk.queue.manage']:['helpdesk.queue.manage'];
  let permitted=true,seen=0;
  let state:HelpdeskSave={kind:'idle'},reduce:Reducer|undefined;
  const events:{method:string;path:string;body?:unknown}[]=[],paths:string[]=[];
  const modules=new Map<string,Record<string,unknown>>();
  const transport:typeof fetch=async(url,options)=>{
    assert.ok(url instanceof URL);assert.equal(url.origin,origin);assert.equal(url.search,'');
    assert.equal(options?.cache,'no-store');assert.equal(options?.redirect,'error');
    assert.equal(new Headers(options?.headers).get('Authorization'),'Bearer synthetic-ticket-actor');
    const method=options?.method??'GET',body=typeof options?.body==='string'?JSON.parse(options.body) as unknown:undefined;
    events.push({method,path:url.pathname,body});
    if(url.pathname===membership)return Response.json([{id:schoolId,slug:'synthetic-school',displayName:'Synthetic school',permissions}]);
    if(url.pathname===api+'/capabilities')return Response.json({canRead:guided,canManage:permitted,canConfigure:false});
    if(url.pathname===ticket){
      assert.ok(guided);assert.equal(method,'GET');
      return Response.json({id:ticketId,categoryId:schoolId,categoryLabel:'Category',title:'Synthetic ticket',body:'Synthetic body',
        state:seen||action==='resolution'?'IN_PROGRESS':'OPEN',revision:seen||action==='resolution'?1:0,
        assignedToMe:Boolean(seen)||action==='resolution',resolution:null,createdAt:'2026-11-29T04:30:00Z',closedAt:null});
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
      if(path===resolve(web,'lib/auth'))return {sessionToken:async()=> 'synthetic-ticket-actor',appOrigin:()=>origin};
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
  return {events,paths,render,deny:()=>{permitted=false;},keyFor:(props:Parameters<typeof form.HelpdeskActionForm>[0])=>form.HelpdeskActionForm(props).key,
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
