import assert from 'node:assert/strict';
import {existsSync,readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {dirname,resolve} from 'node:path';
import test from 'node:test';
import {fileURLToPath} from 'node:url';
import {compileFunction} from 'node:vm';
import {createElement,type ReactNode} from 'react';
import {renderToStaticMarkup} from 'react-dom/server';
import ts from 'typescript';

const web=fileURLToPath(new URL('../',import.meta.url)),external=createRequire(import.meta.url);
const id=(n:number)=>'afd248a5-cf00-4df7-a683-'+String(n).padStart(12,'0');
const school=id(1),categoryId=id(3),after=id(30),menuId=id(31);
const origin='http://127.0.0.1:8080',token='synthetic-canteen-reader',member='/api/v1/me/schools';
const api='/api/v1/schools/'+school+'/canteen',category=api+'/categories/'+categoryId;
const items=category+'/menus',context=category+'/context',onDate=category+'/current-on-date';
const root='/workspace/'+school+'/staff-canteen/'+categoryId,detail=root+'/'+menuId;
const denied=new Error('Synthetic not found'),day='2026-12-08';
const archiveApi=items+'/'+menuId+'/archived-disposition?day='+day;
const archivePage=detail+'/archived-disposition';
const exactArchive={schoolId:school,categoryId,menuId,servingOn:day,revision:2,disposition:'PUBLISHED_THEN_WITHDRAWN'};
const exactDay={schoolId:school,categoryId,servingOn:day,current:{id:menuId,state:'PUBLISHED',revision:1}};
const privateDay=(body:unknown)=>Response.json(body,{headers:{'Cache-Control':'no-store'}});
type Query=Record<string,string|string[]|undefined>;
const menu={id:menuId,categoryLabel:'Synthetic meals',servingOn:'2026-12-08',startsAt:'11:00',endsAt:'13:00',
  timezone:'Asia/Kolkata',foods:['Synthetic hot lunch'],state:'PUBLISHED',revision:1};
const menus=[...Array.from({length:20},(_,i)=>({...menu,id:id(i+11),servingOn:'2026-12-04'})),menu];

function fixture(){
  const modules=new Map<string,Record<string,unknown>>(),calls:string[]=[];
  let canRead=true,exactStatus=200,listResponse:((rows:typeof menus)=>Response)|undefined;
  let dayResponse=()=>privateDay(exactDay);
  let capabilitiesResponse=(body:unknown)=>privateDay(body);
  let archiveResponse=()=>privateDay(exactArchive), menuState='PUBLISHED';
  let membershipsResponse=()=>Response.json([{id:school,slug:'synthetic-school',displayName:'Synthetic school',permissions:['canteen.read']}]);
  const fetchFixture:typeof fetch=async(url,options)=>{
    assert.ok(url instanceof URL);
    assert.equal(url.origin,origin);
    assert.equal(options?.method,'GET');
    assert.equal(options?.cache,'no-store');
    assert.equal(options?.body,undefined);
    assert.equal(new Headers(options?.headers).get('Authorization'),'Bearer '+token);
    calls.push(url.pathname+url.search);
    if(url.pathname===member)return membershipsResponse();
    if(url.pathname===api+'/capabilities')return capabilitiesResponse({canRead,canConfigureCategories:false,canDraft:false,canPublish:false,
      schoolToday:'2026-12-01',timezone:'Asia/Kolkata',guidance:'Synthetic food names only'});
    if(url.pathname===context)return Response.json({id:categoryId,label:'Synthetic meals',enabled:true});
    if(url.pathname===items){
      assert.equal(url.searchParams.get('limit'),'21');
      const cursor=url.searchParams.get('after')??'';
      const rows=menus.filter(row=>row.id>cursor).slice(0,21);
      return listResponse?listResponse(rows):Response.json(rows);
    }
    if(url.pathname===onDate){
      assert.deepEqual(Object.fromEntries(url.searchParams),{day});
      return dayResponse();
    }
    if(url.pathname.endsWith('/archived-disposition')){
      assert.equal(url.pathname+url.search,archiveApi,'No cursor or broadened query may reach the exact archive API');
      return archiveResponse();
    }
    assert.equal(url.pathname,items+'/'+menuId);
    assert.equal(url.search,'','Queue cursors must never reach the exact record API');
    return exactStatus===200?Response.json({...menu,state:menuState}):new Response(null,{status:exactStatus});
  };
  function load(file:string):Record<string,unknown>{
    const prior=modules.get(file); if(prior)return prior;
    const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,target:ts.ScriptTarget.ES2022,jsx:ts.JsxEmit.ReactJSX,esModuleInterop:true}});
    assert.deepEqual(diagnostics,[]);
    const mod:{exports:Record<string,unknown>}={exports:{}}; modules.set(file,mod.exports);
    compileFunction(outputText,['require','module','exports','fetch','process'])((name:string)=>{
      if(name==='server-only')return {};
      if(name==='next/navigation')return {notFound:()=>{throw denied;},redirect:()=>{throw denied;}};
      if(name.endsWith('.module.css'))return {};
      if(!name.startsWith('.'))return external(name);
      if(name.endsWith('/homework/frame'))return {HomeworkFrame:({children}:{children:ReactNode})=>createElement('main',{},children)};
      if(name.endsWith('/my-report-cards/print-controls'))return {
        RevalidatePrivatePage:()=>createElement('span',{'data-revalidate-private-page':true}),
      };
      if(name.endsWith('/forms'))return {
        CanteenMenuDraftForm:()=>assert.fail('A staff reader cannot modify a menu draft'),
        CanteenTransitionForm:()=>assert.fail('A staff reader cannot transition this menu'),
      };
      const path=resolve(dirname(file),name);
      if(path===resolve(web,'lib/auth'))return {sessionToken:async()=>token};
      return load([path,path+'.ts',path+'.tsx'].find(existsSync)??path);
    },mod,mod.exports,fetchFixture,{env:{EDUVERSE_API_ORIGIN:origin}});
    return mod.exports;
  }
  type Page=(args:{params:Promise<{schoolId:string;categoryId:string;menuId:string}>;searchParams:Promise<Query>})=>Promise<ReactNode>;
  const folder=resolve(web,'app/workspace/[schoolId]/staff-canteen/[categoryId]');
  const list=load(resolve(folder,'page.tsx')).default as Page;
  const record=load(resolve(folder,'[menuId]/page.tsx')).default as Page;
  const lookup=load(resolve(folder,'serving-date/page.tsx')).default as Page;
  const archive=load(resolve(folder,'[menuId]/archived-disposition/page.tsx')).default as Page;
  return {calls,setArchiveResponse(response:typeof archiveResponse){archiveResponse=response;},
    setCapResponse(response:typeof capabilitiesResponse){capabilitiesResponse=response;},
    setMenuState(state:string){menuState=state;},setMembershipResponse(response:typeof membershipsResponse){membershipsResponse=response;},
    dropRead(){canRead=false;},setDetailStatus(status:number){exactStatus=status;},
    setListResponse(response?:typeof listResponse){listResponse=response;},
    setDayResponse(response:typeof dayResponse){dayResponse=response;},
    async render(mode:'list'|'detail'|'lookup'|'archive',search:Query={},requestedCategory=categoryId){
      calls.length=0;
      return renderToStaticMarkup(await (mode==='list'?list:mode==='detail'?record:mode==='archive'?archive:lookup)({
        params:Promise.resolve({schoolId:school,categoryId:requestedCategory,menuId}),searchParams:Promise.resolve(search),
      }));
    }};
}
function link(markup:string,label:string){
  const href=[...markup.matchAll(/<a [^>]*href="([^"]+)"[^>]*>([^<]+)<\/a>/g)].find(([, ,text])=>text===label)?.[1];
  assert.ok(href,'Missing '+label);
  return new URL(href.replaceAll('&amp;','&'),origin);
}
const query=(url:URL)=>Object.fromEntries(url.searchParams);
const authorised=[member,api+'/capabilities'];

