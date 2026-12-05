import type {Metadata} from 'next';
import {notFound} from 'next/navigation';
import {academicView,signedSchool} from '../../../../../../../lib/academic-view';
import {ApiError} from '../../../../../../../lib/api';
import {schoolIdSchema} from '../../../../../../../lib/contracts';
import {personalExams} from '../../../../../../../lib/personal-exam-api';
import {PERSONAL_EXAM_PAGE} from '../../../../../../../lib/personal-exam-contracts';
import {readOwnReleasedExamForPrint} from '../../../../../../../lib/personal-exam-result-api';
import {ownExamPrintQuery,ownExamPrintUrl,personalExamResultUrl,pointsText} from '../../../../../../../lib/personal-exam-result-contracts';
import {UnverifiedOwnExamPrint} from '../../../../../../../lib/personal-exam-print-response';
import {ownStudent} from '../../../../../../../lib/student-homework-api';
import {PrintOwnExamResult} from './controls';
import styles from './own-exam-print.module.css';

export const metadata:Metadata={title:'Print my released exam result',robots:{index:false,follow:false},referrer:'no-referrer'};
export const dynamic='force-dynamic';

export default async function OwnExamPrintPage({params,searchParams}:{
  params:Promise<{schoolId:string;examId:string}>;
  searchParams:Promise<Record<string,string|string[]|undefined>>;
}){
  const {schoolId,examId}=await params;
  const exam=schoolIdSchema.safeParse(examId);
  const input=ownExamPrintQuery.safeParse(await searchParams);
  if(!exam.success||!input.success)notFound();
  const {after,version}=input.data;
  const {school,token}=await signedSchool(schoolId);
  const back=personalExamResultUrl(school.id,exam.data,{view:'self',after});
  const retry=version===undefined?null:ownExamPrintUrl(school.id,exam.data,version,after);
  const current=await academicView((async()=>{
    // The private own result endpoint still authorizes current own/account linkage.
    // The route never uses a returned learner name as evidence of result identity.
    await ownStudent(token,school.id);
    const visible=(await personalExams(token,school.id,after)).slice(0,PERSONAL_EXAM_PAGE).find(row=>row.id===exam.data);
    if(!visible)notFound();
    // Old bookmarks did not carry a reviewed version. They cannot open a printable result.
    if(version===undefined)return {kind:'select-current'} as const;
    const result=await readOwnReleasedExamForPrint(token,school.id,visible.id);
    if(!result)return {kind:'not-released'} as const;
    if(result.version!==version)return {kind:'version-mismatch'} as const;
    return {kind:'current',visible,result} as const;
  })()).catch((error:unknown)=>{
    if(error instanceof UnverifiedOwnExamPrint||error instanceof ApiError&&[429,500,502,503,504].includes(error.status)||
      error instanceof DOMException&&error.name==='TimeoutError')return {kind:'unverified'} as const;
    throw error;
  });

  return <main className={styles.page}>
    <h1>Print my released exam result</h1>
    <nav className={styles.actions} aria-label="Private exam print controls">
      <a className="button secondary" href={back}>Back to my exam result</a>
      {current.kind==='current'&&<PrintOwnExamResult/>}
    </nav>
    {current.kind==='current'? <article className="panel" aria-labelledby="own-exam-print-heading">
      <p>{school.displayName}</p>
      <h2 id="own-exam-print-heading">{current.visible.title}</h2>
      <p>{current.visible.subjectLabel} · <time dateTime={current.visible.examOn}>{current.visible.examOn}</time></p>
      <dl>
        <dt>Released version</dt><dd>{current.result.version}</dd>
        <dt>Status</dt><dd>{current.result.status==='SCORED'?'Scored':current.result.status==='ABSENT'?'Absent':'Exempt'}</dd>
        {current.result.status==='SCORED'&&current.result.points!==null&&<>
          <dt>Points</dt><dd>{pointsText(current.result.points)} out of {pointsText(current.result.maximumPoints)}</dd>
          {current.result.gradeLabel&&<><dt>Grade</dt><dd>{current.result.gradeLabel}</dd></>}
        </>}
      </dl>
      <p>Private copy of the result currently released by your school. This is not an official transcript.</p>
    </article> : <section className="panel" aria-labelledby="own-exam-print-unavailable">
      <h2 id="own-exam-print-unavailable">No result was opened</h2>
      <p role="status">{current.kind==='unverified'?'This released result could not be verified.':
        current.kind==='version-mismatch'?'This print link does not match the result currently released by your school. Review your current result before printing.':
          current.kind==='select-current'?'Review your current released result before opening a print view.':'No released result is available to print.'}</p>
      {current.kind==='unverified'&&retry&&<a className="button secondary" href={retry}>Check this exact result again</a>}
    </section>}
  </main>;
}
