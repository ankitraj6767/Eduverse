import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { test } from 'node:test';
import { compileFunction } from 'node:vm';
import ts from 'typescript';
import { applicantReceiptCheckPath, applicantSignInView, formRoute, verifiedApplicantStatusPath } from '../lib/applicant-contracts.ts';
import { schoolJoinPath, joinSchoolId } from '../lib/invitation-join-contracts.ts';
import { flowSchema, seal, sessionSchema, unseal } from '../lib/session-crypto.ts';

const origin = 'https://synthetic.eduverse.example';
const callbackUrl = origin + '/auth/callback';
const state = 's'.repeat(32), nonce = 'n'.repeat(32), verifier = 'v'.repeat(48);
const secret = Buffer.alloc(32, 0x35);
const applicant = {slug:'historical-school',formKey:'past-cycle'};
const generic = '/schools/historical-school/apply/past-cycle';
const exact = generic + '/status';
const sealedScope = {verifier,state,nonce,join:false,application:{...applicant,view:'verified-status'}};
const values = 'applySchool=historical-school&applyForm=past-cycle';
const external = createRequire(import.meta.url);

class ResponseStub extends Response {
  cookies = new Map<string,string>();
  static redirect(url:string|URL, status=302) {
    return new ResponseStub(null,{status,headers:{Location:String(url)}});
  }
}
type RequestStub = { headers:Headers; nextUrl:URL; cookies:{get:(name:string)=>{value:string}|undefined} };

function fixture({oneUseCode=false}={}) {
  const calls:string[] = [];
  let codeConsumed=false;
  const mockOidc = {
    randomPKCECodeVerifier:()=>verifier,randomState:()=>state,randomNonce:()=>nonce,
    buildAuthorizationUrl:(_config:unknown, params:Record<string,string>)=>{
      const url=new URL('https://provider.example/authorize');
      for (const [key,value] of Object.entries(params)) url.searchParams.set(key,value);
      return url;
    },
    calculatePKCECodeChallenge:async()=> 'synthetic-challenge',
    authorizationCodeGrant:async(
      _config:unknown, url:URL, flow:{pkceCodeVerifier:string;expectedState:string;expectedNonce:string},
    )=>{
      calls.push('grant');
      assert.equal(url.origin+url.pathname,callbackUrl);
      assert.deepEqual(flow,{pkceCodeVerifier:verifier,expectedState:state,expectedNonce:nonce});
      if(url.searchParams.get('state')!==state)throw new Error('mismatched state');
      if(oneUseCode&&codeConsumed)throw new Error('used synthetic authorization code');
      codeConsumed=true;
      return {access_token:'synthetic-token',token_type:'bearer',expires_in:120};
    },
  };
  const auth = {
    appOrigin:()=>origin,callbackUrl:()=>callbackUrl,cookieName:(name:string)=>name,cookieOptions:()=>({}),
    key:()=>secret, flowTtl:()=>300, sessionTtl:()=>120, oidcConfig:async()=>{calls.push('config');return {};},
    readFlow:(value?:string)=>unseal(value,'flow',secret,flowSchema),
  };
  function load(file:string) {
    const url=new URL('../app/auth/'+file+'/route.ts',import.meta.url);
    const {outputText,diagnostics}=ts.transpileModule(readFileSync(url,'utf8'),{
      fileName:'route.ts',reportDiagnostics:true,compilerOptions:{
        module:ts.ModuleKind.CommonJS,target:ts.ScriptTarget.ES2022,ignoreDeprecations:'6.0',
      },
    });
    assert.deepEqual(diagnostics,[]);
    const module={exports:{}};
    compileFunction(outputText,['require','module','exports'])( (specifier:string):unknown=>{
      if(specifier==='openid-client')return mockOidc;
      if(specifier==='next/server')return {NextResponse:ResponseStub};
      if(specifier.endsWith('/auth'))return auth;
      if(specifier.endsWith('/applicant-contracts'))return {applicantReceiptCheckPath,applicantSignInView,formRoute,verifiedApplicantStatusPath};
      if(specifier.endsWith('/invitation-join-contracts'))return {schoolJoinPath,joinSchoolId};
      if(specifier.endsWith('/session-crypto'))return {seal};
      return external(specifier);
    },module,module.exports);
    return module.exports as Record<string,(req:RequestStub)=>Promise<ResponseStub>>;
  }
  const login=load('login').POST, callback=load('callback').GET;
  return {calls,
    start:(query:string, from=origin)=>login({
      headers:new Headers({origin:from}),nextUrl:new URL('/auth/login?'+query,origin),cookies:{get:()=>undefined},
    }),
    finish:(cookie:string|undefined, returnedState=state)=>callback({
      headers:new Headers(),nextUrl:new URL('/auth/callback?code=synthetic&state='+returnedState,origin),
      cookies:{get:(name)=>name==='flow'&&cookie!==undefined ? {value:cookie}:undefined},
    }),
  };
}

