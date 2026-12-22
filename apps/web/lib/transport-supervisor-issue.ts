import {z} from 'zod';
import {TRANSPORT_SUPERVISORS_MANAGE,transportSupervisorSubject} from './transport-supervisor-contracts.ts';
import {TRANSPORT_ROUTE_MANAGE,TRANSPORT_ROUTE_READ,transportRoute,transportStop} from './transport-staff-contracts.ts';

export function canReadTransportSupervisorOperation(permissions:readonly string[]){
  return permissions.includes(TRANSPORT_SUPERVISORS_MANAGE);
}
export function canIssueTransportSupervisor(permissions:readonly string[]){
  return canReadTransportSupervisorOperation(permissions)&&
    (permissions.includes(TRANSPORT_ROUTE_READ)||permissions.includes(TRANSPORT_ROUTE_MANAGE));
}
export const issueSubject=transportSupervisorSubject.refine(value=>value===value.trim()&&value.length>0&&!/[\p{Cs}\p{Cf}]/u.test(value));
// Manual FormData is USVString: unmatched UTF-16 surrogates become U+FFFD.
// Never query a substituted known account; stored receipt validation is unchanged.
export const knownIssueSubject=issueSubject.refine(value=>!value.includes('\uFFFD'));
// Do not normalize a wire or manually entered ID into another string.
export const issueCanonicalId=z.uuid().refine(value=>value===value.toLowerCase()&&value!=='00000000-0000-0000-0000-000000000000');
export const publishedIssueRoute=transportRoute.extend({id:issueCanonicalId,state:z.literal('PUBLISHED')}).strict();
export const exactIssueStop=z.strictObject({...transportStop.shape,id:issueCanonicalId})
  .refine(({pickup,dropOff})=>!!pickup||!!dropOff);
export const issueOperationId=issueCanonicalId;
export const reviewedIssueRevision=z.number().int().min(0).max(Number.MAX_SAFE_INTEGER);
export const issueReviewSchema=z.strictObject({
  school:issueCanonicalId,route:publishedIssueRoute,subject:knownIssueSubject,operationId:issueOperationId,
});
export type IssueReview=z.output<typeof issueReviewSchema>;
export const activeIssueReceipt=z.strictObject({id:issueCanonicalId,subject:issueSubject,active:z.literal(true)});

export const recordedIssueReceipt=z.strictObject({
  operationId:issueOperationId,grantId:issueCanonicalId,subject:issueSubject,expectedRouteRevision:reviewedIssueRevision,revoked:z.boolean(),
});
export type RecordedIssueReceipt=z.output<typeof recordedIssueReceipt>;

export function matchesReviewedIssue(receipt:RecordedIssueReceipt,review:IssueReview){
  return receipt.operationId===review.operationId&&receipt.subject===review.subject&&
    receipt.expectedRouteRevision===review.route.revision;
}

export function sameIssueRoute(left:z.output<typeof publishedIssueRoute>,right:z.output<typeof publishedIssueRoute>){
  return left.id===right.id&&left.code===right.code&&left.label===right.label&&left.revision===right.revision;
}
