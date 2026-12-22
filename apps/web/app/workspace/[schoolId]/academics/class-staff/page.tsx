import type {Metadata} from 'next';
import {notFound,redirect} from 'next/navigation';
import {academicView,signedSchool} from '../../../../../lib/academic-view';
import {academicClasses,academicYears,ApiError} from '../../../../../lib/api';
import {key} from '../../../../../lib/auth';
import {canInspectClassStaff,classStaffPath,classStaffQuery,classStaffScope} from '../../../../../lib/class-staff-inspection-contracts';
import {openClassStaffCursor,sealClassStaffCursor} from '../../../../../lib/class-staff-inspection-ticket';
import {readClassStaffPage} from '../../../../../lib/class-staff-inspection-api';
import {HomeworkFrame} from '../../homework/frame';
import {RevalidatePrivatePage} from '../../my-report-cards/print-controls';
import {KnownClassStaffForm} from './form';
import {ReviewedClassStaffForm,KnownClassStaffOperationForm} from './reviewed-form';

export const metadata:Metadata={title:'Inspect class staff assignments',robots:{index:false,follow:false},referrer:'same-origin'};
export const dynamic='force-dynamic';

export default async function ClassStaffInspectionPage({params,searchParams}:{
  params:Promise<{schoolId:string}>;searchParams:Promise<Record<string,string|string[]|undefined>>;
}){
  const query=classStaffQuery.safeParse(await searchParams);
  if(!query.success)notFound();
  const {school,token}=await signedSchool((await params).schoolId);
  if(!canInspectClassStaff(school.permissions))notFound();
  const scope=classStaffScope.parse({school:school.id,year:query.data.year,cls:query.data.class});
  const after=query.data.cursor?await openClassStaffCursor(key(),token,scope,query.data.cursor):undefined;
  if(after===null)notFound();
  const matchedYears=(await academicView(academicYears(token,school.id))).filter(row=>row.id===scope.year);
  if(matchedYears.length!==1)notFound();
  const year=matchedYears[0];
  const matchedClasses=(await academicView(academicClasses(token,school.id,year.id)))
    .filter(row=>row.id===scope.cls&&row.yearId===year.id);
  if(matchedClasses.length!==1)notFound();
  const selected=matchedClasses[0];
  const page=await readClassStaffPage(token,scope,after).catch((cause:unknown)=>{
    if(cause instanceof ApiError&&cause.status===401)redirect('/workspace');
    return null;
  });
  const next=page?.next?await sealClassStaffCursor(key(),token,scope,page.next):undefined;
  const back='/workspace/'+school.id+'/academics?'+new URLSearchParams({year:scope.year});
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} title="Inspect class staff assignments" caption="Private academic staff view">
    <RevalidatePrivatePage/>
    <p><a className="text-link" href={back}>Back to academic classes</a></p>
    {!page?<section className="panel"><h2>Current assignments unavailable</h2>
      <p role="status">The class staff assignments could not be verified. No assignment details are shown.</p>
      <a className="button secondary" href={classStaffPath(scope)}>Check current assignments again</a>
    </section>:<>
      <section className="panel" aria-labelledby="recorded-class-staff">
        <h2 id="recorded-class-staff">{selected.label} · {selected.section}</h2>
        <p>{year.label}. Recorded active-member assignments only. The marking flag does not establish effective attendance authority.</p>
        {page.shown.length?<ul className="academic-list">{page.shown.map(row=><li key={row.subject}>
          <div style={{minWidth:0,overflowWrap:'anywhere'}}><bdi>Account identifier: {row.subject}</bdi><p>Stored attendance marking flag: {row.canMarkAttendance?'Yes':'No'}</p></div>
        </li>)}</ul>:<p>{after?'No more recorded assignments on this page.':'No active-member assignments are recorded for this class.'}</p>}
        <nav className="pagination" aria-label="Class staff assignment pages">
          {after&&<a className="button secondary" href={classStaffPath(scope)}>First page</a>}
          {next&&<a className="button secondary" href={classStaffPath(scope,next)}>Next page</a>}
          <a className="text-link" href={classStaffPath(scope,query.data.cursor)}>Refresh current page</a>
        </nav>
      </section>
      <KnownClassStaffForm key={scope.school+':'+scope.year+':'+scope.cls+':'+(query.data.cursor??'first')} scope={scope}/>
      <ReviewedClassStaffForm key={scope.school+':'+scope.year+':'+scope.cls+':reviewed'} scope={scope}/>
      <KnownClassStaffOperationForm key={scope.school+':'+scope.year+':'+scope.cls+':operation'} scope={scope}/>
    </>}
  </HomeworkFrame>;
}
