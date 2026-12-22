import 'server-only';
import {ApiError,memberships} from '../../../../../lib/api';
import {sessionToken} from '../../../../../lib/auth';
import {hasAcademicRolloverGrants} from '../../../../../lib/academic-rollover-contracts';
import {learnerReviewId} from '../../../../../lib/academic-rollover-learner-review-contracts';
import {readReviewedLearnerCapability} from '../../../../../lib/academic-rollover-learner-review-api';

export async function individualRolloverAccess(rawSchool:string){
  const schoolId=learnerReviewId.parse(rawSchool);
  const token=await sessionToken();
  if(!token)throw new ApiError(401);
  const exact=(await memberships(token,{requireCompleteResponse:true})).filter(row=>row.id===schoolId);
  if(exact.length!==1||!hasAcademicRolloverGrants(exact[0].permissions))throw new ApiError(403);
  await readReviewedLearnerCapability(token,schoolId);
  return {school:exact[0],token};
}
