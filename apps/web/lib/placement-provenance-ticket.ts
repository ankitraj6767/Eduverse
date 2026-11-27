import {createHash} from 'node:crypto';
import {EncryptJWT,jwtDecrypt} from 'jose';
import {z} from 'zod';
import {placementProvenanceScope,type PlacementProvenanceScope} from './placement-provenance-contracts.ts';

const issuer='eduverse-web',audience='eduverse-placement-provenance-v1',ttl='8m';
const envelope=z.object({actor:z.string().regex(/^[0-9a-f]{64}$/),scope:placementProvenanceScope});
const hash=(token:string)=>createHash('sha256').update(token).digest('hex');

export async function sealPlacementProvenance(key:Uint8Array,token:string,scope:PlacementProvenanceScope) {
  return new EncryptJWT(envelope.parse({actor:hash(token),scope})).setProtectedHeader({alg:'dir',enc:'A256GCM'})
    .setIssuer(issuer).setAudience(audience).setIssuedAt().setExpirationTime(ttl).encrypt(key);
}
export async function openPlacementProvenance(key:Uint8Array,token:string,school:string,value:string) {
  if(typeof value!=='string'||value.length>1800)return null;
  try{
    const {payload}=await jwtDecrypt(value,key,{issuer,audience,keyManagementAlgorithms:['dir'],contentEncryptionAlgorithms:['A256GCM'],
      requiredClaims:['iat','exp'],maxTokenAge:ttl});
    const result=envelope.parse(payload);
    return result.actor===hash(token)&&result.scope.school===school?result.scope:null;
  }catch{return null;}
}
