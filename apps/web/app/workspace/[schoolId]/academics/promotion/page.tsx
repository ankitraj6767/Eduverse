import type {Metadata} from 'next';
import {notFound} from 'next/navigation';
import {ZodError} from 'zod';
import {ApiError} from '../../../../../lib/api';
import {academicView,signedSchool} from '../../../../../lib/academic-view';
import {key} from '../../../../../lib/auth';
import {canReviewPromotion,IncompletePromotionBasis,openRecordedPromotionCheck,promotionPath,promotionQuery,
  recordedPromotionCheckPath,reviewPromotion,sealRecordedPromotionCheck,sealReviewedPromotion} from '../../../../../lib/academic-promotion';
import {IncompleteRecordedPromotionRead,readRecordedRolloverTarget} from '../../../../../lib/academic-rollover-api';
import {hasAcademicRolloverGrants} from '../../../../../lib/academic-rollover-contracts';
import {placementProvenancePath} from '../../../../../lib/placement-provenance-contracts';
import {openPlacementProvenance} from '../../../../../lib/placement-provenance-ticket';
import {IncompletePlacementProvenance} from '../../../../../lib/placement-provenance-api';
import {HomeworkFrame} from '../../homework/frame';
import {RevalidatePrivatePage} from '../../my-report-cards/print-controls';
import {PromotionReview} from './review';

export const metadata:Metadata={title:'Review a single student promotion',robots:{index:false,follow:false},referrer:'no-referrer'};
export const dynamic='force-dynamic';

