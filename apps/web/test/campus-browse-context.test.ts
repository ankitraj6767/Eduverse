import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {test} from 'node:test';
import {compileFunction} from 'node:vm';
import {createElement,type ReactNode} from 'react';
import {renderToStaticMarkup} from 'react-dom/server';
import ts from 'typescript';
import * as campus from '../lib/campus-directory-contracts.ts';
import * as review from '../lib/campus-directory-review.ts';
import {schoolIdSchema} from '../lib/contracts.ts';

const external=createRequire(import.meta.url);
function load<T>(path:string,dependencies:Record<string,unknown>){
  const source=new URL(path,import.meta.url);
  const {outputText,diagnostics}=ts.transpileModule(readFileSync(source,'utf8'),{
    fileName:source.pathname,reportDiagnostics:true,
    compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022},
  });
  assert.deepEqual(diagnostics,[]);
  const exports={} as T;
  compileFunction(outputText,['require','exports'])((name:string)=>{
    assert.ok(Object.hasOwn(dependencies,name),'Unexpected dependency: '+name);
    return dependencies[name];
  },exports);
  return exports;
}

const root='../app/workspace/[schoolId]/campuses/';
const schoolId='8eca3aac-9850-4a0f-a905-623427775c4c';
const id=(index:number)=>'81000000-9850-4a0f-a905-'+String(index).padStart(12,'0');
const origin='https://eduverse.example';
const syntheticToken='synthetic-api-session';
const key=Buffer.alloc(32,123);
const pageSize=campus.CAMPUS_PAGE_SIZE;
const data=Array.from({length:pageSize+3},(_,i)=>campus.campusRow.parse({
  id:id(i+1),code:'CODE-'+(i+1),label:'Synthetic campus '+(i+1),
  state:i<=pageSize?'ACTIVE':'RETIRED',revision:0,
}));
const earliestEnd=data[pageSize-1].id;
const active=data[pageSize],retired=data[pageSize+1];
const endpoint='/api/v1/schools/'+schoolId+'/campuses';
const created=campus.campusRow.parse({id:id(pageSize+4),code:'FRESH_SITE',label:'Synthetic fresh campus',state:'ACTIVE',revision:0});
type Query=Record<string,string|string[]|undefined>;
class ApiError extends Error{
  readonly status:number;
  constructor(status:number){super('Synthetic private response');this.status=status;}
}
function fixture({grants,caps={canRead:true,canManage:true},rangedRows,listStatus=200,createStatus=201,createRevision=0,rangedReceipt=false}:{
  grants:string[];caps?:campus.CampusCapabilities;rangedRows?:campus.CampusRow[];listStatus?:number;
  createStatus?:number;createRevision?:number;rangedReceipt?:boolean;
}){
  const calls:string[]=[],reviews:string[]=[],writes:string[]=[];
  let stored=false;
  const api={
    ApiError,
    memberships:async()=>[{id:schoolId,displayName:'Synthetic School',permissions:grants}],
    async response(path:string,token:string,body?:unknown,method='GET'){
      assert.equal(token,syntheticToken);
      calls.push(path);
      if(method==='POST'){
        assert.equal(path,endpoint);
        assert.deepEqual(body,{code:created.code,label:created.label});
        writes.push(method);
        stored=createStatus===201&&createRevision===0&&!rangedReceipt;
        return Response.json({id:created.id,revision:createRevision},{status:createStatus,headers:{
          'cache-control':'private, no-store',...(rangedReceipt?{'content-range':'bytes 0-34/100'}:{})}});
      }
      assert.equal(method,'GET');
      const url=new URL(path,origin);
      const details=url.pathname.slice(endpoint.length);
      let result:unknown;
      const headers=new Headers({'cache-control':'private, no-store'});
      if(details==='/capabilities')result=caps;
      else if(details===''){
        const query=Object.fromEntries(url.searchParams);
        assert.ok(Object.keys(query).every(key=>['after','limit'].includes(key)));
        assert.equal(query.limit,String(pageSize+1));
        if(listStatus!==200)throw new ApiError(listStatus);
        if(rangedRows!==undefined){
          headers.set('Content-Range','items 0-0/2');
          result=rangedRows;
        }else result=(stored?[...data,created]:data).filter(row=>!query.after||row.id>query.after).slice(0,pageSize+1);
      }else{
        result=(stored?[...data,created]:data).find(row=>'/'+row.id===details);
        if(!result)throw new ApiError(404);
      }
      return {status:200,headers,json:async()=>result};
    },
  };
  const auth={sessionToken:async()=>syntheticToken,cookieName:()=> 'fixture-session',key:()=>key,appOrigin:()=>origin};
  const navigate={notFound:()=>{throw Error('fixture-not-found');},redirect:(path:string)=>{throw Error('fixture-redirect '+path);}};
  const academic=load('../lib/academic-view.ts',{'server-only':{},'next/navigation':navigate,'./api':api,
    './auth':auth,'./contracts':{schoolIdSchema}});
  const campusApi=load('../lib/campus-directory-api.ts',{'server-only':{},'./api':api,'./campus-directory-contracts':campus});
  const receiptHelper=load<typeof import('../lib/campus-grant-receipt-api.ts')>('../lib/campus-grant-receipt-api.ts',{
    'server-only':{},zod:external('zod'),'./api':api,'./campus-directory-contracts':campus,
  });
  const access=load<typeof import('../app/workspace/[schoolId]/campuses/access.ts')>(root+'access.ts',{
    'server-only':{},'next/navigation':navigate,'next/headers':{cookies:async()=>({get:()=>({value:'fixture-cookie'})})},
    '../../../../lib/academic-view':academic,'../../../../lib/api':api,'../../../../lib/auth':auth,
    '../../../../lib/campus-directory-api':campusApi,'../../../../lib/campus-directory-contracts':campus,
    '../../../../lib/campus-directory-review':{makeCampusReview:async(...args:Parameters<typeof review.makeCampusReview>)=>{
      reviews.push(args[2].prior?.id??'create');return review.makeCampusReview(...args);
    }},
  });
  async function page(query:Query={},selected?:string){
    const lib=selected?'../../../../../lib/':'../../../../lib/';
    const local=selected?'../':'./';
    const {default:Page}=load<{default:(input:{params:Promise<{schoolId:string;campusId?:string}>;searchParams:Promise<Query>})=>Promise<ReactNode>}>(
      root+(selected?'[campusId]/page.tsx':'page.tsx'),{
        'next/navigation':navigate,'react/jsx-runtime':external('react/jsx-runtime'),
        [lib+'academic-view']:academic,[lib+'campus-directory-api']:campusApi,[lib+'campus-directory-contracts']:campus,
        [lib+'campus-grant-receipt-api']:receiptHelper,
        [local+'access']:access,
        [local+'campus-controls']:{ReviewedCampusEditor:({returnPath}:{returnPath:string})=>
          createElement('a',{href:returnPath},'Fixture editor return')},
        [selected?'../../homework/frame':'../homework/frame']:
          {HomeworkFrame:({children}:{children:ReactNode})=>createElement('main',null,children)},
      });
    return renderToStaticMarkup(await Page({params:Promise.resolve({schoolId,campusId:selected}),searchParams:Promise.resolve(query)}));
  }
  async function create(){
    type Result=import('../app/workspace/[schoolId]/campuses/actions.ts').CampusResult;
    type Submit=(previous:Result,form:FormData)=>Promise<Result>;
    const actions=load(root+'actions.ts',{
      'next/headers':{headers:async()=>new Headers({origin})},'../../../../lib/api':api,
      '../../../../lib/auth':auth,'../../../../lib/campus-directory-api':campusApi,
      '../../../../lib/campus-directory-contracts':campus,'../../../../lib/campus-directory-review':review,'./access':access,
    });
    let result:Result={kind:'idle'},submit:Submit|undefined,index=0;
    const editor=load<typeof import('../app/workspace/[schoolId]/campuses/campus-controls.tsx')>(root+'campus-controls.tsx',{
      'react/jsx-runtime':external('react/jsx-runtime'),'../homework/homework.module.css':{},
      '../../../../lib/campus-directory-contracts':campus,'./actions':actions,
      react:{useSyncExternalStore:()=>{index=0;return true;},
        useState:()=>[[created.code,created.label,'create',true][index++],()=>{}],
        useActionState:(callback:Submit)=>{submit=callback;return [result,()=>{},false];}},
    });
    const props={schoolName:'Synthetic School',returnPath:campus.campusPath(schoolId),
      ticket:await access.campusReviewTicket(schoolId,'Synthetic School',null)};
    const render=()=>renderToStaticMarkup(editor.ReviewedCampusEditor(props));
    assert.match(render(),/Create reviewed campus/);
    assert.ok(submit);
    const payload=new FormData();
    payload.set('confirm','yes');payload.set('code',created.code);payload.set('label',created.label);
    result=await submit(result,payload);
    return {result,html:render()};
  }
  return {page,calls,reviews,create,writes};
}
const reader=[campus.CAMPUS_DIRECTORY_READ];
const manage=[campus.CAMPUS_DIRECTORY_MANAGE];
function urlByLabel(html:string,label:string){
  const anchors=[...html.matchAll(/<a [^>]*href="([^"]+)"[^>]*>([^<]+)<\/a>/g)];
  const href=anchors.find(([, ,text])=>text===label)?.[1];
  assert.ok(href,'Missing '+label);
  return new URL(href.replaceAll('&amp;','&'),origin);
}
const filterOf=(url:URL):Query=>Object.fromEntries(url.searchParams);

