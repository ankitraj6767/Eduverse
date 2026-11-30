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
import {TRANSPORT_SUPERVISORS_MANAGE} from '../lib/transport-supervisor-contracts.ts';

const web=fileURLToPath(new URL('../',import.meta.url)),external=createRequire(import.meta.url);
const id=(n:number)=>'67284575-428b-45cd-b2ac-'+String(n).padStart(12,'0');
const school=id(1),route=id(2),actor='synthetic-manager';
const prefix='/api/v1/schools/'+school+'/transport';
const directory='/api/v1/me/schools';
const endpoint=prefix+'/routes/'+route+'/supervisors';
const routePage='/workspace/'+school+'/transport-routes/'+route;
const grantsPage=routePage+'/supervisors';
const appOrigin='https://eduverse.invalid';
const secret=new Uint8Array(32).fill(5);
const exactRevoke=endpoint+'/'+id(3)+'/revoke';
const form=(value='yes')=>{const data=new FormData();data.append('confirmed',value);return data;};
const denied=new Error('Synthetic not found'),signedOut=new Error('Synthetic sign-in required');
const grant=(n:number,subject='synthetic-account-'+n)=>({id:id(n),subject,active:true});
type Query=Record<string,string|string[]|undefined>;

function fixture({permissions=[TRANSPORT_SUPERVISORS_MANAGE],status=200,rows=[grant(3)] as unknown[],signedIn=true}:{
  permissions?:string[];status?:number;rows?:unknown[];signedIn?:boolean;
}={}){
  const calls:string[]=[],writes:string[]=[],cache=new Map<string,Record<string,unknown>>();
  const state={permissions,rows,status,origin:appOrigin,token:actor,putStatus:200,receipt:null as unknown};
  let renderedTicket:string|undefined;
  let renderedFormCount=0;
  const fetchFixture:typeof fetch=async(input,init)=>{
    assert.ok(input instanceof URL);
    assert.equal(input.origin,'https://transport.invalid');
    assert.equal(init?.cache,'no-store');
    assert.equal(init?.redirect,'error');
    assert.equal(init?.body,undefined);
    assert.equal(new Headers(init?.headers).get('Authorization'),'Bearer '+state.token);
    calls.push(input.pathname+input.search);
    if(input.pathname===exactRevoke){
      assert.equal(init?.method,'PUT');
      writes.push(input.pathname);
      if(state.putStatus!==200)return new Response(null,{status:state.putStatus});
      if(state.receipt!==null)return Response.json(state.receipt);
      state.rows=state.rows.filter((row)=>(row as {id?:string}).id!==id(3));
      return Response.json({...grant(3),active:false});
    }
    assert.equal(init?.method,'GET');
    if(input.pathname===directory)return Response.json([{id:school,slug:'synthetic-school',displayName:'Synthetic school',permissions:state.permissions}]);
    if(input.pathname===prefix+'/route-capabilities')return Response.json({canRead:true,canManage:false,timezone:'Asia/Kolkata'});
    if(input.pathname===prefix+'/routes/'+route)return Response.json({
      route:{id:route,code:'BUS_2',label:'Synthetic plan',state:'PUBLISHED',revision:2},stops:[],
    });
    assert.equal(input.pathname,endpoint);
    return state.status===200?Response.json(state.rows):new Response(null,{status:state.status});
  };
  function load(file:string):Record<string,unknown>{
    const existing=cache.get(file);
    if(existing)return existing;
    const compiled=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,esModuleInterop:true,ignoreDeprecations:'6.0'}});
    assert.deepEqual(compiled.diagnostics,[]);
    const mod={exports:{}};cache.set(file,mod.exports);
    const importer=(name:string):unknown=>{
      if(name==='server-only')return {};
      if(name==='next/navigation')return {notFound:()=>{throw denied;},redirect:(path:string)=>{assert.equal(path,'/workspace');throw signedOut;}};
      if(name==='next/headers')return {headers:async()=>new Headers({origin:state.origin})};
      if(name==='next/link')return ({href,children}:{href:string;children:ReactNode})=>createElement('a',{href},children);
      if(name.endsWith('.module.css'))return {panel:'panel',items:'items',item:'item'};
      if(!name.startsWith('.'))return external(name);
      const path=resolve(dirname(file),name);
      if(path===resolve(web,'lib/auth'))return {sessionToken:async()=>signedIn?state.token:undefined,appOrigin:()=>appOrigin,key:()=>secret};
      if(path===resolve(web,'app/workspace/[schoolId]/transport-routes/forms'))return {
        DraftRouteEditor:()=>{throw Error('Unexpected route editing');},
        RoutePublicationForm:()=>{throw Error('Unexpected route publication');},
      };
      if(name==='./revoke-form'){
        const actual=load(path+'.tsx') as {RouteSupervisorRevokeForm:(props:{school:string;route:string;ticket:string})=>ReactNode};
        return {RouteSupervisorRevokeForm:(props:{school:string;route:string;ticket:string})=>{
          renderedTicket=props.ticket;renderedFormCount++;
          return createElement(actual.RouteSupervisorRevokeForm,props);
        }};
      }
      return load([path,path+'.ts',path+'.tsx'].find(existsSync)??path);
    };
    compileFunction(compiled.outputText,['require','module','exports','fetch','process'],{filename:file})(
      importer,mod,mod.exports,fetchFixture,{env:{EDUVERSE_API_ORIGIN:'https://transport.invalid'}});
    return mod.exports;
  }
  return {calls,writes,state,get ticket(){return renderedTicket;},get formCount(){return renderedFormCount;},
    async act(ticket:string,confirmation=form(),schoolId=school,routeId=route){
    const actions=load(resolve(web,'app/workspace/[schoolId]/transport-routes/[routeId]/supervisors/actions.ts')) as {
      revokeReviewedSupervisorGrant:(school:string,route:string,ticket:string,form:FormData)=>Promise<{kind:string;message:string}>;
    };
    return actions.revokeReviewedSupervisorGrant(schoolId,routeId,ticket,confirmation);
  },async render(query:Query={},schoolId=school,routeId=route,isPlan=false){
    const relative='app/workspace/[schoolId]/transport-routes/[routeId]/'+(isPlan?'':'supervisors/');
    const screen=load(resolve(web,relative+'page.tsx')) as {
      default:(props:{params:Promise<{schoolId:string;routeId:string}>;searchParams:Promise<Query>})=>Promise<ReactNode>;
    };
    return renderToStaticMarkup(await screen.default({params:Promise.resolve({schoolId,routeId}),searchParams:Promise.resolve(query)}));
  }};
}

