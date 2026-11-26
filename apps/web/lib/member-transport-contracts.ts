import { z } from 'zod';

const uuid = z.uuid().refine((id) => id === id.toLowerCase());
const text = z.string().trim().min(1).max(120).refine((label) => !/\p{Cc}/u.test(label));
const time = z.string().regex(/^(?:[01][0-9]|2[0-3]):[0-5][0-9]$/).nullable();
const compactTicket = z.string().min(80).max(1536).regex(/^[A-Za-z0-9_-]+\.\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$/);
export const memberTransportCapability = z.object({ enabled: z.boolean() });
export const memberTransportStop = z.object({
  routeLabel: text, stopLabel: text, pickup: time, dropOff: time,
  timezone: z.string().min(1).max(80).regex(/^[A-Za-z0-9_+./:-]+$/),
}).refine(({ pickup, dropOff }) => pickup !== null || dropOff !== null);
export const memberTransportQuery = z.strictObject({
  view: z.enum(['self', 'children']).optional(),
  selection: compactTicket.optional(),
}).refine(({ view, selection }) => !selection || view === 'children');

export const transportSelection = z.discriminatedUnion('kind', [
  z.object({ kind: z.literal('page'), after: uuid }),
  z.object({ kind: z.literal('child'), studentId: uuid, after: uuid.optional() }),
]);
export type TransportSelection = z.output<typeof transportSelection>;

export function memberTransportUrl(schoolId: string, view?: 'self' | 'children', selection?: string) {
  const base = '/workspace/' + schoolId + '/my-transport';
  return !view ? base : base + '?' + new URLSearchParams({ view, ...(selection ? { selection } : {}) });
}
