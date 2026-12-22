import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { dirname, resolve } from 'node:path';
import { test } from 'node:test';
import { fileURLToPath } from 'node:url';
import { compileFunction } from 'node:vm';
import { createElement, type ReactNode } from 'react';
import { renderToStaticMarkup } from 'react-dom/server';
import ts from 'typescript';

const web = fileURLToPath(new URL('../', import.meta.url));
const requireExternal = createRequire(import.meta.url);
const school = 'cedar-school';
const formKey = 'grade-five';
const token = 'fictional-owner';
const brandPath = '/api/v1/public/schools/' + school;
const cataloguePath = brandPath + '/admission-forms';
const formPath = cataloguePath + '/' + formKey;
const mine = formPath + '/my-application';
const context = mine + '/cancellation';
const cancelPath = '/schools/' + school + '/apply/' + formKey + '/cancel';
const reference = 'APP-' + 'A'.repeat(32);
const receipt = {reference,outcome:'ADMITTED',submittedAt:'2026-01-01T00:00:00Z'};
const form = {formKey,title:'Grade Five Admission',guidance:'Help with new admissions',questions:[]};
const notFound = new Error('Synthetic not-found boundary');
const formControl = 'TEST: applicant form';
const schoolBrand = {slug:school,displayName:'Fixture Public School',brandColor:'#112244',timezone:'Asia/Kolkata',locale:'en-IN'};
type Fixture = {
  session?: string | null;
  publicReply?: number | object | Error;
  catalogueReply?: number | object | Error;
  brandReply?: number | object | Error;
  ownReply?: number | object | Error;
  cancelReply?: number | object | Error;
};
function fixture(options: Fixture = {}, root = web) {
  const received: Array<[string, string | null]> = [];
  const modules = new Map<string, Record<string, unknown>>();
  const fetchFixture: typeof fetch = async (input, init) => {
    assert.ok(input instanceof URL);
    assert.equal(input.origin, 'http://127.0.0.1:8080');
    assert.ok(init);
    assert.equal(init.method,'GET');
    assert.equal(init.cache,'no-store');
    assert.equal(init.redirect,'error');
    const authorization = new Headers(init.headers).get('Authorization');
    received.push([input.pathname,authorization]);
    const value = input.pathname === formPath
      ? options.publicReply ?? form
      : input.pathname === mine
        ? options.ownReply ?? (authorization === 'Bearer ' + token ? receipt : 404)
        : input.pathname === context
          ? options.cancelReply ?? {outcome:'OPEN',revision:3,canCancel:true}
          : input.pathname === cataloguePath ? options.catalogueReply ?? 404
          : input.pathname === brandPath ? options.brandReply ?? 404 : 404;
    if (value instanceof Error) throw value;
    if (value instanceof Response) return value;
    if (typeof value === 'number') return new Response('Untrusted upstream body', {status:value});
    return Response.json(value);
  };

  // Actual route and API/contract source; Next bindings, account session and
  // network are controlled. The untouched client form stands in as a marker.
  function load(file: string): Record<string, unknown> {
    const prior=modules.get(file);
    if(prior) return prior;
    const transpiled = ts.transpileModule(readFileSync(file,'utf8'),{
      fileName:file, reportDiagnostics:true,
      compilerOptions:{ module:ts.ModuleKind.CommonJS, jsx:ts.JsxEmit.ReactJSX, target:ts.ScriptTarget.ES2022,
        esModuleInterop:true, ignoreDeprecations:'6.0' },
    });
    assert.deepEqual(transpiled.diagnostics, []);
    const module = {exports:{}};
    modules.set(file,module.exports);
    const requireSource = (path: string): unknown => {
      if(path==='server-only') return {};
      if(path==='next/navigation') return {notFound:()=>{throw notFound}};
      if(path==='next/link') return ({children,...attributes}:{children?:ReactNode;href:string})=>createElement('a',attributes,children);
      if(path.endsWith('/lib/auth')) return {sessionToken:async()=>options.session===undefined?token:options.session};
      if(path==='./form') return {ApplicantForm:()=>createElement('p',null,formControl)};
      if(!path.startsWith('.')) return requireExternal(path);
      const local=resolve(dirname(file),path);
      if(local.endsWith('.ts')) return load(local);
      try {return load(local+'.ts')}
      catch(error){
        if((error as NodeJS.ErrnoException).code==='ENOENT'&&(error as NodeJS.ErrnoException).path===local+'.ts') return load(local+'.tsx');
        throw error;
      }
    };
    compileFunction(transpiled.outputText,['require','module','exports','fetch','process'],{filename:file})(
      requireSource,module,module.exports,fetchFixture,{env:{EDUVERSE_API_ORIGIN:'http://127.0.0.1:8080'}},
    );
    return module.exports;
  }
  const route = load(resolve(root,'app/schools/[slug]/apply/[formKey]/page.tsx')) as {
    default:(props:{params:Promise<{slug:string;formKey:string}>})=>Promise<ReactNode>;
    metadata:{robots:{index:boolean;follow:boolean}};
  };
  return {
    received, metadata:route.metadata,
    async render(lookupSchool=school,lookupForm=formKey){
      return renderToStaticMarkup(await route.default({params:Promise.resolve({slug:lookupSchool,formKey:lookupForm})}));
    },
  };
}
const ownReads = [[formPath,null],[mine,'Bearer '+token]];

