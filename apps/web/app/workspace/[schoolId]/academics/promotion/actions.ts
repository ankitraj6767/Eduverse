'use server';

import {headers} from 'next/headers';
import {ApiError,memberships} from '../../../../../lib/api';
import {appOrigin,key,sessionToken} from '../../../../../lib/auth';
import {schoolIdSchema} from '../../../../../lib/contracts';
import {canReviewPromotion,openReviewedPromotion,promotionFingerprint,recordReviewedPromotion,reviewPromotion} from '../../../../../lib/academic-promotion';

export type PromotionOutcome={kind:'recorded';message:string}|{kind:'reload'|'unconfirmed';message:string};

export async function submitReviewedPromotion(rawSchool:unknown,ticket:unknown,confirmed:unknown):Promise<PromotionOutcome>{
  const reload:PromotionOutcome={kind:'reload',message:'The exact review changed or is unavailable. Check the source placement before starting a new review.'};
  if(confirmed!==true||(await headers()).get('origin')!==appOrigin())return reload;
  const schoolId=schoolIdSchema.safeParse(rawSchool);
  if(!schoolId.success)return reload;
  let dispatched=false;
  try {
    const token=await sessionToken();
    if(!token)return reload;
    const sealed=await openReviewedPromotion(key(),token,schoolId.data,ticket);
    if(!sealed)return reload;
    const school=(await memberships(token)).find(row=>row.id===schoolId.data);
    if(!school||!canReviewPromotion(school.permissions))return reload;
    const fresh=await reviewPromotion(token,sealed.source,sealed.targetYearId,sealed.targetClassId);
    if(fresh.kind!=='review'||sealed.basis!==promotionFingerprint(fresh.basis))return reload;
    dispatched=true;
    await recordReviewedPromotion(token,fresh.basis);
    return {kind:'recorded',message:'Promotion is recorded for the exact student and target class you reviewed.'};
  } catch(error) {
    if(!dispatched||(error instanceof ApiError&&[400,401,403,404,409,422].includes(error.status)))return reload;
    return {kind:'unconfirmed',message:'We could not confirm whether this promotion was recorded. Check the source placement before taking another action. Nothing was resent.'};
  }
}
