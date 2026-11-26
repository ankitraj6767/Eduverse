import { z } from 'zod';
import { calendarDay } from './calendar-event-contracts.ts';

const id = z.uuid().refine((value) => value === value.toLowerCase());
const text = z.string().trim().min(1).max(120).refine((label) => !/\p{Cc}/u.test(label));
const opaque = z.string().min(80).max(1536).regex(/^[A-Za-z0-9_-]+\.\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$/);
export const memberHostelCapability = z.object({ enabled: z.boolean() });
export const memberHostelAllocation = z.object({
  buildingLabel: text, roomLabel: text, bedCode: z.string().regex(/^[A-Z0-9][A-Z0-9_-]{0,31}$/),
  allocatedOn: calendarDay,
});
export const memberHostelQuery = z.strictObject({
  view: z.enum(['self', 'children']).optional(), selection: opaque.optional(),
}).refine(({ view, selection }) => !selection || view === 'children');
export const hostelSelection = z.discriminatedUnion('kind', [
  z.object({ kind: z.literal('page'), after: id }),
  z.object({ kind: z.literal('child'), studentId: id, after: id.optional() }),
]);
export type HostelSelection = z.output<typeof hostelSelection>;
export type MemberHostelAllocation = z.output<typeof memberHostelAllocation>;

export function memberHostelUrl(schoolId: string, view?: 'self' | 'children', selection?: string) {
  const root = '/workspace/' + schoolId + '/my-hostel';
  return !view ? root : root + '?' + new URLSearchParams({ view, ...(selection ? { selection } : {}) });
}
