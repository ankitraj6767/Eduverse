import type {Metadata} from 'next';
import {notFound} from 'next/navigation';
import {academicView} from '../../../../../../../lib/academic-view';
import {ApiError} from '../../../../../../../lib/api';
import {key} from '../../../../../../../lib/auth';
import {compareHelpdeskClaim,helpdeskClaimPath,helpdeskClaimQuery,openHelpdeskClaimCheck}
  from '../../../../../../../lib/helpdesk-claim-review';
import {readHelpdeskClaimTicket,UnverifiedHelpdeskClaim} from '../../../../../../../lib/staff-helpdesk-api';
import {staffHelpdeskId,staffHelpdeskPath} from '../../../../../../../lib/staff-helpdesk-contracts';
import {HomeworkFrame} from '../../../../homework/frame';
import {RevalidatePrivatePage} from '../../../../my-report-cards/print-controls';
import {staffHelpdeskAccess} from '../../../access';

export const metadata:Metadata={title:'Check reviewed helpdesk claim',robots:{index:false,follow:false},referrer:'no-referrer'};
export const dynamic='force-dynamic';

export default async function HelpdeskClaimCheck({params,searchParams}:{
  params:Promise<{schoolId:string;ticketId:string}>;
  searchParams:Promise<Record<string,string|string[]|undefined>>;
}){
  const {schoolId,ticketId}=await params;
  const query=helpdeskClaimQuery.safeParse(await searchParams),id=staffHelpdeskId.safeParse(ticketId);
  if(!query.success||!id.success)notFound();
  const {school,token,grants}=await staffHelpdeskAccess(schoolId,'canRead');
  if(!grants.canManage)notFound();
  const scope={school:school.id,ticket:id.data};
  const reviewed=await openHelpdeskClaimCheck(key(),token,scope,query.data.review);
  if(!reviewed)notFound();
  const row=await academicView(readHelpdeskClaimTicket(token,scope.school,scope.ticket)).catch((error:unknown)=>{
    if(error instanceof UnverifiedHelpdeskClaim||
      error instanceof ApiError&&[429,500,502,503,504].includes(error.status)||
      error instanceof DOMException&&['TimeoutError','AbortError'].includes(error.name))return null;
    throw error;
  });
  const result=row?compareHelpdeskClaim(reviewed,row):{kind:'unavailable'} as const;
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} title="Check reviewed helpdesk claim" caption="Private assignment check">
    <RevalidatePrivatePage/>
    <section className="panel" aria-labelledby="claim-check-result">
      <h2 id="claim-check-result">Current assignment record</h2>
      {result.kind==='assigned'?
        <p role="status">The ticket is now in progress and assigned to your account at the next revision ({result.revision}).</p>
      :result.kind==='unchanged'?
        <p role="status">The ticket is still open and unassigned at the reviewed revision.</p>
      :result.kind==='different'?
        <p role="status">The current ticket differs from the reviewed claim. This check cannot confirm that claim.</p>
      :<>
        <p role="status">The current assignment could not be verified. No ticket content is shown.</p>
        <a className="button secondary" href={helpdeskClaimPath(scope,query.data.review)}>Check this exact claim again</a>
      </>}
      <p>This checks the current record only. It does not identify which request changed that record, and it never resends a claim.</p>
      <a href={staffHelpdeskPath(scope.school,'queue',scope.ticket)}>Open the current ticket</a>
    </section>
  </HomeworkFrame>;
}
