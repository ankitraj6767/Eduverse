import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {test} from 'node:test';
import {compileFunction} from 'node:vm';
import {createHash} from 'node:crypto';
import {EncryptJWT} from 'jose';
import {renderToStaticMarkup} from 'react-dom/server';
import ts from 'typescript';
import * as draft from '../lib/report-card-draft-contracts.ts';
import * as review from '../lib/report-card-review-contracts.ts';
import * as sourceContracts from '../lib/report-card-source-review-contracts.ts';
import * as sourceTicket from '../lib/report-card-source-review-ticket.ts';

const id=(n:number)=>'38b8fa87-1139-4cae-86a1-'+String(n).padStart(12,'0');
const scope={schoolId:id(1),yearId:id(2),termId:id(3),studentId:id(4)};
const actor='synthetic-publisher',key=new Uint8Array(32).fill(55),origin='https://synthetic.example';
const route='../app/workspace/[schoolId]/report-cards/[yearId]/[termId]/[studentId]/review/';
const apiPath='/api/v1/schools/'+scope.schoolId+'/academic-years/'+scope.yearId+'/terms/'+scope.termId+'/students/'+scope.studentId+'/report-card/review';
const reviewPath=review.reportCardReviewUrl(scope),external=createRequire(import.meta.url);
const snapshot=review.reviewedReportSchema.parse({current:{id:id(5),templateId:id(6),version:2,cardRevision:2,
  content:{studentName:'Synthetic hidden learner',classLabel:'Synthetic class',section:'A',termLabel:'Term one',templateLabel:'Synthetic report',
    sections:[{kind:'TEACHER_REMARKS',heading:'Teacher remarks'}],exams:[],attendance:[],teacherRemarks:'Synthetic private remark',principalRemarks:null}},
  review:{reviewRevision:4,approvedVersion:2,releasedVersion:1}});
