import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {test} from 'node:test';
import {compileFunction} from 'node:vm';
import {renderToStaticMarkup} from 'react-dom/server';
import ts from 'typescript';
import * as campus from '../lib/campus-directory-contracts.ts';
import * as review from '../lib/campus-directory-review.ts';
const external=createRequire(import.meta.url);
function load<T>(path:string,deps:Record<string,unknown>){
  const source=new URL(path,import.meta.url);
  const {outputText,diagnostics}=ts.transpileModule(readFileSync(source,'utf8'),{fileName:source.pathname,reportDiagnostics:true,
    compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022}});
  assert.deepEqual(diagnostics,[]);const exports={} as T;
  compileFunction(outputText,['require','exports'])((name:string)=>{assert.ok(Object.hasOwn(deps,name),'Unexpected dependency: '+name);return deps[name];},exports);
  return exports;
}
const school='8eca3aac-9850-4a0f-a905-623427775c4c',id='8eca3aac-9850-4a0f-a905-623427775c4d';
const endpoint='/api/v1/schools/'+school+'/campuses',observation=endpoint+'/creation/observation',
  key=Buffer.alloc(32,123),origin='https://eduverse.example',proposal={code:'EXACT_SITE',label:'Neutral synthetic site'};
const propsSchool={id:school,displayName:'Synthetic School'},both=[campus.CAMPUS_DIRECTORY_READ,campus.CAMPUS_DIRECTORY_MANAGE];
class ApiError extends Error{readonly status:number;constructor(status:number){super('Synthetic response');this.status=status}}
type Options={createStatus?:number;createSuccess?:boolean;manageOnly?:boolean;observe?:()=>Response;
  lateGrant?:boolean;lateBearer?:boolean;lateCookie?:boolean;duplicateMember?:boolean;};