test('real public 503 and typed timeout preserve an exact signed receipt without extra lookup or form', async()=>{
  for(const publicReply of [503,new DOMException('Synthetic response signal','TimeoutError')]){
    const target=fixture({publicReply});
    const html=await target.render();
    assert.match(html,/<h1>Your school application<\/h1>/);
    assert.match(html,/Approved/);
    assert.match(html,new RegExp(reference));
    assert.doesNotMatch(html,/Untrusted upstream body|TEST: applicant form|Help with new admissions|not currently accepting/);
    assert.deepEqual(target.received,ownReads);
    assert.deepEqual(target.metadata.robots,{index:false,follow:false});
  }
});
test('anonymous exact-form outage offers one manual retry only after fresh exact public-school verification',async()=>{
  for(const publicReply of [502,503,504,new DOMException('Private fixture deadline','TimeoutError'),
    Response.json(form,{status:202}),Response.json(form,{headers:{'Content-Range':'items 0-1/2'}})]){
    const target=fixture({session:null,publicReply,brandReply:schoolBrand});
    const html=await target.render();
    assert.match(html,/Application form temporarily unavailable/);
    assert.match(html,/No application details were opened or submitted/);
    assert.ok(html.includes('href="/schools/'+school+'/apply/'+formKey+'">Check the form again</a>'));
    assert.doesNotMatch(html,/TEST: applicant form|Sign in to apply|Check verified status only|not currently accepting|Grade Five Admission|Private fixture deadline|Fixture Public School/);
    assert.deepEqual(target.received,[[formPath,null],[brandPath,null]]);
  }
  const restored=fixture({session:null,brandReply:schoolBrand});
  const restoredHtml=await restored.render();
  assert.match(restoredHtml,/Grade Five Admission/);
  assert.match(restoredHtml,/Sign in to apply/);
  assert.deepEqual(restored.received,[[formPath,null],[brandPath,null]]);
});

