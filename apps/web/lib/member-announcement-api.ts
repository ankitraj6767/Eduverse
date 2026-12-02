import 'server-only';

import { z } from 'zod';
import { response } from './api';
import { MEMBER_ANNOUNCEMENT_PAGE, memberAnnouncement, memberAnnouncementPage, memberAnnouncementsCapability, memberNoticeLowerBound, validAnnouncementPage } from './member-announcement-contracts';

const base = (school: string) => '/api/v1/schools/' + z.uuid().parse(school) + '/my-announcements';

export async function memberAnnouncementsEnabled(token: string, school: string) {
  return memberAnnouncementsCapability.parse(await (await response(base(school) + '/capabilities', token)).json()).enabled;
}
export async function readMemberAnnouncements(token: string, school: string, scope: { child?: string; after?: string; allowClass: boolean }) {
  const path = base(school) + (scope.child ? '/children/' + z.uuid().parse(scope.child) : '');
  const query = new URLSearchParams({
    limit: String(MEMBER_ANNOUNCEMENT_PAGE + 1), ...(scope.after ? { after: z.uuid().parse(scope.after) } : {}),
  });
  const rows = memberAnnouncementPage.parse(await (await response(path + '?' + query, token)).json());
  if (!validAnnouncementPage(rows, scope.allowClass, scope.after)) throw new Error('Unexpected announcement page');
  return rows;
}

export class IncompleteMemberNotice extends Error {
  constructor() { super('Exact member announcement could not be verified'); }
}

export async function exactMemberAnnouncement(token: string, school: string,
  scope: { child?: string; cursor: string; audience: 'SCHOOL' | 'CLASS' }) {
  const path = base(school) + (scope.child ? '/children/' + z.uuid().parse(scope.child) : '');
  const after = memberNoticeLowerBound(scope.cursor);
  const query = new URLSearchParams({ limit: '1', ...(after ? { after } : {}) });
  const result = await response(path + '?' + query, token);
  if (result.status !== 200 || result.headers.has('content-range')) {
    void result.body?.cancel().catch(() => {});
    throw new IncompleteMemberNotice();
  }
  const rows = z.array(memberAnnouncement).max(1).parse(await result.json());
  if (!validAnnouncementPage(rows, true, after ?? undefined)) throw new IncompleteMemberNotice();
  const row = rows[0];
  return row?.cursor === scope.cursor && row.audience === scope.audience ? row : null;
}
