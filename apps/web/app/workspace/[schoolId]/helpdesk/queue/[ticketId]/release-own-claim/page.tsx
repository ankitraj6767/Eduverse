import type {Metadata} from 'next';
import {notFound,redirect} from 'next/navigation';
import {academicView} from '../../../../../../../lib/academic-view';
import {key,sessionToken} from '../../../../../../../lib/auth';
import {staffHelpdeskPath} from '../../../../../../../lib/staff-helpdesk-contracts';
import {ownClaimScope,ownClaimQuery,ownClaimReleasePath,type OwnClaimReceipt} from '../../../../../../../lib/helpdesk-own-claim-release-contracts';
import {openOwnClaimReleaseAttempt,sealOwnClaimRelease,ownClaimEpoch,finishOwnClaimRelease} from '../../../../../../../lib/helpdesk-own-claim-release-ticket';
import {currentOwnClaimManager,readExactOwnClaimReview,readRecordedOwnClaimRelease} from '../../../../../../../lib/helpdesk-own-claim-release-api';
import {HomeworkFrame} from '../../../../homework/frame';
import {RevalidatePrivatePage} from '../../../../my-report-cards/print-controls';
import {OwnClaimReleaseForm} from './form';

export const metadata:Metadata={title:'Review release of my helpdesk claim',robots:{index:false,follow:false},referrer:'same-origin'};
export const dynamic='force-dynamic';
export default async function OwnClaimReleasePage({params,searchParams}:{
  params:Promise<{schoolId:string;ticketId:string}>;searchParams:Promise<Record<string,string|string[]|undefined>>;
}){
  const raw=await params;
  const scope=ownClaimScope.safeParse({school:raw.schoolId,ticket:raw.ticketId}),query=ownClaimQuery.safeParse(await searchParams);
  if(!scope.success||!query.success)notFound();
  const token=await sessionToken();if(!token)redirect('/workspace');
  let school=await academicView(currentOwnClaimManager(token,scope.data));if(!school)notFound();
  const back=staffHelpdeskPath(school.id,'queue',scope.data.ticket);
  let attempt:Awaited<ReturnType<typeof openOwnClaimReleaseAttempt>>=null;
  let reviewTicket:string|null=null,checkHref:string|null=null,recorded:OwnClaimReceipt|null=null,failed=false;
  const checking='review' in query.data;
  if('review' in query.data){
    attempt=await openOwnClaimReleaseAttempt(key(),token,scope.data,query.data.review);
    if(!attempt)notFound();
    recorded=await readRecordedOwnClaimRelease(token,attempt.review).catch(()=>null);
    failed=!recorded;
    checkHref=ownClaimReleasePath(scope.data,{review:query.data.review,check:'1'});
  }else{
    const review={...scope.data,revision:query.data.revision};
    const epoch=ownClaimEpoch(token,scope.data);
    const current=epoch?await readExactOwnClaimReview(token,review).catch(()=>null):null;
    if(current&&epoch&&ownClaimEpoch(token,scope.data)===epoch){
      reviewTicket=await sealOwnClaimRelease(key(),token,review,epoch).catch(()=>null);
      if(!reviewTicket)failed=true;
      else
      checkHref=ownClaimReleasePath(scope.data,{review:reviewTicket,check:'1'});
    }else failed=true;
  }
  school=await currentOwnClaimManager(token,scope.data).catch(()=>null);if(!school||await sessionToken()!==token)notFound();
  if(recorded&&attempt)finishOwnClaimRelease(token,attempt);
  if(reviewTicket){const selected=await openOwnClaimReleaseAttempt(key(),token,scope.data,reviewTicket);
    if(!selected||ownClaimEpoch(token,scope.data)!==selected.epoch){reviewTicket=null;checkHref=null;failed=true;}}
  if(await sessionToken()!==token)notFound();
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Private helpdesk claim" title={checking?'Check recorded claim release':'Review release of my claim'}>
    <RevalidatePrivatePage/>
    <p><a className="text-link" href={back}>Back to exact ticket</a></p>
    <section className="panel" aria-labelledby="claim-release">
      <h2 id="claim-release">{checking?'Exact recorded release':'Return my exact claim to the open queue'}</h2>
      {failed?<p role="status">{checking?'The exact recorded release could not be verified. It may already be recorded. No change was submitted by this check.':
        'This is no longer a verified current own claim at the reviewed revision. No confirmation is available.'}</p>:<>
        {recorded&&<><p role="status">Your exact recorded claim release was verified at revision {recorded.recordedOpenRevision}.</p>
          <p>This historical receipt does not establish that the ticket is still open or who may have claimed it since.</p></>}
        {reviewTicket&&checkHref&&'revision' in query.data&&<>
          <p>Current reviewed state: In progress, assigned to you. Revision {query.data.revision}.</p>
          <p>This releases only your reviewed claim. The ticket owner, messages and existing history remain unchanged. Another authorized manager would have to claim the ticket separately.</p>
          <OwnClaimReleaseForm key={reviewTicket} scope={scope.data} review={reviewTicket} checkHref={checkHref}/>
        </>}
      </>}
      {checking&&checkHref&&<p><a className="button secondary" href={checkHref}>Check this exact recorded release again</a></p>}
      <p>No reassignment, resolution or external notification is sent from this action.</p>
    </section>
  </HomeworkFrame>;
}
