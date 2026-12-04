import type {Metadata} from 'next';
import Link from 'next/link';
import {notFound} from 'next/navigation';
import {academicView} from '../../../../../../lib/academic-view';
import {schoolIdSchema} from '../../../../../../lib/contracts';
import {openStaffCopyLoan,readStaffCurrentCopyLoan,staffCopyLoanPath,staffCopyLoanQuery,staffCopyOrigin}
  from '../../../../../../lib/staff-copy-loan-handoff';
import {HomeworkFrame} from '../../../homework/frame';
import {circulationAccess} from '../../../library-circulation/access';
import {RevalidatePrivatePage} from '../../../my-report-cards/print-controls';
import {libraryAccess} from '../../access';

export const metadata:Metadata={title:'Check recorded copy loan',robots:{index:false,follow:false},referrer:'no-referrer'};
export const dynamic='force-dynamic';

export default async function StaffCopyLoanHandoff({params,searchParams}:{
  params:Promise<{schoolId:string;bookId:string}>;
  searchParams:Promise<Record<string,string|string[]|undefined>>;
}){
  const route=await params,book=schoolIdSchema.safeParse(route.bookId);
  const query=staffCopyLoanQuery.safeParse(await searchParams);
  if(!book.success||!query.success)notFound();
  const catalogue=await libraryAccess(route.schoolId);
  const selected=await openStaffCopyLoan(query.data.selection,catalogue.token,catalogue.school.id,book.data);
  if(!selected)notFound();
  const circulation=await circulationAccess(route.schoolId);
  if(circulation.school.id!==catalogue.school.id||circulation.token!==catalogue.token)notFound();
  const school=catalogue.school;
  const pointer=await academicView(readStaffCurrentCopyLoan(circulation.token,school.id,book.data,selected.copy));
  const back=staffCopyOrigin(school.id,book.data,selected.after);
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} title="Check recorded copy loan" caption="Staff circulation">
    <RevalidatePrivatePage />
    <p><Link href={back} prefetch={false}>Back to this copy page</Link></p>
    <section className="panel" aria-labelledby="copy-loan-status">
      <h2 id="copy-loan-status">Recorded loan for this copy</h2>
      {pointer?<><p role="status">An unreturned loan was recorded when checked. Open the loan record for its current details.</p>
        <p><Link href={circulation.base+'/'+pointer.loanId} prefetch={false}>Open this exact loan record</Link></p></>:
        <><p role="status">The recorded loan for this copy could not be verified. This does not establish whether the copy is available.</p>
          <p><Link href={staffCopyLoanPath(school.id,book.data,query.data.selection)} prefetch={false}>Check this copy again</Link></p></>}
    </section>
  </HomeworkFrame>;
}
