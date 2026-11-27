import type {Metadata} from 'next';
import {notFound,redirect} from 'next/navigation';
import {reservationBookQuery,staffReservationPath} from '../../../../lib/staff-library-reservation-contracts';
import {HomeworkFrame} from '../homework/frame';
import styles from '../homework/homework.module.css';
import {staffLibraryReservationAccess} from './access';

export const metadata:Metadata={title:'Staff library reservations',robots:{index:false,follow:false},referrer:'no-referrer'};
export const dynamic='force-dynamic';
export default async function StaffLibraryReservations({params,searchParams}:{
  params:Promise<{schoolId:string}>;searchParams:Promise<Record<string,string|string[]|undefined>>;
}){
  const query=reservationBookQuery.safeParse(await searchParams);
  if(!query.success)notFound();
  const {school,grants}=await staffLibraryReservationAccess((await params).schoolId);
  if(query.data.book)redirect(staffReservationPath(school.id,query.data.book));
  const base=staffReservationPath(school.id);
  return <HomeworkFrame title="Staff library reservations" caption="Private reservation workflow" schoolId={school.id} schoolName={school.displayName}>
    <p className="lead">Open a known library book’s reservation workspace. Reservations do not assign specific copies or send notices.</p>
    <section className={'panel '+styles.panel} aria-label="Known exact book">
      <h2>Open a known book</h2>
      <p>Use only a book reference already provided for this school. This is not a catalogue or learner search.</p>
      {!grants.canRead&&<p>Your account can cancel an exact known reservation but cannot read a queue or borrower details.</p>}
      <form className={styles.form} method="get" action={base} aria-label="Open known library book">
        <label>Known book ID<input name="book" required maxLength={36} pattern="[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}"
          autoComplete="off"/></label>
        <div><button type="submit" className="button primary">Open exact book workspace</button></div>
      </form>
    </section>
  </HomeworkFrame>;
}