test('an exact staff menu returns to the same authorized category page without changing its read scope',async()=>{
  const f=fixture(),first=await f.render('list');
  const next=link(first,'Next page');
  assert.equal(next.pathname,root);
  assert.deepEqual(query(next),{after});
  const later=await f.render('list',query(next));
  const selection=link(later,'Menu for 2026-12-08 · Published to school members');
  assert.equal(selection.pathname,detail);
  const exact=await f.render('detail',query(selection));
  assert.match(exact,/Published to school members/);
  assert.deepEqual(f.calls,[...authorised,context,items+'/'+menuId]);
  const back=link(exact,'Back to this meal category');
  assert.equal(back.pathname,root);
  assert.deepEqual(query(back),{after});
  assert.deepEqual(query(selection),{menuAfter:after});
  const restored=await f.render('list',query(back));
  assert.match(restored,/2026-12-08/);
  assert.doesNotMatch(restored,/2026-12-04/);
  assert.deepEqual(f.calls,[...authorised,context,items+'?limit=21&after='+after]);
  const canonical=link(await f.render('detail',{menuAfter:after.toUpperCase()}),'Back to this meal category');
  // Accepted navigation UUIDs use the same canonical lower-case comparison as the queue.
  assert.deepEqual(query(canonical),{after});
  f.dropRead();
  await assert.rejects(f.render('detail',query(selection)),err=>err===denied);
  assert.deepEqual(f.calls,authorised);
  await assert.rejects(f.render('list',query(back)),err=>err===denied);
  assert.deepEqual(f.calls,authorised);
});