const room=(row:{label:string;section:string})=>row.label+' · Section '+row.section;
export default async function SingleStudentPromotionPage({params,searchParams}:{
  params:Promise<{schoolId:string}>;searchParams:Promise<Record<string,string|string[]|undefined>>;
}){
  const query=promotionQuery.safeParse(await searchParams);
  if(!query.success)notFound();
  const {selection,targetYear,targetClass,recorded}=query.data;
  const {school,token}=await signedSchool((await params).schoolId);
  if(!canReviewPromotion(school.permissions))notFound();
  const selected=await openPlacementProvenance(key(),token,school.id,selection);
  if(!selected)notFound();
  const {school:schoolId,year,cls,student}=selected;
  const previous=placementProvenancePath(schoolId,selection);
  const canVerify=hasAcademicRolloverGrants(school.permissions);
  if(recorded){
    if(!canVerify)notFound();
    const target=await openRecordedPromotionCheck(key(),token,schoolId,selection,recorded);
    if(!target)notFound();
    const recordedCheckPath=recordedPromotionCheckPath(schoolId,selection,recorded);
    const status=await academicView(readRecordedRolloverTarget(token,{
      school:schoolId,sourceYearId:year,sourceClassId:cls,...target,
    },student).catch((cause:unknown)=>{
      if(cause instanceof IncompleteRecordedPromotionRead||cause instanceof TypeError||
        (cause instanceof ApiError&&[409,422,429,500,502,503,504].includes(cause.status))||
        (cause instanceof DOMException&&cause.name==='TimeoutError'))return null;
      throw cause;
    }));
    return <HomeworkFrame schoolId={schoolId} schoolName={school.displayName} caption="Private academic staff" title="Check the exact recorded promotion">
      <RevalidatePrivatePage/>
      <p><a href={previous}>Back to source placement evidence</a></p>
      <section className="panel" aria-labelledby="exact-recorded-promotion">
        <h2 id="exact-recorded-promotion">Recorded result for this selection</h2>
        <p role="status">{status==='matching'?'A promotion is recorded for this exact learner, source placement and target year and class.':
          status==='other'?'A promotion is recorded from this source, but not to the selected target.':
          status==='not-matching'?'No promotion to the selected target was found. An existing target placement is not a promotion.':
          'The exact recorded promotion could not be verified. No status was inferred.'}</p>
        <p>This check does not send a promotion or identify which request recorded any result.</p>
        <p><a className="button secondary" href={recordedCheckPath}>Check this exact result again</a></p>
      </section>
    </HomeworkFrame>;
  }
  const turn=await academicView(reviewPromotion(token,{school:schoolId,year,cls,student},targetYear,targetClass)).catch((error:unknown)=>{
    if(error instanceof IncompletePromotionBasis||error instanceof IncompletePlacementProvenance||error instanceof ZodError||
      (error instanceof ApiError&&[502,503,504].includes(error.status))||
      (error instanceof DOMException&&error.name==='TimeoutError'))return {kind:'unavailable' as const};
    throw error;
  });
  if(turn.kind==='invalid')notFound();
  const summary=turn.kind==='review'?turn.basis:turn.kind==='years'||turn.kind==='classes'?turn:null;
  const href=(chosenYear?:string,chosenClass?:string)=>promotionPath(schoolId,selection,chosenYear,chosenClass);
  return <HomeworkFrame schoolId={schoolId} schoolName={school.displayName} caption="Private academic staff" title="Review a single student promotion">
    <RevalidatePrivatePage/>
    <p><a href={previous}>Back to source placement evidence</a></p>
    <p>Review one recorded placement and the configured next academic year. Choosing a year or class makes no changes.</p>
    {turn.kind==='recorded'&&<p role="status">An outgoing promotion is already recorded for this source placement. This read does not verify its destination.</p>}
    {turn.kind==='conflict'&&<p role="alert">The student already has a different class in this target year. No promotion was sent.</p>}
    {turn.kind==='unavailable'&&<section className="panel">
      <p role="alert">The exact promotion review could not be verified. No promotion was sent.</p>
      <a className="button secondary" href={href(targetYear,targetClass)}>Check this exact selection again</a>
    </section>}
    {summary&&<>
      <p><strong>Student:</strong> {summary.learner.displayName} ({summary.learner.studentNumber})</p>
      <p><strong>Source:</strong> {summary.sourceYear.label} · {room(summary.sourceClass)}</p>
    </>}
    {turn.kind==='years'&&<section className="panel" aria-labelledby="promotion-years">
      <h2 id="promotion-years">Configured next academic year</h2>
      {turn.options.length?<ul>{turn.options.map(row=><li key={row.id}><a href={href(row.id)}>
        {row.label} ({row.startsOn} to {row.endsOn})</a></li>)}</ul>:<p>No later academic year is configured after this source year.</p>}
    </section>}
    {turn.kind==='classes'&&<section className="panel" aria-labelledby="promotion-classes">
      <h2 id="promotion-classes">Choose a class in {turn.year.label}</h2>
      {turn.classes.length?<ul>{turn.classes.map(row=><li key={row.id}><a href={href(turn.year.id,row.id)}>{room(row)}</a></li>)}</ul>
        :<p>No classes are available in this academic year.</p>}
      <p><a href={href()}>Choose a different configured next year</a></p>
    </section>}
    {turn.kind==='review'&&<section className="panel" aria-labelledby="promotion-review">
      <h2 id="promotion-review">Review the exact destination</h2>
      <p><strong>Target:</strong> {turn.basis.year.label} · {room(turn.basis.cls)}</p>
      <p>{turn.basis.targetAlreadyPlaced?'This exact target class placement is already recorded. The promotion will use that placement.'
        :'The promotion will create the selected target-year placement.'} The source placement is retained.</p>
      <PromotionReview school={schoolId} ticket={await sealReviewedPromotion(key(),token,turn.basis)} statusPath={previous}
        recordedCheckPath={canVerify?recordedPromotionCheckPath(schoolId,selection,
          await sealRecordedPromotionCheck(key(),token,selection,turn.basis)):undefined}/>
      <p><a href={href(turn.basis.year.id)}>Return to target classes without recording a promotion</a></p>
    </section>}
  </HomeworkFrame>;
}
