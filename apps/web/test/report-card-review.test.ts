import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { compileFunction } from 'node:vm';
import { isValidElement, type ReactElement, type ReactNode } from 'react';
import { renderToStaticMarkup } from 'react-dom/server';
import ts from 'typescript';
import * as draftContracts from '../lib/report-card-draft-contracts.ts';
import * as reviewContracts from '../lib/report-card-review-contracts.ts';
import { REPORT_CARD_APPROVE, REPORT_CARD_DRAFT } from '../lib/report-card-draft-contracts.ts';
import { availableReviewActions, REPORT_CARD_PUBLISH, reportReviewInput } from '../lib/report-card-review-contracts.ts';

const state = { reviewRevision: 4, approvedVersion: 1, releasedVersion: 1 };

test('review access and exact versions gate each action independently', () => {
  assert.deepEqual(availableReviewActions(state, 2, [REPORT_CARD_DRAFT]), []);
  assert.deepEqual(availableReviewActions(state, 2, [REPORT_CARD_APPROVE]), [{ action: 'APPROVE', version: 2 }]);
  assert.deepEqual(availableReviewActions(state, 2, [REPORT_CARD_PUBLISH]), [{ action: 'WITHDRAW', version: 1 }]);
  assert.deepEqual(availableReviewActions({ ...state, approvedVersion: 2 }, 2, [REPORT_CARD_PUBLISH]),
    [{ action: 'RELEASE', version: 2 }, { action: 'WITHDRAW', version: 1 }]);
  assert.deepEqual(availableReviewActions({ ...state, reviewRevision: Number.MAX_SAFE_INTEGER }, 2, [REPORT_CARD_APPROVE]), []);
});

test('review form parses canonical exact version and revision only', () => {
  assert.deepEqual(reportReviewInput.parse({ action: 'WITHDRAW', version: '2', expectedReviewRevision: '0' }),
    { action: 'WITHDRAW', version: 2, expectedReviewRevision: 0 });
  for (const fields of [
    { version: '0', expectedReviewRevision: '0', action: 'RELEASE' },
    { version: '1e1', expectedReviewRevision: '0', action: 'APPROVE' },
    { version: '1', expectedReviewRevision: '9007199254740991', action: 'RELEASE' },
    { version: '1', expectedReviewRevision: '0', action: 'PUBLISH' },
  ]) assert.equal(reportReviewInput.safeParse(fields).success, false);
});

const id = (n: number) => '34f5f2c8-2150-4499-ac5d-' + String(n).padStart(12, '0');
const reportScope = {schoolId:id(1),yearId:id(2),termId:id(3),studentId:id(4)};
const report = reviewContracts.reviewedReportSchema.parse({
  review: state,
  current: {id:id(5),templateId:id(6),cardRevision:2,version:2,content: {
    studentName:'Synthetic learner',classLabel:'Grade 7',section:'A',termLabel:'Term one',templateLabel:'Test template',
    sections:[{kind:'TEACHER_REMARKS',heading:'Teacher remarks'}],exams:[],attendance:[],teacherRemarks:null,principalRemarks:null,
  }},
});
const approved = {...report, review:{...state, approvedVersion:2}};
const afterApprove = {...approved, review:{...approved.review, reviewRevision:5}};
const afterRelease = {...approved, review:{...afterApprove.review, releasedVersion:2}};
const afterWithdrawal = {...approved, review:{...afterApprove.review,releasedVersion:null}};
const origin = 'https://eduverse.example';
const token = 'synthetic-report-review';
const apiPath = '/api/v1/schools/' + reportScope.schoolId + '/academic-years/' + reportScope.yearId +
  '/terms/' + reportScope.termId + '/students/' + reportScope.studentId + '/report-card/review';
const webPath = reviewContracts.reportCardReviewUrl(reportScope);
const fileRoot = '../app/workspace/[schoolId]/report-cards/[yearId]/[termId]/[studentId]/review/';
const external = createRequire(import.meta.url);
type Reply = import('../app/workspace/[schoolId]/report-cards/[yearId]/[termId]/[studentId]/review/actions.ts').ReviewSaveState;
type Reviewed = reviewContracts.ReviewedReport;
const unconfirmed: Reply = {kind:'unconfirmed',message:reviewContracts.reportReviewUnconfirmedMessage};

function load<T>(loc:string, imports:(name:string)=>unknown):T{
  const file = new URL(loc, import.meta.url);
  const {outputText, diagnostics} = ts.transpileModule(readFileSync(file,'utf8'),{
    fileName:file.pathname, reportDiagnostics:true,
    compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,esModuleInterop:true},
  });
  assert.deepEqual(diagnostics,[]);
  const exports = {} as T;
  compileFunction(outputText,['require','exports'])(imports,exports);
  return exports;
}

