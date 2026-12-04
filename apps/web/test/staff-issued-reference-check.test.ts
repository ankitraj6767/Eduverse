import assert from 'node:assert/strict';
import { existsSync, readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { dirname, resolve } from 'node:path';
import { test } from 'node:test';
import { fileURLToPath } from 'node:url';
import { compileFunction } from 'node:vm';
import ts from 'typescript';
import { createElement, type ReactNode } from 'react';
import { renderToStaticMarkup } from 'react-dom/server';

const web=fileURLToPath(new URL('../',import.meta.url)), external=createRequire(import.meta.url);
const origin='https://invoice.example.test', token='synthetic-fee-reader', key=new Uint8Array(32).fill(27);
const school={id:'a7110010-0000-4000-8000-000000000001',slug:'synthetic',displayName:'Synthetic school'};
const other='a7110010-0000-4000-8000-000000000002', plan='a7110010-0000-4000-8000-000000000003';
const id='a7110010-0000-4000-8000-000000000004', student='a7110010-0000-4000-8000-000000000005';
const ref='FEE-'+'A'.repeat(32), issuedAt='2026-12-01T09:00:12.123456Z';
const member='/api/v1/me/schools', base='/api/v1/schools/'+school.id+'/fee-invoices', exact=base+'/'+id;
const nativeLookup=base+'/issued/reference-lookup', nav='/workspace/'+school.id+'/fees/invoices';
const locator={id,planId:plan,issuedAt};
const invoice={invoice:{...locator,reference:ref,currency:'INR',currencyMinorDigits:2,
  state:'ISSUED',studentId:student,createdAt:'2026-12-01T08:00:00Z',revision:1},
  lines:[{label:'Synthetic confidential fee line',amountMinor:200,dueOn:'2026-12-01'}],totalMinor:200};
const root='app/workspace/[schoolId]/fees/invoices/';
const whole=(body:unknown, cache='no-store')=>Response.json(body,{headers:{'Cache-Control':cache}});

function makeFixture({crossOrigin=false, rotateAt=Infinity, memberRights, locateReply, detailReply}: {
  crossOrigin?:boolean; rotateAt?:number; memberRights?:(round:number)=>string[];
  locateReply?:()=>Response; detailReply?:(round:number)=>Response;
}={}){
  const loaded=new Map<string,Record<string,unknown>>(), calls:{ path:string; method:string; body:unknown }[]=[];
  let tokenReads=0, memberReads=0, exactReads=0;
  const fetchFixture:typeof fetch=async(url,opts)=>{
    assert.ok(url instanceof URL);
    assert.equal(url.origin, origin);
    assert.equal(url.search, '');
    assert.equal(opts?.cache, 'no-store');
    assert.equal(new Headers(opts?.headers).get('Authorization'),'Bearer '+token);
    const path=url.pathname, method=opts?.method??'GET', body=opts?.body?JSON.parse(String(opts.body)):undefined;
    calls.push({path,method,body});
    if(path===member){
      return whole([{...school,permissions:memberRights?.(++memberReads)??['fees.read']},
        {id:other,slug:'other',displayName:'Other school',permissions:['fees.read']}]);
    }
    if(path===nativeLookup){assert.equal(method,'POST');assert.deepEqual(body,{reference:ref});return locateReply?.()??whole(locator);}
    if(path===exact){assert.equal(method,'GET');return detailReply?.(++exactReads)??whole(invoice,'no-cache, no-store, max-age=0, must-revalidate');}
    return new Response(null,{status:404});
  };
  function load(file:string):Record<string,unknown>{
    const old=loaded.get(file);if(old)return old;
    const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,esModuleInterop:true,ignoreDeprecations:'6.0'}});
    assert.deepEqual(diagnostics,[]);
    const module={exports:{}};loaded.set(file,module.exports);
    const local=(name:string):unknown=>{
      if(name==='server-only')return {};
      if(name==='next/headers')return {headers:async()=>new Headers({origin:crossOrigin?'https://other.example.test':origin})};
      if(name==='next/navigation')return {notFound:()=>{throw new Error('not found');},redirect:()=>{throw new Error('redirect');}};
      if(!name.startsWith('.'))return external(name);
      const path=resolve(dirname(file),name);
      if(path===resolve(web,'lib/auth'))return {key:()=>key,appOrigin:()=>origin,sessionToken:async()=>++tokenReads>=rotateAt?'rotated':token};
      if(path.endsWith('/fees/frame'))return {FeeFrame:({children}:{children:ReactNode})=>createElement('main',{},children)};
      return load([path,path+'.ts',path+'.tsx'].find(existsSync)??path);
    };
    compileFunction(outputText,['require','module','exports','fetch','process'],{filename:file})(local,module,module.exports,
      fetchFixture,{env:{EDUVERSE_API_ORIGIN:origin}});
    return module.exports;
  }
  const action=load(resolve(web,root+'issued-reference-action.ts')) as typeof import('../app/workspace/[schoolId]/fees/invoices/issued-reference-action.ts');
  return {calls,async submit(values=[ref.toLowerCase()],schoolId=school.id){
    const form=new FormData();for(const value of values)form.append('reference',value);
    return action.checkIssuedReference(schoolId,null,form);
  },async render(url:string,schoolId=school.id){
    const selection=url.split('/').at(-1)!;
    const page=load(resolve(web,root+'reference-check/[selection]/page.tsx')) as {
      default:(opts:{params:Promise<{schoolId:string;selection:string}>})=>Promise<ReactNode>;
    };
    return renderToStaticMarkup(await page.default({params:Promise.resolve({schoolId,selection})}));
  }};
}

