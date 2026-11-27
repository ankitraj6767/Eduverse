import type {Metadata} from 'next';
import {notFound} from 'next/navigation';
import {academicView} from '../../../../../../lib/academic-view';
import {exactStaffHelpdeskTicket} from '../../../../../../lib/staff-helpdesk-api';
import {allowedHelpdeskOperation,HELPDESK_LABELS,staffHelpdeskId,staffHelpdeskPath} from '../../../../../../lib/staff-helpdesk-contracts';
import {staffNotePath} from '../../../../../../lib/staff-helpdesk-messages-contracts';
import {HomeworkFrame} from '../../../homework/frame';
import styles from '../../../homework/homework.module.css';
import {staffHelpdeskAccess} from '../../access';
import {HelpdeskActionForm} from '../../forms';

export const metadata:Metadata={title:'Exact staff helpdesk ticket',robots:{index:false,follow:false}};
export const dynamic='force-dynamic';
export default async function StaffHelpdeskTicket({params}:{params:Promise<{schoolId:string;ticketId:string}>}){
  const {schoolId,ticketId}=await params,id=staffHelpdeskId.safeParse(ticketId);
  if(!id.success)notFound();
  const {school,token,grants}=await staffHelpdeskAccess(schoolId,'canRead');
  const ticket=await academicView(exactStaffHelpdeskTicket(token,school.id,id.data));
  const operation=grants.canManage?allowedHelpdeskOperation(ticket):null;
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} title={ticket.title} caption="Exact private helpdesk ticket">
    <p><a href={staffHelpdeskPath(school.id,'queue')}>Back to private queue</a></p>
    <section className={'panel '+styles.panel} aria-label="Exact ticket details">
      <p>{ticket.categoryLabel} · {HELPDESK_LABELS[ticket.state]}{ticket.assignedToMe?' · Assigned to you':''}</p>
      <p><strong>Ticket ID:</strong> {ticket.id} · Revision {ticket.revision}</p>
      <h2>Ticket message</h2><p className={styles.instructions}>{ticket.body}</p>
      {ticket.resolution&&<><h2>In-app resolution</h2><p className={styles.instructions}>{ticket.resolution}</p></>}
    </section>
    <p><a className="button secondary" href={staffNotePath({school:school.id,ticket:ticket.id})}>View follow-up notes</a></p>
    {operation&&<section className={'panel '+styles.panel} aria-label="Review next ticket action">
      <h2>Review and confirm</h2>
      <HelpdeskActionForm school={school.id} key={ticket.id+':'+ticket.revision} guided={{id:ticket.id,operation,revision:ticket.revision}}/>
    </section>}
  </HomeworkFrame>;
}
