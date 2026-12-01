import type {Metadata} from 'next';
import {notFound} from 'next/navigation';
import {academicView} from '../../../../../lib/academic-view';
import {readStaffLibraryReservations} from '../../../../../lib/staff-library-reservation-api';
import {LIBRARY_MANAGE,LIBRARY_READ} from '../../../../../lib/staff-library-contracts';
import {RESERVATIONS_STAFF_PAGE,reservationId,reservationQueueQuery,staffReservationPath,staffReservationScope} from '../../../../../lib/staff-library-reservation-contracts';
import {HomeworkFrame} from '../../homework/frame';
import styles from '../../homework/homework.module.css';
import {staffLibraryReservationAccess} from '../access';
import {StaffReservationCancelForm} from '../forms';

export const metadata:Metadata={title:'Exact book reservations',robots:{index:false,follow:false},referrer:'no-referrer'};
export const dynamic='force-dynamic';
export default async function StaffExactBookReservations({params,searchParams}:{
  params:Promise<{schoolId:string;bookId:string}>;searchParams:Promise<Record<string,string|string[]|undefined>>;
}){
  const {schoolId,bookId}=await params;
  const {copyAfter:copyHint,...queueQuery}=await searchParams;
  const target=staffReservationScope.safeParse({school:schoolId,book:bookId}),query=reservationQueueQuery.safeParse(queueQuery);
  if(!target.success||!query.success)notFound();
  const scope=target.data,{after}=query.data;
  const {school,token,grants}=await staffLibraryReservationAccess(scope.school);
  if(after!==undefined&&!grants.canRead)notFound();
  const all=grants.canRead?await academicView(readStaffLibraryReservations(token,scope,after)):[];
  const rows=all.slice(0,RESERVATIONS_STAFF_PAGE),next=all.length>RESERVATIONS_STAFF_PAGE&&rows.at(-1)?.cursor;
  // The authorized queue read already proves the exact book and library module.
  const canReturn=grants.canRead&&[LIBRARY_READ,LIBRARY_MANAGE].some(grant=>school.permissions.includes(grant));
  const copyAfter=canReturn?reservationId.safeParse(copyHint).data:undefined;
  const bookPath='/workspace/'+school.id+'/library/'+scope.book+(copyAfter?'?'+new URLSearchParams({after:copyAfter}):'');
  return <HomeworkFrame title="Exact book reservations" caption="Private library reservation workspace" schoolId={school.id} schoolName={school.displayName}>
    <p>{canReturn&&<><a href={bookPath}>Back to this book record</a> · </>}
      <a href={staffReservationPath(school.id)}>Choose another known book</a></p>
    <p className={styles.instructions}>Book reference: {scope.book}.</p>
    {grants.canRead?<section className={'panel '+styles.panel} aria-label="Live reservation queue">
      <h2>Current eligible reservation queue</h2>
      <p>Earlier reservations have priority. Ready reflects current free copies, not a claim to a specific copy. Positions may change.</p>
      {rows.length?<ol className={styles.items} start={rows[0].position}>{rows.map(row=><li className={styles.item} key={row.id}>
        <h3>Position {row.position} · {row.state==='READY'?'Ready':'Waiting'}</h3>
        <p className={styles.instructions}>Borrower reference: {row.studentId}.</p>
        <p>Expires at the start of <time dateTime={row.expiresOn}>{row.expiresOn}</time> in the school timezone recorded for the reservation.</p>
        {grants.canManage&&<details><summary>Review cancellation</summary>
          <StaffReservationCancelForm key={row.id+':'+row.position+':'+row.state} scope={scope} guide={{row,after}}/>
        </details>}
      </li>)}</ol>:<p>No eligible live reservations on this page.</p>}
      {(after!==undefined||next)&&<nav className="pagination" aria-label="Exact book reservation pages">
        {after!==undefined&&<a href={staffReservationPath(school.id,scope.book,undefined,copyAfter)}>First page</a>}
        {next&&<a href={staffReservationPath(school.id,scope.book,next,copyAfter)}>Next page</a>}
      </nav>}
    </section>:<section className={'panel '+styles.panel} aria-label="Known reservation cancellation">
      <h2>Cancel a known reservation</h2>
      <p>Your account does not have queue access. Use only the exact reservation ID and current revision already provided for this known book.</p>
      <StaffReservationCancelForm scope={scope} guide={null}/>
    </section>}
  </HomeworkFrame>;
}
