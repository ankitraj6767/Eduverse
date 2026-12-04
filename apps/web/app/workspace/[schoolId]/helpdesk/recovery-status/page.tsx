import type {Metadata} from 'next';
import {notFound} from 'next/navigation';
import {academicView} from '../../../../../lib/academic-view';
import {canReadHelpdeskRecovery} from '../../../../../lib/helpdesk-orphan-recovery-contracts';
import {checkKnownHelpdeskRecoveryEligibility,helpdeskRecoveryStatusQuery,helpdeskRecoveryStatusUrl,openKnownHelpdeskRecoveryStatus}
  from '../../../../../lib/helpdesk-recovery-status';
import {staffHelpdeskPath} from '../../../../../lib/staff-helpdesk-contracts';
import {HomeworkFrame} from '../../homework/frame';
import styles from '../../homework/homework.module.css';
import {RevalidatePrivatePage} from '../../my-report-cards/print-controls';
import {staffHelpdeskAccess} from '../access';
import {openKnownHelpdeskRecoveryStatus as openReference} from './actions';

export const metadata:Metadata={title:'Check Helpdesk recovery eligibility',robots:{index:false,follow:false},referrer:'no-referrer',
  formatDetection:{telephone:false,address:false,email:false}};
export const dynamic='force-dynamic';

export default async function KnownHelpdeskRecoveryStatus({params,searchParams}:{
  params:Promise<{schoolId:string}>;searchParams:Promise<Record<string,string|string[]|undefined>>;
}){
  const query=helpdeskRecoveryStatusQuery.safeParse(await searchParams);
  if(!query.success)notFound();
  const {school,token}=await staffHelpdeskAccess((await params).schoolId,'canRead');
  if(!canReadHelpdeskRecovery(school.permissions))notFound();
  const {check}=query.data;
  const selected=check?await openKnownHelpdeskRecoveryStatus(check,token,school.id):null;
  if(check&&!selected)notFound();
  const eligible=selected?.kind==='exact'&&await academicView(checkKnownHelpdeskRecoveryEligibility(token,school.id,selected.ticket));
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} title="Check Helpdesk recovery eligibility"
    caption="Private supervisor check">
    <RevalidatePrivatePage/>
    <p><a href={staffHelpdeskPath(school.id)}>Back to staff helpdesk</a></p>
    <section className={'panel '+styles.panel} aria-labelledby="known-helpdesk-recovery-status">
      <h2 id="known-helpdesk-recovery-status">Check a known ticket reference</h2>
      <p id="helpdesk-recovery-guide">Use a reference from a ticket you already know. This check does not read messages, reopen closed tickets, or change any assignment.</p>
      {selected?.kind==='invalid'&&<p role="alert">Enter one full ticket reference. No ticket was checked.</p>}
      <form action={openReference.bind(null,school.id)} className={styles.form} aria-label="Check exact Helpdesk recovery eligibility">
        <label>Ticket reference<input name="reference" type="text" maxLength={64} autoComplete="off" spellCheck={false} required
          aria-describedby="helpdesk-recovery-guide" aria-invalid={selected?.kind==='invalid'||undefined}/></label>
        <button type="submit" className="button secondary">Check this reference</button>
      </form>
      {selected?.kind==='exact'&&<>
        <p role="status">{eligible?'This ticket was eligible for return-to-queue review when checked. No change was made.'
          :'Recovery eligibility could not be confirmed for this reference. No change was made.'}</p>
        <p><a href={helpdeskRecoveryStatusUrl(school.id,check)}>Check this reference again</a></p>
      </>}
    </section>
  </HomeworkFrame>;
}
