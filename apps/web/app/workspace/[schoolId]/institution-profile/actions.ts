'use server';
import {headers} from 'next/headers';
import {appOrigin,key,sessionToken} from '../../../../lib/auth';
import {ApiError} from '../../../../lib/api';
import {currentProfile,saveExactProfile} from '../../../../lib/institution-profile-api';
import {sealProfileReview,openProfileReview} from '../../../../lib/institution-profile-ticket';
import {profileProposal,profileConfirmation,sameProfile,expectedProfile,type ProfilePrepared,type ProfileOutcome,type ProfileObservation} from '../../../../lib/institution-profile-contracts';

export async function prepareProfileReview(raw:unknown):Promise<ProfilePrepared>{
  try{
    const input=profileProposal.safeParse(raw);
    if(!input.success||(await headers()).get('origin')!==appOrigin())return {kind:'unavailable'};
    const token=await sessionToken();if(!token)return {kind:'unavailable'};
    const {school,selection}=input.data;
    const current=await currentProfile(token,school);
    if(!current)return {kind:'unavailable'};
    if(!sameProfile(current.view,selection.before))return {kind:'stale'};
    const ticket=await sealProfileReview(key(),token,selection);
    return token===await sessionToken()?{kind:'review',ticket,selection}:{kind:'unavailable'};
  }catch{return {kind:'unavailable'};}
}
export async function confirmProfileReview(raw:unknown):Promise<ProfileOutcome>{
  let dispatched=false;
  try{
    const input=profileConfirmation.safeParse(raw);
    if(!input.success||(await headers()).get('origin')!==appOrigin())return {kind:'unavailable'};
    const token=await sessionToken();if(!token)return {kind:'unavailable'};
    const {school,ticket}=input.data,selection=await openProfileReview(key(),token,school,ticket);
    if(!selection)return {kind:'stale'};
    const current=await currentProfile(token,school);
    if(!current)return {kind:'unavailable'};
    if(!sameProfile(current.view,selection.before))return {kind:'stale'};
    if(token!==await sessionToken())return {kind:'unavailable'};
    // The encrypted review is stateless, not a durable one-use nonce.
    // Concurrent same-session replays may both reach native PUT after
    // their preflights. The native reviewed CAS allows at most one change.
    // Never automatically resend here, even after an ambiguous response.
    dispatched=true;
    const view=await saveExactProfile(token,selection);
    return view&&token===await sessionToken()?{kind:'recorded',view}:{kind:'uncertain'};
  }catch(error){
    if(!dispatched)return {kind:'unavailable'};
    // Even a lost or malformed receipt must not trigger another write. A
    // later current GET is a state observation, never causal replay proof.
    if(error instanceof ApiError&&error.status===409)return {kind:'stale'};
    return {kind:'uncertain'};
  }
}

/** Explicit state observation only; an exact current match is not proof of which request changed it. */
export async function observeReviewedProfile(raw:unknown):Promise<ProfileObservation>{
  try{
    const input=profileConfirmation.safeParse(raw);
    if(!input.success||(await headers()).get('origin')!==appOrigin())return {kind:'unavailable'};
    const token=await sessionToken();if(!token)return {kind:'unavailable'};
    const {school,ticket}=input.data;
    const selection=await openProfileReview(key(),token,school,ticket);
    if(!selection)return {kind:'unavailable'};
    const current=await currentProfile(token,school);
    // Recheck the original ticket after the read: expiry or session changes during
    // the request must not release even an otherwise matching private observation.
    if(!current||!sameProfile(current.view,expectedProfile(selection))||
      !await openProfileReview(key(),token,school,ticket)||token!==await sessionToken())return {kind:'unavailable'};
    return {kind:'matching',view:current.view};
  }catch{return {kind:'unavailable'};}
}
