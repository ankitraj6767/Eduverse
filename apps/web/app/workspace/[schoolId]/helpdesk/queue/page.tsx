import type {Metadata} from 'next';
import {notFound} from 'next/navigation';
import {academicView} from '../../../../../lib/academic-view';
import {listStaffHelpdeskQueue} from '../../../../../lib/staff-helpdesk-api';
import {HELPDESK_LABELS,HELPDESK_PAGE,helpdeskQueueQuery,helpdeskState,staffHelpdeskPath} from '../../../../../lib/staff-helpdesk-contracts';
import {HomeworkFrame} from '../../homework/frame';
import styles from '../../homework/homework.module.css';
import {staffHelpdeskAccess} from '../access';

export const metadata:Metadata={title:'Private helpdesk queue',robots:{index:false,follow:false}};
export const dynamic='force-dynamic';
export default async function HelpdeskQueue({params,searchParams}:{
  params:Promise<{schoolId:string}>;searchParams:Promise<Record<string,string|string[]|undefined>>;
}){
  const filter=helpdeskQueueQuery.safeParse(await searchParams);
  if(!filter.success)notFound();
  const {school,token}=await staffHelpdeskAccess((await params).schoolId,'canRead');
  const {state,after}=filter.data,all=await academicView(listStaffHelpdeskQueue(token,school.id,filter.data));
  const rows=all.slice(0,HELPDESK_PAGE),next=all.length>HELPDESK_PAGE&&rows.at(-1)?.id;
  const queue=staffHelpdeskPath(school.id,'queue');
  const queueContext=staffHelpdeskPath(school.id,'queue',undefined,filter.data).slice(queue.length);
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} title="Private helpdesk queue" caption="Staff ticket access">
    <p><a href={staffHelpdeskPath(school.id)}>Back to staff helpdesk</a></p>
    <section className={'panel '+styles.panel} aria-labelledby="staff-helpdesk-tickets">
      <h2 id="staff-helpdesk-tickets">School tickets</h2>
      <form action={queue} method="get" className={styles.form} aria-label="Filter ticket state">
        <label>Ticket state<select name="state" defaultValue={state??''}>
          <option value="">All states</option>{helpdeskState.options.map(item=><option key={item} value={item}>{HELPDESK_LABELS[item]}</option>)}
        </select></label>
        <div><button type="submit" className="button secondary">Apply state filter</button></div>
      </form>
      {rows.length?<ul className={styles.items}>{rows.map(row=><li className={styles.item} key={row.id}>
        <h3><a href={staffHelpdeskPath(school.id,'queue',row.id)+queueContext}>{row.title}</a></h3>
        <p>{row.categoryLabel} · {HELPDESK_LABELS[row.state]}{row.assignedToMe?' · Assigned to you':''}</p>
      </li>)}</ul>:<p>No tickets match this state on this page.</p>}
      {(after||next)&&<nav aria-label="Ticket queue pages" className="pagination">
        {after&&<a href={staffHelpdeskPath(school.id,'queue',undefined,{state})}>First page</a>}
        {next&&<a href={staffHelpdeskPath(school.id,'queue',undefined,{state,after:next})}>Next page</a>}
      </nav>}
    </section>
  </HomeworkFrame>;
}
