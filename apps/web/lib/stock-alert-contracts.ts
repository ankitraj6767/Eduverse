import {z} from 'zod';

export const STOCK_ALERT_READ='inventory.stock.alerts.read',STOCK_ALERT_MANAGE='inventory.stock.alerts.manage';
export const STOCK_ALERT_GRANTS=[STOCK_ALERT_READ,STOCK_ALERT_MANAGE] as const;
export const STOCK_ALERT_PAGE=20,MAX_STOCK_THRESHOLD=1_000_000_000;
export const stockAlertId=z.uuid().transform(value=>value.toLowerCase());
const quantity=z.number().int().nonnegative().max(MAX_STOCK_THRESHOLD);
const revision=z.number().int().nonnegative().max(Number.MAX_SAFE_INTEGER);
const text=(limit:number)=>z.string().min(1).max(limit).regex(/^[^\p{Cc}]+$/u);
export const stockAlertCapabilitySchema=z.strictObject({canRead:z.boolean(),canManage:z.boolean()})
  .refine(flags=>flags.canRead||flags.canManage);
export const stockLowRow=z.strictObject({
  itemId:stockAlertId,code:z.string().regex(/^[A-Z0-9][A-Z0-9._-]{0,39}$/),label:text(120),unitLabel:text(32),quantity,threshold:quantity,
}).refine(row=>row.quantity<=row.threshold);
export const stockThresholdReceipt=z.strictObject({itemId:stockAlertId,threshold:quantity.nullable(),revision})
  .refine(row=>row.revision>0||row.threshold===null);
export const stockThresholdInstruction=z.strictObject({threshold:quantity.nullable(),expectedRevision:revision.max(Number.MAX_SAFE_INTEGER-1)});
export const stockAlertQuery=z.strictObject({after:stockAlertId.optional(),item:stockAlertId.optional()})
  .refine(value=>!value.after||!value.item);
export const stockThresholdInput=z.discriminatedUnion('mode',[
  z.strictObject({mode:z.literal('disable')}),
  z.strictObject({mode:z.literal('set'),value:z.string().regex(/^(0|[1-9]\d{0,9})$/).transform(Number).pipe(quantity)}),
]).transform(input=>input.mode==='disable'?null:input.value);
export type StockAlertCapability=z.output<typeof stockAlertCapabilitySchema>;
export type StockThresholdReceipt=z.output<typeof stockThresholdReceipt>;
export type StockThresholdInstruction=z.output<typeof stockThresholdInstruction>;
export function stockAlertGrants(permissions:readonly string[],capability:StockAlertCapability){
  return {canRead:permissions.includes(STOCK_ALERT_READ)&&capability.canRead,canManage:permissions.includes(STOCK_ALERT_MANAGE)&&capability.canManage};
}
export function stockAlertPath(school:string,item?:string,after?:string){
  if(item&&after)throw new Error('Exact stock threshold cannot have a queue cursor');
  const root='/workspace/'+stockAlertId.parse(school)+'/stock-alerts';
  return item?root+'/'+stockAlertId.parse(item):after?root+'?'+new URLSearchParams({after:stockAlertId.parse(after)}):root;
}
