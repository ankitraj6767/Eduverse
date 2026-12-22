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
import {canInspectClassStaff,CLASS_STAFF_INSPECTION_GRANTS,classStaffPath,verifyClassStaffPage} from '../lib/class-staff-inspection-contracts.ts';

const web=fileURLToPath(new URL('../',import.meta.url)),external=createRequire(import.meta.url);
const id=(n:number)=>'67284575-428b-45cd-b2ac-'+String(n).padStart(12,'0');
const school={id:id(1),slug:'synthetic-class-school',displayName:'Synthetic school'};
const year={id:id(2),label:'Synthetic academic year',startsOn:'2031-01-01',endsOn:'2031-12-31'};
const cls={id:id(3),yearId:year.id,label:'Synthetic class',section:'A'};
const scope={school:school.id,year:year.id,cls:cls.id};
const directory='/api/v1/me/schools',years='/api/v1/schools/'+school.id+'/academic-years',classes=years+'/'+year.id+'/classes';
const endpoint=classes+'/'+cls.id+'/staff',exact=endpoint+'/inspection';
const academicPage='/workspace/'+school.id+'/academics';
const view='app/workspace/[schoolId]/academics/class-staff/';
const origin='https://eduverse.invalid',apiOrigin='https://api.invalid';
const secret=new Uint8Array(32).fill(8);
const denied=new Error('Synthetic not found');
const account='synthetic-known<account>';
type Query=Record<string,string|string[]|undefined>;
type Check={kind:string;subject?:string;message?:string;record?:unknown};
type Wire=(body:unknown,status:number)=>Response;
const form=(subject=account)=>{const data=new FormData();data.append('subject',subject);return data;};
const assignment=(n:number)=>({subject:'synthetic-staff-'+String(n).padStart(2,'0'),canMarkAttendance:n%2===0});
const defaultPage=[assignment(1),assignment(2)];

