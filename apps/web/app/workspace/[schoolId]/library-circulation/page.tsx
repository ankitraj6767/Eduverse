import type {Metadata} from 'next';
import Link from 'next/link';
import {notFound} from 'next/navigation';
import {academicView} from '../../../../lib/academic-view';
import {ApiError} from '../../../../lib/api';
import {loanDeskPage,loanDeskSearch,UnverifiedLoanLedger,type LoanDeskFocus} from '../../../../lib/library-circulation-desk';
import {schoolLibraryLoans} from '../../../../lib/library-circulation-api';
import {CIRCULATION_PAGE, circulationPageQuery, staffLoanDueStatus} from '../../../../lib/library-circulation-contracts';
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
  const {after,focus}=query.data;
  const returnPage=loanDeskSearch(after,focus);
  const all=await academicView(schoolLibraryLoans(token,school.id,after)).catch((error:unknown)=>{
    if(error instanceof UnverifiedLoanLedger||error instanceof ApiError&&(error.status===429||error.status>=500)||
      error instanceof DOMException&&['AbortError','TimeoutError'].includes(error.name))return null;
    throw error;
  });
  const {rows,more}=loanDeskPage(all??[],CIRCULATION_PAGE,focus);
  const choices:readonly {value:LoanDeskFocus|undefined;label:string}[]=[
    {value:undefined,label:'All loans'},{value:'open',label:'Checked out'},{value:'returned',label:'Returned'},
  ];
  const linkLabels = rows.map((loan) => loan.title + ', copy ' + loan.accessionCode +
    ', issued ' + loan.issuedOn + ', ' + (loan.returnedOn ? 'returned ' + loan.returnedOn : staffLoanDueStatus(loan,schoolToday).toLowerCase()));
  const comparableLabels = linkLabels.map((label) => label.normalize('NFC').replace(/\s+/gu, ' ').toLowerCase());
  const labelCounts = new Map<string,number>();
  for (const label of comparableLabels) labelCounts.set(label, (labelCounts.get(label) ?? 0) + 1);
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} title="Library circulation" caption="Staff library">
    <p className="lead">Private staff view of physical loans. Dates are school local. This does not reserve copies, notify borrowers, or charge fees.</p>
    {canIssue && <p><Link prefetch={false} className="button primary" href={base+'/issue'}>Review a new loan</Link></p>}
    <section className={'panel '+styles.panel} aria-labelledby="staff-loans">
      <h2 id="staff-loans">Loan records</h2>
      <nav className="pagination" aria-label="Filter loans on this page">{choices.map(({value,label})=>
        <Link key={label} prefetch={false} className="button secondary" aria-current={focus===value?'page':undefined}
          href={base+loanDeskSearch(after,value)}>{label}</Link>)}</nav>
      {focus&&<p className="hint">This filter checks only the records on this page. Other pages may contain matches.</p>}
      {!all?<><p role="status">This ledger page could not be verified. No loan records are shown.</p>
        <a className="button secondary" href={base+returnPage}>Retry this ledger page</a></>:rows.length ? <ul className={styles.items}>{rows.map((loan,index)=><li key={loan.id} className={styles.item}>
        <h3><Link prefetch={false} className="text-link" href={base+'/'+loan.id+returnPage}
          aria-label={linkLabels[index]! + ((labelCounts.get(comparableLabels[index]!) ?? 0) > 1 ? ', loan ' + (index + 1) + ' on this page' : '')}>
          {loan.title}</Link></h3>
        <LoanProjection loan={loan} schoolToday={schoolToday}/>
      </li>)}</ul> : <p>{focus==='open'?'No checked-out loans on this page.':
        focus==='returned'?'No returned loans on this page.':'No circulation records on this page.'}</p>}
      {all&&(after||more)&&<nav aria-label="Loan record pages" className="pagination">
        {after&&<Link prefetch={false} className="button secondary" href={base+loanDeskSearch(undefined,focus)}>First page</Link>}
        {more&&<Link prefetch={false} className="button secondary" href={base+loanDeskSearch(more,focus)}>Next page</Link>}
      </nav>}
    </section>
  </HomeworkFrame>;
}
