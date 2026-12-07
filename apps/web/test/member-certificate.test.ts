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
  const laterScope = { ...scope, returnAfter: id(6) };
  const laterTicket = await sealCertificateSelection(key, token, id(1), laterScope);
  assert.ok(!laterTicket.includes(id(6)));
  assert.deepEqual(await openCertificateSelection(key, laterTicket, token, id(1)), laterScope);
  assert.equal(await openCertificateSelection(key, laterTicket, token+'x', id(1)), null);
  assert.equal(await openCertificateSelection(key, laterTicket, token, id(2)), null);
  assert.equal(parseCertificateDownload(new URLSearchParams({ selection: laterTicket })), laterTicket);
  assert.ok(!certificateQuery.safeParse({ selection: laterTicket, returnAfter: id(6) }).success);
  await assert.rejects(sealCertificateSelection(key, token, id(1), { ...laterScope, returnAfter: id(7) }));
  await assert.rejects(sealCertificateSelection(key, token, id(1), { ...laterScope, returnAfter: id(8) }));
});


test('a linked guardian can choose the correct released school-year certificate before opening a detail', async () => {
  const web=fileURLToPath(new URL('../',import.meta.url)), external=createRequire(import.meta.url);
  const school=id(80), child=id(50), childAfter=id(49), token='fictional-guardian-certificate-session', key=Buffer.alloc(32,25);
  const member='/api/v1/me/schools', api='/api/v1/schools/'+school, linked=api+'/my-children', caps=api+'/my-certificates/capabilities';
  const list=api+'/my-certificates/children/'+child, app='/workspace/'+school+'/my-certificates';
  const older={...row,id:id(100),reference:'FIX-OLD',academicYearLabel:'2025–26',classLabel:'Grade 5',section:'B'};
  const recent={...row,id:id(101),reference:'FIX-NEW',academicYearLabel:'2026–27',classLabel:'Grade 6',section:'A'};
  const calls:string[]=[];
  let currentLink=true, pdfAvailable=false,revokeAfterList=false, linkedEnvelope:ResponseInit|undefined;
  let listResponse=()=>Response.json([older,recent]);
  let exactResponse=()=>Response.json(older);
  let renderArtifact=()=>Response.json(null,{status:404});
  const onePage=()=>{
    const objects=['<< /Type /Catalog /Pages 2 0 R >>','<< /Type /Pages /Kids [3 0 R] /Count 1 >>',
      '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 160 160] >>'];
    let body='%PDF-1.4\n';
    const offsets=objects.map((item,i)=>{const at=body.length;body+=(i+1)+' 0 obj\n'+item+'\nendobj\n';return at;});
    const start=body.length;
    body+='xref\n0 4\n0000000000 65535 f \n'+offsets.map(i=>String(i).padStart(10,'0')+' 00000 n \n').join('')+
      'trailer\n<< /Size 4 /Root 1 0 R >>\nstartxref\n'+start+'\n%%EOF\n';
    return body;
  };
  const artifact=onePage(), artifactPath=list+'/'+older.id+'/pdf';
  const privateOrigin='https://fixture.example';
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
      return Response.json(currentLink?[{studentId:child,displayName:'Current learner label not shown'}]:
        [{studentId:id(51),displayName:'Still linked sibling'}],linkedEnvelope);
    }
    if(url.pathname===list){
      const after=url.searchParams.get('after');
      assert.equal(url.search,after?'?limit=25&after='+id(98):'?limit=25');
      if(revokeAfterList)currentLink=false;
      return listResponse();
    }
    if(url.pathname===artifactPath){
      assert.equal(new Headers(options?.headers).get('Accept'),'application/pdf');
      return renderArtifact();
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
      if(path===resolve(web,'lib/auth'))return {sessionToken:async()=>token,key:()=>key,appOrigin:()=>privateOrigin};
      if(path.endsWith('/my-certificates/download'))return {CertificateDownload:({url}:{url:string})=>
        createElement('button',{'data-attachment':url},'Download PDF')};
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
  const listReads=[...parents,list+'?limit=25',parents[2]];
  assert.deepEqual(calls.splice(0),listReads);
  assert.doesNotMatch(html,/Current learner label not shown|Fixture learner|Download PDF/);
  exactResponse=()=>Response.json(older,{status:206});
  const partialDetail=await render(openOlder);
  assert.match(partialDetail,/Certificate details are temporarily unavailable/);
  assert.doesNotMatch(partialDetail,/FIX-OLD|Fixture learner|Download PDF/);
  assert.deepEqual(calls.splice(0),[...parents,list+'/'+older.id]);
  exactResponse=()=>Response.json(older);
  assert.match(await render(openOlder),/<dt>Academic year<[/]dt><dd>2025–26<[/]dd>.*<dt>Class and section<[/]dt><dd>Grade 5 · B<[/]dd>/);
  assert.deepEqual(calls.splice(0),[...parents,list+'/'+older.id,parents[2]]);
  currentLink=false;
  await assert.rejects(render(entry),denied);
  assert.deepEqual(calls.splice(0),parents);

  const exactReads=[...parents,list+'/'+older.id], provedDetailReads=[...exactReads,parents[2]];
  const {GET:pdfRoute}=load(resolve(web,'app/workspace/[schoolId]/my-certificates/pdf/route.ts')) as
    typeof import('../app/workspace/[schoolId]/my-certificates/pdf/route.ts');
  const download=(selected:string)=>{
    const url=new URL(app+'/pdf?'+new URLSearchParams({selection:selected}),privateOrigin);
    const req=Object.assign(new Request(url,{headers:{'Sec-Fetch-Site':'same-origin',Accept:'application/pdf',
      'X-Eduverse-Certificate-Download':'1'}}),{nextUrl:url}) as Parameters<typeof pdfRoute>[0];
    return pdfRoute(req,{params:Promise.resolve({schoolId:school})});
  };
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
    assert.deepEqual(calls.splice(0),listReads);
  }
  pdfAvailable=false;
  exactResponse=()=>Response.json(older);
  assert.match(await render(openOlder),/FIX-OLD/);
  assert.deepEqual(calls.splice(0),provedDetailReads);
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
  assert.deepEqual(calls.splice(0),parents);

  currentLink=true;
  pdfAvailable=true;
  const disputed=[
    ()=>Response.json(older,{status:202}),
    ()=>Response.json(older,{status:206}),
    ()=>Response.json(older,{headers:{'Content-Range':'items 0-0/2'}}),
    ()=>new Response(JSON.stringify(older),{headers:{'Content-Type':'text/plain'}}),
    ()=>new Response('{',{headers:{'Content-Type':'application/json'}}),
    ()=>Response.json({...older,issuedOn:null}),
  ];
  for(const reply of disputed){
    exactResponse=reply;
    const unavailable=await render(openOlder);
    assert.match(unavailable,/Certificate details are temporarily unavailable/);
    assert.doesNotMatch(unavailable,/FIX-OLD|Fixture learner|Grade 5|Download PDF/);
    assert.equal(target(unavailable,'Retry this certificate'),openOlder);
    assert.deepEqual(calls.splice(0),exactReads);
    const pdfFailure=await download(openOlder);
    assert.equal(pdfFailure.status,503);
    assert.equal(pdfFailure.headers.get('Content-Disposition'),null);
    assert.deepEqual(calls.splice(0),exactReads);
  }
  exactResponse=()=>{currentLink=false;return Response.json(older);};
  await assert.rejects(render(openOlder),denied);
  assert.deepEqual(calls.splice(0),provedDetailReads);
  currentLink=true;
  exactResponse=()=>Response.json(older,{headers:{'Content-Type':'Application/JSON; Charset=UTF-8'}});
  const stillAuthorized=await render(openOlder);
  assert.match(stillAuthorized,/FIX-OLD/);
  assert.match(stillAuthorized,/Download PDF/);
  assert.deepEqual(calls.splice(0),provedDetailReads);
  const bytes=()=>new Response(artifact,{headers:{'Content-Type':'application/pdf','Content-Length':String(artifact.length)}});
  renderArtifact=bytes;
  const downloaded=await download(openOlder);
  assert.equal(downloaded.status,200);
  assert.equal(downloaded.headers.get('Cache-Control'),'private, no-store');
  assert.equal(downloaded.headers.get('Content-Disposition'),'attachment; filename="Eduverse-Bonafide-Certificate.pdf"');
  assert.equal(await downloaded.text(),artifact);
  const fullPdfReads=[...exactReads,artifactPath,parents[2],exactReads[3]];
  assert.deepEqual(calls.splice(0),fullPdfReads);
  renderArtifact=()=>{exactResponse=disputed[0]!;return bytes();};
  const failedReadback=await download(openOlder);
  assert.equal(failedReadback.status,503);
  assert.equal(failedReadback.headers.get('Content-Disposition'),null);
  assert.doesNotMatch(await failedReadback.text(),/%PDF-/);
  assert.deepEqual(calls.splice(0),fullPdfReads);
  exactResponse=()=>Response.json(older);
  renderArtifact=()=>{currentLink=false;return bytes();};
  const lostLink=await download(openOlder);
  assert.equal(lostLink.status,404);
  assert.equal(lostLink.headers.get('Content-Disposition'),null);
  assert.deepEqual(calls.splice(0),fullPdfReads.slice(0,-1));
  currentLink=true;
  pdfAvailable=false;
  const later=await sealCertificateSelection(key,token,school,{kind:'list',owner,after:id(98)});
  const laterPath=list+'?limit=25&after='+id(98);
  const envelopes:ResponseInit[]=[{status:202},{status:206},{headers:{'Content-Range':'items 0-0/2'}},
    {headers:{'Content-Type':'text/plain'}}];
  for(const response of [...envelopes.flatMap(init=>[()=>Response.json([],init),()=>Response.json([older],init)]),
    ()=>new Response(null,{status:503})]){
    listResponse=response;
    const markup=await render(later);
    assert.match(markup,/The released certificate list could not be verified/);
    assert.doesNotMatch(markup,/FIX-OLD|FIX-NEW|No released certificates|Open certificate|Download PDF|Still linked sibling/);
    assert.equal(target(markup,'Retry this certificate page'),later);
    assert.deepEqual(calls.splice(0),[...parents,laterPath]);
  }
  linkedEnvelope={status:206};
  assert.match(await render(entry),/The released certificate list could not be verified/);
  assert.deepEqual(calls.splice(0),parents);
  linkedEnvelope=undefined;
  listResponse=()=>Response.json([]);
  assert.match(await render(entry),/No released certificates/);
  assert.deepEqual(calls.splice(0),listReads);
  listResponse=()=>Response.json([older]);
  revokeAfterList=true;
  await assert.rejects(render(entry),denied);
  assert.deepEqual(calls.splice(0),listReads);

  // Follow the actual Next and Open links before checking the explicit Back from both detail states.
  revokeAfterList=false;
  currentLink=true;
  exactResponse=()=>Response.json(older);
  const firstPage=Array.from({length:24},(_,i)=>({...older,id:id(75+i),reference:'FIX-PAGE-ONE-'+i}));
  listResponse=()=>Response.json([...firstPage,older]);
  const nextPage=target(await render(entry),'Next page');
  assert.deepEqual(await openCertificateSelection(key,nextPage,token,school),{kind:'list',owner,after:id(98)});
  assert.deepEqual(calls.splice(0),listReads);
  listResponse=()=>Response.json([older]);
  const laterListReads=[...parents,laterPath,parents[2]];
  const laterList=await render(nextPage);
  assert.deepEqual(calls.splice(0),laterListReads);
  const laterHref=laterList.match(/href="([^"]+)" aria-label="Open certificate FIX-OLD"/)?.[1];
  assert.ok(laterHref&&!laterHref.includes(id(98)));
  const laterDetail=new URL(laterHref,'https://fixture.example').searchParams.get('selection')!;
  assert.deepEqual(await openCertificateSelection(key,laterDetail,token,school),
    {kind:'detail',owner,certificate:older.id,returnAfter:id(98)});

  for(const available of [true,false]){
    exactResponse=()=>available?Response.json(older):new Response(null,{status:503});
    const detail=await render(laterDetail);
    assert.deepEqual(calls.splice(0),available?provedDetailReads:exactReads);
    if(available)assert.match(detail,/FIX-OLD/);
    else {
      assert.match(detail,/Certificate details are temporarily unavailable/);
      assert.doesNotMatch(detail,/FIX-OLD|Still linked sibling/);
      assert.equal(target(detail,'Retry this certificate'),laterDetail);
    }
    const back=target(detail,'Back to released certificates');
    assert.deepEqual(await openCertificateSelection(key,back,token,school),{kind:'list',owner,after:id(98)});
    const restored=await render(back);
    assert.match(restored,/FIX-OLD/);
    assert.doesNotMatch(restored,/FIX-PAGE-ONE|Still linked sibling/);
    assert.deepEqual(calls.splice(0),laterListReads);
    currentLink=false;
    await assert.rejects(render(back),denied);
    assert.deepEqual(calls.splice(0),parents);
    currentLink=true;
  }
});