test('a local filter explicitly scopes the current page and does not lose the next page on zero matches',async()=>{
  const f=fixture({grants:reader});
  const empty=await f.page({state:'retired'});
  assert.match(empty,/Filter by status on this page only/);
  assert.match(empty,/Other pages may contain more matches/);
  assert.match(empty,/No retired campus entries on this page/);
  assert.doesNotMatch(empty,/Synthetic campus [0-9]|Create a campus entry/);
  assert.match(empty,/aria-current="page" href="[^"]+state=retired">Retired/);
  const target=urlByLabel(empty,'Next campus page');
  assert.deepEqual(filterOf(target),{after:earliestEnd,state:'retired'});
  assert.deepEqual(f.calls,[endpoint+'/capabilities',endpoint+'?limit='+String(pageSize+1)]);
  const next=await f.page(filterOf(target));
  assert.match(next,new RegExp(retired.label));
  assert.doesNotMatch(next,new RegExp(active.label));
  const first=urlByLabel(next,'First campus page');
  assert.deepEqual(filterOf(first),{state:'retired'});
  assert.deepEqual(f.calls.slice(2),[endpoint+'/capabilities',endpoint+'?limit='+String(pageSize+1)+'&after='+earliestEnd]);
  assert.deepEqual(f.reviews,[]);
});

