import type {Metadata} from 'next';
import Link from 'next/link';
import {notFound,redirect} from 'next/navigation';
import {sessionToken} from '../../../../../../lib/auth';
import {replacementScope} from '../../../../../../lib/reviewed-exam-replacement-contracts';
import {currentExamManager,examReplacementEnabled} from '../../../../../../lib/reviewed-exam-replacement-api';
import {HomeworkFrame} from '../../../homework/frame';
import {ReviewedReplacementForm} from './form';
export const metadata:Metadata={title:'Review future draft exam replacement',robots:{index:false,follow:false},referrer:'same-origin'};
export const dynamic='force-dynamic';
export default async function ExamReplacementPage({params,searchParams}:{
  params:Promise<{schoolId:string;examId:string}>;searchParams:Promise<Record<string,string|string[]|undefined>>;
}){
  if(!examReplacementEnabled()||Object.keys(await searchParams).length)notFound();
  const route=await params,parsed=replacementScope.safeParse({school:route.schoolId,original:route.examId});
  if(!parsed.success)notFound();
  const scope=parsed.data,token=await sessionToken();if(!token)redirect('/workspace');
  const school=await currentExamManager(token,scope.school).catch(()=>null);
  if(!school||token!==await sessionToken())notFound();
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Private school exam calendar" title="Review future draft exam replacement">
    <p><Link href={'/workspace/'+scope.school+'/exams'}>Back to school exam calendar</Link></p>
    <p>Only an exact never-published, unconfigured draft with a future date can be replaced. The original draft is cancelled and a separate new draft is created. No grades, marks, policies or published exam are changed.</p>
    <ReviewedReplacementForm key={scope.school+':'+scope.original} scope={scope}/>
  </HomeworkFrame>;
}
