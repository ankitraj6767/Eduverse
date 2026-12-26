import assert from 'node:assert/strict';
import test from 'node:test';
import {existsSync,readFileSync} from 'node:fs';
import {dirname,resolve} from 'node:path';
import {fileURLToPath} from 'node:url';
import {createRequire} from 'node:module';
import {compileFunction} from 'node:vm';
import {createElement,isValidElement,type ReactElement,type ReactNode} from 'react';
import {renderToStaticMarkup} from 'react-dom/server';
import ts from 'typescript';
import { familyHomeworkSchema, homeworkPublicationSchema, homeworkUrl, newHomeworkSchema } from '../lib/homework-contracts.ts';

const uid = '266ec2d9-d684-49d8-8c9b-ab8410aff408';
const base = { termId: uid, subjectId: uid, title: '  Practice fractions  ', instructions: 'Read page 2.', dueOn: '2028-02-29' };
test('homework accepts plain class-wide content with bounded text and valid calendar dates', () => {
  assert.equal(newHomeworkSchema.parse(base).title, 'Practice fractions');
  for (const extra of [{instructions: '   '}, {title: 'a'.repeat(141)}, {instructions: 'a'.repeat(4001)}, {dueOn: '2027-02-29'}, {termId: 'not-a-term'}])
    assert.equal(newHomeworkSchema.safeParse({...base, ...extra}).success, false);
});
test('publication uses exact safe revision and family reads drop private extras', () => {
  assert.deepEqual(homeworkPublicationSchema.parse({ id: uid, published: 'false', expectedRevision: '0' }),
    { id: uid, published: false, expectedRevision: 0 });
  for (const expectedRevision of ['9007199254740991', '-1', '+2', '01', '1e2', '']) {
    assert.equal(homeworkPublicationSchema.safeParse({ id: uid, published: 'true', expectedRevision }).success, false);
  }
  const row = familyHomeworkSchema.parse({ ...base, id: uid, classLabel: 'Example', section: 'A', subjectLabel: 'Math', studentId: uid, revision: 1, actor: 'Private' });
  assert.deepEqual(Object.keys(row).sort(), ['classLabel', 'dueOn', 'id', 'instructions', 'section', 'subjectLabel', 'title']);
});

type HomeworkState=import('../app/workspace/[schoolId]/homework/actions.ts').HomeworkState;
const scope={schoolId:uid,yearId:uid,classId:uid};
const item={id:uid,title:'Practice fractions',revision:1,published:false};
const published:HomeworkState={kind:'success',saved:{revision:2,published:true},message:'Published for linked families. No notifications were sent.'};
const withdrawn:HomeworkState={kind:'success',saved:{revision:3,published:false},message:'Withdrawn from the family portal. No notifications were sent.'};
function publicationFixture(state:HomeworkState){
  const file=new URL('../app/workspace/[schoolId]/homework/forms.tsx',import.meta.url);
  const external=createRequire(import.meta.url);
  const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{
    fileName:file.pathname,reportDiagnostics:true,
    compilerOptions:{module:ts.ModuleKind.CommonJS,target:ts.ScriptTarget.ES2022,jsx:ts.JsxEmit.ReactJSX},
  });
  assert.deepEqual(diagnostics,[]);
  const module={} as typeof import('../app/workspace/[schoolId]/homework/forms.tsx');
  let dispatch:((previous:HomeworkState,body:FormData)=>Promise<HomeworkState>)|undefined;
  const calls:unknown[][]=[];
  compileFunction(outputText,['require','exports'])((name:string)=>{
    if(name.endsWith('.module.css'))return {};
    if(name==='react')return {useSyncExternalStore:()=>true,useActionState:(action:typeof dispatch)=>{dispatch=action;return [state,()=>{},false];}};
    if(name==='../../../../lib/homework-contracts')return {homeworkUrl};
    if(name==='./actions')return {setHomeworkPublication:async (...args:unknown[])=>{calls.push(args);return withdrawn;}};
    return external(name);
  },module);
  const view=(row=item)=>module.PublicationForm({scope,item:row});
  return {view,calls,markup:(row=item)=>renderToStaticMarkup(view(row)),dispatch:(form:FormData)=>{
    assert.ok(dispatch);
    return dispatch(state,form);
  }};
}
function firstForm(node:ReactNode):ReactElement<{children?:ReactNode}>|undefined{
  if(Array.isArray(node))return node.map(firstForm).find(Boolean);
  if(!isValidElement<{children?:ReactNode}>(node))return undefined;
  return node.type==='form'?node:firstForm(node.props.children);
}

