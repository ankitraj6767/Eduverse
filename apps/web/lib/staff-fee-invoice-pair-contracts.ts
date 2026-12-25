import {z} from 'zod';
const uuid=z.uuid().refine(v=>v===v.toLowerCase()&&v!=='00000000-0000-0000-0000-000000000000');
export const invoicePair=z.strictObject({schoolId:uuid,planId:uuid,studentId:uuid});
export type InvoicePair=z.output<typeof invoicePair>;
export const invoicePairLocator=invoicePair.extend({invoiceId:uuid}).strict();
export type InvoicePairObservation={kind:'found';invoiceId:string}|{kind:'absent'|'unavailable'};
export const invoicePairPath=(raw:InvoicePair)=>{
  const pair=invoicePair.parse(raw);
  return '/api/v1/schools/'+pair.schoolId+'/fee-plans/'+pair.planId+'/draft-invoices/'+pair.studentId;
};
