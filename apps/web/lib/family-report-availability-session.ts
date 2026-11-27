import 'server-only';

import {cookies} from 'next/headers';
import {cookieName,key} from './auth';
import {sessionSchema,unseal} from './session-crypto';
import {reportAvailabilitySessionBinding} from './family-report-availability-ticket';

export async function reportAvailabilitySession(){
  if(!process.env.EDUVERSE_WEB_ORIGIN||!process.env.EDUVERSE_SESSION_KEY)return null;
  const sealed=(await cookies()).get(cookieName('session'))?.value;
  if(!sealed)return null;
  const verified=await unseal(sealed,'session',key(),sessionSchema);
  return verified?{token:verified.accessToken,binding:reportAvailabilitySessionBinding(sealed)}:null;
}
