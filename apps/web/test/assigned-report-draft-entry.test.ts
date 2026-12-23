import {test} from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {compileFunction} from 'node:vm';
import {createRequire} from 'node:module';
import ts from 'typescript';
import type {ReactNode} from 'react';

const requireLive = createRequire(import.meta.url);
const {renderToStaticMarkup}:typeof import('react-dom/server') = requireLive('react-dom/server');
const id = (n:number) => '97ca2295-88fb-4723-b195-'+String(n).padStart(12,'0');
const schoolId=id(1), cohort={schoolId,yearId:id(2),termId:id(3),classId:id(4)};
const learner={...cohort,studentId:id(5)};
const position={cohortsAfter:id(6)+'~'+id(7),learnersAfter:id(8)};
const exact={...learner,cardId:id(9),currentDraftVersion:2,reviewRevision:3};
const grant='reports.cards.approve';
const route='/workspace/'+schoolId+'/assigned-report-drafts';
const pageUrl=new URL('../app/workspace/[schoolId]/assigned-report-drafts/page.tsx',import.meta.url);
const NOT_FOUND = new Error('fixture not found');
type Stage = 'start'|'learners'|'status'|'preview'|'foreign';

function fixture(options:{permissions?:string[],latePermissions?:string[],partial?:boolean,partialStatus?:boolean,
  recorded?:{approvedVersion:number|null;releasedVersion:number|null}|null,strictIntentPermissions?:string[]|null}={}) {
  const source=readFileSync(pageUrl,'utf8');
  const compiled=ts.transpileModule(source,{compilerOptions:{module:ts.ModuleKind.CommonJS,
    target:ts.ScriptTarget.ES2022,jsx:ts.JsxEmit.ReactJSX},fileName:pageUrl.pathname});
  const trace:Array<unknown>=[];
  const issued=new Map<string,unknown>();
  const intentIssued=new Map<string,unknown>();
  let visit=0;
  const redirect=()=>{throw NOT_FOUND;};
  const real = {
    'next/navigation':{notFound:redirect},
    '../../../../lib/academic-view':{
      academicView:async (p:Promise<unknown>)=>p,
      signedSchool:async (value:string)=>{
        assert.equal(value,schoolId);
        trace.push('membership');
        const permissions=++visit===1 ? (options.permissions ?? [grant]) : (options.latePermissions ?? [grant]);
        return {school:{id:schoolId,displayName:'Fixture school',permissions},token:'one-session'};
      },
    },
    '../../../../lib/auth':{key:()=>new Uint8Array(32)},
    '../../../../lib/assigned-report-draft-api':{
      APPROVE_ASSIGNED_REPORT:grant,
      sameAssignedDraftSession:(x:string,y:string,permissions:string[])=>x===y && permissions.includes(grant),
      assignedDraftPath:()=>route,
      assignedDraftHref:(_school:string,pick:string)=>route+'?selected='+pick,
      sealAssignedDraft:async (_key:Uint8Array,_token:string,state:{step:string})=>{
        const ticket='sealed-'+state.step+'-'+issued.size;
        issued.set(ticket,state);
        return ticket;
      },
      openAssignedDraft:async (_key:Uint8Array,_token:string,_school:string,pick:Stage)=>{
        if (pick==='learners') return {step:'learners',cohort,...position};
        if (pick==='status') return {step:'status',learner,...position};
        if (pick==='preview') return {step:'preview',exact};
        return null;
      },
      assignedDraftCohorts:async ()=>{
        trace.push('assigned cohorts');
        if (options.partial) throw new RangeError('fixture incomplete response');
        return {rows:[{...cohort,yearLabel:'Year',termLabel:'Term',classLabel:'Class',section:'A'}],next:null};
      },
      assignedDraftLearners:async (_token:string,x:typeof cohort,after:string)=>{
        trace.push(['assigned learners',x,after]);
        return {rows:[{studentId:id(5),displayName:'Same name'}, {studentId:id(10),displayName:'Same name'}],next:null};
      },
      assignedDraftStatus:async (_token:string,x:typeof learner)=>{
        trace.push(['exact status',x]);
        if(options.partialStatus) throw new RangeError('fixture incomplete status');
        return {exact,recorded:options.recorded === undefined ? {approvedVersion:2,releasedVersion:1} : options.recorded};
      },
      temporaryAssignedDraftRead:(error:unknown)=>error instanceof RangeError,
    },
    '../../../../lib/assigned-report-review-preflight':{
      currentAssignedReviewPreflightSchool:async (token:string,school:string,kind:string)=>{
        assert.equal(token,'one-session');assert.equal(school,schoolId);assert.equal(kind,'APPROVE');
        trace.push('strict intent membership');
        return options.strictIntentPermissions===null?null:{permissions:options.strictIntentPermissions??options.latePermissions??[grant]};
      },
      mayCheckAssignedReviewIntent:(permissions:string[],kind:string)=>permissions.includes(grant)&&(kind==='APPROVE'||permissions.includes('reports.cards.publish')),
      sealAssignedReviewPreflight:async (_key:Uint8Array,token:string,x:typeof exact,kind:string)=>{
        assert.equal(token,'one-session');assert.deepEqual(x,exact);
        const ticket='sealed-intent-'+kind;intentIssued.set(ticket,{exact:x,kind});return ticket;
      },
      assignedReviewPreflightHref:(_school:string,ticket:string)=>route+'/preflight?selected='+ticket,
    },
    '../homework/frame':{HomeworkFrame:({children}:{children:ReactNode})=>children},
    './restore-scope':{RestoreAssignedDraftScope:()=>null},
    './preview-panel':{AssignedDraftPreviewPanel:({ticket}:{ticket:string})=>{
      assert.match(ticket,/^sealed-preview/);
      return 'Fixture preview control only';
    }},
  };
  const exports:Record<string,unknown>={};
  compileFunction(compiled.outputText,['exports','require'])(exports,(name:string)=>{
    if(name==='react/jsx-runtime') return requireLive(name);
    if(!(name in real)) throw new Error('Unexpected import '+name);
    return real[name as keyof typeof real];
  });
  const page=exports.default as (props:{params:Promise<{schoolId:string}>;
    searchParams:Promise<Record<string,Stage|undefined>>})=>Promise<ReactNode>;
  return {trace,issued,intentIssued,render:async (selected:Stage='start')=>renderToStaticMarkup(await page({
    params:Promise.resolve({schoolId}),searchParams:Promise.resolve(selected==='start'?{}:{selected}),
  }))};
}