function fixture(){
  const calls:{path:string;query:Record<string,string>}[]=[],cache=new Map<string,Record<string,unknown>>();
  const state={permissions:[...CLASS_STAFF_INSPECTION_GRANTS] as string[],session:'synthetic-session',signedIn:true,
    origin,rows:defaultPage as unknown[],listStatus:200,exactStatus:200,
    exactRecord:{assigned:true,canMarkAttendance:false} as unknown,classes:[cls],
    listWire:null as Wire|null,exactWire:null as Wire|null};
  const redirects:string[]=[];
  const privateJson=(body:unknown,status=200)=>Response.json(body,{status,headers:{'Cache-Control':'no-store'}});
  const fetchFixture:typeof fetch=async(input,init)=>{
    assert.ok(input instanceof URL);
    assert.equal(input.origin,apiOrigin);
    assert.equal(init?.method,'GET');
    assert.equal(init?.cache,'no-store');
    assert.equal(init?.redirect,'error');
    assert.equal(init?.body,undefined);
    assert.equal(new Headers(init?.headers).get('Authorization'),'Bearer '+state.session);
    const path=input.pathname,query=Object.fromEntries(input.searchParams);
    calls.push({path,query});
    if(path===directory)return Response.json([{...school,permissions:state.permissions}]);
    if(path===years)return Response.json([year]);
    if(path===classes)return Response.json(state.classes);
    if(path===endpoint){
      assert.equal(query.limit,'25');
      assert.ok(Object.keys(query).every(key=>key==='limit'||key==='after'));
      return state.listWire?state.listWire(state.rows,state.listStatus):privateJson(state.rows,state.listStatus);
    }
    assert.equal(path,exact,'Unexpected data, broad member or mutation request');
    assert.deepEqual(query,{subject:account});
    return state.exactWire?state.exactWire(state.exactRecord,state.exactStatus):privateJson(state.exactRecord,state.exactStatus);
  };
  function load(file:string):Record<string,unknown>{
    const cached=cache.get(file);if(cached)return cached;
    const compiled=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,esModuleInterop:true,
        ignoreDeprecations:'6.0'}});
    assert.deepEqual(compiled.diagnostics,[]);
    const mod={exports:{}};cache.set(file,mod.exports);
    const importer=(name:string):unknown=>{
      if(name==='server-only')return {};
      if(name==='next/navigation')return {notFound:()=>{throw denied;},redirect:(to:string)=>{redirects.push(to);throw denied;}};
      if(name==='next/headers')return {headers:async()=>new Headers({origin:state.origin})};
      if(name==='next/link')return ({href,children}:{href:string;children:ReactNode})=>createElement('a',{href},children);
      if(name.endsWith('.module.css'))return {};
      if(!name.startsWith('.'))return external(name);
      const filePath=resolve(dirname(file),name);
      if(filePath===resolve(web,'lib/auth'))return {sessionToken:async()=>state.signedIn?state.session:undefined,appOrigin:()=>origin,key:()=>secret};
      if(filePath===resolve(web,'app/workspace/[schoolId]/academics/form'))return {AcademicForm:()=>null};
      if(filePath===resolve(web,'app/workspace/[schoolId]/my-report-cards/print-controls'))return {RevalidatePrivatePage:()=>null};
      return load([filePath,filePath+'.ts',filePath+'.tsx'].find(existsSync)??filePath);
    };
    compileFunction(compiled.outputText,['require','module','exports','fetch','process'],{filename:file})(
      importer,mod,mod.exports,fetchFixture,{env:{EDUVERSE_API_ORIGIN:apiOrigin}});
    return mod.exports;
  }
  return {calls,state,redirects,
    async render(query:Query={year:year.id,class:cls.id},schoolId=school.id,academic=false){
      const file=academic?'app/workspace/[schoolId]/academics/page.tsx':view+'page.tsx';
      const page=load(resolve(web,file)) as {
        default:(props:{params:Promise<{schoolId:string}>;searchParams:Promise<Query>})=>Promise<ReactNode>;
      };
      return renderToStaticMarkup(await page.default({params:Promise.resolve({schoolId}),searchParams:Promise.resolve(query)}));
    },
    async inspect(data=form(),s=school.id,y=year.id,c=cls.id){
      const action=load(resolve(web,view+'actions.ts')) as {
        inspectKnownClassStaff:(s:string,y:string,c:string,data:FormData)=>Promise<Check>;
      };
      return action.inspectKnownClassStaff(s,y,c,data);
    }};
}

const paths=(f:ReturnType<typeof fixture>)=>f.calls.map(row=>row.path);
function nextCursor(html:string){
  const link=html.match(/href="([^"]+)"[^>]*>Next page<\/a>/)?.[1];
  assert.ok(link);
  const parsed=new URL(link.replaceAll('&amp;','&'),origin);
  const cursor=parsed.searchParams.get('cursor');
  assert.ok(cursor);
  return cursor;
}

test('exact manager entry is visible from known academic classes without opening student records or member catalogue',async()=>{
  const f=fixture();
  assert.ok(canInspectClassStaff(f.state.permissions));
  const html=await f.render({year:year.id},school.id,true);
  assert.ok(html.includes(classStaffPath(scope).replaceAll('&','&amp;')));
  assert.match(html,/Inspect class staff assignments/);
  assert.deepEqual(paths(f),[directory,years,classes]);
  assert.doesNotMatch(html,/View roster/);
  const selected=await f.render({year:year.id,class:cls.id},school.id,true);
  assert.match(selected,/Inspect class staff assignments/);
  assert.deepEqual(paths(f),[directory,years,classes,directory,years,classes]);
  for(const missing of CLASS_STAFF_INSPECTION_GRANTS){
    const deniedFixture=fixture();deniedFixture.state.permissions=deniedFixture.state.permissions.filter(grant=>grant!==missing);
    assert.ok(!canInspectClassStaff(deniedFixture.state.permissions));
    await assert.rejects(deniedFixture.render(),error=>error===denied);
    assert.deepEqual(paths(deniedFixture),[directory]);
  }
});

