import type {Metadata} from 'next';
import {notFound,redirect} from 'next/navigation';
import {ApiError,memberships} from '../../../../../lib/api';
import {sessionToken} from '../../../../../lib/auth';
import {academicConfigurationComparisonPath,configurationComparisonChoice,configurationComparisonId}
  from '../../../../../lib/academic-configuration-comparison-contracts';
import {canCopyTermCatalogue,catalogueCopyScope,type TermOptions} from '../../../../../lib/academic-term-catalogue-plan-contracts';
import {currentCatalogueCopyAuthority,readTermOptions,termPlanEnabled} from '../../../../../lib/academic-term-catalogue-plan-api';
import {HomeworkFrame} from '../../homework/frame';
import {EnterExplicitTermDates,KnownTermCatalogueReceipt} from './form';
export const metadata:Metadata={title:'Reviewed explicit next-year term plan',robots:{index:false,follow:false},referrer:'same-origin'};
export const dynamic='force-dynamic';
export default async function ReviewedTermPlanPage({params,searchParams}:{
  params:Promise<{schoolId:string}>;searchParams:Promise<Record<string,string|string[]|undefined>>}){
  if(!termPlanEnabled())notFound();
  const schoolId=configurationComparisonId.safeParse((await params).schoolId),choice=configurationComparisonChoice.safeParse(await searchParams);
  if(!schoolId.success||!choice.success)notFound();
  const scope=catalogueCopyScope.safeParse({school:schoolId.data,...choice.data});
  if(!scope.success)notFound();
  const token=await sessionToken();if(!token)redirect('/workspace');
  const rows=await memberships(token,{requireCompleteResponse:true});
  const school=rows.find(row=>row.id===scope.data.school);
  if(!school||new Set(rows.map(row=>row.id)).size!==rows.length||!canCopyTermCatalogue(school.permissions)||await sessionToken()!==token)notFound();
  let options:TermOptions|null=null;
  try{options=await readTermOptions(token,scope.data);}
  catch(cause){if(!(cause instanceof ApiError&&[409,422].includes(cause.status)))notFound();}
  if(await sessionToken()!==token||!await currentCatalogueCopyAuthority(token,scope.data.school)||await sessionToken()!==token)notFound();
  const back=academicConfigurationComparisonPath(scope.data.school,choice.data);
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Academic planning" title="Reviewed explicit term plan">
    <p><a href={back}>Return to exact academic year comparison</a></p>
    {options?<EnterExplicitTermDates key={JSON.stringify(options)} scope={scope.data} options={options}/>:
      <p role="status">No complete empty-target term plan is available. An exact earlier receipt may be checked below. No date ranges are inferred.</p>}
    <KnownTermCatalogueReceipt key={JSON.stringify(scope.data)} scope={scope.data}/>
  </HomeworkFrame>;
}
