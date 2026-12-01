import assert from 'node:assert/strict';
import {test} from 'node:test';
import { existsSync, readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { compileFunction } from 'node:vm';
import { createElement, type ReactNode } from 'react';
import { renderToStaticMarkup } from 'react-dom/server';
import ts from 'typescript';

import {createTransportRouteInput,nextTransportState,renameTransportInput,saveTransportInput,transportCapability,
  staffTransportMode,transportStaffReadPath,transportReadSearch,transportDetailQuery,transportCapabilityMatchesScope,transportRoutesMatchScope,TRANSPORT_ROUTE_ASSIGNED,TRANSPORT_ROUTE_MANAGE,TRANSPORT_ROUTE_READ,transportDetail,transportPublicationInput,transportQuery} from '../lib/transport-staff-contracts.ts';
const id='836fe27e-a88d-4222-9ecf-fa8e8f5a450d', stopId='67535cbf-1883-4b7d-b298-0a4a7286624b';
const route={id,code:'BUS_A',label:'Fictional Route',state:'DRAFT' as const,revision:2};
const stop={id:stopId,position:1,label:'Fictional Library',pickup:'07:20',dropOff:null};
test('only canonical route codes and exact safe revisions can enter writes',()=>{
  assert.deepEqual(createTransportRouteInput.parse({code:' bus_a ',label:' Plan '}),{code:'BUS_A',label:'Plan'});
  assert.equal(createTransportRouteInput.safeParse({code:'a/b',label:'Plan'}).success,false);
  assert.equal(renameTransportInput.safeParse({label:'Plan',expectedRevision:'01'}).success,false);
  assert.equal(renameTransportInput.safeParse({label:'Plan',expectedRevision:'1',code:'cannot change'}).success,false);
});
test('planned times are local HH:mm and at least one exact time is required',()=>{
  assert(saveTransportInput.safeParse({label:'Stop',pickup:null,dropOff:'00:00',expectedRevision:'1'}).success);
  for(const pickup of [null,'7:20','24:00','07:20+05:30','07:20:00'])
    assert.equal(saveTransportInput.safeParse({label:'Stop',pickup,dropOff:null,expectedRevision:'1'}).success,false);
});
test('published and archived state projections cannot reopen a draft or reorder stops',()=>{
  assert.equal(nextTransportState({route,stops:[]}),null);
  assert.equal(nextTransportState({route,stops:[stop]}),'PUBLISHED');
  assert.equal(nextTransportState({route:{...route,state:'PUBLISHED'},stops:[stop]}),'ARCHIVED');
  assert.equal(nextTransportState({route:{...route,state:'ARCHIVED'},stops:[stop]}),null);
  assert.equal(transportPublicationInput.safeParse({state:'DRAFT',expectedRevision:'2'}).success,false);
  assert.equal(transportDetail.safeParse({route,stops:[{...stop,position:2}]}).success,false);
  assert.equal(transportDetail.safeParse({route,stops:[stop,{...stop,position:2}]}).success,false);
});
test('private projection strips unrelated IDs and strict filters only allow the route page cursor',()=>{
  assert.deepEqual(transportDetail.parse({route:{...route,student:'remove'},stops:[{...stop,contact:'remove'}]}),{route,stops:[stop]});
  assert.equal(transportQuery.safeParse({after:[id,id]}).success,false);
  assert.equal(transportQuery.safeParse({student:id}).success,false);
  assert(transportCapability.safeParse({canRead:true,canManage:true,timezone:'Asia/Kolkata'}).success);
  assert.equal(transportCapability.safeParse({canRead:false,canManage:true,timezone:'Asia/Kolkata'}).success,false);
});

test('scoped route supervisor does not inherit school-wide read, assignment management or authoring',()=>{
  assert.equal(staffTransportMode([TRANSPORT_ROUTE_ASSIGNED]),'assigned');
  assert.equal(staffTransportMode([TRANSPORT_ROUTE_ASSIGNED,TRANSPORT_ROUTE_READ]),'read');
  assert.equal(staffTransportMode([TRANSPORT_ROUTE_ASSIGNED,TRANSPORT_ROUTE_MANAGE]),'manage');
  assert.equal(staffTransportMode(['transport.assignments.manage','transport.supervisors.manage','students.read']),null);
});

test('assigned-only navigation can narrow verified grants but cannot force broad access or use ambiguous marker',()=>{
  assert.equal(staffTransportMode([TRANSPORT_ROUTE_MANAGE,TRANSPORT_ROUTE_ASSIGNED],true),'assigned');
  assert.equal(staffTransportMode([TRANSPORT_ROUTE_READ],true),null);
  assert.equal(staffTransportMode([TRANSPORT_ROUTE_MANAGE],true),null);
  assert(transportQuery.safeParse({after:id,assignedOnly:'true'}).success);
  for(const assignedOnly of ['false','TRUE','',false,['true','true']]) {
    assert.equal(transportQuery.safeParse({assignedOnly}).success,false);
    assert.equal(transportDetailQuery.safeParse({assignedOnly}).success,false);
  }
  assert.equal(transportStaffReadPath(id,'assigned',id),'/workspace/'+id+'/transport-routes/'+id+'?assignedOnly=true');
  assert.equal(transportStaffReadPath(id,'assigned',undefined,id),'/workspace/'+id+'/transport-routes?after='+id+'&assignedOnly=true');
  assert.equal(transportStaffReadPath(id,'ordinary',id),'/workspace/'+id+'/transport-routes/'+id);
  assert.equal(transportReadSearch('assigned',{assignedOnly:'false',limit:'25'}),'?limit=25&assignedOnly=true');
  assert.equal(transportReadSearch('ordinary',{assignedOnly:'true',limit:'25'}),'?limit=25');
});

test('assigned transport refuses manage-looking capability and any nonpublished row; ordinary mode unchanged',()=>{
  const cap={canRead:true,canManage:false,timezone:'Asia/Kolkata'};
  assert(transportCapabilityMatchesScope(cap,'assigned'));
  assert.equal(transportCapabilityMatchesScope({...cap,canManage:true},'assigned'),false);
  assert.equal(transportCapabilityMatchesScope({...cap,canRead:false},'assigned'),false);
  assert(transportCapabilityMatchesScope({...cap,canManage:true},'ordinary'));
  const published={...route,state:'PUBLISHED' as const};
  assert(transportRoutesMatchScope([published],'assigned'));
  assert(transportRoutesMatchScope([],'assigned'));
  assert.equal(transportRoutesMatchScope([published,route],'assigned'),false);
  assert.equal(transportRoutesMatchScope([{...route,state:'ARCHIVED'}],'assigned'),false);
  assert(transportRoutesMatchScope([published,route],'ordinary'));
});

const web = fileURLToPath(new URL('../', import.meta.url)), external = createRequire(import.meta.url);
const fixtureId=(n:number)=>'85d6d19d-87fd-47c8-9fc0-'+String(n).padStart(12,'0');
const school=fixtureId(1),origin='http://127.0.0.1:8080',actor='fictional-transport-supervisor';
const schoolUrl='/workspace/'+school+'/transport-routes',member='/api/v1/me/schools';
const root='/api/v1/schools/'+school+'/transport', list=root+'/routes', caps=root+'/route-capabilities';
const exactId=fixtureId(25),after=fixtureId(24),exact=list+'/'+exactId;
const names=Array.from({length:25},(_,i)=>({...route,id:fixtureId(i+1),label:'Fictional plan '+(i+1),state:'PUBLISHED'}));
const noAccess=new Error('fixture not found'),signIn=new Error('fixture sign in');

function fixture({assigned=true,status=200,capable=true}: {assigned?:boolean;status?:number;capable?:boolean}={}) {
  const calls:string[]=[];
  const g = new Map<string, Record<string, unknown>>();
  const fetchFixture:typeof fetch=async(url,opts)=>{
    assert.ok(url instanceof URL); assert.equal(url.origin,origin);
    assert.equal(opts?.method,'GET');assert.equal(opts?.cache,'no-store');assert.equal(opts?.body,undefined);
    assert.equal(new Headers(opts?.headers).get('Authorization'),'Bearer '+actor);
    calls.push(url.pathname+url.search);
    if(url.pathname===member)return Response.json([{id:school,slug:'synthetic-school',displayName:'Synthetic School',
      permissions:[TRANSPORT_ROUTE_READ,...(assigned?[TRANSPORT_ROUTE_ASSIGNED]:[])]}]);
    const narrow=url.searchParams.has('assignedOnly');
    if(narrow)assert.equal(url.searchParams.get('assignedOnly'),'true');
    if(url.pathname===caps)return Response.json({canRead:capable,canManage:false,timezone:'Asia/Kolkata'});
    if(url.pathname===list){
      const anchor=url.searchParams.get('after')??'';
      assert.equal(url.searchParams.get('limit'),'25');
      return Response.json(names.filter((item)=>item.id>anchor));
    }
    assert.equal(url.pathname,exact);
    assert.deepEqual([...url.searchParams.keys()],narrow?['assignedOnly']:[]);
    return status===200?Response.json({route:names.at(-1),stops:[stop]}):new Response(null,{status});
  };
  function load(file:string):Record<string,unknown>{
    const prior=g.get(file);if(prior)return prior;
    const compiled=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,esModuleInterop:true,ignoreDeprecations:'6.0'}});
    assert.deepEqual(compiled.diagnostics,[]);
    const mod={exports:{}};g.set(file,mod.exports);
    const importer=(name:string):unknown=>{
      if(name==='server-only')return {};
      if(name==='next/navigation')return {notFound:()=>{throw noAccess;},redirect:(value:string)=>{assert.equal(value,'/workspace');throw signIn;}};
      if(name==='next/link')return ({children,href,className}:{children?:ReactNode;href:string;className?:string})=>createElement('a',{href,className},children);
      if(name.endsWith('.module.css'))return {form:'form',panel:'panel',results:'results',table:'table'};
      if(!name.startsWith('.'))return external(name);
      const path=resolve(dirname(file),name);
      if(path===resolve(web,'lib/auth'))return {sessionToken:async()=>actor};
      return load([path,path+'.ts',path+'.tsx'].find(existsSync)??path);
    };
    compileFunction(compiled.outputText,['require','module','exports','fetch','process'],{filename:file})(
      importer,mod,mod.exports,fetchFixture,{env:{EDUVERSE_API_ORIGIN:'http://127.0.0.1:8080'}});
    return mod.exports;
  }



  const render=(url:string)=> {
    const query=new URL(url,origin);
    assert.ok([schoolUrl,schoolUrl+'/'+exactId].includes(query.pathname));
    const {default:Page}=load(resolve(web,'app/workspace/[schoolId]/transport-routes',query.pathname===schoolUrl?'page.tsx':'[routeId]/page.tsx')) as {
      default:(props:{params:Promise<{schoolId:string;routeId:string}>;
        searchParams:Promise<Record<string,string|string[]>>})=>Promise<ReactNode>;
    };
    const searchParams:Record<string,string|string[]>={};
    for(const name of query.searchParams.keys()){
      const values=query.searchParams.getAll(name);
      searchParams[name]=values.length===1?values[0]!:values;
    }
    return Page({params:Promise.resolve({schoolId:school,routeId:exactId}),searchParams:Promise.resolve(searchParams)})
      .then(renderToStaticMarkup);
  };
  return {calls,render};
}