const recorded={...snapshot,review:{reviewRevision:5,approvedVersion:2,releasedVersion:2}};
const noStore={'Cache-Control':'no-store'};
const deny=new Error('Synthetic role or scope denial');
class ApiError extends Error{
  readonly status:number;
  constructor(status:number){super('Synthetic API refusal');this.status=status;}
}
function load<T>(path:string,read:(name:string)=>unknown):T{
  const loc=new URL(path,import.meta.url);
  const {outputText,diagnostics}=ts.transpileModule(readFileSync(loc,'utf8'),{
    fileName:loc.pathname,reportDiagnostics:true,
    compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,esModuleInterop:true,ignoreDeprecations:'6.0'},
  });
  assert.deepEqual(diagnostics,[]);
  const exports={};
  compileFunction(outputText,['require','exports'],{filename:loc.pathname})(read,exports);
  return exports as T;
}
function fixture({grants=[review.REPORT_CARD_PUBLISH],current=actor,activeSchool=scope.schoolId,prior=snapshot,
  put=()=>{throw new ApiError(503);}}:{
  grants?:string[];current?:string;activeSchool?:string;prior?:review.ReviewedReport;put?:()=>Response;
}={}){
  let fresh=()=>Response.json(recorded,{headers:noStore});
  let performing=false;
  const calls:string[]=[],revalidated:string[]=[];
  const api={ApiError,memberships:async(token:string)=>{
    assert.equal(token,current);return [{id:activeSchool,permissions:grants}];
  },async response(path:string,token:string,input?:unknown,method?:string){
    assert.equal(path,apiPath);
    assert.equal(token,current);
    calls.push(method??'GET');
    if(!method){assert.equal(input,undefined);return performing?Response.json(prior,{headers:noStore}):fresh();}
    assert.equal(method,'PUT');
    return put();
  }};
  const shared=(name:string):unknown=>{
    if(name==='server-only')return {};
    if(name.endsWith('/api')||name==='./api')return api;
    if(name.endsWith('/report-card-draft-contracts')||name==='./report-card-draft-contracts')return draft;
    if(name.endsWith('/report-card-review-contracts')||name==='./report-card-review-contracts')return review;
    if(name.endsWith('/report-card-source-review-contracts'))return sourceContracts;
    if(name.endsWith('/report-card-source-review-ticket'))return sourceTicket;
    if(name.endsWith('/auth'))return {key:()=>key,appOrigin:()=>origin,sessionToken:async()=>current};
    if(name==='next/navigation')return {notFound:()=>{throw deny;}};
    if(name==='next/cache')return {revalidatePath:(path:string)=>{revalidated.push(path);}};
    if(name==='next/headers')return {headers:async()=>new Headers({origin})};
    if(name.endsWith('/academic-view'))return {signedSchool:async()=>({school:{id:activeSchool,displayName:'Synthetic school',permissions:grants},token:current}),
      academicView:(reply:Promise<unknown>)=>reply};
    if(name.endsWith('/homework/frame'))return {HomeworkFrame:({children}:{children:unknown})=>children};
    if(name.endsWith('/my-report-cards/print-controls'))return {RevalidatePrivatePage:()=>null};
    return external(name);
  };
  const helper=load<typeof import('../lib/report-card-release-check.ts')>('../lib/report-card-release-check.ts',shared);
  const reviewApi=load<typeof import('../lib/report-card-review-api.ts')>('../lib/report-card-review-api.ts',shared);
  const action=load<typeof import('../app/workspace/[schoolId]/report-cards/[yearId]/[termId]/[studentId]/review/actions.ts')>(
    route+'actions.ts',name=>name.endsWith('/report-card-release-check')?helper:name.endsWith('/report-card-review-api')?reviewApi:shared(name));
  const page=load<typeof import('../app/workspace/[schoolId]/report-cards/[yearId]/[termId]/[studentId]/review/release-check/page')>(
    route+'release-check/page.tsx',name=>name.endsWith('/report-card-release-check')?helper:shared(name));
  return {calls,revalidated,helper,setRead:(reply:()=>Response)=>{fresh=reply;},
    async change(operation:review.ReportReviewAction='RELEASE',revision=4,version=operation==='WITHDRAW'?1:2){
      const form=new FormData();form.set('reviewAction',operation);form.set('version',String(version));
      form.set('expectedReviewRevision',String(revision));form.set('confirm','on');
      performing=true;
      try{return await action.saveReportReview(scope,form);}
      finally{performing=false;}
    },
    async show(selection:string,params=scope){
      return renderToStaticMarkup(await page.default({params:Promise.resolve(params),searchParams:Promise.resolve({selection})}));
    }};
}

test('attempted uncertain RELEASE can be checked with one exact GET without resending or exposing the report',async()=>{
  const f=fixture(),state=await f.change();
  assert.equal(state.kind,'unconfirmed');
  assert.ok(state.releaseCheck);
  const url=new URL(state.releaseCheck,origin);
  assert.equal(url.pathname,reviewPath+'/release-check');
  assert.deepEqual([...url.searchParams.keys()],['selection']);
  assert.ok(!url.href.includes(snapshot.current.id));
  assert.ok(!url.href.includes(snapshot.current.templateId));
  assert.deepEqual(f.calls,['GET','PUT']);
  const selection=url.searchParams.get('selection');
  assert.ok(selection);
  const body=await f.show(selection);
  assert.match(body,/Reviewed report version 2 is currently recorded as released/);
  assert.match(body,/did not resend the change, identify who released/);
  assert.doesNotMatch(body,/Synthetic hidden learner|Synthetic private remark|<form|Check this exact release again|Review sources for released version/);
  assert.deepEqual(f.calls,['GET','PUT','GET']);
});

test('confirmed release check links the same exact version to passive source review only with both independent grants',async()=>{
  const f=fixture({grants:[review.REPORT_CARD_PUBLISH,'academics.manage']});
  const ticket=await f.helper.sealReportReleaseCheck(key,actor,scope,snapshot);
  const body=await f.show(ticket);
  assert.match(body,/Reviewed report version 2 is currently recorded as released/);
  const href=body.match(/href="([^"]+)" referrerPolicy="no-referrer">Review sources for released version 2<\/a>/i)?.[1];
  assert.ok(href,'confirmed exact release offers its already authorized source review');
  const next=new URL(href,origin);
  assert.equal(next.pathname,reviewPath+'/released-sources');
  assert.deepEqual([...next.searchParams.keys()],['review']);
  const source=next.searchParams.get('review');
  assert.ok(source);
  assert.notEqual(source,ticket);
  assert.deepEqual(await sourceTicket.openReportSourceReview(key,actor,scope,source),{...scope,version:2});
  assert.equal(await sourceTicket.openReportSourceReview(key,'another-viewer',scope,source),null);
  assert.equal(await sourceTicket.openReportSourceReview(key,actor,{...scope,studentId:id(72)},source),null);
  assert.doesNotMatch(body,/Synthetic hidden learner|Synthetic private remark|<form|compareAttendance|Check this exact release again/);
  // Rendering the new navigation does not read sources, compare attendance or resend.
  assert.deepEqual(f.calls,['GET']);
});