test('missing, malformed, repeated, equal or later navigation hints do not block an exact menu read',async()=>{
  const f=fixture();
  for(const hint of [undefined,'not-a-cursor',[after,after],menuId,id(32)]){
    const exact=await f.render('detail',{menuAfter:hint});
    assert.match(exact,/2026-12-08/);
    const back=link(exact,'Back to this meal category');
    assert.equal(back.pathname,root);
    assert.deepEqual(query(back),{});
    assert.deepEqual(f.calls,[...authorised,context,items+'/'+menuId]);
  }
  f.setDetailStatus(404);
  await assert.rejects(f.render('detail',{menuAfter:after}),err=>err===denied);
  assert.deepEqual(f.calls,[...authorised,context,items+'/'+menuId]);
});


test('an unverified staff category page hides draft and published statuses and retries only the same cursor',async()=>{
  for(const response of [
    {status:202}, {status:206}, {status:200,headers:{'Content-Range':'items 0-0/3'}},
  ]){
    const f=fixture();
    f.setListResponse(rows=>Response.json([{...rows[0],state:'DRAFT'}],response));
    const unavailable=await f.render('list',{after});
    assert.match(unavailable,/Menu page could not be verified/);
    assert.doesNotMatch(unavailable,/2026-12-08|No menus on this page|Next page|First page|Published to school members/);
    const retry=link(unavailable,'Retry this menu page');
    assert.equal(retry.pathname,root);
    assert.deepEqual(query(retry),{after});
    assert.deepEqual(f.calls,[...authorised,context,items+'?limit=21&after='+after]);
    f.setListResponse();
    const available=await f.render('list',query(retry));
    assert.match(available,/2026-12-08 · Published to school members/);
    assert.doesNotMatch(available,/Menu page could not be verified|2026-12-04/);
    assert.deepEqual(f.calls,[...authorised,context,items+'?limit=21&after='+after]);
  }
});

test('a genuinely complete empty staff menu page stays empty, while denied reads still fail closed',async()=>{
  const f=fixture();
  f.setListResponse(()=>Response.json([]));
  const empty=await f.render('list',{after});
  assert.match(empty,/No menus on this page/);
  assert.doesNotMatch(empty,/Retry this menu page/);
  f.setListResponse(()=>new Response(null,{status:403}));
  await assert.rejects(f.render('list',{after}),error=>error===denied);
  assert.deepEqual(f.calls,[...authorised,context,items+'?limit=21&after='+after]);
});

