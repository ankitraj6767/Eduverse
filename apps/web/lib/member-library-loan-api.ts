import 'server-only';

import { z } from 'zod';
import { response } from './api';
import { linkedMemberLoanPointPath, memberOwnLoanPointPath, readLinkedMemberLoanPoint, readMemberOwnLoanPoint } from './member-own-loan-exact';
import { MEMBER_LIBRARY_LOAN_PAGE, memberLibraryLoanPageSchema, memberLibraryLoanSchema, orderedLibraryLoans } from './member-library-loan-contracts';

export class UnverifiedLibraryLoanHistory extends Error {
  constructor() { super('Library loan history response could not be verified'); }
}

export async function memberLibraryLoans(token: string, school: string, scope: { child?: string; after?: string }) {
  const base = '/api/v1/schools/' + z.uuid().parse(school) + '/my-library/loans' +
    (scope.child ? '/children/' + z.uuid().parse(scope.child) : '');
  const query = new URLSearchParams({
    limit: String(MEMBER_LIBRARY_LOAN_PAGE + 1), ...(scope.after ? { after: z.uuid().parse(scope.after) } : {}),
  });
  const reply = await response(base + '?' + query, token);
  if (reply.status !== 200 || reply.headers.has('content-range')) {
    void reply.body?.cancel().catch(() => {});
    throw new UnverifiedLibraryLoanHistory();
  }
  const body: unknown = await reply.json().catch(() => { throw new UnverifiedLibraryLoanHistory(); });
  const rows = memberLibraryLoanPageSchema.safeParse(body);
  if (!rows.success || !orderedLibraryLoans(rows.data, scope.after)) throw new UnverifiedLibraryLoanHistory();
  return rows.data;
}

export async function exactOwnLibraryLoan(token: string, school: string, target: string) {
  const path = memberOwnLoanPointPath(z.uuid().parse(school), target);
  if (path === null) return null;
  return memberLibraryLoanSchema.parse(await readMemberOwnLoanPoint(await response(path, token), target));
}

export async function exactLinkedMemberLibraryLoan(token: string, school: string, child: string, target: string) {
  const path = linkedMemberLoanPointPath(z.uuid().parse(school), z.uuid().parse(child), target);
  if (path === null) return null;
  const record = await readLinkedMemberLoanPoint(await response(path, token), target);
  return record === null ? null : memberLibraryLoanSchema.parse(record);
}
