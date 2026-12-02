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

type Actions=typeof import('../app/workspace/[schoolId]/staff-canteen/actions.ts');
type CopyPage=typeof import('../app/workspace/[schoolId]/staff-canteen/[categoryId]/[menuId]/copy-draft/page.tsx');
type DetailPage=typeof import('../app/workspace/[schoolId]/staff-canteen/[categoryId]/[menuId]/page.tsx');
type Save=import('../app/workspace/[schoolId]/staff-canteen/actions.ts').CanteenSave;
const web=fileURLToPath(new URL('../',import.meta.url)),external=createRequire(import.meta.url);
const prefix=resolve(web,'app/workspace/[schoolId]/staff-canteen'),detailPath='[categoryId]/[menuId]/page.tsx',
  copyPath='[categoryId]/[menuId]/copy-draft/page.tsx';
const id=(n:number)=>'883c9522-4b20-4ab8-afab-'+String(n).padStart(12,'0');
const origin='http://127.0.0.1:8080',token='synthetic-private-canteen-token';
const school={id:id(101),displayName:'Synthetic School',slug:'synthetic-school'};
const schoolId=school.id,categoryId=id(102),menuId=id(103),newId=id(104);
const scope={schoolId,categoryId},ids={...scope,menuId};
const category={id:scope.categoryId,label:'New Lunch Category Label',enabled:true};
const date='2026-12-02',zone='Asia/Kolkata';
const menu={id:menuId,state:'PUBLISHED',revision:2,servingOn:date,startsAt:'10:05',endsAt:'11:45',timezone:'Asia/Dhaka',
  categoryLabel:'Original Lunch Snapshot',foods:['Fictional bread','Fictional fruit']};
const draft={servingOn:'2026-12-09',startsAt:'12:00',endsAt:'13:20',foods:['Fictional bread','Fictional soup']};
const receipt={id:newId,state:'DRAFT',revision:0};
const api='/api/v1/schools/'+schoolId+'/canteen';
const context=api+'/categories/'+categoryId+'/context',menuList=api+'/categories/'+categoryId+'/menus',source=menuList+'/'+menuId;
const detail='/workspace/'+schoolId+'/staff-canteen/'+categoryId+'/'+menuId;
const notFound=new Error('Private canteen record not found'),signIn=new Error('Canteen sign in');