test('anonymous retry cannot infer public authority and a signed-in account still uses its own receipt read',async()=>{
  for(const brandReply of [401,403,404,503,{...schoolBrand,slug:'another-school'},Response.json(schoolBrand,{status:202}),
    Response.json(schoolBrand,{headers:{'Content-Range':'items 0-1/2'}}),
    new Response(JSON.stringify(schoolBrand),{headers:{'Content-Type':'text/plain'}})]){
    const unverified=fixture({session:null,publicReply:503,brandReply});
    await assert.rejects(unverified.render(),{status:503});
    assert.deepEqual(unverified.received,[[formPath,null],[brandPath,null]]);
  }
  const incomplete=fixture({session:null,publicReply:Response.json(form,{status:202}),brandReply:404});
  await assert.rejects(incomplete.render(),{message:'Incomplete published application form'});
  assert.deepEqual(incomplete.received,[[formPath,null],[brandPath,null]]);
  const refused=fixture({session:null,publicReply:403,brandReply:schoolBrand});
  await assert.rejects(refused.render(),{status:403});
  assert.deepEqual(refused.received,[[formPath,null]]);
  const signed=fixture({session:'fictional-other',publicReply:503,ownReply:404,brandReply:schoolBrand});
  await assert.rejects(signed.render(),{status:503});
  assert.deepEqual(signed.received,[[formPath,null],[mine,'Bearer fictional-other']]);
});
test('an expired receipt session can renew for the exact form during a temporary public intake outage',async()=>{
  const signIn='/auth/login?applySchool='+school+'&amp;applyForm='+formKey;
  for(const publicReply of [502,503,504,new DOMException('Private fixture deadline','TimeoutError')]){
    const expired=fixture({publicReply,ownReply:401});
    const html=await expired.render();
    assert.match(html,/We couldn’t check whether this form is accepting applications/);
    assert.match(html,/Sign in again to check application status/);
    assert.match(html,/If you already applied, use the same account/);
    assert.ok(html.includes('action="'+signIn+'" method="post"'));
    assert.doesNotMatch(html,/TEST: applicant form|Application reference|Approved|Grade Five Admission|Application status temporarily unavailable|not currently accepting applications|Review application cancellation|Untrusted upstream body|Private fixture deadline/);
    assert.deepEqual(expired.received,ownReads);
  }
  const renewed=fixture({session:'fictional-fresh-owner',publicReply:503,ownReply:receipt});
  const html=await renewed.render();
  assert.match(html,new RegExp(reference));
  assert.doesNotMatch(html,/TEST: applicant form|Sign in again to check application status/);
  assert.deepEqual(renewed.received,[[formPath,null],[mine,'Bearer fictional-fresh-owner']]);
  await assert.rejects(fixture({publicReply:500,ownReply:401}).render(),{status:500});
  await assert.rejects(fixture({publicReply:403,ownReply:401}).render(),{status:403});
});

test('schema mismatch, authorization errors and non-timeout transport errors still propagate',async()=>{
  const network=new TypeError('Synthetic unexpected fetch failure');
  const notTimeout=new Error('Synthetic unexpected timeout name');
  notTimeout.name='TimeoutError';
  const malformed=[{...form,formKey:'another-form'},{...form,questions:null}];
  for(const item of malformed){
    await assert.rejects(fixture({publicReply:item}).render());
  }
  for(const status of [401,403,429]){
    await assert.rejects(fixture({publicReply:status}).render(),{status});
  }
  for(const error of [network,notTimeout,new DOMException('aborted','AbortError')]){
    await assert.rejects(fixture({publicReply:error}).render(),(returned)=>returned===error);
  }
  for(const ownReply of [403,{reference:'forged-reference',outcome:'ADMITTED',submittedAt:'2026-01-01T00:00:00Z'}]){
    await assert.rejects(fixture({publicReply:503,ownReply}).render());
  }
});
test('known unpublished state and open-owner cancellation remain distinct with no extra owner call',async()=>{
  for(const publicReply of [404,503]){
    const target=fixture({publicReply,ownReply:{...receipt,outcome:'OPEN'}});
    const html=await target.render();
    assert.match(html,/Under review/);
    assert.ok(html.includes('href="'+cancelPath));
    assert.doesNotMatch(html,/TEST: applicant form/);
    assert.deepEqual(target.received,[...ownReads,[context,'Bearer '+token]]);
  }
  const unpublished=fixture({session:null,publicReply:404});
  assert.match(await unpublished.render(),/not currently accepting applications/);
  assert.deepEqual(unpublished.received,[[formPath,null],[cataloguePath,null]]);
  const healthyOwner=fixture();
  const healthy=await healthyOwner.render();
  assert.match(healthy,/<h1>Grade Five Admission<\/h1>/);
  assert.match(healthy,new RegExp(reference));
  assert.doesNotMatch(healthy,/TEST: applicant form/);
  assert.deepEqual(healthyOwner.received,ownReads);
  const published=fixture({ownReply:404});
  assert.match(await published.render(),/TEST: applicant form/);
  assert.deepEqual(published.received,ownReads);
});
test('invalid route inputs do not read or reveal either form or private receipt',async()=>{
  const target=fixture({publicReply:503});
  await assert.rejects(target.render('CEDAR-SCHOOL',formKey),returned=>returned===notFound);
  await assert.rejects(target.render(school,'bad/path'),returned=>returned===notFound);
  assert.deepEqual(target.received,[]);
});

