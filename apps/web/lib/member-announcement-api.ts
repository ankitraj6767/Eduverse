import 'server-only';

import { z } from 'zod';
import { response } from './api';
import { MEMBER_ANNOUNCEMENT_PAGE, memberAnnouncementPage, memberAnnouncementsCapability, validAnnouncementPage } from './member-announcement-contracts';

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
