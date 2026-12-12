import assert from 'node:assert/strict';
import { existsSync, readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { dirname, resolve } from 'node:path';
import { test } from 'node:test';
import { fileURLToPath } from 'node:url';
import { compileFunction } from 'node:vm';
import { createElement, type ReactNode } from 'react';
import { renderToStaticMarkup } from 'react-dom/server';
import ts from 'typescript';

const web=fileURLToPath(new URL('../',import.meta.url)),external=createRequire(import.meta.url);
const id=(n:number)=>'e823f231-659d-4008-a014-'+String(n).padStart(12,'0');
const schoolId=id(1),year=id(2),cls=id(3),origin='http://127.0.0.1:8080',token='synthetic-assigned-teacher';
const school='/api/v1/schools/'+schoolId,classes=school+'/my-classes',member='/api/v1/me/schools';
const classApi=school+'/academic-years/'+year+'/classes/'+cls,work=classApi+'/homework';
const listing='/workspace/'+schoolId+'/homework';
const assignments=Array.from({length:31},(_,i)=>({id:id(i+100),title:'Synthetic assignment '+(i+1),termId:id(6),subjectId:id(7),
  subjectLabel:'Maths',instructions:'Synthetic instructions',dueOn:'2026-12-01',published:true,revision:1}));
const target=assignments[30]!,homeworkAfter=assignments[29]!.id;
const submits=work+'/'+target.id+'/submissions',reviewPath=listing+'/'+target.id+'/submissions';
const students=Array.from({length:21},(_,i)=>({studentId:id(i+200),studentName:'Synthetic learner '+(i+1),
  answer:'Synthetic answer '+(i+1),revision:2,submittedAt:'2026-11-28T07:30:00Z'}));
const selected=students[20]!,after=students[19]!.studentId;
const selectedRead=submits+'/'+selected.studentId+'/feedback';
const denied=new Error('Synthetic not found');
type Query=Record<string,string|string[]>;

function fixture(canReview=true, published?: { advanceOnFeedback: boolean }, rosterReply?: (rows: typeof students) => typeof students | Response){
  let assigned=true, submissionAdvanced=false;
  let feedbackReply:(()=>Response)|undefined;
  const calls:{path:string;query:Record<string,string>}[]=[];
  const modules=new Map<string,Record<string,unknown>>();
  const fetchFixture:typeof fetch=async(url,options)=>{
    assert.ok(url instanceof URL);
    assert.equal(url.origin,origin);
    assert.equal(options?.method,'GET');
    assert.equal(options?.cache,'no-store');
    assert.equal(options?.body,undefined);
    assert.equal(new Headers(options?.headers).get('Authorization'),'Bearer '+token);
    const path=url.pathname, query=Object.fromEntries(url.searchParams);
    calls.push({path,query});
    if(path===member)return Response.json([{id:schoolId,slug:'synthetic-school',displayName:'Synthetic school',
      permissions:['academics.assignments.read',...(canReview?['academics.submissions.read']:[])]}]);
    if(path===classes)return Response.json(assigned?[{yearId:year,classId:cls,label:'Fifth grade',section:'A',yearLabel:'Academic year',startsOn:'2026-01-01',endsOn:'2026-12-31',
      attendanceAvailable:false,canMarkAttendance:false}]:[]);
    if(path===classApi+'/homework-options')return Response.json({terms:[],subjects:[],canManage:false});
    if(path===work){
      assert.equal(query.limit,'31');
      return Response.json(assignments.filter(row=>row.id>(query.after??'')));
    }
    if(path===submits){
      assert.equal(query.limit,'21');
      if(!assigned)return new Response(null,{status:403});
      const rows=students.filter(row=>row.studentId>(query.after??'')).map(row=>
        submissionAdvanced&&row.studentId===selected.studentId?{...row,revision:3,answer:'Fictional updated answer'}:row);
      const page = rosterReply?.(rows) ?? rows;
      return page instanceof Response ? page : Response.json(page);
    }
    assert.equal(path,selectedRead);
    if(feedbackReply)return feedbackReply();
    if(published){
      // The exact staff feedback GET can still succeed for the saved revision after a learner submits a later revision.
      if(published.advanceOnFeedback)submissionAdvanced=true;
      return Response.json({submissionRevision:2,score:2,maxScore:5,comment:'Fictional released comment',
        revision:3,published:true,gradedAt:'2026-11-28T07:30:00Z'});
    }
    return Response.json({submissionRevision:3,score:2,maxScore:5,comment:'Future grade canary',
      revision:3,published:false,gradedAt:'2026-11-28T07:30:00Z'});
  };
  function load(file:string):Record<string,unknown>{
    const cached=modules.get(file);
    if(cached)return cached;
    const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,esModuleInterop:true,
        ignoreDeprecations:'6.0'}});
    assert.deepEqual(diagnostics,[]);
    const module={exports:{}};
    modules.set(file,module.exports);
    const from=(name:string):unknown=>{
      if(name==='server-only')return {};
      if(name==='next/navigation')return {notFound:()=>{throw denied;},redirect:()=>{throw denied;}};
      if(name==='next/link')return ({children,href,...props}:{children?:ReactNode;href:string;prefetch?:boolean;className?:string})=>{
        const {'prefetch':_prefetch,...anchor}=props;
        return createElement('a',{...anchor,href},children);
      };
      if(name.endsWith('.module.css'))return {};
      if(!name.startsWith('.'))return external(name);
      const path=resolve(dirname(file),name);
      if(path===resolve(web,'lib/auth'))return {sessionToken:async()=>token};
      if(path.endsWith('/homework/forms'))return {
        DraftForm:()=>assert.fail('Read-only teacher must not open draft editor'),
        PublicationForm:()=>assert.fail('Read-only teacher must not open publication edit'),
      };
      if(path.endsWith('/submissions/editor'))return {ReviewEditor:()=>assert.fail('Read-only teacher must not grade')};
      return load([path,path+'.ts',path+'.tsx'].find(existsSync)??path);
    };
    compileFunction(outputText,['require','module','exports','fetch','process'],{filename:file})(
      from,module,module.exports,fetchFixture,{env:{EDUVERSE_API_ORIGIN:origin}});
    return module.exports;
  }
  const forPath=(path:string,query:Query)=> {
    assert.ok([listing,reviewPath].includes(path));
    const route=load(resolve(web,'app/workspace/[schoolId]/homework',
      path===listing?'page.tsx':'[homeworkId]/submissions/page.tsx')) as {
        default:(request:{params:Promise<{schoolId:string;homeworkId:string}>;searchParams:Promise<Query>})=>Promise<ReactNode>;
      };
    return route.default({params:Promise.resolve({schoolId,homeworkId:target.id}),searchParams:Promise.resolve(query)})
      .then(renderToStaticMarkup);
  };
  return {calls,forPath,unassign:()=>{assigned=false;},setFeedback:(next?:()=>Response)=>{feedbackReply=next;}};
}

