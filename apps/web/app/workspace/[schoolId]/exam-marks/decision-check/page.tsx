import type {Metadata} from 'next';
import {notFound} from 'next/navigation';
import {academicView,signedSchool} from '../../../../../lib/academic-view';
import {ApiError} from '../../../../../lib/api';
import {key} from '../../../../../lib/auth';
import {markDecisionCheckQuery,markDecisionGrant,markDecisionPath,markDecisionReturn,openMarkDecisionCheck,readMarkDecision}
  from '../../../../../lib/exam-mark-decision-check';
import {HomeworkFrame} from '../../homework/frame';
import {RevalidatePrivatePage} from '../../my-report-cards/print-controls';

export const metadata:Metadata={title:'Check exam mark decision',robots:{index:false,follow:false},referrer:'no-referrer'};
export const dynamic='force-dynamic';

export default async function ExamMarkDecisionCheck({params,searchParams}:{
  params:Promise<{schoolId:string}>;searchParams:Promise<Record<string,string|string[]|undefined>>;
}){
  const query=markDecisionCheckQuery.safeParse(await searchParams);
  if(!query.success)notFound();
  const {school,token}=await signedSchool((await params).schoolId);
  const exact=await openMarkDecisionCheck(key(),token,school.id,query.data.selection);
  if(!exact||!school.permissions.includes(markDecisionGrant(exact.action)))notFound();
  const state=await readMarkDecision(token,exact).catch((cause:unknown)=>{
    if(cause instanceof ApiError&&[401,403,404].includes(cause.status))return academicView<never>(Promise.reject(cause));
    return {kind:'unavailable' as const};
  });
  if(state.kind==='out-of-scope')notFound();
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Private examination staff" title="Check exam mark decision">
    <RevalidatePrivatePage/>
    <section className="panel">
      {state.kind==='recorded'?<p role="status">Reviewed mark version {exact.version} is currently recorded as {exact.action==='APPROVE'?'approved':'released'}. This does not establish who made the decision.</p>
        :state.kind==='superseded'?<p role="alert">A newer mark is current. This check does not establish the earlier decision for reviewed version {exact.version}.</p>
        :state.kind==='unavailable'?<p role="alert">The exact mark decision could not be checked right now.</p>
        :<p role="alert">The current records do not confirm the reviewed {exact.action==='APPROVE'?'approval':'release'}.</p>}
      <p>This is a read-only check. It did not retry the change or verify notification delivery.</p>
      <nav className="workspace-tools" aria-label="Decision check navigation">
        <a className="button secondary" href={markDecisionReturn(exact)}>Back to the selected mark</a>
        {state.kind!=='recorded'&&<a className="button secondary" href={markDecisionPath(school.id,query.data.selection)}>Check this exact decision again</a>}
      </nav>
    </section>
  </HomeworkFrame>;
}
