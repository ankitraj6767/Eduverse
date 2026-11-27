import {timingSafeEqual} from 'node:crypto';
import {EncryptJWT,jwtDecrypt} from 'jose';
import {z} from 'zod';
import {staffTimeAttempt,type StaffTimeAttempt} from './my-staff-time-contracts.ts';

const issuer='eduverse-web',audience='eduverse-own-staff-time-v1',ttl='7m';
const binding=z.string().regex(/^[0-9a-f]{64}$/);
const claims=z.object({session:binding,attempt:staffTimeAttempt});

export async function sealOwnStaffTime(key:Uint8Array,session:string,attempt:StaffTimeAttempt) {
  return new EncryptJWT(claims.parse({session,attempt})).setProtectedHeader({alg:'dir',enc:'A256GCM'})
    .setIssuer(issuer).setAudience(audience).setIssuedAt().setExpirationTime(ttl).encrypt(key);
}
export async function openOwnStaffTime(key:Uint8Array,session:string,encoded:string) {
  if(typeof encoded!=='string'||encoded.length>1600||!binding.safeParse(session).success)return null;
  try {
    const {payload}=await jwtDecrypt(encoded,key,{issuer,audience,keyManagementAlgorithms:['dir'],contentEncryptionAlgorithms:['A256GCM'],
      requiredClaims:['iat','exp'],maxTokenAge:ttl});
    const parsed=claims.parse(payload);
    return timingSafeEqual(Buffer.from(parsed.session,'hex'),Buffer.from(session,'hex'))?parsed.attempt:null;
  }catch{return null;}
}
