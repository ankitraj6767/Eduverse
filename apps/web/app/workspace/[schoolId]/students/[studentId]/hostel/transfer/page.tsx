import type {Metadata} from 'next';
import {notFound} from 'next/navigation';
import {ApiError} from '../../../../../../../lib/api';
import {academicView} from '../../../../../../../lib/academic-view';
import {HOSTEL_BED_PAGE,matchesReviewedStudent} from '../../../../../../../lib/hostel-allocation-staff-contracts';
import {transferBedPage,transferCurrent,transferEligibility} from '../../../../../../../lib/hostel-transfer-api';
import {differentHostelRoom,hostelTransferPath,hostelTransferQuery} from '../../../../../../../lib/hostel-transfer-contracts';
import {HomeworkFrame} from '../../../../homework/frame';
import styles from '../../../../homework/homework.module.css';
import {exactTransferAccess} from './access';
import {ReviewedHostelTransfer} from './form';

export const metadata:Metadata={title:'Review hostel room transfer',robots:{index:false,follow:false},referrer:'no-referrer'};
export const dynamic='force-dynamic';
const neutralRead=(error:unknown)=>{
  if(error instanceof ApiError&&[401,403].includes(error.status))throw error;
  return null;
};
export default async function HostelTransferReview({params,searchParams}:{
  params:Promise<{schoolId:string;studentId:string}>;searchParams:Promise<Record<string,string|string[]|undefined>>;
}){
  const {schoolId,studentId}=await params;
  const query=hostelTransferQuery.safeParse(await searchParams);
  if(!query.success)notFound();
  const {source,after,bed}=query.data;
  const {school,student,base,token}=await exactTransferAccess(schoolId,studentId);
  const context=await academicView(Promise.all([
    transferCurrent(token,school.id,student.id),transferEligibility(token,school.id,student.id),
  ]).catch(neutralRead));
  const current=context?.[0];
  const ready=current?.id===source&&context?.[1].eligible===true;
  const options=ready?await academicView(transferBedPage(token,school.id,after).catch(neutralRead)):null;
  if(ready&&options){
    const fresh=await exactTransferAccess(schoolId,studentId);
    if(fresh.token!==token||!matchesReviewedStudent(student,fresh.student))notFound();
  }
  const slice=options?.slice(0,HOSTEL_BED_PAGE)??[],rows=current?slice.filter(row=>differentHostelRoom(current,row)):[];
  const selected=rows.find(row=>row.bedId===bed),next=options&&options.length>HOSTEL_BED_PAGE?slice.at(-1)?.bedId:undefined;
  const href=(selection:{after?:string;bed?:string})=>hostelTransferPath(school.id,student.id,{source,...selection});
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} title="Review hostel room transfer" caption="Private staff boarding">
    <p><a className="text-link" href={base}>Back to current allocation</a></p>
    {!ready||!current?<p role="status">This exact source allocation cannot be verified for a transfer. Return to the current allocation.</p>:<>
      <section className={'panel '+styles.panel} aria-labelledby="hostel-transfer-choices">
        <h2 id="hostel-transfer-choices">Choose a bed in a different room</h2>
        {options===null?<><p role="alert">Could not verify available beds.</p><a href={href({after})}>Check this page again</a></>:
          !rows.length?<p>No beds in a different room were shown on this page.</p>:
          <ul className={styles.items}>{rows.map(row=><li className={styles.item} key={row.bedId}>
            <p>{row.buildingLabel} · {row.roomLabel} · {row.bedCode}</p>
            <a href={href({after,bed:row.bedId})} aria-current={selected?.bedId===row.bedId?true:undefined}>Review this transfer destination</a>
          </li>)}</ul>}
        {options!==null&&(after||next)&&<nav className="pagination" aria-label="Transfer bed pages">
          {after&&<a href={href({})}>First page</a>}{next&&<a href={href({after:next})}>Next page</a>}
        </nav>}
        {options!==null&&bed&&!selected&&<p role="status">The selected destination could not be verified on this page.</p>}
      </section>
      {selected&&<section className={'panel '+styles.panel} aria-labelledby="hostel-transfer-review">
        <h2 id="hostel-transfer-review">Review the exact transfer</h2>
        <ReviewedHostelTransfer key={source+':'+selected.bedId} school={school.id} student={student.id}
          learner={{displayName:student.displayName,studentNumber:student.studentNumber,revision:student.revision}}
          source={current} bed={selected} after={after} refreshHref={base}/>
      </section>}
    </>}
  </HomeworkFrame>;
}
