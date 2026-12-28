import { createHash } from 'node:crypto';
import { EncryptJWT, jwtDecrypt } from 'jose';
import { z } from 'zod';
import { myMaintenanceChoice, type MyMaintenanceChoice } from './my-facility-maintenance-contracts.ts';

const audience='eduverse-my-facility-maintenance';
const issuer='eduverse-web';
const hash = (token:string) => createHash('sha256').update(token).digest('hex');
const claims=z.object({school:z.uuid(), binding:z.string().regex(/^[a-f0-9]{64}$/), selection:myMaintenanceChoice});
export async function sealMyMaintenance(key:Uint8Array, token:string, school:string, selection:MyMaintenanceChoice) {
  return new EncryptJWT(claims.parse({school,binding:hash(token),selection})).setProtectedHeader({alg:'dir',enc:'A256GCM'})
    .setIssuer(issuer).setAudience(audience).setIssuedAt().setExpirationTime('10m').encrypt(key);
}
export async function openMyMaintenanceWithExpiry(key:Uint8Array, token:string, school:string, sealed:string) {
  if (sealed.length>3000) return null;
  try {
    const {payload}=await jwtDecrypt(sealed,key,{
      issuer,audience,keyManagementAlgorithms:['dir'],contentEncryptionAlgorithms:['A256GCM'],requiredClaims:['iat','exp'],maxTokenAge:'10m',
    });
    const result=claims.parse(payload);
    return result.school===school && result.binding===hash(token) && typeof payload.exp==='number'
      ? {selection:result.selection,expiresAt:payload.exp*1000} : null;
  } catch { return null; }
}

export async function openMyMaintenance(key:Uint8Array, token:string, school:string, sealed:string) {
  return (await openMyMaintenanceWithExpiry(key,token,school,sealed))?.selection??null;
}
