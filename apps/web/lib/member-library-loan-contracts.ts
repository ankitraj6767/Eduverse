import { z } from 'zod';
import { calendarDay } from './calendar-event-contracts.ts';

export const MEMBER_LIBRARY_LOAN_PAGE = 24;
const cursor = z.uuid().refine((value) => value === value.toLowerCase());
const text = (length: number) => z.string().trim().min(1).max(length).refine((value) => !/[\p{Cc}\p{Cf}]/u.test(value));
export const memberLibraryLoanQuery = z.object({
  view: z.enum(['self', 'children']).optional(), child: cursor.optional(),
  childAfter: cursor.optional(), after: cursor.optional(),
}).refine(({ view, child, childAfter, after }) => {
  if ((child || childAfter) && view !== 'children') return false;
  return !after || view === 'self' || (view === 'children' && Boolean(child));
});
export const memberLibraryLoanSchema = z.object({
  cursor, title: text(180), author: text(160).nullable(),
  issuedOn: calendarDay, dueOn: calendarDay, returnedOn: calendarDay.nullable(),
}).refine(({ issuedOn, dueOn, returnedOn }) => dueOn >= issuedOn && (!returnedOn || returnedOn >= issuedOn));
export const memberLibraryLoanPageSchema = z.array(memberLibraryLoanSchema).max(MEMBER_LIBRARY_LOAN_PAGE + 1);
export type MemberLibraryLoan = z.output<typeof memberLibraryLoanSchema>;
export type MemberLibraryLoanQuery = z.output<typeof memberLibraryLoanQuery>;

export function orderedLibraryLoans(loans: MemberLibraryLoan[], after?: string) {
  let previous = after;
  for (const loan of loans) {
    if (previous && loan.cursor <= previous) return false;
    previous = loan.cursor;
  }
  return true;
}
export function memberLibraryLoanUrl(school: string, query: MemberLibraryLoanQuery = {}) {
  const root = '/workspace/' + school + '/my-library/loans';
  const params = new URLSearchParams({
    ...(query.view ? { view: query.view } : {}), ...(query.child ? { child: query.child } : {}),
    ...(query.childAfter ? { childAfter: query.childAfter } : {}), ...(query.after ? { after: query.after } : {}),
  });
  return params.size ? root + '?' + params : root;
}

export const memberLibraryLoanPointQuery = z.strictObject({
  child: cursor.optional(), childAfter: cursor.optional(), after: cursor.optional(),
}).refine(({ child, childAfter }) => !childAfter || (child !== undefined && childAfter < child));
export type MemberLibraryLoanPointQuery = z.output<typeof memberLibraryLoanPointQuery>;

export function memberLibraryLoanPointUrl(school: string, loan: string, scope: MemberLibraryLoanPointQuery = {}) {
  const query = new URLSearchParams({
    ...(scope.child ? { child: scope.child } : {}), ...(scope.childAfter ? { childAfter: scope.childAfter } : {}),
    ...(scope.after ? { after: scope.after } : {}),
  });
  return memberLibraryLoanUrl(school) + '/' + loan + (query.size ? '?' + query : '');
}