test('an upstream 401 explains why exact status could not be checked and offers only same-form sign-in',async()=>{
  for(const publicReply of [form,404]){
    const stale=fixture({publicReply,ownReply:401});
    const html=await stale.render();
    assert.match(html,/couldn’t check your application status/);
    assert.match(html,/If you already applied, use the same account/);
    assert.match(html,/Sign in again to check application status/);
    assert.ok(html.includes('action="/auth/login?applySchool='+school+'&amp;applyForm='+formKey+'"'));
    assert.doesNotMatch(html,/TEST: applicant form|Application reference|Review application cancellation|Untrusted upstream body/);
    assert.deepEqual(stale.received,ownReads);
  }
});

test('genuine missing receipts and a newly valid original account still follow their own exact status outcomes',async()=>{
  const newApplicant=fixture({ownReply:404});
  const newPage=await newApplicant.render();
  assert.match(newPage,/TEST: applicant form/);
  assert.doesNotMatch(newPage,/couldn’t check your application status/);
  const alternate=fixture({session:'fictional-other',publicReply:404,ownReply:404});
  const alternatePage=await alternate.render();
  assert.match(alternatePage,/This form is not currently accepting applications/);
  assert.doesNotMatch(alternatePage,/Application reference|couldn’t check your application status/);
  const renewed=fixture({session:'fictional-fresh-owner',publicReply:404,ownReply:receipt});
  const renewedPage=await renewed.render();
  assert.match(renewedPage,/Approved/);
  assert.ok(renewedPage.includes(reference));
  assert.doesNotMatch(renewedPage,/couldn’t check your application status|TEST: applicant form/);
  assert.deepEqual(renewed.received,[[formPath,null],[mine,'Bearer fictional-fresh-owner']]);
});

test('a retained owner receipt documents when it was submitted, never a decision or enrollment date',async()=>{
  const submittedAt='2026-11-28T00:15:09+05:30';
  for(const outcome of ['ADMITTED','REJECTED','WITHDRAWN']){
    const f=fixture({publicReply:404,ownReply:{...receipt,submittedAt,outcome}});
    const html=await f.render();
    assert.ok(html.includes('<dt>Submitted at</dt><dd><time dateTime="'+submittedAt+'">27 Nov 2026, 6:45:09 pm UTC</time></dd>'));
    assert.ok(html.includes(reference));
    assert.doesNotMatch(html,/Decision recorded at|Enrollment recorded at/);
    if(outcome==='ADMITTED') assert.match(html,/Approval is not confirmation of enrollment/);
    assert.deepEqual(f.received,ownReads);
  }
  for(const absence of [{session:null},{session:'alternate-account',ownReply:404},{session:token,ownReply:401}] as const){
    const html=await fixture({publicReply:404,...absence}).render();
    assert.doesNotMatch(html,/Submitted at|2026-11-28|Application reference/);
  }
});