test('a fresher server revision supersedes either retained publication receipt and binds the next explicit action',async()=>{
  for(const [receipt,fresh,button,expected] of [
    [published,{...item,revision:3,published:false},'Publish homework','true'],
    [withdrawn,{...item,revision:4,published:true},'Withdraw homework','false'],
  ] as const){
    const f=publicationFixture(receipt);
    const html=f.markup(fresh);
    assert.match(html,new RegExp('>'+button+'<'));
    assert.match(html,new RegExp('name="expectedRevision" value="'+fresh.revision+'"'));
    assert.match(html,new RegExp('name="published" value="'+expected+'"'));
    assert.doesNotMatch(html,/role="status"|No notifications were sent/);
    const form=firstForm(f.view(fresh));
    assert.equal(form?.key,fresh.revision+':'+fresh.published);
    assert.match(html,/<input(?=[^>]+name="confirm")(?=[^>]+required="")[^>]+>/);
    assert.deepEqual(f.calls,[]);
    const data=new FormData();
    data.set('expectedRevision',String(fresh.revision));
    data.set('published',expected);
    data.set('confirm','on');
    await f.dispatch(data);
    assert.deepEqual(f.calls,[[scope,item.id,data]]);
  }
});

test('an acknowledged newer result is shown before the list catches up, but a contradictory same revision cannot show its old publication state',()=>{
  const f=publicationFixture(published);
  for(const sameOrOlder of [item,{...item,revision:2,published:true}]){
    const html=f.markup(sameOrOlder);
    assert.match(html,/name="expectedRevision" value="2"/);
    assert.match(html,/>Withdraw homework</);
    assert.match(html,/role="status"[^>]*>Published for linked families/);
  }
  const disputed=f.markup({...item,revision:2,published:false});
  assert.match(disputed,/>Publish homework</);
  assert.notEqual(firstForm(f.view({...item,revision:2,published:false}))?.key,firstForm(f.view())?.key);
  assert.doesNotMatch(disputed,/role="status"|No notifications were sent/);
  const newerSame=f.markup({...item,revision:4,published:true});
  assert.match(newerSame,/>Withdraw homework</);
  assert.match(newerSame,/name="expectedRevision" value="4"/);
  assert.doesNotMatch(newerSame,/role="status"|No notifications were sent/);
});

const familyRoot=fileURLToPath(new URL('../',import.meta.url));
const assignmentId=(n:number)=>'5501a26e-0b9b-43d2-bcfa-'+String(n).padStart(12,'0');
const syntheticSchool={id:uid,slug:'synthetic-school',displayName:'Synthetic family school'};
const familyRoute='/workspace/'+uid+'/my-homework';
const familyApi='/api/v1/schools/'+uid+'/my-homework',memberApi='/api/v1/me/schools';
const linkedApi='/api/v1/schools/'+uid+'/my-children';
const sampleRow=(n:number)=>({id:assignmentId(n),title:'Synthetic assignment '+n,instructions:'Private authorized instruction '+n,
  classLabel:'Fictional classroom',section:'A',subjectLabel:'Math',dueOn:'2028-02-29',studentId:'Incidental learner projection'});
const missingFamily=new Error('Not found');
const signedOutFamily=new Error('Signed out');