class FixtureApiError extends Error {
  readonly status:number;
  constructor(status:number) {super('Synthetic API refusal');this.status=status;}
}
function wire(previous:Reviewed, output:Reviewed|Error, opts:{readError?:Error; readEnvelope?:Response; writeEnvelope?:Response; latest?:Reviewed|Error; permissions?:string[]; renderState?:Reply; lostClient?:boolean; nextOutput?:Reviewed;
  respond?:(path:string,method:string,input?:reviewContracts.ReportReviewInput)=>Reviewed|Error}={}){
  const requests:unknown[][]=[], revalidations:string[]=[], clientUpdates:unknown[]=[];
  let dispatch: ((state:Reply,form:FormData)=>Promise<Reply>)|undefined;
  let clientCalls=0, reads=0, writes=0;
  let visibleReply:Reply=opts.renderState??{kind:'idle'};
  let hookIndex=0, refIndex=0, focuses=0, pending=false;
  const hookState:unknown[]=[];
  const refs:{current:unknown}[]=[], effects:(()=>void)[]=[];
  const body={}, inside={}, outside={};
  const document={body,activeElement:inside};
  const recover={focus(){focuses++;document.activeElement=recover;}};
  const domForm={ownerDocument:document,contains:(node:unknown)=>node===inside||node===recover};
  const api = {
    ApiError:FixtureApiError,
    memberships:async (active:string)=>{
      assert.equal(active,token);
      return [{id:reportScope.schoolId,permissions:opts.permissions??[REPORT_CARD_APPROVE,REPORT_CARD_PUBLISH]}];
    },
    response:async (path:string, active:string, input?:reviewContracts.ReportReviewInput, method?:string) => {
      assert.equal(active,token);
      requests.push([method??'GET', input??null]);
      if(opts.respond){
        const value=opts.respond(path,method??'GET',input);
        if(value instanceof Error)throw value;
        return Response.json(value,{headers:{'Cache-Control':'no-store'}});
      }
      assert.equal(path,apiPath);
      if(!method){
        const first = ++reads===1;
        if(first&&opts.readEnvelope)return opts.readEnvelope;
        const value = first ? opts.readError??previous : opts.latest??previous;
        if(value instanceof Error) throw value;
        return Response.json(value);
      }
      assert.equal(method,'PUT');
      if(opts.writeEnvelope)return opts.writeEnvelope;
      if(output instanceof Error) throw output;
      return Response.json(++writes>1&&opts.nextOutput?opts.nextOutput:output,{headers:{'Cache-Control':'no-store'}});
    },
  };
  const shared = (name:string):unknown => {
    if(name==='server-only') return {};
    if(name.endsWith('/report-card-draft-contracts') || name==='./report-card-draft-contracts')return draftContracts;
    if(name.endsWith('/report-card-review-contracts') || name==='./report-card-review-contracts')return reviewContracts;
    if(name.endsWith('/api') || name==='./api') return api;
    if(name==='next/cache')return {revalidatePath:(path:string)=>revalidations.push(path)};
    if(name==='next/headers')return {headers:async()=>new Headers({origin})};
    if(name.endsWith('/auth'))return {appOrigin:()=>origin,sessionToken:async()=>token};
    if(name.endsWith('.module.css'))return {};
    return external(name);
  };
  const reviewApi=load<typeof import('../lib/report-card-review-api.ts')>('../lib/report-card-review-api.ts',shared);
  const actions=load<typeof import('../app/workspace/[schoolId]/report-cards/[yearId]/[termId]/[studentId]/review/actions.ts')>(fileRoot+'actions.ts',
    name=>name.endsWith('/report-card-review-api')?reviewApi:
      name.endsWith('/report-card-release-check')?{sealReportReleaseCheck:async()=>{throw new Error('Legacy fixture uses exact reload only');}}:shared(name));
  const forms=load<typeof import('../app/workspace/[schoolId]/report-cards/[yearId]/[termId]/[studentId]/review/form.tsx')>(fileRoot+'form.tsx',name=>{
    if(name==='./actions')return opts.lostClient?{saveReportReview:async()=>{clientCalls++;throw new Error('Synthetic response lost');}}:actions;
    if(name==='react')return {useActionState:(fn:typeof dispatch)=>{dispatch=fn;return [visibleReply,()=>{},pending];},
      useEffect:(effect:()=>void)=>effects.push(effect),
      useRef:(initial:unknown)=>{
        const index=refIndex++;
        return refs[index]??(refs[index]={current:initial});
      },
      useState:(value?:unknown)=>{
        const index=hookIndex++;
        if(!(index in hookState))hookState[index]=value;
        return [hookState[index],(next:unknown)=>{hookState[index]=next;clientUpdates.push(next);}];
      },useSyncExternalStore:()=>true};
    return shared(name);
  });
  const view=(report=previous,scope=reportScope,state=opts.renderState??{kind:'idle'} as Reply,isPending=false)=>{
    hookIndex=0;refIndex=0;effects.length=0;visibleReply=state;pending=isPending;
    return forms.ReportReviewForm({scope,report,canApprove:true,canPublish:true,reloadHref:reviewContracts.reportCardReviewUrl(scope)});
  };
  return {actions,reviewApi,requests,revalidations,clientUpdates,view,clientCalls:()=>clientCalls,
    focus:{body,inside,outside,document,recover,domForm,focuses:()=>focuses,commit:(link?:ReactElement<FormElementProps>)=>{
      if(link?.props.ref)link.props.ref.current=recover;
      effects.forEach(effect=>effect());
    }},
    dispatch:(state:Reply,f:FormData)=>{
    assert.ok(dispatch);return dispatch(state,f);
  },html:()=>renderToStaticMarkup(view())};
}

function confirm(action:reviewContracts.ReportReviewAction,version:number,revision=4){
  const f=new FormData();
  f.set('reviewAction',action);f.set('version',String(version));f.set('expectedReviewRevision',String(revision));f.set('confirm','on');
  return f;
}

test('report approval and release confirm only exact returned card and review pointers',async()=>{
  for(const [action,previous,positive,negatives] of [
    ['APPROVE',report,afterApprove,[afterRelease,{...afterApprove,review:{...afterApprove.review,releasedVersion:null}}]],
    ['RELEASE',approved,afterRelease,[{...afterRelease,review:{...afterRelease.review,approvedVersion:1}},
      {...afterRelease,current:{...afterRelease.current,version:3,cardRevision:3}},
      {...afterRelease,current:{...afterRelease.current,id:id(20)}},
      {...afterRelease,current:{...afterRelease.current,templateId:id(21)}},
      {...afterRelease,review:{...afterRelease.review,reviewRevision:6}}]],
  ] as const){
    const form=confirm(action,2);
    for(const bad of negatives){
      assert.equal(reviewContracts.reviewedReportSchema.safeParse(bad).success,true);
      const f=wire(previous,bad);
      assert.deepEqual(await f.actions.saveReportReview(reportScope,form),unconfirmed);
      assert.deepEqual(f.requests,[['GET',null],['PUT',{action,version:2,expectedReviewRevision:4}]]);
      assert.deepEqual(f.revalidations,[]);
    }
    const good=wire(previous,positive);
    assert.equal((await good.actions.saveReportReview(reportScope,form)).kind,'success');
    assert.deepEqual(good.revalidations,[webPath]);
  }
});

