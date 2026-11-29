import 'server-only';
import { createHash } from 'node:crypto';
import { EncryptJWT, jwtDecrypt } from 'jose';
import { z } from 'zod';
import { academicPlacementToken, openAcademicPlacement } from './academic-placement-entry.ts';
import { schoolIdSchema } from './contracts.ts';

const issuer = 'eduverse-web';
const audience = 'eduverse-attendance-placement-return';
const claim = z.strictObject({
  school:schoolIdSchema, year:schoolIdSchema, classId:schoolIdSchema,
  placement:academicPlacementToken, binding:z.string().regex(/^[a-f0-9]{64}$/),
});
const bind = (token:string) => createHash('sha256').update(token).digest('hex');
export const attendancePlacementReturnToken = z.string().min(80).max(2400)
  .regex(/^[A-Za-z0-9_-]+\.\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$/);
type ClassScope = Pick<z.output<typeof claim>,'school'|'year'|'classId'>;

export async function sealAttendancePlacementReturn(key:Uint8Array, token:string, scope:ClassScope, placement:string) {
  return attendancePlacementReturnToken.parse(await new EncryptJWT(claim.parse({...scope, placement, binding:bind(token)}))
    .setProtectedHeader({alg:'dir',enc:'A256GCM'}).setIssuer(issuer).setAudience(audience)
    .setIssuedAt().setExpirationTime('10m').encrypt(key));
}

export async function openAttendancePlacementReturn(key:Uint8Array, token:string, scope:ClassScope, value:string) {
  const selection=attendancePlacementReturnToken.safeParse(value);
  if(!selection.success)return null;
  try {
    const {payload}=await jwtDecrypt(selection.data,key,{issuer,audience,keyManagementAlgorithms:['dir'],
      contentEncryptionAlgorithms:['A256GCM'],requiredClaims:['iat','exp'],maxTokenAge:'10m'});
    const entry=claim.parse({school:payload.school,year:payload.year,classId:payload.classId,
      placement:payload.placement,binding:payload.binding});
    if(entry.school!==scope.school||entry.year!==scope.year||entry.classId!==scope.classId||entry.binding!==bind(token))return null;
    const placement=await openAcademicPlacement(key,entry.placement,token,scope.school);
    // The nested ticket is an existing origin entry, never a placement confirmation.
    return placement&&!placement.target ? {selection:entry.placement,studentId:placement.student} : null;
  } catch { return null; }
}
