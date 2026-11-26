import { z } from 'zod';

export const MEMBER_ANNOUNCEMENT_PAGE = 24;
const id = z.uuid().refine((id) => id === id.toLowerCase());
const singleLine = z.string().trim().min(1).max(160).refine((text) => !/\p{Cc}/u.test(text));
const body = z.string().trim().min(1).max(8000).refine((text) => !/[\x00-\x08\x0b\x0c\x0e-\x1f\x7f-\x9f]/.test(text));
const compact = z.string().min(80).max(1536).regex(/^[A-Za-z0-9_-]+\.\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$/);
export const memberAnnouncementsCapability = z.object({ enabled: z.boolean() });
export const memberAnnouncementsQuery = z.strictObject({ view: z.literal('children').optional(), selection: compact.optional() });
export const memberAnnouncement = z.object({
  cursor: id, title: singleLine, body, audience: z.enum(['SCHOOL', 'CLASS']),
  publishedAt: z.iso.datetime({ offset: true }).refine((value) => Number.isFinite(Date.parse(value))),
});
export const memberAnnouncementPage = z.array(memberAnnouncement).max(MEMBER_ANNOUNCEMENT_PAGE + 1);
export const announcementSelection = z.discriminatedUnion('kind', [
  z.object({ kind: z.literal('feed'), after: id }),
  z.object({ kind: z.literal('children'), childAfter: id }),
  z.object({ kind: z.literal('child'), child: id, childAfter: id.optional(), after: id.optional() }),
]);
export type AnnouncementSelection = z.output<typeof announcementSelection>;
type Announcement = z.output<typeof memberAnnouncement>;
export function validAnnouncementPage(rows: Announcement[], allowClass: boolean, after?: string) {
  let previous = after;
  for (const row of rows) {
    if ((!allowClass && row.audience !== 'SCHOOL') || (previous && row.cursor <= previous)) return false;
    previous = row.cursor;
  }
  return true;
}
export function memberAnnouncementsUrl(school: string, children = false, selection?: string) {
  const root = '/workspace/' + school + '/my-announcements';
  const query = new URLSearchParams({ ...(children ? { view: 'children' } : {}), ...(selection ? { selection } : {}) });
  return query.size ? root + '?' + query : root;
}