test('an in-review owner can refresh the same exact receipt without confusing unavailable intake with withdrawal',async()=>{
  const closedNotice=/New applications are not currently available through this form/;
  const refreshLabel='Refresh application status';
  for(const publicReply of [404,503,form]){
    const current=fixture({publicReply,ownReply:{...receipt,outcome:'OPEN'}});
    const html=await current.render();
    const href=html.match(/<a[^>]*href="([^"]+)"[^>]*>Refresh application status<[/]a>/)?.[1];
    assert.equal(href, '/schools/'+school+'/apply/'+formKey);
    assert.match(html,/Under review/);
    assert.match(html,/you do not need to submit another one/);
    assert.doesNotMatch(html,/TEST: applicant form|Application cancelled|Not approved/);
    assert.equal(closedNotice.test(html),publicReply===404);
    assert.deepEqual(current.received,[...ownReads,[context,'Bearer '+token]]);

    const [, , linkedSchool, , linkedForm]=href!.split('/');
    const decision=fixture({publicReply,ownReply:receipt});
    const latest=await decision.render(linkedSchool,linkedForm);
    assert.match(latest,/>Approved</);
    assert.ok(latest.includes(reference));
    assert.match(latest,/Approval is not confirmation of enrollment/);
    assert.doesNotMatch(latest,new RegExp(refreshLabel));
    assert.deepEqual(decision.received,ownReads);
  }
  const other=await fixture({session:'different-owner',publicReply:404,ownReply:404}).render();
  assert.doesNotMatch(other,/Refresh application status|you do not need to submit another one|Application reference/);
});

test('when both reads are unavailable an active session gets only an exact read-only receipt retry', async()=>{
  const timeout=()=>new DOMException('Private timeout detail','TimeoutError');
  for(const publicReply of [503,timeout()]){
    for(const ownReply of [502,timeout()]){
      const unavailable=fixture({publicReply,ownReply});
      const html=await unavailable.render();
      assert.match(html,/<h2 id="receipt-unavailable">Application status temporarily unavailable<[/]h2>/);
      assert.match(html,/Check again before trying to submit an application/);
      assert.doesNotMatch(html,/TEST: applicant form|Untrusted upstream body|Private timeout detail|Approved|Under review|Application reference|Submitted at|not currently accepting|Review application cancellation/);
      const retry=html.match(/<a[^>]*href="([^"]+)"[^>]*>Try checking application status again<[/]a>/)?.[1];
      assert.equal(retry,'/schools/'+school+'/apply/'+formKey);
      assert.deepEqual(unavailable.received,ownReads);

      // Follow the rendered href with a new read, after the owner receipt recovers.
      // A genuinely closed public form must not remove a retained receipt.
      const [, , linkedSchool, , linkedForm]=retry!.split('/');
      const recovered=fixture({publicReply:404,ownReply:receipt});
      const latest=await recovered.render(linkedSchool,linkedForm);
      assert.match(latest,/>Approved</);
      assert.ok(latest.includes(reference));
      assert.doesNotMatch(latest,/TEST: applicant form|Try checking application status again/);
      assert.deepEqual(recovered.received,ownReads);
    }
  }
});


const intakePath='/schools/'+school+'/apply/'+formKey;
const incompleteEnvelopeOptions=[
  {status:202},
  {status:206},
  {status:200,headers:{'Content-Range':'bytes 0-120/250'}},
] satisfies ResponseInit[];
function unfinishedDefinition(option:ResponseInit){
  const response=Response.json(form,option);
  let reads=0;
  const parse=response.json.bind(response);
  response.json=async()=>{reads++;return parse();};
  return {response,parsed:()=>reads};
}

test('a nonfinal or ranged publication cannot open the signed-in editor but offers an exact read-only recheck',async()=>{
  for(const option of incompleteEnvelopeOptions){
    const {response,parsed}=unfinishedDefinition(option);
    const incomplete=fixture({publicReply:response,ownReply:404});
    const html=await incomplete.render();
    assert.match(html,/<h2 id="application-form-unavailable">Application form temporarily unavailable<[/]h2>/);
    assert.match(html,/role="alert">We couldn.t verify the complete published form/);
    assert.doesNotMatch(html,/Grade Five Admission|Help with new admissions|TEST: applicant form|Application reference|not currently accepting|Check application status again/);
    const target=html.match(/href="([^"]+)">Check the form again<[/]a>/)?.[1];
    assert.equal(target,intakePath);
    assert.equal(parsed(),0,'never parse an incomplete definition body');
    assert.deepEqual(incomplete.received,ownReads);

    const current=fixture({ownReply:404});
    const [, , slug, , key]=target!.split('/');
    const healthy=await current.render(slug,key);
    assert.match(healthy,/Grade Five Admission/);
    assert.match(healthy,/TEST: applicant form/);
    assert.deepEqual(current.received,ownReads);
  }
});