test('withdrawal can preserve a newer private draft, but cannot change its current approval',async()=>{
  const form=confirm('WITHDRAW',1);
  const next={...afterWithdrawal,current:{...afterWithdrawal.current,version:3,cardRevision:3,templateId:id(21)}};
  const good=wire(approved,next);
  assert.equal((await good.actions.saveReportReview(reportScope,form)).kind,'success');
  assert.deepEqual(good.revalidations,[webPath]);
  const contradictory=wire(approved,{...next,review:{...next.review,approvedVersion:1}});
  assert.deepEqual(await contradictory.actions.saveReportReview(reportScope,form),unconfirmed);
  assert.deepEqual(contradictory.revalidations,[]);
});

for(const [action,version,prior,receipt] of [
  ['APPROVE',2,report,afterApprove],['RELEASE',2,approved,afterRelease],['WITHDRAW',1,approved,afterWithdrawal],
] as const){
  test('verified '+action+' retires the exact stale review revision and preserves its confirmed result',async()=>{
    const f=wire(prior,receipt,{latest:receipt});
    f.view();
    const submission=confirm(action,version);
    const result=await f.dispatch({kind:'idle'},submission);
    assert.equal(result.kind,'success');
    const stillOld=renderToStaticMarkup(f.view(prior,reportScope,result));
    assert.deepEqual(await f.dispatch(result,submission),result);
    const sibling=action==='WITHDRAW'?'RELEASE':'WITHDRAW';
    assert.deepEqual(await f.dispatch(result,confirm(sibling,sibling==='RELEASE'?2:1)),result);
    assert.match(stillOld,/The review details above have not updated/);
    assert.match(stillOld,/role="status"/);
    assert.match(stillOld,/Reload review status/);
    assert.doesNotMatch(stillOld,/name="reviewAction"|type="submit"/);
    assert.equal(f.requests.length,2);
    assert.deepEqual(f.revalidations,[webPath]);
  });
}

test('a newly verified review revision restores allowed actions, but stale queued events and cross-scope success do not carry',async()=>{
  const afterNewWithdrawal={...afterRelease,review:{...afterRelease.review,reviewRevision:6,releasedVersion:null}};
  const f=wire(approved,afterRelease,{latest:afterRelease,nextOutput:afterNewWithdrawal});
  f.view();
  const accepted=await f.dispatch({kind:'idle'},confirm('RELEASE',2));
  assert.equal(accepted.kind,'success');
  const fresh=renderToStaticMarkup(f.view(afterRelease,reportScope,accepted));
  assert.match(fresh,/Withdraw version 2/);
  assert.doesNotMatch(fresh,/Release version 2|Reload review status/);
  assert.match(fresh,/role="status"/);
  const externalUpdate=renderToStaticMarkup(f.view(afterNewWithdrawal,reportScope,accepted));
  assert.doesNotMatch(externalUpdate,/Version 2 released for verified students|The review details above have not updated/);
  const contradictory=renderToStaticMarkup(f.view({...afterRelease,review:{...afterRelease.review,releasedVersion:1}},reportScope,accepted));
  assert.doesNotMatch(contradictory,/Version 2 released for verified students/);
  for(const scope of [{...reportScope,studentId:id(70)},{...reportScope,termId:id(71)},
    {...reportScope,schoolId:id(72)},{...reportScope,yearId:id(74)}]){
    const other=renderToStaticMarkup(f.view(approved,scope,accepted));
    assert.match(other,/Release version 2/);
    assert.doesNotMatch(other,/Version 2 released for verified students|The review details above have not updated|Reload review status/);
  }
  const otherCard=renderToStaticMarkup(f.view({...approved,current:{...approved.current,id:id(73)}},reportScope,accepted));
  assert.match(otherCard,/Release version 2/);
  assert.doesNotMatch(otherCard,/Version 2 released for verified students|The review details above have not updated|Reload review status/);
  f.view(afterRelease,reportScope,accepted);
  assert.deepEqual(await f.dispatch(accepted,confirm('RELEASE',2)),accepted);
  assert.deepEqual(f.requests.map(([method])=>method),['GET','PUT']);
  const next=await f.dispatch(accepted,confirm('WITHDRAW',2,5));
  assert.equal(next.kind,'success');
  assert.match(next.message??'',/withdrawn from student and guardian access/);
  assert.deepEqual(f.requests.map(([method])=>method),['GET','PUT','GET','PUT']);
});

test('review uncertainty blocks queued duplicate requests and shows a link to reload the exact review',async()=>{
  const f=wire(approved,afterRelease,{renderState:unconfirmed});
  const html=f.html();
  assert.ok(html.includes('href="'+webPath+'">Reload review status</a>'));
  assert.match(html,/<fieldset[^>]* disabled=""/);
  assert.match(html,/role="alert"[^>]*>We could not confirm the change/);
  assert.equal(await f.dispatch(unconfirmed,confirm('RELEASE',2)),unconfirmed);
  assert.deepEqual(f.requests,[]);
  const lost=wire(approved,afterRelease,{lostClient:true});
  lost.html();
  assert.deepEqual(await lost.dispatch({kind:'idle'},confirm('RELEASE',2)),unconfirmed);
  assert.equal(await lost.dispatch(unconfirmed,confirm('RELEASE',2)),unconfirmed);
  assert.equal(lost.clientCalls(),1);
  assert.deepEqual(lost.requests,[]);
  assert.deepEqual(lost.clientUpdates,[null,null]);
});

