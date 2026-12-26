import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {compileFunction} from 'node:vm';
import {test} from 'node:test';
import {createHash} from 'node:crypto';
import {EncryptJWT} from 'jose';
import {type ReactNode} from 'react';
import {renderToStaticMarkup} from 'react-dom/server';
import ts from 'typescript';
import * as schoolContracts from '../lib/contracts.ts';
import * as staffContracts from '../lib/staff-helpdesk-contracts.ts';

const external=createRequire(import.meta.url),key=new Uint8Array(32).fill(33),token='synthetic-category-manager';
const id=(n:number)=>'a132f05e-8f27-4018-8000-'+String(n).padStart(12,'0');
const scope={school:id(1),category:id(2),code:'SUPPORT'};
const row={id:scope.category,code:scope.code,label:'Synthetic current label',enabled:false,revision:8};
const school={id:scope.school,slug:'synthetic',displayName:'Synthetic school',permissions:['helpdesk.categories.manage']};
const denied=new Error('Synthetic denial');
function load(file:URL,deps:Record<string,unknown>){
  const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file.pathname,reportDiagnostics:true,
    compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,esModuleInterop:true,ignoreDeprecations:'6.0'}});
  assert.deepEqual(diagnostics,[]);
  const module={exports:{}};
  compileFunction(outputText,['require','module','exports'],{filename:file.pathname})((name:string)=>{
    if(name in deps)return deps[name];
    if(!name.startsWith('.'))return external(name);
    assert.fail('Uninstrumented relative module: '+name);
  },module,module.exports);
  return module.exports;
}
const privateJson=(value:unknown,extra:Record<string,string>={},status=200)=>new Response(JSON.stringify(value),{status,
  headers:{'content-type':'application/json','cache-control':'no-store',...extra}});
