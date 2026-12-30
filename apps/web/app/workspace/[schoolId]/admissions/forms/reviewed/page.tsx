import type {Metadata} from 'next';
import Link from 'next/link';
import {notFound} from 'next/navigation';
import {pipelines} from '../../../../../../lib/admissions';
import {schoolForAdmissions,onAdmissionError} from '../../access';
import {ReviewedFormEditor} from './editor';
import {RevalidatePrivatePage} from '../../../my-report-cards/print-controls';

export const metadata:Metadata={title:'Review closed admission form',robots:{index:false,follow:false}};

export default async function ReviewedAdmissionFormPage({params}:{params:Promise<{schoolId:string}>}){
  const {school,token,url}=await schoolForAdmissions((await params).schoolId,true);
  if(!school.permissions.includes('admissions.configure'))notFound();
  const definitions=await pipelines(token,school.id).catch(onAdmissionError);
  return <>
    <p id="checking-reviewed-admission-form" className="workspace-main" role="status" hidden>
      This private review is closed. If you already confirmed a creation, do not resend it. <Link href={url+'/forms'}>Return to admissions forms</Link>.
    </p>
    <main id="content" className="workspace-main">
    <nav aria-label="Breadcrumb" className="breadcrumb"><Link href={url+'/forms'}>Admissions forms</Link></nav>
    <p className="eyebrow">{school.displayName}</p><h1>Review a new closed admission form</h1>
    <p className="lead">Review one private form definition. This does not open intake or collect applicant information.</p>
    {definitions.length===0?<><RevalidatePrivatePage/><p>No admissions pipeline is currently available.</p></>:
      <ReviewedFormEditor school={school.id} pipelines={definitions.map(({id,label})=>({id,label}))}/>}
  </main></>;
}
