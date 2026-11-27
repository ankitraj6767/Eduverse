import type {Metadata} from 'next';
import {notFound,redirect} from 'next/navigation';
import {staffMaintenanceHome,staffMaintenanceHomeQuery,staffMaintenancePath} from '../../../../lib/staff-maintenance-contracts';
import {HomeworkFrame} from '../homework/frame';
import styles from '../homework/homework.module.css';
import {staffMaintenanceAccess} from './access';

export const metadata:Metadata={title:'Staff facility maintenance',robots:{index:false,follow:false},referrer:'no-referrer'};
export const dynamic='force-dynamic';
const uuidPattern='[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}';
export default async function StaffFacilityMaintenance({params,searchParams}:{
  params:Promise<{schoolId:string}>;searchParams:Promise<Record<string,string|string[]|undefined>>;
}){
  const query=staffMaintenanceHomeQuery.safeParse(await searchParams);
  if(!query.success)notFound();
  const {school}=await staffMaintenanceAccess((await params).schoolId);
  const {category,facility}=query.data;
  if(category&&facility)redirect(staffMaintenancePath({school:school.id,category,facility}));
  return <HomeworkFrame title="Staff facility maintenance" caption="Private physical issue triage" schoolId={school.id} schoolName={school.displayName}>
    <p className="lead">Triage physical maintenance reports for one known facility. This is not for emergencies, and it does not close rooms, change bookings or send messages.</p>
    <section className={'panel '+styles.panel} aria-label="Known exact facility">
      <h2>Open a known facility</h2>
      <p>Use exactly the category and facility IDs already provided by the school. This form does not search rooms or their reports.</p>
      <form action={staffMaintenanceHome(school.id)} method="get" className={styles.form} aria-label="Open known maintenance room">
        <label>Known category ID<input name="category" required maxLength={36} pattern={uuidPattern} autoComplete="off"/></label>
        <label>Known facility ID<input name="facility" required maxLength={36} pattern={uuidPattern} autoComplete="off"/></label>
        <div><button className="button primary" type="submit">Open exact maintenance workspace</button></div>
      </form>
    </section>
  </HomeworkFrame>;
}
