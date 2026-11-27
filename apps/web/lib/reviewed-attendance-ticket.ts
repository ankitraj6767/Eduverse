import {timingSafeEqual} from 'node:crypto';
import {EncryptJWT,jwtDecrypt} from 'jose';
import {z} from 'zod';
import {reviewedAttendanceAttempt,reviewedAttendanceSessionBinding,type ReviewedAttendanceAttempt} from './reviewed-attendance-contracts.ts';

const issuer='eduverse-web',audience='eduverse-review-attendance-v1';
const claims=z.object({session:reviewedAttendanceSessionBinding,attempt:reviewedAttendanceAttempt});
const ttl='7m';
export async function sealReviewedAttendance(key:Uint8Array,session:string,attempt:ReviewedAttendanceAttempt) {
  return new EncryptJWT(claims.parse({session,attempt})).setProtectedHeader({alg:'dir',enc:'A256GCM'})
    .setIssuer(issuer).setAudience(audience).setIssuedAt().setExpirationTime(ttl).encrypt(key);
}
export async function openReviewedAttendance(key:Uint8Array,session:string,ticket:string) {
  if(typeof ticket!=='string'||ticket.length>10_000||!reviewedAttendanceSessionBinding.safeParse(session).success)return null;
  try {
    const {payload}=await jwtDecrypt(ticket,key,{issuer,audience,keyManagementAlgorithms:['dir'],contentEncryptionAlgorithms:['A256GCM'],
      requiredClaims:['iat','exp'],maxTokenAge:ttl});
    const parsed=claims.parse(payload);
    return timingSafeEqual(Buffer.from(parsed.session,'hex'),Buffer.from(session,'hex'))?parsed.attempt:null;
  } catch {return null;}
}
