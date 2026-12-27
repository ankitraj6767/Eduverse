'use server';
import {cookies,headers} from 'next/headers';
import {appOrigin,cookieName,key,sessionToken} from '../../../../../../lib/auth';
import {recordParticipation,observeParticipation} from '../../../../../../lib/class-participation-api';
import {openParticipationReview,sealParticipationReview} from '../../../../../../lib/class-participation-ticket';

export type ParticipationResult={kind:'idle'|'stale'|'uncertain'|'saved'|'observed';message?:string;observationTicket?:string};
const stale:ParticipationResult={kind:'stale',message:'The exact participation review is no longer available. No change was confirmed.'};
const uncertain:ParticipationResult={kind:'uncertain',message:'The exact result could not be confirmed. Do not repeat the record request.'};
const observed:ParticipationResult={kind:'observed',message:'A positive marker is currently recorded. This does not establish which request recorded it.'};
async function browserSession(){return (await cookies()).get(cookieName('session'))?.value??'';}
async function same(token:string,session:string){return await sessionToken()===token&&await browserSession()===session;}
export async function saveReviewedParticipation(ticket:string,form:FormData):Promise<ParticipationResult>{
  let attempted=false;
  try{
    if((await headers()).get('origin')!==appOrigin()||form.getAll('confirm').length!==1||form.get('confirm')!=='yes')return stale;
    const token=await sessionToken(),session=await browserSession();
    if(!token||!session)return stale;
    const review=await openParticipationReview(key(),token,session,ticket);
    if(!review||!await same(token,session))return stale;
    try{
      const result=await recordParticipation(token,review,async()=>{
        if(!await same(token,session))throw Error('Participation session changed');
        attempted=true;
      });
      if(!await same(token,session))return attempted?uncertain:stale;
      return result==='saved'?{kind:'saved',message:'The exact positive marker is recorded and verified.'}:observed;
    }catch{
      if(!attempted)return stale;
      if(await same(token,session)){
        const observationTicket=await sealParticipationReview(key(),token,session,review,true);
        return {...uncertain,observationTicket};
      }
      return uncertain;
    }
  }catch{return attempted?uncertain:stale;}
}
export async function checkReviewedParticipation(ticket:string):Promise<ParticipationResult>{
  try{
    if((await headers()).get('origin')!==appOrigin())return uncertain;
    const token=await sessionToken(),session=await browserSession();
    if(!token||!session)return uncertain;
    const review=await openParticipationReview(key(),token,session,ticket,true);
    if(!review||!await same(token,session))return uncertain;
    const recorded=await observeParticipation(token,review);
    if(!await same(token,session))return uncertain;
    return recorded?observed:{...uncertain,message:'No positive marker is currently recorded. This does not establish the earlier outcome or absence. Do not resend.'};
  }catch{return uncertain;}
}