function link(html:string,label:string){
  const tag=Array.from(html.matchAll(/<a ([^>]*)>([^<]*)/g)).find(([,attributes,text])=>text.trim()===label||
    attributes.includes('aria-label="'+label+'"'));
  assert.ok(tag,'Missing link '+label);
  const href=tag[1]!.match(/href="([^"]+)"/)?.[1];
  assert.ok(href);
  const url=new URL(href.replaceAll('&amp;','&'),origin);
  assert.equal(url.origin,origin);
  return {path:url.pathname,query:Object.fromEntries(url.searchParams)};
}

test('later exact assignment review and learner reload return to the originating assignment page',async()=>{
  const f=fixture(),base={year,class:cls};
  const first=await f.forPath(listing,base);
  assert.doesNotMatch(first,/Synthetic assignment 31/);
  const more=link(first,'Next page');
  assert.deepEqual(more,{path:listing,query:{...base,after:homeworkAfter}});
  const second=await f.forPath(more.path,more.query);
  const open=link(second,'Review submissions for '+target.title);
  assert.deepEqual(open,{path:reviewPath,query:{...base,homeworkAfter}});
  const reviewFirst=await f.forPath(open.path,open.query);
  const moreLearners=link(reviewFirst,'Next page');
  assert.deepEqual(moreLearners,{path:reviewPath,query:{...base,after,homeworkAfter}});
  const reviewLater=await f.forPath(moreLearners.path,moreLearners.query);
  assert.deepEqual(link(reviewLater,'First page'),open);
  const learner=link(reviewLater,'Review submission for '+selected.studentName);
  assert.deepEqual(learner,{path:reviewPath,query:{...base,after,student:selected.studentId,homeworkAfter}});
  const mismatch=await f.forPath(learner.path,learner.query);
  assert.match(mismatch,/Submission review needs a reload/);
  assert.doesNotMatch(mismatch,/Synthetic answer 21|Future grade canary/);
  assert.deepEqual(link(mismatch,'Reload this submission'),learner);
  const back=link(mismatch,'Back to class homework');
  assert.deepEqual(back,more);
  assert.match(await f.forPath(back.path,back.query),/Synthetic assignment 31/);
  assert.deepEqual(f.calls.filter(({path})=>[work,submits,selectedRead].includes(path)),[
    {path:work,query:{limit:'31'}},{path:work,query:{limit:'31',after:homeworkAfter}},
    {path:submits,query:{limit:'21'}},{path:submits,query:{limit:'21',after}},{path:submits,query:{limit:'21',after}},
    {path:selectedRead,query:{}},{path:work,query:{limit:'31',after:homeworkAfter}},
  ]);
});

