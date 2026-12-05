import { z } from 'zod';

export const LIBRARY_LOANS_READ = 'library.loans.read';
export const LIBRARY_LOANS_MANAGE = 'library.loans.manage';
export const CIRCULATION_PAGE = 20;
export const circulationId = z.uuid().transform((value) => value.toLowerCase());
const clean = /^[^\p{Cc}\p{Cf}]+$/u;
const plain = (bounds:number) => z.string().trim().min(1).max(bounds).regex(clean);
const iso = z.iso.date().refine((value) => !value.startsWith('0000-'));
const accession = z.string().regex(/^[A-Z0-9][A-Z0-9.-]{0,39}$/);
export const loanCapabilitySchema = z.object({canRead:z.boolean(), canIssue:z.boolean(), schoolToday:iso})
  .refine(({canRead,canIssue}) => !canIssue || canRead);
export const staffLoanSchema = z.object({id:circulationId, bookId:circulationId, copyId:circulationId, studentId:circulationId,
  title:plain(180), accessionCode:accession, studentName:plain(160), issuedOn:iso, dueOn:iso, returnedOn:iso.nullable(),
}).refine(({issuedOn,dueOn,returnedOn}) => issuedOn <= dueOn && (!returnedOn || issuedOn <= returnedOn));
export const lendableCopySchema = z.object({bookId:circulationId, copyId:circulationId, title:plain(180), accessionCode:accession});
export const borrowerSchema = z.object({studentId:circulationId, studentName:plain(160)});
export const circulationPageQuery = z.strictObject({after:circulationId.optional(),focus:z.enum(['open','returned']).optional()});
export const circulationSearchSchema = z.strictObject({search:plain(80).min(2), after:circulationId.optional()});
export const accessionLookupInput = z.strictObject({
  mode:z.literal('accession'),
  accessionCode:z.string().regex(/^[A-Za-z0-9][A-Za-z0-9.-]{0,39}$/).refine(value=>!/\s/u.test(value)).transform(value=>value.toUpperCase()),
  after:circulationId.optional(),
});
export const copySearchSchema = z.union([circulationSearchSchema,accessionLookupInput]);
export const loanReviewInput = z.strictObject({
  copyPage:copySearchSchema, borrowerPage:circulationSearchSchema,
  bookId:circulationId, copyId:circulationId, studentId:circulationId, dueOn:iso,
});
export const loanReviewSummary = z.object({
  title:plain(180), accessionCode:accession, studentName:plain(160), borrowerReference:z.string().regex(/^[0-9a-f]{8}$/i), dueOn:iso,
});
export const reviewTicketPayload = loanReviewSummary.extend({
  school:circulationId, session:z.string().regex(/^[0-9a-f]{64}$/), operationId:z.uuid({version:'v4'}),
  bookId:circulationId, copyId:circulationId, studentId:circulationId,
});
export type StaffLoan = z.output<typeof staffLoanSchema>;
export type LendableCopy = z.output<typeof lendableCopySchema>;
export type Borrower = z.output<typeof borrowerSchema>;
export type CirculationSearch = z.output<typeof circulationSearchSchema>;
export type AccessionLookup = z.output<typeof accessionLookupInput>;
export type CopySearch = z.output<typeof copySearchSchema>;
export type AccessionLookupOutcome =
  | {kind:'found';row:LendableCopy;scope:AccessionLookup}
  | {kind:'more';scope:AccessionLookup&{after:string}}
  | {kind:'not-found'}
  | {kind:'error';message:string};
export type ReviewTicketPayload = z.output<typeof reviewTicketPayload>;
export type LoanReviewSummary = z.output<typeof loanReviewSummary>;

// Both values are school-local civil dates. Never use the browser clock/timezone.
export function staffLoanDueStatus({dueOn,returnedOn}:Pick<StaffLoan,'dueOn'|'returnedOn'>,schoolToday?:string) {
  if(returnedOn!==null)return 'Returned';
  if(!iso.safeParse(schoolToday).success||!iso.safeParse(dueOn).success||schoolToday===undefined)
    return 'On loan';
  return dueOn<schoolToday?'Past due':dueOn===schoolToday?'Due today':'On loan';
}

export function loanDueWindow(schoolToday: string) {
  if (!iso.safeParse(schoolToday).success) return null;
  // Use only the authorized civil day, represented at UTC midnight for math.
  // The date contract accepts four-digit years, including at the upper bound.
  const end = Math.min(Date.parse(schoolToday) + 365 * 86_400_000, Date.parse('9999-12-31'));
  return { first: schoolToday, last: new Date(end).toISOString().slice(0, 10) };
}
export function validLoanDue(dueOn: string, today: string) {
  const window = loanDueWindow(today);
  return !!window && iso.safeParse(dueOn).success && dueOn >= window.first && dueOn <= window.last;
}
export function strictCirculationPage<T>(rows: T[], cursor: (row:T) => string, after?: string) {
  if (rows.some((row, index) => cursor(row) <= (index ? cursor(rows[index - 1]) : after ?? ''))) {
    throw new Error('Unexpected circulation result order');
  }
  return rows;
}
