import assert from 'node:assert/strict';
import {existsSync,readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {dirname,resolve} from 'node:path';
import {test} from 'node:test';
import {fileURLToPath} from 'node:url';
import {compileFunction} from 'node:vm';
import {createElement,type ReactNode} from 'react';
import {renderToStaticMarkup} from 'react-dom/server';
import ts from 'typescript';
import {sealAssetRegister} from '../lib/asset-register-ticket.ts';

type AssetState='AVAILABLE'|'OUT_OF_SERVICE'|'RETIRED';
const web=fileURLToPath(new URL('../',import.meta.url)),external=createRequire(import.meta.url);
const id=(n:number)=>'9bbf4cdc-58fd-4315-8f17-'+String(n).padStart(12,'0');
const school={id:id(1),slug:'synthetic-school',displayName:'Synthetic school'};
const category=id(11),asset=id(12),token='synthetic-asset-staff',origin='http://127.0.0.1:8080';
const key=new Uint8Array(32).fill(69);
const member='/api/v1/me/schools',base='/api/v1/schools/'+school.id+'/inventory/assets';
const exact=base+'/categories/'+category+'/items/'+asset,history=exact+'/state-events';
const denied=new Error('Synthetic not found'),changedOn='2026-11-27',changedAt='2026-11-26T21:00:00Z';
const event=(revision:number,beforeState:AssetState,afterState:AssetState)=>({
  id:id(100+revision),assetRevision:revision,beforeState,afterState,changedOn,changedAt,
});
const opening=event(3,'AVAILABLE','OUT_OF_SERVICE'),retire=event(7,'OUT_OF_SERVICE','RETIRED');

function fixture({rows=[],state='AVAILABLE',revision=0,canRead=true,canManage=false}:{
  rows?:ReturnType<typeof event>[];state?:AssetState;revision?:number;canRead?:boolean;canManage?:boolean;
}={}){
  const calls:{path:string;query:Record<string,string>}[]=[];
  const cache=new Map<string,Record<string,unknown>>();
  const fetchFixture:typeof fetch=async(url,options)=>{
    assert.ok(url instanceof URL);
    assert.equal(url.origin,origin);
    assert.equal(options?.method,'GET');
    assert.equal(options?.cache,'no-store');
    assert.equal(options?.body,undefined);
    assert.equal(new Headers(options?.headers).get('Authorization'),'Bearer '+token);
    const path=url.pathname;
    calls.push({path,query:Object.fromEntries(url.searchParams)});
    if(path===member)return Response.json([{...school,permissions:canRead?['inventory.assets.read']:[]}]);
    if(path===base+'/capabilities')return Response.json({canRead,canManage});
    if(path===exact)return Response.json({id:asset,categoryId:category,tag:'TAG-1',categoryLabel:'Synthetic category',
      label:'Synthetic asset',state,registeredOn:'2026-11-20',revision});
    assert.equal(path,history);
    return Response.json(rows);
  };
  function load(file:string):Record<string,unknown>{
    const cached=cache.get(file);
    if(cached)return cached;
    const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,esModuleInterop:true,
        ignoreDeprecations:'6.0'}});
    assert.deepEqual(diagnostics,[]);
    const module={exports:{}};
    cache.set(file,module.exports);
    const importPath=(name:string):unknown=>{
      if(name==='server-only')return {};
      if(name==='next/navigation')return {notFound:()=>{throw denied;},redirect:()=>{throw denied;}};
      if(name==='next/link')return ({children,href}:{children?:ReactNode;href:string})=>createElement('a',{href},children);
      if(name.endsWith('.module.css'))return {assets:'assets',actions:'actions',history:'history'};
      if(!name.startsWith('.'))return external(name);
      const path=resolve(dirname(file),name);
      if(path===resolve(web,'lib/auth'))return {key:()=>key,sessionToken:async()=>token};
      const workspace='app/workspace/[schoolId]';
      if(path===resolve(web,workspace,'my-report-cards/print-controls'))return {RevalidatePrivatePage:()=>null};
      if(path===resolve(web,workspace,'inventory-assets/manage-form'))return {AssetManageForm:()=>assert.fail('No asset write mode')};
      return load([path,path+'.ts',path+'.tsx'].find(existsSync)??path);
    };
    compileFunction(outputText,['require','module','exports','fetch','process'],{filename:file})(
      importPath,module,module.exports,fetchFixture,{env:{EDUVERSE_API_ORIGIN:origin}});
    return module.exports;
  }
  const entry=load(resolve(web,'app/workspace/[schoolId]/inventory-assets/page.tsx')) as {
    default:(request:{params:Promise<{schoolId:string}>;searchParams:Promise<{selection:string}>})=>Promise<ReactNode>;
  };
  return {calls,paths:()=>calls.map(({path})=>path),async render(after?:number,ownerToken=token){
    const selection=await sealAssetRegister(key,ownerToken,school.id,{kind:'history',asset,category,after});
    return renderToStaticMarkup(await entry.default({params:Promise.resolve({schoolId:school.id}),
      searchParams:Promise.resolve({selection})}));
  }};
}

test('the first exact history page rejects a plausible but impossible opening transition',async()=>{
  for(const after of [undefined,0]){
    const f=fixture({rows:[retire],state:'RETIRED',revision:7});
    await assert.rejects(f.render(after),/Unexpected asset history/);
    assert.deepEqual(f.calls,[{path:member,query:{}},{path:base+'/capabilities',query:{}},{path:exact,query:{}},
      {path:history,query:{limit:'25',after:'0'}}]);
  }
});

test('registration origin accepts revision gaps and renders ordinary chronological history unchanged',async()=>{
  const f=fixture({rows:[opening,retire],state:'RETIRED',revision:7});
  const html=await f.render();
  assert.match(html,/Available to Out of service.*Revision 3.*Out of service to Retired.*Revision 7/);
  assert.doesNotMatch(html,/Manage asset records/);
  assert.deepEqual(f.paths(),[member,base+'/capabilities',exact,history]);
});

test('continuation accepts a valid non-opening transition; an available untouched exact asset accepts an empty history',async()=>{
  const f=fixture({rows:[retire],state:'RETIRED',revision:7});
  const html=await f.render(3);
  assert.match(html,/Out of service to Retired/);
  assert.deepEqual(f.calls.at(-1),{path:history,query:{limit:'25',after:'3'}});
  assert.match(await fixture().render(),/No state changes are listed on this page/);
});

test('a missing read role/capability or wrong-session selection does not request exact history',async()=>{
  const manage=fixture({canRead:false,canManage:true});
  await assert.rejects(manage.render(),denied);
  assert.deepEqual(manage.paths(),[member,base+'/capabilities']);
  const wrongSession=fixture();
  await assert.rejects(wrongSession.render(undefined,'unrelated synthetic session'),denied);
  assert.deepEqual(wrongSession.paths(),[member,base+'/capabilities']);
});