test('staff reference confirmation is fresh, exact, sealed and read only through the real server rendering seam',async()=>{
  const f=makeFixture(), result=await f.submit([' '+ref.toLowerCase()+' ']);
  if(result.kind!=='verified')assert.fail('Expected a complete verified locator');
  assert.match(result.url,new RegExp('^'+nav+'/reference-check/'));
  assert.ok(!result.url.includes(ref)&&!result.url.includes(id)&&!result.url.includes(plan));
  assert.deepEqual(f.calls.map(({path,method})=>[path,method]),[[member,'GET'],[nativeLookup,'POST'],[exact,'GET'],[member,'GET']]);
  const html=await f.render(result.url);
  assert.match(html,/The school has recorded this exact invoice as issued/);
  assert.match(html,new RegExp(nav+'/'+id));
  assert.ok(!html.includes(ref)&&!html.includes(student)&&!html.includes('Synthetic confidential fee line'));
  assert.doesNotMatch(html,/ledger|payment|balance|receipt|export/i);
  const before=f.calls.length;
  await assert.rejects(f.render(result.url,other),/not found/);
  assert.deepEqual(f.calls.slice(before).map(({path})=>path),[member]);
  assert.equal(f.calls.filter(({method})=>method!=='GET').length,1);
});

test('invalid, incomplete, denied, changed or rotated reference proofs never return an opening link',async()=>{
  const json={'Content-Type':'application/json','Cache-Control':'no-store'};
  const fixtures=[
    makeFixture({crossOrigin:true}),makeFixture({rotateAt:2}),makeFixture({memberRights:()=>['fees.manage','fees.issue']}),
    makeFixture({memberRights:n=>n===1?['fees.read']:[]}),
    makeFixture({locateReply:()=>new Response(JSON.stringify(locator),{status:206,headers:json})}),
    makeFixture({locateReply:()=>new Response(JSON.stringify(locator),{headers:{...json,'Content-Range':'bytes 1-9/60'}})}),
    makeFixture({locateReply:()=>Response.json(locator)}),
    makeFixture({locateReply:()=>whole({...locator,reference:ref})}),
    makeFixture({locateReply:()=>new Response(null,{status:404})}),
    makeFixture({detailReply:()=>Response.json(invoice)}),
    makeFixture({detailReply:()=>whole({...invoice,invoice:{...invoice.invoice,issuedAt:'2026-12-01T09:00:12.123455Z'}})}),
    makeFixture({detailReply:()=>whole({...invoice,invoice:{...invoice.invoice,reference:'FEE-'+'B'.repeat(32)}})}),
    makeFixture({detailReply:()=>whole({...invoice,invoice:{...invoice.invoice,planId:other}})}),
    makeFixture({detailReply:()=>whole({...invoice,invoice:{...invoice.invoice,state:'DRAFT',issuedAt:null}})}),
  ];
  for(const f of fixtures){
    assert.deepEqual(await f.submit(),{kind:'unavailable'});
    assert.ok(f.calls.every(({path,method})=>[member,nativeLookup,exact].includes(path)&&
      (method==='GET'||(method==='POST'&&path===nativeLookup))));
  }
  for(const values of [[],['',''],[ref+'\n'],['https://example.test'],['FEE-12345']]){
    const f=makeFixture();assert.deepEqual(await f.submit(values),{kind:'unavailable'});assert.deepEqual(f.calls,[]);
  }
});

test('the sealed result fails neutral if its exact invoice is unavailable at actual server render',async()=>{
  const f=makeFixture({detailReply:n=>n===1?whole(invoice):new Response(JSON.stringify(invoice),
    {status:206,headers:{'Content-Type':'application/json','Cache-Control':'no-store'}})});
  const result=await f.submit();
  if(result.kind!=='verified')assert.fail('Expected initially verified locator');
  const html=await f.render(result.url);
  assert.match(html,/Could not verify this exact issued invoice/);
  assert.ok(!html.includes(ref)&&!html.includes(id)&&!html.includes(student));
  assert.doesNotMatch(html,/Open the authorized invoice|Synthetic confidential fee line/);
});
