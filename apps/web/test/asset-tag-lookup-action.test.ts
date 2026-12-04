import assert from 'node:assert/strict';
import { existsSync, readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { dirname, resolve } from 'node:path';
import { test } from 'node:test';
import { fileURLToPath } from 'node:url';
import { compileFunction } from 'node:vm';
import ts from 'typescript';
import { renderToStaticMarkup } from 'react-dom/server';
import type { ReactNode } from 'react';
import { openAssetRegister } from '../lib/asset-register-ticket.ts';

const web=fileURLToPath(new URL('../',import.meta.url)), external=createRequire(import.meta.url);
const origin='https://assets.example.test', token='asset-session', key=new Uint8Array(32).fill(29);
const school={id:'f1000000-0000-4000-8000-000000000001',slug:'asset',displayName:'Synthetic school'};
const category='f1000000-0000-4000-8000-000000000002', asset='f1000000-0000-4000-8000-000000000003';
const neighbor='f1000000-0000-4000-8000-000000000004';
const typed=' typed.ASSET-7 ', canonical='TYPED.ASSET-7';
const member='/api/v1/me/schools', base='/api/v1/schools/'+school.id+'/inventory/assets';
const caps=base+'/capabilities', lookup=base+'/tag-lookup', exact=base+'/categories/'+category+'/items/'+asset;
const hit={id:asset,categoryId:category,state:'AVAILABLE'}, row={...hit,tag:canonical,label:'Verified asset',
  categoryLabel:'Synthetic category',registeredOn:'2026-08-11',revision:0};
const root='app/workspace/[schoolId]/inventory-assets/';
const whole=(body:unknown)=>Response.json(body,{headers:{'cache-control':'no-store'}});
function fixture({crossOrigin=false,rotateAt=Infinity,capReply,lookupReply,detailReply}:{
  crossOrigin?:boolean; rotateAt?:number; capReply?:(n:number)=>Response;
  lookupReply?:()=>Response; detailReply?:(n:number)=>Response;
}={}){
  const modules=new Map<string,Record<string,unknown>>(), calls:{method:string;path:string;body:unknown}[]=[];
  let tokenReads=0, capReads=0, details=0;
  const fetchFixture:typeof fetch=async(url,options)=>{
    assert.ok(url instanceof URL);
    assert.equal(url.search,'');
    assert.equal(options?.cache,'no-store');
    assert.equal(new Headers(options?.headers).get('authorization'),'Bearer '+token);
    const path=url.pathname, method=options?.method??'GET', body=options?.body?JSON.parse(String(options.body)):undefined;
    calls.push({method,path,body});
    if(path===member)return whole([{...school,permissions:['inventory.assets.read']}]);
    if(path===caps)return capReply?.(++capReads)??whole({canRead:true,canManage:true});
    if(path===lookup){assert.equal(method,'POST');assert.deepEqual(body,{tag:canonical});return lookupReply?.()??whole(hit);}
    if(path===exact){assert.equal(method,'GET');return detailReply?.(++details)??whole(row);}
    return new Response(null,{status:404});
  };
  function load(file:string):Record<string,unknown>{
    const old=modules.get(file);if(old)return old;
    const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,esModuleInterop:true,ignoreDeprecations:'6.0'}});
    assert.deepEqual(diagnostics,[]);
    const module={exports:{}};modules.set(file,module.exports);
    const local=(name:string):unknown=>{
      if(name==='server-only')return {};
      if(name==='next/headers')return {headers:async()=>new Headers({origin:crossOrigin?'https://external.example':origin})};
      if(name==='next/navigation')return {notFound:()=>{throw new Error('not found');},redirect:()=>{throw new Error('redirect');}};
      if(name==='next/link')return 'a';
      if(name.endsWith('.module.css'))return {assets:'assets'};
      if(!name.startsWith('.'))return external(name);
      const path=resolve(dirname(file),name);
      if(path===resolve(web,'lib/auth'))return {key:()=>key,appOrigin:()=>origin,
        sessionToken:async()=>++tokenReads>=rotateAt?'rotated-session':token};
      if(path.endsWith('/my-report-cards/print-controls'))return {RevalidatePrivatePage:()=>null};
      if(path.endsWith('/inventory-assets/tag-lookup-form'))return {AssetTagLookupForm:()=>null};
      if(path.endsWith('/inventory-assets/manage-form'))return {AssetManageForm:()=>assert.fail('Tag detail must not show a write form')};
      return load([path,path+'.ts',path+'.tsx'].find(existsSync)??path);
    };
    compileFunction(outputText,['require','module','exports','fetch','process'],{filename:file})(local,module,module.exports,
      fetchFixture,{env:{EDUVERSE_API_ORIGIN:origin}});
    return module.exports;
  }
  const action=load(resolve(web,root+'tag-lookup-action.ts')) as typeof import('../app/workspace/[schoolId]/inventory-assets/tag-lookup-action.ts');
  return {calls,async submit({values=[typed],schoolId=school.id}: {values?:string[];schoolId?:string}={}){
    const form=new FormData();for(const value of values)form.append('tag',value);
    return action.lookupAssetTag(schoolId,null,form);
  },async open(url:string){
    const value=new URL(url,origin).searchParams.get('selection');
    assert.ok(value);
    const page=load(resolve(web,root+'page.tsx')) as {
      default:(options:{params:Promise<{schoolId:string}>;searchParams:Promise<{selection:string}>})=>Promise<ReactNode>;
    };
    return renderToStaticMarkup(await page.default({params:Promise.resolve({schoolId:school.id}),searchParams:Promise.resolve({selection:value})}));
  }};
}

