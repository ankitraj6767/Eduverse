import type {Metadata} from 'next';
import {notFound} from 'next/navigation';
import {academicView,signedSchool} from '../../../../../../../../../lib/academic-view';
import {key} from '../../../../../../../../../lib/auth';
import {getReleasedReportSources} from '../../../../../../../../../lib/report-card-source-review-api';
import {attendanceSourceMessages,canReviewReleasedReportSources,examSourceMessages,releasedReportReviewPath,releasedReportScope,reportSourceQuery}
  from '../../../../../../../../../lib/report-card-source-review-contracts';
import {openReportSourceReview} from '../../../../../../../../../lib/report-card-source-review-ticket';
import {HomeworkFrame} from '../../../../../../homework/frame';
import {RevalidatePrivatePage} from '../../../../../../my-report-cards/print-controls';
import styles from './sources.module.css';

export const metadata:Metadata={title:'Released report source review',robots:{index:false,follow:false},referrer:'no-referrer'};
export const dynamic='force-dynamic';

export default async function ReleasedSourceReviewPage({params,searchParams}:{
  params:Promise<{schoolId:string;yearId:string;termId:string;studentId:string}>;
  searchParams:Promise<Record<string,string|string[]|undefined>>;
}){
  const scope=releasedReportScope.safeParse(await params), query=reportSourceQuery.safeParse(await searchParams);
  if(!scope.success||!query.success)notFound();
  const {school,token}=await signedSchool(scope.data.schoolId);
  if(!canReviewReleasedReportSources(school.permissions))notFound();
  const selected=await openReportSourceReview(key(),token,scope.data,query.data.review);
  if(!selected)notFound();
  const sources=await academicView(getReleasedReportSources(token,selected));
  const exams=examSourceMessages[sources.examSources],attendance=attendanceSourceMessages[sources.attendanceSources];
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Private school reporting" title="Released report source review">
    <RevalidatePrivatePage/>
    <p><a className="text-link" href={releasedReportReviewPath(scope.data)}>Back to exact report review</a></p>
    <h2>Released version {sources.version}</h2>
    <p>This read-only check covers only captured source references for this version. It does not establish report or full-term currentness,
      change the report, or make a delivery decision.</p>
    <div className={styles.sources}>
      <section className="panel" aria-labelledby="released-exam-sources">
        <h2 id="released-exam-sources">Exam source references</h2>
        <p><strong>{exams.label}</strong></p><p>{exams.detail}</p>
      </section>
      <section className="panel" aria-labelledby="released-attendance-sources">
        <h2 id="released-attendance-sources">Attendance source review</h2>
        <p><strong>{attendance.label}</strong></p><p>{attendance.detail}</p>
      </section>
    </div>
  </HomeworkFrame>;
}
