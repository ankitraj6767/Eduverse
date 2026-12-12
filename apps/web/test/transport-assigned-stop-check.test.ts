import assert from 'node:assert/strict';
import test from 'node:test';
import {existsSync,readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {dirname,resolve} from 'node:path';
import {fileURLToPath} from 'node:url';
import {compileFunction} from 'node:vm';
import {createElement,type ReactNode} from 'react';
import {renderToStaticMarkup} from 'react-dom/server';
import ts from 'typescript';

const web=fileURLToPath(new URL('../',import.meta.url)),external=createRequire(import.meta.url),origin='http://127.0.0.1:8080';
const id=(n:number)=>'8bf764f4-dc8a-475d-8dd5-'+n.toString(16).padStart(12,'0');
const [school,student,route,stop,assignment,sibling,siblingStop,cursor]=Array.from({length:8},(_,i)=>id(i+1));
const token='synthetic-exact-published-stop-session',rawJwtKey=Buffer.alloc(32,71);
const denied=new Error('not-found'),signedOut=new Error('sign-in');
const member='/api/v1/me/schools',studentPath='/api/v1/schools/'+school+'/students/'+student;
const transport='/api/v1/schools/'+school+'/transport',assignmentPath=transport+'/students/'+student+'/assignment';
const routePath=transport+'/routes/'+route,routeAccess=transport+'/route-capabilities';
const viewRoute='/workspace/'+school+'/students/'+student+'/transport';
const grants=['students.read','transport.assignments.manage','transport.routes.read'];
const saved={id:assignment,routeId:route,stopId:stop,routeLabel:'Synthetic frozen route',stopLabel:'Synthetic target stop',
  pickup:'08:20',dropOff:'16:40',timezone:'Asia/Kolkata',assignedOn:'2090-05-01',active:true};
const routeDetail={route:{id:route,code:'FIX-01',label:saved.routeLabel,state:'PUBLISHED',revision:7},stops:[
  {id:siblingStop,label:'Synthetic not selected stop',position:1,pickup:'08:10',dropOff:'16:50'},
  {id:stop,label:saved.stopLabel,position:2,pickup:saved.pickup,dropOff:saved.dropOff},
]};
const values:Record<string,unknown>={
  [studentPath]:{id:student,displayName:'Synthetic protected learner',studentNumber:'NOT-A-PLAN-FIELD',revision:1},
  [transport+'/assignment-capabilities']:{canManage:true},[assignmentPath+'-options']:{eligible:true},
  [assignmentPath]:saved,[routePath]:routeDetail,[routeAccess]:{canRead:true,canManage:false,timezone:saved.timezone},
};
const expected=[member,assignmentPath,routeAccess,routePath,member,assignmentPath,routeAccess];
const label='Check this assigned stop in the published route',again='Check this exact assigned stop again';
function fixture(override?:(path:string,n:number)=>unknown){
  const trace:string[]=[],cache=new Map<string,Record<string,unknown>>();
  const fetchFixture:typeof fetch=async(url,options)=>{
    assert.ok(url instanceof URL);
    assert.equal(url.origin,origin);
    assert.equal(options?.cache,'no-store');
    assert.equal(options?.method,'GET');
    assert.equal(new Headers(options?.headers).get('Authorization'),'Bearer '+token);
    const path=url.pathname+url.search;
    trace.push(path);
    const supplied=override?.(path,trace.filter(current=>current===path).length);
    if(supplied instanceof Response)return supplied;
    if(path===member)return Response.json([{id:school,slug:'synthetic-school',displayName:'Current school',permissions:supplied??grants}]);
    assert.ok(path in values||supplied!==undefined,'unexpected '+path);
    return Response.json(supplied??values[path],{headers:{'Cache-Control':'no-store'}});
  };
  function load(file:string):Record<string,unknown>{
    const memoized=cache.get(file);
    if(memoized)return memoized;
    const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,esModuleInterop:true,ignoreDeprecations:'6.0'}});
    assert.deepEqual(diagnostics,[]);
    const module={exports:{}};cache.set(file,module.exports);
    const lookup=(name:string):unknown=>{
      if(name==='server-only'||name.endsWith('.module.css'))return {};
      if(name==='next/navigation')return {notFound:()=>{throw denied;},redirect:()=>{throw signedOut;}};
      if(name==='next/headers')return {headers:async()=>new Headers({origin})};
      if(name==='next/cache')return {revalidatePath:()=>{}};
      if(name==='next/link')return ({children,href}:{children:ReactNode;href:string})=>createElement('a',{href},children);
      if(name.endsWith('/print-controls'))return {RevalidatePrivatePage:()=>null};
      if(!name.startsWith('.'))return external(name);
      const path=resolve(dirname(file),name);
      if(path===resolve(web,'lib/auth'))return {sessionToken:async()=>token,key:()=>rawJwtKey,appOrigin:()=>origin};
      return load([path+'.ts',path+'.tsx',path].find(existsSync)??path);
    };
    compileFunction(outputText,['require','module','exports','fetch','process'],{filename:file})(
      lookup,module,module.exports,fetchFixture,{env:{EDUVERSE_API_ORIGIN:origin}});
    return module.exports;
  }
  const view=resolve(web,'app/workspace/[schoolId]/students/[studentId]/transport');
  async function seal({owner=token,exactStudent=student}={}){
    const {sealAssignedStopCheck}=load(resolve(web,'lib/transport-assigned-stop-check.ts')) as
      typeof import('../lib/transport-assigned-stop-check');
    return sealAssignedStopCheck(rawJwtKey,owner,{school,student:exactStudent,assignment,route,stop,origin:{after:cursor}});
  }
  return {trace,seal,async active(){
    const {default:Page}=load(resolve(view,'page.tsx')) as
      typeof import('../app/workspace/[schoolId]/students/[studentId]/transport/page');
    return renderToStaticMarkup(await Page({params:Promise.resolve({schoolId:school,studentId:student}),
      searchParams:Promise.resolve({after:cursor})}));
  },async plan(selection?:string,requestedStudent=student){
    const {default:Page}=load(resolve(view,'check-stop/page.tsx')) as
      typeof import('../app/workspace/[schoolId]/students/[studentId]/transport/check-stop/page');
    return renderToStaticMarkup(await Page({params:Promise.resolve({schoolId:school,studentId:requestedStudent}),
      searchParams:Promise.resolve({selection:selection??await seal()})}));
  }};
}
function href(html:string,action:string){
  const url=html.match(new RegExp('href="([^"]+)"[^>]*>'+action))?.[1];
  assert.ok(url,'Missing exact '+action+' link');
  return new URL(url.replaceAll('&amp;','&'),origin);
}

