import type {Metadata} from 'next';
import Link from 'next/link';
import {notFound,redirect} from 'next/navigation';
import {sessionToken} from '../../../../../../lib/auth';
import {replacementScope} from '../../../../../../lib/reviewed-calendar-replacement-contracts';
import {currentCalendarManager,calendarReplacementEnabled} from '../../../../../../lib/reviewed-calendar-replacement-api';
import {HomeworkFrame} from '../../../homework/frame';
import {ReviewedReplacementForm} from './form';
export const metadata:Metadata={title:'Review future draft class event replacement',robots:{index:false,follow:false},referrer:'same-origin'};
export const dynamic='force-dynamic';
export default async function CalendarReplacementPage({params,searchParams}:{
  params:Promise<{schoolId:string;eventId:string}>;searchParams:Promise<Record<string,string|string[]|undefined>>;
}){
  if(!calendarReplacementEnabled()||Object.keys(await searchParams).length)notFound();
  const route=await params,parsed=replacementScope.safeParse({school:route.schoolId,original:route.eventId});
  if(!parsed.success)notFound();
  const scope=parsed.data,token=await sessionToken();if(!token)redirect('/workspace');
  const school=await currentCalendarManager(token,scope.school).catch(()=>null);
  if(!school||token!==await sessionToken())notFound();
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Private school calendar" title="Review future draft class event replacement">
    <p><Link href={'/workspace/'+scope.school+'/calendar-events'}>Back to school calendar</Link></p>
    <p>Only an exact never-published class EVENT draft, with no registration configuration or history and a strictly future date window, can be reviewed. Eligibility is established by the native review after you enter dates. The original draft is cancelled and a separate draft is created. No published event, closure, registration or notification is changed.</p>
    <ReviewedReplacementForm key={scope.school+':'+scope.original} scope={scope}/>
  </HomeworkFrame>;
}
