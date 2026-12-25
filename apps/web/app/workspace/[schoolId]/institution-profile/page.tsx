import type {Metadata} from 'next';
import {notFound,redirect} from 'next/navigation';
import {sessionToken} from '../../../../lib/auth';
import {schoolIdSchema} from '../../../../lib/contracts';
import {currentProfile} from '../../../../lib/institution-profile-api';
import {HomeworkFrame} from '../homework/frame';
import {ProfileForm} from './form';

export const metadata:Metadata={title:'Private institution profile',robots:{index:false,follow:false},referrer:'no-referrer'};
export const dynamic='force-dynamic';
export default async function InstitutionProfilePage({params,searchParams}:{
  params:Promise<{schoolId:string}>;searchParams:Promise<Record<string,string|string[]|undefined>>;
}){
  if(Object.keys(await searchParams).length)notFound();
  const id=schoolIdSchema.safeParse((await params).schoolId);
  if(!id.success||id.data!==id.data.toLowerCase())notFound();
  const token=await sessionToken();if(!token)redirect('/workspace');
  const current=await currentProfile(token,id.data).catch(()=>null);
  if(!current||token!==await sessionToken())notFound();
  return <HomeworkFrame schoolId={id.data} schoolName={current.member.displayName} caption="Private school configuration" title="Institution profile">
    <p className="lead">Record the school’s self-described primary institution category and curriculum framework. Neither choice establishes affiliation, curriculum compliance, GPA, eligibility, public visibility or any other module setting.</p>
    <ProfileForm key={id.data+':'+current.view.revision} current={current.view}/>
  </HomeworkFrame>;
}