test('incomplete publication preserves verified owner receipts, but never reclassifies unverified anonymous, expired, denied or closed forms',async()=>{
  const owned=unfinishedDefinition(incompleteEnvelopeOptions[1]!);
  const f=fixture({publicReply:owned.response});
  const html=await f.render();
  assert.match(html,new RegExp(reference));
  assert.doesNotMatch(html,/Grade Five Admission|Help with new admissions|TEST: applicant form|Check the form again|not currently accepting/);
  assert.equal(owned.parsed(),0);
  assert.deepEqual(f.received,ownReads);

  for(const [session,ownReply,boundary] of [[null,404,undefined],[token,401,undefined],[token,403,{status:403}]] as const){
    const incomplete=unfinishedDefinition(incompleteEnvelopeOptions[2]!);
    const denied=fixture({session,ownReply,publicReply:incomplete.response,brandReply:503});
    if (boundary) await assert.rejects(denied.render(),boundary);
    else await assert.rejects(denied.render());
    assert.equal(incomplete.parsed(),0);
    assert.deepEqual(denied.received,session?ownReads:[ownReads[0],[brandPath,null]]);
  }
  const closed=await fixture({publicReply:404,ownReply:404}).render();
  assert.match(closed,/not currently accepting/);
  assert.doesNotMatch(closed,/Check the form again|TEST: applicant form/);
});

test('an anonymous unavailable old form links to current same-school intake only on positive public catalogue evidence', async()=>{
  const target=fixture({session:null,publicReply:404,catalogueReply:[{formKey:'grade-six',title:'Sibling form title'}]});
  const html=await target.render();
  assert.match(html,/This form is not currently accepting applications/);
  assert.ok(html.includes('href="/schools/'+school+'#school-open-applications">Browse open applications</a>'));
  assert.match(html,/Sign in to check application status/);
  assert.doesNotMatch(html,/Sibling form title|TEST: applicant form|Application reference/);
  assert.deepEqual(target.received,[[formPath,null],[cataloguePath,null]]);
});

test('other admissions navigation does not infer availability from missing, stale or partial public responses', async()=>{
  const option={formKey:'grade-six',title:'Optional navigation'};
  for(const catalogueReply of [[],[form],[option,{formKey:'invalid/path',title:'Bad'}],403,404,503,
    Response.json([option],{status:202}),Response.json([option],{status:206}),
    Response.json([option],{headers:{'Content-Range':'items 0-0/2'}}),
    new Response(JSON.stringify([option]),{headers:{'Content-Type':'text/plain'}}),
    new DOMException('Not public output','TimeoutError')]){
    const target=fixture({session:null,publicReply:404,catalogueReply});
    const html=await target.render();
    assert.doesNotMatch(html,/Browse open applications|Optional navigation|Not public output|Untrusted upstream body/);
    assert.deepEqual(target.received,[[formPath,null],[cataloguePath,null]]);
  }
  const noInterference=[fixture({session:null,publicReply:503,brandReply:schoolBrand,catalogueReply:[option]}),
    fixture({publicReply:404,ownReply:receipt,catalogueReply:[option]})];
  for(const target of noInterference){
    assert.doesNotMatch(await target.render(),/Browse open applications/);
    assert.equal(target.received.some(([path])=>path===cataloguePath),false);
  }
});

