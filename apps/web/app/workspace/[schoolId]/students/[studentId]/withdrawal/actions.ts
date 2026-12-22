'use server';
import {headers} from 'next/headers';
import {z} from 'zod';
import {appOrigin,key,sessionToken} from '../../../../../../lib/auth';
import {withdrawalAvailable,withdrawalCurrent,withdrawalExactReview,withdrawalRecover,withdrawalSend,withdrawalKnownReceipt} from '../../../../../../lib/withdrawal-lifecycle-api';
import {claimWithdrawalAttempt,finishWithdrawalAttempt,openWithdrawal,sealWithdrawalChange} from '../../../../../../lib/withdrawal-lifecycle-ticket';
import {prepareWithdrawal,confirmWithdrawal,recoverWithdrawal,type WithdrawalAccess} from '../../../../../../lib/withdrawal-lifecycle-workflow';

import {withdrawalId,withdrawalRevision} from '../../../../../../lib/withdrawal-lifecycle-contracts';

const access:WithdrawalAccess={
  sameOrigin:async()=> (await headers()).get('origin')===appOrigin(),
  async open(selection){
    const token=await sessionToken();if(!token)return null;
    const selected=await openWithdrawal(key(),token,selection);if(!selected)return null;
    const scope=selected.scope;
    return {
      selected,
      available:mode=>withdrawalAvailable(token,scope,mode),
      current:()=>withdrawalCurrent(token,scope),
      review:id=>withdrawalExactReview(token,scope,id),
      present:async()=>await sessionToken()===token,
      seal:async change=>{
        if(selected.kind!=='scope')throw new Error('Exact scope required');
        return sealWithdrawalChange(key(),token,scope,change,selected.epoch);
      },
      claim:()=>selected.kind==='confirm'&&claimWithdrawalAttempt(token,scope,selected.epoch,selected.attemptId),
      finish:()=>{if(selected.kind==='confirm')finishWithdrawalAttempt(token,scope,selected.attemptId);},
      send:change=>withdrawalSend(token,scope,change),
      recover:change=>withdrawalRecover(token,scope,change),
    };
  },
};
export async function prepareExactWithdrawal(raw:unknown){return prepareWithdrawal(raw,access);}
export async function confirmExactWithdrawal(raw:unknown){return confirmWithdrawal(raw,access);}
export async function recoverExactWithdrawal(raw:unknown){return recoverWithdrawal(raw,access);}

export async function readExactWithdrawalReceipt(raw:unknown){
  try{
    if(!await access.sameOrigin())return null;
    const parsed=z.strictObject({selection:z.string().min(80).max(5000),intentId:withdrawalId,revision:withdrawalRevision}).safeParse(raw);
    if(!parsed.success)return null;
    const token=await sessionToken();if(!token)return null;
    const selected=await openWithdrawal(key(),token,parsed.data.selection);
    if(selected?.kind!=='scope'||!await withdrawalAvailable(token,selected.scope,'reviewer'))return null;
    const receipt=await withdrawalKnownReceipt(token,selected.scope,parsed.data.intentId,parsed.data.revision);
    if(!await withdrawalAvailable(token,selected.scope,'reviewer')||await sessionToken()!==token)return null;
    return receipt;
  }catch{return null;}
}
