import {z} from 'zod';
export const receiptCohortScope=z.string().length(36).regex(/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/).refine(s=>s!=='00000000-0000-0000-0000-000000000000');
const day=z.iso.date().refine(s=>s.length===10&&s>='1900-01-01'&&s<='9999-12-31');
const currency=z.string().length(3).regex(/^[A-Z]{3}$/);
const range={from:day,to:day,currency};
export const receiptCohortWindow=z.strictObject(range).refine(v=>v.from<=v.to&&Date.parse(v.to)-Date.parse(v.from)<=30*86_400_000);
export type ReceiptCohortWindow=z.output<typeof receiptCohortWindow>;
const count=z.number().int().min(0).max(10000),minor=z.string().min(1).max(36).regex(/^(0|[1-9][0-9]{0,35})(?![\s\S])/u);
const row=z.strictObject({receivedOn:day,grossCount:count.min(1),grossMinor:minor,currentlyReversedCount:count,currentlyReversedMinor:minor,currentlyActiveCount:count,currentlyActiveMinor:minor})
 .refine(r=>{
 if(![r.grossMinor,r.currentlyReversedMinor,r.currentlyActiveMinor].every(v=>minor.safeParse(v).success))return false;
 const gross=BigInt(r.grossMinor),reversed=BigInt(r.currentlyReversedMinor),active=BigInt(r.currentlyActiveMinor);
 return r.grossCount===r.currentlyReversedCount+r.currentlyActiveCount&&gross===reversed+active&&
  (r.currentlyReversedCount===0)===(reversed===0n)&&(r.currentlyActiveCount===0)===(active===0n)&&
  reversed>=BigInt(r.currentlyReversedCount)&&active>=BigInt(r.currentlyActiveCount);
 });
export const receiptCohortResult=z.strictObject({schoolId:receiptCohortScope,...range,currencyMinorDigits:z.number().int().min(0).max(3),
 schoolToday:day,timezone:z.string().min(1).max(64).regex(/^[A-Za-z][A-Za-z0-9_+-]*(?:\/[A-Za-z0-9_+-]+)*$/).refine(s=>!/[\r\n]/.test(s)),
 days:z.array(row).max(31)})
 .refine(v=>receiptCohortWindow.safeParse({from:v.from,to:v.to,currency:v.currency}).success&&v.to<v.schoolToday&&
 v.days.reduce((sum,r)=>sum+r.grossCount,0)<=10000&&v.days.every((r,i)=>r.receivedOn>=v.from&&r.receivedOn<=v.to&&(!i||v.days[i-1].receivedOn<r.receivedOn)));
export type ReceiptCohortResult=z.output<typeof receiptCohortResult>;
export function exactReceiptCohort(schoolId:string,window:ReceiptCohortWindow,result:ReceiptCohortResult){
 return result.schoolId===schoolId&&result.currency===window.currency&&result.from===window.from&&result.to===window.to;
}
export function receiptCohortPagePath(schoolId:string){return '/workspace/'+receiptCohortScope.parse(schoolId)+'/fees/recorded-receipt-summary';}
export function receiptCohortApiPath(schoolId:string,window:ReceiptCohortWindow){
 return '/api/v1/schools/'+receiptCohortScope.parse(schoolId)+'/fee-recorded-receipt-summary?'+new URLSearchParams(receiptCohortWindow.parse(window));
}
export function exactReceiptAmount(raw:string,digits:number){
 const value=BigInt(raw).toString();
 if(digits===0)return value;
 const padded=value.padStart(digits+1,'0');return padded.slice(0,-digits)+'.'+padded.slice(-digits);
}
export function receiptCohortTotals(result:ReceiptCohortResult){
 const totals={grossCount:0,grossMinor:0n,currentlyReversedCount:0,currentlyReversedMinor:0n,currentlyActiveCount:0,currentlyActiveMinor:0n};
 for(const row of result.days){
  totals.grossCount+=row.grossCount;totals.grossMinor+=BigInt(row.grossMinor);
  totals.currentlyReversedCount+=row.currentlyReversedCount;totals.currentlyReversedMinor+=BigInt(row.currentlyReversedMinor);
  totals.currentlyActiveCount+=row.currentlyActiveCount;totals.currentlyActiveMinor+=BigInt(row.currentlyActiveMinor);
 }
 return totals;
}