test('latest, withdrawn and incomplete replies cannot offer released source review from this exact check',async()=>{
  const f=fixture({grants:[review.REPORT_CARD_PUBLISH,'academics.manage']});
  const ticket=await f.helper.sealReportReleaseCheck(key,actor,scope,snapshot);
  for(const reply of [
    ()=>Response.json({...recorded,review:{reviewRevision:6,approvedVersion:2,releasedVersion:null}},{headers:noStore}),
    ()=>Response.json({...recorded,current:{...recorded.current,version:3,cardRevision:3},
      review:{reviewRevision:7,approvedVersion:3,releasedVersion:3}},{headers:noStore}),
    ()=>Response.json(recorded,{status:206,headers:noStore}),
  ]){
    f.setRead(reply);
    const body=await f.show(ticket);
    assert.match(body,/Check this exact release again/);
    assert.doesNotMatch(body,/Review sources for released version|\/released-sources\?|Synthetic hidden learner|Synthetic private remark|<form/);
  }
  assert.deepEqual(f.calls,['GET','GET','GET']);
});

const firstApproved:review.ReviewedReport={
  ...snapshot,current:{...snapshot.current,version:1,cardRevision:1},
  review:{reviewRevision:1,approvedVersion:1,releasedVersion:null},
};
const firstReleased:review.ReviewedReport={
  ...firstApproved,review:{reviewRevision:2,approvedVersion:1,releasedVersion:1},
};
for(const [name,cacheControl] of [
  ['absent',undefined],['cacheable','private, max-age=30'],['quoted','private="example, no-store, other", max-age=30'],
  ['public','public, no-store'],['positive-age','no-store, max-age=600'],['shared-age','no-store, s-maxage=600'],
  ['duplicate','no-store, NO-STORE'],['extension','no-store, example'],['empty-directive','no-store,'],
] as const){
  test('first manual release with '+name+' receipt cache control is unconfirmed until an exact read',async()=>{
    const f=fixture({prior:firstApproved,put:()=>Response.json(firstReleased,{
      headers:cacheControl===undefined?undefined:{'Cache-Control':cacheControl},
    })});
    const result=await f.change('RELEASE',1,1);
    assert.equal(result.kind,'unconfirmed');
    assert.doesNotMatch(result.message??'',/released for verified/);
    assert.ok(result.releaseCheck);
    const selection=new URL(result.releaseCheck,origin).searchParams.get('selection');
    assert.ok(selection);
    assert.deepEqual(f.calls,['GET','PUT']);
    assert.deepEqual(f.revalidated,[]);

    f.setRead(()=>Response.json(firstApproved,{headers:noStore}));
    const stillApproved=await f.show(selection);
    assert.match(stillApproved,/current review does not confirm this exact release/);
    assert.doesNotMatch(stillApproved,/currently recorded as released|<form/);

    f.setRead(()=>Response.json(firstReleased,{headers:noStore}));
    const released=await f.show(selection);
    assert.match(released,/Reviewed report version 1 is currently recorded as released/);
    assert.match(released,/did not resend the change, identify who released/);
    assert.doesNotMatch(released,/Synthetic hidden learner|Synthetic private remark|<form/);
    assert.deepEqual(f.calls,['GET','PUT','GET','GET']);
    assert.deepEqual(f.revalidated,[]);
  });
}
test('first manual release confirms one complete native no-store receipt without another write or check',async()=>{
  const f=fixture({prior:firstApproved,put:()=>Response.json(firstReleased,{headers:noStore})});
  const result=await f.change('RELEASE',1,1);
  assert.equal(result.kind,'success');
  assert.match(result.message??'',/Version 1 released for verified students and linked guardians/);
  assert.equal(result.releaseCheck,undefined);
  assert.deepEqual(f.calls,['GET','PUT']);
  assert.deepEqual(f.revalidated,[reviewPath]);
});

