import 'server-only';
import { createHash, randomUUID } from 'node:crypto';
import { EncryptJWT, jwtDecrypt } from 'jose';
import { key } from './auth';
import { reviewTicketPayload, type LoanReviewSummary } from './library-circulation-contracts';

const AUDIENCE = 'eduverse-library-issue-review';
const ISSUER = 'eduverse-web';
const digest = (token:string) => createHash('sha256').update(token).digest('hex');
export async function sealLoanReview(token:string, school:string, input:LoanReviewSummary & {bookId:string; copyId:string; studentId:string}) {
  const content = reviewTicketPayload.parse({...input, school, session:digest(token), operationId:randomUUID()});
  return new EncryptJWT(content).setProtectedHeader({alg:'dir', enc:'A256GCM'})
    .setIssuer(ISSUER).setAudience(AUDIENCE).setIssuedAt().setExpirationTime('20m').encrypt(key());
}
export async function openLoanReview(raw:unknown, token:string, school:string) {
  if (typeof raw !== 'string' || raw.length > 2400) return null;
  try {
    const {payload} = await jwtDecrypt(raw, key(), {
      issuer:ISSUER, audience:AUDIENCE, keyManagementAlgorithms:['dir'], contentEncryptionAlgorithms:['A256GCM'],
      requiredClaims:['iat','exp'],
    });
    const selection = reviewTicketPayload.parse(payload);
    return selection.school === school && selection.session === digest(token) ? selection : null;
  } catch { return null; }
}