function familyPageFixture(makeResponse:()=>Response,membership=true,
  linkedResponse:()=>Response=()=>Response.json([{studentId:assignmentId(90),displayName:'Synthetic linked learner proof'}]),
  exerciseRestore=false){
  const external=createRequire(import.meta.url),cache=new Map<string,Record<string,unknown>>();
  const token='synthetic-linked-family',origin='http://127.0.0.1:8080';
  const calls:{path:string;query:Record<string,string>}[]=[];
  type Handler = (event:{persisted:boolean})=>void;
  const handlers=new Set<Handler>();
  const mounts:(()=>void|(()=>void))[]=[];
  let reloads=0;
  const restoration={
    location:{reload:()=>{reloads++;}},
    addEventListener(name:string,handler:Handler){assert.equal(name,'pageshow'); handlers.add(handler);},
    removeEventListener(name:string,handler:Handler){assert.equal(name,'pageshow'); handlers.delete(handler);},
  };
  const fetchRoute:typeof fetch=async(url,options)=>{
    assert.ok(url instanceof URL);
    assert.equal(url.origin,origin);
    assert.equal(options?.method,'GET');
    assert.equal(options?.cache,'no-store');
    assert.equal(options?.body,undefined);
    assert.equal(new Headers(options?.headers).get('Authorization'),'Bearer '+token);
    calls.push({path:url.pathname,query:Object.fromEntries(url.searchParams)});
    if(url.pathname===memberApi)return Response.json(membership?[{...syntheticSchool,permissions:[]}]:[]);
    if(url.pathname===linkedApi)return linkedResponse();
    assert.equal(url.pathname,familyApi);
    return makeResponse();
  };
  function load(file:string):Record<string,unknown>{
    const previous=cache.get(file);
    if(previous)return previous;
    const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,esModuleInterop:true,ignoreDeprecations:'6.0'}});
    assert.deepEqual(diagnostics,[]);
    const module={exports:{}};
    cache.set(file,module.exports);
    const read=(name:string):unknown=>{
      if(name==='server-only'||name.endsWith('.module.css'))return {};
      if(name==='next/navigation')return {notFound:()=>{throw missingFamily;},redirect:()=>{throw signedOutFamily;}};
      if(name==='next/link')return ({children,href}:{children?:ReactNode;href:string})=>createElement('a',{href},children);
      if(exerciseRestore && name==='react' && file.endsWith('/my-report-cards/print-controls.tsx'))
        return {useEffect:(mount:()=>void|(()=>void))=>{mounts.push(mount);}};
      if(!name.startsWith('.'))return external(name);
      const path=resolve(dirname(file),name);
      if(path===resolve(familyRoot,'lib/auth'))return {sessionToken:async()=>token};
      return load([path,path+'.ts',path+'.tsx'].find(existsSync)??path);
    };
    compileFunction(outputText,['require','module','exports','fetch','process','window'],{filename:file})(
      read,module,module.exports,fetchRoute,{env:{EDUVERSE_API_ORIGIN:origin}},restoration);
    return module.exports;
  }
  const {default:page}=load(resolve(familyRoot,'app/workspace/[schoolId]/my-homework/page.tsx')) as
    typeof import('../app/workspace/[schoolId]/my-homework/page.tsx');
  return {calls,reloads:()=>reloads,mountRestoration(){
    assert.equal(mounts.length,1,'the authenticated route mounts the shared restoration control exactly once');
    const cleanup=mounts[0]!();
    return {pageShown(persisted:boolean){for(const handler of handlers)handler({persisted});},cleanup};
  },async render(after?:string|string[]){
    return renderToStaticMarkup(await page({params:Promise.resolve({schoolId:uid}),searchParams:Promise.resolve({after})}));
  }};
}

test('family homework renders only an ordered exclusive page and never treats its lookahead as a visible assignment',async()=>{
  const after=assignmentId(10),rows=Array.from({length:31},(_,index)=>sampleRow(index+11));
  const f=familyPageFixture(()=>Response.json(rows));
  const html=await f.render(after);
  assert.match(html,/<h3 id="published-assignment-1" tabindex="-1">Synthetic assignment 11<[/]h3>/);
  assert.match(html,/<h3 id="published-assignment-30" tabindex="-1">Synthetic assignment 40<[/]h3>/);
  assert.doesNotMatch(html,/Synthetic assignment 41|Incidental learner projection|Reload this homework page/);
  assert.ok(html.includes('href="'+familyRoute+'?after='+rows[29]!.id+'">Next page'));
  assert.ok(html.includes('href="'+familyRoute+'">First page'));
  assert.deepEqual(f.calls,[{path:memberApi,query:{}},{path:familyApi,query:{limit:'31',after}}]);
  const empty=await familyPageFixture(()=>Response.json([])).render(after);
  assert.match(empty,/No published homework is available/);
  assert.doesNotMatch(empty,/Reload this homework page|Next page/);
});

