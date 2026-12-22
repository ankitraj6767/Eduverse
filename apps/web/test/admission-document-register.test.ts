import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { test } from 'node:test';
import { compileFunction } from 'node:vm';
import { renderToStaticMarkup } from 'react-dom/server';
import { EncryptJWT } from 'jose';
import { createHash } from 'node:crypto';
import ts from 'typescript';
import * as contracts from '../lib/admission-document-content-contracts.ts';
import * as common from '../lib/contracts.ts';

const external = createRequire(import.meta.url);
const id = (number: number) => 'e8fa2a52-cbb5-4f76-96d2-' + String(number).padStart(12,'0');
const school = id(1), caseId = id(2), caseListAfter = id(3);
const caseUrl = '/workspace/'+school+'/admissions/'+caseId;
const native = '/api/v1/schools/'+school+'/admission-cases/'+caseId+'/documents';
const ctx = {caseListAfter,revisionAfter:'4'};
const staffKey = new Uint8Array(32).fill(4);
const staffActor = 'ordinary-synthetic-staff';
const denial = new Error('Synthetic role or exact case denied');
const row = (n: number, state = 'PENDING') => ({id:id(n),label:'Synthetic slot '+n,state});
class ApiError extends Error {
  readonly status: number;
  constructor(status: number){super('Synthetic native failure');this.status=status;}
}
function load<T>(path:string, dependencies:Record<string,unknown>):T {
  const target=new URL(path,import.meta.url);
  const output=ts.transpileModule(readFileSync(target,'utf8'),{fileName:target.pathname,
    compilerOptions:{module:ts.ModuleKind.CommonJS,target:ts.ScriptTarget.ES2022,jsx:ts.JsxEmit.ReactJSX}}).outputText;
  const symbols={};
  compileFunction(output,['require','exports'])((name:string)=>Object.hasOwn(dependencies,name)?dependencies[name]:external(name),symbols);
  return symbols as T;
}
function fixture(reply:(path:string)=>Response, canManage = true, admitted = true, actor = staffActor, activeSchool = school, activeCase = caseId){
  const trace:string[]=[];
  const api={ApiError, async response(path:string,token:string, ...rest:unknown[]){
    assert.equal(token,actor);
    assert.deepEqual(rest,[]);
    trace.push(path);
    return reply(path);
  }};
  const lib=load<typeof import('../lib/admission-document-register.ts')>('../lib/admission-document-register.ts',{
    'server-only':{},'./api':api,'./contracts':common,'./admission-document-content-contracts':contracts,
  });
  const route=load<typeof import('../app/workspace/[schoolId]/admissions/[caseId]/documents/page')>(
    '../app/workspace/[schoolId]/admissions/[caseId]/documents/page.tsx',{
    'next/navigation':{notFound(){throw denial;}},
    '../../../../../../lib/api':api,'../../../../../../lib/contracts':common,
    '../../../../../../lib/auth':{key:()=>staffKey},
    '../../../../../../lib/admission-document-register':lib,
    '../../../homework/frame':{HomeworkFrame:({children}:{children:unknown})=>children},
    '../../../my-report-cards/print-controls':{RevalidatePrivatePage:()=>null},
    '../../access':{
      async schoolForAdmissions(requested:string){
        if(!admitted||requested!==activeSchool)throw denial;
        return {school:{id:activeSchool,displayName:'Synthetic school',permissions:canManage?['admissions.read','admissions.documents.manage']:['admissions.read']},token:actor};
      },
      onAdmissionError(error:unknown):never{throw error;},
    },
  }).default;
  const renderCustody=async(searchParams:Record<string,string|string[]|undefined>)=>{
    const custody=load<typeof import('../app/workspace/[schoolId]/admissions/[caseId]/documents/custody/page')>(
      '../app/workspace/[schoolId]/admissions/[caseId]/documents/custody/page.tsx',{
        'next/navigation':{notFound(){throw denial;}},
        '../../../../../../../lib/api':api,'../../../../../../../lib/contracts':common,
        '../../../../../../../lib/auth':{key:()=>staffKey},
        '../../../../../../../lib/admission-document-register':lib,
        '../../../../homework/frame':{HomeworkFrame:({children}:{children:unknown})=>children},
        '../../../../my-report-cards/print-controls':{RevalidatePrivatePage:()=>null},
        '../../../access':{
          async schoolForAdmissions(requested:string){
            if(!admitted||requested!==activeSchool)throw denial;
            return {school:{id:activeSchool,displayName:'Synthetic school',permissions:canManage?['admissions.read','admissions.documents.manage']:['admissions.read']},token:actor};
          },
          onAdmissionError(error:unknown):never{throw error;},
        },
      }).default;
    return renderToStaticMarkup(await custody({params:Promise.resolve({schoolId:activeSchool,caseId:activeCase}),
      searchParams:Promise.resolve(searchParams)}));
  };
  return {trace,lib,renderCustody,selection:(idValue:string) => lib.sealDocumentStatusSelection(staffKey,actor,activeSchool,activeCase,idValue),
    custodySelection:(idValue:string)=>lib.sealDocumentCustodySelection(staffKey,actor,activeSchool,activeCase,idValue),
    render:async (searchParams:Record<string,string|string[]|undefined>=ctx)=>{
    const view=await route({params:Promise.resolve({schoolId:activeSchool,caseId:activeCase}),searchParams:Promise.resolve(searchParams)});
    return renderToStaticMarkup(view);
  }};
}
function href(html:string,label:string){
  const anchor=[...html.matchAll(/<a\b([^>]*)>([^<]*)<\/a>/g)].find(row=>row[2]===label);
  const raw=anchor?.[1].match(/\bhref="([^"]+)"/)?.[1];
  assert.ok(raw,'Missing exact action '+label);
  return new URL(raw.replaceAll('&amp;','&'),'https://synthetic.test');
}
test('staff document register shows only a bounded exact-case upload and scan page, not bytes, approval or review',async()=>{
  const rows=Array.from({length:17},(_,n)=>({...row(10+n,['PENDING','SCANNING','CLEAN','QUARANTINED'][n%4]),
    objectKey:'private-fixture-object',digest:'private-fixture-digest',reviewer:'private-fixture-human'}));
  const f=fixture(()=>Response.json(rows));
  const body=await f.render();
  for(const text of ['Synthetic slot 10','Pending upload','Awaiting scan result','Scan reports clean','Quarantined',
    'A clean scan does not mean an officer reviewed']) assert.ok(body.includes(text));
  assert.ok(!/Synthetic slot 26|private-fixture-|aria-label="Upload|download|<form/i.test(body));
  const next=href(body,'Next page');
  assert.equal(next.pathname,caseUrl+'/documents');
  assert.deepEqual(Object.fromEntries(next.searchParams),{...ctx,after:id(25)});
  const back=href(body,'Back to this admission case');
  assert.equal(back.pathname,caseUrl);
  assert.deepEqual(Object.fromEntries(back.searchParams),ctx);
  assert.deepEqual(f.trace,[native+'?limit=17']);
});
test('authorized same document page can be retried without treating an unverified result as empty or rendering a partial list',async()=>{
  const cursor=id(13);
  const replies=[
    ()=>Response.json([row(14)],{status:202}),
    ()=>Response.json([row(14)],{status:206}),
    ()=>Response.json([row(14)],{headers:{'Content-Range':'items 0-0/1'}}),
    ()=>Response.json([row(15),row(14)]),
    ()=>Response.json([row(14),row(14)]),
    ()=>Response.json([row(13)]),
    ()=>Response.json([row(14,'UNOBSERVED')]),
    ()=>{throw new ApiError(503);},
  ];
  for(const reply of replies){
    const f=fixture(reply);
    const body=await f.render({...ctx,after:cursor});
    assert.match(body,/The current page could not be verified/);
    assert.doesNotMatch(body,/Synthetic slot|Next page|First page|No document slots/);
    assert.deepEqual(Object.fromEntries(href(body,'Back to this admission case').searchParams),ctx);
    const exact=href(body,'Check this document page again');
    assert.equal(exact.pathname,caseUrl+'/documents');
    assert.deepEqual(Object.fromEntries(exact.searchParams),{...ctx,after:cursor});
    assert.deepEqual(f.trace,[native+'?limit=17&after='+cursor]);
  }
  const empty=fixture(()=>Response.json([]));
  const body=await empty.render({...ctx,after:cursor});
  assert.match(body,/No document slots were returned on this page/);
  assert.deepEqual(Object.fromEntries(href(body,'First page').searchParams),ctx);
});
test('paged document register refuses non-JSON bodies before offering an exact slot selector',async()=>{
  const cursor=id(13);
  const rows=[row(14,'CLEAN')];
  for(const media of ['text/plain',null]){
    let clean=false;
    const f=fixture(()=>clean
      ? Response.json(rows,{headers:{'Content-Type':'Application/JSON; Charset=UTF-8'}})
      : new Response(new TextEncoder().encode(JSON.stringify(rows)),{
          headers:media===null ? {} : {'Content-Type':media},
        }));
    const rejected=await f.render({...ctx,after:cursor});
    assert.match(rejected,/The current page could not be verified/);
    assert.doesNotMatch(rejected,/Synthetic slot 14|Scan reports clean|Check current status|[?&]slot=|No document slots|Next page|First page/);
    const retry=href(rejected,'Check this document page again');
    assert.equal(retry.pathname,caseUrl+'/documents');
    assert.deepEqual(Object.fromEntries(retry.searchParams),{...ctx,after:cursor});
    assert.deepEqual(f.trace,[native+'?limit=17&after='+cursor]);

    clean=true;
    const recovered=await f.render(Object.fromEntries(retry.searchParams));
    assert.match(recovered,/Synthetic slot 14/);
    assert.match(recovered,/Scan reports clean/);
    assert.doesNotMatch(recovered,/The current page could not be verified|No document slots/);
    const selected=href(recovered,'Check current status');
    assert.equal(selected.pathname,caseUrl+'/documents');
    const ticket=selected.searchParams.get('slot');
    assert.ok(ticket&&!ticket.includes(id(14)));
    assert.deepEqual(Object.fromEntries(selected.searchParams),{...ctx,after:cursor,slot:ticket});
    assert.deepEqual(f.trace,[native+'?limit=17&after='+cursor,native+'?limit=17&after='+cursor]);
  }
});

test('a paged register connection failure keeps the same authorized cursor and no document status until a fresh read',async()=>{
  const cursor=id(13);
  let unavailable=true;
  const f=fixture(()=>{
    if(unavailable)throw new TypeError('Private synthetic transport detail');
    return Response.json([row(14,'CLEAN')]);
  });
  const failed=await f.render({...ctx,after:cursor});
  assert.match(failed,/The current page could not be verified/);
  assert.doesNotMatch(failed,/Private synthetic transport detail|Synthetic slot 14|Scan reports clean|No document slots|Next page/);
  const retry=href(failed,'Check this document page again');
  assert.equal(retry.pathname,caseUrl+'/documents');
  assert.deepEqual(Object.fromEntries(retry.searchParams),{...ctx,after:cursor});
  assert.deepEqual(f.trace,[native+'?limit=17&after='+cursor]);
  unavailable=false;
  const recovered=await f.render(Object.fromEntries(retry.searchParams));
  assert.match(recovered,/Synthetic slot 14/);
  assert.match(recovered,/Scan reports clean/);
  assert.doesNotMatch(recovered,/The current page could not be verified|No document slots/);
  assert.deepEqual(f.trace,[native+'?limit=17&after='+cursor,native+'?limit=17&after='+cursor]);
});

test('document register never calls native listings without both staff gates or with an ambiguous selection',async()=>{
  for(const f of [fixture(()=>Response.json([row(14)]),false),fixture(()=>Response.json([row(14)]),true,false)]){
    await assert.rejects(f.render(),denial);
    assert.deepEqual(f.trace,[]);
  }
  for(const params of [{revisionAfter:'00'},{caseListAfter:[id(1),id(2)]},{after:'bad'},{invalid:'value'}]){
    const f=fixture(()=>Response.json([row(14)]));
    await assert.rejects(f.render(params),denial);
    assert.deepEqual(f.trace,[]);
  }
  for(const status of [401,403,404]){
    const f=fixture(()=>{throw new ApiError(status);});
    await assert.rejects(f.render(),ApiError);
    assert.deepEqual(f.trace,[native+'?limit=17']);
  }
});

test('staff can check one exact selected slot without reopening the page or fetching file content',async()=>{
  const selectedId=id(14), cursor=id(13);
  const f=fixture(()=>Response.json([{
    ...row(14,'QUARANTINED'),objectKey:'private-fixture-object',reviewer:'private-fixture-human',
  }]));
  const list=await f.render({...ctx,after:cursor});
  const open=href(list,'Check current status');
  assert.equal(open.pathname,caseUrl+'/documents');
  const ticket=open.searchParams.get('slot')!;
  assert.ok(ticket&&!ticket.includes(selectedId));
  assert.deepEqual(Object.fromEntries(open.searchParams),{...ctx,after:cursor,slot:ticket});
  assert.match(list,/aria-label="Check current status for Synthetic slot 14"/);
  const body=await f.render(Object.fromEntries(open.searchParams));
  assert.match(body,/Recorded upload and scan status/);
  assert.match(body,/<strong>Synthetic slot 14<\/strong>: Quarantined/);
  assert.doesNotMatch(body,/private-fixture-|Next page|No document slots|<form/);
  assert.deepEqual(Object.fromEntries(href(body,'Check this slot again').searchParams),{...ctx,after:cursor,slot:ticket});
  assert.deepEqual(Object.fromEntries(href(body,'Back to the document status page').searchParams),{...ctx,after:cursor});
  assert.deepEqual(Object.fromEntries(href(body,'Back to this admission case').searchParams),{...ctx,documentAfter:cursor});
  assert.deepEqual(f.trace,[native+'?limit=17&after='+cursor,native+'?limit=1&after='+cursor]);
});
test('same-label rows have unique visible slots and accessible links that recheck only their own native rows',async()=>{
  const cursor=id(13);
  const listed=[
    {...row(14,'PENDING'),label:'Café  Record'},
    {...row(15,'CLEAN'),label:'Café  Record'},
    {...row(16,'QUARANTINED'),label:'CAFE\u0301 Record'},
    row(17,'SCANNING'),
  ];
  const listing=native+'?limit=17&after='+cursor;
  const selectedQueries=[13,14,15].map(number=>native+'?limit=1&after='+id(number));
  const f=fixture(path=>{
    if(path===listing) return Response.json(listed);
    const selected=selectedQueries.indexOf(path);
    assert.notEqual(selected,-1,'Expected an exact native status check for the selected row');
    return Response.json([listed[selected]]);
  });
  const body=await f.render({...ctx,after:cursor});
  const listRows=[...body.matchAll(/<li>(.*?)<\/li>/gs)].map(m=>m[1]!);
  assert.equal(listRows.length,4);
  assert.match(listRows[0]!,/<strong>Café  Record<\/strong>.*Slot 1 on this page.*Pending upload/s);
  assert.match(listRows[1]!,/<strong>Café  Record<\/strong>.*Slot 2 on this page.*Scan reports clean/s);
  assert.match(listRows[2]!,/<strong>CAFE\u0301 Record<\/strong>.*Slot 3 on this page.*Quarantined/s);
  assert.match(listRows[3]!,/aria-label="Check current status for Synthetic slot 17"/);
  assert.doesNotMatch(listRows[3]!,/Slot [0-9]+ on this page/);
  assert.deepEqual(f.trace,[listing]);
  for(const listedRow of listed) assert.ok(!body.includes(listedRow.id));
  const tickets=new Set<string>();
  for(const [index, statusText] of ['Pending upload','Scan reports clean','Quarantined'].entries()){
    const listRow=listRows[index]!;
    assert.ok(listRow.includes('aria-label="Check current status for '+listed[index]!.label+
      ', slot '+(index+1)+' on this page"'));
    const target=href(listRow,'Check current status');
    assert.equal(target.pathname,caseUrl+'/documents');
    const ticket=target.searchParams.get('slot');
    assert.ok(ticket);
    tickets.add(ticket);
    assert.deepEqual(Object.fromEntries(target.searchParams),{...ctx,after:cursor,slot:ticket});
    const exact=await f.render(Object.fromEntries(target.searchParams));
    assert.ok(exact.includes('<strong>'+listed[index]!.label+'</strong>: '+statusText));
    assert.doesNotMatch(exact,/Slot [0-9]+ on this page|private-fixture-|<form/);
    assert.deepEqual(Object.fromEntries(href(exact,'Back to the document status page').searchParams),{...ctx,after:cursor});
  }
  assert.equal(tickets.size,3);
  assert.deepEqual(f.trace,[listing,...selectedQueries]);
  const noCapability=fixture(()=>Response.json(listed),false);
  await assert.rejects(noCapability.render({...ctx,after:cursor}),denial);
  assert.deepEqual(noCapability.trace,[]);
});
test('authored text cannot duplicate a numbered document link’s accessible name',async()=>{
  const cursor=id(13);
  const existing='Medical record';
  const listed=[
    {...row(14,'PENDING'),label:existing},
    {...row(15,'CLEAN'),label:existing},
    {...row(16,'QUARANTINED'),label:existing+', slot 1 on this page'},
  ];
  const listing=native+'?limit=17&after='+cursor;
  const selectedQueries=[13,14,15].map(number=>native+'?limit=1&after='+id(number));
  const f=fixture(path=>{
    if(path===listing)return Response.json(listed);
    const selected=selectedQueries.indexOf(path);
    assert.notEqual(selected,-1);
    return Response.json([listed[selected]]);
  });
  const body=await f.render({...ctx,after:cursor});
  const listRows=[...body.matchAll(/<li>(.*?)<\/li>/gs)].map(match=>match[1]!);
  assert.equal(listRows.length,3);
  const names=listRows.map(li=>li.match(/aria-label="([^"]+)"/)?.[1]);
  assert.equal(new Set(names).size,listed.length,'Every document action must have a distinct accessible name.');
  for(const [index,display] of ['Pending upload','Scan reports clean','Quarantined'].entries()){
    const listRow=listRows[index]!;
    assert.ok(listRow.includes('Slot '+(index+1)+' on this page'), 'Disambiguation is also visible.');
    const target=href(listRow,'Check current status');
    const ticket=target.searchParams.get('slot');
    assert.ok(ticket&&!ticket.includes(listed[index]!.id));
    assert.deepEqual(Object.fromEntries(target.searchParams),{...ctx,after:cursor,slot:ticket});
    const exact=await f.render(Object.fromEntries(target.searchParams));
    assert.ok(exact.includes('<strong>'+listed[index]!.label+'</strong>: '+display));
  }
  assert.deepEqual(f.trace,[listing,...selectedQueries]);
});

test('selected slot drops a missing or neighboring row and all unverified exact response envelopes',async()=>{
  const replies=[
    ()=>Response.json([]),
    ()=>Response.json([row(15,'CLEAN')]),
    ()=>Response.json([row(14),row(15,'CLEAN')]),
    ()=>Response.json([row(14,'UNOBSERVED')]),
    ()=>Response.json([row(14)],{status:206}),
    ()=>Response.json([row(14)],{headers:{'Content-Range':'items 0-0/1'}}),
    ()=>new Response(JSON.stringify([row(14)]),{headers:{'Content-Type':'text/plain'}}),
    ()=>new Response('{',{headers:{'Content-Type':'application/json'}}),
    ()=>{throw new ApiError(503);},
    ()=>{throw new DOMException('Synthetic timeout','TimeoutError');},
    ()=>{throw new TypeError('Synthetic fetch transport failed');},
  ];
  for(const reply of replies){
    const f=fixture(reply);
    const ticket=await f.selection(id(14));
    const body=await f.render({...ctx,slot:ticket});
    assert.match(body,/The selected document slot could not be verified/);
    assert.doesNotMatch(body,/Synthetic slot|Next page|No document slots|<form/);
    assert.deepEqual(Object.fromEntries(href(body,'Check this slot again').searchParams),{...ctx,slot:ticket});
    assert.deepEqual(f.trace,[native+'?limit=1&after='+id(13)]);
  }
});
test('exact slot selection retains staff and case gates and rejects mixed or invalid slot parameters',async()=>{
  for(const f of [fixture(()=>Response.json([row(14)]),false),fixture(()=>Response.json([row(14)]),true,false)]){
    await assert.rejects(f.render({slot:await f.selection(id(14))}),denial);
    assert.deepEqual(f.trace,[]);
  }
  for(const value of ['bad',[id(14),id(15)]]){
    const f=fixture(()=>Response.json([row(14)]));
    await assert.rejects(f.render({slot:value}),denial);
    assert.deepEqual(f.trace,[]);
  }
  for(const status of [401,403,404]){
    const f=fixture(()=>{throw new ApiError(status);});
    await assert.rejects(f.render({slot:await f.selection(id(14))}),ApiError);
    assert.deepEqual(f.trace,[native+'?limit=1&after='+id(13)]);
  }
});
test('exact document keyset read computes the PostgreSQL bytewise predecessor across UUID field boundaries',async()=>{
  const boundaries: Array<[string, string | undefined]> = [
    ['e8fa2a52-cbb5-4f76-9000-000000000000','e8fa2a52-cbb5-4f76-8fff-ffffffffffff'],
    ['e8fa2a52-cbb5-4f76-8000-000000000000','e8fa2a52-cbb5-4f76-7fff-ffffffffffff'],
    ['00000000-0000-0000-0000-000000000000',undefined],
  ];
  for(const [selected,after] of boundaries){
    const f=fixture(()=>Response.json([{...row(14),id:selected}]));
    assert.match(await f.render({slot:await f.selection(selected)}),/Synthetic slot 14/);
    assert.deepEqual(f.trace,[native+'?limit=1'+(after?'&after='+after:'')]);
  }
});

test('status preview never reinterprets an edited, expired, foreign-case, foreign-school, or other-session selection',async()=>{
  const original=fixture(()=>Response.json([row(14)]));
  const ticket=await original.selection(id(14));
  const otherSchool=fixture(()=>Response.json([row(14)]),true,true,staffActor,id(90));
  const otherCase=fixture(()=>Response.json([row(14)]),true,true,staffActor,school,id(91));
  const otherActor=fixture(()=>Response.json([row(14)]),true,true,'other-synthetic-staff');
  const past=Math.floor(Date.now()/1000)-301;
  const claims={school,caseId,slot:id(14),viewer:createHash('sha256').update(staffActor).digest('hex')};
  const wrongTime=await new EncryptJWT(claims).setProtectedHeader({alg:'dir',enc:'A256GCM'})
    .setIssuer('eduverse-web').setAudience('eduverse-admission-document-status-v1')
    .setIssuedAt(past).setExpirationTime(past+300).encrypt(staffKey);
  const wrongPurpose=await new EncryptJWT(claims).setProtectedHeader({alg:'dir',enc:'A256GCM'})
    .setIssuer('eduverse-web').setAudience('session').setIssuedAt().setExpirationTime('5m').encrypt(staffKey);
  for(const [f,slot] of [[otherSchool,ticket],[otherCase,ticket],[otherActor,ticket],
    [original,id(14)],[original,(ticket[0]==='A'?'B':'A')+ticket.slice(1)],[original,wrongTime],
    [original,wrongPurpose]] as const){
    const body=await f.render({slot});
    assert.match(body,/The selected document slot could not be verified/);
    assert.doesNotMatch(body,/Synthetic slot|Check this slot again/);
    assert.equal(href(body,'Back to the document status page').searchParams.has('slot'),false);
    assert.deepEqual(f.trace,[]);
  }
});

for(const [failure,error] of [
  ['throttled',new ApiError(429)],
  ['interrupted',new DOMException('Private interrupted read','AbortError')],
] as const) for(const selected of [false,true]){
  test(failure+' '+(selected?'exact slot':'paged register')+' GET retains exact read-only retry context',async()=>{
      const cursor=id(13);
      let available=false;
      const f=fixture(()=>{
        if(!available)throw error;
        return Response.json([row(14,'CLEAN')]);
      });
      const query={...ctx,after:cursor,...(selected?{slot:await f.selection(id(14))}:{})};
      const request=native+'?limit='+(selected?'1':'17')+'&after='+cursor;
      const unavailable=await f.render(query);
      assert.match(unavailable,selected?/The selected document slot could not be verified/:/The current page could not be verified/);
      assert.doesNotMatch(unavailable,/Private interrupted read|Synthetic slot 14|Scan reports clean|No document slots|Next page|Check current status|\/content/);
      const retry=href(unavailable,selected?'Check this slot again':'Check this document page again');
      assert.equal(retry.pathname,caseUrl+'/documents');
      assert.deepEqual(Object.fromEntries(retry.searchParams),query);
      assert.deepEqual(f.trace,[request]);
      available=true;
      const complete=await f.render(Object.fromEntries(retry.searchParams));
      assert.match(complete,/Synthetic slot 14/);
      assert.match(complete,/Scan reports clean/);
      assert.doesNotMatch(complete,/could not be verified/);
      assert.deepEqual(f.trace,[request,request]);
  });
}

const custodySlot=id(14),custodyNative=native+'/'+custodySlot+'/custody-evidence';
const evidence={recordedState:'SCANNING',bindingEvidence:'RECORDED',matchingVerdictEvidence:'CLEAN_ONLY',syntheticMetadataEvidence:'NOT_INSPECTED'};
const privateEvidence=(body:unknown=evidence)=>Response.json(body,{headers:{'Cache-Control':'no-store'}});
test('one deliberate slot status opens an opaque purpose-specific custody selection without prefetching or exposing its identity',async()=>{
  const cursor=id(13);
  const f=fixture(path=>{
    if(path===custodyNative)return privateEvidence();
    assert.ok(path===native+'?limit=17&after='+cursor||path===native+'?limit=1&after='+cursor);
    return Response.json([{...row(14,'SCANNING'),label:'Synthetic private label'}]);
  });
  const list=await f.render({...ctx,after:cursor});
  assert.doesNotMatch(list,/Inspect recorded custody evidence|\/custody-evidence/);
  const check=href(list,'Check current status');
  const status=await f.render(Object.fromEntries(check.searchParams));
  const link=href(status,'Inspect recorded custody evidence');
  assert.equal(link.pathname,caseUrl+'/documents/custody');
  const ticket=link.searchParams.get('selection');
  assert.ok(ticket&&!ticket.includes(custodySlot));
  assert.notEqual(ticket,check.searchParams.get('slot'));
  assert.deepEqual(Object.fromEntries(link.searchParams),{...ctx,after:cursor,selection:ticket});
  assert.deepEqual(f.trace,[native+'?limit=17&after='+cursor,native+'?limit=1&after='+cursor]);

  const body=await f.renderCustody(Object.fromEntries(link.searchParams));
  assert.match(body,/Awaiting scan result/);
  assert.match(body,/Version binding recorded/);
  assert.match(body,/Only matching clean verdict records/);
  assert.match(body,/Synthetic metadata not inspected/);
  assert.match(body,/do not attest to provider storage/);
  assert.doesNotMatch(body,/Synthetic private label|Download|review-ready|data:|\/content\/|<form/);
  assert.ok(!body.includes(custodySlot));
  assert.deepEqual(Object.fromEntries(href(body,'Back to the document status page').searchParams),{...ctx,after:cursor});
  assert.deepEqual(Object.fromEntries(href(body,'Check this evidence again').searchParams),{...ctx,after:cursor,selection:ticket});
  assert.deepEqual(f.trace,[native+'?limit=17&after='+cursor,native+'?limit=1&after='+cursor,custodyNative]);
});

test('custody evidence requires the separate current session and exact school/case selection before any native evidence call',async()=>{
  const make=fixture(()=>{throw new Error('No custody read');});
  const ticket=await make.custodySelection(custodySlot);
  assert.ok(ticket);
  const status=await make.selection(custodySlot);
  const parts=ticket.split('.');
  parts[3]=(parts[3][0]==='a'?'b':'a')+parts[3].slice(1);
  const now=Math.floor(Date.now()/1000);
  const expired=await new EncryptJWT({school,caseId,slot:custodySlot,viewer:createHash('sha256').update(staffActor).digest('hex')})
    .setProtectedHeader({alg:'dir',enc:'A256GCM'}).setIssuer('eduverse-web').setAudience('eduverse-admission-document-custody-evidence-v1')
    .setIssuedAt(now-600).setExpirationTime(now-300).encrypt(staffKey);
  for(const [f,selection] of [
    [make,status],[make,parts.join('.')],[make,expired],
    [fixture(()=>{throw denial;},true,true,'other actor'),ticket],
    [fixture(()=>{throw denial;},true,true,staffActor,id(90)),ticket],
    [fixture(()=>{throw denial;},true,true,staffActor,school,id(91)),ticket],
  ] as const){
    const body=await f.renderCustody({selection});
    assert.match(body,/No evidence is shown/);
    assert.doesNotMatch(body,/Only matching clean verdict records|Check this evidence again/);
    assert.deepEqual(f.trace,[]);
  }
  for(const f of [fixture(()=>{throw denial;},false),fixture(()=>{throw denial;},true,false)]){
    await assert.rejects(f.renderCustody({selection:ticket}),error=>error===denial);
    assert.deepEqual(f.trace,[]);
  }
  await assert.rejects(make.renderCustody({selection:ticket,slot:status}),error=>error===denial);
  assert.deepEqual(make.trace,[]);
});

test('custody reads fail closed for malformed, cacheable, partial or oversized evidence and retry only the same slot',async()=>{
  const headers={'Cache-Control':'no-store','Content-Type':'application/json'};
  let response:()=>Response=()=>privateEvidence();
  const f=fixture(path=>{assert.equal(path,custodyNative);return response();});
  const ticket=await f.custodySelection(custodySlot);
  assert.ok(ticket);
  const query={...ctx,after:id(13),selection:ticket};
  for(const rejected of [
    ()=>Response.json(evidence,{status:202,headers}),
    ()=>Response.json(evidence,{status:206,headers}),
    ()=>Response.json(evidence,{headers:{...headers,'Content-Range':'bytes 0-100/500'}}),
    ()=>Response.json(evidence),
    ()=>Response.json(evidence,{headers:{...headers,'Cache-Control':'public, no-store'}}),
    ()=>Response.json(evidence,{headers:{...headers,'Cache-Control':'no-store, NO-STORE'}}),
    ()=>Response.json(evidence,{headers:{...headers,'Cache-Control':'private="one,no-store,two"'}}),
    ()=>new Response(JSON.stringify(evidence),{headers:{...headers,'Content-Type':'text/plain'}}),
    ()=>new Response(JSON.stringify({...evidence,digest:'private-fixture-digest'}),{headers}),
    ()=>new Response('{"recordedState":"PENDING",'+JSON.stringify(evidence).slice(1),{headers}),
    ()=>privateEvidence({...evidence,bindingEvidence:'UNBOUND'}),
    ()=>privateEvidence({...evidence,matchingVerdictEvidence:'UNKNOWN'}),
    ()=>new Response(JSON.stringify(evidence)+' '.repeat(1025),{headers}),
    ()=>new Response(new Uint8Array([0xff,0xfe]),{headers}),
  ]){
    response=rejected;
    f.trace.length=0;
    const body=await f.renderCustody(query);
    assert.match(body,/No evidence is shown/);
    assert.doesNotMatch(body,/Version binding recorded|Only matching clean verdict records|private-fixture/);
    assert.deepEqual(Object.fromEntries(href(body,'Check this evidence again').searchParams),query);
    assert.deepEqual(f.trace,[custodyNative]);
  }
  response=()=>privateEvidence({...evidence,recordedState:'PENDING',bindingEvidence:'UNBOUND',matchingVerdictEvidence:'NOT_BOUND',syntheticMetadataEvidence:'OTHER_VERSION'});
  assert.match(await f.renderCustody(query),/No recorded binding to compare/);
  response=()=>privateEvidence({...evidence,recordedState:'QUARANTINED',matchingVerdictEvidence:'NON_CLEAN_PRESENT',syntheticMetadataEvidence:'MATCHING_VERSION'});
  assert.match(await f.renderCustody(query),/Matching non-clean verdict record present/);
  for(const status of [401,403,404]){
    response=()=>{throw new ApiError(status);};
    await assert.rejects(f.renderCustody(query),error=>error instanceof ApiError&&error.status===status);
  }
});
