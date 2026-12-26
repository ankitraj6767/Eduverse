'use server';

import {headers} from 'next/headers';
import {redirect} from 'next/navigation';
import {appOrigin,sessionToken} from '../../../../lib/auth';
import {privatePagesEnabled} from '../../../../lib/custom-page-private-api';
import {knownCustomPageChoice,currentCustomPageChooser} from '../../../../lib/custom-page-known-key-chooser';

const unavailable={kind:'unavailable'} as const;
export async function chooseKnownCustomPage(raw:unknown){
  let destination:string;
  try{
    if(!privatePagesEnabled()||(await headers()).get('origin')!==appOrigin())return unavailable;
    const parsed=knownCustomPageChoice.safeParse(raw);
    if(!parsed.success)return unavailable;
    const {school,page,mode}=parsed.data;
    const token=await sessionToken();if(!token)return unavailable;
    const member=await currentCustomPageChooser(token,school);
    if(!member||!member.modes.includes(mode))return unavailable;
    // All route segments were checked by the existing strict custom-page schemas.
    // The destination independently proves native module and exact current page.
    destination='/workspace/'+school+'/custom-pages/'+page+'/'+mode;
  }catch{return unavailable;}
  redirect(destination);
}