test('verified typed tag creates only an exact read-only, encrypted, session-bound record link',async()=>{
  const f=fixture(), result=await f.submit();
  assert.equal(result.kind,'found');
  if(result.kind!=='found')assert.fail('Expected exact found link');
  assert.doesNotMatch(result.url,/TYPED|tag=|ASSET-7/i);
  const selection=new URL(result.url,origin).searchParams.get('selection')!;
  assert.deepEqual(await openAssetRegister(key,selection,token,school.id),{kind:'tag-detail',category,asset});
  assert.equal(await openAssetRegister(key,selection,'rotated-session',school.id),null);
  assert.equal(await openAssetRegister(key,selection,token,neighbor),null);
  assert.doesNotMatch(JSON.stringify(result),/TYPED|ASSET-7|Verified asset/i);
  assert.deepEqual(f.calls.map(({path,method})=>[path,method]),[
    [member,'GET'],[caps,'GET'],[lookup,'POST'],[exact,'GET'],[member,'GET'],[caps,'GET']]);
  const html=await f.open(result.url);
  assert.match(html,/Verified asset/);
  assert.doesNotMatch(html,/Check exact tag|Confirm change/);
  assert.equal(f.calls.filter(({method})=>method!=='GET').length,1);
});

test('tag proof refuses malformed, wrong scope, partial, or revoked inputs without a fallback',async()=>{
  const validShape=JSON.stringify(hit), json={'content-type':'application/json','cache-control':'no-store'};
  const fixtures=[
    fixture({crossOrigin:true}),fixture({rotateAt:2}),fixture({capReply:n=>whole({canRead:n<2,canManage:true})}),
    fixture({capReply:()=>Response.json({canRead:true,canManage:true})}),
    fixture({lookupReply:()=>new Response(validShape,{status:206,headers:json})}),
    fixture({lookupReply:()=>new Response(validShape,{headers:{...json,'content-range':'bytes 0-15/40'}})}),
    fixture({lookupReply:()=>Response.json(hit)}),
    fixture({lookupReply:()=>new Response(validShape,{headers:{...json,'content-type':'text/plain'}})}),
    fixture({lookupReply:()=>whole({...hit,rawTag:canonical})}),
    fixture({lookupReply:()=>new Response(null,{status:404})}),
    fixture({lookupReply:()=>new Response(null,{status:403})}),
    fixture({detailReply:()=>whole({...row,categoryId:neighbor})}),
    fixture({detailReply:()=>whole({...row,tag:'NEIGHBOR'})}),
    fixture({detailReply:()=>whole({...row,state:'RETIRED'})}),
    fixture({detailReply:()=>new Response(JSON.stringify(row),{status:206,headers:json})}),
  ];
  for(const f of fixtures){
    assert.deepEqual(await f.submit(),{kind:'unavailable'});
    assert.ok(f.calls.every(({path,method})=>[member,caps,lookup,exact].includes(path)&&
      (method==='GET'||(method==='POST'&&path===lookup))));
  }
  for(const values of [['https://example.test'],['ITEM','OTHER'],['Ａ'],['ITEM\n'],[],['']]){
    const f=fixture();assert.deepEqual(await f.submit({values}),{kind:'unavailable'});assert.deepEqual(f.calls,[]);
  }
  const foreign=fixture();
  assert.deepEqual(await foreign.submit({schoolId:neighbor}),{kind:'unavailable'});
  assert.deepEqual(foreign.calls.map(({path})=>path),[member]);
});

test('a later incomplete exact detail renders neither the looked-up record nor a write form',async()=>{
  const f=fixture({detailReply:n=>n===1?whole(row):new Response(JSON.stringify(row),{status:206,
    headers:{'content-type':'application/json','cache-control':'no-store'}})});
  const result=await f.submit();
  if(result.kind!=='found')assert.fail('Expected initially verified link');
  const html=await f.open(result.url);
  assert.match(html,/Could not verify this exact asset/);
  assert.doesNotMatch(html,/Verified asset|TYPED|ASSET-7|Confirm change/);
  assert.equal(f.calls.filter(({method})=>method!=='GET').length,1);
});
