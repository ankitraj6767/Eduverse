import 'server-only';

import {response} from './api';
import {helpdeskRecoveryContext,helpdeskRecoveryInput,helpdeskRecoveryReceipt,helpdeskRecoveryScope,helpdeskRecoveryReview,matchesHelpdeskRecoveryReceipt,
  type HelpdeskRecoveryReview,type HelpdeskRecoveryScope} from './helpdesk-orphan-recovery-contracts';

function endpoint(scope:HelpdeskRecoveryScope) {
  const {school,ticket}=helpdeskRecoveryScope.parse(scope);
  return '/api/v1/schools/'+school+'/helpdesk/queue/'+ticket+'/recovery';
}
export async function getExactHelpdeskRecovery(token:string,scope:HelpdeskRecoveryScope) {
  return helpdeskRecoveryContext.parse(await(await response(endpoint(scope),token)).json());
}
export async function returnOrphanHelpdeskClaim(token:string,review:HelpdeskRecoveryReview) {
  const exact=helpdeskRecoveryReview.parse(review);
  const scope={school:exact.school,ticket:exact.ticket};
  const body=helpdeskRecoveryInput.parse({expectedRevision:exact.revision});
  const res=await response(endpoint(scope),token,body,'PUT');
  const receipt=helpdeskRecoveryReceipt.parse(await res.json());
  if(res.status!==200||!matchesHelpdeskRecoveryReceipt(exact,receipt))throw Error('Unconfirmed exact helpdesk recovery.');
  return receipt;
}
