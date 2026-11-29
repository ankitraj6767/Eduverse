import type {Metadata} from 'next';
import {notFound} from 'next/navigation';
import {getApplicantCancellation} from '../../../../../../lib/applicant-cancellation-api';
import {applicantCancellationPath,applicantCancellationScope} from '../../../../../../lib/applicant-cancellation-contracts';
import {sealApplicantCancellation} from '../../../../../../lib/applicant-cancellation-ticket';
import {key,sessionToken} from '../../../../../../lib/auth';
import {EduverseMark} from '../../../../../mark';
import {RevalidatePrivatePage} from '../../../../../workspace/[schoolId]/my-report-cards/print-controls';
import {ApplicantCancellationForm} from './form';

export const metadata:Metadata={title:'Review application cancellation',robots:{index:false,follow:false},referrer:'no-referrer'};
export const dynamic='force-dynamic';

export default async function ApplicantCancellationPage({params}:{params:Promise<{slug:string;formKey:string}>}){
  const scope=applicantCancellationScope.safeParse(await params);
  const token=await sessionToken();
  if(!scope.success||!token)notFound();
  const current=await getApplicantCancellation(token,scope.data).catch(()=>null);
  if(!current)notFound();
  const statusUrl=applicantCancellationPath(scope.data);
  const review=current.canCancel
    ?await sealApplicantCancellation(key(),token,{...scope.data,expectedRevision:current.revision})
    :null;
  return <div className="page-shell">
    <RevalidatePrivatePage/>
    <header className="masthead"><a className="wordmark" href="/"><EduverseMark/>Eduverse</a></header>
    <main id="content" tabIndex={-1} className="workspace-main">
      <p className="eyebrow">Private application status</p>
      <h1>{review?'Review application cancellation':'Application cancellation status'}</h1>
      <section className="panel" aria-label="Application cancellation details">
        {review?<><p>This cancels only the application you submitted through this form. It does not withdraw a learner or change enrollment.</p>
          <p>Cancellation does not delete the application or its receipt. It cannot be undone here.</p>
          <ApplicantCancellationForm review={review} statusUrl={statusUrl}/></>:<><p role="status">{current.outcome==='WITHDRAWN'
            ?'This application is marked withdrawn. Return to application status to check the retained receipt.'
            :'Cancellation is not available here. Return to application status to check the current outcome.'}</p>
          <p><a className="text-link" href={statusUrl}>Return to application status</a></p></>}
      </section>
    </main>
  </div>;
}
