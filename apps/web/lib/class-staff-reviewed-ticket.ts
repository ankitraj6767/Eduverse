import 'server-only';
import {createHash} from 'node:crypto';
import {EncryptJWT,jwtDecrypt} from 'jose';
import {z} from 'zod';
import {type ClassStaffScope} from './class-staff-inspection-contracts.ts';
import {classStaffInspectionProof,classStaffChangeReview,type ClassStaffInspectionProof,type ClassStaffChangeReview} from './class-staff-reviewed-contracts.ts';

const issuer='eduverse-web',audience=(phase:string)=>'eduverse-class-staff-reviewed-'+phase;
// Fingerprint the server-held bearer session, binding the exact actor's token
// rather than trusting a submitted or decoded account claim.
const binding=(token:string)=>createHash('sha256').update(token).digest('hex');
const inspectionClaims=z.object({proof:classStaffInspectionProof,binding:z.string().regex(/^[a-f0-9]{64}$/)});
const reviewClaims=z.object({proof:classStaffChangeReview,binding:z.string().regex(/^[a-f0-9]{64}$/)});
async function seal(key:Uint8Array,token:string,phase:string,proof:ClassStaffInspectionProof|ClassStaffChangeReview){
  return new EncryptJWT({proof,binding:binding(token)}).setProtectedHeader({alg:'dir',enc:'A256GCM'})
    .setIssuer(issuer).setAudience(audience(phase)).setIssuedAt().setExpirationTime('5m').encrypt(key);
}
async function open(key:Uint8Array,phase:string,raw:string){
  if(typeof raw!=='string'||raw.length>4096)throw new Error('Invalid review ticket');
  const {payload}=await jwtDecrypt(raw,key,{issuer,audience:audience(phase),keyManagementAlgorithms:['dir'],
    contentEncryptionAlgorithms:['A256GCM'],requiredClaims:['iat','exp'],maxTokenAge:'5m'});
  return payload;
}
const matches=(a:ClassStaffScope,b:ClassStaffScope)=>a.school===b.school&&a.year===b.year&&a.cls===b.cls;
export const sealClassStaffInspection=(key:Uint8Array,token:string,proof:ClassStaffInspectionProof)=>
  seal(key,token,'inspect',classStaffInspectionProof.parse(proof));
export const sealClassStaffChange=(key:Uint8Array,token:string,proof:ClassStaffChangeReview)=>
  seal(key,token,'confirm',classStaffChangeReview.parse(proof));
export async function openClassStaffInspection(key:Uint8Array,token:string,scope:ClassStaffScope,raw:string){
  try{const {proof,binding:bound}=inspectionClaims.parse(await open(key,'inspect',raw));
    return bound===binding(token)&&matches(scope,proof.scope)?proof:null;
  }catch{return null;}
}
export async function openClassStaffChange(key:Uint8Array,token:string,scope:ClassStaffScope,raw:string){
  try{const {proof,binding:bound}=reviewClaims.parse(await open(key,'confirm',raw));
    return bound===binding(token)&&matches(scope,proof.scope)?proof:null;
  }catch{return null;}
}
