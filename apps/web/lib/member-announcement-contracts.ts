import { z } from 'zod';

export const MEMBER_ANNOUNCEMENT_PAGE = 24;
const id = z.uuid().refine((id) => id === id.toLowerCase());
const singleLine = z.string().trim().min(1).max(160).refine((text) => !/\p{Cc}/u.test(text));
const body = z.string().trim().min(1).max(8000).refine((text) => !/[\x00-\x08\x0b\x0c\x0e-\x1f\x7f-\x9f]/.test(text));
const compact = z.string().min(80).max(1536).regex(/^[A-Za-z0-9_-]+\.\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$/);
export const memberAnnouncementsCapability = z.object({ enabled: z.boolean() });
export const memberAnnouncementsQuery = z.strictObject({ view: z.literal('children').optional(), selection: compact.optional() });
export const memberAnnouncementDetailQuery = z.strictObject({ selection: compact });
export const memberAnnouncement = z.object({
  cursor: id, title: singleLine, body, audience: z.enum(['SCHOOL', 'CLASS']),
  publishedAt: z.iso.datetime({ offset: true }).refine((value) => Number.isFinite(Date.parse(value))),
});
export const memberAnnouncementPage = z.array(memberAnnouncement).max(MEMBER_ANNOUNCEMENT_PAGE + 1);
const noticeContext = z.discriminatedUnion('kind', [
  z.strictObject({ kind: z.literal('feed'), after: id.optional() }),
  z.strictObject({ kind: z.literal('child'), child: id, childAfter: id.optional(), after: id.optional() }),
]);
export const announcementSelection = z.discriminatedUnion('kind', [
  z.object({ kind: z.literal('feed'), after: id }),
  z.object({ kind: z.literal('children'), childAfter: id }),
  z.object({ kind: z.literal('child'), child: id, childAfter: id.optional(), after: id.optional() }),
  z.strictObject({ kind: z.literal('notice'), cursor: id, audience: memberAnnouncement.shape.audience, context: noticeContext }),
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

export function memberAnnouncementDetailUrl(school: string, selection: string) {
  const query = memberAnnouncementDetailQuery.parse({ selection });
  return '/workspace/' + z.uuid().parse(school) + '/my-announcements/notice?' + new URLSearchParams(query);
}
export function memberNoticeLowerBound(rawCursor: string) {
  const cursor = id.parse(rawCursor);
  const value = BigInt('0x' + cursor.replaceAll('-', ''));
  if (value === 0n) return null;
  // PostgreSQL list cursors are ordered UUID bytes. The predecessor can have
  // a different variant than an application ID and is used only as an anchor.
  const hex = (value - 1n).toString(16).padStart(32, '0');
  return [hex.slice(0, 8), hex.slice(8, 12), hex.slice(12, 16), hex.slice(16, 20), hex.slice(20)].join('-');
}