test('exact serving-date staff lookup reads one recorded projection and links only to that menu',async()=>{
  const f=fixture();
  const list=await f.render('list',{after});
  const selector=list.match(/<form\b[^>]*>[\s\S]*?<\/form>/g)?.find(markup=>markup.includes('Check this serving date'));
  assert.ok(selector);
  assert.ok(selector.includes('action="'+root+'/serving-date"'));
  assert.match(selector,/<input(?=[^>]*\bname="after")(?=[^>]*\bvalue="[^"]+")[^>]*>/);
  assert.ok(!f.calls.some(path=>path.startsWith(onDate)), 'viewing a menu page does not do any date lookup');
  const found=await f.render('lookup',{day,after});
  assert.match(found,/Published to school members · Revision 1/);
  assert.match(found,/data-revalidate-private-page="true"/);
  assert.doesNotMatch(found,/Synthetic hot lunch|Publish reviewed menu|Draft a menu/);
  assert.deepEqual(f.calls,[...authorised,onDate+'?day='+day]);
  const linkToMenu=link(found,'Open this exact menu');
  assert.equal(linkToMenu.pathname,detail);
  assert.deepEqual(query(linkToMenu),{menuAfter:after});
  assert.deepEqual(query(link(found,'Back to this meal category')),{after});
  assert.match(await f.render('detail',query(linkToMenu)),/Synthetic hot lunch/);
  assert.deepEqual(f.calls,[...authorised,context,items+'/'+menuId]);
});
test('only complete explicit null can say there is no current draft or publication',async()=>{
  const f=fixture();
  for(const failure of [
    ()=>Response.json(exactDay,{status:202,headers:{'Cache-Control':'no-store'}}),
    ()=>Response.json(exactDay,{status:206,headers:{'Cache-Control':'no-store'}}),
    ()=>Response.json(exactDay,{headers:{'Cache-Control':'no-store','Content-Range':'items 0-0/2'}}),
    ()=>Response.json(exactDay),()=>privateDay({...exactDay,schoolId:id(96)}),()=>privateDay({...exactDay,categoryId:id(97)}),
    ()=>privateDay({...exactDay,servingOn:'2026-12-09'}),
    ()=>privateDay({...exactDay,current:{...exactDay.current,state:'WITHDRAWN'}}),
    ()=>privateDay({schoolId:school,categoryId,servingOn:day}),
    ()=>new Response('{"invalid":',{headers:{'Cache-Control':'no-store','Content-Type':'application/json'}}),
    ()=>new Response(null,{status:429}),()=>new Response(null,{status:503}),
  ]){
    f.setDayResponse(failure);
    const result=await f.render('lookup',{day,after});
    assert.match(result,/could not be verified/);
    assert.doesNotMatch(result,/No draft or published menu was recorded|Open this exact menu|Published to school members|Withdrawal is permanent/);
    const retry=link(result,'Retry this category and date');
    assert.equal(retry.pathname,root+'/serving-date');
    assert.deepEqual(query(retry),{day,after});
    assert.deepEqual(f.calls,[...authorised,onDate+'?day='+day]);
  }
  f.setDayResponse(()=>privateDay({...exactDay,current:null}));
  const empty=await f.render('lookup',{day,after});
  assert.match(empty,/No draft or published menu was recorded for this category and date/);
  assert.doesNotMatch(empty,/Open this exact menu|Retry this category and date/);
});
test('invalid or revoked serving-date scope never loads menu data or falls back to another category',async()=>{
  const f=fixture();
  for(const bad of [{day:'2026-02-29'},{day:[day,day]},{day,unexpected:'1'}]){
    await assert.rejects(f.render('lookup',bad),denied);
    assert.deepEqual(f.calls,[]);
  }
  for(const status of [401,403,404]){
    f.setDayResponse(()=>new Response(null,{status}));
    await assert.rejects(f.render('lookup',{day}),denied);
    assert.deepEqual(f.calls,[...authorised,onDate+'?day='+day]);
  }
  f.dropRead();
  await assert.rejects(f.render('lookup',{day}),denied);
  assert.deepEqual(f.calls,authorised);
});

test('staff deliberately checks one archived disposition and does not refetch foods or use a current menu or list',async()=>{
  const f=fixture();
  for(const state of ['DRAFT','PUBLISHED']){
    f.setMenuState(state);
    assert.doesNotMatch(await f.render('detail'),/Check recorded withdrawal disposition/);
    assert.deepEqual(f.calls,[...authorised,context,items+'/'+menuId]);
  }
  f.setMenuState('WITHDRAWN');
  const exact=await f.render('detail',{menuAfter:after});
  const archive=link(exact,'Check recorded withdrawal disposition');
  assert.equal(archive.pathname,archivePage);
  assert.deepEqual(query(archive),{day,menuAfter:after});
  assert.deepEqual(f.calls,[...authorised,context,items+'/'+menuId],'The private history read is opt-in');
  const result=await f.render('archive',query(archive));
  assert.match(result,/Published, then withdrawn/);
  assert.match(result,/Revision 2/);
  assert.match(result,/does not confirm whether any meals were served or what members saw/);
  assert.match(result,/data-revalidate-private-page/);
  assert.doesNotMatch(result,/Synthetic hot lunch|Retry this exact menu/);
  assert.deepEqual(f.calls,[...authorised,archiveApi]);
  assert.deepEqual(query(link(result,'Back to this meal category')),{after});
  f.setArchiveResponse(()=>privateDay({...exactArchive,revision:1,disposition:'ABANDONED_DRAFT'}));
  assert.match(await f.render('archive',query(archive)),/Draft abandoned/);
});

test('archived menu verification never trusts partial, wrong-scope or extra response data; retry stays exact',async()=>{
  const archived=(body:unknown=exactArchive,options:ResponseInit={})=>Response.json(body,{
    ...options,headers:{'Cache-Control':'no-store',...options.headers},
  });
  for(const answer of [
    ()=>archived(exactArchive,{status:206}),
    ()=>archived(exactArchive,{headers:{'Content-Range':'bytes 0-7/900'}}),
    ()=>Response.json(exactArchive),
    ()=>new Response(JSON.stringify(exactArchive),{headers:{'Cache-Control':'no-store','Content-Type':'text/plain'}}),
    ()=>archived({...exactArchive,schoolId:id(7)}),()=>archived({...exactArchive,categoryId:id(17)}),
    ()=>archived({...exactArchive,menuId:id(33)}),()=>archived({...exactArchive,servingOn:'2026-12-09'}),
    ()=>archived({...exactArchive,revision:1}),
    ()=>archived({...exactArchive,disposition:'SERVED'}),
    ()=>archived({...exactArchive,actor:'synthetic-archive-marker'}),
    ()=>new Response(null,{status:404}),()=>{throw new TypeError('synthetic archive connection loss');},
  ]){
    const f=fixture();
    f.setArchiveResponse(answer);
    const result=await f.render('archive',{day,menuAfter:after});
    assert.match(result,/The withdrawal disposition for this menu could not be verified/);
    assert.doesNotMatch(result,/Revision |Draft abandoned|Published, then withdrawn|synthetic-archive-marker|data-revalidate-private-page/);
    assert.deepEqual(f.calls,[...authorised,archiveApi]);
    const retry=link(result,'Retry this exact menu and date');
    assert.equal(retry.pathname,archivePage);
    assert.deepEqual(query(retry),{day,menuAfter:after});
    f.setArchiveResponse(()=>privateDay(exactArchive));
    assert.match(await f.render('archive',query(retry)),/Published, then withdrawn/);
    assert.deepEqual(f.calls,[...authorised,archiveApi]);
  }
});

test('fresh read authority is required before the archive endpoint and failures never expose a disposition',async()=>{
  const f=fixture();
  for(const input of [{day:[day,day]},{day:'2026-02-31'},{day,other:'x'}]){
    await assert.rejects(f.render('archive',input),err=>err===denied);
    assert.deepEqual(f.calls,[]);
  }
  f.setMembershipResponse(()=>Response.json([{id:school,slug:'synthetic-school',displayName:'Synthetic school',
    permissions:['canteen.menus.manage']}]));
  assert.match(await f.render('archive',{day}),/could not be verified/);
  assert.deepEqual(f.calls,[member]);

  const g=fixture();
  for(const response of [
    (body:unknown)=>Response.json(body,{status:206,headers:{'Cache-Control':'no-store'}}),
    (body:unknown)=>Response.json(body,{headers:{'Cache-Control':'no-store','Content-Range':'bytes 0-7/900'}}),
    (body:unknown)=>Response.json(body),
  ]){
    g.setCapResponse(response);
    const incomplete=await g.render('archive',{day});
    assert.match(incomplete,/could not be verified/);
    assert.match(incomplete,/Retry this exact menu and date/);
    assert.doesNotMatch(incomplete,/Published, then withdrawn/);
    assert.deepEqual(g.calls,authorised);
  }
  g.setCapResponse(privateDay);
  g.dropRead();
  const disabled=await g.render('archive',{day});
  assert.match(disabled,/could not be verified/);
  assert.doesNotMatch(disabled,/Published, then withdrawn|Retry this exact menu/);
  assert.deepEqual(g.calls,authorised);

  const h=fixture();
  h.setArchiveResponse(()=>new Response(null,{status:403}));
  const revoked=await h.render('archive',{day});
  assert.match(revoked,/could not be verified/);
  assert.doesNotMatch(revoked,/Published, then withdrawn|Retry this exact menu/);
  assert.deepEqual(h.calls,[...authorised,archiveApi]);
});
