'use server';
import {headers} from 'next/headers';
import {ApiError} from '../../../../lib/api';
import {appOrigin} from '../../../../lib/auth';
import {writeStaffTerminology} from '../../../../lib/staff-terminology-api';
import {sameStaffTerminologyProfile,sameStaffTerminologyReview,staffTerminologyConfig,staffTerminologyView,terminologySchoolId}
  from '../../../../lib/staff-terminology-contracts';
import {staffTerminologyAccess} from './access';

export type TerminologySave={kind:'idle'|'invalid'|'stale'|'uncertain'|'saved';message?:string};
const invalid:TerminologySave={kind:'invalid',message:'Choose approved terms and confirm this exact school locale and revision.'};
const stale:TerminologySave={kind:'stale',message:'The reviewed school locale or terminology revision changed. Nothing was saved. Reload and review the exact latest choices.'};
export async function saveReviewedStaffTerminology(rawSchool:unknown,rawPrior:unknown,form:FormData):Promise<TerminologySave>{
  if((await headers()).get('origin')!==appOrigin()||form.get('confirmed')!=='yes')return invalid;
  const school=terminologySchoolId.safeParse(rawSchool),prior=staffTerminologyView.safeParse(rawPrior);
  if(!school.success||!prior.success)return invalid;
  const proposed=staffTerminologyConfig.safeParse({classTerm:form.get('classTerm'),sectionTerm:form.get('sectionTerm'),
    expectedRevision:prior.data.revision,expectedSchoolLocale:prior.data.schoolLocale});
  if(!proposed.success||sameStaffTerminologyProfile(proposed.data,prior.data.profile))return invalid;
  const access=await staffTerminologyAccess(school.data,true);
  if(!sameStaffTerminologyReview(prior.data,access.terminology))return stale;
  try{
    const saved=await writeStaffTerminology(access.token,school.data,proposed.data);
    return {kind:'saved',message:saved.appliesToLocale?'Staff academic display terms saved. Academic records and public branding did not change.':
      'Choices saved, but they do not apply to the current school locale. The staff academic screen still uses its built-in labels.'};
  }catch(cause){
    if(cause instanceof ApiError){
      if(cause.status===409)return stale;
      if(cause.status===401)return {kind:'invalid',message:'Sign in again before saving display terms.'};
      if(cause.status===403||cause.status===404)return {kind:'invalid',message:'Changing display terms is not available to this signed-in account.'};
      if(cause.status===400)return invalid;
    }
    return {kind:'uncertain',message:'The change was not confirmed. Reload the exact settings before trying again. No automatic retry was made.'};
  }
}
