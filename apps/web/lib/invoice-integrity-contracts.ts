import {z} from 'zod';
import {calendarDay} from './calendar-event-contracts.ts';
import {invoiceIntegrityCurrency,invoiceIntegrityMinor,invoiceIntegrityMinorDigits} from './invoice-integrity-money.ts';

export const invoiceIntegrityId=z.uuid().transform(value=>value.toLowerCase());
export const invoiceIntegrityScope=z.object({schoolId:invoiceIntegrityId,invoiceId:invoiceIntegrityId});
export const invoiceIntegrityStatus=z.enum(['UNRECORDED','PARTIALLY_RECORDED','FULLY_RECORDED','NEEDS_REVIEW']);
export const invoiceIntegrityDiscrepancy=z.enum(['MISSING_ISSUED_LINES','INVALID_LINE_SEQUENCE','INVALID_LINE_SCHEDULE',
  'UNSUPPORTED_CURRENCY','RECEIPT_PARTITION_MISMATCH','RECEIPT_EXCEEDS_INVOICE','ACTIVE_EXCEEDS_INVOICE']);
export const INTEGRITY_STATUS_LABELS={
  UNRECORDED:'Unrecorded',PARTIALLY_RECORDED:'Partially recorded',FULLY_RECORDED:'Fully recorded',NEEDS_REVIEW:'Needs review',
};
export const INTEGRITY_DISCREPANCY_LABELS={
  MISSING_ISSUED_LINES:'Issued invoice lines are missing.',
  INVALID_LINE_SEQUENCE:'The issued line sequence has gaps or is inconsistent.',
  INVALID_LINE_SCHEDULE:'The issued due-date schedule is invalid.',
  UNSUPPORTED_CURRENCY:'A currency precision is not available for this invoice.',
  RECEIPT_PARTITION_MISMATCH:'Active and reversed ledger totals do not match all entries.',
  RECEIPT_EXCEEDS_INVOICE:'A recorded ledger entry exceeds the invoice amount.',
  ACTIVE_EXCEEDS_INVOICE:'Active recorded amounts exceed the invoice amount.',
};
export const invoiceIntegrityView=z.object({
  currency:invoiceIntegrityCurrency,currencyMinorDigits:invoiceIntegrityMinorDigits.nullable(),schoolToday:calendarDay,
  invoiceMinor:invoiceIntegrityMinor,scheduledThroughTodayMinor:invoiceIntegrityMinor.nullable(),
  grossRecordedMinor:invoiceIntegrityMinor,reversedMinor:invoiceIntegrityMinor,activeRecordedMinor:invoiceIntegrityMinor,
  remainingMinor:invoiceIntegrityMinor.nullable(),status:invoiceIntegrityStatus,
  discrepancies:z.array(invoiceIntegrityDiscrepancy).max(invoiceIntegrityDiscrepancy.options.length)
    .refine(rows=>new Set(rows).size===rows.length),
}).refine(row=>{
  // The API can only attest the scheduled total when its issued lines and due-date schedule are valid.
  const scheduleUnverified=row.discrepancies.some(flag=>flag==='MISSING_ISSUED_LINES'||
    flag==='INVALID_LINE_SEQUENCE'||flag==='INVALID_LINE_SCHEDULE');
  if((row.scheduledThroughTodayMinor===null)!==scheduleUnverified)return false;
  if(row.discrepancies.length>0)return row.status==='NEEDS_REVIEW'&&row.remainingMinor===null;
  if(row.status==='NEEDS_REVIEW'||row.currencyMinorDigits===null||row.scheduledThroughTodayMinor===null||row.remainingMinor===null)return false;
  const invoice=BigInt(row.invoiceMinor),active=BigInt(row.activeRecordedMinor),reversed=BigInt(row.reversedMinor),gross=BigInt(row.grossRecordedMinor);
  if(invoice<=0n||active+reversed!==gross||active>invoice||BigInt(row.remainingMinor)!==invoice-active||
    BigInt(row.scheduledThroughTodayMinor)>invoice)return false;
  return row.status===(active===0n?'UNRECORDED':active===invoice?'FULLY_RECORDED':'PARTIALLY_RECORDED');
});
export type InvoiceIntegrityView=z.output<typeof invoiceIntegrityView>;
export type InvoiceIntegrityScope=z.output<typeof invoiceIntegrityScope>;
export function invoiceIntegrityPath(schoolId:string,invoiceId:string){
  const scope=invoiceIntegrityScope.parse({schoolId,invoiceId});
  return '/workspace/'+scope.schoolId+'/fees/invoices/'+scope.invoiceId+'/integrity';
}
