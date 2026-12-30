import type {Metadata} from 'next';
import {notFound} from 'next/navigation';
import {academicView} from '../../../../../../lib/academic-view';
import {readRecognitionDraftContext,readRecognitionList} from '../../../../../../lib/staff-recognition-api';
import {knownRecognitionPath,RECOGNITION_PAGE,recognitionId,recognitionKindLabel,recognitionScope,recognitionStateLabel,recognitionTransitions,
  staffRecognitionPath} from '../../../../../../lib/staff-recognition-contracts';
import {approvedSportsPath} from '../../../../../../lib/staff-approved-sports';
import {STUDENT_READ} from '../../../../../../lib/student-record-contracts';
import {HomeworkFrame} from '../../../homework/frame';
import styles from '../../../homework/homework.module.css';
import {staffRecognitionAccess} from './access';
import {RecognitionDraftForm,RecognitionStateForm} from './forms';

export const metadata:Metadata={title:'Private student recognition',robots:{index:false,follow:false}};
export const dynamic='force-dynamic';
export default async function StudentRecognition({params,searchParams}:{
  params:Promise<{schoolId:string;studentId:string}>;searchParams:Promise<{after?:string|string[]}>}){
  const scope=recognitionScope.safeParse(await params);
  if(!scope.success)notFound();
  const {school,token,caps,grants}=await staffRecognitionAccess(scope.data.schoolId);
  const after=recognitionId.optional().safeParse((await searchParams).after);
  if(grants.canRead&&!after.success)notFound();
  const [list,draft]=await Promise.all([
    grants.canRead?academicView(readRecognitionList(token,scope.data,after.data)):[],
    grants.canDraft?academicView(readRecognitionDraftContext(token,scope.data)):null,
  ]);
  const visible=list.slice(0,RECOGNITION_PAGE),last=visible.at(-1),choices=recognitionTransitions(grants,null,null);
  const path=staffRecognitionPath(scope.data);
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} title="Private student recognition" caption="Positive achievements">
    <p className="lead">Recognition is limited to this exact student ID: {scope.data.studentId}. It is for positive achievements only. It does not affect marks, behaviour records, rankings, or certificates.</p>
    <p>A different staff member reviews the draft. A third distinct staff member must release it privately. Nothing is sent outside Eduverse.</p>
    <p><a href={knownRecognitionPath(school.id)}>Open another known student</a>
      {school.permissions.includes(STUDENT_READ)&&<> · <a href={'/workspace/'+school.id+'/students/'+scope.data.studentId}>Back to the student record</a></>}</p>
    {grants.canRead&&grants.canPublish&&<p><a href={approvedSportsPath(scope.data)}>Find approved sports achievements</a></p>}
    {grants.canRead&&<section className="panel" aria-labelledby="student-honours">
      <h2 id="student-honours">Recognition for this exact student</h2>
      {visible.length?<ul className={styles.items}>{visible.map(row=><li className={styles.item} key={row.id}>
        <a href={staffRecognitionPath(scope.data,row.id,after.data)}>{row.title}</a>
        <p>{recognitionKindLabel[row.kind]} · {recognitionStateLabel[row.state]} · {row.recordedOn}</p>
      </li>)}</ul>:<p>No recognition records on this page.</p>}
      {(after.data||(last&&list.length>RECOGNITION_PAGE))&&<nav className="pagination" aria-label="Recognition pages">
        {after.data&&<a href={path}>First page</a>}
        {last&&list.length>RECOGNITION_PAGE&&<a href={staffRecognitionPath(scope.data,undefined,last.id)}>Next page</a>}
      </nav>}
    </section>}
    {draft&&<section className="panel" aria-labelledby="draft-recognition">
      <h2 id="draft-recognition">Draft positive recognition</h2>
      <p><a href={path+'/reviewed'}>Review a new exact recognition draft</a></p>
      {draft.placements.length?<RecognitionDraftForm scope={scope.data} placements={draft.placements} guidance={caps.titleGuidance}
        schoolToday={caps.schoolToday} canRead={grants.canRead}/>:<p>No current academic placement is available for this exact student.</p>}
    </section>}
    {!grants.canRead&&choices.length>0&&<section className="panel" aria-labelledby="known-recognition">
      <h2 id="known-recognition">Review a known recognition change</h2><RecognitionStateForm scope={scope.data} prior={null} choices={choices}/>
    </section>}
  </HomeworkFrame>;
}
