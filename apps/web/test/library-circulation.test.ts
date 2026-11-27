import assert from 'node:assert/strict';
import {test} from 'node:test';
import {borrowerSchema,circulationId,circulationSearchSchema,loanCapabilitySchema,loanReviewInput,reviewTicketPayload,
  staffLoanDueStatus,staffLoanSchema,strictCirculationPage,validLoanDue} from '../lib/library-circulation-contracts.ts';
const school='836fe27e-a88d-4222-9ecf-fa8e8f5a450d';
const copyId='67535cbf-1883-4b7d-b298-0a4a7286624b';
const bookId='f4201db5-1766-4504-8348-93dfd8349f56';
const studentId='1bfcfcea-870d-4989-a071-c85d17f2d0f5';
const issue={copyPage:{search:'Shelf'},borrowerPage:{search:'School'},copyId,bookId,studentId,dueOn:'2026-11-30'};

test('circulation dates stay exact and school-local, through a leap-year boundary',()=>{
  assert(validLoanDue('2024-02-29','2024-02-29'));
  assert(validLoanDue('2025-02-28','2024-02-29'));
  for (const raw of ['2024-02-28','2025-03-01','2025-02-29','2024-02-29T00:00:00Z'])
    assert.equal(validLoanDue(raw,'2024-02-29'),false);
  assert.equal(loanCapabilitySchema.safeParse({canRead:false,canIssue:true,schoolToday:'2026-11-26'}).success,false);
});
test('staff loan status compares only valid school civil dates; return takes precedence',()=>{
  const loan={dueOn:'2024-02-29',returnedOn:null};
  assert.equal(staffLoanDueStatus(loan,'2024-02-28'),'On loan');
  assert.equal(staffLoanDueStatus(loan,'2024-02-29'),'Due today');
  assert.equal(staffLoanDueStatus(loan,'2024-03-01'),'Past due');
  for(const today of [undefined,'','2025-02-29','2024-2-29','2024-02-29T23:45:00+05:30','0000-01-01'])
    assert.equal(staffLoanDueStatus(loan,today),'On loan');
  assert.equal(staffLoanDueStatus({...loan,dueOn:'2025-02-29'},'2025-03-01'),'On loan');
  assert.equal(staffLoanDueStatus({...loan,returnedOn:'2024-03-01'},'2024-03-02'),'Returned');
  assert.equal(staffLoanDueStatus({...loan,returnedOn:'2024-02-28'},'2024-02-29'),'Returned');
  assert.equal(staffLoanDueStatus({...loan,returnedOn:'2024-02-28'}),'Returned');
});
test('draft review accepts only exact query bounds, canonical ids, and justified selection input',()=>{
  assert.deepEqual(loanReviewInput.parse(issue),issue);
  assert.equal(loanReviewInput.safeParse({...issue, studentName:'browser must not supply name'}).success,false);
  assert.equal(circulationId.parse(studentId.toUpperCase()),studentId);
  for (const search of ['','a',' school\u200d ','\u0000ah']) assert.equal(circulationSearchSchema.safeParse({search}).success,false);
  assert.equal(circulationSearchSchema.parse({search:'  School '}).search,'School');
});
test('receipt and borrower projections never carry private ancillary fields',()=>{
  const loan={id:school,bookId,copyId,studentId,title:'Fictional book',accessionCode:'SHELF.01',studentName:'Fictional Reader',
    issuedOn:'2026-11-26',dueOn:'2026-11-27',returnedOn:null};
  assert.deepEqual(staffLoanSchema.parse({...loan,contact:'omit',operationId:school}),loan);
  assert.deepEqual(borrowerSchema.parse({studentId,studentName:loan.studentName,contact:'omit'}),
    {studentId,studentName:loan.studentName});
  assert.equal(staffLoanSchema.safeParse({...loan,returnedOn:'2026-11-25'}).success,false);
});
test('unknown or non-ascending pages cannot carry wrong selections forward',()=>{
  assert.deepEqual(strictCirculationPage(['a','b'],(id)=>id),['a','b']);
  assert.throws(()=>strictCirculationPage(['a','a'],(id)=>id));
  assert.throws(()=>strictCirculationPage(['a','b'],(id)=>id,'b'));
  assert.equal(reviewTicketPayload.safeParse({school,session:'a'.repeat(64),operationId:school}).success,false);
});