test('a temporary exact homework feedback failure offers only a fresh same-submission review',async()=>{
  const query={year,class:cls,after,student:selected.studentId,homeworkAfter};
  const proof=[{path:member,query:{}},{path:submits,query:{limit:'21',after}}];
  const read=[...proof,{path:selectedRead,query:{}}];
  for(const reply of [
    ...[503,502,504].map(status=>()=>new Response(null,{status})),
    ()=>{throw new DOMException('Synthetic feedback timeout','TimeoutError');},
  ]){
    const f=fixture(true,{advanceOnFeedback:false});
    f.setFeedback(reply);
    const pending=await f.forPath(reviewPath,query);
    assert.match(pending,/Saved feedback could not be verified/);
    assert.doesNotMatch(pending,/Synthetic answer 21|Fictional released comment|No feedback saved|id="student-answer"|You have read-only review access/);
    const retry=link(pending,'Reload this submission');
    assert.deepEqual(retry,{path:reviewPath,query});
    assert.deepEqual(link(pending,'Back to class homework'),{path:listing,query:{year,class:cls,after:homeworkAfter}});
    assert.deepEqual(f.calls.splice(0),read);

    f.setFeedback();
    const current=await f.forPath(retry.path,retry.query);
    assert.match(current,/Synthetic answer 21.*Fictional released comment.*You have read-only review access/s);
    assert.doesNotMatch(current,/Reload this submission/);
    assert.deepEqual(f.calls.splice(0),read);

    f.unassign();
    await assert.rejects(f.forPath(retry.path,retry.query),denied);
    assert.deepEqual(f.calls,proof);
  }
  for(const status of [401,403]){
    const f=fixture();
    f.setFeedback(()=>new Response(null,{status}));
    await assert.rejects(f.forPath(reviewPath,query),denied);
    assert.deepEqual(f.calls,read);
  }
});

test('a homework return hint cannot authorize review or become a submission cursor',async()=>{
  const base={year,class:cls};
  const hidden=fixture(false);
  await assert.rejects(hidden.forPath(reviewPath,{...base,homeworkAfter}),denied);
  assert.deepEqual(hidden.calls,[{path:member,query:{}}]);
  const stale=fixture();
  stale.unassign();
  await assert.rejects(stale.forPath(reviewPath,{...base,homeworkAfter}),denied);
  assert.deepEqual(stale.calls,[{path:member,query:{}},{path:submits,query:{limit:'21'}}]);
  for(const bad of ['https://untrusted.test/',[homeworkAfter,homeworkAfter]]){
    const malformed=fixture();
    await assert.rejects(malformed.forPath(reviewPath,{...base,homeworkAfter:bad}),denied);
    assert.deepEqual(malformed.calls,[{path:member,query:{}}]);
  }
  const direct=fixture();
  const ordinary=await direct.forPath(reviewPath,base);
  assert.deepEqual(link(ordinary,'Back to class homework'),{path:listing,query:base});
  assert.deepEqual(direct.calls,[{path:member,query:{}},{path:submits,query:{limit:'21'}}]);
});


