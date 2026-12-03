import type {Metadata} from 'next';
import {notFound} from 'next/navigation';
import {academicView} from '../../../../../../../lib/academic-view';
import {exactStaffHelpdeskTicket} from '../../../../../../../lib/staff-helpdesk-api';
import {HELPDESK_LABELS,staffHelpdeskPath} from '../../../../../../../lib/staff-helpdesk-contracts';
import {readStaffHelpdeskNotes,StaffHelpdeskNotesUnverified} from '../../../../../../../lib/staff-helpdesk-messages-api';
import {STAFF_MESSAGE_PAGE,mayPostStaffNote,staffNotePath,staffNoteQuery,staffNoteScope} from '../../../../../../../lib/staff-helpdesk-messages-contracts';
import {HomeworkFrame} from '../../../../homework/frame';
import styles from '../../../../homework/homework.module.css';
import {staffHelpdeskAccess} from '../../../access';
import {StaffFollowUpForm} from './form';

export const metadata:Metadata={title:'Private helpdesk follow-up notes',robots:{index:false,follow:false}};
export const dynamic='force-dynamic';
export default async function StaffFollowUpNotes({params,searchParams}:{
  params:Promise<{schoolId:string;ticketId:string}>;searchParams:Promise<Record<string,string|string[]|undefined>>;
}){
  const {schoolId,ticketId}=await params,filter=staffNoteQuery.safeParse(await searchParams);
  const scope=staffNoteScope.safeParse({school:schoolId,ticket:ticketId});
  if(!scope.success||!filter.success)notFound();
  const exact=scope.data,{school,token,grants}=await staffHelpdeskAccess(exact.school,'canRead');
  const ticket=await academicView(exactStaffHelpdeskTicket(token,school.id,exact.ticket));
  const {after}=filter.data;
  const items=await academicView(readStaffHelpdeskNotes(token,exact,after).catch(error=>{
    if(error instanceof StaffHelpdeskNotesUnverified)return null;
    throw error;
  }));
  const rows=items?.slice(0,STAFF_MESSAGE_PAGE)??[],next=items&&items.length>STAFF_MESSAGE_PAGE&&rows.at(-1)?.sequence;
  const canPost=mayPostStaffNote(ticket,grants.canManage);
  const format=new Intl.DateTimeFormat('en-GB',{timeZone:'UTC',dateStyle:'medium',timeStyle:'short'});
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} title="Private helpdesk follow-up notes" caption={ticket.title}>
    <p><a href={staffHelpdeskPath(school.id,'queue',ticket.id)}>Back to exact ticket</a></p>
    <p>Ticket status: {HELPDESK_LABELS[ticket.state]}. These notes stay in Eduverse and do not send emails or alerts.</p>
    <section className={'panel '+styles.panel} aria-labelledby="staff-helpdesk-note-history">
      <h2 id="staff-helpdesk-note-history">Note history</h2>
      {items===null?<div>
        <p role="status">Could not verify the follow-up notes for this ticket and page.</p>
        <a className="button secondary" href={staffNotePath(exact,after)}>Retry this note page</a>
      </div>:rows.length?<ol className={styles.items} start={rows[0].sequence}>{rows.map(row=><li className={styles.item} key={row.id}>
        <h3>Note {row.sequence} · {row.authorKind==='SUPPORT'?'Support':'Ticket creator'}</h3>
        <p className={styles.instructions}>{row.body}</p>
        <p><time dateTime={row.createdAt}>{format.format(new Date(row.createdAt))}</time> UTC</p>
      </li>)}</ol>:<p>No follow-up notes on this page.</p>}
      {items!==null&&(after||next)&&<nav className="pagination" aria-label="Follow-up note pages">
        {after?<a href={staffNotePath(exact)}>First page</a>:null}
        {next?<a href={staffNotePath(exact,next)}>Next page</a>:null}
      </nav>}
    </section>
    {items!==null&&(canPost?<section className={'panel '+styles.panel} aria-labelledby="private-staff-note">
      <h2 id="private-staff-note">Add a private follow-up</h2>
      <StaffFollowUpForm scope={exact}/>
    </section>:<p>Only the assigned support account with queue-read and queue-manage access can post while the ticket is in progress.</p>)}
  </HomeworkFrame>;
}