test('report review retains a definite error before a write and source-outdated behavior after 409',async()=>{
  const form=confirm('RELEASE',2);
  const noAccess=wire(approved,afterRelease,{readError:new Error('Synthetic read failure')});
  assert.equal((await noAccess.actions.saveReportReview(reportScope,form)).kind,'error');
  assert.deepEqual(noAccess.requests,[['GET',null]]);
  const stale=wire(approved,new FixtureApiError(409));
  assert.equal((await stale.actions.saveReportReview(reportScope,form)).kind,'outdated');
  assert.deepEqual(stale.requests,[['GET',null],['PUT',{action:'RELEASE',version:2,expectedReviewRevision:4}],['GET',null]]);
  assert.deepEqual(stale.revalidations,[]);
});

type FormElementProps = {name?:string;value?:unknown;checked?:boolean;disabled?:boolean;children?:ReactNode;
  ref?:{current:unknown};onChange?:(event:{target:{checked:boolean}})=>void;
  onSubmit?:(event:{preventDefault:()=>void;currentTarget:{ownerDocument:{activeElement:unknown};contains:(node:unknown)=>boolean}})=>void};
function element(tree:ReactNode, type:string, predicate:(props:FormElementProps)=>boolean=()=>true):ReactElement<FormElementProps> {
  function search(node:ReactNode):ReactElement<FormElementProps>|undefined {
    if(Array.isArray(node))return node.map(search).find(Boolean);
    if(!isValidElement<FormElementProps>(node))return undefined;
    return node.type===type && predicate(node.props) ? node : search(node.props.children);
  }
  const found=search(tree);
  assert.ok(found, 'Missing rendered '+type);
  return found;
}

test('a server refresh cannot carry exact review confirmation onto another target',()=>{
  const next={...approved,current:{...approved.current,version:3,cardRevision:3},review:{...state,reviewRevision:5,approvedVersion:3}};
  const controls=(tree:ReactNode,version:number,revision:number,confirmed:boolean,currentTarget:ReturnType<typeof wire>['focus']['domForm'])=>{
    assert.equal(element(tree,'input',(p)=>p.name==='version').props.value,version);
    assert.equal(element(tree,'input',(p)=>p.name==='expectedReviewRevision').props.value,revision);
    assert.equal(element(tree,'input',(p)=>p.name==='confirm').props.checked,confirmed);
    assert.equal(element(tree,'button').props.disabled,!confirmed);
    let blocked=false;
    element(tree,'form').props.onSubmit?.({preventDefault:()=>{blocked=true;},currentTarget});
    assert.equal(blocked,!confirmed);
  };
  for(const [changed,scope,version,revision] of [
    [next,reportScope,3,5],
    [{...approved,review:{...approved.review,reviewRevision:5}},reportScope,2,5],
    [{...approved,current:{...approved.current,id:id(7)}},reportScope,2,4],
    [approved,{...reportScope,studentId:id(8)},2,4],
  ] as const){
    const fixture=wire(approved,afterRelease);
    element(fixture.view(),'input',(p)=>p.name==='reviewAction'&&p.value==='RELEASE').props.onChange?.({target:{checked:true}});
    element(fixture.view(),'input',(p)=>p.name==='confirm').props.onChange?.({target:{checked:true}});
    controls(fixture.view(),2,4,true,fixture.focus.domForm);
    controls(fixture.view(changed,scope),version,revision,false,fixture.focus.domForm);
    element(fixture.view(changed,scope),'input',(p)=>p.name==='confirm').props.onChange?.({target:{checked:true}});
    controls(fixture.view(changed,scope),version,revision,true,fixture.focus.domForm);
    assert.deepEqual(fixture.requests,[]);
  }
});

test('an unchanged released version preserves withdrawal confirmation across a private draft update',()=>{
  const fixture=wire(approved,afterWithdrawal);
  element(fixture.view(),'input',(p)=>p.name==='reviewAction'&&p.value==='WITHDRAW').props.onChange?.({target:{checked:true}});
  element(fixture.view(),'input',(p)=>p.name==='confirm').props.onChange?.({target:{checked:true}});
  const newer={...approved,current:{...approved.current,version:3,cardRevision:3,templateId:id(21)}};
  const tree=fixture.view(newer);
  assert.equal(element(tree,'input',(p)=>p.name==='version').props.value,1);
  assert.equal(element(tree,'input',(p)=>p.name==='confirm').props.checked,true);
  assert.equal(element(tree,'button').props.disabled,false);
  assert.deepEqual(fixture.requests,[]);
});

test('a definite 409 is not an uncertain write when the diagnostic review reread is unavailable',async()=>{
  for(const diagnosticFailure of [new Error('Synthetic diagnostic failure'),new FixtureApiError(503),new FixtureApiError(403)]){
    const f=wire(approved,new FixtureApiError(409),{latest:diagnosticFailure});
    const result=await f.actions.saveReportReview(reportScope,confirm('RELEASE',2));
    assert.equal(result.kind,'conflict');
    assert.match(result.message??'',/No change was made/);
    assert.doesNotMatch(result.message??'',/Synthetic diagnostic|School records used by this draft/);
    assert.deepEqual(f.requests,[['GET',null],['PUT',{action:'RELEASE',version:2,expectedReviewRevision:4}],['GET',null]]);
    assert.deepEqual(f.revalidations,[]);
    const ui=wire(approved,afterRelease,{renderState:result});
    assert.match(ui.html(),/Reload review status/);
    assert.equal(await ui.dispatch(result,confirm('RELEASE',2)),result);
    assert.deepEqual(ui.requests,[]);
  }
  const lost=wire(approved,new Error('Synthetic lost PUT response'));
  assert.deepEqual(await lost.actions.saveReportReview(reportScope,confirm('RELEASE',2)),unconfirmed);
  assert.equal(lost.requests.length,2);
});
test('only the same intact review supports source-outdated advice; known withdrawal conflict needs no diagnostic read',async()=>{
  for(const latest of [
    {...approved,current:{...approved.current,id:id(30)}},
    {...approved,current:{...approved.current,templateId:id(31)}},
    {...approved,review:{...approved.review,releasedVersion:null}},
    {...approved,review:{...approved.review,approvedVersion:null}},
  ]){
    const f=wire(approved,new FixtureApiError(409),{latest});
    assert.equal((await f.actions.saveReportReview(reportScope,confirm('RELEASE',2))).kind,'conflict');
    assert.equal(f.requests.length,3);
  }
  const withdrawn=wire(approved,new FixtureApiError(409),{latest:new FixtureApiError(503)});
  const result=await withdrawn.actions.saveReportReview(reportScope,confirm('WITHDRAW',1));
  assert.equal(result.kind,'conflict');
  assert.match(result.message??'',/No change was made/);
  assert.deepEqual(withdrawn.requests,[['GET',null],['PUT',{action:'WITHDRAW',version:1,expectedReviewRevision:4}]]);
});