test('family homework index links only to the verified visible page with ordinal focus targets',async()=>{
  const after=assignmentId(10),rows=Array.from({length:31},(_,index)=>sampleRow(index+11));
  const f=familyPageFixture(()=>Response.json(rows));
  const html=await f.render(after);
  const index=html.match(/<nav aria-label="Assignments on this page">([\s\S]*?)<[/]nav>/)?.[1];
  assert.ok(index);
  assert.match(index,/<summary>Find an assignment on this page<[/]summary>/);
  assert.deepEqual([...index.matchAll(/href="#published-assignment-(\d+)"/g)].map(match=>match[1]),
    Array.from({length:30},(_,i)=>String(i+1)));
  assert.deepEqual([...html.matchAll(/<h3 id="published-assignment-(\d+)" tabindex="-1">/g)].map(match=>match[1]),
    Array.from({length:30},(_,i)=>String(i+1)));
  assert.doesNotMatch(index,/Synthetic assignment 41|Private authorized instruction|Incidental learner projection/);
  for(const row of rows)assert.ok(!index.includes(row.id),'The index must not expose record identifiers');
  assert.deepEqual(f.calls,[{path:memberApi,query:{}},{path:familyApi,query:{limit:'31',after}}]);
});

test('family homework index disambiguates identical titles and disappears on single, empty or unverified pages',async()=>{
  const duplicate=familyPageFixture(()=>Response.json([
    {...sampleRow(11),title:'Repeated homework',section:'A'},
    {...sampleRow(12),title:'Repeated homework',section:'B',dueOn:'2028-03-01'},
  ]));
  const html=await duplicate.render();
  const index=html.match(/<nav aria-label="Assignments on this page">([\s\S]*?)<[/]nav>/)?.[1];
  assert.ok(index);
  assert.match(index,/href="#published-assignment-1"[^>]*>Assignment 1: Repeated homework · Fictional classroom · Section A · Math · Due 2028-02-29/);
  assert.match(index,/href="#published-assignment-2"[^>]*>Assignment 2: Repeated homework · Fictional classroom · Section B · Math · Due 2028-03-01/);
  assert.deepEqual(duplicate.calls,[{path:memberApi,query:{}},{path:familyApi,query:{limit:'31'}}]);
  for(const response of [()=>Response.json([sampleRow(11)]),()=>Response.json([]),()=>Response.json({private:'Raw error'},{status:503})]){
    const result=await familyPageFixture(response).render();
    assert.doesNotMatch(result,/Assignments on this page|Find an assignment on this page|published-assignment-/);
  }
});

test('a malformed, replayed or incomplete guardian homework page shows a same-scope retry, no assignments/next, while refusals stay denied',async()=>{
  const after=assignmentId(40);
  const rows=Array.from({length:31},(_,index)=>sampleRow(index+41));
  for(const bad of [
    ()=>Response.json(Array.from({length:31},(_,i)=>sampleRow(i+11))),
    ()=>Response.json([sampleRow(42),sampleRow(41)]),
    ()=>Response.json([...rows.slice(0,30),rows[29]]),
    ()=>Response.json([{...sampleRow(41),dueOn:'not-a-date'}]),
    ()=>Response.json(rows,{status:206}),
    ()=>new Response('Private raw error message {'),
  ]){
    const f=familyPageFixture(bad);
    const html=await f.render(after);
    assert.match(html,/role="alert">Could not verify this page of published assignments/);
    assert.ok(html.includes('href="'+familyRoute+'?after='+after+'">Reload this homework page</a>'));
    assert.doesNotMatch(html,/Synthetic assignment \d|Private authorized instruction|Private raw error|Next page|No published homework is available/);
    assert.deepEqual(f.calls,[{path:memberApi,query:{}},{path:familyApi,query:{limit:'31',after}}]);
  }
  for(const status of [401,403,404]){
    const g=familyPageFixture(()=>new Response(null,{status}));
    await assert.rejects(g.render(after),status===401?signedOutFamily:missingFamily);
    assert.equal(g.calls.length,2);
  }
  const invalid=familyPageFixture(()=>assert.fail('invalid cursor must not read homework'));
  await assert.rejects(invalid.render([after,after]),missingFamily);
  assert.deepEqual(invalid.calls,[{path:memberApi,query:{}}]);
  const foreign=familyPageFixture(()=>assert.fail('foreign tenant must not read homework'),false);
  await assert.rejects(foreign.render(after),missingFamily);
  assert.deepEqual(foreign.calls,[{path:memberApi,query:{}}]);
});