function fixture(options:Options={}){
  let bearer='synthetic-bearer',cookie='synthetic-cookie',currentOrigin=origin,grants=options.manageOnly?[both[1]]:both.slice();
  let seen=false;
  const calls:{path:string;method:string;body?:unknown}[]=[];
  const api={
    ApiError,
    memberships:async(_token:string,settings?:unknown)=>{
      if(seen||settings!==undefined)assert.deepEqual(settings,{requireCompleteResponse:true});
      const item={...propsSchool,permissions:grants};
      return settings&&options.duplicateMember?[item,item]:[item];
    },
    async response(path:string,token:string,body?:unknown,method='GET'){
      assert.equal(token,bearer);calls.push({path,method,body});
      const headers={'cache-control':'no-store'};
      if(path===endpoint+'/capabilities')return Response.json({canRead:grants.includes(both[0]),canManage:grants.includes(both[1])},{headers});
      assert.equal(method,'POST');assert.deepEqual(body,proposal);
      if(path===endpoint){
        if(options.createSuccess)return Response.json({id,revision:0},{status:201,headers});
        if(options.createStatus)throw new ApiError(options.createStatus);
        throw Error('Synthetic response lost after invocation');
      }
      assert.equal(path,observation);seen=true;
      if(options.lateGrant)grants=[both[1]];
      if(options.lateBearer)bearer='rotated';
      if(options.lateCookie)cookie='rotated-cookie';
      return options.observe?.()??Response.json({id,revision:0},{headers});
    },
  };
  const auth={sessionToken:async()=>bearer,key:()=>key,appOrigin:()=>origin,cookieName:()=> 'fixture'};
  const campusApi=load<typeof import('../lib/campus-directory-api.ts')>('../lib/campus-directory-api.ts',{'server-only':{},'./api':api,'./campus-directory-contracts':campus});
  const root='../app/workspace/[schoolId]/campuses/';
  const access=load<typeof import('../app/workspace/[schoolId]/campuses/access.ts')>(root+'access.ts',{
    'server-only':{},'next/navigation':{notFound:()=>{throw Error('fixture-not-found');}},'next/headers':{cookies:async()=>({get:()=>({value:cookie})})},
    '../../../../lib/academic-view':{},'../../../../lib/api':api,'../../../../lib/auth':auth,
    '../../../../lib/campus-directory-api':campusApi,'../../../../lib/campus-directory-contracts':campus,'../../../../lib/campus-directory-review':review,
  });
  const actions=load<typeof import('../app/workspace/[schoolId]/campuses/actions.ts')>(root+'actions.ts',{
    'next/headers':{headers:async()=>new Headers({origin:currentOrigin})},'../../../../lib/api':api,'../../../../lib/auth':auth,
    '../../../../lib/campus-directory-api':campusApi,'../../../../lib/campus-directory-contracts':campus,'../../../../lib/campus-directory-review':review,'./access':access,
  });
  const form=()=>{const f=new FormData();f.set('confirm','yes');f.set('code',proposal.code);f.set('label',proposal.label);return f;};
  const ticket=()=>access.campusReviewTicket(school,propsSchool.displayName,null);
  async function create(){return actions.saveReviewedCampus('create',await ticket(),form());}
  const creationCount=()=>calls.filter(c=>c.path===endpoint&&c.method==='POST').length;
  const observationCount=()=>calls.filter(c=>c.path===observation).length;
  async function uncertain(){const r=await create();assert.equal(r.kind,'uncertain');assert.ok(r.observationTicket);return r.observationTicket;}
  return {calls,actions,creationCount,observationCount,create,uncertain,ticket,form,root,
    rotate:()=>{bearer='rotated';},changeCookie:()=>{cookie='new-cookie';},revoke:()=>{grants=[both[1]];},foreignOrigin:()=>{currentOrigin='https://elsewhere.invalid';}};
}
test('ambiguous exact create emits an opaque session-bound observation without automatic request',async()=>{
  const f=fixture(),ticket=await f.uncertain();
  assert.doesNotMatch(ticket,/EXACT_SITE|Neutral synthetic|synthetic-bearer/);
  assert.equal(f.creationCount(),1);assert.equal(f.observationCount(),0);
  const result=await f.actions.checkReviewedCampusCreation(ticket);
  assert.equal(result.kind,'observed');assert.equal(result.receipt,undefined);assert.equal(result.createdCampusPath,undefined);
  assert.deepEqual(result.observedCampus,{id,revision:0});assert.equal(result.observedCampusPath,campus.campusPath(school,id));
  assert.match(result.message??'',/does not establish which request created it/);
  assert.equal(f.creationCount(),1);assert.equal(f.observationCount(),1);
});
test('confirmed create, manage-only uncertain create and definitive conflict never issue observation ticket',async()=>{
  for(const [o,kind] of [[{createSuccess:true},'saved'],[{manageOnly:true},'uncertain'],[{createStatus:409},'stale']] as const){
    const f=fixture(o);const r=await f.create();assert.equal(r.kind,kind);assert.equal(r.observationTicket,undefined);
    assert.equal(f.creationCount(),1);assert.equal(f.observationCount(),0);
  }
});
for(const [name,change] of [['bearer', (f:ReturnType<typeof fixture>)=>f.rotate()],['cookie',(f:ReturnType<typeof fixture>)=>f.changeCookie()],
  ['grant',(f:ReturnType<typeof fixture>)=>f.revoke()],['origin',(f:ReturnType<typeof fixture>)=>f.foreignOrigin()]] as const){
  test('changed '+name+' blocks exact read-only observation',async()=>{
    const f=fixture(),ticket=await f.uncertain();change(f);const r=await f.actions.checkReviewedCampusCreation(ticket);
    assert.equal(r.kind,'uncertain');assert.equal(r.observedCampus,undefined);assert.equal(r.observationTicket,undefined);
    assert.equal(f.creationCount(),1);assert.equal(f.observationCount(),0);
  });
}
test('original creation review and arbitrary ticket cannot become an observation',async()=>{
  const f=fixture();for(const ticket of ['not-a-ticket',await f.ticket()]){
    const r=await f.actions.checkReviewedCampusCreation(ticket);assert.equal(r.kind,'uncertain');assert.equal(r.observedCampus,undefined);
  }
  assert.equal(f.creationCount(),0);assert.equal(f.observationCount(),0);
});
test('ambiguous membership inventory denies observation before dispatch',async()=>{
  const f=fixture({duplicateMember:true}),ticket=await f.uncertain();const r=await f.actions.checkReviewedCampusCreation(ticket);
  assert.equal(r.kind,'uncertain');assert.equal(f.creationCount(),1);assert.equal(f.observationCount(),0);
});
for(const [name,options] of Object.entries({lateGrant:{lateGrant:true},lateBearer:{lateBearer:true},lateCookie:{lateCookie:true}})){
  test(name+' after observation clears exact receipt and link',async()=>{
    const f=fixture(options),ticket=await f.uncertain();const r=await f.actions.checkReviewedCampusCreation(ticket);
    assert.equal(r.kind,'uncertain');assert.equal(r.observedCampus,undefined);assert.equal(r.observedCampusPath,undefined);
    assert.equal(f.creationCount(),1);assert.equal(f.observationCount(),1);
  });
}
const noStore={'content-type':'application/json','cache-control':'no-store'};
for(const [name,observe] of Object.entries({
  absent:()=>{throw new ApiError(404);},extra:()=>Response.json({id,revision:0,extra:true},{headers:noStore}),
  duplicate:()=>new Response('{"id":"'+id+'","revision":0,"revision":0}',{headers:noStore}),
  wrongRevision:()=>Response.json({id,revision:1},{headers:noStore}),encodedRevision:()=>new Response('{"id":"'+id+'","revision":0.0}',{headers:noStore}),
  partial:()=>Response.json({id,revision:0},{status:206,headers:noStore}),
  cache:()=>Response.json({id,revision:0}),wrongType:()=>new Response('{"id":"'+id+'","revision":0}',{headers:{...noStore,'content-type':'text/plain'}}),
})){
  test(name+' response remains neutral; no repeated create or causal receipt',async()=>{
    const f=fixture({observe}),ticket=await f.uncertain();const r=await f.actions.checkReviewedCampusCreation(ticket);
    assert.equal(r.kind,'uncertain');assert.equal(r.receipt,undefined);assert.equal(r.observedCampus,undefined);assert.equal(r.observationTicket,undefined);
    assert.match(r.message??'',/does not establish whether/);
    assert.equal(f.creationCount(),1);assert.equal(f.observationCount(),1);
  });
}
test('locked editor offers a separate explicit read-only check and cannot resubmit from uncertain review',async()=>{
  const f=fixture();type Result=import('../app/workspace/[schoolId]/campuses/actions.ts').CampusResult;
  type Submit=(prior:Result,form:FormData)=>Promise<Result>;let submit:Submit|undefined,result:Result={kind:'idle'},i=0;
  const editor=load<typeof import('../app/workspace/[schoolId]/campuses/campus-controls.tsx')>(f.root+'campus-controls.tsx',{
    'react/jsx-runtime':external('react/jsx-runtime'),'../homework/homework.module.css':{},'../../../../lib/campus-directory-contracts':campus,'./actions':f.actions,
    react:{useSyncExternalStore:()=>{i=0;return true;},useState:()=>[[proposal.code,proposal.label,'create',true][i++],()=>{}],
      useActionState:(callback:Submit)=>{submit=callback;return [result,()=>{},false];}},
  });
  const props={schoolName:propsSchool.displayName,returnPath:campus.campusPath(school),ticket:await f.ticket()};
  const render=()=>renderToStaticMarkup(editor.ReviewedCampusEditor(props));render();assert.ok(submit);
  result=await submit(result,f.form());assert.equal(result.kind,'uncertain');
  const locked=render();assert.match(locked,/Check exact initial campus without creating/);assert.match(locked,/<fieldset[^>]*disabled=""/);
  result=await submit!(result,f.form());assert.equal(result.kind,'uncertain');assert.equal(f.creationCount(),1);assert.equal(f.observationCount(),0);
  const check=new FormData();check.set('observe','yes');result=await submit!(result,check);assert.equal(result.kind,'observed');
  assert.match(render(),/Open observed campus/);assert.doesNotMatch(render(),/Open created campus|Check exact initial campus without creating/);
  assert.equal(f.creationCount(),1);assert.equal(f.observationCount(),1);
});