test('a definite source-outdated report retires queued approval and release of only that card version',async()=>{
  for(const [action,prior] of [['APPROVE',report],['RELEASE',approved]] as const){
    const f=wire(prior,new FixtureApiError(409));
    f.view();
    const signedConsent=confirm(action,2);
    const refused=await f.dispatch({kind:'idle'},signedConsent);
    assert.equal(refused.kind,'outdated');
    assert.match(refused.message??'',/School records used by this draft changed or are unavailable/);
    const queued=await f.dispatch(refused,signedConsent);
    assert.equal(f.requests.filter(([method])=>method==='PUT').length,1,'queued stale consent must not issue a second PUT');
    assert.equal(queued,refused);
    assert.equal(await f.dispatch(refused,confirm(action==='APPROVE'?'RELEASE':'APPROVE',2)),refused);
    const rendered=renderToStaticMarkup(f.view(prior,reportScope,refused));
    assert.match(rendered,/Withdraw version 1/);
    assert.doesNotMatch(rendered,/(Approve|Release) version 2/);
    assert.deepEqual(f.requests,[['GET',null],['PUT',{action,version:2,expectedReviewRevision:4}],['GET',null]]);
    assert.deepEqual(f.revalidations,[]);
  }
});

test('an exact source refusal leaves deliberate withdrawal, a new reviewed version and another scope usable',async()=>{
  const nextScope={...reportScope,studentId:id(40)};
  const nextScopePath=apiPath.replace(reportScope.studentId,nextScope.studentId);
  const nextScopeApproved={...approved,current:{...approved.current,id:id(41)}};
  const nextVersion={...approved,current:{...approved.current,version:3,cardRevision:3},
    review:{...approved.review,reviewRevision:5,approvedVersion:3}};
  const afterNewRelease={...nextVersion,review:{...nextVersion.review,reviewRevision:6,releasedVersion:3}};
  for(const [label,render,scope,input,receipt] of [
    ['withdrawal',approved,reportScope,{action:'WITHDRAW',version:1,expectedReviewRevision:4},afterWithdrawal],
    ['new version',nextVersion,reportScope,{action:'RELEASE',version:3,expectedReviewRevision:5},afterNewRelease],
    ['another scope',nextScopeApproved,nextScope,{action:'RELEASE',version:2,expectedReviewRevision:4},
      {...nextScopeApproved,review:{...nextScopeApproved.review,reviewRevision:5,releasedVersion:2}}],
  ] as const){
    let previousRefusal=true;
    const f=wire(approved,afterRelease,{respond(path,method,value){
      assert.equal(path,!previousRefusal&&label==='another scope'?nextScopePath:apiPath);
      if(method==='GET')return previousRefusal?approved:render;
      assert.equal(method,'PUT');
      if(previousRefusal)return new FixtureApiError(409);
      assert.deepEqual(value,input);
      return receipt;
    }});
    f.view();
    const refused=await f.dispatch({kind:'idle'},confirm('RELEASE',2));
    assert.equal(refused.kind,'outdated');
    previousRefusal=false;
    const tree=renderToStaticMarkup(f.view(render,scope,refused));
    assert.match(tree,new RegExp((input.action==='WITHDRAW'?'Withdraw':'Release')+' version '+input.version));
    if(label!=='withdrawal')assert.doesNotMatch(tree,/School records used by this draft changed/);
    const accepted=await f.dispatch(refused,confirm(input.action,input.version,input.expectedReviewRevision));
    assert.equal(accepted.kind,'success');
    assert.deepEqual(f.requests,[['GET',null],['PUT',{action:'RELEASE',version:2,expectedReviewRevision:4}],['GET',null],
      ['GET',null],['PUT',input]]);
    assert.deepEqual(f.revalidations,[reviewContracts.reportCardReviewUrl(scope)]);
  }
});

test('staff review cannot confirm approval or release against two captured sources for the same exam',async()=>{
  const captured: Reviewed['current']['content']['exams'][number] = {
    examId:'34f5f2c8-2150-4499-ac5d-13715ae96e4f',markVersion:1,examTitle:'Science exam',subjectLabel:'Science',
    status:'SCORED',points:8,maximumPoints:10,gradeLabel:null,
  };
  const second={...captured,examId:id(39),markVersion:2};
  const withExams=(view:Reviewed, exams:Reviewed['current']['content']['exams']):Reviewed=>({
    ...view,current:{...view.current,content:{...view.current.content,exams,
      sections:[{kind:'EXAM_RESULTS',heading:'Results'},...view.current.content.sections]}},
  });
  for(const [operation,predecessor,confirmed] of [['APPROVE',report,afterApprove],['RELEASE',approved,afterRelease]] as const){
    const approveForm=confirm(operation,2);
    const good=wire(withExams(predecessor,[captured,second]),withExams(confirmed,[captured,second]));
    assert.equal((await good.actions.saveReportReview(reportScope,approveForm)).kind,'success');
    assert.deepEqual(good.revalidations,[webPath]);
    const conflictingMarks=[captured,{...second,examId:captured.examId.toUpperCase()}];
    const denied=wire(withExams(predecessor,conflictingMarks),confirmed);
    assert.equal((await denied.actions.saveReportReview(reportScope,approveForm)).kind,'error');
    assert.deepEqual(denied.requests,[['GET',null]]);
    assert.deepEqual(denied.revalidations,[]);
    const uncertain=wire(withExams(predecessor,[captured,second]),withExams(confirmed,conflictingMarks));
    assert.deepEqual(await uncertain.actions.saveReportReview(reportScope,approveForm),unconfirmed);
    assert.deepEqual(uncertain.requests,[['GET',null],['PUT',{action:operation,version:2,expectedReviewRevision:4}]]);
    assert.deepEqual(uncertain.revalidations,[]);
  }
});

