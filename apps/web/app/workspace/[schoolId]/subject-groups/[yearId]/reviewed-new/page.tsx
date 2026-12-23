import type {Metadata} from 'next';
import {notFound,redirect} from 'next/navigation';
import {key,sessionToken} from '../../../../../../lib/auth';
import {groupCreationCatalogue,reviewedGroupScope,sealGroupCreation} from '../../../../../../lib/reviewed-subject-group-creation';
import {subjectGroupPath} from '../../../../../../lib/subject-group-contracts';
import {HomeworkFrame} from '../../../homework/frame';
import {RetainedReportGuard} from '../../../my-report-cards/print-controls';
import {ReviewedGroupCreationForm} from './form';
export const metadata:Metadata={title:'Review new subject group',robots:{index:false,follow:false},referrer:'same-origin'};
export const dynamic='force-dynamic';
export default async function ReviewedGroupCreationPage({params,searchParams}:{
 params:Promise<{schoolId:string;yearId:string}>;searchParams:Promise<Record<string,string|string[]|undefined>>;
}){
 const scope=reviewedGroupScope.safeParse(await params);if(!scope.success||Object.keys(await searchParams).length)notFound();
 const token=await sessionToken();if(!token)redirect('/workspace');
 const observed=await groupCreationCatalogue(token,scope.data).catch(()=>null);
 if(!observed||await sessionToken()!==token)notFound();
 const ticket=await sealGroupCreation(key(),token,scope.data,observed.basis).catch(()=>null);
 if(!ticket||await sessionToken()!==token)notFound();
 const fresh=await groupCreationCatalogue(token,scope.data).catch(()=>null);
 if(!fresh||fresh.basis!==observed.basis||await sessionToken()!==token)notFound();
 return <HomeworkFrame schoolId={scope.data.schoolId} schoolName={fresh.school.displayName} title="Review new subject group" caption="Private curriculum catalog" beforeMain={<RetainedReportGuard/>}>
  <p><a href={subjectGroupPath(scope.data.schoolId,scope.data.yearId)}>Back to subject groups</a></p>
  <p>{fresh.year.label} · {fresh.year.startsOn} to {fresh.year.endsOn}</p>
  <p>Review whether one exact code is unused at the time of the school check. This is not a reservation or a teaching, scheduling or enrollment assignment.</p>
  {fresh.subjects.length?<ReviewedGroupCreationForm scope={scope.data} catalog={fresh.subjects} initial={ticket}/>:<p>No subjects were returned in this year’s catalog.</p>}
 </HomeworkFrame>;
}