for(const [label,ownReply] of [
  ['rate limited',429],
  ['connection failed',new TypeError('fetch failed', {cause:Object.assign(new Error('Private connection detail'), {code:'UND_ERR_SOCKET'})})],
  ['read aborted',new DOMException('Private abort detail','AbortError')],
] as const){
  test('owner receipt '+label+' offers only a manual same-form retry',async()=>{
    const retryPath='/schools/'+school+'/apply/'+formKey;
    for(const publicReply of [form,404,503]){
      const interrupted=fixture({publicReply,ownReply});
      const html=await interrupted.render();
      assert.match(html,/Application status temporarily unavailable/);
      assert.match(html,/Check again before trying to submit an application/);
      assert.doesNotMatch(html,/TEST: applicant form|Application reference|Submitted at|Approved|Under review|not currently accepting|Private .* detail|Untrusted upstream body/);
      assert.ok(html.includes('href="'+retryPath+'">Try checking application status again</a>'));
      assert.deepEqual(interrupted.received,ownReads);
    }
    const recovered=fixture({publicReply:404,ownReply:receipt});
    const [, , slug, , key]=retryPath.split('/');
    const html=await recovered.render(slug,key);
    assert.match(html,/>Approved</);
    assert.ok(html.includes(reference));
    assert.doesNotMatch(html,/TEST: applicant form|Try checking application status again/);
    assert.deepEqual(recovered.received,ownReads);
  });
}

test('an owner receipt with an inexact media type never opens applicant controls or establishes a status',async()=>{
  const sameForm='/schools/'+school+'/apply/'+formKey;
  for(const rawMedia of [undefined,'text/plain','application/problem+json']){
    const headers=new Headers({'Cache-Control':'no-store'});
    if(rawMedia)headers.set('Content-Type',rawMedia);
    // Bytes keep the no-media case from getting an implicit text/plain header.
    const ownReply=new Response(new TextEncoder().encode(JSON.stringify({...receipt,outcome:'OPEN'})),{headers});
    ownReply.json=async()=>{assert.fail('Incomplete receipt must not be decoded');};
    const f=fixture({ownReply});
    const html=await f.render();
    assert.match(html,/Application status temporarily unavailable/);
    assert.ok(html.includes('href="'+sameForm+'">Try checking application status again</a>'));
    assert.doesNotMatch(html,/Application reference|Under review|Review application cancellation|TEST: applicant form/);
    assert.deepEqual(f.received,ownReads);
  }
  const exact=new Response(JSON.stringify(receipt),{headers:{'Content-Type':'Application/JSON; Charset=UTF-8'}});
  const f=fixture({ownReply:exact});
  assert.match(await f.render(),/>Approved</);
  assert.deepEqual(f.received,ownReads);
});

test('a truncated owner receipt keeps the same form behind a deliberate read-only retry',async()=>{
  const sameForm='/schools/'+school+'/apply/'+formKey;
  for(const publicReply of [form,404,503]){
    // Even plausible receipt fields in the truncated JSON establish nothing.
    const body=JSON.stringify({...receipt,outcome:'OPEN'}).slice(0,-1);
    const state:Fixture={publicReply,ownReply:new Response(body,{headers:{
      'Content-Type':'Application/JSON; charset=utf-8','Cache-Control':'no-store',
    }})};
    const f=fixture(state);
    const interrupted=await f.render();
    assert.match(interrupted,/Application status temporarily unavailable/);
    assert.ok(interrupted.includes('href="'+sameForm+'">Try checking application status again</a>'));
    assert.ok(!interrupted.includes(reference));
    assert.doesNotMatch(interrupted,/Application reference|Submitted at|Approved|Under review|not currently accepting|TEST: applicant form|Review application cancellation/);
    assert.deepEqual(f.received,ownReads);
    state.ownReply=receipt;
    const [, , slug, , key]=sameForm.split('/');
    const restored=await f.render(slug,key);
    assert.match(restored,/>Approved</);
    assert.ok(restored.includes(reference));
    assert.doesNotMatch(restored,/Application status temporarily unavailable|TEST: applicant form/);
    assert.deepEqual(f.received,[...ownReads,...ownReads]);
  }
});

test('an unexpected syntax fault obtaining an owner response is not treated as an incomplete body',async()=>{
  const upstream=new SyntaxError('Private unexpected transport error');
  const f=fixture({ownReply:upstream});
  await assert.rejects(f.render(),error=>error===upstream);
  assert.deepEqual(f.received,ownReads);
});

test('denied owner receipt is not downgraded to a transient retry',async()=>{
  const denied=fixture({ownReply:403});
  await assert.rejects(denied.render(),{status:403});
  assert.deepEqual(denied.received,ownReads);
});