function fixture({permissions=['canteen.read','canteen.menus.manage'],canRead=true,canDraft=true,enabled=true,signed=true,
  categoryResponse,sourceResponse,write=()=>Response.json(receipt,{status:201}),requestOrigin=origin,
  timezone=zone,renderState,previous={kind:'idle'}}:{
  permissions?:string[];canRead?:boolean;canDraft?:boolean;enabled?:boolean;signed?:boolean;requestOrigin?:string;
  categoryResponse?:()=>Response;sourceResponse?:()=>Response;write?:()=>Response;timezone?:string;
  renderState?:string[];previous?:Save;
}={}){
  const calls:{path:string;method:string;body:unknown}[]=[],modules=new Map<string,Record<string,unknown>>();
  let change:((before:Save,data:FormData)=>Promise<Save>)|undefined, index=0;
  const fetchFixture:typeof fetch=async(url,options)=>{
    assert(url instanceof URL);
    assert.equal(url.origin,origin);
    assert.equal(url.search,'');
    assert.equal(options?.cache,'no-store');
    assert.equal(options?.redirect,'error');
    assert.equal(new Headers(options?.headers).get('authorization'),'Bearer '+token);
    const path=url.pathname,method=options?.method??'GET',body=options?.body?JSON.parse(String(options.body)):undefined;
    calls.push({path,method,body});
    if(method==='POST'){assert.equal(path,menuList);return write();}
    assert.equal(method,'GET');
    assert.equal(body,undefined);
    if(path==='/api/v1/me/schools')return Response.json([{...school,permissions}]);
    if(path===api+'/capabilities')return Response.json({canRead,canDraft,canConfigureCategories:false,canPublish:false,schoolToday:date,
      timezone,guidance:'Fictional food names only'});
    if(path===context)return categoryResponse?.()??Response.json({...category,enabled});
    if(path===source)return sourceResponse?.()??Response.json(menu);
    if(path===source+'/actions')return Response.json({canEdit:false,canPublish:false,canAbandon:false,canWithdraw:false});
    throw Error('Unexpected canteen path: '+path);
  };
  function load(file:string):Record<string,unknown>{
    const old=modules.get(file);
    if(old)return old;
    const output=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,compilerOptions:{
      module:ts.ModuleKind.CommonJS,target:ts.ScriptTarget.ES2022,jsx:ts.JsxEmit.ReactJSX,esModuleInterop:true,ignoreDeprecations:'6.0',
    }});
    assert.deepEqual(output.diagnostics,[]);
    const mod:{exports:Record<string,unknown>}={exports:{}};
    modules.set(file,mod.exports);
    const imports=(name:string):unknown=>{
      if(name==='server-only')return {};
      if(name==='next/navigation')return {notFound:()=>{throw notFound;},redirect:()=>{throw signIn;}};
      if(name==='next/headers')return {headers:async()=>new Headers({origin:requestOrigin})};
      if(name==='next/link')return ({children,href}:{children?:ReactNode;href:string})=>createElement('a',{href},children);
      if(name.endsWith('.module.css'))return {form:'form',instructions:'instructions'};
      if(name==='react'&&file.endsWith('/forms.tsx')){
        const real=external('react');
        return {...real,useSyncExternalStore:()=>true,useState:(initial:unknown)=>[renderState?.[index++]??initial,()=>{}],
          useActionState:(action:typeof change)=>{change=action;return [previous,()=>{},false];}};
      }
      if(!name.startsWith('.'))return external(name);
      const path=resolve(dirname(file),name);
      if(path===resolve(web,'lib/auth'))return {sessionToken:async()=>signed?token:null,appOrigin:()=>origin};
      return load([path,path+'.ts',path+'.tsx'].find(existsSync)??path);
    };
    compileFunction(output.outputText,['require','module','exports','fetch','process'])(
      imports,mod,mod.exports,fetchFixture,{env:{EDUVERSE_API_ORIGIN:origin}});
    return mod.exports;
  }
  const form=(confirmed=true)=>{const data=new FormData(); if(confirmed)data.set('confirmed','yes');return data;};
  return {calls,writes:()=>calls.filter(item=>item.method!=='GET'),
    async renderCopy(params=ids){
      const {default:page}=load(resolve(prefix,copyPath)) as CopyPage;
      index=0;
      return renderToStaticMarkup(await page({params:Promise.resolve(params)}));
    },
    async renderDetail(){
      const {default:page}=load(resolve(prefix,detailPath)) as DetailPage;
      return renderToStaticMarkup(await page({params:Promise.resolve(ids),searchParams:Promise.resolve({})}));
    },
    async save({reviewedMenu=menu,reviewedDraft=draft,confirmed=true,reviewedZone=zone}={}){
      const a=load(resolve(prefix,'actions.ts')) as Actions;
      return a.saveMenuDraftFromPublished(scope,category,reviewedMenu,reviewedZone,reviewedDraft,form(confirmed));
    },
    async submitAgain(before:Save){assert.ok(change);return change(before,form());},
  };
}

test('only a reader who may draft can follow the published menu to a fresh school-local food-prefilled form',async()=>{
  const f=fixture();
  const html=await f.renderDetail();
  assert.match(html,/Use these foods in a new menu draft/);
  assert.ok(html.includes('href="'+detail+'/copy-draft"'));
  f.calls.length=0;
  const page=await f.renderCopy();
  assert.match(page,/New draft for New Lunch Category Label/);
  assert.match(page,/Back to the source menu/);
  assert.match(page,/Fictional bread[\s\S]*Fictional fruit/);
  assert.match(page,/type="date"[^>]*value=""/);
  assert.equal((page.match(/type="time"[^>]*value=""/g)??[]).length,2);
  assert.doesNotMatch(page,/10:05|11:45|Asia\/Dhaka|Publish reviewed menu/);
  assert.deepEqual(f.calls.map(call=>call.path),['/api/v1/me/schools',api+'/capabilities',context,source]);
  assert.deepEqual(f.writes(),[]);
  assert.doesNotMatch(await fixture({permissions:['canteen.read']}).renderDetail(),/Use these foods in a new menu draft/);
  assert.doesNotMatch(await fixture({enabled:false}).renderDetail(),/Use these foods in a new menu draft/);
  assert.doesNotMatch(await fixture({sourceResponse:()=>Response.json({...menu,state:'WITHDRAWN'})}).renderDetail(),/Use these foods in a new menu draft/);
});

test('same-day source copy cannot preview; dates and times must be consciously chosen',async()=>{
  const html=await fixture({renderState:[menu.servingOn,draft.startsAt,draft.endsAt,draft.foods.join('\n')]}).renderCopy();
  assert.match(html,/Choose a different serving date from the source menu/);
  assert.match(html,/<button[^>]+disabled=""[^>]*>Review menu draft<\/button>/);
});

