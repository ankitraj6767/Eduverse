import assert from 'node:assert/strict';
import test from 'node:test';
import { existsSync, readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { compileFunction } from 'node:vm';
import { createElement, type ReactNode } from 'react';
import { renderToStaticMarkup } from 'react-dom/server';
import ts from 'typescript';
import { orderedCertificatePage, parseCertificateDownload, privateCertificate, memberCertificatePage,
  certificateQuery } from '../lib/member-certificate-contracts.ts';
import { openCertificateSelection, sealCertificateSelection } from '../lib/member-certificate-ticket.ts';

const id = (n: number) => '5e1a54ee-304a-4129-b19e-' + String(n).padStart(12, '0');
const row = { id: id(1), reference: 'FIX/2026-1', kind: 'BONAFIDE', schoolLabel: 'Fixture school',
  studentLabel: 'Fixture learner', academicYearLabel: '2026–27', classLabel: 'Fixture class', section: 'A',
  capturedOn: '2026-11-25', issuedOn: '2026-11-27' };
test('certificate projection admits only released bonafide labels, dates and valid reference; actor/learner IDs stay private', () => {
  assert.deepEqual(privateCertificate.parse({ ...row, studentId: id(2), approvedBy: id(3), actorSubject: id(4) }), row);
  assert.ok(!privateCertificate.safeParse({ ...row, kind: 'CUSTOM' }).success);
  assert.ok(!privateCertificate.safeParse({ ...row, reference: '../path' }).success);
  assert.ok(!privateCertificate.safeParse({ ...row, issuedOn: '2026-11-24' }).success);
  assert.ok(!privateCertificate.safeParse({ ...row, capturedOn: '2026-11-25T00:00:00Z' }).success);
  const list = memberCertificatePage.parse([row, { ...row, id: id(2) }]);
  assert.ok(orderedCertificatePage(list));
  assert.ok(!orderedCertificatePage(list, id(1)));
  assert.ok(!orderedCertificatePage(list.toReversed()));
});
test('opaque detail binds exact account/tenant and download rejects raw, duplicate or extraneous parameters', async () => {
  const key = Buffer.alloc(32, 121), token = 'synthetic certificate token';
  const scope = { kind: 'detail' as const, owner: { mode: 'child' as const, child: id(4), childAfter: id(2) }, certificate: id(7) };
  const ticket = await sealCertificateSelection(key, token, id(1), scope);
  assert.ok(!ticket.includes(id(4)) && !ticket.includes(id(7)));
  assert.deepEqual(await openCertificateSelection(key, ticket, token, id(1)), scope);
  assert.equal(await openCertificateSelection(key, ticket, token+'x', id(1)), null);
  assert.equal(await openCertificateSelection(key, ticket, token, id(2)), null);
  assert.ok(!certificateQuery.safeParse({ child: id(4), certificate: id(7) }).success);
  assert.equal(parseCertificateDownload(new URLSearchParams({ selection: ticket })), ticket);
  assert.equal(parseCertificateDownload(new URLSearchParams('selection=' + ticket + '&selection=' + ticket)), null);
  assert.equal(parseCertificateDownload(new URLSearchParams({ selection: ticket, child: id(4) })), null);
});


test('a linked guardian can choose the correct released school-year certificate before opening a detail', async () => {
  const web=fileURLToPath(new URL('../',import.meta.url)), external=createRequire(import.meta.url);
  const school=id(80), child=id(50), childAfter=id(49), token='fictional-guardian-certificate-session', key=Buffer.alloc(32,25);
  const member='/api/v1/me/schools', api='/api/v1/schools/'+school, linked=api+'/my-children', caps=api+'/my-certificates/capabilities';
  const list=api+'/my-certificates/children/'+child, app='/workspace/'+school+'/my-certificates';
  const older={...row,id:id(100),reference:'FIX-OLD',academicYearLabel:'2025–26',classLabel:'Grade 5',section:'B'};
  const recent={...row,id:id(101),reference:'FIX-NEW',academicYearLabel:'2026–27',classLabel:'Grade 6',section:'A'};
  const calls:string[]=[];
  let currentLink=true, pdfAvailable=false;
  let exactResponse=()=>Response.json(older);
  const denied=new Error('synthetic not found');
  const fetchFixture:typeof fetch=async(url,options)=>{
    assert.ok(url instanceof URL);
    assert.equal(url.origin,'http://127.0.0.1:8080');
    assert.equal(options?.method,'GET');
    assert.equal(options?.cache,'no-store');
    assert.equal(options?.body,undefined);
    assert.equal(new Headers(options?.headers).get('Authorization'),'Bearer '+token);
    calls.push(url.pathname+url.search);
    if(url.pathname===member)return Response.json([{id:school,slug:'synthetic-school',displayName:'Fixture school'}]);
    if(url.pathname===caps)return Response.json({enabled:true,pdfAvailable});
    if(url.pathname===linked){
      assert.deepEqual(Object.fromEntries(url.searchParams),{limit:'25',after:childAfter});
      return Response.json(currentLink?[{studentId:child,displayName:'Current learner label not shown'}]:[]);
    }
    if(url.pathname===list){
      assert.equal(url.search,'?limit=25');
      return Response.json([older,recent]);
    }
    assert.equal(url.pathname,list+'/'+older.id);
    return exactResponse();
  };
  const modules=new Map<string,Record<string,unknown>>();
  function load(file:string):Record<string,unknown>{
    const cached=modules.get(file);
    if(cached)return cached;
    const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,target:ts.ScriptTarget.ES2022,jsx:ts.JsxEmit.ReactJSX,esModuleInterop:true}});
    assert.deepEqual(diagnostics,[]);
    const mod={exports:{}};
    modules.set(file,mod.exports);
    const requireFixture=(name:string):unknown=>{
      if(name==='server-only'||name.endsWith('.module.css'))return {};
      if(name==='next/navigation')return {notFound(){throw denied;},redirect(){throw denied;}};
      if(name==='next/link')return ({href,children}:{href:string;children:ReactNode})=>createElement('a',{href},children);
      if(!name.startsWith('.'))return external(name);
      const path=resolve(dirname(file),name);
      if(path===resolve(web,'lib/auth'))return {sessionToken:async()=>token,key:()=>key};
      if(path.endsWith('/my-certificates/download'))return {CertificateDownload:()=>assert.fail('PDF is disabled')};
      return load([path,path+'.ts',path+'.tsx'].find(existsSync)??path);
    };
    compileFunction(outputText,['require','module','exports','fetch','process'],{filename:file})(
      requireFixture,mod,mod.exports,fetchFixture,{env:{EDUVERSE_API_ORIGIN:'http://127.0.0.1:8080'}});
    return mod.exports;
  }
  const {default:Page}=load(resolve(web,'app/workspace/[schoolId]/my-certificates/page.tsx')) as
    typeof import('../app/workspace/[schoolId]/my-certificates/page.tsx');
  const render=(selection:string)=>Page({params:Promise.resolve({schoolId:school}),
    searchParams:Promise.resolve({selection})}).then(renderToStaticMarkup);
  const owner={mode:'child' as const,child,childAfter};
  const entry=await sealCertificateSelection(key,token,school,{kind:'list',owner});
  const html=await render(entry);
  assert.match(html,/Academic year: 2025–26 · Grade 5 · Section B/);
  assert.match(html,/Academic year: 2026–27 · Grade 6 · Section A/);
  const snapshotIds=new Set<string>();
  let openOlder='';
  for(const certificate of [older,recent]){
    const href=html.match(new RegExp('href="([^"]+)" aria-label="Open certificate '+certificate.reference+'" aria-describedby="([^"]+)">Open certificate'))!;
    assert.ok(href);
    assert.ok(href[2]&&!snapshotIds.has(href[2]));
    snapshotIds.add(href[2]);
    assert.ok(html.includes('id="'+href[2]+'">Academic year: '+certificate.academicYearLabel+' · '+certificate.classLabel+' · Section '+certificate.section));
    const location=new URL(href[1]!,'https://fixture.example');
    assert.equal(location.pathname,app);
    assert.deepEqual([...location.searchParams.keys()],['selection']);
    const selection=location.searchParams.get('selection')!;
    assert.deepEqual(await openCertificateSelection(key,selection,token,school),{kind:'detail',owner,certificate:certificate.id});
    assert.ok(!href[1]!.includes(child)&&!href[1]!.includes(certificate.id));
    if(certificate===older)openOlder=selection;
  }
  const parents=[member,caps,linked+'?limit=25&after='+childAfter];
  assert.deepEqual(calls,[...parents,list+'?limit=25']);
  assert.doesNotMatch(html,/Current learner label not shown|Fixture learner|Download PDF/);
  assert.match(await render(openOlder),/<dt>Academic year<[/]dt><dd>2025–26<[/]dd>.*<dt>Class and section<[/]dt><dd>Grade 5 · B<[/]dd>/);
  assert.deepEqual(calls.slice(4),[...parents,list+'/'+older.id]);
  currentLink=false;
  await assert.rejects(render(entry),denied);
  assert.deepEqual(calls.slice(8),parents);

  const exactReads=[...parents,list+'/'+older.id];
  const target=(markup:string,label:string)=>{
    const href=markup.match(new RegExp('href="([^"]+)">'+label+'<[/]a>'))?.[1];
    assert.ok(href);
    const url=new URL(href,'https://fixture.example');
    assert.equal(url.pathname,app);
    assert.deepEqual([...url.searchParams.keys()],['selection']);
    assert.ok(!href.includes(child)&&!href.includes(older.id));
    return url.searchParams.get('selection')!;
  };
  currentLink=true;
  pdfAvailable=true;
  for(const status of [502,503,504,'timeout'] as const){
    calls.length=0;
    exactResponse=()=>{
      if(status==='timeout')throw new DOMException('Synthetic private timeout','TimeoutError');
      return new Response('Synthetic private upstream reason',{status});
    };
    const unavailable=await render(openOlder);
    assert.match(unavailable,/Certificate details are temporarily unavailable/);
    assert.doesNotMatch(unavailable,/FIX-OLD|FIX-NEW|Fixture learner|Grade 5|Bonafide certificate|Download PDF|private (?:upstream|timeout)/);
    assert.deepEqual(calls.splice(0),exactReads);
    const retry=target(unavailable,'Retry this certificate');
    assert.equal(retry,openOlder);
    const back=target(unavailable,'Back to released certificates');
    assert.deepEqual(await openCertificateSelection(key,back,token,school),{kind:'list',owner});
    assert.match(await render(back),/FIX-OLD/);
    assert.deepEqual(calls.splice(0),[...parents,list+'?limit=25']);
  }
  pdfAvailable=false;
  exactResponse=()=>Response.json(older);
  assert.match(await render(openOlder),/FIX-OLD/);
  assert.deepEqual(calls.splice(0),exactReads);
  for(const status of [401,403,404]){
    exactResponse=()=>new Response(null,{status});
    await assert.rejects(render(openOlder),denied);
    assert.deepEqual(calls.splice(0),exactReads);
  }
  exactResponse=()=>Response.json(recent);
  await assert.rejects(render(openOlder),/Unexpected private certificate/);
  assert.deepEqual(calls.splice(0),exactReads);
  exactResponse=()=>new Response(null,{status:503});
  currentLink=false;
  await assert.rejects(render(openOlder),denied);
  assert.deepEqual(calls,parents);
});
