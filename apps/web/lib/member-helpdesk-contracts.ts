import { z } from 'zod';

const id = z.uuid().refine((value) => value === value.toLowerCase());
const revision = z.number().int().min(0).max(Number.MAX_SAFE_INTEGER);
const memberState = z.enum(['OPEN', 'IN_PROGRESS', 'RESOLVED', 'CANCELLED']);
const cancellationState = z.enum(['OPEN', 'IN_PROGRESS']);
const instant = z.iso.datetime({ offset: true });
const title = z.string().max(160).regex(/^[^\p{Cc}]+$/u).trim().min(1);
const body = z.string().max(5000).transform((value) => value.replaceAll('\r\n', '\n'))
  .refine((value) => !/\p{Cc}/u.test(value.replaceAll(/[\n\t]/g, ''))).transform((value) => value.trim()).pipe(z.string().min(1));
const categoryLabel = z.string().min(1).max(120).regex(/^[^\p{Cc}]+$/u);
const compact = (max: number) => z.string().min(80).max(max).regex(/^[A-Za-z0-9_-]+\.\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$/);
const queryToken = compact(1500);
const reviewToken = compact(50_000);
export const MEMBER_HELPDESK_PAGE = 24;
export const helpdeskCapability = z.object({ enabled: z.boolean() });
export const helpdeskQuery = z.strictObject({ selection: queryToken.optional() });
export const helpdeskDraft = z.object({ title, body });
export const helpdeskCategory = z.object({ id, code: z.string().regex(/^[A-Z0-9][A-Z0-9_-]{0,31}$/), label: categoryLabel });
export const helpdeskTicket = z.object({
  id, categoryId: id, categoryLabel, title, body, state: memberState,
  resolution: z.string().min(1).max(2400).nullable(),
  createdAt: instant, closedAt: instant.nullable(), revision,
}).refine(({ state, closedAt, resolution, createdAt }) =>
  (closedAt !== null) === (state === 'RESOLVED' || state === 'CANCELLED') &&
  (resolution !== null) === (state === 'RESOLVED') &&
  (!closedAt || Date.parse(closedAt) >= Date.parse(createdAt)));
export const helpdeskCategoryPage = z.array(helpdeskCategory).max(MEMBER_HELPDESK_PAGE + 1);
export const helpdeskTicketPage = z.array(helpdeskTicket).max(MEMBER_HELPDESK_PAGE + 1);
export const helpdeskSelection = z.discriminatedUnion('kind', [
  z.object({ kind: z.literal('categories'), after: id.optional() }),
  z.object({ kind: z.literal('tickets'), after: id.optional() }),
  z.object({ kind: z.literal('category'), category: id, after: id.optional() }),
  z.object({ kind: z.literal('detail'), ticket: id }),
  z.object({ kind: z.literal('cancel'), ticket: id }),
  z.object({ kind: z.literal('open-review'), operation: id, category: id, title, body }),
  z.object({ kind: z.literal('cancel-review'), ticket: id, revision: revision.max(Number.MAX_SAFE_INTEGER - 1), state: cancellationState }),
]);
export const helpdeskPrepare = z.strictObject({ school: id, selection: queryToken, ...helpdeskDraft.shape });
export const helpdeskConfirmation = z.strictObject({ school: id, selection: reviewToken, confirmed: z.literal(true) });
export type HelpdeskSelection = z.output<typeof helpdeskSelection>;
export type HelpdeskReview = Extract<HelpdeskSelection, { kind: 'open-review' | 'cancel-review' }>;
export type HelpdeskTicket = z.output<typeof helpdeskTicket>;

export function helpdeskUrl(school: string, selection?: string) {
  const path = '/workspace/' + school + '/my-helpdesk';
  return selection ? path + '?' + new URLSearchParams({ selection }) : path;
}
export function orderedHelpdeskPage(records: { id: string }[], after?: string) {
  let previous = after;
  return records.every(({ id }) => {
    if (previous && id <= previous) return false;
    previous = id;
    return true;
  });
}
export function canReviewHelpdeskCancellation(ticket: HelpdeskTicket): ticket is HelpdeskTicket & { state: 'OPEN' | 'IN_PROGRESS' } {
  return cancellationState.safeParse(ticket.state).success && ticket.revision < Number.MAX_SAFE_INTEGER;
}
export function matchesHelpdeskOpening(review: Extract<HelpdeskReview, { kind: 'open-review' }>, item: HelpdeskTicket) {
  return item.categoryId === review.category && item.title === review.title && item.body === review.body;
}
export function matchesHelpdeskCancellation(review: Extract<HelpdeskReview, { kind: 'cancel-review' }>, item: HelpdeskTicket) {
  return item.id === review.ticket && item.state === 'CANCELLED' && item.revision === review.revision + 1;
}
export const helpdeskStateLabel = { OPEN: 'Open', IN_PROGRESS: 'In progress', RESOLVED: 'Resolved', CANCELLED: 'Cancelled' } as const;