test('a verified empty homework page requires a current linked-child proof without exposing the child',async()=>{
  const after=assignmentId(40);
  const expected=[{path:memberApi,query:{}},{path:familyApi,query:{limit:'31',after}},
    {path:linkedApi,query:{limit:'1'}}];
  const healthy=familyPageFixture(()=>Response.json([]));
  const html=await healthy.render(after);
  assert.match(html,/No published homework is available/);
  assert.doesNotMatch(html,/Synthetic linked learner proof|Next page/);
  assert.deepEqual(healthy.calls,expected);

  const noLongerLinked=familyPageFixture(()=>Response.json([]),true,()=>Response.json([]));
  await assert.rejects(noLongerLinked.render(after),missingFamily);
  assert.deepEqual(noLongerLinked.calls,expected);

  for(const proof of [
    ()=>Response.json({error:'internal proof payload'},{status:503}),
    ()=>Response.json([{studentId:'bad-id',displayName:'invalid proof payload'}]),
    ()=>new Response('malformed private proof'),
    ()=>{throw new DOMException('Internal timeout','TimeoutError');},
  ]){
    const unavailable=familyPageFixture(()=>Response.json([]),true,proof);
    const result=await unavailable.render(after);
    assert.match(result,/role="alert">Could not verify this page/);
    assert.ok(result.includes('href="'+familyRoute+'?after='+after+'">Reload this homework page</a>'));
    assert.doesNotMatch(result,/No published homework is available|internal proof payload|invalid proof payload|malformed private proof|Internal timeout|Next page/);
    assert.deepEqual(unavailable.calls,expected);
  }

  for(const status of [401,403,404]){
    const refused=familyPageFixture(()=>Response.json([]),true,()=>new Response(null,{status}));
    await assert.rejects(refused.render(after),status===401?signedOutFamily:missingFamily);
    assert.deepEqual(refused.calls,expected);
  }
});


test('a 200 homework response with Content-Range is unverified and never triggers linked-child proof',async()=>{
  const after=assignmentId(40);
  for(const rows of [[],[sampleRow(41)]]){
    const f=familyPageFixture(()=>Response.json(rows,{headers:{'Content-Range':'items 0-0/2'}}),true,
      ()=>assert.fail('unverified homework must not trigger linked-child proof'));
    const html=await f.render(after);
    assert.match(html,/role="alert">Could not verify this page/);
    assert.ok(html.includes('href="'+familyRoute+'?after='+after+'">Reload this homework page</a>'));
    assert.doesNotMatch(html,/No published homework|Synthetic assignment|Private authorized instruction|Next page|First page/);
    assert.deepEqual(f.calls,[{path:memberApi,query:{}},{path:familyApi,query:{limit:'31',after}}]);
  }
});

test('a partial linked-child response cannot deny access or prove an empty homework result',async()=>{
  const after=assignmentId(40);
  for(const response of [{status:206},{status:200,headers:{'content-range':'items 0-0/2'}}]){
    for(const rows of [[],[{studentId:assignmentId(90),displayName:'Private incomplete proof'}]]){
      const f=familyPageFixture(()=>Response.json([]),true,()=>Response.json(rows,response));
      const html=await f.render(after);
      assert.match(html,/role="alert">Could not verify this page/);
      assert.ok(html.includes('href="'+familyRoute+'?after='+after+'">Reload this homework page</a>'));
      assert.doesNotMatch(html,/No published homework|Private incomplete proof|Next page|First page/);
      assert.deepEqual(f.calls,[{path:memberApi,query:{}},{path:familyApi,query:{limit:'31',after}},
        {path:linkedApi,query:{limit:'1'}}]);
    }
  }
});

