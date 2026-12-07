import 'server-only';
import {z} from 'zod';
import {response} from './api';
import {STOCK_ALERT_PAGE,stockAlertCapabilitySchema,stockAlertId,stockLowRow,stockThresholdInstruction,stockThresholdReceipt,
  type StockThresholdInstruction,type StockThresholdReceipt} from './stock-alert-contracts';

const root=(school:string)=>'/api/v1/schools/'+stockAlertId.parse(school)+'/inventory/stock';
const low=(school:string)=>root(school)+'/low-stock';
const exact=(school:string,item:string)=>root(school)+'/items/'+stockAlertId.parse(item)+'/low-stock-threshold';
export async function schoolStockAlertCapability(token:string,school:string){
  return stockAlertCapabilitySchema.parse(await(await response(low(school)+'/capabilities',token)).json());
}
export class StockLowPageUnavailable extends Error {}
export async function listSchoolLowStock(token:string,school:string,after?:string){
  const query=new URLSearchParams({limit:String(STOCK_ALERT_PAGE+1),...(after?{after:stockAlertId.parse(after)}:{})});
  const result=await response(low(school)+'?'+query,token);
  // An incomplete page proves neither a shortage nor an empty queue.
  if(result.status!==200||result.headers.has('Content-Range')){
    await result.body?.cancel().catch(()=>{});
    throw new StockLowPageUnavailable('Incomplete low-stock page');
  }
  const rows=z.array(stockLowRow).max(STOCK_ALERT_PAGE+1).parse(await result.json());
  if(rows.some((row,index)=>row.itemId<=(index?rows[index-1].itemId:after??'')))throw new Error('Unexpected low-stock page order');
  return rows;
}
export async function exactStockThreshold(token:string,school:string,item:string){
  const row=stockThresholdReceipt.parse(await(await response(exact(school,item),token)).json());
  if(row.itemId!==item)throw new Error('Unexpected exact alert configuration');
  return row;
}
export async function saveStockThreshold(token:string,school:string,before:StockThresholdReceipt,raw:StockThresholdInstruction){
  const input=stockThresholdInstruction.parse(raw);
  const res=await response(exact(school,before.itemId),token,input,'PUT');
  const row=stockThresholdReceipt.parse(await res.json());
  const expected=input.expectedRevision+(before.threshold===input.threshold?0:1);
  if(res.status!==200||row.itemId!==before.itemId||row.threshold!==input.threshold||row.revision!==expected)
    throw new Error('Exact stock threshold change not confirmed');
  return row;
}
