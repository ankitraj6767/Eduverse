import {z} from 'zod';
import {stockRegisterQuery} from './stock-register-contracts.ts';
const id=z.uuid().refine(s=>s.length===36&&s===s.toLowerCase()&&s!=='00000000-0000-0000-0000-000000000000');
const day=z.iso.date().refine(s=>s.length===10&&s>='0001-01-01');
export const stockSummaryScope=z.strictObject({schoolId:id,itemId:id});
export type StockSummaryScope=z.output<typeof stockSummaryScope>;
export const stockSummaryWindow=z.strictObject({from:day,to:day}).refine(w=>w.from<=w.to&&Date.parse(w.to)-Date.parse(w.from)<=30*86_400_000);
export type StockSummaryWindow=z.output<typeof stockSummaryWindow>;
export const stockSummaryQuery=z.strictObject({selection:stockRegisterQuery.shape.selection.unwrap(),from:z.unknown().optional(),to:z.unknown().optional()});
const count=z.number().int().min(0).max(Number.MAX_SAFE_INTEGER);
const unit=z.string().min(1).max(32).refine(s=>s.trim().length>0&&!/[\p{Cc}\p{Cs}]/u.test(s));
const row=z.strictObject({day,receiptCount:count,receivedQuantity:count,usedCount:count,usedQuantity:count})
 .refine(r=>(r.receiptCount>0||r.usedCount>0)&&(r.receiptCount===0)===(r.receivedQuantity===0)&&(r.usedCount===0)===(r.usedQuantity===0)&&
   r.receivedQuantity>=r.receiptCount&&r.usedQuantity>=r.usedCount);
export const recordedStockSummary=z.strictObject({...stockSummaryScope.shape,unitLabel:unit,from:day,to:day,days:z.array(row).max(31)})
 .refine(v=>stockSummaryWindow.safeParse({from:v.from,to:v.to}).success&&v.days.every((r,i)=>r.day>=v.from&&r.day<=v.to&&(!i||v.days[i-1].day<r.day)));
export type RecordedStockSummary=z.output<typeof recordedStockSummary>;
export function exactStockSummary(scope:StockSummaryScope,window:StockSummaryWindow,result:RecordedStockSummary){
 return result.schoolId===scope.schoolId&&result.itemId===scope.itemId&&result.from===window.from&&result.to===window.to;
}
export function stockSummaryApiPath(raw:StockSummaryScope,rawWindow:StockSummaryWindow){
 const scope=stockSummaryScope.parse(raw),window=stockSummaryWindow.parse(rawWindow);
 return '/api/v1/schools/'+scope.schoolId+'/inventory/stock/items/'+scope.itemId+'/movement-summary?'+new URLSearchParams(window);
}