test('reader detail opens only the exact record and returns to the same validated page and filter',async()=>{
  const f=fixture({grants:reader});
  const query={after:earliestEnd,state:'retired'};
  const all=await f.page(query);
  const detail=urlByLabel(all,retired.code+' · '+retired.label);
  assert.equal(detail.pathname,campus.campusPath(schoolId,retired.id));
  assert.deepEqual(filterOf(detail),query);
  assert.deepEqual(filterOf(urlByLabel(all,'Active')),{after:earliestEnd,state:'active'});
  assert.deepEqual(filterOf(urlByLabel(all,'All statuses')),{after:earliestEnd});
  const page=await f.page(filterOf(detail),retired.id);
  assert.match(page,new RegExp(retired.label));
  assert.doesNotMatch(page,/Change this campus entry|Fixture editor return|Check a known grant receipt/);
  const back=urlByLabel(page,'Back to campus directory');
  assert.equal(back.pathname,campus.campusPath(schoolId));
  assert.deepEqual(filterOf(back),query);
  assert.deepEqual(f.calls.slice(2),[endpoint+'/capabilities',endpoint+'/'+retired.id]);
  assert.deepEqual(f.reviews,[]);
});

test('manage-only creation does not read or expose filters and existing both-grant review keeps safe return context',async()=>{
  const only=fixture({grants:manage});
  const html=await only.page();
  assert.match(html,/Create a campus entry/);
  assert.doesNotMatch(html,/Filter by status|Synthetic campus [0-9]/);
  assert.deepEqual(only.calls,[endpoint+'/capabilities']);
  assert.deepEqual(only.reviews,['create']);
  await assert.rejects(only.page({state:'active'}),/fixture-not-found/);
  await assert.rejects(only.page({state:'active'},active.id),/fixture-not-found/);
  assert.ok(only.calls.every(path=>path===endpoint+'/capabilities'));
  const dual=fixture({grants:[...reader,...manage]});
  const query={after:earliestEnd,state:'active'};
  const edit=await dual.page(query,active.id);
  assert.match(edit,/Change this campus entry/);
  assert.doesNotMatch(edit,/Check a known grant receipt/);
  const reload=urlByLabel(edit,'Fixture editor return');
  assert.equal(reload.pathname,campus.campusPath(schoolId,active.id));
  assert.deepEqual(filterOf(reload),query);
  assert.deepEqual(dual.reviews,[active.id]);
});

test('malformed or arbitrary route context cannot redirect or widen directory reads',async()=>{
  const f=fixture({grants:reader});
  for(const query of [{after:'https://other.example'},{state:'ACTIVE'},{state:['active','retired']},
    {returnTo:'https://other.example'},{after:[earliestEnd]}]){
    await assert.rejects(f.page(query),/fixture-not-found/);
    await assert.rejects(f.page(query,active.id),/fixture-not-found/);
  }
  assert.ok(f.calls.every(path=>path===endpoint+'/capabilities'));
  const denied=fixture({grants:reader,caps:{canRead:false,canManage:true}});
  await assert.rejects(denied.page({state:'active'}),/fixture-not-found/);
  assert.deepEqual(denied.calls,[endpoint+'/capabilities']);
});