test('approval, release and withdrawal never send a write from an incomplete exact review read',async()=>{
  for(const [action,version,current] of [
    ['APPROVE',2,report],['RELEASE',2,approved],['WITHDRAW',1,approved],
  ] as const){
    for(const init of [{status:202},{status:206},{status:200,headers:{'Content-Range':'bytes 0-99/1024'}}]){
      const fresh=wire(current,afterRelease,{readEnvelope:Response.json(current,init)});
      const result=await fresh.actions.saveReportReview(reportScope,confirm(action,version));
      assert.equal(result.kind,'error');
      assert.match(result.message??'',/current report review could not be checked/);
      assert.deepEqual(fresh.requests,[['GET',null]]);
      assert.deepEqual(fresh.revalidations,[]);
    }
  }
});

test('a well-shaped but incomplete PUT receipt cannot confirm approval, release or withdrawal or repeat the write',async()=>{
  for(const [action,version,previous,successful] of [
    ['APPROVE',2,report,afterApprove],['RELEASE',2,approved,afterRelease],
    ['WITHDRAW',1,approved,afterWithdrawal],
  ] as const){
    for(const init of [{status:202},{status:206},{status:200,headers:{'Content-Range':'bytes 0-99/1024'}}]){
      const envelope=Response.json(successful,{...init,headers:{...init.headers,'Cache-Control':'no-store'}});
      let bodyReads=0;
      const json=envelope.json.bind(envelope);
      envelope.json=()=>{bodyReads++;return json();};
      const f=wire(previous,successful,{writeEnvelope:envelope});
      const expected=[['GET',null],['PUT',{action,version,expectedReviewRevision:4}]];
      const form=confirm(action,version);
      const result=await f.actions.saveReportReview(reportScope,form);
      assert.deepEqual(result,unconfirmed);
      assert.equal(bodyReads,0);
      assert.deepEqual(f.requests,expected);
      assert.deepEqual(f.revalidations,[]);

      const ui=wire(previous,successful,{renderState:result});
      const html=ui.html();
      assert.ok(html.includes('href="'+webPath+'">Reload review status</a>'));
      assert.match(html,/<fieldset[^>]* disabled=""/);
      assert.doesNotMatch(html,/Version \d+ (?:approved|released|withdrawn)/);
      assert.equal(await ui.dispatch(result,form),result);
      assert.deepEqual(ui.requests,[]);
    }
  }
});

const withoutPointer = (value: Reviewed, key: 'approvedVersion' | 'releasedVersion') => ({
  ...value, review: Object.fromEntries(Object.entries(value.review).filter(([name]) => name !== key)),
});

test('first review requires both explicit pointers and separates the approver from the publisher', async () => {
  const initial = {...report, review: {reviewRevision: 0, approvedVersion: null, releasedVersion: null}};
  const accepted = {...report, review: {reviewRevision: 1, approvedVersion: 2, releasedVersion: null}};
  const released = {...report, review: {reviewRevision: 2, approvedVersion: 2, releasedVersion: 2}};
  for (const exact of [initial, accepted, released]) {
    assert.deepEqual(reviewContracts.reviewedReportSchema.parse(exact), exact);
    for (const key of ['approvedVersion', 'releasedVersion'] as const) {
      assert.equal(reviewContracts.reviewedReportSchema.safeParse(withoutPointer(exact,key)).success, false);
    }
  }
  const author = wire(initial,accepted,{permissions:[REPORT_CARD_DRAFT]});
  assert.equal((await author.actions.saveReportReview(reportScope,confirm('APPROVE',2,0))).kind,'error');
  assert.deepEqual(author.requests,[]);
  const reviewer = wire(initial,accepted,{permissions:[REPORT_CARD_APPROVE]});
  assert.equal((await reviewer.actions.saveReportReview(reportScope,confirm('RELEASE',2,0))).kind,'error');
  assert.equal((await reviewer.actions.saveReportReview(reportScope,confirm('APPROVE',2,0))).kind,'success');
  assert.deepEqual(reviewer.requests,[['GET',null],['PUT',{action:'APPROVE',version:2,expectedReviewRevision:0}]]);
  const publisher = wire(accepted,released,{permissions:[REPORT_CARD_PUBLISH]});
  assert.equal((await publisher.actions.saveReportReview(reportScope,confirm('APPROVE',2,1))).kind,'error');
  assert.equal((await publisher.actions.saveReportReview(reportScope,confirm('RELEASE',2,1))).kind,'success');
  assert.deepEqual(publisher.requests,[['GET',null],['PUT',{action:'RELEASE',version:2,expectedReviewRevision:1}]]);
});

test('ordinary review loader treats missing pointers, invalid JSON and wrong media as unavailable', async () => {
  const envelopes = () => [
    Response.json(withoutPointer(approved,'approvedVersion')),
    Response.json(withoutPointer(approved,'releasedVersion')),
    new Response('{',{headers:{'Content-Type':'application/json'}}),
    new Response(JSON.stringify(approved),{headers:{'Content-Type':'text/plain'}}),
  ];
  for (const envelope of envelopes()) {
    const f = wire(approved,afterRelease,{readEnvelope:envelope});
    await assert.rejects(f.reviewApi.reviewedReport(token,reportScope),f.reviewApi.isReportReviewReadUnavailable);
    assert.deepEqual(f.requests,[['GET',null]]);
  }
  for (const envelope of envelopes()) {
    const f = wire(approved,afterRelease,{readEnvelope:envelope});
    assert.match((await f.actions.saveReportReview(reportScope,confirm('RELEASE',2))).message??'',/current report review could not be checked/);
    assert.deepEqual(f.requests,[['GET',null]]);
    assert.deepEqual(f.revalidations,[]);
  }
  const complete = wire(approved,afterRelease,{readEnvelope:Response.json(approved,{headers:{'Content-Type':'application/json; charset=UTF-8'}})});
  assert.deepEqual(await complete.reviewApi.reviewedReport(token,reportScope),approved);
});

