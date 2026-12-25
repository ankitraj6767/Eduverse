'use server';
import {headers} from 'next/headers';
import {appOrigin,sessionToken} from '../../../../../lib/auth';
import {observeMarkMetadata} from '../../../../../lib/exam-mark-session-metadata-api';
import {exactMarkMetadataScope,type MarkMetadataObservation} from '../../../../../lib/exam-mark-session-metadata-contracts';

export async function checkMarkSession(raw:unknown):Promise<MarkMetadataObservation>{
  try{
    const scope=exactMarkMetadataScope.safeParse(raw);
    if(!scope.success||(await headers()).get('origin')!==appOrigin())return {kind:'unavailable'};
    const token=await sessionToken();if(!token)return {kind:'unavailable'};
    return await observeMarkMetadata(token,scope.data);
  }catch{return {kind:'unavailable'};}
}