test('dedicated grant manager retrieves only exact active grant subjects for the selected route, not plans or member records',async()=>{
  const f=fixture({rows:[grant(3,'Synthetic <account>')]});
  const html=await f.render();
  assert.match(html,/Active grants for this route/);
  assert.match(html,/Account identifier: Synthetic &lt;account&gt;/);
  assert.doesNotMatch(html,/Back to route plan|Synthetic plan|Create grant|Revoke grant|Next page/);
  assert.ok(!html.includes(id(3)));
  assert.deepEqual(f.calls,[directory,endpoint+'?limit=25']);
});

test('ordinary route shows management link only with independent grant, never from marked assigned-only view',async()=>{
  const read='transport.routes.read',assigned='transport.routes.assigned';
  const manager=fixture({permissions:[read,assigned,TRANSPORT_SUPERVISORS_MANAGE]});
  assert.ok((await manager.render({},school,route,true)).includes('href="'+grantsPage+'"'));
  assert.doesNotMatch(await manager.render({assignedOnly:'true'},school,route,true),/View route supervisor grants/);
  assert.doesNotMatch(await fixture({permissions:[read]}).render({},school,route,true),/View route supervisor grants/);
  assert.ok(!manager.calls.some((path)=>path.startsWith(endpoint)));
});

test('cursor remains in exact route and no false empty statement is shown on exhausted pages',async()=>{
  const data=Array.from({length:25},(_,index)=>grant(index+10));
  assert.ok((await fixture({rows:data}).render()).includes('href="'+grantsPage+'?after='+id(33)+'"'));
  const f=fixture({rows:[]});
  const next=await f.render({after:id(33)});
  assert.match(next,/No more active grants on this page/);
  assert.doesNotMatch(next,/No active supervisor grants are recorded/);
  assert.ok(next.includes('href="'+grantsPage+'"'));
  assert.deepEqual(f.calls,[directory,endpoint+'?limit=25&after='+id(33)]);
});

test('missing exact manage grant, different school, ambiguous queries and current API denial remain closed',async()=>{
  const bare=fixture({permissions:['transport.routes.manage','transport.routes.assigned','roles.manage']});
  await assert.rejects(bare.render(),(error)=>error===denied);
  assert.deepEqual(bare.calls,[directory]);
  const other=fixture();
  await assert.rejects(other.render({},id(99)),(error)=>error===denied);
  assert.deepEqual(other.calls,[directory]);
  const invalid=fixture();
  await assert.rejects(invalid.render({after:[id(3),id(3)]}),(error)=>error===denied);
  await assert.rejects(invalid.render({assignedOnly:'true'}),(error)=>error===denied);
  await assert.rejects(invalid.render({},school,'not-a-route'),(error)=>error===denied);
  assert.deepEqual(invalid.calls,[]);
  for(const status of [401,403,404]){
    const f=fixture({status});
    await assert.rejects(f.render(),(error)=>error===(status===401?signedOut:denied));
    assert.deepEqual(f.calls,[directory,endpoint+'?limit=25']);
  }
  const noSession=fixture({signedIn:false});
  await assert.rejects(noSession.render(),(error)=>error===signedOut);
  assert.deepEqual(noSession.calls,[]);
});

