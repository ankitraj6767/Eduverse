import type {Metadata} from 'next';
import {notFound,redirect} from 'next/navigation';
import {key,sessionToken} from '../../../../../lib/auth';
import {currentYearCreationSchool,reviewedYearScope,sealYearCreation} from '../../../../../lib/reviewed-academic-year-creation';
import {HomeworkFrame} from '../../homework/frame';
import {RetainedReportGuard} from '../../my-report-cards/print-controls';
import {ReviewedYearForm} from './form';
export const metadata:Metadata={title:'Review new academic year',robots:{index:false,follow:false},referrer:'same-origin'};
export const dynamic='force-dynamic';
export default async function ReviewedYearPage({params,searchParams}:{params:Promise<{schoolId:string}>;searchParams:Promise<Record<string,string|string[]|undefined>>}){
 const x=reviewedYearScope.safeParse(await params);if(!x.success||Object.keys(await searchParams).length)notFound();
 const token=await sessionToken();if(!token)redirect('/workspace');
 const school=await currentYearCreationSchool(token,x.data).catch(()=>null);
 if(!school||await sessionToken()!==token)notFound();
 const initial=await sealYearCreation(key(),token,x.data).catch(()=>null);
 const current=await currentYearCreationSchool(token,x.data).catch(()=>null);
 if(!initial||!current||await sessionToken()!==token)notFound();
 return <HomeworkFrame schoolId={current.id} schoolName={current.displayName} caption="Private academic setup" title="Review new academic year" beforeMain={<RetainedReportGuard/>}>
  <p><a href={'/workspace/'+current.id+'/academics'}>Back to academic setup</a></p>
  <p>Explicitly review one label and both inclusive dates. Reviewing does not reserve a year, select an active year, place learners, create terms or roll over records.</p>
  <ReviewedYearForm scope={x.data} initial={initial}/>
 </HomeworkFrame>;
}
