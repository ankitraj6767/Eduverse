'use server';
import {revalidatePath} from 'next/cache';
import {headers} from 'next/headers';
import {ApiError} from '../../../../lib/api';
import {appOrigin} from '../../../../lib/auth';
import {exactStockThreshold,saveStockThreshold} from '../../../../lib/stock-alert-api';
import {stockAlertPath,stockThresholdInput,stockThresholdInstruction,stockThresholdReceipt} from '../../../../lib/stock-alert-contracts';
import {schoolStockAlertAccess} from './access';

export type ThresholdSave={kind:'idle'|'saved'|'error'|'changed';message?:string};
const changed:ThresholdSave={kind:'changed',message:'The threshold revision changed or this item is retired. Reload the exact configuration before trying again.'};
const denied:ThresholdSave={kind:'error',message:'The exact alert configuration is unavailable to this account.'};
export async function saveReviewedStockThreshold(rawSchool:string,rawReceipt:unknown,form:FormData):Promise<ThresholdSave>{
  if((await headers()).get('origin')!==appOrigin()||form.get('confirmed')!=='yes')
    return {kind:'error',message:'Review and confirm the exact item and cutoff before saving.'};
  const reviewed=stockThresholdReceipt.safeParse(rawReceipt),mode=form.get('mode');
  const target=stockThresholdInput.safeParse(mode==='set'?{mode,value:form.get('threshold')}:{mode});
  if(!reviewed.success||!target.success)return {kind:'error',message:'Enter a whole number from 0 to 1,000,000,000 or explicitly choose to disable the threshold.'};
  const input=stockThresholdInstruction.safeParse({threshold:target.data,expectedRevision:reviewed.data.revision});
  if(!input.success)return changed;
  const {school,token,grants}=await schoolStockAlertAccess(rawSchool,'canManage');
  try{
    const prior=await exactStockThreshold(token,school.id,reviewed.data.itemId);
    if(prior.revision!==reviewed.data.revision||prior.threshold!==reviewed.data.threshold)return changed;
    if(prior.threshold===input.data.threshold)return {kind:'saved',message:'The threshold is already set to this value. Nothing changed.'};
    const saved=await saveStockThreshold(token,school.id,prior,input.data);
    if(grants.canRead)revalidatePath(stockAlertPath(school.id));
    revalidatePath(stockAlertPath(school.id,saved.itemId));
    return {kind:'saved',message:saved.threshold===null?'Low-stock threshold disabled. No stock was changed.':
      'Low-stock threshold saved. No stock was changed and no notification was sent.'};
  }catch(cause){
    if(cause instanceof ApiError){
      if(cause.status===401)return {kind:'error',message:'Sign in again before changing a threshold.'};
      if(cause.status===403||cause.status===404)return denied;
      if(cause.status===409)return changed;
      if(cause.status===400)return {kind:'error',message:'The reviewed cutoff or threshold revision is invalid.'};
    }
    return {kind:'changed',message:'The change could not be confirmed. Reload the exact configuration before trying again.'};
  }
}
