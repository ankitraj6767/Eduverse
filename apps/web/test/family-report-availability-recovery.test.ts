import assert from 'node:assert/strict';
import {randomBytes} from 'node:crypto';
import {readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {resolve} from 'node:path';
import test, {type TestContext} from 'node:test';
import {fileURLToPath} from 'node:url';
import {compileFunction} from 'node:vm';
import ts from 'typescript';
import * as contracts from '../lib/family-report-availability-contracts.ts';
import * as ticket from '../lib/family-report-availability-ticket.ts';
import * as crypto from '../lib/session-crypto.ts';

const root=fileURLToPath(new URL('..',import.meta.url));
const external=createRequire(import.meta.url);
const id=(n:number)=>'fd070000-0000-4000-8000-'+String(n).padStart(12,'0');
const scope={mode:'children',schoolId:id(1),child:id(2)} as const;
const row={yearId:id(3),termId:id(4),version:1};
const path=contracts.reportAvailabilityApiPath(scope);
const web='https://eduverse.invalid',api='https://api.eduverse.invalid',token='opaque-test-token';

function load<T>(entry:string, deps:Record<string,unknown>){
  const filename=resolve(root,entry);
  const {outputText,diagnostics}=ts.transpileModule(readFileSync(filename,'utf8'),{
    fileName:filename,reportDiagnostics:true,compilerOptions:{module:ts.ModuleKind.CommonJS,target:ts.ScriptTarget.ES2022},
  });
  assert.deepEqual(diagnostics,[]);
  const implementation={};
  compileFunction(outputText,['require','exports'])((name:string)=>{
    if(Object.hasOwn(deps,name))return deps[name];
    if(name==='zod')return external(name);
    throw Error('Unexpected report recovery dependency.');
  },implementation);
  return implementation as T;
}

async function harness(t:TestContext,replies:Response[]){
  const key=randomBytes(32),calls:string[]=[];
  const env={EDUVERSE_WEB_ORIGIN:web,EDUVERSE_API_ORIGIN:api,EDUVERSE_SESSION_KEY:key.toString('base64url')};
  const old=Object.fromEntries(Object.keys(env).map(name=>[name,process.env[name]]));
  Object.assign(process.env,env);
  t.after(()=>{for(const [name,value] of Object.entries(old)){if(value===undefined)delete process.env[name];else process.env[name]=value;}});
  let origin=web,cookie:string|undefined;
  const headers={async headers(){return new Headers({origin});},async cookies(){
    return {get:(name:string)=>name==='__Host-eduverse-session'&&cookie?{value:cookie}:undefined};
  }};
  const auth=load<typeof import('../lib/auth.ts')>('lib/auth.ts',{
    'server-only':{},'next/headers':headers,'openid-client':{},'./session-crypto':crypto,
  });
  assert.equal(auth.cookieName('session'),'__Host-eduverse-session');
  const authSession=load<typeof import('../lib/family-report-availability-session.ts')>('lib/family-report-availability-session.ts',{
    'server-only':{},'next/headers':headers,'./auth':auth,'./session-crypto':crypto,'./family-report-availability-ticket':ticket,
  });
  const http=load<typeof import('../lib/api.ts')>('lib/api.ts',{
    'server-only':{},'./member-contracts':{},'./attendance-contracts':{},'./contracts':{},
  });
  const transport=load<typeof import('../lib/family-report-availability-api.ts')>('lib/family-report-availability-api.ts',{
    'server-only':{},'./api':http,'./family-report-availability-contracts':contracts,
  });
  const action=load<typeof import('../app/workspace/[schoolId]/my-report-cards/availability-action.ts')>(
    'app/workspace/[schoolId]/my-report-cards/availability-action.ts',{
      'next/headers':headers,'../../../../lib/auth':auth,'../../../../lib/family-report-availability-api':transport,
      '../../../../lib/family-report-availability-session':authSession,'../../../../lib/family-report-availability-ticket':ticket,
    });
  t.mock.method(globalThis,'fetch',async(input:URL, config:RequestInit)=>{
    calls.push(input.href);
    assert.equal(input.href,api+path);
    assert.equal(config.method,'GET');
    assert.equal(config.cache,'no-store');
    assert.equal(config.redirect,'error');
    assert.equal(config.body,undefined);
    assert.equal(new Headers(config.headers).get('authorization'),'Bearer '+token);
    const reply=replies[calls.length-1];
    assert.ok(reply,'Unexpected repeat fetch');
    return reply;
  });
  const click=(proof:string,fields=new FormData())=>action.viewReportAvailability(proof,{kind:'available'},fields);
  const newCookie=()=>crypto.seal({accessToken:token},'session',60,key);
  const seal=(value:string)=>ticket.sealReportAvailability(key,ticket.reportAvailabilitySessionBinding(value),scope);
  return {calls,click,newCookie,seal,setCookie:(value:string|undefined)=>{cookie=value;},setOrigin:(value:string)=>{origin=value;}};
}

test('a failed report availability check is neutral and only an explicit repeat reads the same selected child',async t=>{
  const h=await harness(t,[new Response('unavailable',{status:503}),
    Response.json([row],{headers:{'cache-control':'no-store'}})]);
  const cookie=await h.newCookie();h.setCookie(cookie);
  const proof=await h.seal(cookie);
  const fields=new FormData();fields.set('child',id(9));fields.set('mode','student');
  assert.deepEqual(await h.click(proof,fields),{kind:'unavailable'});
  assert.deepEqual(h.calls,[api+path]);
  assert.deepEqual(await h.click(proof),{kind:'available'});
  assert.deepEqual(h.calls,[api+path,api+path]);
});

test('missing or replaced session and foreign origin cannot reuse the selected-child check',async t=>{
  const h=await harness(t,[Response.json([],{headers:{'cache-control':'no-store'}})]);
  const first=await h.newCookie(),second=await h.newCookie();
  assert.notEqual(first,second);
  const prior=await h.seal(first);
  assert.deepEqual(await h.click(prior),{kind:'unavailable'});
  h.setCookie(second);
  assert.deepEqual(await h.click(prior),{kind:'unavailable'});
  const current=await h.seal(second);
  h.setOrigin('https://outside.invalid');
  assert.deepEqual(await h.click(current),{kind:'unavailable'});
  assert.deepEqual(h.calls,[]);
  h.setOrigin(web);
  assert.deepEqual(await h.click(current),{kind:'none'});
  assert.deepEqual(h.calls,[api+path]);
});
