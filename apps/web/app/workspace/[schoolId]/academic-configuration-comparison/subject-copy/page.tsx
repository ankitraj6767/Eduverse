import type {Metadata} from 'next';
import {notFound,redirect} from 'next/navigation';
import {ApiError,memberships} from '../../../../../lib/api';
import {sessionToken,key} from '../../../../../lib/auth';
import {academicConfigurationComparisonPath,configurationComparisonChoice,configurationComparisonId}
  from '../../../../../lib/academic-configuration-comparison-contracts';
import {readAcademicConfigurationComparison} from '../../../../../lib/academic-configuration-comparison-api';
import {canCopySubjectCatalogue,catalogueCopyScope,matchesCatalogueComparison,type CatalogueCopyEnvelope}
  from '../../../../../lib/academic-subject-catalogue-copy-contracts';
import {currentCatalogueCopyAuthority,readCatalogueCopyReview,subjectCopyEnabled} from '../../../../../lib/academic-subject-catalogue-copy-api';
import {sealCatalogueCopy} from '../../../../../lib/academic-subject-catalogue-copy-ticket';
import {HomeworkFrame} from '../../homework/frame';
import {ConfirmSubjectCatalogue,KnownSubjectCatalogueReceipt} from './form';

export const metadata:Metadata={title:'Reviewed next-year subject catalogue copy',robots:{index:false,follow:false},referrer:'same-origin'};
export const dynamic='force-dynamic';

export default async function ReviewedSubjectCataloguePage({params,searchParams}:{
  params:Promise<{schoolId:string}>;searchParams:Promise<Record<string,string|string[]|undefined>>}){
  if(!subjectCopyEnabled())notFound();
  const schoolId=configurationComparisonId.safeParse((await params).schoolId);
  const choice=configurationComparisonChoice.safeParse(await searchParams);
  if(!schoolId.success||!choice.success)notFound();
  const scope=catalogueCopyScope.safeParse({school:schoolId.data,...choice.data});
  if(!scope.success)notFound();
  const token=await sessionToken();
  if(!token)redirect('/workspace');
  const rows=await memberships(token,{requireCompleteResponse:true});
  const school=rows.find(row=>row.id===scope.data.school);
  if(!school||new Set(rows.map(row=>row.id)).size!==rows.length||!canCopySubjectCatalogue(school.permissions)||
      await sessionToken()!==token)notFound();
  let envelope:CatalogueCopyEnvelope|null=null,receiptAvailable=false;
  try{
    // An exact native review is the only proof of a future, immediately next,
    // empty target. Comparison is a second read-only evidence check, never eligibility.
    const review=await readCatalogueCopyReview(token,scope.data);
    receiptAvailable=true;
    const comparison=await readAcademicConfigurationComparison(token,scope.data);
    if(matchesCatalogueComparison(review,comparison))envelope={scope:scope.data,review};
  }catch(cause){
    // Native authorized conflict/limit permits only GET recovery; no confirm.
    if(cause instanceof ApiError&&[401,403,404].includes(cause.status))notFound();
    if(cause instanceof ApiError&&[409,422].includes(cause.status))receiptAvailable=true;
    else if(!receiptAvailable)notFound();
  }
  if(!receiptAvailable||await sessionToken()!==token||!await currentCatalogueCopyAuthority(token,scope.data.school)||
    await sessionToken()!==token)notFound();
  let ticket:string|null=null;
  if(envelope)try{ticket=await sealCatalogueCopy(key(),token,envelope);}catch{envelope=null;}
  if(await sessionToken()!==token)notFound();
  const back=academicConfigurationComparisonPath(scope.data.school)+'?'+new URLSearchParams(choice.data);
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Academic planning" title="Reviewed subject catalogue copy">
    <p><a href={back}>Return to exact academic year comparison</a></p>
    {envelope&&ticket?<ConfirmSubjectCatalogue key={envelope.review.operationId} scope={scope.data} review={envelope.review} ticket={ticket}/>:
      <p role="status">A current complete empty-target review could not be verified. No copy is offered. An exact previous receipt can still be checked below.</p>}
    <KnownSubjectCatalogueReceipt key={JSON.stringify(scope.data)} scope={scope.data}/>
  </HomeworkFrame>;
}