test('exact staff report review rejects grade labels on non-scored marks before permitting release', async () => {
  const captured = {
    examId: id(34), markVersion: 1, examTitle: 'Synthetic exam', subjectLabel: 'Math', maximumPoints: 10,
  };
  const withExam = (exam: unknown) => ({
    ...approved, current: { ...approved.current, content: {
      ...approved.current.content, sections: [{ kind: 'EXAM_RESULTS', heading: 'Exam results' }], exams: [exam],
    } },
  });
  const envelope = (payload: unknown) => Response.json(payload, { headers: { 'Cache-Control': 'no-store' } });

  for (const status of ['ABSENT', 'EXEMPT']) {
    const nonScored = { ...captured, status, points: null };
    const contradictory = withExam({ ...nonScored, gradeLabel: 'Synthetic distinction' });
    const reader = wire(approved, afterRelease, { readEnvelope: envelope(contradictory) });
    await assert.rejects(reader.reviewApi.reviewedReport(token, reportScope), reader.reviewApi.isReportReviewReadUnavailable);
    assert.deepEqual(reader.requests, [['GET', null]]);

    const attempted = wire(approved, afterRelease, { readEnvelope: envelope(contradictory) });
    const result = await attempted.actions.saveReportReview(reportScope, confirm('RELEASE', 2));
    assert.equal(result.kind, 'error');
    assert.match(result.message ?? '', /current report review could not be checked/);
    assert.deepEqual(attempted.requests, [['GET', null]]);
    assert.deepEqual(attempted.revalidations, []);

    for (const exam of [nonScored, { ...nonScored, gradeLabel: null }]) {
      const good = withExam(exam);
      const readable = wire(approved, afterRelease, { readEnvelope: envelope(good) });
      assert.deepEqual(await readable.reviewApi.reviewedReport(token, reportScope), good);
      assert.deepEqual(readable.requests, [['GET', null]]);
    }
  }
  for (const gradeLabel of ['Synthetic distinction', null]) {
    const good = withExam({ ...captured, status: 'SCORED', points: 8, gradeLabel });
    const readable = wire(approved, afterRelease, { readEnvelope: envelope(good) });
    assert.deepEqual(await readable.reviewApi.reviewedReport(token, reportScope), good);
    assert.deepEqual(readable.requests, [['GET', null]]);
  }
});

test('missing review receipt pointers never confirm an approval or withdrawal that should explicitly return null', async () => {
  const previous = {...report, review:{...state,releasedVersion:null}};
  const accepted = {...afterApprove, review:{...afterApprove.review,releasedVersion:null}};
  for (const [action,version,before,receipt] of [
    ['APPROVE',2,previous,accepted],
    ['WITHDRAW',1,approved,afterWithdrawal],
  ] as const) {
    const incomplete = wire(before,receipt,{writeEnvelope:Response.json(withoutPointer(receipt,'releasedVersion'))});
    assert.deepEqual(await incomplete.actions.saveReportReview(reportScope,confirm(action,version)),unconfirmed);
    assert.deepEqual(incomplete.requests,[['GET',null],['PUT',{action,version,expectedReviewRevision:4}]]);
    assert.deepEqual(incomplete.revalidations,[]);
  }
});

test('same-version immutable report content must agree before confirming approval or release',async()=>{
  const withChangedRemark=(receipt:Reviewed):Reviewed=>({...receipt,current:{...receipt.current,
    content:{...receipt.current.content,teacherRemarks:'Different synthetic snapshot'}}});
  const examReport=reviewContracts.reviewedReportSchema.parse({...approved,current:{...approved.current,content:{
    ...approved.current.content,sections:[{kind:'EXAM_RESULTS',heading:'Exam results'}],
    exams:[{examId:id(30),markVersion:1,examTitle:'Synthetic exam',subjectLabel:'Math',status:'SCORED',points:7,
      maximumPoints:10,gradeLabel:'Pass'}],
  }}});
  const examReceipt:Reviewed={...afterRelease,current:{...examReport.current,content:{...examReport.current.content,
    exams:examReport.current.content.exams.map((item)=>({...item,points:2}))}}};
  for(const [action,before,receipt] of [
    ['APPROVE',report,withChangedRemark(afterApprove)],
    ['RELEASE',approved,withChangedRemark(afterRelease)],
    ['RELEASE',examReport,examReceipt],
  ] as const){
    assert.ok(reviewContracts.reviewedReportSchema.safeParse(receipt).success);
    const f=wire(before,receipt);
    f.html();
    const result=await f.dispatch({kind:'idle'},confirm(action,2));
    assert.deepEqual(result,unconfirmed);
    assert.equal(await f.dispatch(result,confirm(action,2)),result);
    assert.deepEqual(f.requests,[['GET',null],['PUT',{action,version:2,expectedReviewRevision:4}]]);
    assert.deepEqual(f.revalidations,[]);
  }
});

test('unchanged immutable snapshot is independent of JSON property order',async()=>{
  const reorder=(key:string,value:unknown):unknown=>{
    if(key==='review'||key==='current'||key==='content'||key==='0'){
      if(value&&typeof value==='object'&&!Array.isArray(value))return Object.fromEntries(Object.entries(value).reverse());
    }
    return value;
  };
  const body=JSON.stringify(afterRelease,reorder);
  assert.notEqual(body,JSON.stringify(afterRelease));
  const f=wire(approved,afterRelease,{writeEnvelope:new Response(body,{status:200,headers:{'Content-Type':'application/json','Cache-Control':'no-store'}})});
  assert.equal((await f.actions.saveReportReview(reportScope,confirm('RELEASE',2))).kind,'success');
  assert.deepEqual(f.revalidations,[webPath]);
});

