import assert from 'node:assert/strict';
import { existsSync, readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { dirname, resolve } from 'node:path';
import { test } from 'node:test';
import { fileURLToPath } from 'node:url';
import { compileFunction } from 'node:vm';
import { createElement, type ReactNode } from 'react';
import { renderToStaticMarkup } from 'react-dom/server';
import ts from 'typescript';

const root = fileURLToPath(new URL('../', import.meta.url));
const external = createRequire(import.meta.url);
const id = (n: number) => '55536b25-8951-494e-b085-' + String(n).padStart(12,'0');
const cedar = id(1), willow = id(2), outsider = id(3), learner = id(4), after = id(5);
const origin = 'http://127.0.0.1:8080', memberships = '/api/v1/me/schools';
const childrenPath = (school: string) => '/api/v1/schools/' + school + '/my-children';
const transportCapability = (school: string) => '/api/v1/schools/' + school + '/my-transport/capabilities';
const conferenceCapability = (school: string) => '/api/v1/schools/' + school + '/my-conferences/capabilities';
const web = (school: string) => '/workspace/' + school + '/my-children';
const row = { studentId: learner, displayName: 'Fictional learner' };
const denied = new Error('Neutral not found'), expired = new Error('Sign-in redirect');

function fixture() {
  const state = new Map<string, () => Response>([
    [cedar, () => Response.json([row])], [willow, () => Response.json([])],
  ]);
  const calls: [string, string][] = [];
  const cache = new Map<string, Record<string, unknown>>();
  const fixtureFetch: typeof fetch = async (url, options) => {
    assert.ok(url instanceof URL);
    assert.equal(url.origin,origin);
    assert.equal(options?.method,'GET');
    assert.equal(options?.body,undefined);
    assert.equal(options?.cache,'no-store');
    assert.equal(new Headers(options?.headers).get('Authorization'),'Bearer synthetic-session');
    calls.push([url.pathname,url.search]);
    if (url.pathname === memberships) return Response.json([
      { id: cedar, slug:'cedar',displayName:'Synthetic Cedar',permissions:[] },
      { id: willow, slug:'willow',displayName:'Synthetic Willow',permissions:[] },
    ]);
    if (url.pathname === conferenceCapability(cedar) || url.pathname === transportCapability(cedar)) return Response.json({enabled:false});
    for (const [school,reply] of state) {
      if (url.pathname === childrenPath(school)) return reply();
    }
    return assert.fail('Unexpected exact read: ' + url.pathname);
  };
  function load(file: string): Record<string, unknown> {
    const prior = cache.get(file);
    if (prior) return prior;
    const { outputText, diagnostics } = ts.transpileModule(readFileSync(file,'utf8'),{
      fileName:file,reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,esModuleInterop:true,ignoreDeprecations:'6.0'},
    });
    assert.deepEqual(diagnostics,[]);
    const module = {exports:{}};
    cache.set(file,module.exports);
    compileFunction(outputText,['require','module','exports','fetch','process'],{filename:file})((name: string)=>{
      if(name==='server-only')return {};
      if(name==='next/link')return ({children,href}:{children?:ReactNode;href:string})=>createElement('a',{href},children);
      if(name==='next/navigation')return {notFound:()=>{throw denied;},redirect:()=>{throw expired;}};
      if(!name.startsWith('.'))return external(name);
      const path=resolve(dirname(file),name);
      if(path===resolve(root,'lib/auth'))return {sessionToken:async()=> 'synthetic-session'};
      if(path===resolve(root,'lib/member-library-reservation-api'))return {getMemberLibraryReservationCapability:async()=>{
        calls.push(['optional reservations','']);return {canReadLinkedChildren:false};
      }};
      if(path===resolve(root,'lib/member-recognition-api'))return {getMemberRecognitionCaps:async()=>{
        calls.push(['optional recognition','']);return {canReadLinkedChildren:false};
      }};
      return load([path,path+'.ts',path+'.tsx'].find(existsSync)??path);
    },module,module.exports,fixtureFetch,{env:{EDUVERSE_API_ORIGIN:origin}});
    return module.exports;
  }
  const {default:page}=load(resolve(root,'app/workspace/[schoolId]/my-children/page.tsx')) as typeof import(
    '../app/workspace/[schoolId]/my-children/page');
  return {state,calls,async render(school:string,cursor?:string){
    return renderToStaticMarkup(await page({params:Promise.resolve({schoolId:school}),searchParams:Promise.resolve({after:cursor})}));
  }};
}

test('an incomplete guardian checkpoint does not claim a link or an empty list and retries exactly once only when asked',async()=>{
  for(const headers of [{status:202},{status:206},{status:200,headers:{'Content-Range':'items 0-0/2'}}]){
    for(const claimed of [[],[row]]){
      const f=fixture();
      f.state.set(cedar,()=>Response.json(claimed,headers));
      const unavailable=await f.render(cedar,after);
      assert.match(unavailable,/couldn’t check your linked students/);
      assert.doesNotMatch(unavailable,/Fictional learner|No additional students|No students are linked|View positive recognition|View library reservations|View conferences|View transport stop|Next page/);
      const href=unavailable.match(/href="([^"]+)">Reload linked students<[/]a>/)?.[1];
      assert.equal(href,web(cedar)+'?after='+after);
      assert.deepEqual(f.calls.splice(0),[[memberships,''],[childrenPath(cedar),'?limit=25&after='+after]]);

      f.state.set(cedar,()=>Response.json([row]));
      const request = new URL(href!,origin);
      const latest = await f.render(request.pathname.split('/')[2]!,request.searchParams.get('after')??undefined);
      assert.match(latest,/Fictional learner/);
      assert.doesNotMatch(latest,/Reload linked students|View conferences|View transport stop/);
      assert.deepEqual(f.calls,[[memberships,''],[childrenPath(cedar),'?limit=25&after='+after],[transportCapability(cedar),''],['optional reservations',''],['optional recognition',''],[conferenceCapability(cedar),''],[childrenPath(cedar),'?limit=25&after='+after]],
        'the manual reload must reprove the same page without another school request');
    }
  }
});

test('school switch starts a fresh exact membership and child read, never the previous school result or accept',async()=>{
  const f=fixture();
  assert.match(await f.render(cedar),/Fictional learner/);
  f.calls.splice(0);
  f.state.set(willow,()=>Response.json([row],{status:206}));
  const partial=await f.render(willow);
  assert.ok(partial.includes('href="'+web(willow)+'">Reload linked students</a>'));
  assert.doesNotMatch(partial,/Fictional learner|Synthetic Cedar|No students are linked/);
  assert.deepEqual(f.calls.splice(0),[[memberships,''],[childrenPath(willow),'?limit=25']]);
  f.state.set(willow,()=>Response.json([]));
  assert.match(await f.render(willow),/No students are linked to your account in this school/);
  assert.deepEqual(f.calls.splice(0),[[memberships,''],[childrenPath(willow),'?limit=25']]);
  await assert.rejects(f.render(outsider),denied);
  assert.deepEqual(f.calls,[[memberships,'']]);
});

test('real authority refusal, missing scope and session expiration do not render the retry',async()=>{
  for(const [status,error] of [[401,expired],[403,denied],[404,denied]] as const){
    const f=fixture();
    f.state.set(cedar,()=>new Response(null,{status}));
    await assert.rejects(f.render(cedar,after),error);
    assert.deepEqual(f.calls,[[memberships,''],[childrenPath(cedar),'?limit=25&after='+after]]);
  }
});
