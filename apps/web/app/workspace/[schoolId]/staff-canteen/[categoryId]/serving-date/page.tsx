import type {Metadata} from 'next';
import {notFound} from 'next/navigation';
import {academicView} from '../../../../../../lib/academic-view';
import {ApiError} from '../../../../../../lib/api';
import {readCanteenServingDay,UnverifiedCanteenServingDay} from '../../../../../../lib/staff-canteen-api';
import {canteenMenuStateLabel,canteenPath,canteenScope,canteenServingDayPath,canteenServingDayQuery} from '../../../../../../lib/staff-canteen-contracts';
import {HomeworkFrame} from '../../../homework/frame';
import {RevalidatePrivatePage} from '../../../my-report-cards/print-controls';
import {staffCanteenAccess} from '../../access';

export const metadata:Metadata={title:'Recorded canteen menu for one date',robots:{index:false,follow:false}};
export const dynamic='force-dynamic';

export default async function StaffCanteenServingDate({params,searchParams}:{
  params:Promise<{schoolId:string;categoryId:string}>;
  searchParams:Promise<Record<string,string|string[]|undefined>>;
}){
  const scope=canteenScope.safeParse(await params);
  const selection=canteenServingDayQuery.safeParse(await searchParams);
  if(!scope.success||!selection.success)notFound();
  const {school,token}=await staffCanteenAccess(scope.data.schoolId,'canRead');
  const {day,after}=selection.data;
  const result=await academicView(readCanteenServingDay(token,scope.data,day)).catch((error:unknown)=>{
    if(error instanceof UnverifiedCanteenServingDay||
       error instanceof ApiError&&(error.status===429||error.status>=500&&error.status<=599)||
       error instanceof DOMException&&['TimeoutError','AbortError'].includes(error.name))return undefined;
    throw error;
  });
  const back=canteenPath(school.id,scope.data.categoryId,undefined,after);
  const href=result?.current?canteenPath(school.id,scope.data.categoryId,result.current.id)+
    (after?'?'+new URLSearchParams({menuAfter:after}):''):null;
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Meal planning" title="Recorded menu for one serving date">
    {result!==undefined&&<RevalidatePrivatePage/>}
    <p><a href={back}>Back to this meal category</a></p>
    <section className="panel" aria-labelledby="serving-date">
      <h2 id="serving-date">School-local date <time dateTime={day}>{day}</time></h2>
      <p>This shows draft and published records when checked, for this category and date only. It does not show withdrawn menus or confirm that any meals were served.</p>
      {result===undefined?<>
        <p role="status">The menu record for this date could not be verified.</p>
        <a className="button secondary" href={canteenServingDayPath(scope.data,selection.data)}>Retry this category and date</a>
      </>:result.current&&href?<>
        <p>{canteenMenuStateLabel[result.current.state]} · Revision {result.current.revision}</p>
        <a className="button secondary" href={href}>Open this exact menu</a>
      </>:<p>No draft or published menu was recorded for this category and date at the time of the check.</p>}
    </section>
  </HomeworkFrame>;
}
