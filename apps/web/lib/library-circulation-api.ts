import 'server-only';
import { z } from 'zod';
import { response } from './api';
import {
  borrowerSchema, CIRCULATION_PAGE, lendableCopySchema, loanCapabilitySchema, staffLoanSchema,
  strictCirculationPage, type CirculationSearch, type ReviewTicketPayload,
} from './library-circulation-contracts';

const library = (school:string) => '/api/v1/schools/' + z.uuid().parse(school) + '/library';
const exactLoan = (school:string, loan:string) => library(school) + '/loans/' + z.uuid().parse(loan);
const params = (after?:string, search?:string) => '?' + new URLSearchParams({
  limit:String(CIRCULATION_PAGE + 1), ...(after ? {after:z.uuid().parse(after)} : {}), ...(search ? {search} : {}),
});
export async function libraryLoanCapabilities(token:string, school:string) {
  return loanCapabilitySchema.parse(await (await response(library(school) + '/loan-capabilities', token)).json());
}
export async function schoolLibraryLoans(token:string, school:string, after?:string) {
  const rows = z.array(staffLoanSchema).max(CIRCULATION_PAGE + 1)
    .parse(await (await response(library(school) + '/loans' + params(after), token)).json());
  return strictCirculationPage(rows, ({id}) => id, after);
}
export async function schoolLibraryLoan(token:string, school:string, loan:string) {
  const result = staffLoanSchema.parse(await (await response(exactLoan(school, loan), token)).json());
  if (result.id !== loan) throw new Error('Unexpected circulation record');
  return result;
}
export async function eligibleBorrowers(token:string, school:string, view:CirculationSearch) {
  const rows = z.array(borrowerSchema).max(CIRCULATION_PAGE + 1).parse(await (await response(
    library(school) + '/borrowers' + params(view.after, view.search), token)).json());
  return strictCirculationPage(rows, ({studentId}) => studentId, view.after);
}
export async function lendableCopies(token:string, school:string, view:CirculationSearch) {
  const rows = z.array(lendableCopySchema).max(CIRCULATION_PAGE + 1).parse(await (await response(
    library(school) + '/lendable-copies' + params(view.after, view.search), token)).json());
  return strictCirculationPage(rows, ({copyId}) => copyId, view.after);
}
export async function issueReviewedLoan(token:string, payload:ReviewTicketPayload) {
  const {school,bookId,copyId,studentId,dueOn,operationId} = payload;
  const path = library(school) + '/books/' + z.uuid().parse(bookId) + '/copies/' + z.uuid().parse(copyId) + '/loans';
  const res = await response(path, token, {studentId,dueOn,operationId}, 'POST');
  const result = staffLoanSchema.parse(await res.json());
  if ((res.status !== 200 && res.status !== 201) || result.bookId !== bookId ||
      result.copyId !== copyId || result.studentId !== studentId || result.dueOn !== dueOn) throw new Error('Loan issue not confirmed');
  return {loan:result, fresh:res.status === 201};
}
export async function markLibraryReturn(token:string, school:string, loan:string) {
  const result = staffLoanSchema.parse(await (await response(exactLoan(school, loan) + '/return', token, undefined, 'PUT')).json());
  if (result.id !== loan || !result.returnedOn) throw new Error('Return not confirmed');
  return result;
}
