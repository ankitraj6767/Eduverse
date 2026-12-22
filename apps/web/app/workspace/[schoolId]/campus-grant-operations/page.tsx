import type {Metadata} from 'next';
import {notFound} from 'next/navigation';
import {campusGrantId} from '../../../../lib/campus-grant-operation-contracts';
import {currentCampusManager} from '../../../../lib/campus-grant-operation-api';
import {HomeworkFrame} from '../homework/frame';
import {RevalidatePrivatePage} from '../my-report-cards/print-controls';
import {CampusIssueForm,CampusRevokeForm,KnownCampusFlagForm} from './form';

export const metadata:Metadata={title:'Reviewed campus grant operations',robots:{index:false,follow:false},referrer:'same-origin'};
export const dynamic='force-dynamic';
export default async function CampusGrantOperations({params,searchParams}:{
  params:Promise<{schoolId:string}>;searchParams:Promise<Record<string,string|string[]|undefined>>;
}){
  const school=campusGrantId.safeParse((await params).schoolId);
  if(!school.success||Object.keys(await searchParams).length!==0)notFound();
  const access=await currentCampusManager(school.data);if(!access)notFound();
  return <HomeworkFrame schoolId={school.data} schoolName={access.school.displayName} title="Reviewed campus grant operations" caption="Campus access">
    <RevalidatePrivatePage/>
    <p>These exact known-reference actions are for campus catalogue access only. They do not change school roles, campus context or unrelated records.</p>
    <CampusIssueForm school={school.data}/><CampusRevokeForm school={school.data}/><KnownCampusFlagForm school={school.data}/>
  </HomeworkFrame>;
}
