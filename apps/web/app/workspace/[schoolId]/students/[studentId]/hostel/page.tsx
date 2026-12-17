import type {Metadata} from 'next';
import {notFound} from 'next/navigation';
import {academicView} from '../../../../../../lib/academic-view';
import {ApiError} from '../../../../../../lib/api';
import {IncompleteCurrentHostelAllocation,IncompleteHostelBedPage,availableHostelBeds,currentHostelAllocationForPage,hostelStudentEligibility} from '../../../../../../lib/hostel-allocation-staff-api';
import {HOSTEL_BED_PAGE,hostelStaffAllocationQuery,staffHostelAllocationPath} from '../../../../../../lib/hostel-allocation-staff-contracts';
import {HOSTEL_ATTENDANCE_READ,roomRollCallPath,roomRollCallScope} from '../../../../../../lib/hostel-attendance-contracts';
import {HOSTEL_READ,hostelInventoryPath} from '../../../../../../lib/hostel-inventory-contracts';
import {hostelTransferPath} from '../../../../../../lib/hostel-transfer-contracts';
import {HomeworkFrame} from '../../../homework/frame';
import styles from '../../../homework/homework.module.css';
import {exactHostelStudent} from './access';
import {ReviewedHostelBed} from './forms';

export const metadata:Metadata={title:'Student hostel allocation',robots:{index:false,follow:false}};
export const dynamic='force-dynamic';
export default async function StudentHostelAllocation({params,searchParams}:{
  params:Promise<{schoolId:string;studentId:string}>; searchParams:Promise<Record<string,string|string[]|undefined>>;
}){
  const {schoolId,studentId}=await params;
  const filter=hostelStaffAllocationQuery.safeParse(await searchParams);
  if(!filter.success)notFound();
  const {school,student,token,base}=await exactHostelStudent(schoolId,studentId);
  const {after,bed}=filter.data;
  const allocation=await academicView(currentHostelAllocationForPage(token,school.id,student.id)).catch((error:unknown)=>{
    if(error instanceof IncompleteCurrentHostelAllocation)return null;
    throw error;
  });
  if(!allocation)return <HomeworkFrame schoolId={school.id} schoolName={school.displayName}
    title="Student hostel allocation" caption="Private staff boarding">
    <nav className="workspace-tools" aria-label="Hostel allocation navigation">
      <a className="button secondary" href={'/workspace/'+school.id+'/students/'+student.id}>Back to student record</a>
    </nav>
    <section className={'panel '+styles.panel} aria-labelledby="boarding-current-unverified">
      <h2 id="boarding-current-unverified">Current allocation not verified</h2>
      <p role="status">The current allocation could not be verified. Its status is unknown.</p>
      <p><a className="button secondary" href={staffHostelAllocationPath(school.id,student.id,{after,bed})}>Retry this exact allocation</a></p>
    </section>
  </HomeworkFrame>;
  const {current,canLinkInventory:verifiedRoomLinkBasis}=allocation;
  const inventoryHref=current&&verifiedRoomLinkBasis&&school.permissions.includes(HOSTEL_READ)
    ? hostelInventoryPath(school.id,[current.buildingId,current.roomId,current.bedId]) : null;
  const room=current&&verifiedRoomLinkBasis&&school.permissions.includes(HOSTEL_ATTENDANCE_READ)
    ? roomRollCallScope.safeParse({school:school.id,building:current.buildingId,room:current.roomId}) : null;
  const recordedRoomHistoryHref=room?.success?roomRollCallPath(room.data,{mode:'history'}):null;
  const {eligible}=await academicView(hostelStudentEligibility(token,school.id,student.id));
  const showOptions=!current&&eligible;
  const options=showOptions?await academicView(availableHostelBeds(token,school.id,after).catch((error:unknown)=>{
    if(error instanceof IncompleteHostelBedPage||
      (error instanceof ApiError&&[429,502,503,504].includes(error.status))||
      (error instanceof DOMException&&error.name==='TimeoutError'))return null;
    throw error;
  })):[];
  const rows=options?.slice(0,HOSTEL_BED_PAGE)??[],next=options&&options.length>HOSTEL_BED_PAGE&&rows.at(-1)?.bedId;
  const selected=bed?rows.find(row=>row.bedId===bed):undefined;
  const {displayName,studentNumber,revision}=student;
  const context={school:school.id,student:student.id,learner:{displayName,studentNumber,revision},url:base};
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} title="Student hostel allocation" caption="Private staff boarding">
    <nav className="workspace-tools" aria-label="Hostel allocation navigation">
      <a className="button secondary" href={'/workspace/'+school.id+'/students/'+student.id}>Back to student record</a>
      <a className="button secondary" href={base}>Refresh exact allocation</a>
    </nav>
    <p className="lead">Manage the active hostel bed for {student.displayName} only. No room roster or other resident details are shown.</p>
    <section className={'panel '+styles.panel} aria-labelledby="boarding-current">
      <h2 id="boarding-current">Current allocation</h2>
      {current?<>
        <p>{current.buildingLabel} · {current.roomLabel} · {current.bedCode}</p>
        <p>Allocated <time dateTime={current.allocatedOn}>{current.allocatedOn}</time> (school local).</p>
        {inventoryHref&&<p><a className="button secondary" href={inventoryHref} referrerPolicy="no-referrer">
          View assigned bed in inventory</a></p>}
        {recordedRoomHistoryHref&&<p><a className="button secondary" href={recordedRoomHistoryHref}
          referrerPolicy="no-referrer">Open recorded attendance for this room</a></p>}
        {!eligible&&<p>This student is not eligible for a new allocation. You may still release this exact allocation.</p>}
        {eligible&&<p><a className="button secondary" href={hostelTransferPath(school.id,student.id,{source:current.id})}
          referrerPolicy="no-referrer">Review a room transfer</a></p>}
        <details className="attendance-roster">
          <summary>Review release</summary>
          <ReviewedHostelBed key={current.id} {...context} mode="release" bed={current}/>
        </details>
      </>:<p>No active hostel allocation for this student.</p>}
      {!current&&!eligible&&<p>A current academic placement is required before allocating a bed. No available beds were opened.</p>}
    </section>
    {showOptions&&<section className={'panel '+styles.panel} aria-labelledby="boarding-choices">
      <h2 id="boarding-choices">Available beds</h2>
      {options===null?<>
        <p role="alert">Could not verify the available beds on this page.</p>
        <p><a href={staffHostelAllocationPath(school.id,student.id,{after})}>Retry this available-bed page</a></p>
      </>:rows.length?<ul className={styles.items}>{rows.map(row=><li key={row.bedId} className={styles.item}>
        <p>{row.buildingLabel} · {row.roomLabel} · {row.bedCode}</p>
        <a aria-current={row.bedId===selected?.bedId?true:undefined}
          aria-label={'Review bed '+row.buildingLabel+' · '+row.roomLabel+' · '+row.bedCode}
          href={staffHostelAllocationPath(school.id,student.id,{after,bed:row.bedId})}>Review this bed</a>
      </li>)}</ul>:<p>No available beds on this page.</p>}
      {options!==null&&(after||next)&&<nav className="pagination" aria-label="Available bed pages">
        {after&&<a href={base}>First page</a>}
        {next&&<a href={staffHostelAllocationPath(school.id,student.id,{after:next})}>Next page</a>}
      </nav>}
      {options!==null&&bed&&!selected&&<p role="status">This selected bed is no longer shown as available on this page.</p>}
    </section>}
    {showOptions&&selected&&<section className={'panel '+styles.panel} aria-labelledby="boarding-review">
      <h2 id="boarding-review">Review this exact allocation</h2>
      <ReviewedHostelBed key={selected.bedId} {...context} mode="allocate" bed={selected} after={after}/>
    </section>}
  </HomeworkFrame>;
}