test('malformed active-grant payloads never appear as a partial or empty successful list',async()=>{
  for(const rows of [
    [grant(3),{...grant(4),active:false}],
    [{...grant(3),extra:'not part of this projection'}],
    [grant(3),grant(3)],
    [grant(4),grant(3)],
    Array.from({length:26},(_,index)=>grant(index+10)),
  ])await assert.rejects(fixture({rows}).render());
  await assert.rejects(fixture({rows:[grant(3)]}).render({after:id(3)}),/Unexpected transport supervisor grant order/);
});


function firstLocator(html:string) {
  const locator=html.match(/review=([A-Za-z0-9_.-]+)/)?.[1];
  assert.ok(locator);
  return locator;
}
async function review(f:ReturnType<typeof fixture>,after?:string){
  const location=firstLocator(await f.render(after?{after}:{}));
  const html=await f.render({...(after?{after}:{}),review:location});
  assert.ok(f.ticket);
  return {location,ticket:f.ticket,html};
}

test('only deliberate separately rendered review can send one exact inactive grant confirmation',async()=>{
  const f=fixture();
  const first=await f.render();
  assert.doesNotMatch(first,/Revoke route grant|Confirm revocation of this exact route grant/);
  assert.ok(!first.includes(id(3)));
  const after=id(2);
  const {location,ticket,html}=await review(f,after);
  assert.match(html,/Review route grant revocation/);
  assert.match(html,/selected route grant for <bdi>synthetic-account-3/);
  assert.match(html,/Confirm revocation of this exact route grant/);
  assert.ok(!html.includes(id(3)));
  f.calls.length=0;
  const locatorIsNotConfirmation=await f.act(location);
  assert.equal(locatorIsNotConfirmation.kind,'stale');
  assert.deepEqual(f.calls,[directory]);
  f.calls.length=0;
  assert.deepEqual(await f.act(ticket),{kind:'confirmed',message:'This route supervisor grant is no longer active.'});
  assert.deepEqual(f.calls,[directory,endpoint+'?limit=25&after='+after,exactRevoke]);
  assert.equal((await f.act(ticket)).kind,'stale');
  assert.deepEqual(f.writes,[exactRevoke]);
});

test('wrong route, changed session, wrong page, or broad management alone never authorize revocation',async()=>{
  const f=fixture();
  const {location,ticket}=await review(f);
  f.calls.length=0;
  assert.equal((await f.act(ticket,form(),school,id(8))).kind,'stale');
  assert.deepEqual(f.calls,[directory]);
  f.state.token='different-synthetic-session';
  assert.equal((await f.act(ticket)).kind,'stale');
  f.state.token=actor;
  f.state.permissions=['transport.routes.manage','transport.routes.assigned'];
  assert.equal((await f.act(ticket)).kind,'stale');
  assert.deepEqual(f.calls,[directory,directory,directory]);
  f.state.permissions=[TRANSPORT_SUPERVISORS_MANAGE];
  const count=f.formCount;
  const wrongPage=await f.render({after:id(2),review:location});
  assert.match(wrongPage,/selected grant is not available on this page/);
  assert.equal(f.formCount,count);
  const incorrectAudience=await f.render({review:ticket});
  assert.match(incorrectAudience,/selected grant is not available on this page/);
  assert.equal(f.formCount,count);
  assert.deepEqual(f.writes,[]);
});

test('invalid confirmation and current subject or authority loss leave the grant untouched',async()=>{
  const f=fixture();
  const {ticket}=await review(f);
  f.calls.length=0;
  f.state.origin='https://different.invalid';
  assert.equal((await f.act(ticket)).kind,'invalid');
  f.state.origin=appOrigin;
  const double=form();
  double.append('confirmed','yes');
  assert.equal((await f.act(ticket,double)).kind,'invalid');
  assert.equal((await f.act(ticket,form('no'))).kind,'invalid');
  assert.deepEqual(f.calls,[]);
  f.state.rows=[grant(3,'changed synthetic account')];
  assert.equal((await f.act(ticket)).kind,'stale');
  f.state.status=403;
  const staleResult=await f.act(ticket);
  assert.equal(staleResult.kind,'stale');
  assert.doesNotMatch(staleResult.message,/changed synthetic account|synthetic-account-3/);
  assert.deepEqual(f.writes,[]);
});

test('a failed or uncorroborated revoke never reports success or automatically writes again',async()=>{
  for(const status of [403,409,503]){
    const f=fixture();
    const {ticket}=await review(f);
    f.state.putStatus=status;
    const result=await f.act(ticket);
    assert.equal(result.kind,status===503?'uncertain':'stale');
    assert.deepEqual(f.writes,[exactRevoke]);
    assert.doesNotMatch(result.message,/synthetic-account-3/);
  }
  for(const receipt of [
    {...grant(3),active:true},
    {...grant(4),active:false},
    {...grant(3,'different receipt subject'),active:false},
    {...grant(3),active:false,unexpected:'x'},
  ]){
    const f=fixture();
    const {ticket}=await review(f);
    f.state.receipt=receipt;
    const result=await f.act(ticket);
    assert.equal(result.kind,'uncertain');
    assert.match(result.message,/No automatic retry/);
    assert.deepEqual(f.writes,[exactRevoke]);
  }
});
