import 'server-only';

import {createHash} from 'node:crypto';
import {EncryptJWT,jwtDecrypt} from 'jose';
import {z} from 'zod';
import {admissionCaseSchema,admissionEnrollment,admissionReturnScope} from './admission-contracts';
import {enrollment} from './admissions';
import {response} from './api';
import {INVOICE_PAGE_SIZE,invoiceSummarySchema,type InvoiceSummary} from './fee-invoice-contracts';
import {staffInvoice} from './fee-invoices';
import {readInvoiceIntegrity} from './invoice-integrity-api';

const id=z.uuid(), selection=z.string().min(30).max(1800);
export const invoiceReviewQuery=z.strictObject({selection,invoice:id.optional()});
const hash=z.string().regex(/^[0-9a-f]{64}$/);
const review=z.strictObject({
  school:id,caseReturn:admissionReturnScope,revision:z.number().int().min(0).max(Number.MAX_SAFE_INTEGER),
  student:id,enrolledAt:admissionEnrollment.shape.enrolledAt,after:id.optional(),
});
type Review=z.output<typeof review>;
const tokenClaims=z.object({actor:hash,review});
const issuer='eduverse-web',audience='eduverse-admission-offline-invoice-review-v1',ttl='8m';
const binding=(value:string)=>createHash('sha256').update(value).digest('hex');
const base=(school:string)=>'/api/v1/schools/'+id.parse(school);

export function canReviewAdmissionInvoices(grants:readonly string[]){
  return ['admissions.read','students.read','fees.read'].every(grant=>grants.includes(grant));
}
export function admissionInvoiceReviewPath(school:string,caseId:string,ticket:string,invoice?:string){
  const query=invoiceReviewQuery.parse({selection:ticket,invoice});
  return '/workspace/'+id.parse(school)+'/admissions/'+id.parse(caseId)+'/invoice-review?'+
    new URLSearchParams({selection:query.selection,...(query.invoice?{invoice:query.invoice}:{})});
}
export async function sealAdmissionInvoiceReview(key:Uint8Array,token:string,value:Review){
  return new EncryptJWT(tokenClaims.parse({actor:binding(token),review:value})).setProtectedHeader({alg:'dir',enc:'A256GCM'})
    .setIssuer(issuer).setAudience(audience).setIssuedAt().setExpirationTime(ttl).encrypt(key);
}
export async function openAdmissionInvoiceReview(key:Uint8Array,token:string,school:string,caseId:string,ticket:string){
  if(!selection.safeParse(ticket).success)return null;
  try{
    const {payload}=await jwtDecrypt(ticket,key,{issuer,audience,keyManagementAlgorithms:['dir'],contentEncryptionAlgorithms:['A256GCM'],
      requiredClaims:['iat','exp'],maxTokenAge:ttl});
    const claims=tokenClaims.parse(payload);
    return claims.actor===binding(token)&&claims.review.school===school&&claims.review.caseReturn.caseId===caseId?claims.review:null;
  }catch{return null;}
}
export class IncompleteAdmissionInvoiceReview extends Error {}

async function complete(path:string,token:string){
  const reply=await response(path,token);
  if(reply.status!==200||reply.headers.has('Content-Range')){
    void reply.body?.cancel().catch(()=>{});
    throw new IncompleteAdmissionInvoiceReview('Incomplete admission invoice read');
  }
  return reply.json() as Promise<unknown>;
}

export async function currentAdmissionInvoiceEnrollment(token:string,scope:Review){
  const school=scope.school,caseId=scope.caseReturn.caseId;
  const record=admissionCaseSchema.parse(await complete(base(school)+'/admission-cases/'+caseId,token));
  if(record.id!==caseId||record.revision!==scope.revision||record.outcome!=='ADMITTED')return null;
  const enrolled=await enrollment(token,school,caseId);
  if(!enrolled||enrolled.studentId!==scope.student||enrolled.enrolledAt!==scope.enrolledAt)return null;
  return enrolled;
}

export async function admissionInvoiceOptions(token:string,scope:Review){
  const params=new URLSearchParams({limit:String(INVOICE_PAGE_SIZE+1),...(scope.after?{after:scope.after}:{})});
  const rows=z.array(invoiceSummarySchema).max(INVOICE_PAGE_SIZE+1)
    .parse(await complete(base(scope.school)+'/fee-invoices?'+params,token));
  // Validate the unfiltered native keyset including lookahead. The cursor
  // belongs to this staff directory page, not to the filtered student's rows.
  let previous=scope.after?.toLowerCase()??'';
  for(const row of rows){
    if(row.id.toLowerCase()<=previous)throw new IncompleteAdmissionInvoiceReview('Unverified invoice page order');
    previous=row.id.toLowerCase();
  }
  const visible=rows.slice(0,INVOICE_PAGE_SIZE);
  return {rows:visible.filter(row=>row.studentId===scope.student&&row.state==='ISSUED'),
    next:rows.length>INVOICE_PAGE_SIZE?visible.at(-1)?.id:undefined};
}

export async function reviewedAdmissionInvoice(token:string,scope:Review,invoiceId:string){
  const detail=await staffInvoice(token,scope.school,invoiceId,{requireCompleteResponse:true});
  return detail.invoice.studentId===scope.student&&detail.invoice.state==='ISSUED'?detail:null;
}

export async function matchingAdmissionInvoiceIntegrity(token:string,schoolId:string,summary:InvoiceSummary,totalMinor:number){
  const view=await readInvoiceIntegrity(token,{schoolId,invoiceId:summary.id});
  // The aggregate is addressed by the same already verified invoice ID. Agree
  // with its immutable issued-line total and currency before showing amounts.
  if(view.currency!==summary.currency||view.currencyMinorDigits!==summary.currencyMinorDigits||view.invoiceMinor!==String(totalMinor))
    throw new IncompleteAdmissionInvoiceReview('Invoice and offline ledger totals could not be reconciled');
  return view;
}
