import type {Metadata} from 'next';
import {notFound,redirect} from 'next/navigation';
import {z} from 'zod';
import {leaveAdminId,staffLeaveAdminPath} from '../../../../../../lib/staff-leave-admin-contracts';
import {HomeworkFrame} from '../../../homework/frame';
import styles from '../../../homework/homework.module.css';
import {staffLeaveAdminAccess} from '../../access';

export const metadata:Metadata={title:'Open known staff leave request',robots:{index:false,follow:false},referrer:'no-referrer'};
export const dynamic='force-dynamic';
const query=z.strictObject({reference:z.string().max(64).optional()});

export default async function KnownStaffLeave({params,searchParams}:{
  params:Promise<{schoolId:string}>;searchParams:Promise<Record<string,string|string[]|undefined>>;
}){
  const selected=query.safeParse(await searchParams);
  if(!selected.success)notFound();
  const {school}=await staffLeaveAdminAccess((await params).schoolId,'canReview');
  const queue=staffLeaveAdminPath(school.id,'review');
  const {reference}=selected.data;
  if(reference!==undefined){
    const parsed=leaveAdminId.safeParse(reference.trim());
    // Navigation is not lookup authority. The exact destination independently
    // verifies authenticated school, reviewer, and native other-staff scope.
    if(parsed.success)redirect(staffLeaveAdminPath(school.id,'review',parsed.data));
  }
  return <HomeworkFrame title="Open known staff leave request" caption="Private reviewer workspace" schoolId={school.id} schoolName={school.displayName}>
    <p><a href={queue}>Back to pending requests</a></p>
    <section className={'panel '+styles.panel} aria-labelledby="known-leave-entry">
      <h2 id="known-leave-entry">Exact request reference</h2>
      <p id="known-leave-guide">Enter a reference from a request you already know. It can open the current record after it leaves the pending queue.</p>
      <form action={queue+'/known'} method="get" className={styles.form} aria-label="Open exact staff leave request">
        <label>Request reference<input name="reference" type="text" maxLength={64} autoComplete="off" spellCheck={false} required
          aria-describedby="known-leave-guide" aria-invalid={reference!==undefined||undefined}/></label>
        {reference!==undefined&&<p role="alert">Enter the full request reference. No request was loaded.</p>}
        <button type="submit" className="button secondary">Open request</button>
      </form>
    </section>
  </HomeworkFrame>;
}
