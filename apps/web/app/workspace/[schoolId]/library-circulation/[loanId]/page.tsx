import type {Metadata} from 'next';
import Link from 'next/link';
import {notFound} from 'next/navigation';
import {academicView} from '../../../../../lib/academic-view';
import {ApiError} from '../../../../../lib/api';
import {schoolLibraryLoan} from '../../../../../lib/library-circulation-api';
import {circulationId} from '../../../../../lib/library-circulation-contracts';
import {isLoanDeskFocus,loanDeskSearch} from '../../../../../lib/library-circulation-desk';
import {LIBRARY_MANAGE,LIBRARY_READ} from '../../../../../lib/staff-library-contracts';
import {HomeworkFrame} from '../../homework/frame';
import styles from '../../homework/homework.module.css';
import {circulationAccess} from '../access';
import {LoanProjection} from '../loan-view';
import {ReturnLoanForm} from './return-form';

export const metadata:Metadata = {title:'Library loan detail',robots:{index:false,follow:false}};
export const dynamic = 'force-dynamic';
export default async function CirculationLoan({params,searchParams}: {
  params:Promise<{schoolId:string;loanId:string}>;
  searchParams:Promise<{after?:string|string[];focus?:string|string[]}>;
}) {
  const ids = await params;
  const id = circulationId.safeParse(ids.loanId);
  if (!id.success) notFound();
  const {token,school,canIssue,base,schoolToday} = await circulationAccess(ids.schoolId);
  const query=await searchParams;
  const after=circulationId.safeParse(query.after);
  // The list is ordered by loan ID. A return hint never selects or authorizes this loan.
  const desk=loanDeskSearch(after.success&&after.data<id.data?after.data:undefined,
    isLoanDeskFocus(query.focus)?query.focus:undefined);
  const back=base+desk;
  const loan=await academicView(schoolLibraryLoan(token,school.id,id.data)).catch((cause:unknown)=>{
    if((cause instanceof ApiError&&(cause.status===429||cause.status>=500&&cause.status<600))||
      (cause instanceof DOMException&&['TimeoutError','AbortError'].includes(cause.name))||
      (cause instanceof TypeError&&cause.message==='fetch failed'&&cause.cause instanceof Error))return null;
    throw cause;
  });
  if(!loan)return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} title="Library loan detail" caption="Staff circulation">
    <Link prefetch={false} className="text-link" href={back}>Back to circulation</Link>
    <section className={'panel attendance-roster '+styles.panel} aria-labelledby="loan-unavailable">
      <h2 id="loan-unavailable">Loan details unavailable</h2>
      <p role="status">The current loan status could not be checked. No loan details are shown. This check did not record a return.</p>
      <a className="button secondary" href={base+'/'+id.data+desk}>Retry this exact loan</a>
    </section>
  </HomeworkFrame>;
  const canReadCatalogue=school.permissions.includes(LIBRARY_READ)||school.permissions.includes(LIBRARY_MANAGE);
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} title={loan.title} caption="Staff circulation">
    <Link prefetch={false} className="text-link" href={back}>Back to circulation</Link>
    <section className={'panel attendance-roster '+styles.panel} aria-labelledby="loan-record">
      <h2 id="loan-record">Exact loan record</h2>
      <LoanProjection loan={loan} schoolToday={schoolToday}/>
      {canReadCatalogue && <p><Link prefetch={false} className="text-link" href={'/workspace/'+school.id+'/library/'+loan.bookId}>
        View book record and physical copies
      </Link></p>}
      {canIssue && !loan.returnedOn && <ReturnLoanForm key={loan.id} school={school.id} loan={loan.id}
        accessionCode={loan.accessionCode} borrower={loan.studentName} checkHref={base+'/'+id.data+desk}/>}
    </section>
  </HomeworkFrame>;
}
