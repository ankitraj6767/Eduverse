'use server';

import {headers} from 'next/headers';
import {appOrigin,key,sessionToken} from '../../../../../lib/auth';
import {memberships,response} from '../../../../../lib/api';
import {verifyKnownPromotionLink,type PromotionLinkResult} from '../../../../../lib/known-promotion-link';

export async function readSelectedPromotionLink(school:string,sourceTicket:string,targetLink:string):Promise<PromotionLinkResult>{
  return verifyKnownPromotionLink({
    origin:appOrigin,requestOrigin:async()=>(await headers()).get('origin'),key,currentToken:sessionToken,
    memberships:token=>memberships(token,{requireCompleteResponse:true}),
    read:(path,token)=>response(path,token),
  },school,sourceTicket,targetLink);
}
