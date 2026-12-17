import type {Metadata} from 'next';
import {notFound} from 'next/navigation';
import {academicView} from '../../../../../../../lib/academic-view';
import {ApiError} from '../../../../../../../lib/api';
import {readApprovedSports} from '../../../../../../../lib/staff-recognition-api';
import {recognitionId,recognitionScope,staffRecognitionPath} from '../../../../../../../lib/staff-recognition-contracts';
import {approvedSportsPath,IncompleteApprovedSports} from '../../../../../../../lib/staff-approved-sports';
import {HomeworkFrame} from '../../../../homework/frame';
import styles from '../../../../homework/homework.module.css';
import {staffRecognitionAccess} from '../access';

export const metadata:Metadata={title:'Approved sports achievements',robots:{index:false,follow:false},referrer:'no-referrer'};
export const dynamic='force-dynamic';
export default async function ApprovedSports({params,searchParams}:{
  params:Promise<{schoolId:string;studentId:string}>;searchParams:Promise<Record<string,string|string[]|undefined>>;
}){
  const scope=recognitionScope.safeParse(await params);
  const filters=await searchParams;
  const after=recognitionId.optional().safeParse(filters.after);
  if(!scope.success||!after.success||Object.keys(filters).some(key=>key!=='after'))notFound();
  const {school,token,grants}=await staffRecognitionAccess(scope.data.schoolId,'canRead');
  if(!grants.canPublish)notFound();
  const page=await academicView(readApprovedSports(token,scope.data,after.data)).catch((error:unknown)=>{
    if(error instanceof IncompleteApprovedSports||(error instanceof ApiError&&[429,502,503,504].includes(error.status))||
      (error instanceof DOMException&&error.name==='TimeoutError'))return null;
    throw error;
  });
  const first=approvedSportsPath(scope.data);
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} title="Approved sports achievements" caption="Exact student recognition">
    <p><a href={staffRecognitionPath(scope.data)}>Back to this student’s recognition</a></p>
    <p>Only approved sports achievements for this exact learner are shown. Opening a review does not release anything. The review rechecks current permission, placement and separation from the author and reviewer.</p>
    {page===null?<><p role="alert">This approved sports page could not be verified. No achievements are shown.</p>
      <p><a href={approvedSportsPath(scope.data,after.data)}>Check this exact page again</a></p></>:
      <section className="panel" aria-labelledby="approved-sports-page">
        <h2 id="approved-sports-page">Approved sports achievements on this page</h2>
        {page.visible.length?<ul className={styles.items}>{page.visible.map(row=><li className={styles.item} key={row.id}>
          <strong>{row.title}</strong><p>Recorded <time dateTime={row.recordedOn}>{row.recordedOn}</time></p>
          <a href={staffRecognitionPath(scope.data,row.id)} target="_blank" rel="noopener noreferrer">Open exact recognition review (new tab)</a>
        </li>)}</ul>:<p>No approved sports achievements were returned on this page.</p>}
        {(after.data||page.next)&&<nav className="pagination" aria-label="Approved sports pages">
          {after.data&&<a href={first}>First page</a>}
          {page.next&&<a href={approvedSportsPath(scope.data,page.next)}>Next page</a>}
        </nav>}
      </section>}
  </HomeworkFrame>;
}