test('later revisions, approved-only reports and incomplete or cached replies do not verify this release',async()=>{
  const f=fixture(),ticket=await f.helper.sealReportReleaseCheck(key,actor,scope,snapshot);
  for(const reply of [
    ()=>Response.json({...recorded,review:{...recorded.review,reviewRevision:6}},{headers:noStore}),
    ()=>Response.json({...recorded,review:{...recorded.review,releasedVersion:1}},{headers:noStore}),
    ()=>Response.json({...recorded,current:{...recorded.current,id:id(20)}},{headers:noStore}),
    ()=>Response.json({...recorded,current:{...recorded.current,templateId:id(21)}},{headers:noStore}),
    ()=>Response.json({...recorded,current:{...recorded.current,version:3,cardRevision:3}},{headers:noStore}),
    ()=>Response.json(recorded),
    ...['public, no-store','no-store, max-age=600','no-store, s-maxage=600','no-store, NO-STORE','no-store, example','no-store,']
      .map(policy=>()=>Response.json(recorded,{headers:{'Cache-Control':policy}})),
    ()=>Response.json(recorded,{status:206,headers:noStore}),
    ()=>Response.json(recorded,{headers:{...noStore,'Content-Range':'bytes 0-100/300'}}),
    ()=>new Response(JSON.stringify(recorded),{headers:{...noStore,'Content-Type':'text/plain'}}),
    ()=>new Response('{',{headers:{...noStore,'Content-Type':'application/json'}}),
  ]){
    f.calls.length=0;
    f.setRead(reply);
    const body=await f.show(ticket);
    assert.match(body,/could not be checked|does not confirm/);
    assert.match(body,/Check this exact release again/);
    assert.doesNotMatch(body,/currently recorded as released|Synthetic hidden learner|Synthetic private remark|<form/);
    assert.deepEqual(f.calls,['GET']);
  }
});

test('manual exact release readback rejects a different immutable exam snapshot even when the release pointers match',async()=>{
  const exam={examId:id(71),markVersion:1,examTitle:'Synthetic immutable exam',subjectLabel:'Mathematics',
    status:'SCORED',points:82.5,maximumPoints:100};
  const before=review.reviewedReportSchema.parse({...firstApproved,current:{...firstApproved.current,
    content:{...firstApproved.current.content,sections:[{kind:'EXAM_RESULTS',heading:'Captured exam results'}],
      exams:[exam],teacherRemarks:null}}});
  const complete={...before,review:firstReleased.review};
  const f=fixture({prior:before});
  const action=await f.change('RELEASE',1,1);
  assert.equal(action.kind,'unconfirmed');
  assert.ok(action.releaseCheck);
  const ticket=new URL(action.releaseCheck,origin).searchParams.get('selection');
  assert.ok(ticket);
  for(const altered of [{...exam,points:73},{...exam,markVersion:2}]){
    f.setRead(()=>Response.json({...complete,current:{...complete.current,content:{
      ...complete.current.content,exams:[altered],
    }}},{headers:noStore}));
    const body=await f.show(ticket);
    assert.match(body,/current review does not confirm this exact release/);
    assert.match(body,/Check this exact release again/);
    assert.doesNotMatch(body,/currently recorded as released|Synthetic hidden learner|Synthetic immutable exam|<form/);
  }
  const reordered=Object.fromEntries(Object.entries(complete.current.content).reverse());
  f.setRead(()=>Response.json({...complete,current:{...complete.current,content:reordered}},{headers:noStore}));
  const repaired=await f.show(ticket);
  assert.match(repaired,/Reviewed report version 1 is currently recorded as released/);
  assert.doesNotMatch(repaired,/Check this exact release again|Synthetic immutable exam|<form/);
  assert.deepEqual(f.calls,['GET','PUT','GET','GET','GET']);
  assert.deepEqual(f.revalidated,[]);
});

