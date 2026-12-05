import 'server-only';

import { z } from 'zod';
import { response } from './api';
import { linkedMemberLoanPointPath, memberOwnLoanPointPath, readLinkedMemberLoanPoint, readMemberOwnLoanPoint } from './member-own-loan-exact';
import { MEMBER_LIBRARY_LOAN_PAGE, memberLibraryLoanPageSchema, memberLibraryLoanSchema, orderedLibraryLoans } from './member-library-loan-contracts';

export async function memberLibraryLoans(token: string, school: string, scope: { child?: string; after?: string }) {
  const base = '/api/v1/schools/' + z.uuid().parse(school) + '/my-library/loans' +
    (scope.child ? '/children/' + z.uuid().parse(scope.child) : '');
  const query = new URLSearchParams({
    limit: String(MEMBER_LIBRARY_LOAN_PAGE + 1), ...(scope.after ? { after: z.uuid().parse(scope.after) } : {}),
  });
  const rows = memberLibraryLoanPageSchema.parse(await (await response(base + '?' + query, token)).json());
  if (!orderedLibraryLoans(rows, scope.after)) throw new Error('Unexpected library loan order');
  return rows;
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
