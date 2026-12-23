'use server';
import {headers} from 'next/headers';
import {appOrigin,key,sessionToken} from '../../../../../lib/auth';
import {openPublicationSummaryCatalogue,parsePublicationSummaryChoice,observePublicationSummary,type SelectedPublicationSummaryRow} from '../../../../../lib/selected-curriculum-publication-summary';

export type PublicationSummaryAction={kind:'idle'|'unavailable'}|{kind:'shown';rows:SelectedPublicationSummaryRow[]};
export async function checkSelectedCurriculumPublications(school:string,sealed:string,form:FormData):Promise<PublicationSummaryAction>{
 const unavailable:PublicationSummaryAction={kind:'unavailable'};
 try{
  if((await headers()).get('origin')!==appOrigin())return unavailable;
  const token=await sessionToken();if(!token)return unavailable;
  const review=await openPublicationSummaryCatalogue(key(),token,school,sealed);if(!review)return unavailable;
  const choice=parsePublicationSummaryChoice(school,review.yearId,form);if(!choice)return unavailable;
  const rows=await observePublicationSummary(token,choice,review);
  if(await sessionToken()!==token)return unavailable;
  return {kind:'shown',rows};
 }catch{return unavailable;}
}
