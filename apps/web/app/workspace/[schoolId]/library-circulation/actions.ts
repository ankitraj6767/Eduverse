'use server';

import { revalidatePath } from 'next/cache';
import { headers } from 'next/headers';
import { ApiError } from '../../../../lib/api';
import { appOrigin } from '../../../../lib/auth';
import { eligibleBorrowers, issueReviewedLoan, lendableCopies, markLibraryReturn, readLendableAccession, schoolLibraryLoan } from '../../../../lib/library-circulation-api';
import { accessionLookupInput, type AccessionLookupOutcome, CIRCULATION_PAGE, circulationId, circulationSearchSchema, loanReviewInput, loanReviewSummary, validLoanDue } from '../../../../lib/library-circulation-contracts';
import { openLoanReview, sealLoanReview } from '../../../../lib/library-circulation-ticket';
import { circulationAccess } from './access';

const originOk = async () => (await headers()).get('origin') === appOrigin();
const denied = {kind:'error' as const, message:'You do not have permission to make this change in the selected school library.'};
const invalid = {kind:'error' as const, message:'Select an exact published copy and eligible borrower and enter a valid school-local due date.'};
const notConfirmed = {kind:'uncertain' as const, message:'The issue could not be confirmed. Check existing loans and retry this exact reviewed operation before starting another.'};
function searchFailure(error:unknown) {
  return error instanceof ApiError && error.status === 401 ? {...denied, message:'Sign in again before continuing.'} :
    {...denied, message:'This selection could not be loaded. Check circulation access and search again.'};
}
export async function searchLibraryCopies(rawSchool:string, raw:unknown) {
  if (!await originOk()) return denied;
  const view = circulationSearchSchema.safeParse(raw);
  if (!view.success) return {...denied, message:'Use 2 to 80 characters of a title or accession code.'};
  try {
    const access = await circulationAccess(rawSchool, true);
    const rows = await lendableCopies(access.token, access.school.id, view.data);
    return {kind:'ok' as const, rows:rows.slice(0, CIRCULATION_PAGE), more:rows.length > CIRCULATION_PAGE};
  } catch(error) { return searchFailure(error); }
}
export async function searchLibraryAccession(rawSchool:string, raw:unknown):Promise<AccessionLookupOutcome> {
  if (!await originOk()) return denied;
  const scope = accessionLookupInput.safeParse(raw);
  if (!scope.success) return {...denied,message:'Scan or type the exact accession code printed by this school library.'};
  try {
    const access = await circulationAccess(rawSchool,true);
    return await readLendableAccession(access.token,access.school.id,scope.data);
  } catch(error) { return searchFailure(error); }
}
export async function searchLibraryBorrowers(rawSchool:string, raw:unknown) {
  if (!await originOk()) return denied;
  const view = circulationSearchSchema.safeParse(raw);
  if (!view.success) return {...denied, message:'Use 2 to 80 characters from the intended borrower’s name.'};
  try {
    const access = await circulationAccess(rawSchool, true);
    const rows = await eligibleBorrowers(access.token, access.school.id, view.data);
    return {kind:'ok' as const, rows:rows.slice(0, CIRCULATION_PAGE), more:rows.length > CIRCULATION_PAGE};
  } catch(error) { return searchFailure(error); }
}
export async function reviewLibraryIssue(rawSchool:string, raw:unknown) {
  if (!await originOk()) return denied;
  const input = loanReviewInput.safeParse(raw);
  if (!input.success) return invalid;
  try {
    const access = await circulationAccess(rawSchool, true);
    if (!validLoanDue(input.data.dueOn, access.schoolToday)) return {...invalid, message:
      'Choose a due date between today and 365 days from today in the school’s time zone.'};
    const copyPage = input.data.copyPage;
    const [copies, borrowers] = await Promise.all([
      'mode' in copyPage
        ? readLendableAccession(access.token, access.school.id, copyPage).then(result=>result.kind==='found'?[result.row]:[])
        : lendableCopies(access.token, access.school.id, copyPage).then(rows=>rows.slice(0,CIRCULATION_PAGE)),
      eligibleBorrowers(access.token, access.school.id, input.data.borrowerPage),
    ]);
    const copy = copies.find((row) => row.copyId === input.data.copyId && row.bookId === input.data.bookId);
    const borrower = borrowers.slice(0, CIRCULATION_PAGE).find((row) => row.studentId === input.data.studentId);
    if (!copy || !borrower) return {...invalid, message:'The copy or borrower is no longer eligible. Search and select again.'};
    const summary = {title:copy.title, accessionCode:copy.accessionCode, studentName:borrower.studentName,
      borrowerReference:borrower.studentId.slice(-8), dueOn:input.data.dueOn};
    const ticket = await sealLoanReview(access.token, access.school.id, {...summary,
      bookId:copy.bookId, copyId:copy.copyId, studentId:borrower.studentId});
    return {kind:'review' as const, summary, ticket};
  } catch(error) { return searchFailure(error); }
}
export async function resumeLibraryIssue(rawSchool:string, rawTicket:unknown) {
  if (!await originOk()) return denied;
  try {
    const access = await circulationAccess(rawSchool, true);
    const selection = await openLoanReview(rawTicket, access.token, access.school.id);
    if (!selection) return {kind:'expired' as const, message:'This review expired or belongs to a different session. Check the loan list before clearing this local retry reference.'};
    return {kind:'review' as const, summary:loanReviewSummary.parse(selection)};
  } catch(error) { return searchFailure(error); }
}
export async function issueLibraryLoan(rawSchool:string, rawTicket:unknown, confirm:unknown) {
  if (!await originOk() || confirm !== 'yes') return denied;
  try {
    const access = await circulationAccess(rawSchool, true);
    const selection = await openLoanReview(rawTicket, access.token, access.school.id);
    if (!selection) return {kind:'expired' as const, message:'The review expired or this session changed. Check the loan list before clearing the local retry reference.'};
    try {
      const result = await issueReviewedLoan(access.token, selection);
      revalidatePath(access.base);
      return {kind:'success' as const, id:result.loan.id,
        message:result.fresh ? 'Loan issued for the reviewed copy and borrower.' : 'This exact loan was already recorded. No duplicate was created.'};
    } catch(error) {
      if (error instanceof ApiError && [400,404,409].includes(error.status)) return {kind:'rejected' as const, message:
        error.status === 400 ? 'The school-local due date is no longer valid. Start a new review.' :
        error.status === 409
          ? 'The copy or borrower is no longer eligible, the copy now has a loan, or available copies may be reserved. Check the loan list before reviewing again.'
          : 'The copy or borrower is no longer eligible, or the copy now has a loan. Check the loan list before reviewing again.'};
      return notConfirmed;
    }
  } catch { return notConfirmed; }
}
export type ReturnResult = {kind:'idle'|'error'|'uncertain'|'success'; message?:string};
export async function returnLibraryLoan(rawSchool:string, rawLoan:string, form:FormData): Promise<ReturnResult> {
  if (!await originOk() || form.get('confirmed') !== 'yes') return {...denied, message:'Confirm the exact physical copy was returned.'};
  const id = circulationId.safeParse(rawLoan);
  if (!id.success) return denied;
  let access:Awaited<ReturnType<typeof circulationAccess>>;
  let loan:Awaited<ReturnType<typeof schoolLibraryLoan>>;
  try {
    access = await circulationAccess(rawSchool, true);
    loan = await schoolLibraryLoan(access.token, access.school.id, id.data);
  } catch {
    return {...denied, message:'No return request was sent. Check access and the exact loan before trying again.'};
  }

  let verified = loan;
  if (!loan.returnedOn) {
    try {
      verified = await markLibraryReturn(access.token, access.school.id, loan);
    } catch (error) {
      if (error instanceof ApiError && [400,401,403,404,409,422].includes(error.status)) {
        return {...denied, message:'The library did not accept this return request. Check access and the exact loan.'};
      }
      return {kind:'uncertain', message:'The return could not be confirmed. Check the exact loan status before trying again.'};
    }
  }
  revalidatePath(access.base);
  revalidatePath(access.base + '/' + id.data);
  return {kind:'success', message:(loan.returnedOn ? 'Return already recorded for ' : 'Return recorded for ') +
    verified.accessionCode + ' on ' + verified.returnedOn + ' (school local).'};
}