test('historical status bookmark uses existing verified sign-in and returns to exact status, not the application form',async()=>{
  const page=readFileSync(new URL('../app/schools/[slug]/apply/[formKey]/status/page.tsx',import.meta.url),'utf8');
  assert.match(page,/applyView:'verified-status'/);
  assert.match(page,/referrer:\s*'same-origin'/);
  const f=fixture();
  const started=await f.start(values+'&applyView=verified-status');
  assert.equal(started.status,303);
  assert.equal(new URL(started.headers.get('Location')!).searchParams.get('scope'),'openid email');
  const flow=started.cookies.get('flow')!;
  assert.deepEqual((await unseal(flow,'flow',secret,flowSchema))?.application,sealedScope.application);
  const resumed=await f.finish(flow);
  assert.equal(resumed.status,303);
  assert.equal(resumed.headers.get('Location'),origin+exact);
  assert.equal(resumed.cookies.get('flow'),'');
  assert.equal((await unseal(resumed.cookies.get('session'),'session',secret,sessionSchema))?.accessToken,'synthetic-token');
  assert.deepEqual(f.calls,['config','config','grant']);
});

test('general application still returns to form, and the callback ignores caller target paths',async()=>{
  const f=fixture();
  const start=await f.start(values+'&next=https://other.example');
  assert.equal((await f.finish(start.cookies.get('flow')!)).headers.get('Location'),origin+generic);
  const legacy=await seal({...sealedScope,application:applicant},'flow',300,secret);
  assert.equal((await f.finish(legacy)).headers.get('Location'),origin+generic);
});

test('wrong origin or malformed, duplicate, cross-intent status resumes stop before OIDC',async()=>{
  const f=fixture();
  assert.equal((await f.start(values+'&applyView=verified-status','https://wrong.example')).status,403);
  assert.equal((await f.start(values+'&applyView=verified-status','null')).status,403);
  for(const query of [
    values+'&applyView=https%3A%2F%2Fother.example',
    values+'&applyView=verified-status&applyView=verified-status',
    values+'&applyView=receipt-check&applyView=verified-status',
    values+'&applyView=receipt-check&applySchool=another-school',
    values+'&applyView=receipt-check&join=1',
    values+'&applyView=verified-status&applySchool=another-school',
    values+'&applyView=verified-status&applyForm=another-form',
    values+'&applyView=verified-status&join=1',
    'applySchool=historical-school&applyView=verified-status',
    'applySchool=%2F%2Fother.example&applyForm=past-cycle&applyView=verified-status',
  ]){
    const denied=await f.start(query);
    assert.equal(denied.status,400);
    assert.equal(denied.cookies.has('flow'),false);
  }
  assert.deepEqual(f.calls,[]);
});

test('callback rejects altered or invalid signed flows, and does not create a session on a wrong state',async()=>{
  const f=fixture(), valid=await seal(sealedScope,'flow',300,secret);
  const parts=valid.split('.');
  parts[3]=(parts[3][0]==='A'?'B':'A')+parts[3].slice(1);
  const badView=await seal({...sealedScope,application:{...applicant,view:'/workspace'}},'flow',300,secret);
  const badMixed=await seal({...sealedScope,join:true},'flow',300,secret);
  for(const [cookie, returnedState] of [[parts.join('.'),state],[badView,state],[badMixed,state],[valid,'bad-state']]){
    const denied=await f.finish(cookie,returnedState);
    assert.equal(denied.headers.get('Location'),origin+'/workspace?signin=failed');
    assert.equal(denied.cookies.get('flow'),'');
    assert.equal(denied.cookies.has('session'),false);
  }
  assert.deepEqual(f.calls,['config','grant']);
});

test('receipt-only sign-in flow seals and resumes the same exact receipt check, not intake',async()=>{
  const f=fixture();
  const started=await f.start(values+'&applyView=receipt-check&next=https://other.example');
  assert.equal(started.status,303);
  assert.equal(new URL(started.headers.get('Location')!).searchParams.get('scope'),'openid email');
  const flow=started.cookies.get('flow')!;
  assert.deepEqual((await unseal(flow,'flow',secret,flowSchema))?.application,{...applicant,view:'receipt-check'});
  const resumed=await f.finish(flow);
  assert.equal(resumed.headers.get('Location'),origin+applicantReceiptCheckPath(applicant));
  assert.equal(resumed.cookies.get('flow'),'');
});

test('receipt-only return denies absent, expired or wrong-state resumes and an already consumed code',async()=>{
  const f=fixture({oneUseCode:true});
  const start=await f.start(values+'&applyView=receipt-check');
  const cookie=start.cookies.get('flow')!;
  const expired=await seal({...sealedScope,application:{...applicant,view:'receipt-check'}},'flow',-60,secret);
  const failure=(reply:ResponseStub)=>{
    assert.equal(reply.headers.get('Location'),origin+'/workspace?signin=failed');
    assert.equal(reply.cookies.get('flow'),'');
    assert.equal(reply.cookies.has('session'),false);
  };
  failure(await f.finish(undefined));
  failure(await f.finish(expired));
  assert.deepEqual(f.calls,['config']);
  failure(await f.finish(cookie,''));
  assert.deepEqual(f.calls,['config','config','grant']);
  const accepted=await f.finish(cookie);
  assert.equal(accepted.headers.get('Location'),origin+applicantReceiptCheckPath(applicant));
  assert.equal(accepted.cookies.get('flow'),'');
  failure(await f.finish(undefined));
  // Even an old retained flow cannot resume once the provider has consumed the code.
  failure(await f.finish(cookie));
  assert.deepEqual(f.calls,['config','config','grant','config','grant','config','grant']);
});