test('bounded list and sealed cursor remain exact to current session, school, year and class',async()=>{
  const f=fixture();f.state.rows=Array.from({length:25},(_,i)=>assignment(i+1));
  const first=await f.render();
  assert.match(first,/Synthetic class/);assert.match(first,/Synthetic academic year/);
  assert.match(first,/Stored attendance marking flag: Yes/);
  assert.match(first,/Stored attendance marking flag: No/);
  assert.match(first,/not establish effective attendance authority/);
  assert.ok(!first.includes('synthetic-staff-25'));
  const cursor=nextCursor(first);
  assert.ok(!cursor.includes('synthetic-staff-24'));
  assert.deepEqual(paths(f),[directory,years,classes,endpoint]);
  f.state.rows=[assignment(25)];
  const next=await f.render({year:year.id,class:cls.id,cursor});
  assert.match(next,/synthetic-staff-25/);
  assert.doesNotMatch(next,/synthetic-staff-24|Next page/);
  assert.deepEqual(f.calls.at(-1),{path:endpoint,query:{limit:'25',after:'synthetic-staff-24'}});
  f.calls.length=0;f.state.session='different-session';
  await assert.rejects(f.render({year:year.id,class:cls.id,cursor}),error=>error===denied);
  assert.deepEqual(paths(f),[directory]);
  f.state.session='synthetic-session';f.calls.length=0;
  await assert.rejects(f.render({year:year.id,class:id(99),cursor}),error=>error===denied);
  await assert.rejects(f.render({year:id(99),class:cls.id,cursor}),error=>error===denied);
  await assert.rejects(f.render({year:year.id,class:cls.id,cursor},id(99)),error=>error===denied);
  assert.deepEqual(paths(f),[directory,directory,directory]);
});

test('invalid selection, duplicate query fields and wrong exact catalogue never read class staff records',async()=>{
  const f=fixture();
  for(const query of [{year:[year.id,year.id],class:cls.id},{year:year.id,class:cls.id,subject:account},
    {year:year.id,class:cls.id,cursor:['bad','bad']},{class:cls.id}]){
    await assert.rejects(f.render(query),error=>error===denied);
  }
  assert.deepEqual(f.calls,[]);
  await assert.rejects(f.render({year:year.id,class:id(99)}),error=>error===denied);
  f.state.classes=[{...cls,yearId:id(99)}];
  await assert.rejects(f.render(),error=>error===denied);
  assert.deepEqual(paths(f),[directory,years,classes,directory,years,classes]);
});

test('authorized empty page is distinct from denial, outage, duplicate or malformed records',async()=>{
  const empty=fixture();empty.state.rows=[];
  assert.match(await empty.render(),/No active-member assignments are recorded/);
  assert.match(await empty.render(),/Check a known account/);
  for(const status of [403,404,503]){
    const f=fixture();f.state.listStatus=status;
    const html=await f.render();
    assert.match(html,/Current assignments unavailable/);
    assert.doesNotMatch(html,/No active-member assignments|synthetic-staff-01|Check a known account|Synthetic class · A/);
  }
  for(const rows of [[assignment(1),assignment(1)],[{...assignment(1),extra:'peer'}],
    [{...assignment(1),canMarkAttendance:'false'}],Array.from({length:26},(_,i)=>assignment(i+1))]){
    const f=fixture();f.state.rows=rows;
    const html=await f.render();
    assert.match(html,/Current assignments unavailable/);
    assert.doesNotMatch(html,/synthetic-staff-01|Check a known account/);
  }
  assert.throws(()=>verifyClassStaffPage([assignment(1)],assignment(1).subject));
});

