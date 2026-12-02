import { z } from 'zod';

const id = z.uuid().refine((value) => value === value.toLowerCase());
const exact = { category: id, facility: id };
const opaque = z.string().min(80).max(3000).regex(/^[A-Za-z0-9_-]+\.\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$/);
const revision = z.number().int().min(0).max(3);
export const MY_MAINTENANCE_PAGE = 24;
export const maintenanceKind = z.enum(['LIGHTING','PLUMBING','HVAC','EQUIPMENT','FURNISHINGS','SURFACE','OTHER']);
export const maintenanceState = z.enum(['OPEN','TRIAGED','IN_PROGRESS','RESOLVED','DECLINED','CANCELLED']);
const dateTime = z.iso.datetime({ offset:true });
export const physicalMaintenanceSummary = z.string().max(120).regex(/^[^\p{Cc}\p{Cf}\p{Zl}\p{Zp}]+$/u).trim().min(1);
export const myMaintenanceCaps = z.object({ canReport:z.boolean(), canRead:z.boolean(), canManage:z.boolean() });
export const myMaintenanceTarget = z.strictObject(exact);
export const myMaintenanceReceipt = z.object({ id, state:maintenanceState, revision });
export const myMaintenanceItem = myMaintenanceReceipt.extend({
  kind:maintenanceKind, summary:physicalMaintenanceSummary, reportedAt:dateTime, changedAt:dateTime,
}).refine(({reportedAt, changedAt}) => Date.parse(changedAt) >= Date.parse(reportedAt));
export const myMaintenanceQuery = z.strictObject({ selection:opaque.optional() });
const details = { kind:maintenanceKind, summary:physicalMaintenanceSummary };
export const myMaintenanceChoice = z.discriminatedUnion('kind',[
  z.object({ kind:z.literal('target'), ...exact }),
  z.object({ kind:z.literal('history'), ...exact, after:id.optional() }),
  z.object({ kind:z.literal('detail'), ...exact, request:id }),
  z.object({ kind:z.literal('status-check'), ...exact, request:id,
    last:z.strictObject({ state:maintenanceState, revision, changedAt:dateTime }) }),
  z.object({ kind:z.literal('report'), ...exact }),
  z.object({ kind:z.literal('cancel'), ...exact, request:id }),
  z.object({ kind:z.literal('review-report'), ...exact, issue:maintenanceKind, summary:physicalMaintenanceSummary, operation:id }),
  z.object({ kind:z.literal('review-cancel'), ...exact, request:id, revision:z.literal(0) }),
]);
export const chooseMyMaintenance = z.strictObject({ school:id, target:myMaintenanceTarget });
export const prepareMyMaintenance = z.strictObject({ school:id, selection:opaque, ...details });
export const confirmMyMaintenance = z.strictObject({ school:id, selection:opaque, confirmed:z.literal(true) });
export type MyMaintenanceChoice = z.output<typeof myMaintenanceChoice>;
export type MyMaintenanceTarget = z.output<typeof myMaintenanceTarget>;
export type MyMaintenanceReview = Extract<MyMaintenanceChoice,{kind:'review-report'|'review-cancel'}>;
export type MyMaintenanceItem = z.output<typeof myMaintenanceItem>;

export const maintenanceKindLabel = {
  LIGHTING:'Lighting', PLUMBING:'Plumbing', HVAC:'Heating, ventilation or cooling', EQUIPMENT:'Equipment',
  FURNISHINGS:'Furnishings', SURFACE:'Surface', OTHER:'Other physical issue',
} as const;
export const maintenanceStateLabel = {
  OPEN:'Open', TRIAGED:'Triaged', IN_PROGRESS:'In progress', RESOLVED:'Resolved', DECLINED:'Declined', CANCELLED:'Cancelled',
} as const;
export function myMaintenanceUrl(school: string, selection?: string) {
  const path='/workspace/' + school + '/my-facility-maintenance';
  return selection ? path + '?' + new URLSearchParams({selection}) : path;
}
export function orderedMyMaintenance(rows: {id:string}[], after?:string) {
  return rows.every(({id}) => {
    if (after && id <= after) return false;
    after=id;
    return true;
  });
}
export const canCancelMyMaintenance = (row:MyMaintenanceItem) => row.state === 'OPEN' && row.revision === 0;
