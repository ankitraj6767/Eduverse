import type {Metadata} from 'next';
import {notFound} from 'next/navigation';
import {academicView} from '../../../../../../../lib/academic-view';
import {ApiError} from '../../../../../../../lib/api';
import {key} from '../../../../../../../lib/auth';
import {compareHelpdeskResolution,helpdeskResolutionPath,helpdeskResolutionQuery,openHelpdeskResolutionCheck}
  from '../../../../../../../lib/helpdesk-resolution-review';
import {readHelpdeskResolutionTicket,UnverifiedHelpdeskResolution} from '../../../../../../../lib/staff-helpdesk-api';
import {staffHelpdeskId,staffHelpdeskPath} from '../../../../../../../lib/staff-helpdesk-contracts';
import {HomeworkFrame} from '../../../../homework/frame';
import {RevalidatePrivatePage} from '../../../../my-report-cards/print-controls';
import {staffHelpdeskAccess} from '../../../access';

export const metadata:Metadata={title:'Check reviewed helpdesk resolution',robots:{index:false,follow:false},referrer:'no-referrer'};
export const dynamic='force-dynamic';
const time=(instant:string)=>new Intl.DateTimeFormat('en',{dateStyle:'medium',timeStyle:'short',timeZone:'UTC'}).format(new Date(instant))+' (UTC)';

export default async function HelpdeskResolutionCheck({params,searchParams}:{
  params:Promise<{schoolId:string;ticketId:string}>;searchParams:Promise<Record<string,string|string[]|undefined>>;
}){
  const {schoolId,ticketId}=await params;
  const query=helpdeskResolutionQuery.safeParse(await searchParams),id=staffHelpdeskId.safeParse(ticketId);
  if(!query.success||!id.success)notFound();
  const {school,token}=await staffHelpdeskAccess(schoolId,'canRead');
  const scope={school:school.id,ticket:id.data};
  const review=await openHelpdeskResolutionCheck(key(),token,scope,query.data.review);
  if(!review)notFound();
  const row=await academicView(readHelpdeskResolutionTicket(token,scope.school,scope.ticket)).catch((error:unknown)=>{
    if(error instanceof UnverifiedHelpdeskResolution||error instanceof SyntaxError||
      error instanceof ApiError&&[500,502,503,504].includes(error.status)||
      error instanceof DOMException&&error.name==='TimeoutError')return null;
    throw error;
  });
  const result=row?compareHelpdeskResolution(review,row):{kind:'unavailable'} as const;
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} title="Check reviewed helpdesk resolution" caption="Private ticket readback">
    <RevalidatePrivatePage/>
    <section className="panel" aria-labelledby="resolution-check-result">
      <h2 id="resolution-check-result">Current saved record</h2>
      {result.kind==='recorded'?<>
        <p role="status">The ticket is resolved at revision {result.revision} and the saved note matches the one reviewed.</p>
        <p>Recorded close time: <time dateTime={result.closedAt}>{time(result.closedAt)}</time>.</p>
      </>:result.kind==='unchanged'?
        <p role="status">The ticket is still in progress, assigned to you, at the revision you reviewed. No matching resolution is recorded in this check.</p>
      :result.kind==='different'?
        <p role="status">The current ticket differs from the reviewed resolution. This check cannot confirm that resolution. Review the current ticket before doing anything else.</p>
      :<>
        <p role="status">The current resolution could not be verified. No ticket content is shown.</p>
        <a className="button secondary" href={helpdeskResolutionPath(scope,query.data.review)}>Check this exact resolution again</a>
      </>}
      <p>This checks the current in-app record only. It does not identify which request saved it or confirm delivery. This check never sends the resolution again.</p>
      <a href={staffHelpdeskPath(scope.school,'queue',scope.ticket)}>Open the current ticket</a>
    </section>
  </HomeworkFrame>;
}
