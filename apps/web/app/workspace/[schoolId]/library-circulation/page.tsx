import type {Metadata} from 'next';
import Link from 'next/link';
import {notFound} from 'next/navigation';
import {academicView} from '../../../../lib/academic-view';
import {schoolLibraryLoans} from '../../../../lib/library-circulation-api';
import {CIRCULATION_PAGE, circulationPageQuery} from '../../../../lib/library-circulation-contracts';
import {HomeworkFrame} from '../homework/frame';
import styles from '../homework/homework.module.css';
import {circulationAccess} from './access';
import {LoanProjection} from './loan-view';

export const metadata:Metadata = {title:'Library circulation',robots:{index:false,follow:false}};
export const dynamic = 'force-dynamic';
export default async function Circulation({params,searchParams}: {
  params:Promise<{schoolId:string}>; searchParams:Promise<Record<string,string|string[]|undefined>>;
}) {
  const query = circulationPageQuery.safeParse(await searchParams);
  if (!query.success) notFound();
  const {token,school,canIssue,base,schoolToday} = await circulationAccess((await params).schoolId);
  const all = await academicView(schoolLibraryLoans(token,school.id,query.data.after));
  const rows = all.slice(0,CIRCULATION_PAGE);
  const more = all.length > CIRCULATION_PAGE && rows.at(-1)?.id;
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} title="Library circulation" caption="Staff library">
    <p className="lead">Private staff view of physical loans. Dates are school local. This does not reserve copies, notify borrowers, or charge fees.</p>
    {canIssue && <p><Link prefetch={false} className="button primary" href={base+'/issue'}>Review a new loan</Link></p>}
    <section className={'panel '+styles.panel} aria-labelledby="staff-loans">
      <h2 id="staff-loans">Loan records</h2>
      {rows.length ? <ul className={styles.items}>{rows.map((loan)=><li key={loan.id} className={styles.item}>
        <h3><Link prefetch={false} className="text-link" href={base+'/'+loan.id}>{loan.title}</Link></h3>
        <LoanProjection loan={loan} schoolToday={schoolToday}/>
      </li>)}</ul> : <p>No circulation records on this page.</p>}
      {(query.data.after || more) && <nav aria-label="Loan record pages" className="pagination">
        {query.data.after && <Link prefetch={false} className="button secondary" href={base}>First page</Link>}
        {more && <Link prefetch={false} className="button secondary" href={base+'?'+new URLSearchParams({after:more})}>Next page</Link>}
      </nav>}
    </section>
  </HomeworkFrame>;
}