test('a successful-looking ranged campus list cannot assert an empty inventory or present partial records',async()=>{
  for(const {query,rangedRows} of [
    {query:{},rangedRows:[]},
    {query:{after:earliestEnd,state:'retired'},rangedRows:[retired]},
  ] satisfies {query:Query;rangedRows:campus.CampusRow[]}[]){
    const f=fixture({grants:reader,rangedRows});
    const html=await f.page(query);
    assert.match(html,/This campus directory page could not be verified/);
    assert.doesNotMatch(html,/No campus entries have been recorded|No retired campus entries|Synthetic campus [0-9]|First campus page|Next campus page|Create a campus entry/);
    const retry=urlByLabel(html,'Retry this campus page');
    assert.equal(retry.pathname,campus.campusPath(schoolId));
    assert.deepEqual(filterOf(retry),query);
    assert.deepEqual(f.calls,[endpoint+'/capabilities',endpoint+'?limit='+String(pageSize+1)+
      (query.after?'&after='+query.after:'')]);
    assert.deepEqual(f.reviews,[]);
    const refreshed=fixture({grants:reader});
    const restored=await refreshed.page(filterOf(retry));
    assert.match(restored,/Synthetic campus/);
    assert.doesNotMatch(restored,/Retry this campus page/);
  }
  const dual=fixture({grants:[...reader,...manage],rangedRows:[]});
  assert.match(await dual.page(),/Create a campus entry/);
  assert.deepEqual(dual.reviews,['create']);
  for(const status of [401,403,404]){
    const f=fixture({grants:reader,listStatus:status});
    await assert.rejects(f.page({after:earliestEnd,state:'retired'}),status===401?/fixture-redirect/:/fixture-not-found/);
  }
});

test('a verified created campus beyond page one has an exact authenticated read continuation',async()=>{
  const caps={canRead:true,canManage:true};
  const f=fixture({grants:[...reader,...manage],caps});
  const {result,html}=await f.create();
  assert.equal(result.kind,'saved');
  assert.match(html,/Campus directory entry created/);
  const first=await f.page();
  assert.doesNotMatch(first,/Synthetic fresh campus/);
  assert.match(first,/Next campus page/);
  const detail=urlByLabel(html,'Open created campus');
  assert.equal(detail.pathname,campus.campusPath(schoolId,created.id));
  assert.equal(detail.search,'');
  assert.match(await f.page({},created.id),/Synthetic fresh campus/);
  assert.deepEqual(f.calls,[endpoint+'/capabilities',endpoint,endpoint+'/capabilities',endpoint+'?limit='+String(pageSize+1),
    endpoint+'/capabilities',endpoint+'/'+created.id]);
  caps.canRead=false;
  await assert.rejects(f.page({},created.id),/fixture-not-found/);
  assert.deepEqual(f.calls.slice(-1),[endpoint+'/capabilities']);
  assert.deepEqual(f.writes,['POST']);
});

test('create-only or currently nonreading actors get the same receipt without a detail affordance',async()=>{
  for(const {grants,caps} of [
    {grants:manage,caps:{canRead:true,canManage:true}},
    {grants:[...reader,...manage],caps:{canRead:false,canManage:true}},
  ]){
    const f=fixture({grants,caps});
    const {result,html}=await f.create();
    assert.equal(result.kind,'saved');
    assert.match(html,/Campus directory entry created/);
    assert.doesNotMatch(html,/Open created campus/);
    assert.deepEqual(f.calls,[endpoint+'/capabilities',endpoint]);
    assert.deepEqual(f.writes,['POST']);
  }
});

test('incomplete, mismatched or pending create response provides no created campus link',async()=>{
  for(const config of [{createStatus:202},{createRevision:1},{rangedReceipt:true}]){
    const f=fixture({grants:[...reader,...manage],...config});
    const {result,html}=await f.create();
    assert.equal(result.kind,'uncertain');
    assert.doesNotMatch(html,/Open created campus|Campus directory entry created/);
    assert.deepEqual(f.calls,[endpoint+'/capabilities',endpoint]);
    assert.deepEqual(f.writes,['POST']);
  }
});

test('exact campus receipt link requires separate grant manager authority without a receipt or discovery request',async()=>{
  const f=fixture({grants:[...reader,'campus_access.grants.manage']});
  for(const row of [active,retired]){
    const detail=await f.page({},row.id);
    const target=urlByLabel(detail,'Check a known grant receipt for this campus');
    assert.equal(target.pathname,'/workspace/'+schoolId+'/campus-grant-receipt');
    assert.deepEqual(filterOf(target),{campus:row.id});
  }
  assert.deepEqual(f.calls,[endpoint+'/capabilities',endpoint+'/'+active.id,endpoint+'/capabilities',endpoint+'/'+retired.id]);
  assert.deepEqual(f.reviews,[]);assert.deepEqual(f.writes,[]);
});