test('the assigned entry renders only verified cohorts; exact status exposes just the deliberate preview control',async ()=>{
  const intake=fixture();
  const cohorts=await intake.render();
  assert.match(cohorts,/Class · A · Term · Year/);
  assert.deepEqual(intake.trace,['membership','assigned cohorts','membership']);
  assert.doesNotMatch(cohorts,/Fixture preview control|reviewRevision|studentId/);
  assert.deepEqual(intake.issued.values().next().value,{step:'learners',cohort,cohortsAfter:undefined});

  const learnerPage=fixture();
  const learners=await learnerPage.render('learners');
  assert.match(learners,/Same name \(learner 1 on this page\)/);
  assert.match(learners,/Same name \(learner 2 on this page\)/);
  assert.deepEqual(learnerPage.trace,['membership',['assigned learners',cohort,position.learnersAfter],'membership']);
  const picks=[...learnerPage.issued.values()].slice(0,2);
  assert.deepEqual(picks,[{step:'status',learner,...position},{step:'status',learner:{...learner,studentId:id(10)},...position}]);
  assert.ok(!learners.includes(id(5)) && !learners.includes(id(10)));

  const status=fixture();
  const html=await status.render('status');
  assert.match(html,/Saved draft version 2/);
  assert.match(html,/<dt>Approved version<\/dt><dd>Version 2<\/dd>/);
  assert.match(html,/<dt>Released version<\/dt><dd>Version 1<\/dd>/);
  assert.match(html,/not confirmation of guardian access or delivery/);
  assert.match(html,/Fixture preview control only/);
  assert.deepEqual(status.trace,['membership',['exact status',learner],'membership','strict intent membership']);
  assert.deepEqual([...status.issued.values()],[{step:'learners',cohort,...position},{step:'preview',exact}]);
  assert.ok(!html.includes(exact.cardId) && !html.includes(learner.studentId));
  assert.match(html,/Check recorded approval intent/);assert.doesNotMatch(html,/Check recorded release intent/);
  assert.deepEqual([...status.intentIssued.values()],[{exact,kind:'APPROVE'}]);
});

