import 'server-only';
import { z } from 'zod';
import { response } from './api';
import { readWholeLoanLedger, UnverifiedLoanLedger } from './library-circulation-desk';
import {
  accessionLookupInput, borrowerSchema, CIRCULATION_PAGE, lendableCopySchema, loanCapabilitySchema, staffLoanSchema,
  strictCirculationPage, type AccessionLookup, type AccessionLookupOutcome, type CirculationSearch, type ReviewTicketPayload, type StaffLoan,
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
  const raw=await readWholeLoanLedger(await response(library(school)+'/loans'+params(after),token));
  const rows=z.array(staffLoanSchema).max(CIRCULATION_PAGE+1).safeParse(raw);
  if(!rows.success)throw new UnverifiedLoanLedger();
  try{return strictCirculationPage(rows.data,({id})=>id,after);}
  catch{throw new UnverifiedLoanLedger();}
}
async function readExactLoanRecord(res:Response) {
  const media = res.headers.get('Content-Type')?.split(';',1)[0]?.trim().toLowerCase();
  if (res.status !== 200 || res.headers.has('Content-Range') || media !== 'application/json') {
    void res.body?.cancel().catch(()=>{});
    throw new Error('Incomplete exact circulation response');
  }
  return staffLoanSchema.parse(await res.json());
}

export async function schoolLibraryLoan(token:string, school:string, loan:string) {
  const result = await readExactLoanRecord(await response(exactLoan(school, loan), token));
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
/** The backing endpoint searches both title and accession prefixes. Only exact accession is shown. */
export async function readLendableAccession(token:string,school:string,raw:AccessionLookup):Promise<Exclude<AccessionLookupOutcome,{kind:'error'}>> {
  const scope=accessionLookupInput.parse(raw);
  const res=await response(library(school)+'/lendable-copies'+params(scope.after,scope.accessionCode),token);
  // Do not turn a mislabelled or cacheable reply into a found copy or a verified empty result.
  if(res.headers.get('Cache-Control')?.trim().toLowerCase()!=='no-store'){
    void res.body?.cancel().catch(()=>{});
    throw new Error('Incomplete private accession lookup');
  }
  const rows=strictCirculationPage(
    z.array(lendableCopySchema).max(CIRCULATION_PAGE+1).parse(await readWholeLoanLedger(res)),({copyId})=>copyId,scope.after);
  const matches=rows.filter(row=>row.accessionCode===scope.accessionCode);
  if(matches.length>1)throw new Error('Duplicate exact school accession');
  const visible=rows.slice(0,CIRCULATION_PAGE);
  const exact=visible.find(row=>row.accessionCode===scope.accessionCode);
  if(exact)return {kind:'found',row:exact,scope};
  const last=visible.at(-1);
  return rows.length>CIRCULATION_PAGE&&last?{kind:'more',scope:{...scope,after:last.copyId}}:{kind:'not-found'};
}
export async function issueReviewedLoan(token:string, payload:ReviewTicketPayload) {
  const {school,bookId,copyId,studentId,dueOn,accessionCode,operationId} = payload;
  const path = library(school) + '/books/' + z.uuid().parse(bookId) + '/copies/' + z.uuid().parse(copyId) + '/loans';
  const res = await response(path, token, {studentId,dueOn,operationId}, 'POST');
  const result = staffLoanSchema.parse(await res.json());
  if ((res.status !== 200 && res.status !== 201) || result.bookId !== bookId ||
      result.copyId !== copyId || result.accessionCode !== accessionCode || result.studentId !== studentId ||
      result.dueOn !== dueOn || (res.status === 201 && result.returnedOn !== null)) throw new Error('Loan issue not confirmed');
  return {loan:result, fresh:res.status === 201};
}
export async function markLibraryReturn(token:string, school:string, prior:StaffLoan) {
  const result = await readExactLoanRecord(await response(exactLoan(school, prior.id) + '/return', token, undefined, 'PUT'));
  // Returning a loan changes its return date, not which copy, borrower or
  // school-local loan dates were recorded. The borrower display name can change.
  if (!result.returnedOn || result.id !== prior.id || result.bookId !== prior.bookId || result.copyId !== prior.copyId ||
      result.accessionCode !== prior.accessionCode || result.studentId !== prior.studentId ||
      result.issuedOn !== prior.issuedOn || result.dueOn !== prior.dueOn) throw new Error('Return not confirmed');
  return result;
}
