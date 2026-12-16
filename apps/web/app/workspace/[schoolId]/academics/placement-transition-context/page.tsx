import type {Metadata} from 'next';
import {notFound} from 'next/navigation';
import {academicView,signedSchool} from '../../../../../lib/academic-view';
import {ApiError} from '../../../../../lib/api';
import {key} from '../../../../../lib/auth';
import {canReadPlacementTransitionContext,placementTransitionPath,placementTransitionQuery} from '../../../../../lib/placement-transition-context';
import {IncompletePlacementTransitionContext,readPlacementTransitionContext} from '../../../../../lib/placement-transition-context-api';
import {canReadRecordedPlacementHistory,recordedPlacementHistoryPath} from '../../../../../lib/recorded-placement-history';
import {openPlacementTransition} from '../../../../../lib/placement-transition-context-ticket';
import {HomeworkFrame} from '../../homework/frame';
import {RevalidatePrivatePage} from '../../my-report-cards/print-controls';

export const metadata:Metadata={title:'Placement transition context',robots:{index:false,follow:false},referrer:'no-referrer'};
export const dynamic='force-dynamic';

export default async function ExactPlacementTransitionContextPage({params,searchParams}:{
  params:Promise<{schoolId:string}>;
  searchParams:Promise<Record<string,string|string[]|undefined>>;
}){
  const query=placementTransitionQuery.safeParse(await searchParams);
  if(!query.success)notFound();
  const {school,token}=await signedSchool((await params).schoolId);
  if(!canReadPlacementTransitionContext(school.permissions))notFound();
  const selection=await openPlacementTransition(key(),token,school.id,query.data.selection);
  if(!selection)notFound();
  const {scope,after,historyFrom}=selection;
  if(historyFrom!==undefined&&!canReadRecordedPlacementHistory(school.permissions))notFound();
  const view=await academicView(readPlacementTransitionContext(token,scope)).catch((cause:unknown)=>{
    if(cause instanceof IncompletePlacementTransitionContext||
        (cause instanceof ApiError&&[502,503,504].includes(cause.status))||
        (cause instanceof DOMException&&cause.name==='TimeoutError'))return null;
    throw cause;
  });
  const back=historyFrom===undefined
    ? '/workspace/'+school.id+'/academics?'+new URLSearchParams({year:scope.year,class:scope.cls,...(after?{after}:{})})
    : recordedPlacementHistoryPath(school.id,scope.student,historyFrom);
  const backLabel=historyFrom===undefined?'Back to selected class roster':'Back to this student’s placement history';
  if(view===null)return <HomeworkFrame title="Placement transition context" caption="Private academic staff view" schoolId={school.id} schoolName={school.displayName}>
    <RevalidatePrivatePage/>
    <p><a className="text-link" href={back}>{backLabel}</a></p>
    <section className="panel" aria-labelledby="transition-context-unavailable">
      <h2 id="transition-context-unavailable">Placement transition context could not be verified</h2>
      <p role="status">No placement or promotion facts are shown. This check made no changes.</p>
      <p><a className="button secondary" href={placementTransitionPath(school.id,query.data.selection)}>Check this placement context again</a></p>
    </section>
  </HomeworkFrame>;
  const answer=(value:boolean)=>value?'Yes':'No';
  return <HomeworkFrame title="Placement transition context" caption="Private academic staff view" schoolId={school.id} schoolName={school.displayName}>
    <RevalidatePrivatePage/>
    <p><a className="text-link" href={back}>{backLabel}</a></p>
    <p>These are configured dates and recorded facts for the selected placement. They do not establish current enrollment, eligibility,
      a withdrawal decision or an effective date. This view makes no changes.</p>
    <section className="panel" aria-labelledby="transition-context">
      <h2 id="transition-context">Configured dates and recorded facts</h2>
      <p>School date at lookup: <time dateTime={view.schoolToday}>{view.schoolToday}</time> ({view.timezone}).</p>
      <dl className="summary-grid">
        <div><dt>Selected academic year includes this school date</dt><dd>{answer(view.sourceYearContainsSchoolToday)}</dd></div>
        <div><dt>Outgoing promotion recorded for this placement</dt><dd>{answer(view.hasExactOutgoingPromotion)}</dd></div>
        <div><dt>Another recorded placement year includes this school date</dt><dd>{answer(view.otherPlacementYearIncludesSchoolToday)}</dd></div>
        <div><dt>Another recorded placement year starts later</dt><dd>{answer(view.hasLaterDatedPlacementYear)}</dd></div>
      </dl>
    </section>
  </HomeworkFrame>;
}