test('invalid view stage, wrong scope, or loss of approval neither renders nor turns into a discovery retry',async ()=>{
  for(const pick of ['preview','foreign'] as const) {
    const scope=fixture();
    await assert.rejects(scope.render(pick),NOT_FOUND);
    assert.deepEqual(scope.trace,['membership']);
  }
  const publisher=fixture({permissions:['reports.cards.publish']});
  await assert.rejects(publisher.render(),NOT_FOUND);
  assert.deepEqual(publisher.trace,['membership']);
  const lost=fixture({latePermissions:[]});
  await assert.rejects(lost.render('status'),NOT_FOUND);
  assert.deepEqual(lost.trace,['membership',['exact status',learner],'membership']);
  assert.equal(lost.issued.size,0);
});

test('incomplete cohort page offers only the same selection retry, no empty claim or ticket',async ()=>{
  const incomplete=fixture({partial:true});
  const html=await incomplete.render();
  assert.match(html,/No draft or choices are shown/);
  assert.match(html,/Retry this exact selection/);
  assert.doesNotMatch(html,/No assigned classes|Fixture preview control/);
  assert.deepEqual(incomplete.trace,['membership','assigned cohorts']);
  assert.equal(incomplete.issued.size,0);
});

test('verified missing pointers stay distinct from unverified status without changing preview authority',async()=>{
  const missing=fixture({recorded:{approvedVersion:2,releasedVersion:null}});
  const observed=await missing.render('status');
  assert.match(observed,/<dt>Approved version<\/dt><dd>Version 2<\/dd>/);
  assert.match(observed,/<dt>Released version<\/dt><dd>Not recorded<\/dd>/);
  assert.doesNotMatch(observed,/was withdrawn|has never been released|is available to guardians/);
  const contradictory=fixture({recorded:null});
  const neutral=await contradictory.render('status');
  assert.match(neutral,/The recorded approval and release versions could not be verified/);
  assert.doesNotMatch(neutral,/Approved version<|Released version<|Not recorded/);
  assert.match(neutral,/Fixture preview control only/);
  assert.deepEqual([...contradictory.issued.values()],[{step:'learners',cohort,...position},{step:'preview',exact}]);
  const partial=fixture({partialStatus:true});
  const unavailable=await partial.render('status');
  assert.match(unavailable,/Retry this exact selection/);
  assert.doesNotMatch(unavailable,/Approved version|Released version|Not recorded|Fixture preview control/);
  assert.deepEqual(partial.trace,['membership',['exact status',learner]]);
  assert.equal(partial.issued.size,0);
});

test('recorded intent checks require current exact intent grants and stay separate from preview',async()=>{
 const both=[grant,'reports.cards.publish'];
 const f=fixture({permissions:both,latePermissions:both});
 const html=await f.render('status');assert.match(html,/Check recorded approval intent/);assert.match(html,/Check recorded release intent/);
 assert.deepEqual([...f.intentIssued.values()],[{exact,kind:'APPROVE'},{exact,kind:'RELEASE'}]);
 assert.deepEqual(f.trace,['membership',['exact status',learner],'membership','strict intent membership']);
 const lost=fixture({permissions:both,latePermissions:[grant]});
 assert.doesNotMatch(await lost.render('status'),/Check recorded release intent/);
 const invalidMembership=fixture({permissions:both,latePermissions:both,strictIntentPermissions:null});
 const oldPreview=await invalidMembership.render('status');
 assert.match(oldPreview,/Fixture preview control only/);
 assert.doesNotMatch(oldPreview,/Check recorded approval intent|Check recorded release intent/);
 assert.equal(invalidMembership.intentIssued.size,0);
 const unverified=fixture({permissions:both,latePermissions:both,recorded:null});
 assert.doesNotMatch(await unverified.render('status'),/Check recorded approval intent|Check recorded release intent/);
 assert.equal(unverified.intentIssued.size,0);
});
