import assert from 'node:assert/strict';
import { existsSync, readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { dirname, resolve } from 'node:path';
import test from 'node:test';
import { fileURLToPath } from 'node:url';
import { compileFunction } from 'node:vm';
import { renderToStaticMarkup } from 'react-dom/server';
import ts from 'typescript';
import {curriculumCreateDraft,curriculumCreateEpoch,sealCurriculumCreate,openCurriculumCreate,claimCurriculumCreate,finishCurriculumCreate} from '../lib/curriculum-create-review.ts';
import type { CurriculumState } from '../app/workspace/[schoolId]/curriculum/actions.ts';

const web = fileURLToPath(new URL('../', import.meta.url)), external = createRequire(import.meta.url);
const route = 'app/workspace/[schoolId]/curriculum';
const id = (n: number) => '6df86578-1765-4d01-89fd-' + String(n).padStart(12, '0');
const origin = 'https://eduverse.example';
let fixtureNumber=0;
const schoolId = id(1);
const year = { id: id(2), label: 'Synthetic year', startsOn: '2027-01-01', endsOn: '2027-12-31' };
const body = { label: 'Synthetic term', startsOn: '2027-02-01', endsOn: '2027-04-30' };
const exact = { id: id(3), ...body };
const membership = '/api/v1/me/schools', years = '/api/v1/schools/' + schoolId + '/academic-years';
const term = years + '/' + year.id + '/terms', workspace = '/workspace/' + schoolId;
const subject = years + '/' + year.id + '/subjects';
const subjectInput = { label: '\u001CSynthetic subject\u001F', code: 'Sci_01' };
const subjectReceipt = { id: id(5), label: 'Synthetic subject', code: 'SCI_01' };
type Submit = (state: CurriculumState, form: FormData) => Promise<CurriculumState>;

function fixture(reply: Response, permissions = ['academics.read', 'academics.manage'], visibleYear = true,
  kind: 'term' | 'subject' = 'term', subjectFields = subjectInput, observed?:()=>Response) {
  const calls: string[] = [], revalidated: string[] = [];
  const loaded = new Map<string, Record<string, unknown>>();
  let state: CurriculumState = { kind: 'idle' }, submit: Submit | undefined, writes=0;
  const token='synthetic-curriculum-manager-'+(++fixtureNumber),key=new Uint8Array(32).fill(77);
  const request: typeof fetch = async (url, options) => {
    assert.ok(url instanceof URL);
    assert.equal(url.origin, 'http://127.0.0.1:8080');
    assert.equal(url.search, '');
    assert.equal(options?.cache, 'no-store');
    assert.equal(new Headers(options?.headers).get('Authorization'), 'Bearer ' + token);
    calls.push(options?.method + ' ' + url.pathname);
    if (url.pathname === membership && options?.method === 'GET')
      return Response.json([{ id: schoolId, slug: 'synthetic-school', displayName: 'Synthetic school', permissions }]);
    if (url.pathname === years && options?.method === 'GET')
      return Response.json(visibleYear ? [year] : [{ ...year, id: id(4) }]);
    assert.equal(url.pathname, kind === 'term' ? term : subject);
    if(options?.method==='GET')return writes?(observed?.()??Response.json([kind==='term'?exact:subjectReceipt])):Response.json([]);
    assert.equal(options?.method, 'POST');
    assert.deepEqual(JSON.parse(String(options?.body)), kind === 'term' ? body : subjectFields);
    writes++;return reply;
  };
  function load(file: string): Record<string, unknown> {
    const cached = loaded.get(file);
    if (cached) return cached;
    const { outputText, diagnostics } = ts.transpileModule(readFileSync(file, 'utf8'), {
      fileName: file, reportDiagnostics: true, compilerOptions: { module: ts.ModuleKind.CommonJS,
        jsx: ts.JsxEmit.ReactJSX, target: ts.ScriptTarget.ES2022, ignoreDeprecations: '6.0' },
    });
    assert.deepEqual(diagnostics, []);
    const mod: { exports: Record<string, unknown> } = { exports: {} };
    loaded.set(file, mod.exports);
    compileFunction(outputText, ['require', 'module', 'exports', 'fetch', 'process'])((name: string) => {
      if (name === 'server-only') return {};
      if (name === 'next/cache') return { revalidatePath: (path: string) => revalidated.push(path) };
      if (name === 'next/headers') return { headers: async () => new Headers({ origin }) };
      if (name === 'react') return {
        useSyncExternalStore: () => true,
        useActionState: (callback: Submit) => { submit = callback; return [state, () => {}, false]; },
      };
      if (!name.startsWith('.')) return external(name);
      const target = resolve(dirname(file), name);
      if (target === resolve(web, 'lib/auth')) return { appOrigin: () => origin, sessionToken: async () => token,key:()=>key };
      return load([target, target + '.ts', target + '.tsx'].find(existsSync) ?? target);
    }, mod, mod.exports, request, { env: { EDUVERSE_API_ORIGIN: 'http://127.0.0.1:8080' } });
    return mod.exports;
  }
  const { CurriculumForm } = load(resolve(web, route, 'form.tsx')) as typeof import('../app/workspace/[schoolId]/curriculum/form.tsx');
  const fields = new FormData();
  fields.set('label', '  ' + (kind === 'term' ? body.label : subjectFields.label) + '  ');
  if (kind === 'term') {
    fields.set('startsOn', body.startsOn);
    fields.set('endsOn', body.endsOn);
  } else {
    fields.set('code', subjectFields.code);
  }
  let confirmation:FormData|undefined;
  return {calls,revalidated,get writes(){return writes;},
    render:()=>renderToStaticMarkup(CurriculumForm({kind,schoolId,year})),
    async review(){assert.ok(submit);fields.set('step','review');state=await submit(state,fields);return state;},
    async confirm(consent=true){assert.ok(submit);
      if(state.kind==='review'){confirmation=new FormData();confirmation.set('step','confirm');confirmation.set('review',state.selection);if(consent)confirmation.set('confirmed','yes');}
      assert.ok(confirmation);state=await submit(state,confirmation);return state;},
  };
}

const reviewCalls=['GET '+membership,'GET '+years,'GET '+term,'GET '+membership,'GET '+years];
const confirmCalls=['GET '+membership,'GET '+years,'POST '+term,'GET '+term,'GET '+membership,'GET '+years];
for(const changed of [{label:'Other term'},{startsOn:'2027-02-02'},{endsOn:'2027-04-29'}]){
  test('mismatched exact 201 never confirms or automatically resubmits a term',async()=>{
    const f=fixture(Response.json({...exact,...changed},{status:201}));f.render();
    assert.equal((await f.review()).kind,'review');assert.deepEqual(f.calls,reviewCalls);assert.equal(f.writes,0);
    assert.match(f.render(),/Confirm create term/);
    assert.equal((await f.confirm()).kind,'unconfirmed');assert.equal((await f.confirm()).kind,'unconfirmed');
    assert.equal(f.writes,1);assert.deepEqual(f.revalidated,[]);assert.doesNotMatch(f.render(),/Academic term created/);
  });
}
test('explicit reviewed term creation requires strict 201 and fresh exact current list before success, queued confirmations no resend',async()=>{
  const f=fixture(Response.json(exact,{status:201}));f.render();
  assert.match(f.render(),/<input[^>]*min="2027-01-01" max="2027-12-31"[^>]*name="startsOn"/);
  assert.equal((await f.review()).kind,'review');assert.match(f.render(),/Synthetic term/);
  assert.equal(f.writes,0);
  assert.deepEqual(await f.confirm(),{kind:'success',message:'Academic term created.'});
  assert.deepEqual(f.calls,[...reviewCalls,...confirmCalls]);assert.equal(f.writes,1);
  assert.deepEqual(await f.confirm(),{kind:'success',message:'Academic term created.'});assert.equal(f.writes,1);
  assert.deepEqual(f.revalidated,[workspace+'/curriculum',workspace+'/timetable']);
  assert.match(f.render(),/Add another term/);
});
test('no current authority, missing year or explicit confirmation produce zero writes',async()=>{
  const denied=fixture(Response.json(exact,{status:201}),['academics.read']);denied.render();
  assert.equal((await denied.review()).kind,'error');assert.equal(denied.writes,0);
  const stale=fixture(Response.json(exact,{status:201}),undefined,false);stale.render();
  assert.equal((await stale.review()).kind,'error');assert.equal(stale.writes,0);
  const noConsent=fixture(Response.json(exact,{status:201}));noConsent.render();assert.equal((await noConsent.review()).kind,'review');
  assert.equal((await noConsent.confirm(false)).kind,'error');assert.equal(noConsent.writes,0);
});
test('native conflict and missing/malformed/partial fresh record never confirm success',async()=>{
  const conflict=fixture(new Response(null,{status:409}));conflict.render();await conflict.review();assert.equal((await conflict.confirm()).kind,'error');assert.equal(conflict.writes,1);
  for(const observed of [()=>Response.json([]),()=>Response.json([exact,exact]),()=>Response.json([{...exact,label:'Wrong'}]),()=>Response.json([exact],{status:206}),()=>new Response(null,{status:503})]){
    const f=fixture(Response.json(exact,{status:201}),undefined,true,'term',subjectInput,observed);f.render();
    await f.review();assert.equal((await f.confirm()).kind,'unconfirmed');assert.equal(f.writes,1);
    assert.deepEqual(f.revalidated,[]);assert.equal((await f.confirm()).kind,'unconfirmed');assert.equal(f.writes,1);
  }
});
test('strict success envelope rejects partial, wrong MIME, length, cache, repeated JSON fields and wrong id',async()=>{
  for(const reply of [
    Response.json(exact,{status:202}),Response.json(exact,{status:206}),
    Response.json(exact,{status:201,headers:{'Content-Range':'bytes 0-10/20'}}),
    Response.json(exact,{status:201,headers:{'Cache-Control':'public, max-age=3600'}}),
    Response.json(exact,{status:201,headers:{'Content-Length':'1'}}),
    new Response(JSON.stringify(exact),{status:201,headers:{'Content-Type':'text/plain'}}),
    new Response(JSON.stringify(exact).replace('{','{"label":"duplicate",'),{status:201,headers:{'Content-Type':'application/json'}}),
    Response.json({...exact,id:'00000000-0000-0000-0000-000000000000'},{status:201}),
  ]){
    const f=fixture(reply);f.render();await f.review();assert.equal((await f.confirm()).kind,'unconfirmed');assert.equal(f.writes,1);
  }
});
test('reviewed subject preserves native uppercase and Java-strip label, including literal inner no-break space, with fresh exact record',async()=>{
  for(const [fields,receipt] of [[subjectInput,subjectReceipt],
    [{...subjectInput,label:'\u001C\u00A0Synthetic subject\u001F'},{...subjectReceipt,label:'\u00A0Synthetic subject'}]]){
    const f=fixture(Response.json(receipt,{status:201}),undefined,true,'subject',fields,()=>Response.json([receipt]));
    f.render();const review=await f.review();assert.equal(review.kind,'review');
    if(review.kind==='review')assert.deepEqual(review.fields,{kind:'subject',label:receipt.label,code:'SCI_01'});
    assert.deepEqual(await f.confirm(),{kind:'success',message:'Subject created.'});assert.equal(f.writes,1);
  }
});
test('wrong subject receipt or different exact fresh row cannot confirm creation',async()=>{
  for(const changed of [{code:'MATH_01'},{label:'Other subject'},{label:'Synthetic subject\u00A0'}]){
    const f=fixture(Response.json({...subjectReceipt,...changed},{status:201}),undefined,true,'subject');f.render();await f.review();
    assert.equal((await f.confirm()).kind,'unconfirmed');assert.equal(f.writes,1);
  }
  const f=fixture(Response.json(subjectReceipt,{status:201}),undefined,true,'subject',subjectInput,()=>Response.json([{...subjectReceipt,id:id(9)}]));
  f.render();await f.review();assert.equal((await f.confirm()).kind,'unconfirmed');assert.equal(f.writes,1);
});

test('same logical reviewed record has one local pending owner and a stale held selection never dispatches after proof',async()=>{
  const key=new Uint8Array(32).fill(72),token='synthetic-curriculum-epoch',scope={school:schoolId,year:year.id};
  const draft=curriculumCreateDraft.parse({kind:'subject',fields:{label:'Synthetic science',code:'sci'}});
  const value={scope,year,draft},epoch=curriculumCreateEpoch(token,value);assert.ok(epoch);
  const older=await openCurriculumCreate(key,token,scope,await sealCurriculumCreate(key,token,value,epoch));
  const other=await openCurriculumCreate(key,token,scope,await sealCurriculumCreate(key,token,{...value,draft:curriculumCreateDraft.parse({kind:'subject',fields:{label:'Other label',code:'SCI'}})},epoch));
  assert.ok(older&&other);
  assert.equal(claimCurriculumCreate(token,older),true);assert.equal(claimCurriculumCreate(token,other),false);
  assert.equal(curriculumCreateEpoch(token,value),null);
  assert.equal(finishCurriculumCreate(token,other),false);assert.equal(finishCurriculumCreate(token,older),true);
  assert.equal(claimCurriculumCreate(token,other),false);
  assert.ok(curriculumCreateEpoch('different-session',value));
  assert.equal(await openCurriculumCreate(key,token,{...scope,year:id(99)},await sealCurriculumCreate(key,token,value,curriculumCreateEpoch(token,value)!)),null);
});

import {EncryptJWT,jwtDecrypt} from 'jose';
test('exact encrypted review admits only canonical registered metadata and strict application claims',async()=>{
  const key=new Uint8Array(32).fill(63),token='synthetic-curriculum-claims',scope={school:schoolId,year:year.id};
  const draft=curriculumCreateDraft.parse({kind:'term',fields:body}),value={scope,year,draft};
  const epoch=curriculumCreateEpoch(token,value);assert.ok(epoch);
  const sealed=await sealCurriculumCreate(key,token,value,epoch);
  const open=(v:string)=>openCurriculumCreate(key,token,scope,v);
  assert.ok(await open(sealed));
  const {payload}=await jwtDecrypt(sealed,key);
  const reseal=(value:typeof payload)=>new EncryptJWT(value).setProtectedHeader({alg:'dir',enc:'A256GCM'}).encrypt(key);
  for(const malformed of [{...payload,sub:'unapproved'},{...payload,unexpected:true},{...payload,aud:[payload.aud as string]},
    {...payload,iat:(payload.iat as number)+0.25},{...payload,exp:(payload.exp as number)+0.25},
    {...payload,iss:'unexpected-issuer'},{...payload,exp:1}]){
    assert.equal(await open(await reseal(malformed)),null);
  }
});
