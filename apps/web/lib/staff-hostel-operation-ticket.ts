import {createHash} from 'node:crypto';
import {EncryptJWT,jwtDecrypt} from 'jose';
import {z} from 'zod';
import {hostelMarkInstruction,rollCallId,roomRollCallScope,type HostelMarkInstruction,type RoomRollCallScope}
  from './hostel-attendance-contracts.ts';

const issuer='eduverse-web',audience='eduverse-staff-original-hostel-attendance';
const expirySeconds=10*60;
const binding=(token:string)=>createHash('sha256').update(token).digest('hex');
const claim=z.strictObject({
  scope:roomRollCallScope,allocation:rollCallId,original:hostelMarkInstruction,binding:z.string().regex(/^[0-9a-f]{64}$/),
});

/** Encrypted after same-school authorization, before the original send. Only uncertain sends receive a ticket. */
export async function sealOwnHostelOperation(key:Uint8Array,token:string,scope:RoomRollCallScope,
  allocation:string,original:HostelMarkInstruction){
  if(!token)throw new Error('Current hostel marker unavailable');
  const source=claim.parse({scope,allocation,original,binding:binding(token)});
  return new EncryptJWT(source).setProtectedHeader({alg:'dir',enc:'A256GCM'}).setIssuer(issuer).setAudience(audience)
    .setIssuedAt().setExpirationTime(Math.floor(Date.now()/1000)+expirySeconds).encrypt(key);
}

export async function openOwnHostelOperation(key:Uint8Array,token:string,raw:RoomRollCallScope,ticket:string){
  if(!token||ticket.length>1536)return null;
  const scope=roomRollCallScope.safeParse(raw);
  if(!scope.success)return null;
  try{
    const {payload}=await jwtDecrypt(ticket,key,{issuer,audience,keyManagementAlgorithms:['dir'],
      contentEncryptionAlgorithms:['A256GCM'],requiredClaims:['iat','exp'],maxTokenAge:expirySeconds});
    const {iss,aud,iat,exp,...data}=payload;
    if(typeof iat!=='number'||typeof exp!=='number'||exp<=iat||exp-iat>expirySeconds||
      iss!==issuer||aud!==audience)return null;
    const exact=claim.parse(data);
    if(exact.binding!==binding(token)||exact.scope.school!==scope.data.school||
      exact.scope.building!==scope.data.building||exact.scope.room!==scope.data.room)return null;
    return {allocation:exact.allocation,original:exact.original};
  }catch{return null;}
}