test('exact current assignment offers a separately authorized published stop position check',async()=>{
  const f=fixture();
  const entry=await f.active();
  const url=href(entry,label);
  assert.equal(url.pathname,viewRoute+'/check-stop');
  assert.ok(url.searchParams.get('selection'));
  assert.ok(!url.href.includes(route)&&!url.href.includes(stop)&&!url.href.includes(cursor));
  assert.ok(!f.trace.includes(routePath)&&!f.trace.includes(routeAccess));
  f.trace.length=0;
  const html=await f.plan(url.searchParams.get('selection')!);
  assert.match(html,/Position 2:<\/strong> Synthetic target stop/);
  assert.match(html,/Synthetic frozen route/);
  assert.match(html,/08:20.*16:40/);
  assert.doesNotMatch(html,/Synthetic not selected stop|Synthetic protected learner|NOT-A-PLAN-FIELD|Review revocation|Assign reviewed stop/);
  assert.equal(href(html,'Back to this transport assignment').searchParams.get('after'),cursor);
  assert.deepEqual(f.trace,expected);
});

test('assignment plus assigned-only supervisor is not ordinary published-stop route authority',async()=>{
  for(const permissions of [grants.slice(0,2),[...grants.slice(0,2),'transport.routes.assigned']]){
    const f=fixture(path=>path===member?permissions:undefined);
    assert.doesNotMatch(await f.active(),new RegExp(label));
    f.trace.length=0;
    await assert.rejects(f.plan(),denied);
    assert.deepEqual(f.trace,[member]);
  }
  const f=fixture();
  await assert.rejects(f.plan(await f.seal({owner:'different session'})),denied);
  await assert.rejects(f.plan(await f.seal(),sibling),denied);
  assert.deepEqual(f.trace,[member,member]);
});

test('changed or revoked exact assignment cannot reveal the previous plan or another stop',async()=>{
  for(const change of ['initial assignment','late assignment','late membership','late native route grant']){
    const f=fixture((path,n)=>{
      if(path===assignmentPath&&((change==='initial assignment'&&n===1)||(change==='late assignment'&&n===2)))
        return {...saved,id:sibling,stopId:siblingStop};
      if(change==='late membership'&&path===member&&n===2)return grants.slice(0,2);
      if(change==='late native route grant'&&path===routeAccess&&n===2)return new Response(null,{status:403});
    });
    await assert.rejects(f.plan(),denied);
    assert.equal(f.trace.filter(path=>path===routePath).length,change==='initial assignment'?0:1);
    assert.ok(!f.trace.includes(studentPath));
  }
});

test('temporary and partial plans are neutral; valid-looking same-name replacement or archive is not evidence',async()=>{
  for(const result of [
    ()=>new Response(null,{status:503}),
    ()=>Response.json(routeDetail,{status:206,headers:{'Cache-Control':'no-store'}}),
    ()=>({...routeDetail,route:{...routeDetail.route,state:'ARCHIVED'}}),
    ()=>({...routeDetail,stops:[routeDetail.stops[0],{...routeDetail.stops[1],id:sibling}]}),
  ]){
    const f=fixture(path=>path===routePath?result():undefined);
    const selected=await f.seal();
    const html=await f.plan(selected);
    assert.match(html,/Published stop not verified/);
    assert.doesNotMatch(html,/Synthetic (target|not selected|frozen)|08:20|16:40/);
    assert.equal(href(html,again).searchParams.get('selection'),selected);
    assert.deepEqual(f.trace,expected.slice(0,4));
  }
});
