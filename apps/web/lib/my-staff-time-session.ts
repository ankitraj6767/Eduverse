import 'server-only';

import {createHash} from 'node:crypto';
import {cookies} from 'next/headers';
import {cookieName,key} from './auth';
import {sessionSchema,unseal} from './session-crypto';

export async function ownStaffTimeSession() {
  if(!process.env.EDUVERSE_WEB_ORIGIN||!process.env.EDUVERSE_SESSION_KEY)return null;
  const sealed=(await cookies()).get(cookieName('session'))?.value;
  if(!sealed)return null;
  const valid=await unseal(sealed,'session',key(),sessionSchema);
  if(!valid)return null;
  return {token:valid.accessToken,binding:createHash('sha256').update('eduverse-own-staff-time:v1\0').update(sealed).digest('hex')};
}
