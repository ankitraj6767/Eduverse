'use server';
import {headers} from 'next/headers';
import {appOrigin,key,sessionToken} from '../../../../../../../lib/auth';
import {confirmPlacement,loadPlacementClasses,loadPlacementYears,observePlacement,openPlacement,parsePlacementSelection,reviewPlacement,reviewedPlacementScope,type PlacementClass,type PlacementYear} from '../../../../../../../lib/reviewed-manual-placement';
export type PlacementReview=Awaited<ReturnType<typeof reviewPlacement>>;
export type PlacementResult={kind:'idle'|'unavailable'|'unknown'|'observed';message?:string}|{kind:'years';years:PlacementYear[]}|{kind:'classes';year:PlacementYear;classes:PlacementClass[]}|{kind:'reviewed';review:PlacementReview};
type Operation='years'|'classes'|'review'|'confirm'|'check';
const unavailable:PlacementResult={kind:'unavailable',message:'The exact current learner and selected academic records could not be checked. No placement was attempted.'};
const unknown:PlacementResult={kind:'unknown',message:'The placement was not confirmed. Check the exact recorded placement without resending.'};
const observed:PlacementResult={kind:'observed',message:'The exact selected class is recorded for this academic year. This is a current record observation, not proof that any particular request caused it or that the learner is currently enrolled.'};
export async function reviewedPlacementAction(rawScope:unknown,rawTicket:unknown,operation:Operation,form:FormData):Promise<PlacementResult>{
 const beforeWrite=operation==='years'||operation==='classes'||operation==='review';
 const fail=beforeWrite?unavailable:unknown;
 if((await headers()).get('origin')!==appOrigin())return fail;
 const x=reviewedPlacementScope.safeParse(rawScope),token=await sessionToken();if(!x.success||!token)return fail;
 const state=await openPlacement(key(),token,x.data,rawTicket);if(!state||await sessionToken()!==token)return fail;
 try{
  let result:PlacementResult;
  if(operation==='years')result={kind:'years',years:await loadPlacementYears(token,x.data,state)};
  else if(operation==='classes'&&form.getAll('yearId').length===1)result={kind:'classes',...await loadPlacementClasses(token,x.data,state,form.get('yearId'))};
  else if(operation==='review'){
   const p=parsePlacementSelection(form);if(!p)return unavailable;
   result={kind:'reviewed',review:await reviewPlacement(key(),token,x.data,p,state)};
  }else if(operation==='confirm'&&form.getAll('confirmed').length===1&&form.get('confirmed')==='yes'){
   await confirmPlacement(token,x.data,state);result=observed;
  }else if(operation==='check'){await observePlacement(token,x.data,state);result=observed;}
  else return fail;
  return await sessionToken()===token?result:fail;
 }catch{return fail;}
}