test('restoring the exact linked homework page requests a fresh authorized page instead of keeping the former class',async()=>{
  const after=assignmentId(40);
  let current: 'formerly-linked-class'|'remaining-linked-class'|'unlinked'='formerly-linked-class';
  const f=familyPageFixture(()=>Response.json(current==='unlinked'?[]:
    [sampleRow(current==='formerly-linked-class'?41:42)]),true,
    ()=>Response.json(current==='unlinked'?[]:[{studentId:assignmentId(90),displayName:'Private synthetic proof'}]),true);
  const original=await f.render(after);
  assert.match(original,/Synthetic assignment 41/);
  assert.doesNotMatch(original,/Synthetic assignment 42|Private synthetic proof/);
  const check=f.mountRestoration();
  const page=[{path:memberApi,query:{}},{path:familyApi,query:{limit:'31',after}}];
  assert.deepEqual(f.calls,page);
  check.pageShown(false);
  assert.equal(f.reloads(),0);

  current='remaining-linked-class';
  check.pageShown(true);
  assert.equal(f.reloads(),1);
  // Simulate the requested browser reload through the same authenticated page.
  // This checks the control and fresh server reads, not native restored pixels.
  const updated=await f.render(after);
  assert.match(updated,/Synthetic assignment 42/);
  assert.doesNotMatch(updated,/Synthetic assignment 41|Private authorized instruction 41|Private synthetic proof/);
  assert.deepEqual(f.calls,[...page,...page]);

  current='unlinked';
  await assert.rejects(f.render(after),missingFamily);
  assert.deepEqual(f.calls,[...page,...page,...page,{path:linkedApi,query:{limit:'1'}}]);
  assert.equal(f.reloads(),1,'SSR, authorization denial and normal navigation never schedule another load');
  assert.equal(typeof check.cleanup,'function');
  check.cleanup?.();
  check.pageShown(true);
  assert.equal(f.reloads(),1,'unmounted control is detached');
});

test('a primary guardian homework outage can be retried in the same authorized page without showing assignments',async()=>{
  const after=assignmentId(40);
  const exactReads=[{path:memberApi,query:{}},{path:familyApi,query:{limit:'31',after}}];
  for(const failure of [502,503,504,new DOMException('Private primary service deadline','TimeoutError')]){
    const f=familyPageFixture(()=>{
      if(failure instanceof DOMException)throw failure;
      return Response.json({error:'Private primary payload'},{status:failure});
    },true,()=>assert.fail('unexpected linked-child request for unverified homework'));
    const html=await f.render(after);
    assert.match(html,/role="alert">Could not verify this page of published assignments/);
    assert.doesNotMatch(html,/Synthetic assignment|No published homework|Private primary|Next page|First page/);
    const href=html.match(/href="([^"]+)">Reload this homework page<[/]a>/)?.[1];
    assert.equal(href,familyRoute+'?after='+after);
    assert.deepEqual(f.calls,exactReads);

    const retryAfter=new URL(href!,'https://fixture.example.test').searchParams.get('after')!;
    const restored=familyPageFixture(()=>Response.json([sampleRow(41)]));
    const verified=await restored.render(retryAfter);
    assert.match(verified,/Synthetic assignment 41/);
    assert.doesNotMatch(verified,/Reload this homework page|Incidental learner projection/);
    assert.deepEqual(restored.calls,exactReads);

    const revoked=familyPageFixture(()=>Response.json([]),true,()=>Response.json([]));
    await assert.rejects(revoked.render(retryAfter),missingFamily);
    assert.deepEqual(revoked.calls,[...exactReads,{path:linkedApi,query:{limit:'1'}}]);
  }
  const aborted=new DOMException('Private abort','AbortError');
  await assert.rejects(familyPageFixture(()=>{throw aborted;}).render(after),aborted);
  await assert.rejects(familyPageFixture(()=>new Response(null,{status:429})).render(after),{status:429});
});
