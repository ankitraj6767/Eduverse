import type {Metadata} from 'next';
import {notFound} from 'next/navigation';
import {academicView} from '../../../../../../../lib/academic-view';
import {ApiError} from '../../../../../../../lib/api';
import {currentHostelAllocation} from '../../../../../../../lib/hostel-allocation-staff-api';
import {currentHostelAllocationState,hostelAllocationCheckPath,hostelAllocationCheckQuery} from '../../../../../../../lib/hostel-allocation-staff-contracts';
import {HomeworkFrame} from '../../../../homework/frame';
import styles from '../../../../homework/homework.module.css';
import {exactHostelStudent} from '../access';

export const metadata:Metadata={title:'Check current hostel allocation',robots:{index:false,follow:false},referrer:'no-referrer'};
export const dynamic='force-dynamic';

const status={
  none:'No current allocation was returned for this student.',
  'reviewed-active':'The reviewed allocation is still active.',
  'reviewed-bed-active':'The student’s current allocation is to the bed you reviewed.',
  'different-active':'A different allocation is now active for this student.',
};

export default async function CheckStudentHostelAllocation({params,searchParams}:{
  params:Promise<{schoolId:string;studentId:string}>;searchParams:Promise<Record<string,string|string[]|undefined>>;
}){
  const {schoolId,studentId}=await params;
  const selection=hostelAllocationCheckQuery.safeParse(await searchParams);
  if(!selection.success)notFound();
  const {school,student,token,base}=await exactHostelStudent(schoolId,studentId);
  const read=await academicView(currentHostelAllocation(token,school.id,student.id).then(current=>({current})).catch((error:unknown)=>{
    if(error instanceof ApiError&&(error.status===401||error.status===403))throw error;
    return null;
  }));
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName}
    title="Check current hostel allocation" caption="Private staff boarding">
    <p><a className="text-link" href={base}>Back to this student’s hostel allocation</a></p>
    <section className={'panel '+styles.panel} aria-labelledby="hostel-allocation-check">
      <h2 id="hostel-allocation-check">{student.displayName} ({student.studentNumber})</h2>
      {read?<>
        <p role="status">{status[currentHostelAllocationState(selection.data,read.current)]}</p>
        {read.current&&<>
          <p>{read.current.buildingLabel} · {read.current.roomLabel} · {read.current.bedCode}</p>
          <p>Allocated <time dateTime={read.current.allocatedOn}>{read.current.allocatedOn}</time> (school local).</p>
        </>}
      </>:<>
        <p role="status">The current allocation could not be checked. Its status is unknown.</p>
        <p><a className="button secondary" href={hostelAllocationCheckPath(school.id,student.id,selection.data)}>Check the current allocation again</a></p>
      </>}
      <p className="hint">This is only a check of the student’s current allocation. It does not establish whether your earlier request succeeded. No request was resent.</p>
    </section>
  </HomeworkFrame>;
}
