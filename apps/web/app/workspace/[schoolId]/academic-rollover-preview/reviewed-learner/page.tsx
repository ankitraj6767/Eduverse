import type {Metadata} from 'next';
import {notFound,redirect} from 'next/navigation';
import {ApiError} from '../../../../../lib/api';
import {academicRolloverPath} from '../../../../../lib/academic-rollover-contracts';
import {learnerReviewChoice,learnerReviewScope} from '../../../../../lib/academic-rollover-learner-review-contracts';
import {HomeworkFrame} from '../../homework/frame';
import {RevalidatePrivatePage} from '../../my-report-cards/print-controls';
import {individualRolloverAccess} from './access';
import {IndividualRolloverForm} from './form';

export const metadata:Metadata={title:'Individual rollover review',robots:{index:false,follow:false},referrer:'same-origin'};
export const dynamic='force-dynamic';

export default async function IndividualRolloverReviewPage({params,searchParams}:{
  params:Promise<{schoolId:string}>;searchParams:Promise<Record<string,string|string[]|undefined>>;
}){
  const choice=learnerReviewChoice.safeParse(await searchParams);
  const rawSchool=(await params).schoolId;
  if(!choice.success)notFound();
  const scope=learnerReviewScope.safeParse({school:rawSchool,...choice.data});
  if(!scope.success)notFound();
  const access=await individualRolloverAccess(scope.data.school).catch((cause:unknown)=>{
    if(cause instanceof ApiError&&cause.status===401)redirect('/workspace');
    if(cause instanceof ApiError&&[403,404].includes(cause.status))notFound();
    return null;
  });
  const back=academicRolloverPath(scope.data.school,choice.data);
  if(!access)return <main id="content" tabIndex={-1} className="page-shell"><h1>Individual rollover review unavailable</h1>
    <p role="status">Current access could not be verified. No learner or review details are shown.</p><a href={back}>Return to the selected classes</a></main>;
  return <HomeworkFrame schoolId={access.school.id} schoolName={access.school.displayName} caption="Academic planning" title="Individual rollover review">
    <RevalidatePrivatePage/>
    <p><a className="text-link" href={back}>Return to the selected classes</a></p>
    <section className="panel" aria-labelledby="reviewed-exact-scope">
      <h2 id="reviewed-exact-scope">Exact selected class references</h2>
      <dl>
        <dt>Source academic year</dt><dd style={{overflowWrap:'anywhere'}}>{scope.data.sourceYearId}</dd>
        <dt>Source class</dt><dd style={{overflowWrap:'anywhere'}}>{scope.data.sourceClassId}</dd>
        <dt>Target academic year</dt><dd style={{overflowWrap:'anywhere'}}>{scope.data.targetYearId}</dd>
        <dt>Target class</dt><dd style={{overflowWrap:'anywhere'}}>{scope.data.targetClassId}</dd>
      </dl>
      <p>The exact learner review is independent of the aggregate cohort counts. The server verifies these class references when you request a review.</p>
    </section>
    <IndividualRolloverForm key={JSON.stringify(scope.data)} scope={scope.data}/>
  </HomeworkFrame>;
}
