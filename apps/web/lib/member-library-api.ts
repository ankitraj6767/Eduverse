import 'server-only';

import { z } from 'zod';
import { response } from './api';
import {
  memberLibraryCapabilitySchema, memberLibraryPageSchema, MEMBER_LIBRARY_PAGE, orderedMemberLibraryPage, type MemberLibraryQuery,
} from './member-library-contracts';

const base = (school: string) => '/api/v1/schools/' + z.uuid().parse(school) + '/my-library';

export async function memberLibraryAvailable(token: string, school: string) {
  return memberLibraryCapabilitySchema.parse(await (await response(base(school) + '/capability', token)).json()).enabled;
}

export async function memberLibraryCatalog(token: string, school: string, query: MemberLibraryQuery) {
  const params = new URLSearchParams({
    limit: String(MEMBER_LIBRARY_PAGE + 1),
    ...(query.search ? { search: query.search } : {}),
    ...(query.after ? { after: query.after } : {}),
  });
  const rows = memberLibraryPageSchema.parse(await (await response(base(school) + '?' + params, token)).json());
  if (!orderedMemberLibraryPage(rows, query.after)) throw new Error('Unexpected library catalog order');
  return rows;
}