test('quoted cache field values cannot certify a fresh release, and the same exact check can recover',async()=>{
  const f=fixture(),ticket=await f.helper.sealReportReleaseCheck(key,actor,scope,snapshot);
  f.setRead(()=>Response.json(recorded,{headers:{'Cache-Control':'private="example, no-store, other", max-age=30'}}));
  const ambiguous=await f.show(ticket);
  assert.match(ambiguous,/The exact report release could not be checked right now/);
  assert.match(ambiguous,/Check this exact release again/);
  assert.doesNotMatch(ambiguous,/currently recorded as released|Synthetic hidden learner|Synthetic private remark|<form/);
  const href=ambiguous.match(/href="([^"]+)">Check this exact release again<\/a>/)?.[1];
  assert.equal(href,reviewPath+'/release-check?selection='+ticket);
  assert.deepEqual(f.calls,['GET']);

  f.setRead(()=>Response.json(recorded,{headers:{'Cache-Control':'private, no-store'}}));
  const exact=await f.show(new URL(href!,origin).searchParams.get('selection')!);
  assert.match(exact,/Reviewed report version 2 is currently recorded as released/);
  assert.doesNotMatch(exact,/Check this exact release again|Synthetic hidden learner|Synthetic private remark|<form/);
  assert.deepEqual(f.calls,['GET','GET']);
});

test('other bearers, altered scope and revoked release permission deny before the native point',async()=>{
  const f=fixture(),ticket=await f.helper.sealReportReleaseCheck(key,actor,scope,snapshot);
  const parts=ticket.split('.');
  parts[3]=(parts[3].startsWith('A')?'B':'A')+parts[3].slice(1);
  const bad=parts.join('.');
  const expiredAt=Math.floor(Date.now()/1000)-1;
  const originalProof=await f.helper.openReportReleaseCheck(key,actor,scope,ticket);
  assert.ok(originalProof);
  const expired=await new EncryptJWT({viewer:createHash('sha256').update(actor).digest('hex'),check:originalProof})
    .setProtectedHeader({alg:'dir',enc:'A256GCM'}).setIssuer('eduverse-web').setAudience('eduverse-report-card-release-check-v1')
    .setIssuedAt(expiredAt-300).setExpirationTime(expiredAt).encrypt(key);
  for(const [target,value,params] of [
    [fixture({current:'different-session'}),ticket,scope],
    [fixture({grants:[draft.REPORT_CARD_DRAFT]}),ticket,scope],
    [fixture({activeSchool:id(8)}),ticket,{...scope,schoolId:id(8)}],
    [f,ticket,{...scope,yearId:id(9)}],[f,ticket,{...scope,termId:id(9)}],[f,ticket,{...scope,studentId:id(9)}],
    [f,bad,scope],[f,expired,scope],
  ] as const){
    await assert.rejects(target.show(value,params),(error:unknown)=>error===deny);
    assert.deepEqual(target.calls,[]);
  }
  for(const status of [401,403,404,429]){
    f.calls.length=0;
    f.setRead(()=>{throw new ApiError(status);});
    await assert.rejects(f.show(ticket),(error:unknown)=>error instanceof ApiError&&error.status===status);
    assert.deepEqual(f.calls,['GET']);
  }
});

test('approval, withdrawal, stale review and definite write denials never provide a release check',async()=>{
  const approve=fixture({grants:[draft.REPORT_CARD_APPROVE],prior:{...snapshot,review:{...snapshot.review,approvedVersion:1}}});
  assert.equal((await approve.change('APPROVE')).releaseCheck,undefined);
  const withdraw=fixture();
  assert.equal((await withdraw.change('WITHDRAW')).releaseCheck,undefined);
  assert.deepEqual(withdraw.calls,['GET','PUT']);
  for(const status of [400,401,403,404,409,429]){
    const denied=fixture({put:()=>{throw new ApiError(status);}});
    assert.equal((await denied.change()).releaseCheck,undefined);
  }
  const stale=fixture();
  assert.equal((await stale.change('RELEASE',3)).kind,'conflict');
  assert.deepEqual(stale.calls,['GET']);
});
