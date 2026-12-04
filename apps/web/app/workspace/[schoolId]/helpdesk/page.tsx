import type {Metadata} from 'next';
import {staffHelpdeskPath} from '../../../../lib/staff-helpdesk-contracts';
import {canReadHelpdeskRecovery} from '../../../../lib/helpdesk-orphan-recovery-contracts';
import {helpdeskRecoveryStatusUrl} from '../../../../lib/helpdesk-recovery-status';
import {HomeworkFrame} from '../homework/frame';
import styles from '../homework/homework.module.css';
import {staffHelpdeskAccess} from './access';
import {HelpdeskActionForm} from './forms';

export const metadata:Metadata={title:'Staff helpdesk',robots:{index:false,follow:false}};
export const dynamic='force-dynamic';

export default async function HelpdeskHome({params}:{params:Promise<{schoolId:string}>}){
  const {school,grants}=await staffHelpdeskAccess((await params).schoolId);
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} title="Staff helpdesk" caption="Private school support">
    <p className="lead">Handle school tickets and categories in Eduverse. This workspace does not send email or external messages.</p>
    {(grants.canRead||grants.canConfigure)&&<nav className="workspace-tools" aria-label="Staff helpdesk tools">
      {grants.canRead&&<a className="button secondary" href={staffHelpdeskPath(school.id,'queue')}>Open private queue</a>}
      {grants.canRead&&canReadHelpdeskRecovery(school.permissions)&&<a className="button secondary"
        href={helpdeskRecoveryStatusUrl(school.id)}>Check recovery eligibility by reference</a>}
      {grants.canConfigure&&<a className="button secondary" href={staffHelpdeskPath(school.id,'categories')}>Configure categories</a>}
    </nav>}
    {grants.canManage&&!grants.canRead&&<section className={'panel '+styles.panel} aria-labelledby="known-helpdesk-ticket">
      <h2 id="known-helpdesk-ticket">Act on a known ticket</h2>
      <p>Your permissions do not allow reading ticket content or browsing the queue. Use this form only if you already know the exact ticket ID and current revision.</p>
      <HelpdeskActionForm school={school.id}/>
    </section>}
  </HomeworkFrame>;
}