function follow(html:string,label:string){
  const href=[...html.matchAll(/<a [^>]*href="([^"]+)"[^>]*>([^<]+)<[/]a>/g)].find(([, ,value])=>value===label)?.[1];
  assert.ok(href,'missing '+label);
  return new URL(href.replaceAll('&amp;','&'),origin);
}

test('verified assigned-only second page returns from an exact published stop plan to the same narrow page',async()=>{
  const f=fixture();
  const first=await f.render(schoolUrl+'?assignedOnly=true');
  const next=follow(first,'Next page');
  assert.deepEqual(Object.fromEntries(next.searchParams),{after,assignedOnly:'true'});
  const later=await f.render(next.href);
  const entry=follow(later,'Fictional plan 25');
  const detail=await f.render(entry.href);
  assert.match(detail,/Fictional Library/);
  assert.match(detail,/Read-only access to this assigned route/);
  assert.doesNotMatch(detail,/Review and archive|DraftRouteEditor|View route supervisor grants/);
  const back=follow(detail,'Back to transport routes');
  assert.equal(back.href,next.href);
  const returned=await f.render(back.href);
  assert.match(returned,/Fictional plan 25/);
  assert.doesNotMatch(returned,/Fictional plan 1</);
  assert.deepEqual(f.calls,[
    member,caps+'?assignedOnly=true', list+'?limit=25&assignedOnly=true',
    member,caps+'?assignedOnly=true', list+'?limit=25&after='+after+'&assignedOnly=true',
    member,caps+'?assignedOnly=true', exact+'?assignedOnly=true',
    member,caps+'?assignedOnly=true', list+'?limit=25&after='+after+'&assignedOnly=true',
  ]);
});

test('optional route return hints cannot widen assigned scope or affect exact reads',async()=>{
  const detail=schoolUrl+'/'+exactId;
  for(const suffix of ['', '&after=garbage', '&after='+after+'&after='+after, '&after='+exactId, '&after='+fixtureId(26)]){
    const f=fixture();
    const html=await f.render(detail+'?assignedOnly=true'+suffix);
    assert.equal(follow(html,'Back to transport routes').href,origin+schoolUrl+'?assignedOnly=true');
    assert.deepEqual(f.calls,[member,caps+'?assignedOnly=true',exact+'?assignedOnly=true']);
  }
  const ordinary=fixture();
  assert.equal(follow(await ordinary.render(detail+'?after='+after),'Back to transport routes').href,origin+schoolUrl);
  assert.deepEqual(ordinary.calls,[member,caps,exact]);
  for(const options of [{assigned:false},{capable:false},{status:403},{status:404}]){
    const f=fixture(options);
    await assert.rejects(f.render(detail+'?assignedOnly=true&after='+after),noAccess);
    assert.deepEqual(f.calls,options.assigned===false?[member]:options.capable===false?
      [member,caps+'?assignedOnly=true']:[member,caps+'?assignedOnly=true',exact+'?assignedOnly=true']);
  }
});
