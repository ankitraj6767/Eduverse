import { z } from 'zod';

const id = z.uuid().refine((value) => value === value.toLowerCase());
const day = z.iso.date().refine((value) => value >= '0001-01-01' && value <= '9999-12-31');
const name = z.string().min(1).max(120).regex(/^[^\p{Cc}]+$/u);
const revision = z.number().int().min(0).max(Number.MAX_SAFE_INTEGER);
const nextRevision = revision.max(Number.MAX_SAFE_INTEGER - 1);
const opaque = z.string().min(80).max(1800).regex(/^[A-Za-z0-9_-]+\.\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$/);
const period = { startsOn: day, endsOn: day };

export const MY_STAFF_LEAVE_PAGE = 24;
export const myStaffLeaveCapability = z.object({
  canRequest: z.boolean(), canReview: z.boolean(), canConfigure: z.boolean(), schoolToday: day,
});
export function staffLeaveDayCount(startsOn: string, endsOn: string) {
  return (Date.parse(endsOn) - Date.parse(startsOn)) / 86_400_000 + 1;
}
function validPeriod({ startsOn, endsOn }: { startsOn: string; endsOn: string }) {
  const count = staffLeaveDayCount(startsOn, endsOn);
  return Number.isInteger(count) && count >= 1 && count <= 30;
}
export function staffLeaveMaximumEnd(startsOn: string) {
  if (!day.safeParse(startsOn).success) return undefined;
  const maximum = new Date(Math.min(Date.parse(startsOn) + 29 * 86_400_000, Date.parse('9999-12-31')));
  return maximum.toISOString().slice(0, 10);
}
export const myStaffLeaveCategory = z.object({ id, code: z.string().regex(/^[A-Z0-9][A-Z0-9_-]{0,31}$/), label: name });
export const myStaffLeaveRecord = z.object({
  id, categoryId: id, categoryLabel: name, ...period, state: z.enum(['PENDING', 'APPROVED', 'REJECTED', 'WITHDRAWN']), revision,
}).refine(validPeriod);
export const myStaffLeaveReference = z.string().max(64).trim().toLowerCase()
  .pipe(id.refine(value=>value!=='00000000-0000-0000-0000-000000000000'));
export const myStaffLeaveQuery = z.strictObject({ selection: opaque.optional() });
export const myStaffLeaveSelection = z.discriminatedUnion('kind', [
  z.object({ kind: z.literal('categories'), after: id.optional() }),
  z.object({ kind: z.literal('records'), after: id.optional() }),
  z.object({ kind: z.literal('known'), invalid: z.literal(true).optional() }),
  z.object({ kind: z.literal('known-detail'), leave: id }),
  z.object({ kind: z.literal('category'), category: id, after: id.optional() }),
  z.object({ kind: z.literal('detail'), leave: id }),
  z.object({ kind: z.literal('withdraw'), leave: id }),
  z.object({ kind: z.literal('submit-review'), category: id, operation: id, ...period }).refine(validPeriod),
  z.object({ kind: z.literal('withdraw-review'), leave: id, revision: nextRevision }),
]);
export const prepareMyStaffLeaveInput = z.strictObject({ school: id, selection: opaque, ...period }).refine(validPeriod);
export const confirmMyStaffLeaveInput = z.strictObject({ school: id, selection: opaque, confirmed: z.literal(true) });
export const observeMyStaffLeaveInput = z.strictObject({ school: id, selection: opaque });
export const recordedOwnStaffLeave = myStaffLeaveRecord.strict().refine(row=>
  row.id!=='00000000-0000-0000-0000-000000000000'&&row.categoryId!=='00000000-0000-0000-0000-000000000000');
export type MyStaffLeaveSelection = z.output<typeof myStaffLeaveSelection>;
export type MyStaffLeaveReview = Extract<MyStaffLeaveSelection, { kind: 'submit-review' | 'withdraw-review' }>;
export type MyStaffLeaveRecord = z.output<typeof myStaffLeaveRecord>;
export const myStaffLeaveStates = { PENDING: 'Pending review', APPROVED: 'Approved', REJECTED: 'Rejected', WITHDRAWN: 'Withdrawn' } as const;

export function orderedStaffLeavePage(rows: { id: string }[], after?: string) {
  return rows.every(({ id }) => {
    if (after && id <= after) return false;
    after = id;
    return true;
  });
}
export function matchesMyStaffLeaveReview(item: MyStaffLeaveRecord, review: MyStaffLeaveReview) {
  return review.kind === 'submit-review'
    ? item.categoryId === review.category && item.startsOn === review.startsOn && item.endsOn === review.endsOn
    : item.id === review.leave && item.state === 'WITHDRAWN' && item.revision === review.revision + 1;
}
export function canWithdrawMyStaffLeave(item: MyStaffLeaveRecord) {
  return item.state === 'PENDING' && item.revision < Number.MAX_SAFE_INTEGER;
}
export function myStaffLeaveUrl(school: string, selection?: string) {
  const path = '/workspace/' + school + '/my-staff-leave';
  return selection ? path + '?' + new URLSearchParams({ selection }) : path;
}
