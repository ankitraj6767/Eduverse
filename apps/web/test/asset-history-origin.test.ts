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
import {assetSelection} from '../lib/asset-register-contracts.ts';

type AssetState='AVAILABLE'|'OUT_OF_SERVICE'|'RETIRED';
const web=fileURLToPath(new URL('../',import.meta.url)),external=createRequire(import.meta.url);
const id=(n:number)=>'9bbf4cdc-58fd-4315-8f17-'+String(n).padStart(12,'0');
const school={id:id(1),slug:'synthetic-school',displayName:'Synthetic school'};
const category=id(31),asset=id(71),token='synthetic-asset-staff',origin='http://127.0.0.1:8080';
const key=new Uint8Array(32).fill(69);
const member='/api/v1/me/schools',base='/api/v1/schools/'+school.id+'/inventory/assets';
const categoryList=base+'/categories',items=categoryList+'/'+category+'/items';
const exact=items+'/'+asset,history=exact+'/state-events';
const categoryCursor=id(24),assetCursor=id(64);
const denied=new Error('Synthetic not found'),signIn=new Error('Synthetic sign in'),changedOn='2026-11-27',changedAt='2026-11-26T21:00:00Z';
const event=(revision:number,beforeState:AssetState,afterState:AssetState)=>({
  id:id(100+revision),assetRevision:revision,beforeState,afterState,changedOn,changedAt,
});
const opening=event(3,'AVAILABLE','OUT_OF_SERVICE'),retire=event(7,'OUT_OF_SERVICE','RETIRED');

