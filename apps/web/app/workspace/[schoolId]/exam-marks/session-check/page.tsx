import type {Metadata} from 'next';
import {notFound,redirect} from 'next/navigation';
import {sessionToken} from '../../../../../lib/auth';
import {schoolIdSchema} from '../../../../../lib/contracts';
import {currentMetadataMember} from '../../../../../lib/exam-mark-session-metadata-api';
import {HomeworkFrame} from '../../homework/frame';
import {MarkSessionCheckForm} from './form';

export const metadata:Metadata={title:'Check exact examination session',robots:{index:false,follow:false},referrer:'no-referrer'};
export const dynamic='force-dynamic';
export default async function MarkSessionCheckPage({params,searchParams}:{
  params:Promise<{schoolId:string}>;searchParams:Promise<Record<string,string|string[]|undefined>>;
}){
  if(Object.keys(await searchParams).length)notFound();
  const id=schoolIdSchema.safeParse((await params).schoolId);if(!id.success||id.data!==id.data.toLowerCase())notFound();
  const token=await sessionToken();if(!token)redirect('/workspace');
  const member=await currentMetadataMember(token,id.data).catch(()=>null);
  if(!member||token!==await sessionToken())notFound();
  return <HomeworkFrame schoolId={id.data} schoolName={member.displayName} caption="Private examination staff" title="Check exact examination session">
    <p className="lead">Enter one already known examination session ID. This read-only check does not browse a schedule or verify permission to enter, approve or release marks.</p>
    <MarkSessionCheckForm key={id.data} school={id.data}/>
    <p><a href={'/workspace/'+id.data+'/exam-marks'}>Return to exam marks workspace</a></p>
  </HomeworkFrame>;
}
