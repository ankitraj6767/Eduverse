import type {Metadata} from 'next';
import {notFound} from 'next/navigation';
import {academicView} from '../../../../../../../lib/academic-view';
import {key} from '../../../../../../../lib/auth';
import {staffHelpdeskPath} from '../../../../../../../lib/staff-helpdesk-contracts';
import {getExactHelpdeskRecovery} from '../../../../../../../lib/helpdesk-orphan-recovery-api';
import {canReadHelpdeskRecovery,helpdeskRecoveryQuery,helpdeskRecoveryScope,matchesHelpdeskRecoveryContext} from '../../../../../../../lib/helpdesk-orphan-recovery-contracts';
import {openHelpdeskRecovery} from '../../../../../../../lib/helpdesk-orphan-recovery-ticket';
import {HomeworkFrame} from '../../../../homework/frame';
import {RevalidatePrivatePage} from '../../../../my-report-cards/print-controls';
import {staffHelpdeskAccess} from '../../../access';
import {HelpdeskRecoveryReview} from './review';

export const metadata:Metadata={title:'Review return to open queue',robots:{index:false,follow:false},referrer:'no-referrer'};
export const dynamic='force-dynamic';

export default async function HelpdeskRecoveryPage({params,searchParams}:{
  params:Promise<{schoolId:string;ticketId:string}>;searchParams:Promise<Record<string,string|string[]|undefined>>;
}){
  const {schoolId,ticketId}=await params;
  const scope=helpdeskRecoveryScope.safeParse({school:schoolId,ticket:ticketId});
  const query=helpdeskRecoveryQuery.safeParse(await searchParams);
  if(!scope.success||!query.success)notFound();
  const {school,token}=await staffHelpdeskAccess(scope.data.school,'canRead');
  if(!canReadHelpdeskRecovery(school.permissions))notFound();
  const ticket=await openHelpdeskRecovery(key(),token,scope.data,query.data.review);
  if(!ticket)notFound();
  const current=await academicView(getExactHelpdeskRecovery(token,scope.data));
  const eligible=matchesHelpdeskRecoveryContext(current,ticket.revision);
  const back=staffHelpdeskPath(school.id,'queue',scope.data.ticket);
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Private helpdesk recovery" title="Review return to open queue">
    <RevalidatePrivatePage/>
    <p><a className="text-link" href={back}>Back to exact ticket</a></p>
    <p>Returning a claim leaves the ticket in the open queue without an assignee. It does not contact anyone or automatically reassign the ticket.</p>
    <p>The member’s messages and ticket history stay unchanged. Normal queue access rules still apply.</p>
    {eligible?<>
      <p>Reviewed revision {ticket.revision}.</p>
      <HelpdeskRecoveryReview scope={scope.data} review={query.data.review} back={back}/>
    </>:<p role="alert" className="alert">This exact revision or eligibility changed. Reopen the ticket to review what is available now.</p>}
  </HomeworkFrame>;
}