function fixture({rows=[],state='AVAILABLE',revision=0,canRead=true,canManage=false}:{
  rows?:ReturnType<typeof event>[];state?:AssetState;revision?:number;canRead?:boolean;canManage?:boolean;
}={}){
  let exactReply:(()=>Response)|undefined;
  let historyReply:(()=>Response)|undefined;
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
    const assetRow={id:asset,categoryId:category,tag:'TAG-1',categoryLabel:'Synthetic category',
      label:'Synthetic asset',state,registeredOn:'2026-11-20',revision};
    if(path===exact)return exactReply?.()??Response.json(assetRow);
    if(path===categoryList||path===items){
      assert.equal(url.searchParams.get('limit'),'25');
      const after=url.searchParams.get('after')??'';
      const rows=path===categoryList?[
        ...Array.from({length:24},(_,i)=>({id:id(i+1),code:'EARLY-'+i,label:'Earlier category',enabled:true,revision:0})),
        {id:category,code:'SYNTH',label:'Synthetic category',enabled:true,revision:0},
      ]:[
        ...Array.from({length:24},(_,i)=>({...assetRow,id:id(41+i),tag:'EARLY-'+i,label:'Earlier asset'})),
        assetRow,
      ];
      return Response.json(rows.filter(row=>row.id>after).slice(0,25));
    }
    assert.equal(path,history);
    assert.equal(url.searchParams.get('limit'),'25');
    const after=Number(url.searchParams.get('after'));
    return historyReply?.()??Response.json(rows.filter(row=>row.assetRevision>after).slice(0,25),{headers:{'Cache-Control':'no-store'}});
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
      if(name==='next/navigation')return {notFound:()=>{throw denied;},redirect:(path:string)=>{assert.equal(path,'/workspace');throw signIn;}};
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
  const renderSelection=async(selection:string)=>renderToStaticMarkup(await entry.default({params:Promise.resolve({schoolId:school.id}),
    searchParams:Promise.resolve({selection})}));
  return {calls,paths:()=>calls.map(({path})=>path),renderSelection,revokeRead(){canRead=false;},setExactReply(reply?:()=>Response){exactReply=reply;},
    setHistoryReply(reply?:()=>Response){historyReply=reply;},async render(after?:number,ownerToken=token){
    return renderSelection(await sealAssetRegister(key,ownerToken,school.id,{kind:'history',asset,category,after}));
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

function fromLink(markup:string,label:string){
  const href=[...markup.matchAll(/<a [^>]*href="([^"]+)"[^>]*>([^<]+)<\/a>/g)].find(([, ,text])=>text===label)?.[1];
  assert.ok(href,'Missing '+label);
  const path=new URL(href,'https://eduverse.example');
  assert.equal(path.pathname,'/workspace/'+school.id+'/inventory-assets');
  assert.deepEqual([...path.searchParams.keys()],['selection']);
  const value=path.searchParams.get('selection');
  assert.ok(value);
  for(const scope of [categoryCursor,assetCursor,category,asset])assert.ok(!href.includes(scope));
  return value;
}

test('exact service-state asset returns to both original catalogue page anchors, requiring fresh read authority',async()=>{
  const f=fixture();
  const firstCategories=await f.renderSelection(await sealAssetRegister(key,token,school.id,{kind:'categories'}));
  const laterCategories=await f.renderSelection(fromLink(firstCategories,'Next page'));
  const firstItems=await f.renderSelection(fromLink(laterCategories,'Synthetic category (SYNTH)'));
  const laterItems=await f.renderSelection(fromLink(firstItems,'Next page'));
  const selected=fromLink(laterItems,'Synthetic asset (TAG-1)');
  const detail=await f.renderSelection(selected);
  assert.match(detail,/Asset details/);
  assert.deepEqual(f.paths().slice(-3),[member,base+'/capabilities',exact]);
  assert.doesNotMatch(detail,/Manage asset records|Earlier asset/);
  const back=fromLink(detail,'Back to this asset catalogue page');
  const list=await f.renderSelection(back);
  assert.match(list,/Assets in this category/);
  assert.match(list,/Synthetic asset/);
  assert.doesNotMatch(list,/Earlier asset/);
  assert.deepEqual(f.calls.slice(-2),[
    {path:categoryList,query:{limit:'25',after:categoryCursor}},
    {path:items,query:{limit:'25',after:assetCursor}},
  ]);
  f.revokeRead();
  for(const destination of [selected,back]){
    await assert.rejects(f.renderSelection(destination),denied);
    assert.deepEqual(f.paths().slice(-2),[member,base+'/capabilities']);
  }
});

test('legacy, invalid and unrelated catalogue hints do not affect the unchanged exact asset read',async()=>{
  const legacy={kind:'detail',asset,category,categoryAfter:categoryCursor} as const;
  for(const view of [legacy,...[
    {category,categoryAfter:categoryCursor,after:'not-an-asset-cursor'},
    {category,categoryAfter:categoryCursor,after:asset},
    {category,categoryAfter:category,after:assetCursor},
    {category:id(32),categoryAfter:categoryCursor,after:assetCursor},
  ].map(catalogueReturn=>assetSelection.parse({...legacy,catalogueReturn}))]){
    const f=fixture(),html=await f.renderSelection(await sealAssetRegister(key,token,school.id,view));
    assert.match(html,/Asset details/);
    assert.doesNotMatch(html,/Back to this asset catalogue page/);
    assert.deepEqual(f.paths(),[member,base+'/capabilities',exact]);
  }
});

test('temporary exact read-only asset failure offers only a fresh retry of the already selected asset',async()=>{
  const f=fixture();
  const choice=await sealAssetRegister(key,token,school.id,{kind:'detail',asset,category});
  const reads=[member,base+'/capabilities',exact];
  assert.match(await f.renderSelection(choice),/Synthetic asset/);
  for(const failure of [502,503,504,'timeout'] as const){
    f.setExactReply(()=>{
      if(failure==='timeout')throw new DOMException('Synthetic transport detail','TimeoutError');
      return new Response('Synthetic transport detail',{status:failure});
    });
    const unavailable=await f.renderSelection(choice);
    assert.match(unavailable,/Could not check this asset right now/);
    assert.doesNotMatch(unavailable,/Synthetic asset|Synthetic category|TAG-1|Status:|Retired|Out of service|View state history|Manage asset records|Synthetic transport detail/);
    assert.deepEqual(f.paths().slice(-3),reads);
    assert.equal(fromLink(unavailable,'Retry this exact asset'),choice);
  }
  f.setExactReply();
  assert.match(await f.renderSelection(choice),/Synthetic asset/);
  assert.deepEqual(f.paths().slice(-3),reads);
  f.revokeRead();
  await assert.rejects(f.renderSelection(choice),err=>err===denied);
  assert.deepEqual(f.paths().slice(-2),reads.slice(0,2));
});

test('exact asset retry does not replace hard denials, absence, malformed reads, manager or history behavior',async()=>{
  const f=fixture();
  const choice=await sealAssetRegister(key,token,school.id,{kind:'detail',asset,category});
  for(const status of [403,404,429]){
    f.setExactReply(()=>new Response(null,{status}));
    await assert.rejects(f.renderSelection(choice),status===429?{status}:err=>err===denied);
    assert.deepEqual(f.paths().slice(-3),[member,base+'/capabilities',exact]);
  }
  f.setExactReply(()=>Response.json({id:asset}));
  await assert.rejects(f.renderSelection(choice),{name:'ZodError'});
  f.setExactReply(()=>new Response(null,{status:503}));
  await assert.rejects(f.render(),{status:503});
  assert.deepEqual(f.paths().slice(-3),[member,base+'/capabilities',exact]);
  const manager=fixture({canManage:true});
  manager.setExactReply(()=>new Response(null,{status:503}));
  await assert.rejects(manager.renderSelection(choice),{status:503});
  assert.deepEqual(manager.paths(),[member,base+'/capabilities',exact]);
});


test('paging the exact state history keeps both authorized catalogue anchors through back to asset details',async()=>{
  const rows=Array.from({length:25},(_,i)=>i%2===0?event(i+1,'AVAILABLE','OUT_OF_SERVICE'):event(i+1,'OUT_OF_SERVICE','AVAILABLE'));
  const f=fixture({rows,state:'OUT_OF_SERVICE',revision:25});
  const signed=await sealAssetRegister(key,token,school.id,{kind:'catalog',category,categoryAfter:categoryCursor,after:assetCursor});
  const catalogue=await f.renderSelection(signed);
  const selected=fromLink(catalogue,'Synthetic asset (TAG-1)');
  const detail=await f.renderSelection(selected);
  const exactHistory=fromLink(detail,'View state history');
  const first=await f.renderSelection(exactHistory);
  const next=fromLink(first,'Next page');
  const later=await f.renderSelection(next);
  assert.match(later,/Revision 25/);
  assert.deepEqual(f.calls.slice(-2),[{path:exact,query:{}},{path:history,query:{limit:'25',after:'24'}}]);
  const firstAgain=await f.renderSelection(fromLink(later,'First page'));
  assert.doesNotMatch(firstAgain,/Revision 25/);
  assert.deepEqual(f.calls.slice(-2),[{path:exact,query:{}},{path:history,query:{limit:'25',after:'0'}}]);
  for(const page of [later,firstAgain]){
    const backDetail=fromLink(page,'Back to asset details');
    const backDetails=await f.renderSelection(backDetail);
    assert.deepEqual(f.paths().slice(-3),[member,base+'/capabilities',exact]);
    const backList=fromLink(backDetails,'Back to this asset catalogue page');
    const restore=await f.renderSelection(backList);
    assert.match(restore,/Synthetic asset/);
    assert.doesNotMatch(restore,/Earlier asset/);
    assert.deepEqual(f.calls.slice(-2),[
      {path:categoryList,query:{limit:'25',after:categoryCursor}},
      {path:items,query:{limit:'25',after:assetCursor}},
    ]);
  }
  f.revokeRead();
  for(const destination of [next,fromLink(later,'Back to asset details')]){
    await assert.rejects(f.renderSelection(destination),denied);
    assert.deepEqual(f.paths().slice(-2),[member,base+'/capabilities']);
  }
});


test('legacy, malformed and unrelated history origins cannot add a catalogue shortcut to exact details',async()=>{
  const historyPage={kind:'history',asset,category,after:3,categoryAfter:categoryCursor} as const;
  for(const view of [historyPage,...[
    {category,categoryAfter:categoryCursor,after:'invalid-cursor'},
    {category,categoryAfter:categoryCursor,after:asset},
    {category,categoryAfter:category,after:assetCursor},
    {category:id(99),categoryAfter:categoryCursor,after:assetCursor},
  ].map(catalogueReturn=>assetSelection.parse({...historyPage,catalogueReturn}))]){
    const f=fixture({rows:[retire],state:'RETIRED',revision:7});
    const html=await f.renderSelection(await sealAssetRegister(key,token,school.id,view));
    const detail=await f.renderSelection(fromLink(html,'Back to asset details'));
    assert.match(detail,/Asset details/);
    assert.doesNotMatch(detail,/Back to this asset catalogue page/);
    assert.deepEqual(f.paths().slice(-3),[member,base+'/capabilities',exact]);
  }
});

test('exact asset history with a different resulting state at the same revision is withheld',async()=>{
  const f=fixture({rows:[opening],state:'AVAILABLE',revision:3});
  const catalogueReturn={category,categoryAfter:categoryCursor,after:assetCursor};
  const selection=await sealAssetRegister(key,token,school.id,{kind:'history',asset,category,after:2,
    categoryAfter:categoryCursor,catalogueReturn});
  const html=await f.renderSelection(selection);
  assert.doesNotMatch(html,/Available to Out of service/,'Equal revision disagreement cannot be displayed as verified asset history');
  assert.match(html,/Could not verify this exact asset history page/);
  assert.doesNotMatch(html,/No state changes are listed|First page|Next page/);
  assert.deepEqual(f.paths(),[member,base+'/capabilities',exact,history]);
  assert.deepEqual(f.calls.at(-1),{path:history,query:{limit:'25',after:'2'}});
  const retry=fromLink(html,'Recheck this exact history page');
  assert.equal(retry,selection);
  const back=fromLink(html,'Back to asset details');
  assert.notEqual(back,selection);

  f.setExactReply(()=>Response.json({id:asset,categoryId:category,tag:'TAG-1',categoryLabel:'Synthetic category',
    label:'Synthetic asset',state:'OUT_OF_SERVICE',registeredOn:'2026-11-20',revision:3}));
  const recovered=await f.renderSelection(retry);
  assert.match(recovered,/Available to Out of service.*Revision 3/);
  assert.doesNotMatch(recovered,/Could not verify this exact asset history page/);
  assert.deepEqual(f.paths().slice(-4),[member,base+'/capabilities',exact,history]);
  const detail=await f.renderSelection(back);
  assert.match(detail,/Asset details/);
  assert.ok(fromLink(detail,'Back to this asset catalogue page'));
  f.revokeRead();
  await assert.rejects(f.renderSelection(retry),denied);
  assert.deepEqual(f.paths().slice(-2),[member,base+'/capabilities']);
});

test('partial exact state-event envelopes never establish empty history or a continuation',async()=>{
  const lookahead=Array.from({length:25},(_,i)=>i%2===0?event(i+3,'AVAILABLE','OUT_OF_SERVICE'):event(i+3,'OUT_OF_SERVICE','AVAILABLE'));
  const selectedPage={path:history,query:{limit:'25',after:'2'}};
  const catalogueReturn={category,categoryAfter:categoryCursor,after:assetCursor};
  const choice={kind:'history',asset,category,after:2,categoryAfter:categoryCursor,catalogueReturn} as const;
  const selection=await sealAssetRegister(key,token,school.id,choice);
  for(const wire of [
    ()=>Response.json([],{status:206}),
    ()=>Response.json(lookahead,{headers:{'Content-Range':'items 0-24/40'}}),
    ()=>Response.json([],{status:202}),
    ()=>Response.json(lookahead,{headers:{'Content-Type':'text/plain'}}),
  ]){
    const f=fixture({rows:[opening],state:'OUT_OF_SERVICE',revision:4});
    f.setHistoryReply(wire);
    const unverified=await f.renderSelection(selection);
    assert.match(unverified,/Could not verify this exact asset history page/);
    assert.match(unverified,/Synthetic asset \(TAG-1\)/);
    assert.doesNotMatch(unverified,/No state changes are listed|Available to Out of service|Out of service to Available|Next page|First page/);
    assert.deepEqual(f.calls.at(-1),selectedPage);
    const recheck=fromLink(unverified,'Recheck this exact history page');
    assert.equal(recheck,selection);
    assert.notEqual(fromLink(unverified,'Back to asset details'),selection);
    f.setHistoryReply();
    const recovered=await f.renderSelection(recheck);
    assert.match(recovered,/Available to Out of service.*Revision 3/);
    assert.doesNotMatch(recovered,/Could not verify this exact asset history page/);
    assert.deepEqual(f.calls.filter(call=>call.path===history),[selectedPage,selectedPage]);
    f.revokeRead();
    await assert.rejects(f.renderSelection(recheck),denied);
    assert.deepEqual(f.paths().slice(-2),[member,base+'/capabilities']);
  }
});

test('exact history denial and malformed complete records never become an envelope retry or an empty result',async()=>{
  for(const code of [401,403,404]){
    const f=fixture();
    f.setHistoryReply(()=>new Response(null,{status:code}));
    await assert.rejects(f.render(2),code===401?signIn:denied);
    assert.deepEqual(f.calls.at(-1),{path:history,query:{limit:'25',after:'2'}});
  }
  const bad=fixture();
  bad.setHistoryReply(()=>Response.json([{revision:3}]));
  await assert.rejects(bad.render(2),{name:'ZodError'});
  const complete=fixture();
  complete.setHistoryReply(()=>Response.json([],{headers:{'Content-Type':'Application/JSON; charset=utf-8','Cache-Control':'no-store'}}));
  const html=await complete.render();
  assert.match(html,/No state changes are listed on this page/);
  assert.doesNotMatch(html,/Recheck this exact history page/);
});

test('history checks the lookahead without leaking transitions or coordinates on identical-revision disagreement',async()=>{
  const rows=Array.from({length:25},(_,i)=>i%2===0?event(i+1,'AVAILABLE','OUT_OF_SERVICE'):event(i+1,'OUT_OF_SERVICE','AVAILABLE'));
  const f=fixture({rows,state:'AVAILABLE',revision:25});
  const html=await f.render();
  assert.match(html,/Could not verify this exact asset history page/);
  assert.doesNotMatch(html,/Available to Out of service|Out of service to Available|Next page|No state changes are listed/);
  assert.deepEqual(f.paths(),[member,base+'/capabilities',exact,history]);
});

test('a renaming revision gap and a valid later history read after the asset snapshot are not contradictions',async()=>{
  for(const [state,revision] of [['OUT_OF_SERVICE',4],['AVAILABLE',2]] as const){
    const f=fixture({rows:[opening],state,revision});
    const html=await f.render();
    assert.match(html,/Available to Out of service.*Revision 3/);
    assert.doesNotMatch(html,/Could not verify this exact asset history page/);
    assert.deepEqual(f.paths(),[member,base+'/capabilities',exact,history]);
  }
});