test('withdrawal refuses a rollback or rewritten immutable revision but allows an actual newer private draft',async()=>{
  const v3:Reviewed={...approved,current:{...approved.current,version:3,cardRevision:3}};
  const rolledBack=wire(v3,afterWithdrawal);
  assert.deepEqual(await rolledBack.actions.saveReportReview(reportScope,confirm('WITHDRAW',1)),unconfirmed);
  assert.deepEqual(rolledBack.revalidations,[]);
  const rewritten:Reviewed={...afterWithdrawal,current:{...approved.current,content:{...approved.current.content,teacherRemarks:'Rewritten'}}};
  const mismatch=wire(approved,rewritten);
  assert.deepEqual(await mismatch.actions.saveReportReview(reportScope,confirm('WITHDRAW',1)),unconfirmed);
  assert.deepEqual(mismatch.revalidations,[]);
  for(const valid of [afterWithdrawal,{...afterWithdrawal,current:{...v3.current,templateId:id(21),content:rewritten.current.content}}]){
    const f=wire(approved,valid);
    assert.equal((await f.actions.saveReportReview(reportScope,confirm('WITHDRAW',1))).kind,'success');
    assert.deepEqual(f.requests,[['GET',null],['PUT',{action:'WITHDRAW',version:1,expectedReviewRevision:4}]]);
    assert.deepEqual(f.revalidations,[webPath]);
  }
});

test('an ambiguous exact release returns focus to the associated safe review reload without replay',async()=>{
  const f=wire(approved,new FixtureApiError(503));
  const idle={kind:'idle'} as const;
  element(f.view(),'input',p=>p.name==='reviewAction'&&p.value==='RELEASE').props.onChange?.({target:{checked:true}});
  element(f.view(),'input',p=>p.name==='confirm').props.onChange?.({target:{checked:true}});
  element(f.view(),'form').props.onSubmit?.({currentTarget:f.focus.domForm,preventDefault:()=>assert.fail('Confirmed release blocked')});
  f.view(approved,reportScope,idle,true);
  f.focus.document.activeElement=f.focus.body;
  f.focus.commit();
  assert.equal(f.focus.focuses(),0);
  const result=await f.dispatch(idle,confirm('RELEASE',2));
  assert.deepEqual(result,unconfirmed);
  const settled=f.view(approved,reportScope,result);
  f.focus.commit(element(settled,'a',p=>p.children==='Reload review status'));
  assert.equal(f.focus.document.activeElement,f.focus.recover);
  assert.equal(f.focus.focuses(),1);
  const html=renderToStaticMarkup(settled);
  assert.match(html,/<a(?=[^>]*aria-describedby="report-review-unconfirmed")[^>]*>Reload review status/);
  assert.match(html,/<p(?=[^>]*id="report-review-unconfirmed")(?=[^>]*role="alert")[^>]*>/);
  assert.ok(html.includes('href="'+webPath+'">Reload review status</a>'));
  assert.equal(await f.dispatch(result,confirm('RELEASE',2)),result);
  assert.deepEqual(f.requests,[['GET',null],['PUT',{action:'RELEASE',version:2,expectedReviewRevision:4}]]);
  assert.deepEqual(f.revalidations,[]);
});

test('ambiguous release focus preserves outside intent and does not run for known refusal or pre-existing state',async()=>{
  for(const [start,finish,reply] of [['inside','outside',503],['outside','body',503],['inside','body',403]] as const){
    const f=wire(approved,new FixtureApiError(reply));
    f.focus.document.activeElement=f.focus[start];
    element(f.view(),'input',p=>p.name==='reviewAction'&&p.value==='RELEASE').props.onChange?.({target:{checked:true}});
    element(f.view(),'input',p=>p.name==='confirm').props.onChange?.({target:{checked:true}});
    element(f.view(),'form').props.onSubmit?.({currentTarget:f.focus.domForm,preventDefault:()=>assert.fail('Confirmation blocked')});
    const state=await f.dispatch({kind:'idle'},confirm('RELEASE',2));
    const view=f.view(approved,reportScope,state);
    f.focus.document.activeElement=f.focus[finish];
    f.focus.commit(state.kind==='unconfirmed'?element(view,'a',p=>p.children==='Reload review status'):undefined);
    assert.equal(f.focus.document.activeElement,f.focus[finish]);
    assert.equal(f.focus.focuses(),0);
    if(reply===403)assert.doesNotMatch(renderToStaticMarkup(view),/report-review-unconfirmed/);
  }
  const detached=wire(approved,afterRelease,{renderState:unconfirmed});
  const view=detached.view();
  detached.focus.document.activeElement=detached.focus.body;
  detached.focus.commit(element(view,'a',p=>p.children==='Reload review status'));
  assert.equal(detached.focus.focuses(),0);
});

test('unconfirmed release can offer a plain exact read link alongside the original review reload',async()=>{
  const endpoint=webPath+'/release-check?selection=synthetic-opaque-check';
  const releaseCheckCard=JSON.stringify([reportScope.schoolId,reportScope.yearId,reportScope.termId,reportScope.studentId,approved.current.id]);
  const state={...unconfirmed,releaseCheck:endpoint,releaseCheckCard};
  const f=wire(approved,afterRelease,{renderState:state});
  const body=f.html();
  assert.ok(body.includes('href="'+endpoint+'">Check this exact release</a>'));
  assert.match(body,/Reload review status/);
  assert.doesNotMatch(renderToStaticMarkup(f.view(approved,{...reportScope,schoolId:id(7)},state)),/Check this exact release/);
  assert.doesNotMatch(renderToStaticMarkup(f.view({...approved,current:{...approved.current,id:id(8)}},reportScope,state)),/Check this exact release/);
  assert.deepEqual(f.requests,[]);
});
