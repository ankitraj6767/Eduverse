'use server';
import {headers} from 'next/headers';
import {appOrigin,key,sessionToken} from '../../../../../../lib/auth';
import {ApiError} from '../../../../../../lib/api';
import {currentReplacementReview,submitReplacement} from '../../../../../../lib/library-draft-replacement-api';
import {openReplacement,sealReplacement} from '../../../../../../lib/library-draft-replacement-ticket';
import {replacementProposal,replacementConfirmation,sameReview,type ReplacementPrepared,type ReplacementOutcome} from '../../../../../../lib/library-draft-replacement-contracts';

export async function prepareReplacement(raw:unknown):Promise<ReplacementPrepared>{
  try{
    const input=replacementProposal.safeParse(raw);
    if(!input.success||(await headers()).get('origin')!==appOrigin())return {kind:'unavailable'};
    const token=await sessionToken();if(!token)return {kind:'unavailable'};
    const {scope,selection}=input.data,current=await currentReplacementReview(token,scope);
    if(!current)return {kind:'unavailable'};
    if(!sameReview(current.review,selection.review))return {kind:'stale'};
    const ticket=await sealReplacement(key(),token,selection);
    return token===await sessionToken()?{kind:'review',ticket,selection}:{kind:'unavailable'};
  }catch{return {kind:'unavailable'};}
}
export async function confirmReplacement(raw:unknown):Promise<ReplacementOutcome>{
  let dispatched=false;
  try{
    const input=replacementConfirmation.safeParse(raw);
    if(!input.success||(await headers()).get('origin')!==appOrigin())return {kind:'unavailable'};
    const token=await sessionToken();if(!token)return {kind:'unavailable'};
    const {scope,ticket}=input.data,selection=await openReplacement(key(),token,scope,ticket);
    if(!selection)return {kind:'stale'};
    const current=await currentReplacementReview(token,scope);
    if(!current)return {kind:'unavailable'};
    if(!sameReview(current.review,selection.review)||token!==await sessionToken())return {kind:'stale'};
    // Stateless review: racing same-session confirmations may reach POST,
    // but native locked exact DRAFT0 CAS can record at most one replacement.
    // No automatic retries, lookup or scan after any uncertain dispatch.
    dispatched=true;
    const receipt=await submitReplacement(token,scope,selection);
    return receipt&&token===await sessionToken()?{kind:'recorded',receipt}:{kind:'uncertain'};
  }catch(error){
    if(error instanceof ApiError&&error.status===409)return {kind:'stale'};
    return {kind:dispatched?'uncertain':'unavailable'};
  }
}
