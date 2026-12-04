'use server';

import {headers} from 'next/headers';
import {notFound,redirect} from 'next/navigation';
import {appOrigin} from '../../../../../lib/auth';
import {canReadHelpdeskRecovery} from '../../../../../lib/helpdesk-orphan-recovery-contracts';
import {helpdeskRecoveryStatusUrl,knownHelpdeskRecoveryReference,sealKnownHelpdeskRecoveryStatus}
  from '../../../../../lib/helpdesk-recovery-status';
import {staffHelpdeskAccess} from '../access';

export async function openKnownHelpdeskRecoveryStatus(rawSchool:string,data:FormData) {
  if((await headers()).get('origin')!==appOrigin())notFound();
  const {school,token}=await staffHelpdeskAccess(rawSchool,'canRead');
  if(!canReadHelpdeskRecovery(school.permissions))notFound();
  const fields=data.getAll('reference');
  const reference=knownHelpdeskRecoveryReference.safeParse(fields.length===1?fields[0]:undefined);
  // An opaque navigation never states whether this reference is present.
  const signed=await sealKnownHelpdeskRecoveryStatus(token,school.id,reference.success
    ? {kind:'exact',ticket:reference.data} : {kind:'invalid'});
  redirect(helpdeskRecoveryStatusUrl(school.id,signed));
}
