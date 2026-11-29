import type {Metadata} from 'next';
import Link from 'next/link';
import {notFound,redirect} from 'next/navigation';
import {ApiError} from '../../../../../../lib/api';
import {loadBatchPage,proveAttendanceBatch} from '../../../../../../lib/attendance-batch-api';
import {attendanceBatchContext,attendanceBatchQuery,attendanceBatchUrl} from '../../../../../../lib/attendance-batch-contracts';
import {reviewedAttendanceUrl} from '../../../../../../lib/reviewed-attendance-contracts';
import {requireReviewedAttendance} from '../../../../../../lib/reviewed-attendance-api';
import {reviewedAttendanceSession} from '../../../../../../lib/reviewed-attendance-session';
import {EduverseMark} from '../../../../../mark';
import {RevalidatePrivatePage} from '../../../my-report-cards/print-controls';
import {ReviewedAttendanceEditor} from './editor';

export const metadata:Metadata={title:'Receipt-enabled batch attendance',robots:{index:false,follow:false},referrer:'no-referrer'};
export const dynamic='force-dynamic';

export default async function ReviewedAttendancePage({params,searchParams}:{
  params:Promise<{schoolId:string}>;
  searchParams:Promise<Record<string,string|string[]|undefined>>;
}) {
  const query=attendanceBatchQuery.safeParse(await searchParams);
  if(!query.success)notFound();
  const {year,class:classId,date,after,view}=query.data;
  const scope=attendanceBatchContext.safeParse({...(await params),yearId:year,classId,date,after:after??'',view});
  if(!scope.success)notFound();
  const session=await reviewedAttendanceSession();
  if(!session)redirect('/workspace');
  const proof=await proveAttendanceBatch(session.token,scope.data).catch((cause:unknown)=>{
    if(cause instanceof ApiError&&cause.status===401)redirect('/workspace');
    if(cause instanceof ApiError&&[400,403,404].includes(cause.status))notFound();
    throw cause;
  });
  await requireReviewedAttendance(session.token,scope.data).catch(()=>notFound());
  const snapshot=await loadBatchPage(session.token,scope.data).catch((cause:unknown)=>{
    if(cause instanceof ApiError&&cause.status===401)redirect('/workspace');
    if(cause instanceof ApiError&&[400,403,404].includes(cause.status))notFound();
    throw cause;
  });
  return <div className="page-shell">
    <RevalidatePrivatePage/>
    <header className="masthead"><Link className="wordmark" href="/"><EduverseMark/>Eduverse</Link>
      <form action="/auth/logout" method="post"><button className="button secondary" type="submit">Sign out</button></form>
    </header>
    <main id="content" tabIndex={-1} className="workspace-main">
      <nav aria-label="Breadcrumb" className="breadcrumb"><Link href="/workspace">School workspaces</Link>
        <span aria-hidden="true">/</span><Link href={'/workspace/'+scope.data.schoolId}>{proof.schoolName}</Link>
        <span aria-hidden="true">/</span><a href={attendanceBatchUrl(scope.data,view,after)}>Classic batch attendance</a>
      </nav>
      <p className="eyebrow">{proof.yearLabel} · {proof.classLabel} · Section {proof.section}</p>
      <h1>Receipt-enabled batch attendance</h1>
      <p>Attendance date: <time dateTime={date}>{date}</time> (school local).</p>
      <ReviewedAttendanceEditor key={reviewedAttendanceUrl(scope.data)} context={scope.data} snapshot={snapshot} canRequestCorrection={proof.canRequestCorrection}/>
    </main>
  </div>;
}