test('known exact active account inspection distinguishes recorded false, recorded true and unassigned',async()=>{
  for(const record of [{assigned:true,canMarkAttendance:false},{assigned:true,canMarkAttendance:true},
    {assigned:false,canMarkAttendance:false}]){
    const f=fixture();f.state.exactRecord=record;
    assert.deepEqual(await f.inspect(),{kind:'verified',subject:account,record});
    assert.deepEqual(f.calls,[{path:directory,query:{}},{path:exact,query:{subject:account}}]);
  }
  for(const record of [{assigned:false,canMarkAttendance:true},{assigned:true}, {assigned:true,canMarkAttendance:true,subject:'peer'}]){
    const f=fixture();f.state.exactRecord=record;
    const result=await f.inspect();assert.equal(result.kind,'unavailable');assert.ok(!('subject'in result));assert.ok(!('record'in result));
  }
  for(const status of [404,503]){
    const f=fixture();f.state.exactStatus=status;
    assert.equal((await f.inspect()).kind,'unavailable');
  }
});

test('lost manager authority on fresh inspection navigates away from retained private results',async()=>{
  for(const missing of CLASS_STAFF_INSPECTION_GRANTS){
    const f=fixture();f.state.permissions=f.state.permissions.filter(grant=>grant!==missing);
    await assert.rejects(f.inspect(),error=>error===denied);
    assert.deepEqual(f.redirects,[classStaffPath(scope)]);
    assert.deepEqual(paths(f),[directory]);
  }
  const apiDenied=fixture();apiDenied.state.exactStatus=403;
  await assert.rejects(apiDenied.inspect(),error=>error===denied);
  assert.deepEqual(apiDenied.redirects,[classStaffPath(scope)]);
  assert.deepEqual(paths(apiDenied),[directory,exact]);
  const signout=fixture();signout.state.exactStatus=401;
  await assert.rejects(signout.inspect(),error=>error===denied);
  assert.deepEqual(signout.redirects,['/workspace']);
});

test('bad origin, duplicate or malformed account and invalid scope make no request',async()=>{
  const f=fixture(),repeated=form();repeated.append('subject',account);
  // FormData USVString replaces the unmatched surrogate before the server sees it.
  const malformedUnicode=form(account+'\uD800');
  assert.equal(malformedUnicode.get('subject'),account+'\uFFFD');
  for(const input of [repeated,form(''),form(' '+account),form(account+'\u0000'),malformedUnicode,form(account+'\uFFFD')])
    assert.equal((await f.inspect(input)).kind,'invalid');
  assert.equal((await f.inspect(form(),school.id,'invalid',cls.id)).kind,'invalid');
  f.state.origin='https://different.invalid';
  assert.equal((await f.inspect()).kind,'invalid');
  assert.deepEqual(f.calls,[]);
});

test('private no-store wire rejects contradictory cache, duplicate keys and oversized streams without exposing data',async()=>{
  const badHeaders:Wire=(body,status)=>Response.json(body,{status,headers:{'Cache-Control':'no-store, public'}});
  const duplicate:Wire=(_body,status)=>new Response('{"assigned":false,"assigned":true,"canMarkAttendance":false}',{
    status,headers:{'Cache-Control':'no-store','Content-Type':'application/json'}});
  const list=fixture();list.state.listWire=badHeaders;
  assert.match(await list.render(),/Current assignments unavailable/);
  const inspect=fixture();inspect.state.exactWire=duplicate;
  assert.equal((await inspect.inspect()).kind,'unavailable');
  const large=fixture();let cancelled=false;
  large.state.exactWire=(body,status)=>new Response(new ReadableStream<Uint8Array>({
    start(controller){controller.enqueue(new TextEncoder().encode(JSON.stringify(body)));controller.enqueue(new Uint8Array(513).fill(32));},
    cancel(){cancelled=true;},
  }),{status,headers:{'Cache-Control':'no-store','Content-Type':'application/json'}});
  assert.equal((await large.inspect()).kind,'unavailable');assert.ok(cancelled);
});