function fixture(){
  const calls:string[]=[];
  let bearer=token,active=true,configure=true,revokeAfter=false,rotateAfter=false;
  let category=()=>privateJson(row);
  const lib=load(new URL('../lib/helpdesk-category-observation.ts',import.meta.url),{
    'server-only':{},'./contracts':schoolContracts,'./staff-helpdesk-contracts':staffContracts,
    './api':{response:async(path:string,received:string,...other:unknown[])=>{
      assert.equal(received,token);assert.deepEqual(other,[]);calls.push(path);
      if(path==='/api/v1/me/schools')return privateJson(active?[school]:[]);
      if(path==='/api/v1/schools/'+scope.school+'/helpdesk/capabilities')return privateJson({canRead:false,canManage:false,canConfigure:configure});
      assert.equal(path,'/api/v1/schools/'+scope.school+'/helpdesk/categories/'+scope.category);
      if(revokeAfter)active=false;if(rotateAfter)bearer='rotated';return category();
    }}
  }) as typeof import('../lib/helpdesk-category-observation');
  const prefix='../../../../../../lib/';
  const Page=(load(new URL('../app/workspace/[schoolId]/helpdesk/categories/current/page.tsx',import.meta.url),{
    'next/navigation':{notFound:()=>{throw denied;},redirect:()=>{throw denied;}},
    [prefix+'auth']:{key:()=>key,sessionToken:async()=>bearer},
    [prefix+'helpdesk-category-observation']:lib,[prefix+'staff-helpdesk-contracts']:staffContracts,
    '../../../homework/frame':{HomeworkFrame:({children}:{children:ReactNode})=>children},
    '../../../my-report-cards/print-controls':{RevalidatePrivatePage:()=>null}
  }) as typeof import('../app/workspace/[schoolId]/helpdesk/categories/current/page')).default;
  const Directory=(load(new URL('../app/workspace/[schoolId]/helpdesk/categories/page.tsx',import.meta.url),{
    'next/navigation':{notFound:()=>{throw denied;}},
    '../../../../../lib/auth':{key:()=>key,sessionToken:async()=>bearer},
    '../../../../../lib/helpdesk-category-observation':lib,'../../../../../lib/staff-helpdesk-contracts':staffContracts,
    '../../../../../lib/academic-view':{academicView:(p:Promise<unknown>)=>p},
    '../../../../../lib/staff-helpdesk-api':{listStaffHelpdeskCategories:async()=>[row,{...row,id:id(3),code:'OTHER',label:'Other'}]},
    '../../homework/frame':{HomeworkFrame:({children}:{children:ReactNode})=>children},
    '../../homework/homework.module.css':{},'../access':{staffHelpdeskAccess:async()=>({school,token})},
    '../forms':{CategoryForm:()=>null}
  }) as typeof import('../app/workspace/[schoolId]/helpdesk/categories/page')).default;
  return {lib,calls,rotate:()=>{bearer='rotated';},disable:()=>{configure=false;},revoke:()=>{active=false;},revokeAfter:()=>{revokeAfter=true;},
    rotateAfter:()=>{rotateAfter=true;},setCategory:(next:()=>Response)=>{category=next;},
    directory:async()=>renderToStaticMarkup(await Directory({params:Promise.resolve({schoolId:scope.school}),searchParams:Promise.resolve({})})),
    render:async(selection:string,schoolId=scope.school,extra:Record<string,string>={})=>renderToStaticMarkup(await Page({
      params:Promise.resolve({schoolId}),searchParams:Promise.resolve({selection,...extra})}))};
}
const member='/api/v1/me/schools',root='/api/v1/schools/'+scope.school+'/helpdesk',point=root+'/categories/'+scope.category;
test('known directory rows seal distinct exact category selections without additional lookups or raw ids in links',async()=>{
  const f=fixture(),html=await f.directory();
  const found=[...html.matchAll(/href="([^"]+)" referrerPolicy="no-referrer">Check current category record/gi)];
  assert.equal(found.length,2);
  const urls=found.map(m=>new URL(m[1].replaceAll('&amp;','&'),'https://fixture.invalid'));
  assert.ok(urls.every(u=>u.pathname.endsWith('/helpdesk/categories/current')&&!u.href.includes(scope.category)&&!u.href.includes(id(3))));
  assert.deepEqual(await f.lib.openCategoryObservation(key,token,scope.school,urls[0].searchParams.get('selection')!),scope);
  assert.deepEqual(await f.lib.openCategoryObservation(key,token,scope.school,urls[1].searchParams.get('selection')!),{...scope,category:id(3),code:'OTHER'});
  assert.deepEqual(f.calls,[]);
});
test('exact current configuration is read once, re-authorized and never presented as mutation evidence',async()=>{
  const f=fixture(),selection=await f.lib.sealCategoryObservation(key,token,scope);
  const html=await f.render(selection);
  assert.match(html,/Synthetic current label/);assert.match(html,/Disabled for new tickets/);assert.match(html,/Current revision<\/dt><dd>8/);
  assert.match(html,/does not confirm a previous save/);assert.doesNotMatch(html,/<form|<button/);
  assert.deepEqual(f.calls,[member,root+'/capabilities',point,member,root+'/capabilities']);
});
test('malformed, cross-school, wrong bearer and disabled capability refuse before point read',async()=>{
  for(const kind of ['malformed','peer','rotated','disabled','revoked','extra','expired'] as const){
    const f=fixture();let selection=await f.lib.sealCategoryObservation(key,token,scope);
    if(kind==='expired'){
      const audience='eduverse-helpdesk-category-observation-v1',now=Math.floor(Date.now()/1000);
      const binding=createHash('sha256').update(audience).update('\0').update(token).digest('hex');
      selection=await new EncryptJWT({...scope,binding}).setProtectedHeader({alg:'dir',enc:'A256GCM'}).setIssuer('eduverse-web').setAudience(audience)
        .setIssuedAt(now-600).setExpirationTime(now-60).encrypt(key);
    }
    if(kind==='revoked')f.revoke();
    if(kind==='rotated')f.rotate();if(kind==='disabled')f.disable();
    await assert.rejects(f.render(kind==='malformed'?'invalid':selection,kind==='peer'?id(4):scope.school,kind==='extra'?{other:'1'}:{}),denied);
    assert.ok(!f.calls.includes(point));
  }
});
test('late revocation or mocked request-token mismatch fails closed after point observation',async()=>{
  for(const revoke of [true,false]){
    const f=fixture(),selection=await f.lib.sealCategoryObservation(key,token,scope);
    if(revoke)f.revokeAfter();else f.rotateAfter();
    await assert.rejects(f.render(selection),denied);assert.equal(f.calls.filter(v=>v===point).length,1);
  }
});
test('wrong category identity or closed envelope refusal never displays the returned category',async()=>{
  for(const wrong of [()=>privateJson({...row,id:id(3)}),()=>privateJson({...row,code:'OTHER'}),()=>privateJson({...row,extra:true}),
    ()=>privateJson(row,{'cache-control':'private'}),()=>privateJson(row,{'content-range':'bytes 0-2/3'}),()=>privateJson(row,{},206),
    ()=>new Response(JSON.stringify(row).replace('"revision":8','"revision":7,"revision":8'),{headers:{'content-type':'application/json','cache-control':'no-store'}})]){
    const f=fixture(),selection=await f.lib.sealCategoryObservation(key,token,scope);f.setCategory(wrong);
    const html=await f.render(selection);assert.match(html,/could not be verified/);assert.doesNotMatch(html,/Synthetic current label/);
    assert.equal(f.calls.filter(v=>v===point).length,1);
  }
});

test('exact wire revision lexeme and UUID spelling are checked before JS normalization',async()=>{
  const header={'content-type':'application/json','cache-control':'no-store'};
  const raw=JSON.stringify(row);
  const malformed=[
    ...['8.0','8.00000000000000001','8e0','-0','9007199254740991.1','9007199254740992','"8"'].map(value=>raw.replace('"revision":8','"revision":'+value)),
    raw.replace(scope.category,scope.category.toUpperCase()),
    raw.replace(scope.category,'\\u0061'+scope.category.slice(1)),
    raw.replace('"revision":8','"revision":8,"rev\\u0069sion":9'),
  ];
  for(const body of malformed){
    const f=fixture(),selection=await f.lib.sealCategoryObservation(key,token,scope);
    f.setCategory(()=>new Response(body,{headers:header}));
    const html=await f.render(selection);
    assert.match(html,/could not be verified/);assert.doesNotMatch(html,/Synthetic current label/);
    assert.equal(f.calls.filter(v=>v===point).length,1);
  }
  for(const revision of [0,Number.MAX_SAFE_INTEGER]){
    const f=fixture(),selection=await f.lib.sealCategoryObservation(key,token,scope);
    f.setCategory(()=>privateJson({...row,revision}));
    const html=await f.render(selection);
    assert.ok(html.includes('<dt>Current revision</dt><dd>'+String(revision)+'</dd>'));
    assert.deepEqual(f.calls,[member,root+'/capabilities',point,member,root+'/capabilities']);
  }
});