test('staff release text names the observed answer version without promising current student visibility',async()=>{
  const query={year,class:cls,after,student:selected.studentId,homeworkAfter};
  const expected=[{path:member,query:{}},{path:submits,query:{limit:'21',after}},{path:selectedRead,query:{}}];
  for(const advanceOnFeedback of [true,false]){
    const f=fixture(true,{advanceOnFeedback});
    const html=await f.forPath(reviewPath,query);
    assert.match(html,/Released for answer version 2\./);
    assert.doesNotMatch(html,/Released to this student/);
    assert.match(html,/Fictional released comment/);
    assert.match(html,/You have read-only review access/);
    assert.deepEqual(f.calls,expected);
    if(advanceOnFeedback){
      const current=await f.forPath(reviewPath,query);
      assert.match(current,/Fictional updated answer/);
      assert.match(current,/This feedback refers to an older answer version/);
      assert.doesNotMatch(current,/Released for answer version 2\./);
      assert.deepEqual(f.calls,[...expected,...expected]);
    }
  }
});

test('a non-advancing teacher submission page cannot open an answer or fetch feedback before an exact reload',async context=>{
  const query={year,class:cls,after,student:selected.studentId,homeworkAfter};
  const filled=Array.from({length:20},(_,i)=>({...selected,studentId:id(i+220)}));
  for(const [label,badRows] of [
    ['exclusive cursor repeated',[students[19]!,selected]],
    ['duplicate learner with another revision',[selected,{...selected,studentId:selected.studentId.toUpperCase(),revision:3}]],
    ['descending page',[{...selected,studentId:id(221)},selected]],
    ['duplicate lookahead',[...filled,filled[19]!]],
  ] as const) await context.test(label,async()=>{
    let first=true;
    const f=fixture(true,{advanceOnFeedback:false},(normal)=>{
      if(!first)return normal;
      first=false;
      return [...badRows];
    });
    const initialCalls=[{path:member,query:{}},{path:submits,query:{limit:'21',after}}];
    const incomplete=await f.forPath(reviewPath,query);
    assert.match(incomplete,/Submissions could not be verified/);
    assert.doesNotMatch(incomplete,/Synthetic learner|Synthetic answer|Fictional released comment|Saved feedback|Next page|No answers are available/);
    assert.deepEqual(f.calls.splice(0),initialCalls);
    const retry=link(incomplete,'Reload this review');
    assert.deepEqual(retry,{path:reviewPath,query});
    assert.deepEqual(link(incomplete,'Back to class homework'),{path:listing,query:{year,class:cls,after:homeworkAfter}});
    const current=await f.forPath(retry.path,retry.query);
    assert.match(current,/Synthetic answer 21/);
    assert.match(current,/Fictional released comment/);
    assert.deepEqual(f.calls,[...initialCalls,{path:selectedRead,query:{}}]);
  });
});

test('an incomplete teacher submission response never opens an answer or claims the page is empty',async context=>{
  const cases: [string, ResponseInit, typeof students][] = [
    ['accepted but empty', {status:202}, []],
    ['partial with selected learner', {status:206}, [selected]],
    ['ranged 200 with selected learner', {headers:{'Content-Range':'items 0-0/8'}}, [selected]],
    ['combined media 200 with selected learner', {headers:{'Content-Type':'application/json; charset=utf-8, text/html'}}, [selected]],
  ];
  for(const [label,init,rows] of cases) await context.test(label,async()=>{
    let first=true;
    const f=fixture(true,{advanceOnFeedback:false},normal=>{
      if(!first)return normal;
      first=false;
      return Response.json(rows,init);
    });
    const query={year,class:cls,after,homeworkAfter,...(rows.length?{student:selected.studentId}:{})};
    const expected=[{path:member,query:{}},{path:submits,query:{limit:'21',after}}];
    const unavailable=await f.forPath(reviewPath,query);
    assert.match(unavailable,/Submissions could not be verified/);
    assert.doesNotMatch(unavailable,/Synthetic learner|Synthetic answer|Fictional released comment|Next page|No answers are available/);
    assert.deepEqual(f.calls.splice(0),expected);
    const retry=link(unavailable,'Reload this review');
    assert.deepEqual(retry,{path:reviewPath,query});
    const verified=await f.forPath(retry.path,retry.query);
    assert.doesNotMatch(verified,/Submissions could not be verified/);
    if(rows.length) assert.match(verified,/Synthetic answer 21/);
    assert.deepEqual(f.calls,rows.length?[...expected,{path:selectedRead,query:{}}]:expected);
  });
  const empty=fixture(true,undefined,()=>[]);
  const verifiedEmpty=await empty.forPath(reviewPath,{year,class:cls,after,homeworkAfter});
  assert.match(verifiedEmpty,/No answers are available on this page/);
  assert.doesNotMatch(verifiedEmpty,/Submissions could not be verified/);
});
