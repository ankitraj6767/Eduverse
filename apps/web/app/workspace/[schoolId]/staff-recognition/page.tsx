import type {Metadata} from 'next';
import {knownRecognitionPath,recognitionId,staffRecognitionPath} from '../../../../lib/staff-recognition-contracts';
import {HomeworkFrame} from '../homework/frame';
import styles from '../homework/homework.module.css';
import {staffRecognitionAccess} from '../students/[studentId]/recognition/access';

export const metadata:Metadata={title:'Find exact student recognition',robots:{index:false,follow:false}};
export const dynamic='force-dynamic';
export default async function KnownRecognition({params,searchParams}:{params:Promise<{schoolId:string}>;searchParams:Promise<{student?:string|string[]}>}){
  const {school}=await staffRecognitionAccess((await params).schoolId);
  const raw=(await searchParams).student;
  const student=recognitionId.safeParse(raw);
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} title="Staff student recognition" caption="Positive achievements">
    <p className="lead">Open recognition for one independently known student ID. This page does not search the student directory or open student records.</p>
    <section className="panel" aria-labelledby="known-student-title">
      <h2 id="known-student-title">Open exact student recognition</h2>
      <form action={knownRecognitionPath(school.id)} method="get" className={styles.form}>
        <label>Known student ID<input name="student" maxLength={36} required autoComplete="off" defaultValue={student.data}/></label>
        <button className="button secondary" type="submit">Check student ID</button>
      </form>
      {raw!==undefined&&!student.success&&<p role="alert">Enter an exact student UUID.</p>}
      {student.success&&<p><a href={staffRecognitionPath({schoolId:school.id,studentId:student.data})} className="button secondary">Open this student's recognition</a></p>}
    </section>
  </HomeworkFrame>;
}
