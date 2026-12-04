import type {Metadata} from 'next';
import {notFound} from 'next/navigation';
import {academicView,signedSchool} from '../../../../../../../lib/academic-view';
import {ApiError} from '../../../../../../../lib/api';
import {readCanteenArchivedDisposition,readCanteenArchivedReadCapability,UnverifiedCanteenArchivedDisposition}
  from '../../../../../../../lib/staff-canteen-api';
import {CANTEEN_READ,canteenArchivedDispositionPath,canteenArchivedDispositionQuery,canteenId,canteenPath,canteenScope}
  from '../../../../../../../lib/staff-canteen-contracts';
import {HomeworkFrame} from '../../../../homework/frame';
import {RevalidatePrivatePage} from '../../../../my-report-cards/print-controls';

export const metadata:Metadata={title:'Recorded canteen withdrawal',robots:{index:false,follow:false}};
export const dynamic='force-dynamic';

async function check<T>(read:Promise<T>){
  try{return {kind:'verified',value:await read} as const;}
  catch(error){
    if(error instanceof ApiError&&error.status===401)await academicView(Promise.reject(error));
    if(error instanceof ApiError&&error.status===403)return {kind:'denied'} as const;
    if(error instanceof UnverifiedCanteenArchivedDisposition||error instanceof TypeError||
      error instanceof ApiError&&(error.status===404||error.status===429||error.status>=500&&error.status<=599)||
      error instanceof DOMException&&['TimeoutError','AbortError'].includes(error.name))return {kind:'unverified'} as const;
    throw error;
  }
}

export default async function StaffCanteenArchivedDisposition({params,searchParams}:{
  params:Promise<{schoolId:string;categoryId:string;menuId:string}>;
  searchParams:Promise<Record<string,string|string[]|undefined>>;
}){
  const raw=await params,scope=canteenScope.safeParse(raw),menuId=canteenId.safeParse(raw.menuId);
  const selection=canteenArchivedDispositionQuery.safeParse(await searchParams);
  if(!scope.success||!menuId.success||!selection.success)notFound();

  const {school,token}=await signedSchool(scope.data.schoolId);
  const cap=school.permissions.includes(CANTEEN_READ)?await check(readCanteenArchivedReadCapability(token,school.id)):undefined;
  const outcome=cap?.kind==='verified'&&cap.value?
    await check(readCanteenArchivedDisposition(token,scope.data,menuId.data,selection.data.day)):undefined;
  const row=outcome?.kind==='verified'?outcome.value:undefined;
  const retry=cap?.kind==='unverified'||outcome?.kind==='unverified';
  const {day,menuAfter}=selection.data;
  const back=menuAfter&&menuAfter<menuId.data?menuAfter:undefined;
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Meal planning" title="Recorded canteen withdrawal">
    {row&&<RevalidatePrivatePage/>}
    <p><a href={canteenPath(school.id,scope.data.categoryId,undefined,back)}>Back to this meal category</a></p>
    <section className="panel" aria-labelledby="canteen-withdrawal">
      <h2 id="canteen-withdrawal">Withdrawal disposition</h2>
      {row?<><p>School-local date <time dateTime={day}>{day}</time> · Revision {row.revision}</p>
        <p>{row.disposition==='ABANDONED_DRAFT'?'Draft abandoned':'Published, then withdrawn'}</p></>:
        <p role="status">The withdrawal disposition for this menu could not be verified.</p>}
      <p>This check does not confirm whether any meals were served or what members saw.</p>
      {retry&&<a className="button secondary" href={canteenArchivedDispositionPath(scope.data,menuId.data,selection.data)}>Retry this exact menu and date</a>}
    </section>
  </HomeworkFrame>;
}
