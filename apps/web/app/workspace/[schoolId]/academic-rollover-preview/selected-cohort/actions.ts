'use server';
import {headers} from 'next/headers';
import {appOrigin,sessionToken} from '../../../../../lib/auth';
import {readSelectedCohort} from '../../../../../lib/selected-cohort-rollover-api';
import {parseSelectedLearners,selectedCohortScope,type SelectedCohortResult} from '../../../../../lib/selected-cohort-rollover-contracts';

export type SelectedCohortAction={kind:'idle'|'unavailable'|'invalid'}|{kind:'shown';result:SelectedCohortResult};
export async function reviewSelectedCohort(rawScope:unknown,form:FormData):Promise<SelectedCohortAction>{
 if((await headers()).get('origin')!==appOrigin())return {kind:'invalid'};
 const scope=selectedCohortScope.safeParse(rawScope),known=form.getAll('known'),confirmed=form.getAll('confirmed');
 const students=known.length===1?parseSelectedLearners(known[0],form.getAll('rosterSelection')):null;
 if(!scope.success||!students||confirmed.length!==1||confirmed[0]!=='yes')return {kind:'invalid'};
 const token=await sessionToken();if(!token)return {kind:'unavailable'};
 try{
   const result=await readSelectedCohort(token,scope.data,students);
   return await sessionToken()===token?{kind:'shown',result}:{kind:'unavailable'};
 }catch{return {kind:'unavailable'};}
}