test('direct copy route needs exact authorization and a fresh enabled category and published source',async()=>{
  for(const options of [
    {permissions:['canteen.read']},{permissions:['canteen.menus.manage']},{canDraft:false},{canRead:false},{enabled:false},
    {sourceResponse:()=>Response.json({...menu,state:'DRAFT'})},{sourceResponse:()=>new Response(null,{status:404})},
  ]){
    const f=fixture(options);
    await assert.rejects(f.renderCopy(),value=>value===notFound);
    assert.deepEqual(f.writes(),[]);
    if(options.permissions||options.canDraft===false||options.canRead===false)assert(!f.calls.some(call=>call.path===context));
  }
  await assert.rejects(fixture({signed:false}).renderCopy(),value=>value===signIn);
  await assert.rejects(fixture({sourceResponse:()=>Response.json({...menu,id:newId})}).renderCopy(),/Unexpected exact canteen menu/);
  await assert.rejects(fixture({sourceResponse:()=>Response.json(menu,{status:206})}).renderCopy(),/Incomplete canteen response/);
  const foreign=fixture();
  await assert.rejects(foreign.renderCopy({...ids,schoolId:id(122)}),value=>value===notFound);
  assert.deepEqual(foreign.calls.map(x=>x.path),['/api/v1/me/schools']);
});

test('a reviewed copy rechecks the exact source and creates only a separate unpublished draft with the newly chosen schedule',async()=>{
  const f=fixture();
  const result=await f.save();
  assert.equal(result.kind,'saved');
  assert.deepEqual(result.receipt,receipt);
  assert.match(result.message??'',/source menu was not changed and the new draft was not published/);
  assert.deepEqual(f.calls.map(call=>[call.path,call.method]),[
    ['/api/v1/me/schools','GET'],[api+'/capabilities','GET'],[context,'GET'],[source,'GET'],[menuList,'POST'],
  ]);
  assert.deepEqual(f.writes(),[{path:menuList,method:'POST',body:draft}]);
});

test('stale source, category, grant or date after the original page never writes or falls back to the generic draft action',async()=>{
  const sourceChanged=fixture({sourceResponse:()=>Response.json({...menu,state:'WITHDRAWN',revision:3})});
  assert.equal((await sourceChanged.save()).kind,'stale');
  const revoked=fixture({permissions:['canteen.menus.manage']});
  assert.equal((await revoked.save()).kind,'invalid');
  assert(!revoked.calls.some(call=>call.path===source));
  for(const f of [sourceChanged,revoked])assert.deepEqual(f.writes(),[]);
  for(const options of [{enabled:false},{timezone:'Asia/Dhaka'},{
    categoryResponse:()=>Response.json({...category,label:'Changed after review'}),
  },{sourceResponse:()=>Response.json(menu,{headers:{'Content-Range':'bytes 1-20/200'}})},{requestOrigin:'https://synthetic.invalid'}]){
    const f=fixture(options);
    assert.notEqual((await f.save()).kind,'saved');
    assert.deepEqual(f.writes(),[]);
  }
  const bad=fixture();
  assert.equal((await bad.save({confirmed:false})).kind,'invalid');
  assert.equal((await bad.save({reviewedDraft:{...draft,servingOn:menu.servingOn}})).kind,'invalid');
  assert.deepEqual(bad.calls,[]);
});

test('an incomplete or conflicting draft receipt leaves the source untouched and never encourages an automatic retry',async()=>{
  for(const write of [
    ()=>Response.json({...receipt,id:menuId},{status:201}),
    ()=>Response.json({...receipt,state:'PUBLISHED'},{status:201}),
    ()=>Response.json(receipt,{status:201,headers:{'Content-Range':'bytes 1-20/200'}}),
    ()=>{throw new DOMException('Fixture response lost','TimeoutError');}
  ]){
    const f=fixture({write});
    const result=await f.save();
    assert.equal(result.kind,'uncertain');
    assert.equal(result.receipt,undefined);
    assert.match(result.message??'',/No automatic retry/);
    assert.equal(f.writes().length,1);
  }
  const conflict=fixture({write:()=>new Response(null,{status:409})});
  assert.equal((await conflict.save()).kind,'stale');
  assert.equal(conflict.writes().length,1);
  const f=fixture();
  await f.renderCopy();
  const before:Save={kind:'uncertain'};
  assert.equal(await f.submitAgain(before),before);
  assert.deepEqual(f.writes(),[]);
});
